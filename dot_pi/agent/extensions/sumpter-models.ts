/**
 * Sumpter 动态思考级别同步扩展
 *
 * 职责拆权（避免手写 models.json 与网关能力漂移，同时不破坏 chezmoi 加密管理）：
 * - models.json（只读）保留策划后的模型清单与手调策略：api、baseUrl、headers、
 *   contextWindow、maxTokens、cost/tiers、compat、input 以及 modelOverrides。
 * - 本扩展启动时零阻塞加载（models.json + 独立缓存 ~/.pi/agent/sumpter-models-cache.json），
 *   并在 Pi 触发 refreshModels 时请求 Sumpter `/v1/models`，用网关实时上报的
 *   `reasoning_levels` 动态生成精确的 `thinkingLevelMap`（不支持的层级显式置 null）。
 * - 永远不改写 models.json，也不直接读写 Pi 内部 models-store.json，消除 chezmoi 漂移与状态竞态。
 */

import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type {
  ExtensionAPI,
  ProviderChatModelConfig,
} from "@earendil-works/pi-coding-agent";

const PROVIDER_ID = "Sumpter";
const CACHE_FILENAME = "sumpter-models-cache.json";
const FETCH_TIMEOUT_MS = 2500;
const PI_THINKING_LEVELS = [
  "off",
  "minimal",
  "low",
  "medium",
  "high",
  "xhigh",
  "max",
] as const;

export type PiThinkingLevel = (typeof PI_THINKING_LEVELS)[number];
export type ThinkingLevelMap = Partial<Record<PiThinkingLevel, string | null>>;

export interface GatewayModelEntry {
  id?: string;
  context_window?: number;
  max_output_tokens?: number;
  reasoning_levels?: unknown;
  default_reasoning_level?: unknown;
  input_modalities?: unknown;
  output_modalities?: unknown;
  capabilities?: unknown;
}

export interface StaticModelEntry {
  id: string;
  name?: string;
  api?: string;
  baseUrl?: string;
  reasoning?: boolean;
  thinkingLevelMap?: ThinkingLevelMap;
  input?: ("text" | "image")[];
  inputLimits?: ProviderChatModelConfig["inputLimits"];
  cost?: ProviderChatModelConfig["cost"];
  promptCache?: ProviderChatModelConfig["promptCache"];
  contextWindow?: number;
  maxTokens?: number;
  samplingParams?: ProviderChatModelConfig["samplingParams"];
  samplingParamsByThinkingLevel?: ProviderChatModelConfig["samplingParamsByThinkingLevel"];
  headers?: Record<string, string>;
  compat?: ProviderChatModelConfig["compat"];
  rank?: number;
  label?: string;
}

export interface SumpterProviderSection {
  name?: string;
  baseUrl?: string;
  api?: string;
  apiKey?: string;
  headers?: Record<string, string>;
  models?: StaticModelEntry[];
}

interface CachePayload {
  fetchedAt: number;
  baseUrl: string;
  data: GatewayModelEntry[];
}

type RefreshContextLike = {
  credential?: { type?: string; key?: string };
  allowNetwork?: boolean;
  force?: boolean;
  signal?: AbortSignal;
};

function agentDir(): string {
  return process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent");
}

function readJsonFile<T>(filePath: string): T | undefined {
  if (!existsSync(filePath)) return undefined;
  try {
    const parsed = JSON.parse(readFileSync(filePath, "utf8")) as unknown;
    return parsed && typeof parsed === "object" ? (parsed as T) : undefined;
  } catch {
    return undefined;
  }
}

function positiveInt(value: unknown): number | undefined {
  return typeof value === "number" && Number.isFinite(value) && value > 0
    ? Math.floor(value)
    : undefined;
}

function resolveEnvValue(raw: string | undefined): string | undefined {
  if (!raw || raw.startsWith("!")) return undefined;
  const match = /^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$/.exec(raw);
  return match ? process.env[match[1]] : raw;
}

function resolveHeaderMap(
  rawHeaders: Record<string, string> | undefined,
): Record<string, string> {
  const out: Record<string, string> = {};
  if (!rawHeaders) return out;
  for (const [k, v] of Object.entries(rawHeaders)) {
    if (typeof v !== "string") continue;
    const resolved = resolveEnvValue(v);
    if (resolved !== undefined) out[k] = resolved;
  }
  return out;
}

export function modelsEndpointFor(baseUrl: string): string {
  const trimmed = baseUrl.replace(/\/+$/, "");
  return /\/v\d+$/i.test(trimmed) ? `${trimmed}/models` : `${trimmed}/v1/models`;
}

export function isChatGatewayModel(entry: GatewayModelEntry): boolean {
  if (typeof entry.id !== "string" || !entry.id) return false;
  if (Array.isArray(entry.output_modalities)) {
    return entry.output_modalities.includes("text");
  }
  if (Array.isArray(entry.capabilities)) {
    return entry.capabilities.includes("text");
  }
  return true;
}

/**
 * 将网关上报的 reasoning_levels 转为 Pi 的三态 thinkingLevelMap。
 * - 未返回 reasoning_levels：返回 defined=false，保留静态配置。
 * - 空数组或仅 ["none"]：返回 reasoning=false，交由 modelOverrides（如 qwen4）按需显式开启。
 * - 含真实思考等级：映射对应等级（"none" -> off:"none"），其余层级一律显式置 null，
 *   防止 Pi 对未声明的 off..high 默认放行；ultra/persistent 等非 Pi 标准名忽略。
 */
export function thinkingLevelMapFromReasoningLevels(
  reasoningLevels: unknown,
):
  | { defined: false }
  | { defined: true; reasoning: boolean; thinkingLevelMap?: ThinkingLevelMap } {
  if (!Array.isArray(reasoningLevels)) {
    return { defined: false };
  }
  const levels = new Set(
    reasoningLevels
      .filter((v): v is string => typeof v === "string")
      .map((v) => v.trim().toLowerCase())
      .filter(Boolean),
  );
  const hasReasoningLevel = [...levels].some((lvl) => lvl !== "none");
  if (!hasReasoningLevel) {
    return { defined: true, reasoning: false, thinkingLevelMap: undefined };
  }
  const map: ThinkingLevelMap = {};
  for (const level of PI_THINKING_LEVELS) {
    const upstream = level === "off" ? "none" : level;
    map[level] = levels.has(upstream) ? upstream : null;
  }
  return { defined: true, reasoning: true, thinkingLevelMap: map };
}

function normalizeStaticInput(
  staticInput: StaticModelEntry["input"],
  gatewayEntry?: GatewayModelEntry,
): ("text" | "image")[] {
  if (Array.isArray(staticInput) && staticInput.length > 0) {
    return staticInput;
  }
  if (Array.isArray(gatewayEntry?.input_modalities)) {
    const filtered = gatewayEntry.input_modalities.filter(
      (m): m is "text" | "image" => m === "text" || m === "image",
    );
    if (filtered.length > 0) return filtered;
  }
  return ["text"];
}

/**
 * 合并静态 models.json（策略与覆写源）与网关 /v1/models（思考能力源）。
 * - 当 models.json 声明了策划模型清单（models[] 非空）时，严格保持该清单，
 *   避免把网关里不可路由或非对话的冗余条目混入 /model。
 * - 手调字段（api/baseUrl/headers/contextWindow/maxTokens/cost/compat/input）
 *   始终以 models.json 为准，不被网关返回值覆盖。
 */
export function mergeSumpterCatalog(
  providerConfig: SumpterProviderSection,
  gatewayModels: readonly GatewayModelEntry[],
): ProviderChatModelConfig[] {
  const providerApi = (providerConfig.api ?? "openai-responses") as ProviderChatModelConfig["api"];
  const providerBaseUrl = providerConfig.baseUrl;
  const byId = new Map<string, GatewayModelEntry>();
  for (const gm of gatewayModels) {
    if (typeof gm.id === "string" && gm.id) {
      byId.set(gm.id, gm);
    }
  }

  const staticModels = Array.isArray(providerConfig.models)
    ? providerConfig.models
    : [];

  if (staticModels.length > 0) {
    return staticModels.map((sm) => {
      const gm = byId.get(sm.id);
      const derived = gm
        ? thinkingLevelMapFromReasoningLevels(gm.reasoning_levels)
        : ({ defined: false } as const);

      const reasoning = derived.defined
        ? derived.reasoning
        : (sm.reasoning ?? false);
      const thinkingLevelMap = derived.defined
        ? derived.thinkingLevelMap
        : sm.thinkingLevelMap;

      const out: ProviderChatModelConfig = {
        id: sm.id,
        name: sm.name ?? sm.id,
        api: (sm.api ?? providerApi) as ProviderChatModelConfig["api"],
        ...(sm.baseUrl ?? providerBaseUrl
          ? { baseUrl: sm.baseUrl ?? providerBaseUrl }
          : {}),
        reasoning,
        ...(thinkingLevelMap !== undefined ? { thinkingLevelMap } : {}),
        input: normalizeStaticInput(sm.input, gm),
        ...(sm.inputLimits !== undefined ? { inputLimits: sm.inputLimits } : {}),
        cost: sm.cost ?? { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
        ...(sm.promptCache !== undefined ? { promptCache: sm.promptCache } : {}),
        contextWindow:
          sm.contextWindow ?? positiveInt(gm?.context_window) ?? 128000,
        maxTokens:
          sm.maxTokens ?? positiveInt(gm?.max_output_tokens) ?? 16384,
        ...(sm.samplingParams !== undefined
          ? { samplingParams: sm.samplingParams }
          : {}),
        ...(sm.samplingParamsByThinkingLevel !== undefined
          ? { samplingParamsByThinkingLevel: sm.samplingParamsByThinkingLevel }
          : {}),
        ...(sm.headers !== undefined ? { headers: sm.headers } : {}),
        ...(sm.compat !== undefined ? { compat: sm.compat } : {}),
        ...(sm.rank !== undefined ? { rank: sm.rank } : {}),
        ...(sm.label !== undefined ? { label: sm.label } : {}),
      };
      return out;
    });
  }

  // 若 models.json 未写 models[]，降级为自动发现网关所有对话模型
  return gatewayModels.filter(isChatGatewayModel).map((gm) => {
    const id = String(gm.id);
    const derived = thinkingLevelMapFromReasoningLevels(gm.reasoning_levels);
    const reasoning = derived.defined ? derived.reasoning : false;
    const thinkingLevelMap = derived.defined
      ? derived.thinkingLevelMap
      : undefined;
    return {
      id,
      name: id,
      api: providerApi,
      ...(providerBaseUrl ? { baseUrl: providerBaseUrl } : {}),
      reasoning,
      ...(thinkingLevelMap !== undefined ? { thinkingLevelMap } : {}),
      input: normalizeStaticInput(undefined, gm),
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
      contextWindow: positiveInt(gm.context_window) ?? 128000,
      maxTokens: positiveInt(gm.max_output_tokens) ?? 16384,
    };
  });
}

function readSumpterConfig(dir: string): SumpterProviderSection | undefined {
  const doc = readJsonFile<{ providers?: Record<string, SumpterProviderSection> }>(
    join(dir, "models.json"),
  );
  return doc?.providers?.[PROVIDER_ID];
}

function readCache(
  dir: string,
  expectedBaseUrl?: string,
): CachePayload | undefined {
  const cached = readJsonFile<CachePayload>(join(dir, CACHE_FILENAME));
  if (!cached || !Array.isArray(cached.data)) return undefined;
  if (expectedBaseUrl && cached.baseUrl !== expectedBaseUrl) return undefined;
  return cached;
}

function writeCacheAtomic(dir: string, payload: CachePayload): void {
  const filePath = join(dir, CACHE_FILENAME);
  const tmpPath = `${filePath}.${process.pid}.tmp`;
  try {
    writeFileSync(tmpPath, `${JSON.stringify(payload, null, 2)}\n`, "utf8");
    renameSync(tmpPath, filePath);
  } catch {
    // 缓存写入失败不阻断模型使用
  }
}

async function fetchGatewayModels(
  config: SumpterProviderSection,
  apiKey: string | undefined,
  callerSignal?: AbortSignal,
): Promise<GatewayModelEntry[]> {
  if (!config.baseUrl) {
    throw new Error("Sumpter baseUrl 未配置");
  }
  const url = modelsEndpointFor(config.baseUrl);
  const headers: Record<string, string> = {
    Accept: "application/json",
    ...resolveHeaderMap(config.headers),
  };
  if (apiKey) {
    headers.Authorization = `Bearer ${apiKey}`;
  }
  const timeoutSignal = AbortSignal.timeout(FETCH_TIMEOUT_MS);
  const signal = callerSignal
    ? AbortSignal.any([callerSignal, timeoutSignal])
    : timeoutSignal;

  const res = await fetch(url, { headers, signal });
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} (${url})`);
  }
  const body = (await res.json()) as
    | { data?: GatewayModelEntry[] }
    | GatewayModelEntry[];
  const list = Array.isArray(body) ? body : body?.data;
  if (!Array.isArray(list) || list.length === 0) {
    throw new Error(`网关返回空模型列表 (${url})`);
  }
  return list;
}

export default function sumpterModelsExtension(pi: ExtensionAPI): void {
  const dir = agentDir();
  const initialConfig = readSumpterConfig(dir);
  if (!initialConfig?.baseUrl) return;

  let cachedGatewayModels: GatewayModelEntry[] =
    readCache(dir, initialConfig.baseUrl)?.data ?? [];
  let cachedBaseUrl = initialConfig.baseUrl;
  let lastSource: "cache" | "live" | "static" =
    cachedGatewayModels.length > 0 ? "cache" : "static";

  const initialModels = mergeSumpterCatalog(initialConfig, cachedGatewayModels);
  if (initialModels.length === 0) return;

  // 不传顶层 api / baseUrl，让它们始终从 models.json 实时继承；每个模型自身已带完整 api / baseUrl
  pi.registerProvider(PROVIDER_ID, {
    models: initialModels,
    refreshModels: async (context: RefreshContextLike) => {
      const latestConfig = readSumpterConfig(dir) ?? initialConfig;
      if (latestConfig.baseUrl !== cachedBaseUrl) {
        cachedGatewayModels =
          readCache(dir, latestConfig.baseUrl)?.data ?? [];
        cachedBaseUrl = latestConfig.baseUrl ?? "";
        lastSource = cachedGatewayModels.length > 0 ? "cache" : "static";
      }
      if (!context.allowNetwork) {
        const diskCache = readCache(dir, latestConfig.baseUrl);
        if (diskCache?.data?.length) {
          cachedGatewayModels = diskCache.data;
          lastSource = "cache";
        }
        return mergeSumpterCatalog(latestConfig, cachedGatewayModels);
      }

      const key =
        context.credential?.key ?? resolveEnvValue(latestConfig.apiKey);
      try {
        const live = await fetchGatewayModels(
          latestConfig,
          key,
          context.signal,
        );
        cachedGatewayModels = live;
        cachedBaseUrl = latestConfig.baseUrl ?? "";
        lastSource = "live";
        writeCacheAtomic(dir, {
          fetchedAt: Date.now(),
          baseUrl: cachedBaseUrl,
          data: live,
        });
      } catch {
        // 网关离线或请求取消时保持缓存/静态兜底，绝不清空模型列表
      }
      return mergeSumpterCatalog(latestConfig, cachedGatewayModels);
    },
  });

  pi.registerCommand("sumpter-models", {
    description: "刷新并检查 Sumpter 模型思考级别同步状态",
    handler: async (_args, ctx) => {
      const result = await ctx.modelRegistry.refresh({
        providers: [PROVIDER_ID],
        allowNetwork: true,
        force: true,
      });
      const err = result.errors.get(PROVIDER_ID);
      if (err) {
        ctx.ui.notify(
          `Sumpter 刷新失败（保留 ${lastSource} 目录）: ${err.message}`,
          "warning",
        );
        return;
      }
      const latestConfig = readSumpterConfig(dir) ?? initialConfig;
      const curatedIds = new Set(
        (latestConfig.models ?? []).map((m) => m.id),
      );
      const extraChat = cachedGatewayModels
        .filter((m) => isChatGatewayModel(m) && m.id && !curatedIds.has(m.id))
        .map((m) => m.id as string);
      const registered = ctx.modelRegistry
        .getAll()
        .filter((m) => m.provider === PROVIDER_ID);
      const extraNote =
        extraChat.length > 0
          ? `；网关另有 ${extraChat.length} 个未列入 models.json 的对话模型`
          : "";
      ctx.ui.notify(
        `Sumpter 已同步 ${registered.length} 个模型（来源: ${lastSource}）${extraNote}`,
        "info",
      );
    },
  });
}
