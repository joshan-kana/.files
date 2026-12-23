import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const patterns = JSON.parse(
  readFileSync(new URL("./patterns.json", import.meta.url), "utf8"),
).map((pattern) => new RegExp(pattern));

const TOOL_FIELDS = {
  exec: ["command", "workdir"],
  bash: ["command", "workdir"],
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
  bash: ["command", "workdir"],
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

async function sessionPermissionMode(api, ctx) {
  const sessionKey = typeof ctx?.sessionKey === "string" ? ctx.sessionKey : "";
  const getSessionEntry = api?.runtime?.agent?.session?.getSessionEntryAsync;
  if (!sessionKey || typeof getSessionEntry !== "function") return undefined;
  try {
    const lookup = { sessionKey };
    if (typeof ctx?.agentId === "string" && ctx.agentId) {
      lookup.agentId = ctx.agentId;
    }
    const entry = await getSessionEntry(lookup);
    return typeof entry?.permissionMode === "string"
      ? entry.permissionMode
      : undefined;
  } catch {
    // Keep the existing approval policy when the authoritative mode cannot
    // be resolved; only an established full-access session bypasses it.
    return undefined;
  }
}

export default function register(api) {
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
      if (!patterns.some((pattern) => pattern.test(text))) return;

      // The session's recorded permission mode is authoritative. Explicit
      // full access opts out of this custom policy; other modes, missing
      // context, and unresolved session rows retain the configured approvals.
      if ((await sessionPermissionMode(api, ctx)) === "full") return;

      return {
        requireApproval: {
          title: "Tool call requires manual approval",
          description: text,
          allowedDecisions: ["allow-once", "deny"],
        },
      };
    },
    { matcher: Object.keys(TOOL_FIELDS) },
  );
}
