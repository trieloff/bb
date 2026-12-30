import {
  arePromptDraftStatesEqual,
  buildAutoFollowUpRequest,
  buildFollowUpShortcutRequest,
  buildProviderPromptActionProps,
  isPromptDraftEmpty,
  mergeUnsentPromptDraft,
  parsePromptDraftStorage,
  PERMISSION_MODE_OPTIONS,
  promptDraftToInput,
  promptInputToDraft,
  serializePromptDraftStorage,
  type FollowUpExecutionSelection,
} from "@bb/client-core";
import {
  DEFAULT_SERVICE_TIER,
  isStandardReasoningLevel,
  permissionModeRank,
  reconcileReasoningLevel,
  reconcileServiceTier,
  resolveServiceTierOptions,
  type AvailableModel,
  type PermissionMode,
  type PromptHistoryEntry,
  type ProviderInfo,
  type ReasoningLevel,
  type ServiceTier,
} from "@bb/domain";
import type {
  CreateExecutionInputSources,
  CreateThreadRequest,
  SystemExecutionOptionsResponse,
} from "@bb/server-contract";

export interface DisplayOption {
  id: string;
  title: string;
  detail: string | null;
  isDisabled: boolean;
}

interface Choices {
  model?: string;
  reasoningLevel?: ReasoningLevel;
  permissionMode?: PermissionMode;
  serviceTier?: ServiceTier;
}

export interface OptionsQuestion {
  options: SystemExecutionOptionsResponse;
  providerId: string | null;
  defaults: (Choices & { providerId?: string }) | null;
  chosen: Choices;
  isPermissionFixed: boolean;
  allowsTiers: boolean;
  isNew: boolean;
}

export interface DisplayAction {
  kind: "skills" | "plan" | "goal";
  text: string;
  isCommand: boolean;
}

export interface DisplayOptions {
  providerId: string | null;
  providers: DisplayOption[];
  model: string | null;
  models: DisplayOption[];
  moreModels: DisplayOption[];
  effort: string | null;
  efforts: DisplayOption[];
  mode: string | null;
  modes: DisplayOption[];
  tier: string | null;
  tiers: DisplayOption[];
  problem: string | null;
  choosesPlace: boolean;
  needsDetail: boolean;
  triggers: string[];
  actions: DisplayAction[];
  selection: string | null;
}

type ChosenExecution = NonNullable<FollowUpExecutionSelection>;

const EFFORTS: Record<string, string> = {
  none: "None",
  low: "Low",
  medium: "Medium",
  high: "High",
  xhigh: "Extra High",
  ultracode: "Ultracode",
  max: "Max",
  ultra: "Ultra",
};

function capitalized(word: string): string {
  return word.charAt(0).toUpperCase() + word.slice(1);
}

function effortTitle(
  effort: AvailableModel["supportedReasoningEfforts"][number],
  provider: ProviderInfo | undefined,
): string {
  const level = effort.reasoningEffort;
  const declared = provider?.reasoningLevels?.find(({ id }) => id === level);
  const title = effort.label ?? declared?.label;
  if (title !== undefined) return title;
  if (isStandardReasoningLevel(level)) return EFFORTS[level] ?? level;
  return (
    level
      .split(/[\s_-]+/u)
      .map(capitalized)
      .join(" ") || level
  );
}

function modelTitle(model: AvailableModel): string {
  return (model.displayName || model.model)
    .split("-")
    .map((part) => {
      if (part.toLowerCase() === "gpt") return "GPT";
      return /^[a-z]+$/iu.test(part) ? capitalized(part.toLowerCase()) : part;
    })
    .join("-");
}

function modelOption(model: AvailableModel): DisplayOption {
  return {
    id: model.model,
    title: modelTitle(model),
    detail: model.routeProviderLabel ?? null,
    isDisabled: false,
  };
}

function findModel(
  { models, selectedOnlyModels }: SystemExecutionOptionsResponse,
  wanted: string | undefined,
): AvailableModel | undefined {
  if (!wanted) return undefined;
  const all = [...models, ...selectedOnlyModels];
  const exact = all.find(({ model }) => model === wanted);
  if (exact !== undefined) return exact;
  const routed = all.filter(({ model }) => model.endsWith(`/${wanted}`));
  return routed.length === 1 ? routed[0] : undefined;
}

function chooseMode(
  wanted: PermissionMode,
  offered: readonly PermissionMode[],
): PermissionMode {
  if (offered.includes(wanted)) return wanted;
  if (offered.includes("auto")) return "auto";
  if (offered.includes("full")) return "full";
  return offered[0] ?? "auto";
}

function wordsFor(
  error: SystemExecutionOptionsResponse["modelLoadError"],
  provider: string,
): string | null {
  if (error === null) return null;
  switch (error.code) {
    case "auth_required":
      return `${provider} needs you to sign in.`;
    case "missing_executable":
      return `${provider} isn't installed on this machine.`;
    default:
      return `${provider}'s models couldn't be loaded.`;
  }
}

export function describeOptions(json: string): string {
  const question = JSON.parse(json) as OptionsQuestion;
  const { options, defaults, chosen } = question;
  const provider =
    options.providers.find(({ id }) => id === question.providerId) ??
    (question.providerId === null
      ? (options.providers.find(({ available }) => available) ??
        options.providers[0])
      : undefined);
  const isTouched = Object.keys(chosen).length > 0;
  const isVerified = options.modelLoadError === null;
  const isDefaultsProvider =
    defaults?.providerId === undefined || defaults.providerId === provider?.id;
  const given = isDefaultsProvider ? defaults : null;

  const isMissing =
    isVerified && findModel(options, chosen.model) === undefined;
  const usual = isMissing ? given?.model : undefined;
  const wanted = usual ?? chosen.model ?? given?.model;
  const found = findModel(options, wanted);
  const active =
    found ??
    (isVerified || !wanted
      ? (options.models.find(({ isDefault }) => isDefault) ?? options.models[0])
      : undefined);
  const model = active?.model ?? wanted ?? null;
  const isRecovery = isVerified && Boolean(wanted) && found === undefined;

  const levels = new Map(
    (active?.supportedReasoningEfforts ?? []).map((effort) => [
      effort.reasoningEffort,
      effort,
    ]),
  );
  const preferred = chosen.reasoningLevel ?? given?.reasoningLevel;
  const effort =
    levels.size === 0
      ? (preferred ?? "medium")
      : reconcileReasoningLevel(
          preferred ?? active?.defaultReasoningEffort ?? "medium",
          [...levels.keys()],
          active?.defaultReasoningEffort,
        );

  const modes = provider?.capabilities.permissionModes ?? [];
  const ceiling = permissionModeRank(options.permissionCeiling ?? "full");
  const allowed = modes.filter((mode) => permissionModeRank(mode) <= ceiling);
  const keptMode = question.isPermissionFixed
    ? defaults?.permissionMode
    : undefined;
  const mode =
    keptMode ??
    chooseMode(
      chosen.permissionMode ?? defaults?.permissionMode ?? "auto",
      allowed.length > 0 ? allowed : modes,
    );

  const hasTiers =
    question.allowsTiers && provider?.capabilities.supportsServiceTier === true;
  const tiers = hasTiers
    ? resolveServiceTierOptions({ provider, model: active })
    : [];
  const wantedTier = chosen.serviceTier ?? given?.serviceTier;
  const tier = !hasTiers
    ? undefined
    : tiers.length === 0
      ? DEFAULT_SERVICE_TIER
      : wantedTier === undefined
        ? undefined
        : reconcileServiceTier(wantedTier, tiers);

  const sources: ChosenExecution["executionInputSources"] = {
    ...(isTouched || isRecovery ? { model: "explicit" as const } : {}),
    ...(isTouched
      ? {
          ...(tier === undefined ? {} : { serviceTier: "explicit" as const }),
          reasoningLevel: "explicit" as const,
          permissionMode: "explicit" as const,
        }
      : {}),
  };
  const props = buildProviderPromptActionProps(provider?.composerActions ?? []);
  const shown = new Set(options.models.map((candidate) => candidate.model));
  const others = options.selectedOnlyModels.filter(
    (candidate) => !shown.has(candidate.model),
  );
  const listed = others.filter((candidate) => candidate.model === model);

  const described: DisplayOptions = {
    providerId: provider?.id ?? null,
    providers: options.providers.map((candidate) => ({
      id: candidate.id,
      title: candidate.displayName,
      detail: null,
      isDisabled: !candidate.available,
    })),
    model,
    models: [...listed, ...options.models].map(modelOption),
    moreModels: others
      .filter((candidate) => !listed.includes(candidate))
      .map(modelOption),
    effort,
    efforts: [...levels.values()].map((level) => ({
      id: level.reasoningEffort,
      title: effortTitle(level, provider),
      detail: null,
      isDisabled: false,
    })),
    mode,
    modes:
      question.isPermissionFixed || modes.length < 2
        ? []
        : PERMISSION_MODE_OPTIONS.filter(({ value }) =>
            modes.includes(value),
          ).map(({ value, label }) => ({
            id: value,
            title: label,
            detail: null,
            isDisabled: permissionModeRank(value) > ceiling,
          })),
    tier: tier ?? null,
    tiers:
      tiers.length === 0
        ? []
        : [
            { id: DEFAULT_SERVICE_TIER, title: "Standard", detail: null },
            ...tiers.map(({ id, label }) => ({
              id,
              title: label,
              detail: null,
            })),
          ].map((option) => ({ ...option, isDisabled: false })),
    problem: wordsFor(
      options.modelLoadError,
      provider?.displayName ?? "The agent",
    ),
    choosesPlace: provider?.placement === "server",
    needsDetail: active?.reasoningDiscovery === "unknown",
    triggers: [...props.skillsTriggers],
    actions: props.promptActions.map(({ kind, text, command }) => ({
      kind,
      text,
      isCommand: command !== undefined,
    })),
    selection:
      model === null || (defaults === null && !question.isNew)
        ? null
        : JSON.stringify({
            model,
            reasoningLevel: effort,
            permissionMode: mode,
            serviceTier: tier,
            supportsServiceTier: hasTiers,
            executionInputSources: sources,
          } satisfies ChosenExecution),
  };
  return JSON.stringify(described);
}

interface SendQuestion {
  draft: string;
  execution: ChosenExecution | null;
  steers: boolean;
  compactsFirst: boolean;
  sendAt: number | null;
}

export function sendBody(json: string): string | null {
  const { draft, execution, ...question } = JSON.parse(json) as SendQuestion;
  const input = promptDraftToInput(parsePromptDraftStorage(draft));
  if (question.steers) {
    const shortcut = buildFollowUpShortcutRequest({
      execution,
      input,
      queuedMessages: [],
      threadId: "",
    });
    if (shortcut?.kind !== "draft") return null;
    const { id: _id, ...body } = shortcut.request;
    return JSON.stringify(body);
  }
  const request = buildAutoFollowUpRequest({
    compactFirst: question.compactsFirst && question.sendAt === null,
    execution,
    input,
    threadId: "",
  });
  if (request === null) return null;
  const { id: _id, ...body } = request;
  return JSON.stringify(
    question.sendAt === null ? body : { ...body, sendAt: question.sendAt },
  );
}

export interface CreateQuestion {
  draft: string;
  projectId: string;
  providerId: string;
  execution: ChosenExecution;
  chosen: Choices & { providerId?: string };
  environment: CreateThreadRequest["environment"];
  sendAt: number | null;
}

export function createBody(json: string): string | null {
  const question = JSON.parse(json) as CreateQuestion;
  const { execution, chosen } = question;
  const input = promptDraftToInput(parsePromptDraftStorage(question.draft));
  if (input.length === 0) return null;
  const hasTier =
    execution.supportsServiceTier && Boolean(execution.serviceTier);
  const isNewMachine =
    question.environment.type === "provider" &&
    question.environment.machine?.type !== "existing";
  const sources: CreateExecutionInputSources = {
    ...(chosen.providerId === undefined ? {} : { providerId: "explicit" }),
    ...(chosen.model === undefined &&
    execution.executionInputSources.model === undefined &&
    !isNewMachine
      ? {}
      : { model: "explicit" }),
    ...(chosen.serviceTier === undefined || !hasTier
      ? {}
      : { serviceTier: "explicit" }),
    ...(chosen.reasoningLevel === undefined
      ? {}
      : { reasoningLevel: "explicit" }),
    ...(chosen.permissionMode === undefined
      ? {}
      : { permissionMode: "explicit" }),
  };
  return JSON.stringify({
    origin: "app",
    projectId: question.projectId,
    providerId: question.providerId,
    model: execution.model,
    reasoningLevel: execution.reasoningLevel,
    permissionMode: execution.permissionMode,
    ...(hasTier ? { serviceTier: execution.serviceTier } : {}),
    executionInputSources: sources,
    environment: question.environment,
    input,
    ...(question.sendAt === null ? {} : { sendAt: question.sendAt }),
  });
}

export function mergeUnsent(unsent: string, current: string): string | null {
  return serializePromptDraftStorage(
    mergeUnsentPromptDraft(
      parsePromptDraftStorage(unsent),
      parsePromptDraftStorage(current),
    ),
  );
}

export function describeHistory(json: string): string {
  const drafts = (JSON.parse(json) as PromptHistoryEntry[])
    .map(({ input }) => promptInputToDraft(input))
    .filter((draft) => !isPromptDraftEmpty(draft))
    .filter(
      (draft, index, all) =>
        index === 0 || !arePromptDraftStatesEqual(all[index - 1]!, draft),
    );
  return JSON.stringify(drafts.map(serializePromptDraftStorage));
}
