import { readFileSync } from "node:fs";

const rules = JSON.parse(
  readFileSync(new URL("./patterns.json", import.meta.url), "utf8"),
).map(({ reason, patterns }) => [
  reason,
  patterns.map((pattern) => new RegExp(pattern)),
]);

export default function register(api) {
  api.on(
    "before_tool_call",
    (event) => {
      const command = event.params.command;
      if (typeof command !== "string") return;
      const match = rules.find(([, patterns]) =>
        patterns.some((pattern) => pattern.test(command)),
      );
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
