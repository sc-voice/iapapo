import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { isToolCallEventType } from "@earendil-works/pi-coding-agent";

/**
 * Global guardrail: the agent must not stage, commit, or push. Staging is a
 * hard no — `git add`, `git mv`, `git stash`, `git reset`, `git restore`,
 * `git commit` and `git push` are blocked at the tool-call boundary. The
 * human stages and commits themselves.
 */
const BLOCK = /(^|[;&|])\s*git\b[^;&|]*?\b(add|mv|stash|reset|restore|commit|push)\b/;

export default function (pi: ExtensionAPI) {
  pi.on("tool_call", async (event, _ctx) => {
    if (!isToolCallEventType("bash", event)) return;
    if (BLOCK.test(event.input.command)) {
      return {
        block: true,
        reason:
          "Git staging/commit is forbidden in this project. " +
          "The human stages and commits; do not run git add/mv/stash/reset/restore/commit/push.",
      };
    }
  });
}
