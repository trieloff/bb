import { createThreadRequestSchema } from "@bb/server-contract";
import { describe, expect, it } from "vitest";
import { agentSearchBody } from "../src/index.js";

const skill = {
  name: "bb-cli",
  source: "skill",
  origin: "user",
  description: "Inspect bb",
  argumentHint: null,
  submitOnSelect: false,
};

const ask = (rest = {}) => {
  const body = agentSearchBody(
    JSON.stringify({
      words: " the kettle sketch ",
      limits: [],
      providerId: "demo",
      execution: {
        model: "large",
        reasoningLevel: "max",
        permissionMode: "full",
        supportsServiceTier: false,
        executionInputSources: {},
      },
      permissionMode: null,
      efforts: ["high", "own", "low", "max"],
      triggers: ["/", "$"],
      commands: [{ ...skill, name: "git" }, skill],
      ...rest,
    }),
  );
  return createThreadRequestSchema.parse(JSON.parse(body ?? "null"));
};

const textOf = ({ input: [first] }: ReturnType<typeof ask>) => {
  if (first?.type !== "text") throw new Error("It has no text");
  return first;
};

describe("a search by an agent", () => {
  it("starts without a project, with the usual agent and the least reasoning", () => {
    expect(ask()).toMatchObject({
      projectId: "proj_personal",
      environment: { type: "project-default" },
      providerId: "demo",
      model: "large",
      reasoningLevel: "low",
      executionInputSources: {
        providerId: "explicit",
        model: "explicit",
        reasoningLevel: "explicit",
      },
      title: "Find “the kettle sketch”",
    });
  });

  it("doesn't become what new threads begin with", () => {
    expect(ask().origin).not.toBe("app");
  });

  it("leaves the reasoning to a model without a choice", () => {
    expect(ask({ efforts: [] }).executionInputSources).not.toHaveProperty(
      "reasoningLevel",
    );
  });

  it("keeps to the permission chosen last", () => {
    const execution = {
      model: "large",
      reasoningLevel: "max",
      permissionMode: "accept-edits",
      supportsServiceTier: false,
      executionInputSources: {},
    };
    expect(ask({ execution, permissionMode: "accept-edits" })).toMatchObject({
      permissionMode: "accept-edits",
      executionInputSources: { permissionMode: "explicit" },
    });
  });

  it("doesn't start with more permission than that", () => {
    expect(() => ask({ permissionMode: "accept-edits" })).toThrow();
  });

  it("brings the skill along", () => {
    const { text, mentions } = textOf(ask());
    expect(text).toMatch(/^\/bb-cli Find this in bb: “the kettle sketch”\n/u);
    expect(mentions).toMatchObject([
      { start: 0, end: 7, resource: { source: "skill", name: "bb-cli" } },
    ]);
  });

  it("does without a skill that isn't there", () => {
    const { text, mentions } = textOf(ask({ commands: [] }));
    expect(text).toMatch(/^Find this in bb/u);
    expect(mentions).toEqual([]);
  });

  it("says where to look first", () => {
    const limits = ["in the project “Shop” (p1)", "among unread threads"];
    expect(textOf(ask({ limits })).text).toContain(
      "Look first in the project “Shop” (p1), among unread threads.",
    );
  });
});
