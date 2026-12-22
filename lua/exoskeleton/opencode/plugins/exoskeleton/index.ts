import { readFile, realpath, stat } from "node:fs/promises";
import { isAbsolute, relative, resolve, sep } from "node:path";
import { Plugin } from "@opencode/plugin";

const tools = new Set(["read", "glob", "grep", "websearch", "webfetch", "quickfix-locations", "submit-guide"]);
const stepKinds = ["context", "edit", "check"];
const maxSteps = 6;
const guideInput = {
  type: "object",
  properties: {
    steps: {
      type: "array",
      minItems: 1,
      maxItems: maxSteps,
      items: {
        type: "object",
        properties: {
          kind: { type: "string", enum: stepKinds },
          action: { type: "string", minLength: 1 },
          why: { type: "string", minLength: 1 },
          syntax: { type: "string" },
          location: {
            anyOf: [
              { type: "null" },
              {
                type: "object",
                properties: {
                  file: { type: "string", minLength: 1 },
                  line: { type: "integer", minimum: 1 },
                },
                required: ["file", "line"],
                additionalProperties: false,
              },
            ],
          },
        },
        required: ["kind", "action", "why", "location"],
        additionalProperties: false,
      },
    },
  },
  required: ["steps"],
  additionalProperties: false,
} as const;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function insideProject(file: string): boolean {
  return file !== "" && file !== ".." && !file.startsWith(`..${sep}`) && !isAbsolute(file);
}

function guideSteps(input: unknown) {
  if (!isRecord(input) || !Array.isArray(input.steps) || input.steps.length < 1 || input.steps.length > maxSteps) {
    throw new Error(`Submit between one and ${maxSteps} guide steps.`);
  }

  return input.steps.map((step: unknown, index: number) => {
    const label = `Guide step ${index + 1}`;
    if (!isRecord(step)) throw new Error(`${label} must be an object.`);
    const { kind, action, why, syntax, location } = step;
    if (typeof kind !== "string" || !stepKinds.includes(kind)) {
      throw new Error(`${label} needs a kind: ${stepKinds.join(", ")}.`);
    }
    if (typeof action !== "string" || !action.trim() || typeof why !== "string" || !why.trim()) {
      throw new Error(`${label} needs a nonblank action and reason.`);
    }
    if (syntax !== undefined && typeof syntax !== "string") {
      throw new Error(`${label} syntax must be a string when provided.`);
    }
    if (
      location !== null && (
        !isRecord(location) || typeof location.file !== "string" || !location.file.trim() ||
        /[\x00-\x1f\x7f]/.test(location.file) || isAbsolute(location.file) ||
        typeof location.line !== "number" || !Number.isSafeInteger(location.line) || location.line < 1
      )
    ) {
      throw new Error(`${label} needs a project-relative file and a positive line number, or null.`);
    }
    return {
      kind,
      action: action.trim(),
      why: why.trim(),
      syntax: syntax?.trim() || undefined,
      location: location === null ? null : { file: location.file, line: location.line },
    };
  });
}

export default Plugin.define({
  id: "exoskeleton-prompt",
  async setup(ctx) {
    const prompt = await readFile(new URL("../../../prompt.md", import.meta.url), "utf8");
    if (!prompt.trim()) throw new Error("Exoskeleton's prompt.md is empty");

    await ctx.tool.transform((editor) => {
      editor.add({
        name: "submit-guide",
        description: "Validate and return guide steps to the current Neovim request without applying edits.",
        input: guideInput,
        async execute(input, context) {
          const steps = guideSteps(input);
          const session = await ctx.session.get({ sessionID: context.sessionID });
          const root = await realpath(session.location.directory);
          for (const [index, step] of steps.entries()) {
            if (!step.location) continue;
            const label = `Guide step ${index + 1}`;
            const candidate = resolve(root, step.location.file);
            const requested = relative(root, candidate);
            if (!insideProject(requested)) throw new Error(`${label} must stay inside the project.`);
            const filename = await realpath(candidate).catch(() => undefined);
            if (!filename) throw new Error(`${label} must point to an existing project file.`);
            const canonical = relative(root, filename);
            if (!insideProject(canonical)) throw new Error(`${label} must stay inside the project.`);

            await ctx.permission.assert({
              sessionID: context.sessionID,
              agent: context.agent,
              source: { type: "tool", messageID: context.messageID, id: context.id },
              action: "read",
              resources: requested === canonical ? [canonical] : [requested, canonical],
              save: [],
            });
            if (!(await stat(filename)).isFile()) throw new Error(`${label} must point to a file.`);
            const text = await readFile(filename, { encoding: "utf8", signal: context.signal });
            const lineCount = text.replace(/(?:\r\n|\r|\n)$/, "").split(/\r\n|\r|\n/).length;
            if (step.location.line > lineCount) {
              throw new Error(`${label} line ${step.location.line} exceeds the file's ${lineCount} lines.`);
            }
            step.location.file = canonical;
          }
          return { content: JSON.stringify({ steps }) };
        },
      });
    });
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
