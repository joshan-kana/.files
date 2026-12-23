import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const config = JSON.parse(
  readFileSync(new URL("./patterns.json", import.meta.url), "utf8"),
);
const rules = Object.entries(config.rules).map(([name, patterns]) => [
  name,
  patterns.map((pattern) => new RegExp(pattern)),
]);
const families = new Set(config.families);

const TOOL_FIELDS = {
  exec: ["command", "workdir"],
  process: ["data"],
  read: ["path"],
  write: ["path", "content"],
  edit: ["path", "edits"],
  apply_patch: ["input"],
  ls: ["path"],
  grep: ["path"],
  find: ["path"],
};

const PATH_FIELDS = {
  read: ["path"],
  write: ["path"],
  edit: ["path"],
  ls: ["path"],
  grep: ["path"],
  find: ["path"],
};

const COMMAND_FIELDS = {
  exec: ["command", "workdir"],
};

function collectStrings(value, output) {
  if (typeof value === "string") {
    output.push(value);
  } else if (Array.isArray(value)) {
    for (const item of value) collectStrings(item, output);
  } else if (value && typeof value === "object") {
    for (const item of Object.values(value)) collectStrings(item, output);
  }
}

function expandHome(value) {
  if (value === "~") return process.env.HOME || homedir();
  if (value.startsWith("~/")) {
    return path.join(process.env.HOME || homedir(), value.slice(2));
  }
  return value;
}

function workspaceRoot() {
  const stateDir =
    process.env.OPENCLAW_STATE_DIR ||
    path.join(process.env.HOME || homedir(), ".openclaw");
  return path.join(stateDir, "workspace");
}

function resolvePath(value, cwd) {
  if (typeof value !== "string" || !value) return null;
  const expanded = expandHome(value);
  return path.normalize(
    path.isAbsolute(expanded) ? expanded : path.join(cwd, expanded),
  );
}

function splitCommand(command) {
  return command.match(/[^\s'"`]+/g) ?? [];
}

function resolvedPaths(event, cwd) {
  const output = [];
  const add = (value) => {
    const resolved = resolvePath(value, cwd);
    if (resolved && !output.includes(resolved)) output.push(resolved);
  };
  for (const value of event.derivedPaths ?? []) add(value);
  for (const field of PATH_FIELDS[event.toolName] ?? []) {
    add(event.params?.[field]);
  }
  for (const field of COMMAND_FIELDS[event.toolName] ?? []) {
    const value = event.params?.[field];
    if (typeof value !== "string") continue;
    if (field === "workdir") {
      add(value);
      continue;
    }
    for (const token of splitCommand(value)) {
      if (token.includes("/") || token.startsWith(".") || token.startsWith("~"))
        add(token);
    }
  }
  return output;
}

async function sessionEntry(api, ctx) {
  const sessionKey = typeof ctx?.sessionKey === "string" ? ctx.sessionKey : "";
  const getSessionEntry = api?.runtime?.agent?.session?.getSessionEntryAsync;
  if (!sessionKey || typeof getSessionEntry !== "function") return undefined;
  try {
    const lookup = { sessionKey, readConsistency: "latest" };
    if (typeof ctx?.agentId === "string" && ctx.agentId) {
      lookup.agentId = ctx.agentId;
    }
    return await getSessionEntry(lookup);
  } catch {
    // Keep the existing approval policy when the authoritative mode cannot
    // be resolved; only an established full-access session bypasses it.
    return undefined;
  }
}

function sessionIdentity(ctx, entry) {
  if (!ctx.sessionKey || !entry?.sessionId) return null;
  if (ctx.sessionId && ctx.sessionId !== entry.sessionId) return null;
  return [ctx.agentId ?? "", ctx.sessionKey, entry.sessionId];
}

function stateKey(...parts) {
  return createHash("sha256").update(JSON.stringify(parts)).digest("hex");
}

export default function register(api) {
  const store = api.runtime.state.openKeyedStoreV2({
    namespace: "approval-policy",
    retention: "retained",
  });

  api.registerCommand({
    name: "approval-policy",
    description: "Show or set custom approval exceptions (ask or block)",
    acceptsArgs: true,
    requireAuth: true,
    exposeSenderIsOwner: true,
    requiredScopes: ["operator.write"],
    activeRunSafe: true,
    handler: async (ctx) => {
      const entry = await sessionEntry(api, ctx);
      const identity = sessionIdentity(ctx, entry);
      if (!identity) return { text: "No current session; nothing changed." };
      const key = stateKey("exceptions", identity);
      const arg = (ctx.args ?? "").trim().toLowerCase();
      if (!arg || arg === "status") {
        const mode = (await store.lookup(key)) ?? "ask";
        return {
          text: `Custom approval exceptions: ${mode}. Native permission mode: ${entry.permissionMode ?? "agent default"}.`,
        };
      }
      if (!["ask", "block"].includes(arg))
        return { text: "Usage: /approval-policy [status|ask|block]" };
      await store.register(key, arg, { assertCurrent: ctx.assertOwnerCurrent });
      return {
        text: `Custom approval exceptions: ${arg}. Native permission mode unchanged.`,
      };
    },
  });

  api.on(
    "before_tool_call",
    async (event, ctx) => {
      const fields = TOOL_FIELDS[event.toolName];
      if (!fields) return;
      const values = [];
      for (const field of fields) collectStrings(event.params?.[field], values);
      if (values.length === 0) return;
      const cwd = workspaceRoot();
      for (const resolved of resolvedPaths(event, cwd)) {
        if (!values.includes(resolved)) values.push(resolved);
      }
      const text = values.join("\n");
      const matches = rules.filter(([, patterns]) =>
        patterns.some((pattern) => pattern.test(text)),
      );
      if (matches.length === 0) return;

      // Native permissions remain authoritative; full access bypasses custom rules.
      const entry = await sessionEntry(api, ctx);
      if (entry?.permissionMode === "full") return;
      const identity = sessionIdentity(ctx, entry);
      const labels = matches.map(([name]) => name).join(", ");
      // Do not offer an exception that native read-only cannot honour.
      if (entry?.permissionMode === "read-only" && event.toolName === "exec")
        return {
          block: true,
          blockReason: `Blocked in read-only mode: ${labels}.`,
        };
      try {
        if (
          identity &&
          (await store.lookup(stateKey("exceptions", identity))) === "block"
        )
          return {
            block: true,
            blockReason: `Blocked by configured approval rules: ${labels}.`,
          };
      } catch {
        return {
          block: true,
          blockReason: "Approval policy state is unavailable.",
        };
      }

      // Reuse only explicitly opted-in terminal rule families. Require a known
      // absolute working directory and bind the execution target and session.
      const params = event.params ?? {};
      const config =
        event.toolName === "exec" ? api.runtime.config.current() : {};
      const agent = config.agents?.list?.find((a) => a.id === ctx.agentId);
      const host =
        params.host ??
        entry?.execHost ??
        agent?.tools?.exec?.host ??
        config.tools?.exec?.host ??
        "auto";
      const node =
        params.node ??
        entry?.execNode ??
        agent?.tools?.exec?.node ??
        config.tools?.exec?.node;
      const familyKey =
        identity &&
        event.toolName === "exec" &&
        (host !== "node" || Boolean(node)) &&
        typeof params.workdir === "string" &&
        path.isAbsolute(params.workdir) &&
        matches.every(([name]) => families.has(name))
          ? stateKey(
              "family",
              identity,
              path.normalize(params.workdir),
              host,
              node ?? null,
              entry.execHost ?? null,
              entry.execNode ?? null,
              params.elevated ?? null,
              entry.elevatedLevel ?? null,
              entry.sandboxMode ?? null,
              agent?.sandbox?.mode ??
                config.agents?.defaults?.sandbox?.mode ??
                "off",
              matches.map(([name, patterns]) => [
                name,
                patterns.map((p) => p.source),
              ]),
            )
          : null;
      try {
        if (familyKey && (await store.lookup(familyKey)) === true) return;
      } catch {
        return {
          block: true,
          blockReason: "Approval policy state is unavailable.",
        };
      }

      return {
        requireApproval: {
          title: `Tool call requires manual approval (${labels})`,
          description: familyKey
            ? `${text}\nAllow always remembers this rule family for this session, execution target (${host}${node ? `:${node}` : ""}), and terminal working directory: ${params.workdir}.`
            : text,
          allowedDecisions: familyKey
            ? ["allow-once", "allow-always", "deny"]
            : ["allow-once", "deny"],
          ...(familyKey && {
            onResolution: async (decision) => {
              if (decision === "allow-always") {
                await store.register(familyKey, true);
              }
            },
          }),
        },
      };
    },
    { matcher: Object.keys(TOOL_FIELDS) },
  );
}
