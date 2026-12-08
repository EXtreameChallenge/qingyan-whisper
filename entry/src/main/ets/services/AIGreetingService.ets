import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsService, ApiConfig } from '../utils/SettingsService';
import { sanitizeAiText, looksLikeJson, SanitizedText } from '../utils/AiTextSanitizer';

const DOMAIN = 0x0005;
const TAG = 'AIGreetingService';

/** 画报问候所需的数据快照（全部来自真实查询，不接受占位值） */
export interface GreetingStats {
  greetingWord: string;
  todoCount: number;
  mentionCount: number;
  importantCount: number;
  todayCount: number;
  completedToday: number;
  /** 形如「周五 17:00」；无明确截止时传空串 */
  dueHint: string;
}

/** 洞察页所需的数据快照 */
export interface InsightStats {
  totalLast30: number;
  busiestDayLabel: string;
  busiestDayCount: number;
  eveningShare: number;
  morningShare: number;
  afternoonShare: number;
  todoCount: number;
}

/**
 * 文案结果。
 * `source` 必须如实标注：`llm` = 真实大模型返回；`rule` = 本地规则降级。
 * 严禁把 rule 结果标成 llm（任务书「禁止伪造 AI 输出」）。
 */
export interface AiTextResult {
  text: string;
  source: string;
}

interface ChatMessage {
  role: string;
  content: string;
}

interface ChatBody {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  max_tokens: number;
}

interface ChatRespMessage {
  content?: string;
  /** GLM-4.5 系列是推理模型：正文常落在 reasoning_content（content 可能为空串） */
  reasoning_content?: string;
}

interface ChatChoice {
  message?: ChatRespMessage;
}

interface ChatResponse {
  choices?: ChatChoice[];
}

interface HttpOptions {
  method: http.RequestMethod;
  header: Record<string, string>;
  extraData: string;
  connectTimeout: number;
  readTimeout: number;
}

/**
 * R19 阶段二：AI 问候与洞察生成。
 *
 * 三条硬约束：
 * 1) 只有 `ApiConfig.enabled && apiKey 非空` 才会真的发请求——没配就直说，不假装；
 * 2) 任何失败（无网络/超时/非 200/解析失败/内容过短）都降级到本地规则，并把 source 标为 rule；
 * 3) 规则文案按数据分支拼装，不是固定模板；同一份数据两次调用结果稳定，不同数据必然不同。
 */
export class AIGreetingService {
  private settings: SettingsService = SettingsService.getInstance();

  async generateGreeting(stats: GreetingStats): Promise<AiTextResult> {
    const ruleText: string = this.ruleGreeting(stats);
    const config: ApiConfig = await this.settings.getApiConfig();
    if (!config.enabled || config.apiKey.trim().length === 0) {
      hilog.info(DOMAIN, TAG, 'greeting: no api config, fallback to rule');
      return { text: ruleText, source: 'rule' };
    }
    // R23-PART4：原 prompt 只要求「像朋友聊天」，实测 GLM 直接返回寒暄
    // （「中午好呀，希望你今天心情愉快…」），卡片却挂名「AI 简报」——文案与标题不符。
    // 改为：必须先落到「今天最该做的一件事」，禁止空寒暄。
    const system: string = '你是一个贴心的个人助理，负责写「今日简报」。' +
      '要求：第一句必须点明今天最需要做的一件事（结合未处理待办与最近截止时间，没有就直说今天没有待处理事项）；' +
      '第二句可以温暖收尾。禁止只写寒暄和心情祝福，禁止罗列数据、禁止清单、禁止标题与 Markdown。只输出 2 到 3 句中文。';
    const user: string = '现在是' + stats.greetingWord + '。' +
      '数据：全部未处理待办 ' + stats.todoCount + ' 项；今日新增情报 ' + stats.todayCount + ' 条；' +
      '@我 ' + stats.mentionCount + ' 条；重要 ' + stats.importantCount + ' 条；' +
      '今日已完成 ' + stats.completedToday + ' 项；' +
      (stats.dueHint.length > 0 ? ('最近截止 ' + stats.dueHint) : '今天没有明确截止') + '。' +
      (stats.todoCount > 0
        ? '请写 2 到 3 句简报，第一句说清「今天最该处理的是哪件事」。'
        : '请写 2 到 3 句简报，第一句说明「今天没有待处理事项」。');
    for (let attempt = 1; attempt <= 2; attempt++) {
      try {
        const text: string = await this.requestChat(config, system, user);
        // R36：模型可能无视 prompt 返回 JSON（实测 insight 卡片曾整段泄露），
        // 统一走 sanitizeAiText 再判长度，绝不把原始 JSON 交给 UI。
        const cleaned: SanitizedText = sanitizeAiText(text);
        if (cleaned.ok && cleaned.text.length >= 6) {
          hilog.info(DOMAIN, TAG, 'greeting: LLM SUCCESS length=%{public}d source=llm', cleaned.text.length);
          return { text: cleaned.text, source: 'llm' };
        }
        hilog.warn(DOMAIN, TAG, 'greeting: llm content unusable (json=%{public}s len=%{public}d), fallback',
          String(looksLikeJson(text)), cleaned.text.length);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'greeting: llm attempt=%{public}d failed -> %{public}s', attempt, String(error));
      }
    }
    return { text: ruleText, source: 'rule' };
  }

  async generateInsight(stats: InsightStats, isDark: boolean): Promise<AiTextResult> {
    const ruleText: string = this.ruleInsight(stats);
    const config: ApiConfig = await this.settings.getApiConfig();
    if (!config.enabled || config.apiKey.trim().length === 0) {
      return { text: ruleText, source: 'rule' };
    }
    // R36：旧 prompt 只写了「不要 Markdown」，模型仍会返回 {"summary":...} 包装。
    // 现在显式禁止 JSON，并明确"直接输出一句中文"——prompt 是第一层防线，
    // 第二层是 sanitizeAiText，第三层是渲染前 looksLikeJson 兜底。
    const system: string = '你是一个数据分析助理。用一句到两句中文给出一条可执行建议，' +
      '不要罗列数字，不要 Markdown，不要超过 60 字。' +
      '严禁输出 JSON、严禁输出键值对、严禁使用花括号或方括号，只输出一句自然语言。';
    const user: string = '近 30 天情报 ' + stats.totalLast30 + ' 条；' +
      '最活跃是' + stats.busiestDayLabel + '（' + stats.busiestDayCount + ' 条）；' +
      '时段占比：早 ' + stats.morningShare + '%、午 ' + stats.afternoonShare + '%（含下午）、晚 ' + stats.eveningShare + '%；' +
      '未处理待办 ' + stats.todoCount + ' 项。当前界面是' + (isDark ? '深色' : '浅色') + '模式。' +
      '请直接写一句洞察建议。';
    for (let attempt = 1; attempt <= 2; attempt++) {
      try {
        const text: string = await this.requestChat(config, system, user);
        const cleaned: SanitizedText = sanitizeAiText(text);
        if (cleaned.ok && cleaned.text.length >= 6) {
          return { text: cleaned.text, source: 'llm' };
        }
        hilog.warn(DOMAIN, TAG, 'insight: content unusable (json=%{public}s len=%{public}d), fallback',
          String(looksLikeJson(text)), cleaned.text.length);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'insight: llm attempt=%{public}d failed -> %{public}s', attempt, String(error));
      }
    }
    return { text: ruleText, source: 'rule' };
  }

  /**
   * 主动 Agent 洞察：输入本地统计特征，产出一句可执行的主动建议。
   * 与问候一样：有密钥走大模型，失败降级规则，source 如实标注。
   */
  async generateAgentTip(overdueCount: number, todoCount: number, mentionCount: number,
                         isDark: boolean): Promise<AiTextResult> {
    const ruleText: string = this.ruleAgentTip(overdueCount, todoCount, mentionCount);
    const config: ApiConfig = await this.settings.getApiConfig();
    if (!config.enabled || config.apiKey.trim().length === 0) {
      return { text: ruleText, source: 'rule' };
    }
    const system: string = '你是一个主动的个人助理。根据统计特征给出一条**可执行**的建议，' +
      '语气自然，不超过 45 字，不要罗列数字，不要 Markdown。';
    const user: string = '特征：逾期待办 ' + overdueCount + ' 项；未处理待办 ' + todoCount + ' 项；' +
      '@我 ' + mentionCount + ' 条。当前界面' + (isDark ? '深色' : '浅色') + '。请给一条主动建议。';
    for (let attempt = 1; attempt <= 2; attempt++) {
      try {
        const text: string = await this.requestChat(config, system, user);
        if (text.length >= 6) {
          return { text: text, source: 'llm' };
        }
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'agentTip: attempt=%{public}d failed -> %{public}s', attempt, String(error));
      }
    }
    return { text: ruleText, source: 'rule' };
  }

  private ruleAgentTip(overdue: number, todo: number, mention: number): string {
    if (overdue > 0) {
      return '发现你有 ' + overdue + ' 个逾期待办，需要我帮你顺延到明天吗？';
    }
    if (mention > 0) {
      return '有 ' + mention + ' 条 @你 的消息没处理，要不要现在看一眼？';
    }
    if (todo >= 5) {
      return '未处理待办已经 ' + todo + ' 项，建议今天先挑最重要的两件。';
    }
    return '目前节奏不错，暂时没有需要我主动提醒的事。';
  }

  /** 规则降级：按数据分支拼装 2-3 句，非固定模板 */
  private ruleGreeting(s: GreetingStats): string {
    const parts: string[] = [];
    if (s.todoCount === 0) {
      parts.push(s.greetingWord + '，未处理的待办已经清空，可以松一口气。');
    } else if (s.todoCount >= 8) {
      parts.push(s.greetingWord + '，' + s.todoCount + ' 项待办堆着，别急着一口吃完。');
    } else {
      parts.push(s.greetingWord + '，还有 ' + s.todoCount + ' 项待办等你处理。');
    }

    if (s.mentionCount > 0) {
      parts.push('有 ' + s.mentionCount + ' 条 @你 的消息，先看这几条最省时间。');
    } else if (s.importantCount > 0) {
      parts.push('有 ' + s.importantCount + ' 条重要情报，可以排在待办前面。');
    } else if (s.completedToday > 0) {
      parts.push('今天已经完成 ' + s.completedToday + ' 项，节奏不错。');
    }

    if (s.dueHint.length > 0) {
      parts.push('最近一项截止在 ' + s.dueHint + '，记得留出时间。');
    } else if (s.todayCount > 0) {
      parts.push('今天新增 ' + s.todayCount + ' 条情报，我已经替你分好类了。');
    } else {
      parts.push('今天还没有新情报，安静也是一种好消息。');
    }
    return parts.join('');
  }

  private ruleInsight(s: InsightStats): string {
    if (s.totalLast30 === 0) {
      return '近 30 天还没有情报记录。先导入几条群消息，这份洞察就会开始有内容。';
    }
    const busiest: string = '最活跃的是' + s.busiestDayLabel + '（' + s.busiestDayCount + ' 条）';
    if (s.eveningShare >= 40) {
      return busiest + '，晚上时段占比 ' + s.eveningShare + '%，建议把免打扰时段设在你最忙的那两小时。';
    }
    if (s.todoCount >= 8) {
      return busiest + '，未处理待办已经 ' + s.todoCount + ' 项，先把逾期的清掉比新增更重要。';
    }
    return busiest + '，消息分布比较均匀，暂不需要调整免打扰设置。';
  }

  /** 真实大模型调用；任何异常都向上抛，由调用方降级 */
  private requestChat(config: ApiConfig, system: string, user: string): Promise<string> {
    return new Promise<string>((resolve: (value: string) => void, reject: (err: Error) => void) => {
      const client = http.createHttp();
      const url: string = config.baseUrl + '/chat/completions';
      const body: ChatBody = {
        model: config.model,
        messages: [
          { role: 'system', content: system },
          { role: 'user', content: user }
        ],
        temperature: 0.8,
        max_tokens: 500
      };
      hilog.info(DOMAIN, TAG, 'chat request -> %{public}s (model=%{public}s)', url, config.model);
      const options: HttpOptions = {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + config.apiKey
        },
        extraData: JSON.stringify(body),
        connectTimeout: 8000,
        readTimeout: 25000
      };
      client.request(url, options, (err: Error, data: http.HttpResponse) => {
        if (err) {
          client.destroy();
          reject(new Error(String(err.message ?? err)));
          return;
        }
        const code: number = data.responseCode as number;
        hilog.info(DOMAIN, TAG, 'chat response <- code=%{public}d bytes=%{public}d',
          code, String(data.result).length);
        if (code !== 200) {
          client.destroy();
          reject(new Error('HTTP ' + code));
          return;
        }
        try {
          const parsed: ChatResponse = JSON.parse(String(data.result)) as ChatResponse;
          client.destroy();
          const choices: ChatChoice[] = parsed.choices ?? [];
          if (choices.length === 0) {
            reject(new Error('empty choices'));
            return;
          }
          const msg: ChatRespMessage | undefined = choices[0].message;
          if (!msg) {
            reject(new Error('no message'));
            return;
          }
          // 推理模型兼容：content 为空时回落 reasoning_content（实测 GLM-4.5-Flash 即此形态）
          let text: string = (msg.content ?? '').trim();
          if (text.length < 6) {
            text = (msg.reasoning_content ?? '').trim();
          }
          if (text.length < 6) {
            reject(new Error('no content'));
            return;
          }
          resolve(text.replace(/^["“]|["”]$/g, ''));
        } catch (parseError) {
          client.destroy();
          reject(new Error('parse failed: ' + String(parseError)));
        }
      });
    });
  }
}
