import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const patterns = JSON.parse(
  readFileSync(new URL("./patterns.json", import.meta.url), "utf8"),
).map((pattern) => new RegExp(pattern));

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

const MAX_SNAPSHOTS = 4096;
const fullRunStarts = new Map();
const preparedRuns = new Set();

function bound(mapOrSet, limit) {
  while (mapOrSet.size > limit) {
    const first = mapOrSet.keys().next().value;
    if (first === undefined) break;
    mapOrSet.delete(first);
  }
}

function sessionSnapshotKey(ctx) {
  if (typeof ctx?.sessionKey === "string" && ctx.sessionKey) {
    const agentId = typeof ctx?.agentId === "string" ? ctx.agentId : "";
    return `session:${agentId}:${ctx.sessionKey}`;
  }
  if (typeof ctx?.sessionId === "string" && ctx.sessionId) {
    return `sessionid:${ctx.sessionId}`;
  }
  return "";
}

function turnStartSnapshotKey(ctx) {
  if (typeof ctx?.runId === "string" && ctx.runId) return `run:${ctx.runId}`;
  return sessionSnapshotKey(ctx);
}

function isFullAtTurnStart(ctx) {
  if (typeof ctx?.runId === "string" && ctx.runId) {
    const runKey = `run:${ctx.runId}`;
    if (fullRunStarts.has(runKey)) return fullRunStarts.get(runKey) === true;
  }
  const key = sessionSnapshotKey(ctx);
  return key ? fullRunStarts.get(key) === true : false;
}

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
    const lookup = { sessionKey, readConsistency: "latest" };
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
  api.on("agent_turn_prepare", async (_event, ctx) => {
    const runId = typeof ctx?.runId === "string" ? ctx.runId : "";
    if (runId) {
      if (preparedRuns.has(runId)) return;
      preparedRuns.add(runId);
      bound(preparedRuns, MAX_SNAPSHOTS);
    }
    const key = turnStartSnapshotKey(ctx);
    if (!key) return;
    const mode = await sessionPermissionMode(api, ctx);
    fullRunStarts.set(key, mode === "full");
    const sessionKey = sessionSnapshotKey(ctx);
    if (sessionKey && sessionKey !== key) {
      fullRunStarts.set(sessionKey, mode === "full");
    }
    bound(fullRunStarts, MAX_SNAPSHOTS);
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
      if (!patterns.some((pattern) => pattern.test(text))) return;

      // A saved "full" mode removes this custom approval only when the run
      // started full and the session is still full. Codex/CLI active turns
      // retain old permissions until the next turn, so a mid-turn change must
      // not broaden the current turn; leaving full restores approvals at once.
      const startedFull = isFullAtTurnStart(ctx);
      const mode = await sessionPermissionMode(api, ctx);
      if (mode === "full" && startedFull) return;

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
