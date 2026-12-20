import { readFileSync } from "node:fs";

const patterns = JSON.parse(
  readFileSync(new URL("./patterns.json", import.meta.url), "utf8"),
).map((pattern) => new RegExp(pattern));

export default function register(api) {
  api.on(
    "before_tool_call",
    (event) => {
      const command = event.params.command;
      if (typeof command !== "string") return;
      if (!patterns.some((pattern) => pattern.test(command))) return;

      return {
        requireApproval: {
          title: "Command requires manual approval",
          description: command,
          allowedDecisions: ["allow-once", "deny"],
        },
      };
    },
    { matcher: ["exec"] },
  );
}
