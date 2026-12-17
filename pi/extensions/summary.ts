import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { complete } from "@earendil-works/pi-ai";
import { spawn, type ChildProcess } from "node:child_process";
import { appendFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

/** DEBUG: every summary attempt is appended here, blank ones included. Remove with the debug prints. */
const SUMMARY_LOG = join(homedir(), ".pi", "agent", "summaries.log");

/** Provider and model id of the chat entry in `~/.pi/agent/models.json` that writes summaries. */
const SUMMARY_PROVIDER = "omlx-m5";
const SUMMARY_MODEL = "mlx-community/Qwen3.5-4B-MLX-4bit";

/**
 * Speaks a 1–2 sentence summary of each assistant reply via macOS `say`.
 * Toggle with `/say-summary`. A summary started for one turn is dropped if
 * another turn begins before it finishes.
 */
export default function (pi: ExtensionAPI) {
  let enabled = true;
  let speechProc: ChildProcess | null = null;
  // Incremented on every agent_start; a summary only speaks if its turn is still current.
  let turn = 0;

  const stopSpeech = () => {
    if (speechProc && !speechProc.killed) {
      speechProc.kill("SIGTERM");
    }
    speechProc = null;
  };

  pi.registerCommand("say-summary", {
    description: "Toggle spoken macOS summaries (on/off)",
    handler: async (_args, ctx) => {
      enabled = !enabled;
      if (!enabled) stopSpeech();
      ctx.ui.notify(`Audio summary ${enabled ? "enabled" : "muted"}`, "info");
    },
  });

  pi.on("agent_start", () => {
    turn++;
    stopSpeech();
  });

  pi.on("agent_end", async (event, ctx) => {
    if (!enabled || !ctx.hasUI) return;
    const myTurn = turn;

    const lastAssistant = [...event.messages]
      .reverse()
      .find((m) => m.role === "assistant");
    if (!lastAssistant) return;

    const text = lastAssistant.content
      .filter((c): c is { type: "text"; text: string } => c.type === "text")
      .map((c) => c.text)
      .join("\n")
      .trim();
    if (!text) return;

    // Summarize with a chat model on the M5. The Qwen entry of the same id under the
    // "classifier" type cannot serve complete(), so the chat entry is looked up by provider and id.
    const model = ctx.modelRegistry.find(SUMMARY_PROVIDER, SUMMARY_MODEL);
    if (!model) return;

    try {
      const auth = await ctx.modelRegistry.getApiKeyAndHeaders(model);
      if (!auth.ok) return;

      const prompt =
        "Summarize this coding assistant response in 1 to 2 short spoken sentences. " +
        "No markdown, code blocks, file paths, or bullet points:\n\n" +
        text.slice(0, 12000);
      const res = await complete(
        model,
        {
          messages: [
            {
              role: "user",
              content: [
                {
                  type: "text",
                  text: prompt,
                },
              ],
              timestamp: Date.now(),
            },
          ],
        },
        {
          apiKey: auth.apiKey,
          headers: auth.headers,
          maxTokens: 120,
          // Qwen 3.5 thinks by default on this server and spends the budget before answering.
          samplingParams: { chat_template_kwargs: { enable_thinking: false } },
        }
      );

      // A newer turn started while this summary was generating; don't speak stale text.
      if (myTurn !== turn || !enabled) return;

      const summary = res.content
        .filter((c): c is { type: "text"; text: string } => c.type === "text")
        .map((c) => c.text)
        .join(" ")
        .replace(/<think>[\s\S]*?<\/think>/g, "")
        .trim();
      if (summary) ctx.ui.notify(summary, "info");
      appendFileSync(
        SUMMARY_LOG,
        `## ${new Date().toISOString()} ${model.provider}/${model.id}\n\n` +
          `**Prompt:**\n\n${prompt}\n\n` +
          `**Stop:** ${res.stopReason}\n\n**Raw content:** \`${JSON.stringify(res.content).slice(0, 1000)}\`\n\n` +
          `**Spoken:** ${summary || "(blank)"}\n\n---\n\n`
      );
      if (!summary) return;

      stopSpeech();
      // Change "-v Tara" or "-r 205" to customize voice/speed
      const proc = spawn("say", ["-v", "Tara", "-r", "205", summary]);
      proc.on("error", () => {});
      proc.on("exit", () => {
        if (speechProc === proc) speechProc = null;
      });
      speechProc = proc;
    } catch (err) {
      appendFileSync(SUMMARY_LOG, `## ${new Date().toISOString()} error: ${(err as Error).message}\n\n`);
    }
  });
}
