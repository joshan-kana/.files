import { readFileSync } from "node:fs";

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

function collectStrings(value, output) {
  if (typeof value === "string") {
    output.push(value);
  } else if (Array.isArray(value)) {
    for (const item of value) collectStrings(item, output);
  } else if (value && typeof value === "object") {
    for (const item of Object.values(value)) collectStrings(item, output);
  }
}

export default function register(api) {
  api.on(
    "before_tool_call",
    (event) => {
      const fields = TOOL_FIELDS[event.toolName];
      if (!fields) return;
      const values = [];
      for (const field of fields) collectStrings(event.params?.[field], values);
      if (values.length === 0) return;
      const text = values.join("\n");
      if (!patterns.some((pattern) => pattern.test(text))) return;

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
