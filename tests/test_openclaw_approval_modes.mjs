import assert from "node:assert/strict";
import {
  copyFileSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";
import { pathToFileURL } from "node:url";

const pluginDir = process.env.OPENCLAW_APPROVAL_POLICY_DIR;
const work = mkdtempSync(path.join(tmpdir(), "openclaw-approval-"));
copyFileSync(path.join(pluginDir, "index.js"), path.join(work, "index.js"));
writeFileSync(
  path.join(work, "patterns.json"),
  JSON.stringify(["gh\\s+pr\\s+merge", "/secret/"]),
);
const plugin = await import(pathToFileURL(path.join(work, "index.js")).href);
process.on("exit", () => rmSync(work, { recursive: true, force: true }));

function install(entries = {}, options = {}) {
  const hook = { current: null, matcher: null };
  const calls = [];
  const getSessionEntryAsync = async (lookup) => {
    calls.push(lookup);
    const value = entries[lookup.sessionKey];
    if (value instanceof Error) throw value;
    if (typeof options.lookup === "function") return options.lookup(lookup);
    return value;
  };
  const api = {
    runtime: options.noRuntime
      ? {}
      : { agent: { session: { getSessionEntryAsync } } },
    on(name, handler, opts) {
      assert.equal(name, "before_tool_call");
      hook.current = handler;
      hook.matcher = opts.matcher;
    },
  };
  plugin.default(api);
  return { hook: hook.current, matcher: hook.matcher, calls };
}

const execEvent = (command) => ({
  toolName: "exec",
  params: { command },
});
const writeEvent = (filePath) => ({
  toolName: "write",
  params: { path: filePath, content: "x" },
});

test("default mode retains the configured approval policy", async () => {
  const { hook, calls } = install({ "agent:main:main": {} });
  const result = await hook(execEvent("gh pr merge 42"), {
    agentId: "main",
    sessionKey: "agent:main:main",
  });
  assert.deepEqual(result.requireApproval.allowedDecisions, [
    "allow-once",
    "deny",
  ]);
  assert.deepEqual(calls, [{ sessionKey: "agent:main:main", agentId: "main" }]);
});

test("explicit full mode skips custom approvals", async () => {
  const entries = { "agent:main:main": { permissionMode: "full" } };
  const { hook } = install(entries);
  const result = await hook(execEvent("gh pr merge 42"), {
    agentId: "main",
    sessionKey: "agent:main:main",
  });
  assert.equal(result, undefined);
  entries["agent:main:main"].permissionMode = "guarded";
  assert.ok(
    (
      await hook(execEvent("gh pr merge 42"), {
        agentId: "main",
        sessionKey: "agent:main:main",
      })
    )?.requireApproval,
  );
});

for (const permissionMode of ["read-only", "guarded", "workspace"]) {
  test(`${permissionMode} mode keeps configured approvals`, async () => {
    const { hook } = install({
      "agent:main:main": { permissionMode },
    });
    const result = await hook(execEvent("gh pr merge 42"), {
      agentId: "main",
      sessionKey: "agent:main:main",
    });
    assert.ok(result?.requireApproval);
  });
}

test("file paths still participate in matching and full-mode bypass", async () => {
  const { hook } = install(
    { "agent:main:main": { permissionMode: "full" } },
    { noRuntime: false },
  );
  assert.equal(
    await hook(writeEvent("/secret/key"), {
      agentId: "main",
      sessionKey: "agent:main:main",
    }),
    undefined,
  );
  const guarded = install({
    "agent:main:main": { permissionMode: "guarded" },
  });
  assert.ok(
    (
      await guarded.hook(writeEvent("/secret/key"), {
        agentId: "main",
        sessionKey: "agent:main:main",
      })
    )?.requireApproval,
  );
});

test("missing context, lookup errors, and missing runtime keep the policy", async () => {
  const missing = install({ "agent:main:main": { permissionMode: "full" } });
  assert.ok(
    (await missing.hook(execEvent("gh pr merge 42"), {}))?.requireApproval,
  );

  const broken = install({
    "agent:main:main": new Error("lookup failed"),
  });
  assert.ok(
    (
      await broken.hook(execEvent("gh pr merge 42"), {
        agentId: "main",
        sessionKey: "agent:main:main",
      })
    )?.requireApproval,
  );

  const noRuntime = install({}, { noRuntime: true });
  assert.ok(
    (
      await noRuntime.hook(execEvent("gh pr merge 42"), {
        agentId: "main",
        sessionKey: "agent:main:main",
      })
    )?.requireApproval,
  );
});

test("concurrent sessions resolve their own modes without bleeding state", async () => {
  const { hook } = install(
    {
      full: { permissionMode: "full" },
      guarded: { permissionMode: "guarded" },
    },
    {
      lookup: async (lookup) => {
        await new Promise((resolve) => setTimeout(resolve, 5));
        return lookup.sessionKey === "full"
          ? { permissionMode: "full" }
          : { permissionMode: "guarded" };
      },
    },
  );
  const [fullResult, guardedResult] = await Promise.all([
    hook(execEvent("gh pr merge 1"), { agentId: "main", sessionKey: "full" }),
    hook(execEvent("gh pr merge 2"), {
      agentId: "main",
      sessionKey: "guarded",
    }),
  ]);
  assert.equal(fullResult, undefined);
  assert.ok(guardedResult?.requireApproval);
});

test("non-matching calls do not require session lookup", async () => {
  const { hook, calls } = install({
    "agent:main:main": { permissionMode: "full" },
  });
  assert.equal(
    await hook(execEvent("ls"), {
      agentId: "main",
      sessionKey: "agent:main:main",
    }),
    undefined,
  );
  assert.equal(calls.length, 0);
});

test("hook matcher uses canonical OpenClaw tool ids", async () => {
  const { matcher } = install({});
  assert.ok(matcher.includes("exec"));
  assert.ok(!matcher.includes("bash"));
  for (const forbidden of [
    "exec_command",
    "apply-patch",
    "Write",
    "Edit",
    "agent",
    "*",
  ]) {
    assert.ok(!matcher.includes(forbidden), forbidden);
  }
});

if (process.env.OPENCLAW_RUNTIME_DIST) {
  test("hook matcher is accepted by the packaged OpenClaw runtime", async () => {
    const dist = process.env.OPENCLAW_RUNTIME_DIST;
    const hooksFile = readdirSync(dist).find(
      (name) =>
        name.startsWith("hooks-") &&
        name.endsWith(".mjs") &&
        readFileSync(path.join(dist, name), "utf8").includes(
          "canonical OpenClaw tool ids",
        ),
    );
    assert.ok(hooksFile, "runtime hooks module not found");
    const runtimeHooks = await import(
      pathToFileURL(path.join(dist, hooksFile)).href
    );
    const normalize = runtimeHooks.p;
    assert.equal(typeof normalize, "function");
    const { matcher } = install({});
    assert.doesNotThrow(() => normalize(matcher));
    assert.ok(normalize(matcher).includes("exec"));
  });
}
