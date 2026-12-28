import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import {
  accessSync,
  chmodSync,
  constants,
  mkdirSync,
  readFileSync,
  realpathSync,
  statSync,
} from "node:fs";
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
const scratchConfig = config.scratch;
const DEFAULT_EXCEPTIONS = "block";
const SAFE_SCRATCH_TOOLS = new Set([
  "scratch_exec",
  "tool_search",
  "tool_describe",
  "web_search",
  "web_fetch",
]);
function scratchArgs(command, source, identity) {
  const root = path.join(
    scratchConfig.root,
    stateKey("scratch-dir", identity, source),
  );
  mkdirSync(root, { recursive: true, mode: 0o700 });
  chmodSync(root, 0o700);
  const args = [
    scratchConfig.bwrap,
    "--unshare-user",
    "--unshare-pid",
    "--unshare-net",
    "--die-with-parent",
    "--ro-bind",
    "/nix/store",
    "/nix/store",
    "--ro-bind",
    "/nix/var/nix/daemon-socket",
    "/nix/var/nix/daemon-socket",
    "--ro-bind",
    source,
    "/source",
    "--bind",
    root,
    "/workspace",
    "--proc",
    "/proc",
    "--dev",
    "/dev",
    "--tmpfs",
    "/tmp",
    "--clearenv",
    "--setenv",
    "HOME",
    "/workspace",
    "--setenv",
    "PATH",
    scratchConfig.path,
    "--setenv",
    "GIT_OPTIONAL_LOCKS",
    "0",
    "--setenv",
    "NIX_REMOTE",
    "daemon",
    "--chdir",
    "/workspace",
    "--",
    scratchConfig.shell,
    "-c",
    command,
  ];
  return args;
}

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
  return [ctx.sessionKey, entry.sessionId];
}

function stateKey(...parts) {
  return createHash("sha256").update(JSON.stringify(parts)).digest("hex");
}

export default function register(api) {
  const store = api.runtime.state.openKeyedStoreV2({
    namespace: "approval-policy",
    retention: "retained",
  });

  api.registerTool(
    {
      contextVersion: 2,
      create: (context) => ({
        name: "scratch_exec",
        label: "Execute in Scratch",
        description:
          "Run a shell command inside the current chat's isolated Scratch workspace. The selected source is read-only at /source and disposable files are writable at /workspace and /tmp. Use this instead of exec while Scratch is active.",
        parameters: {
          type: "object",
          properties: {
            command: { type: "string", minLength: 1, maxLength: 20000 },
            timeoutSeconds: { type: "integer", minimum: 1, maximum: 1800 },
          },
          required: ["command"],
          additionalProperties: false,
        },
        async execute(_callId, params, signal) {
          context.assertInvocationCurrent();
          if (!context.sessionKey)
            throw new Error("Scratch requires an identifiable conversation.");
          const entry = await sessionEntry(api, context);
          const identity = sessionIdentity(context, entry);
          const route = await store.lookup(
            stateKey("scratch-route", context.sessionKey),
          );
          const selected =
            identity &&
            (await store.lookup(stateKey("scratch-mode", identity)));
          if (!route || route !== entry?.sessionId || !selected?.source)
            throw new Error("Scratch state unavailable for this conversation.");
          const source = realpathSync(selected.source);
          if (!statSync(source).isDirectory())
            throw new Error("Scratch source directory unavailable.");
          const command = params?.command;
          if (
            typeof command !== "string" ||
            !command.trim() ||
            command.length > 20000
          )
            throw new Error("A nonempty Scratch shell command is required.");
          const timeout = Number.isInteger(params.timeoutSeconds)
            ? Math.max(1, Math.min(1800, params.timeoutSeconds)) * 1000
            : 300000;
          const argv = scratchArgs(command, source, identity);
          const output = await new Promise((resolve, reject) => {
            const child = spawn(argv[0], argv.slice(1), {
              cwd: scratchConfig.host_cwd,
              env: { PATH: scratchConfig.path, HOME: scratchConfig.host_cwd },
              signal,
              timeout,
              stdio: ["ignore", "pipe", "pipe"],
            });
            const maxBytes = 131072;
            let stdout = "";
            let stderr = "";
            child.stdout.on("data", (chunk) => {
              if (stdout.length < maxBytes)
                stdout += String(chunk).slice(0, maxBytes - stdout.length);
            });
            child.stderr.on("data", (chunk) => {
              if (stderr.length < maxBytes)
                stderr += String(chunk).slice(0, maxBytes - stderr.length);
            });
            child.once("error", reject);
            child.once("close", (code, terminatedBy) =>
              resolve({ code, signal: terminatedBy, stdout, stderr }),
            );
          });
          context.assertInvocationCurrent();
          return {
            content: [
              {
                type: "text",
                text: JSON.stringify({
                  exitCode: output.code,
                  signal: output.signal,
                  stdout: output.stdout,
                  stderr: output.stderr,
                }),
              },
            ],
          };
        },
      }),
    },
    { name: "scratch_exec", workspaceAccess: false },
  );

  api.registerCommand({
    name: "policy",
    description: "Current-chat approvals, Scratch, and native access level",
    acceptsArgs: true,
    requireAuth: true,
    exposeSenderIsOwner: true,
    requiredScopes: ["operator.write"],
    handler: async (ctx) => {
      const entry = await sessionEntry(api, ctx);
      const identity = sessionIdentity(ctx, entry);
      if (!identity)
        return {
          text: "Cannot identify the current session; nothing changed.",
        };
      const key = stateKey("scratch-mode", identity);
      const routeKey = stateKey("scratch-route", ctx.sessionKey);
      const exceptionsKey = stateKey("exceptions", identity);
      const raw = (ctx.args ?? "").trim();
      const [choice, ...rest] = raw.split(/\s+/);
      const arg = (choice || "").toLowerCase();
      const sourceArg = rest.join(" ").trim();
      const selected = await store.lookup(key);
      const exceptions =
        (await store.lookup(exceptionsKey)) ?? DEFAULT_EXCEPTIONS;
      const native = entry.permissionMode ?? "default";
      if (!arg || arg === "status") {
        return {
          text: [
            `Native mode: ${native}.`,
            `Policy: ${selected?.source ? "scratch" : exceptions}.`,
            ...(selected?.source
              ? [`Source: ${selected.source} (read-only).`]
              : []),
            "Choose: a (ask), b (block), s (scratch), n (normal), ro (read only), rw (guarded), w (workspace), f (full).",
          ].join(" "),
        };
      }
      if (arg === "a" || arg === "ask" || arg === "b" || arg === "block") {
        if (selected?.source)
          return {
            text: "Scratch is active. Choose /policy n before changing approvals.",
          };
        const value = arg === "a" || arg === "ask" ? "ask" : "block";
        await store.register(exceptionsKey, value, {
          assertCurrent: ctx.assertOwnerCurrent,
        });
        return {
          text: `Approval exceptions: ${value}. Native mode: ${native}.`,
        };
      }
      if (arg === "n" || arg === "normal" || arg === "off") {
        if (!selected?.source)
          return {
            text: `Normal policy already active. Native mode: ${native}; exceptions: ${exceptions}.`,
          };
        const setter = ctx.runtimeContext?.setPermissionModeV1;
        if (selected.restorePermission !== undefined) {
          if (typeof setter !== "function")
            return {
              text: "Native permission restoration unavailable; Scratch unchanged.",
            };
          await setter({ permissionMode: selected.restorePermission });
        }
        await store.register(key, null, {
          assertCurrent: ctx.assertOwnerCurrent,
        });
        await store.register(routeKey, null, {
          assertCurrent: ctx.assertOwnerCurrent,
        });
        return {
          text: "Scratch disabled. Previous native mode restored; approval exceptions unchanged.",
        };
      }
      if (
        [
          "ro",
          "read-only",
          "rw",
          "guarded",
          "w",
          "workspace",
          "f",
          "full",
        ].includes(arg)
      ) {
        if (selected?.source)
          return {
            text: "Scratch is active. Choose /policy n first before changing native permissions.",
          };
        const modes = {
          ro: "read-only",
          "read-only": "read-only",
          rw: "guarded",
          guarded: "guarded",
          w: "workspace",
          workspace: "workspace",
          f: "full",
          full: "full",
        };
        const setMode = ctx.runtimeContext?.setPermissionModeV1;
        if (typeof setMode !== "function")
          return {
            text: "Native permission switching unavailable; nothing changed.",
          };
        try {
          await setMode({ permissionMode: modes[arg] });
        } catch {
          return {
            text:
              modes[arg] === "full"
                ? "Native Full access requires elevated operator authorization. Use the native Permissions control; policy unchanged."
                : "Native permission change was rejected; policy unchanged.",
          };
        }
        return {
          text: `Native permission: ${modes[arg]}. Approval exceptions: ${exceptions}.`,
        };
      }
      if (arg !== "s" && arg !== "scratch")
        return {
          text: "Usage: /policy [a|b|s [directory]|n|ro|rw|w|f|status].",
        };
      const configured = entry.workspaceDir || entry.workspace;
      let source;
      try {
        source = realpathSync(
          sourceArg ||
            selected?.source ||
            (typeof configured === "string" && configured) ||
            scratchConfig.host_cwd,
        );
        if (!statSync(source).isDirectory()) throw new Error("not a directory");
        accessSync(source, constants.R_OK | constants.X_OK);
      } catch {
        return {
          text: "Scratch source unavailable. Use /policy s <directory>; nothing changed.",
        };
      }
      const needsWorkspaceMode = entry.permissionMode !== "workspace";
      const setMode = ctx.runtimeContext?.setPermissionModeV1;
      if (needsWorkspaceMode && typeof setMode !== "function")
        return {
          text: "Native permission switching unavailable; Scratch not enabled.",
        };
      const restorePermission =
        selected?.restorePermission !== undefined
          ? selected.restorePermission
          : needsWorkspaceMode
            ? (entry.permissionMode ?? null)
            : undefined;
      // Fail closed: store the route before setting the native execution mode.
      await store.register(routeKey, entry.sessionId, {
        assertCurrent: ctx.assertOwnerCurrent,
      });
      await store.register(
        key,
        {
          source,
          ...(restorePermission !== undefined ? { restorePermission } : {}),
        },
        { assertCurrent: ctx.assertOwnerCurrent },
      );
      if (needsWorkspaceMode) await setMode({ permissionMode: "workspace" });
      return {
        text: `Scratch active in this chat. Read-only source: ${source}. Use /policy n to return to normal.`,
      };
    },
  });

  api.on("before_tool_call", async (event, ctx) => {
    // Scratch is a separate per-chat posture. The physical file boundary is
    // enforced by an unprivileged mount namespace, not shell-text inspection.
    const scratchEntry = await sessionEntry(api, ctx);
    const scratchIdentity = sessionIdentity(ctx, scratchEntry);
    let selection;
    let route;
    try {
      if (ctx.sessionKey)
        route = await store.lookup(stateKey("scratch-route", ctx.sessionKey));
      if (scratchIdentity)
        selection = await store.lookup(
          stateKey("scratch-mode", scratchIdentity),
        );
    } catch {
      return { block: true, blockReason: "Cannot verify Scratch state." };
    }
    if (
      route &&
      scratchEntry?.permissionMode !== "full" &&
      (!scratchIdentity ||
        route !== scratchEntry?.sessionId ||
        !selection?.source)
    )
      return {
        block: true,
        blockReason: "Scratch session permissions cannot be verified.",
      };
    if (selection?.source && scratchEntry?.permissionMode !== "full") {
      if (
        event.toolName === "dispatch_action" &&
        event.params?.id === "scratch_exec"
      )
        return;
      if (event.toolName === "exec")
        return {
          block: true,
          blockReason:
            "Scratch commands must use scratch_exec; native exec approval policy remains unchanged.",
        };
      if (!SAFE_SCRATCH_TOOLS.has(event.toolName))
        return {
          block: true,
          blockReason: `Scratch blocks host-side tool ${event.toolName}.`,
        };
      return;
    }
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
        ((await store.lookup(stateKey("exceptions", identity))) ??
          DEFAULT_EXCEPTIONS) === "block"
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
  });
}
