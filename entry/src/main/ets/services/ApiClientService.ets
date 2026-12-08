import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsService, ApiConfig } from '../utils/SettingsService';
import { AgentPreferenceService } from './AgentPreferenceService';

const DOMAIN = 0x0004;
const TAG = 'ApiClientService';

/**
 * 单条消息分析结果
 */
export interface MessageAnalysis {
  index: number;
  category: string;
  summary: string;
  actionItem: string;
  dueTime: string;
  /** R24：地点。模型未给出时为 undefined，调用方必须兜底成空串 */
  location?: string;
  /** R25：人物。同 location 口径 */
  person?: string;
  confidence: number;
}

/**
 * R25：大模型 JSON 的**原始形状**（字段名与 prompt 契约一字不差）。
 *
 * 为什么要单独一份：prompt 要求模型输出 title/time/location/person/summary 五个字段，
 * 而内部模型（MessageAnalysis）沿用 actionItem/dueTime 命名。
 * 先在原始形状上做「字段是否齐全」的强校验，再映射到内部模型——
 * 这样校验针对的就是模型真正吐出来的东西，不会因为内部字段名不同而漏检。
 */
interface RawAnalysisItem {
  index: number;
  category: string;
  title: string;
  time: string;
  location: string;
  person: string;
  summary: string;
  confidence: number;
}

interface RawAnalysisWrapper {
  results: RawAnalysisItem[];
}

interface ChatMessage {
  role: string;
  content: string;
}

interface ResponseFormat {
  type: string;
}

interface ChatCompletionRequest {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  response_format: ResponseFormat;
}

interface ChatCompletionResponse {
  choices: Array<Record<string, Record<string, string>>>;
}

/**
 * 解析后的分析结果包装（R25 起改用 RawAnalysisWrapper，保留此类型以兼容历史调用面）
 */
interface AnalysisResultWrapper {
  results: MessageAnalysis[];
}

interface HttpRequestOptions {
  method: http.RequestMethod;
  header: Record<string, string>;
  extraData: string;
  connectTimeout: number;
  readTimeout: number;
}

/** C17：测试请求的最小报文结构（ArkTS 要求显式类型，禁止不可推断的字面量） */
interface TestChatMessage {
  role: string;
  content: string;
}

interface TestChatRequest {
  model: string;
  messages: TestChatMessage[];
  max_tokens: number;
}

/** C17（R17-B）：真实连通性测试结果，category 用于区分失败原因 */
export interface ApiTestResult {
  ok: boolean;
  category: string;
  message: string;
  httpStatus: number;
}

/** R22：通用对话补全结果（AI 拆解 / RAG 问答共用）。source: api | not_configured | error */
export interface ChatCompleteResult {
  ok: boolean;
  text: string;
  source: string;
  error: string;
  httpStatus: number;
}

interface PlainChatRequest {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  max_tokens: number;
}

/** R24：流式选项（ArkTS 禁止匿名对象字面量，必须显式声明） */
interface StreamOptions {
  include_usage: boolean;
}

/** R24：流式请求体——在 PlainChatRequest 基础上加 stream 与 stream_options */
interface StreamChatRequest {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  max_tokens: number;
  stream: boolean;
  /** 智谱/OpenAI 兼容：让最后一帧带上 usage，便于统计（不保证所有端点都支持） */
  stream_options: StreamOptions;
}

/** R24：SSE 增量包结构（只声明用到的字段，其余忽略） */
interface StreamDelta {
  content?: string;
  reasoning_content?: string;
}

interface StreamChoice {
  delta?: StreamDelta;
}

interface StreamChunk {
  choices?: StreamChoice[];
}

/** R24：流式回调句柄。onDelta 可能高频触发（每帧一次），调用方需自行节流。 */
export interface StreamHandlers {
  /** 收到一段增量正文 */
  onDelta: (delta: string) => void;
  /** 正常结束，full 为拼接后的完整正文 */
  onDone: (full: string, httpStatus: number) => void;
  /** 出错（含未配置、网络失败、HTTP 非 2xx、全空内容） */
  onError: (error: string, httpStatus: number) => void;
}

export class ApiClientService {
  private settings: SettingsService = SettingsService.getInstance();

  /**
   * 批量分析消息
   */
  async analyzeMessages(messages: string[]): Promise<MessageAnalysis[]> {
    const config: ApiConfig = await this.settings.getApiConfig();

    if (!config.enabled || !config.apiKey) {
      hilog.info(DOMAIN, TAG, 'API not configured, skip');
      return [];
    }

    const prompt = this.buildPrompt(messages);

    try {
      const result: string = await this.callChatCompletion(config, prompt);
      return this.parseAnalysisResult(result);
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'API call failed: %{public}s', JSON.stringify(error));
      return [];
    }
  }

  /**
   * 调用OpenAI兼容Chat Completion接口
   */
  /**
   * C17（R17-B）：真实 HTTP 连通性测试。
   * 向 {baseUrl}/chat/completions 发一次最小请求，按结果分类：
   * not_configured / network / timeout / auth / model / http / format / ok
   * 安全：不打印、不返回 API Key。
   */
  async testConnection(config: ApiConfig): Promise<ApiTestResult> {
    const baseUrl: string = (config.baseUrl ?? '').trim();
    const apiKey: string = (config.apiKey ?? '').trim();
    if (baseUrl.length === 0 || apiKey.length === 0) {
      return { ok: false, category: 'not_configured', message: '未配置：请填写 API 地址与 Key', httpStatus: 0 };
    }
    const url: string = baseUrl.replace(/\/+$/, '') + '/chat/completions';
    const ping: TestChatMessage = { role: 'user', content: 'ping' };
    const payload: TestChatRequest = { model: config.model, messages: [ping], max_tokens: 1 };
    const body: string = JSON.stringify(payload);
    const httpRequest = http.createHttp();
    return new Promise<ApiTestResult>((resolve: (r: ApiTestResult) => void) => {
      const options: HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + apiKey
        },
        extraData: body,
        // R24（实机 D2 回灌）：原 8s/10s 在真机 + 弱网下必然误报超时——
        // 这条「测试连接」发的是**真实 chat completion**，GLM-4.5-Flash 首 token
        // 实测 2–8s，加 TLS 握手很容易越过 10s，于是「网络明明通」却报请求超时。
        // 平板 MatePad 上连续复现，已在此放宽。
        connectTimeout: 15000,
        readTimeout: 30000
      };
      httpRequest.request(url, options, (err: Error, data: http.HttpResponse) => {
        if (err) {
          const msg: string = String(err.message ?? err);
          httpRequest.destroy();
          const isTimeout: boolean = msg.toLowerCase().indexOf('timeout') >= 0 || msg.indexOf('2300028') >= 0;
          resolve({
            ok: false,
            category: isTimeout ? 'timeout' : 'network',
            message: (isTimeout ? '请求超时（可能是模型响应慢，不一定是断网）：' : '网络连接失败：') + msg,
            httpStatus: 0
          });
          return;
        }
        const code: number = data.responseCode;
        const raw: string = typeof data.result === 'string' ? data.result : '';
        httpRequest.destroy();
        if (code === 401 || code === 403) {
          resolve({ ok: false, category: 'auth', message: '认证失败（HTTP ' + code + '）：Key 无效或无权限', httpStatus: code });
          return;
        }
        if (code === 404 || (code === 400 && raw.toLowerCase().indexOf('model') >= 0)) {
          resolve({ ok: false, category: 'model', message: '模型或接口不存在（HTTP ' + code + '）：请检查 Base URL 与模型名', httpStatus: code });
          return;
        }
        if (code < 200 || code >= 300) {
          resolve({ ok: false, category: 'http', message: 'HTTP ' + code + '：' + raw.substring(0, 120), httpStatus: code });
          return;
        }
        try {
          const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
          const choices: Object = parsed.choices as Object;
          if (!choices) {
            resolve({ ok: false, category: 'format', message: '响应格式异常：缺少 choices 字段', httpStatus: code });
            return;
          }
          resolve({ ok: true, category: 'ok', message: '连接成功（HTTP ' + code + '）', httpStatus: code });
        } catch (e) {
          resolve({ ok: false, category: 'format', message: '响应不是合法 JSON', httpStatus: code });
        }
      });
    });
  }

  /**
   * R22：通用对话补全（真实 HTTP 到配置的 OpenAI 兼容端点，智谱 GLM 同协议）。
   * 不做 JSON 约束、不吞异常：失败时把 httpStatus/错误原文带回，由调用方决定是否本地兜底。
   * 安全：不打印、不返回 API Key。
   */
  async chatComplete(system: string, user: string, maxTokens: number = 512): Promise<ChatCompleteResult> {
    const config: ApiConfig = await this.settings.getApiConfig();
    const baseUrl: string = (config.baseUrl ?? '').trim();
    const apiKey: string = (config.apiKey ?? '').trim();
    if (baseUrl.length === 0 || apiKey.length === 0 || !config.enabled) {
      hilog.info(DOMAIN, TAG, 'chatComplete: API not configured');
      return { ok: false, text: '', source: 'not_configured', error: '未配置 API 地址或 Key', httpStatus: 0 };
    }
    const url: string = baseUrl.replace(/\/+$/, '') + '/chat/completions';
    const messages: ChatMessage[] = [
      { role: 'system', content: system },
      { role: 'user', content: user }
    ];
    const requestBody: PlainChatRequest = {
      model: config.model,
      messages: messages,
      temperature: 0.4,
      max_tokens: maxTokens
    };
    const body: string = JSON.stringify(requestBody);
    hilog.info(DOMAIN, TAG, 'chatComplete POST %{public}s model=%{public}s userLen=%{public}d',
      url, config.model, user.length);
    const httpRequest = http.createHttp();
    return new Promise<ChatCompleteResult>((resolve: (r: ChatCompleteResult) => void) => {
      const options: HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + apiKey
        },
        extraData: body,
        connectTimeout: 10000,
        readTimeout: 45000
      };
      httpRequest.request(url, options, (err: Error, data: http.HttpResponse) => {
        httpRequest.destroy();
        if (err) {
          const msg: string = String(err.message ?? err);
          hilog.error(DOMAIN, TAG, 'chatComplete network fail: %{public}s', msg);
          resolve({ ok: false, text: '', source: 'error', error: '网络失败：' + msg, httpStatus: 0 });
          return;
        }
        const code: number = data.responseCode;
        const raw: string = typeof data.result === 'string' ? data.result : '';
        if (code < 200 || code >= 300) {
          hilog.error(DOMAIN, TAG, 'chatComplete HTTP %{public}d: %{public}s', String(code), raw.substring(0, 200));
          resolve({
            ok: false, text: '', source: 'error',
            error: 'HTTP ' + code + '：' + raw.substring(0, 120), httpStatus: code
          });
          return;
        }
        try {
          const responseObj: ChatCompletionResponse = JSON.parse(raw) as ChatCompletionResponse;
          // R22-FINAL v2：推理型模型（如 LongCat-2.0）在 max_tokens 偏小时把输出全部
          // 花在 reasoning_content 上，content 为 null/缺省 —— 旧代码 content.length
          // 直接抛 TypeError 被误报成「响应不是合法 JSON」。这里安全取值并回退
          // reasoning_content，两者皆空时给出诚实错误。
          const msgMap: Record<string, string> = responseObj.choices[0].message;
          const content: string = (msgMap.content ?? msgMap.reasoning_content ?? '');
          if (content.length === 0) {
            hilog.error(DOMAIN, TAG, 'chatComplete empty content, raw=%{public}s', raw.substring(0, 200));
            resolve({
              ok: false, text: '', source: 'error',
              error: '模型返回空内容（可能被 max_tokens 截断）', httpStatus: code
            });
            return;
          }
          hilog.info(DOMAIN, TAG, 'chatComplete ok, len=%{public}d', content.length);
          resolve({ ok: true, text: content, source: 'api', error: '', httpStatus: code });
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'chatComplete parse fail: %{public}s', raw.substring(0, 200));
          resolve({ ok: false, text: '', source: 'error', error: '响应不是合法 JSON', httpStatus: code });
        }
      });
    });
  }

  /**
   * R24：流式对话补全（SSE / 打字机）。
   *
   * 为什么不用 `request()`：它会等整个响应体收完才回调，用户要空等 3–26 秒
   * （实测智谱 GLM-4.5-Flash 延迟区间）；流式让首字在 1 秒内出现。
   *
   * ⚠️ 三个必须踩对的坑（本项目实测）：
   *  1) **中文跨 chunk 截断**：`dataReceive` 给的 ArrayBuffer 边界由 TCP 决定，
   *     一个汉字占 3 字节，很可能被切成两半。所以**绝不能**逐帧 `TextDecoder`
   *     解码——必须先按字节累积，找到 `\n\n`（0x0A 0x0A）事件边界，
   *     再对**完整块**解码。SSE 的 `\n` 是 ASCII，不会出现在 UTF-8 多字节
   *     序列中间，因此按边界切出来的块一定是合法 UTF-8。
   *  2) **单帧可能含多个事件**：服务端可把多个 `data:` 事件塞进一次回调，
   *     也可能一个事件跨多次回调。按边界切 + 保留残块两者兼顾。
   *  3) **`[DONE]` 不是 JSON**：必须显式跳过，否则 JSON.parse 抛错。
   *
   * 安全：不打印、不返回 API Key。
   */
  async chatCompleteStream(system: string, user: string, maxTokens: number,
    handlers: StreamHandlers): Promise<void> {
    const config: ApiConfig = await this.settings.getApiConfig();
    const baseUrl: string = (config.baseUrl ?? '').trim();
    const apiKey: string = (config.apiKey ?? '').trim();
    if (baseUrl.length === 0 || apiKey.length === 0 || !config.enabled) {
      hilog.info(DOMAIN, TAG, 'chatCompleteStream: API not configured');
      handlers.onError('未配置 API 地址或 Key', 0);
      return;
    }
    const url: string = baseUrl.replace(/\/+$/, '') + '/chat/completions';
    const messages: ChatMessage[] = [
      { role: 'system', content: system },
      { role: 'user', content: user }
    ];
    const streamOpts: StreamOptions = { include_usage: true };
    const requestBody: StreamChatRequest = {
      model: config.model,
      messages: messages,
      temperature: 0.4,
      max_tokens: maxTokens,
      stream: true,
      stream_options: streamOpts
    };
    const body: string = JSON.stringify(requestBody);
    hilog.info(DOMAIN, TAG, 'chatCompleteStream POST %{public}s model=%{public}s userLen=%{public}d',
      url, config.model, user.length);

    const httpRequest = http.createHttp();
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    // 尚未凑成完整事件的原始字节（跨帧残块）
    let pending: Uint8Array = new Uint8Array(0);
    let full: string = '';
    let httpStatus: number = 0;
    let finished: boolean = false;
    /** R24：增量帧计数——用于证明「真的是流式」（一帧都没收到就退化成一次性） */
    let deltaFrames: number = 0;

    const settleError = (msg: string): void => {
      if (finished) {
        return;
      }
      finished = true;
      try {
        httpRequest.off('dataReceive');
        httpRequest.off('dataEnd');
      } catch (e) {
        // 未注册的事件 off 会抛，忽略
      }
      httpRequest.destroy();
      handlers.onError(msg, httpStatus);
    };

    const settleDone = (): void => {
      if (finished) {
        return;
      }
      finished = true;
      try {
        httpRequest.off('dataReceive');
        httpRequest.off('dataEnd');
      } catch (e) {
        // 同上
      }
      httpRequest.destroy();
      handlers.onDone(full, httpStatus);
    };

    /** 处理一个「已按 \n\n 切开的完整事件块」 */
    const handleBlock = (block: string): void => {
      const lines: string[] = block.split('\n');
      for (let i = 0; i < lines.length; i++) {
        const raw: string = lines[i].trim();
        if (raw.length === 0 || raw.startsWith(':')) {
          continue; // 空行 / SSE 心跳注释
        }
        if (!raw.startsWith('data:')) {
          continue; // event: / id: / retry: 等字段本场景不用
        }
        const payload: string = raw.substring(5).trim();
        if (payload.length === 0 || payload === '[DONE]') {
          continue;
        }
        try {
          const chunk: StreamChunk = JSON.parse(payload) as StreamChunk;
          if (!chunk.choices || chunk.choices.length === 0) {
            continue;
          }
          const delta: StreamDelta | undefined = chunk.choices[0].delta;
          if (delta === undefined || delta === null) {
            continue;
          }
          // 只取 content；reasoning_content 是推理过程，不展示给用户
          const piece: string | undefined = delta.content;
          if (piece !== undefined && piece !== null && piece.length > 0) {
            full = full + piece;
            deltaFrames = deltaFrames + 1;
            handlers.onDelta(piece);
          }
        } catch (e) {
          // 单帧坏数据不终止整个流：记录后跳过，让后续帧继续
          hilog.warn(DOMAIN, TAG, 'stream chunk parse fail, len=%{public}d', payload.length);
        }
      }
    };

    /** 把新到的字节并入缓冲，切出所有完整事件块 */
    const feed = (incoming: Uint8Array): void => {
      const merged: Uint8Array = new Uint8Array(pending.length + incoming.length);
      merged.set(pending, 0);
      merged.set(incoming, pending.length);
      let start: number = 0;
      let i: number = 0;
      while (i + 1 < merged.length) {
        if (merged[i] === 0x0A && merged[i + 1] === 0x0A) {
          const blockBytes: Uint8Array = merged.subarray(start, i);
          // 块已按 ASCII 换行切开，块内必为完整 UTF-8 序列，可安全整体解码
          handleBlock(decoder.decodeToString(blockBytes));
          start = i + 2;
          i = start;
          continue;
        }
        i = i + 1;
      }
      // 残留（未遇到 \n\n 的尾巴）留到下一帧
      pending = merged.subarray(start);
    };

    httpRequest.on('dataReceive', (data: ArrayBuffer) => {
      try {
        feed(new Uint8Array(data));
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'stream feed fail: %{public}s', String(e));
        settleError('流式数据处理失败：' + String(e));
      }
    });

    httpRequest.on('dataEnd', () => {
      // 兜底：若最后一帧没有以 \n\n 结尾，把残留块也处理掉
      if (pending.length > 0) {
        try {
          handleBlock(decoder.decodeToString(pending));
        } catch (e) {
          hilog.warn(DOMAIN, TAG, 'stream tail decode fail');
        }
        pending = new Uint8Array(0);
      }
      if (full.length === 0) {
        settleError('模型返回空内容（流式无增量）');
        return;
      }
      hilog.info(DOMAIN, TAG, 'chatCompleteStream done, len=%{public}d deltaFrames=%{public}d',
        full.length, deltaFrames);
      settleDone();
    });

    const options: HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: {
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'Authorization': 'Bearer ' + apiKey
      },
      extraData: body,
      connectTimeout: 15000,
      // 流式是长连接：读超时按「两帧之间的最大间隔」算，给足模型思考时间
      readTimeout: 60000
    };

    httpRequest.requestInStream(url, options, (err, code: number) => {
      httpStatus = code;
      if (err) {
        const msg: string = String(err.message ?? err);
        hilog.error(DOMAIN, TAG, 'stream request fail: %{public}s', msg);
        settleError('网络失败：' + msg);
        return;
      }
      if (code < 200 || code >= 300) {
        hilog.error(DOMAIN, TAG, 'stream HTTP %{public}d', String(code));
        settleError('HTTP ' + code);
      }
      // 2xx：等 dataEnd 收尾，这里不做任何事
    });
  }

  private async callChatCompletion(config: ApiConfig, prompt: string): Promise<string> {
    const httpRequest = http.createHttp();
    const url = config.baseUrl + '/chat/completions';

    // R25：System Prompt 升级为「硬约束契约」——字段名、字数上限、空值规则、反例全写明。
    // R19-3 轻量级 RAG：用户自定义偏好作为附加规则拼在契约之后（不覆盖契约）。
    const userPref: string = AgentPreferenceService.getInstance().getExtractPrefSync();
    let systemContent: string = ApiClientService.EXTRACT_SYSTEM_PROMPT;
    if (userPref.length > 0) {
      systemContent = systemContent + '\n【用户自定义偏好规则，必须优先遵守】\n' + userPref;
    }
    hilog.info(DOMAIN, TAG, 'system prompt (len=%{public}d): %{public}s', systemContent.length, systemContent);
    const messages: ChatMessage[] = [
      {
        role: 'system',
        content: systemContent
      },
      {
        role: 'user',
        content: prompt
      }
    ];

    const requestBody: ChatCompletionRequest = {
      model: config.model,
      messages: messages,
      // R25：温度压到 0.2 —— 结构性任务上模型越"发散"，越容易加寒暄/自创字段。
      // 0.2 在智谱 GLM-4.5-Flash 与 LongCat 上实测都能稳定输出单 JSON 对象。
      temperature: 0.2,
      response_format: { type: 'json_object' }
    };

    const body: string = JSON.stringify(requestBody);

    return new Promise<string>((resolve, reject) => {
      const options: HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + config.apiKey
        },
        extraData: body,
        connectTimeout: 10000,
        readTimeout: 30000
      };
      httpRequest.request(
        url,
        options,
        (err, data) => {
          httpRequest.destroy();
          if (err) {
            reject(err);
            return;
          }
          if (data.responseCode !== 200) {
            reject(new Error('HTTP ' + data.responseCode + ': ' + data.result));
            return;
          }

          // 解析放在 try 内：回调里抛出的异常不会被 Promise 捕获，会导致调用方永久挂起
          try {
            const responseObj: ChatCompletionResponse = JSON.parse(data.result as string) as ChatCompletionResponse;
            const content: string = responseObj.choices[0].message.content;
            resolve(content);
          } catch (parseError) {
            reject(new Error('响应解析失败: ' + String(parseError)));
          }
        }
      );
    });
  }

  /**
   * R25：待办提炼的 System Prompt。
   *
   * 之前「AI 原封不动搬运原文」的两个成因，这里都要堵死：
   *   ① System Prompt 太弱（只说"你是提炼助手"）→ 模型自由发挥，直接复述原文；
   *   ② 前端解析失败后把原文塞进 title 做降级 → 表面有值，实际零提炼。
   * 对策：把「输出契约」写成硬约束（字段名、字数、空值规则、反例），
   * 并在解析层做结构校验 + 搬运检测（见 AIExtractService.isLikelyCopy）。
   */
  private static readonly EXTRACT_SYSTEM_PROMPT: string =
    '你是一个高级待办提取助手。请从用户的输入中提取信息，并严格以 JSON 格式输出，不要包含 markdown 标记。' +
      'JSON 字段必须包含：\n' +
      '- title: 提炼后的核心动作或事件（限 15 字以内）。\n' +
      '- time: 提取出具体时间（如“明天下午 2 点”），若无明确时间则输出空字符串 ""。\n' +
      '- location: 提取出地点（如“会议室”），若无则输出 ""。\n' +
      '- person: 提取出相关人物（如“王工”），若无则输出 ""。\n' +
      '- summary: 基于原文提炼的一句话摘要（限 50 字以内，绝对不能直接复制原文）。\n' +
      '请务必精炼！如果输入只是无意义的聊天，请将 title 设为 "无明确待办"。\n' +
      '【硬性禁止】title 与 summary 都不得照抄原文整句；无法提炼时宁可留空或写“无明确待办”，也不要复制。\n' +
      '【输出格式】必须是单个 JSON 对象，形如 {"results":[{...}]}，不要输出任何解释文字。';

  /**
   * 构建分析Prompt
   */
  private buildPrompt(messages: string[]): string {
    const itemsText = messages.map((m: string, i: number) => `${i + 1}. ${m}`).join('\n');

    return `请分析以下群聊消息：先分类，再按字段提炼。

【分类】每条消息归入其一（category 字段）：
1. MENTION_ME - 提到我、需要我回复的消息
2. TODO - 有明确行动项的待办事项
3. IMPORTANT - 重要通知、公告、@所有人
4. IGNORE - 闲聊、无实质内容

【提炼规则】
- title：提炼后的**核心动作**，15 字以内。
  反例（照搬）：「张经理: 各位同事，本周五下午4点在第一会议室开季度复盘会，请提前准备自己的数据报表。」
  正例（提炼）：「准备季度复盘会数据报表」
- time：只写时间本身，如「本周五下午4点」；没有就 ""，不要臆造。
- location：只写地点本身，如「第一会议室」；没有就 ""。
- person：只写人物名，如「张经理」「王工」；没有就 ""。不要写「大家」「各位」这类泛指。
- summary：一句话说清「谁、要做什么」，50 字以内，不得复制原文整句。
- 确实没有待办（纯闲聊/表情/打招呼）时：title 写 "无明确待办"，time/location/person 全部 ""。

【输出】只输出 JSON，不要 markdown 代码块，不要任何解释文字：
{
  "results": [
    {
      "index": 1,
      "category": "TODO",
      "title": "准备季度复盘会数据报表",
      "time": "本周五下午4点",
      "location": "第一会议室",
      "person": "张经理",
      "summary": "张经理要求会前准备并提交数据报表",
      "confidence": 0.95
    }
  ]
}

消息列表：
${itemsText}
`;
  }

  /**
   * 从模型输出里截出 JSON 对象。
   *
   * 实测模型常见的三种越界：
   *   ① 外面裹 ```json ... ```；
   *   ② 前面来一句「好的，这是提取结果：」；
   *   ③ 末尾补一段「如需调整请告诉我」。
   * 统一以「第一个 { 到最后一个 }」为界，比按行/按正则剥围栏更鲁棒。
   */
  private extractJsonObject(content: string): string {
    let s: string = content.trim();
    if (s.length === 0) {
      return '';
    }
    s = s.replace(/^```[a-zA-Z]*\s*/, '').replace(/```$/, '').trim();
    const first: number = s.indexOf('{');
    const last: number = s.lastIndexOf('}');
    if (first < 0 || last <= first) {
      return '';
    }
    return s.substring(first, last + 1);
  }

  /** 安全取字符串字段：模型漏字段时 JSON 里是 undefined，不能直接当 string 用 */
  private readField(value: string | undefined): string {
    if (value === undefined || value === null) {
      return '';
    }
    return String(value).trim();
  }

  /**
   * 解析API返回的结果（R25：结构强校验）。
   *
   * 校验顺序：能截出 JSON → 能 parse → results 是数组 → 单条 5 字段齐全 → 映射内部模型。
   * 任何一步失败都**返回空数组**，由调用方回落到规则引擎；
   * 绝不在这里造一个「把原文当标题」的兜底值——那正是"AI 不提炼"的根源。
   */
  private parseAnalysisResult(content: string): MessageAnalysis[] {
    const jsonStr: string = this.extractJsonObject(content === undefined || content === null ? '' : content);
    if (jsonStr.length === 0) {
      hilog.error(DOMAIN, TAG, 'Parse failed: no JSON object found in model output (len=%{public}d)',
        content === undefined || content === null ? 0 : content.length);
      return [];
    }

    let wrapper: RawAnalysisWrapper;
    try {
      wrapper = JSON.parse(jsonStr) as RawAnalysisWrapper;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'Parse failed: invalid JSON: %{public}s', JSON.stringify(error));
      return [];
    }

    if (wrapper === undefined || wrapper === null || !Array.isArray(wrapper.results)) {
      hilog.error(DOMAIN, TAG, 'Parse failed: "results" is not an array');
      return [];
    }

    const knownCategories: string[] = ['MENTION_ME', 'TODO', 'IMPORTANT', 'IGNORE', 'OTHER'];
    const mapped: MessageAnalysis[] = [];
    for (let i = 0; i < wrapper.results.length; i++) {
      const raw: RawAnalysisItem = wrapper.results[i];
      if (raw === undefined || raw === null) {
        hilog.warn(DOMAIN, TAG, 'Skip item %{public}d: empty node', i + 1);
        continue;
      }
      // 5 字段契约：title / summary 是判定"有没有提炼"的主字段，缺失即判格式违约
      if (typeof raw.title !== 'string' || typeof raw.summary !== 'string') {
        hilog.warn(DOMAIN, TAG, 'Skip item %{public}d: title/summary missing or not string', i + 1);
        continue;
      }
      if (typeof raw.category !== 'string' || knownCategories.indexOf(raw.category) < 0) {
        hilog.warn(DOMAIN, TAG, 'Skip item %{public}d: invalid category', i + 1);
        continue;
      }
      // time / location / person 允许模型省略，统一兜底为空串（UI 侧按空串隐藏该行）
      if (typeof raw.time !== 'string' || typeof raw.location !== 'string' || typeof raw.person !== 'string') {
        hilog.warn(DOMAIN, TAG, 'Item %{public}d: time/location/person not string, coerce to empty', i + 1);
      }

      const confidence: number = typeof raw.confidence === 'number' ? raw.confidence : 0.6;
      const item: MessageAnalysis = {
        index: typeof raw.index === 'number' ? raw.index : i + 1,
        category: raw.category,
        summary: this.readField(raw.summary),
        // R25：prompt 契约字段 title 直接落到内部 actionItem（列表/详情都用它）
        actionItem: this.readField(raw.title),
        dueTime: this.readField(raw.time),
        location: this.readField(raw.location),
        person: this.readField(raw.person),
        confidence: confidence
      };
      mapped.push(item);
    }

    hilog.info(DOMAIN, TAG, 'Parse ok: %{public}d/%{public}d items valid',
      mapped.length, wrapper.results.length);
    return mapped;
  }
}
