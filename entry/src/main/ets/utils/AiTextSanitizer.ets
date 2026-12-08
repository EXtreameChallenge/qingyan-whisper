/**
 * R36：大模型返回文本清洗（单一来源）
 *
 * 背景（用户 2026-11-17 反馈）：洞察页「AI 洞察」卡片把模型返回的
 * `{"summary":"...","title":"..."}` 原样渲染到 Text 里，正文出现一整段 JSON。
 *
 * 三层防线（本文件负责第 2 层，第 1 层是 prompt 约束，第 3 层是渲染前兜底）：
 *   1. prompt 明确「只输出纯文本，不要 JSON / Markdown」；
 *   2. 本文件：围栏剥离 → JSON 截取 → JSON.parse → 取自然语言字段 →
 *      失败返回 ok=false，由调用方降级为本地规则文案；
 *   3. 渲染层：仍以 `{` / `[` 开头的字符串一律不显示，改显示异常提示。
 *
 * 为什么集中在这里：`extractJsonArray` 原先私有在 TodoDetail、
 * `extractJsonObject` 私有在 ApiClientService，第三处再抄一份必然分叉。
 */

/** 清洗结果：ok=false 表示"拿不到可读正文"，调用方必须走降级 */
export interface SanitizedText {
  ok: boolean;
  text: string;
}

/** 自然语言字段优先级（覆盖本项目已见过的模型输出形态） */
const TEXT_HINTS: string[] = [
  'summary', 'text', 'content', 'title', 'insight', 'advice',
  'suggestion', 'answer', 'reply', 'message', 'conclusion', 'description'
];

/** 常见包装容器：模型习惯把正文包一层 */
const CONTAINER_KEYS: string[] = [
  'data', 'result', 'results', 'insight', 'insights', 'payload',
  'output', 'items', 'list', 'choices', 'response'
];

/** 剥掉 ```json ... ``` 围栏，保留正文 */
export function stripCodeFence(raw: string): string {
  if (raw === undefined || raw === null) {
    return '';
  }
  let text: string = raw;
  const fenceStart: number = text.indexOf('```');
  if (fenceStart >= 0) {
    let body: string = text.substring(fenceStart + 3);
    // 去掉围栏语言标记（json / JSON / javascript …）到首个换行
    const nl: number = body.indexOf('\n');
    if (nl >= 0 && nl <= 12) {
      body = body.substring(nl + 1);
    }
    const fenceEnd: number = body.lastIndexOf('```');
    if (fenceEnd >= 0) {
      body = body.substring(0, fenceEnd);
    }
    text = body;
  }
  return text.trim();
}

/** 取第一个 `[` 到最后一个 `]`（容忍 JSON 前后夹带的解释性废话） */
export function extractJsonArray(raw: string): string {
  const start: number = raw.indexOf('[');
  const end: number = raw.lastIndexOf(']');
  if (start < 0 || end <= start) {
    return '';
  }
  return raw.substring(start, end + 1);
}

/** 取第一个 `{` 到最后一个 `}` */
export function extractJsonObject(raw: string): string {
  const start: number = raw.indexOf('{');
  const end: number = raw.lastIndexOf('}');
  if (start < 0 || end <= start) {
    return '';
  }
  return raw.substring(start, end + 1);
}

/** 是否"看起来像 JSON"——渲染前的最后一道闸门用 */
export function looksLikeJson(raw: string): boolean {
  if (raw === undefined || raw === null) {
    return false;
  }
  const t: string = stripCodeFence(raw).trim();
  if (t.length === 0) {
    return false;
  }
  const head: string = t.charAt(0);
  if (head === '{' || head === '[') {
    return true;
  }
  if (t.indexOf('```json') >= 0 || t.indexOf('```JSON') >= 0) {
    return true;
  }
  // 中段夹带 JSON 也算（模型常见："好的，以下是洞察：{...}"）
  return containsJsonBlob(t);
}

/**
 * 文本里是否夹带一段"像 JSON 的块"。
 * 判定刻意保守：必须成对出现且长度 > 12，避免把 "参考 {1}" 这种正常句子误杀。
 */
function containsJsonBlob(text: string): boolean {
  const ob: number = text.indexOf('{');
  const oe: number = text.lastIndexOf('}');
  if (ob >= 0 && oe - ob > 12) {
    return true;
  }
  const ab: number = text.indexOf('[');
  const ae: number = text.lastIndexOf(']');
  return ab >= 0 && ae - ab > 12;
}

/** 去掉包裹引号与「洞察：」这类前缀标签 */
function stripLeadingLabel(text: string): string {
  let t: string = text.trim();
  t = t.replace(/^["“「『']+/, '');
  t = t.replace(/["”」』']+$/, '');
  t = t.replace(/^(洞察|结论|建议|摘要|回答|总结|分析|AI)\s*[:：]\s*/, '');
  return t.trim();
}

/** 从任意 JSON 节点里捞出第一段可读自然语言 */
function pickText(node: Object, hints: string[]): string {
  if (node === undefined || node === null) {
    return '';
  }
  if (typeof node === 'string') {
    return stripLeadingLabel(node as string);
  }
  if (Array.isArray(node)) {
    const arr: Object[] = node as Object[];
    for (let i = 0; i < arr.length; i++) {
      const t: string = pickText(arr[i], hints);
      if (t.length > 0) {
        return t;
      }
    }
    return '';
  }
  const rec: Record<string, Object> = node as Record<string, Object>;
  for (let i = 0; i < hints.length; i++) {
    const v: Object | undefined = rec[hints[i]];
    if (typeof v === 'string') {
      const s: string = stripLeadingLabel(v as string);
      if (s.length > 0) {
        return s;
      }
    }
  }
  for (let i = 0; i < CONTAINER_KEYS.length; i++) {
    const v: Object | undefined = rec[CONTAINER_KEYS[i]];
    if (v !== undefined && v !== null && typeof v === 'object') {
      const t: string = pickText(v, hints);
      if (t.length > 0) {
        return t;
      }
    }
  }
  return '';
}

/**
 * 主入口：把模型原始返回变成可直接渲染的中文正文。
 * - 纯文本 → 原样（去掉引号/标签）；
 * - JSON   → 解析后取 summary/title/... ；
 * - 解析失败 / 取不到字段 → ok=false（**绝不把原始 JSON 交回 UI**）。
 */
export function sanitizeAiText(raw: string, hints: string[] = TEXT_HINTS): SanitizedText {
  const plain: string = stripCodeFence(raw).trim();
  if (plain.length === 0) {
    return { ok: false, text: '' };
  }
  const head: string = plain.charAt(0);
  if (head !== '{' && head !== '[') {
    // 纯文本，但可能中段夹带 JSON（"好的，以下是洞察：{...}"）——优先把可读字段捞出来
    const embedded: string = tryParseBlob(plain, hints);
    if (embedded.length > 0) {
      return { ok: true, text: embedded };
    }
    if (containsJsonBlob(plain)) {
      // 夹带 JSON 又解析不出可读字段：宁可不显示，也不把原始结构漏到界面
      return { ok: false, text: '' };
    }
    const clean: string = stripLeadingLabel(plain);
    return clean.length > 0 ? { ok: true, text: clean } : { ok: false, text: '' };
  }
  const text: string = tryParseBlob(plain, hints);
  return text.length > 0 ? { ok: true, text: text } : { ok: false, text: '' };
}

/**
 * 尝试从一段文本里截出 JSON（对象优先、其次数组），解析后取自然语言字段。
 * 失败一律返回空串——调用方据此降级，**绝不回传原始 JSON**。
 */
function tryParseBlob(raw: string, hints: string[]): string {
  const candidates: string[] = [];
  const obj: string = extractJsonObject(raw);
  if (obj.length > 0) {
    candidates.push(obj);
  }
  const arr: string = extractJsonArray(raw);
  if (arr.length > 0) {
    candidates.push(arr);
  }
  for (let i = 0; i < candidates.length; i++) {
    try {
      const parsed: Object = JSON.parse(candidates[i]) as Object;
      const text: string = pickText(parsed, hints);
      if (text.length > 0) {
        return text;
      }
    } catch (error) {
      // 换下一个候选（数组 / 对象）
    }
  }
  return '';
}
