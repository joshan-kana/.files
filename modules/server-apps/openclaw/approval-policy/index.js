import { readFileSync } from "node:fs";

const patterns = Object.entries(
  JSON.parse(readFileSync(new URL("./patterns.json", import.meta.url), "utf8")),
).map(([reason, pattern]) => [reason, new RegExp(pattern)]);

export default function register(api) {
  api.on(
    "before_tool_call",
    (event) => {
      const command = event.params.command;
      if (typeof command !== "string") return;
      const match = patterns.find(([, pattern]) => pattern.test(command));
      if (!match) return;

      return {
        requireApproval: {
          title: match[0],
          description: command,
          allowedDecisions: ["allow-once", "deny"],
        },
      };
    },
    { matcher: ["exec"] },
  );
}
