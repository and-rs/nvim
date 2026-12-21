import { readFile } from "node:fs/promises";
import { Plugin } from "@opencode/plugin";

const tools = new Set(["read", "glob", "grep", "websearch", "webfetch", "quickfix-locations"]);

export default Plugin.define({
  id: "exoskeleton-prompt",
  async setup(ctx) {
    const prompt = await readFile(new URL("../../../prompt.md", import.meta.url), "utf8");
    if (!prompt.trim()) throw new Error("Exoskeleton's prompt.md is empty");

    await ctx.session.hook("context", (event) => {
      event.system.splice(0, event.system.length, { type: "text", text: prompt });
      // File tools can add nested AGENTS.md as synthetic user messages.
      event.messages = event.messages.filter((message) => !message.metadata?.instruction);
      for (const name of Object.keys(event.tools)) {
        if (!tools.has(name)) delete event.tools[name];
      }
    });
    await ctx.session.hook("title", (event) => {
      event.result = "Exoskeleton";
    });
    await ctx.command.transform((editor) => {
      editor.add({
        name: "exoskeleton-request",
        description: "Submit an Exoskeleton editor request",
        async execute({ sessionID, prompt, delivery }) {
          await ctx.session.prompt({ sessionID, text: prompt.text, delivery });
        },
      });
    });
  },
});
