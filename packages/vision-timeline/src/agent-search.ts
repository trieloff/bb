import { serializePromptDraftStorage } from "@bb/client-core";
import {
  compareReasoningLevels,
  PERSONAL_PROJECT_ID,
  permissionModeRank,
  type PermissionMode,
  type ReasoningLevel,
} from "@bb/domain";
import type { CreateThreadRequest, ProviderCommand } from "@bb/server-contract";
import { createBody, type CreateQuestion } from "./prompt.js";

const SKILL = "bb-cli";
const LONGEST_TITLE = 60;

const TASK = `The search box didn't have it. Look in:
- threads, archived ones too, and their messages: \`bb thread search\`, \`bb thread list --include-archived\`
- pull requests and issues: \`bb decisions search\` if there is one, or else \`gh search\`
- files in the folders of the projects: \`bb project list\`

Try other words and spellings as well. Only look, and change nothing. Answer briefly with links to what fits best, the best first, or say that you didn't find it.`;

interface AgentSearchQuestion {
  words: string;
  limits: string[];
  providerId: string;
  execution: CreateQuestion["execution"];
  permissionMode: PermissionMode | null;
  efforts: ReasoningLevel[];
  triggers: string[];
  commands: ProviderCommand[];
}

function skillFor({ triggers, commands }: AgentSearchQuestion) {
  const trigger = triggers.find((one) => one === "/" || one === "$");
  const skill = commands.find(
    ({ name, source }) => name === SKILL && source === "skill",
  );
  if (trigger === undefined || skill === undefined) return null;
  const { name, source, origin, argumentHint } = skill;
  return {
    text: `${trigger}${name}`,
    resource: {
      kind: "command" as const,
      trigger,
      name,
      source,
      origin,
      label: name,
      argumentHint,
    },
  };
}

export function agentSearchBody(json: string): string | null {
  const question = JSON.parse(json) as AgentSearchQuestion;
  const { execution, permissionMode, providerId, limits } = question;
  const words = question.words.trim();
  if (words === "") return null;
  const isTooFree =
    permissionMode !== null &&
    permissionModeRank(execution.permissionMode) >
      permissionModeRank(permissionMode);
  if (isTooFree) return null;
  const skill = skillFor(question);
  const text = [
    `${skill === null ? "" : `${skill.text} `}Find this in bb: “${words}”`,
    ...(limits.length === 0 ? [] : [`Look first ${limits.join(", ")}.`]),
    TASK,
  ].join("\n\n");
  const [lowest] = [...question.efforts].sort(compareReasoningLevels);
  const body = createBody(
    JSON.stringify({
      draft:
        serializePromptDraftStorage({
          text,
          mentions:
            skill === null
              ? []
              : [
                  {
                    start: 0,
                    end: skill.text.length,
                    resource: skill.resource,
                  },
                ],
          attachments: [],
        }) ?? "",
      projectId: PERSONAL_PROJECT_ID,
      providerId,
      execution: {
        ...execution,
        reasoningLevel: lowest ?? execution.reasoningLevel,
      },
      chosen: {
        providerId,
        model: execution.model,
        ...(lowest === undefined ? {} : { reasoningLevel: lowest }),
        ...(permissionMode === null
          ? {}
          : { permissionMode: execution.permissionMode }),
      },
      environment: { type: "project-default" },
      sendAt: null,
    } satisfies CreateQuestion),
  );
  if (body === null) return null;
  return JSON.stringify({
    ...(JSON.parse(body) as CreateThreadRequest),
    origin: "sdk",
    title: `Find “${words.length > LONGEST_TITLE ? `${words.slice(0, LONGEST_TITLE - 1)}…` : words}”`,
  } satisfies CreateThreadRequest);
}
