import { relationalStore, preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DatabaseHelper, formatDbError } from '../database/DatabaseHelper';
import { notifyDataChanged } from './DataRefreshBus';

const DOMAIN = 0x0001;
const TAG = 'DemoDataService';

/** 演示通知行的来源标记（notification_item.source_type 列既有值域为 'notification'） */
const DEMO_SOURCE: string = 'demo';
/** 演示会话 id 前缀。ChatPage 的会话 id 形如 'default' / 's_<ts>'，前缀 demo_ 不会冲突 */
const DEMO_SESSION_PREFIX: string = 'demo_';
/** 首次启动自动注入的幂等标记（Preferences 里的字符串，'1' = 已处理过） */
const PREF_NAME: string = 'demo';
const KEY_AUTO_SEEDED: string = 'auto_seed_done';

/**
 * 注入 / 清除结果。skipped = true 表示「已有演示数据，本次未重复写入」。
 */
export interface DemoSeedResult {
  notifications: number;
  intelligence: number;
  chatMessages: number;
  skipped: boolean;
}

/**
 * 单条演示种子的完整描述。
 *
 * 刻意与真实入库字段一一对应（不新增假字段）：
 *  - 通知侧：appName / appBundle / sender / groupName / title / content / rawText
 *  - 情报侧：category / summary / actionItem / dueTime / location / person /
 *            confidence / processSource / priority / isRead / isCompleted
 * 因此种子注入后走的渲染路径与真实通知完全一致（首页卡片、待办分组、日历归日、
 * 洞察热力、历史流水都按真字段取值），不存在「演示专用渲染分支」。
 */
interface DemoSeed {
  notifId: string;
  appName: string;
  appBundle: string;
  sender: string;
  groupName: string;
  title: string;
  content: string;
  dayOffset: number;
  hour: number;
  minute: number;
  category: string;
  summary: string;
  actionItem: string;
  hasDue: boolean;
  dueOffset: number;
  dueHour: number;
  dueMinute: number;
  location: string;
  person: string;
  confidence: number;
  priority: number;
  isCompleted: boolean;
  isRead: boolean;
  processSource: string;
}

/** AI 助理演示对话的种子（sessionId / role / content / 相对时间） */
interface DemoChatSeed {
  sessionId: string;
  role: string;
  content: string;
  dayOffset: number;
  hour: number;
  minute: number;
}

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 相对今天 dayOffset 天的 hour:minute 时间戳（毫秒） */
function timestampOf(dayOffset: number, hour: number, minute: number): number {
  const d: Date = new Date();
  d.setDate(d.getDate() + dayOffset);
  d.setHours(hour, minute, 0, 0);
  return d.getTime();
}

/**
 * 截止时间字符串。格式与产品口径一致：`YYYY-MM-DDTHH:mm`（本地时间，无时区后缀）——
 * TodoPage / CalendarPage / Index 逾期判定都按这个格式 new Date() 解析。
 */
function dueTimeOf(dayOffset: number, hour: number, minute: number): string {
  const d: Date = new Date();
  d.setDate(d.getDate() + dayOffset);
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate())
    + 'T' + pad2(hour) + ':' + pad2(minute);
}

/**
 * 自然语言日期标签：今天 / 明天 / 后天 / 11月20日。
 * 种子正文里的日期一律由它生成，避免「文案写周三、数据落在周四」的自相矛盾。
 */
function dayLabel(dayOffset: number): string {
  if (dayOffset === 0) {
    return '今天';
  }
  if (dayOffset === 1) {
    return '明天';
  }
  if (dayOffset === 2) {
    return '后天';
  }
  if (dayOffset === -1) {
    return '昨天';
  }
  if (dayOffset === -2) {
    return '前天';
  }
  const d: Date = new Date();
  d.setDate(d.getDate() + dayOffset);
  return (d.getMonth() + 1) + '月' + d.getDate() + '日';
}

/**
 * 演示种子清单：27 条情报 + 27 条对应原始通知。
 *
 * 分布设计（决定了四个页面「像不像真的」）：
 *  - 今天 10 条：覆盖 @我 / 待办 / 重要 / 其他 四类，时间从 07:55 到 20:10，
 *    早 / 中 / 晚三段都有——洞察页时段分布不会全挤在一段。
 *  - 昨天 ~ 6 天前每天都有：连续活跃 7 天，热力图与「连续活跃」指数不为 0。
 *  - 7 天前留空、更早在 8/11/14/18/22/26 天前各有点位：热力图有深浅对比，
 *    不是一片均匀色块。
 *  - 待办 11 条（6 条已完成 / 1 条逾期 / 1 条无期限），完成率 55%，
 *    待办页「全部 / 进行中 / 已完成」三个分段都有内容。
 */
function buildSeeds(): DemoSeed[] {
  return [
    // ——— 今天 ———
    {
      notifId: 'demo-001', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '答辩 PPT 初稿' + dayLabel(1) + '下午三点前发群里，@你 别拖到最后，页数控制在 15 页以内。',
      dayOffset: 0, hour: 8, minute: 42,
      category: 'MENTION_ME', summary: '王工要求你在' + dayLabel(1) + ' 15:00 前把答辩 PPT 初稿发到小组群',
      actionItem: '发送答辩 PPT 初稿',
      hasDue: true, dueOffset: 1, dueHour: 15, dueMinute: 0,
      location: '', person: '王工', confidence: 0.93, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-002', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '李老师', groupName: '', title: '李老师',
      content: dayLabel(2) + '上午 10 点在第一会议室开组会，把最近一轮的实验数据打印带过来。',
      dayOffset: 0, hour: 9, minute: 15,
      category: 'TODO', summary: '李老师约你' + dayLabel(2) + ' 10:00 在第一会议室开组会，记得带实验数据',
      actionItem: '带实验数据参加组会',
      hasDue: true, dueOffset: 2, dueHour: 10, dueMinute: 0,
      location: '第一会议室', person: '李老师', confidence: 0.89, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-003', appName: 'QQ', appBundle: 'com.tencent.mobileqq',
      sender: '陈工', groupName: '实验室-设备群', title: '实验室-设备群',
      content: '测试环境账号开通了，密钥别发群里，私聊我拿。',
      dayOffset: 0, hour: 10, minute: 35,
      category: 'IMPORTANT', summary: '服务器测试账号已开通，密钥需私聊陈工获取',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '陈工', confidence: 0.86, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-004', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '妈妈', groupName: '家人群', title: '家人群',
      content: '这周末回来吃饭吗？回来提前说一声，我好多买点菜。',
      dayOffset: 0, hour: 11, minute: 20,
      category: 'OTHER', summary: '妈妈问你周末回不回家吃饭',
      actionItem: '回复妈妈周末安排',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '妈妈', confidence: 0.72, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-005', appName: '短信', appBundle: 'com.ohos.mms',
      sender: '教务处', groupName: '', title: '教务处',
      content: '2026 年下半年四六级考试报名将于 ' + dayLabel(3) + ' 17:00 截止，逾期不予补报。',
      dayOffset: 0, hour: 14, minute: 5,
      category: 'IMPORTANT', summary: '四六级报名 ' + dayLabel(3) + ' 17:00 截止，逾期不予补报',
      actionItem: '完成四六级报名缴费',
      hasDue: true, dueOffset: 3, dueHour: 17, dueMinute: 0,
      location: '', person: '教务处', confidence: 0.95, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-006', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '张经理', groupName: '课程项目-对接群', title: '课程项目-对接群',
      content: '接口联调文档更新到 v2.3 了，麻烦今天下班前把字段确认一下，有问题群里说。',
      dayOffset: 0, hour: 15, minute: 40,
      category: 'TODO', summary: '张经理让你今天 18:00 前确认接口联调文档 v2.3 的字段',
      actionItem: '确认接口联调文档字段',
      hasDue: true, dueOffset: 0, dueHour: 18, dueMinute: 0,
      location: '', person: '张经理', confidence: 0.91, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-007', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '学弟-小林', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '海报打印好了，放在 B 座二楼打印室门口的架子上，记得取。',
      dayOffset: 0, hour: 16, minute: 25,
      category: 'OTHER', summary: '答辩海报已打印好，放在 B 座二楼打印室',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: 'B 座二楼打印室', person: '学弟-小林', confidence: 0.78, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-008', appName: '邮件', appBundle: 'com.ohos.email',
      sender: '竞赛组委会', groupName: '', title: '初赛材料提交提醒',
      content: '请于 ' + dayLabel(5) + ' 23:59 前提交初赛材料，包含演示视频、说明文档与源代码压缩包。',
      dayOffset: 0, hour: 20, minute: 10,
      category: 'IMPORTANT', summary: '初赛材料 ' + dayLabel(5) + ' 23:59 前提交，需含演示视频与源码',
      actionItem: '提交初赛材料压缩包',
      hasDue: true, dueOffset: 5, dueHour: 23, dueMinute: 59,
      location: '', person: '竞赛组委会', confidence: 0.94, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-009', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '把最近一轮的测试报告发我一份，我下午看。',
      dayOffset: 0, hour: 7, minute: 55,
      category: 'TODO', summary: '测试报告已按要求发到小组群',
      actionItem: '发送测试报告',
      hasDue: true, dueOffset: 0, dueHour: 9, dueMinute: 0,
      location: '', person: '王工', confidence: 0.9, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-010', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '行政-周老师', groupName: '', title: '行政-周老师',
      content: '会议室帮你订好了，B 座 302，下午两点到四点，投影仪提前十分钟开。',
      dayOffset: 0, hour: 12, minute: 40,
      category: 'TODO', summary: '会议室预订已确认（B 座 302，14:00-16:00）',
      actionItem: '确认会议室预订',
      hasDue: true, dueOffset: 0, dueHour: 12, dueMinute: 0,
      location: 'B 座 302', person: '行政-周老师', confidence: 0.87, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    },
    // ——— 昨天 ———
    {
      notifId: 'demo-011', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '周报模板换成新版了，这周按新模板写，下班前发群里。',
      dayOffset: -1, hour: 9, minute: 30,
      category: 'TODO', summary: '本周周报按新模板提交，' + dayLabel(-1) + ' 18:00 已过截止',
      actionItem: '按新模板提交周报',
      hasDue: true, dueOffset: -1, dueHour: 18, dueMinute: 0,
      location: '', person: '王工', confidence: 0.85, priority: 1,
      isCompleted: false, isRead: false, processSource: 'api'
    },
    {
      notifId: 'demo-012', appName: 'QQ', appBundle: 'com.tencent.mobileqq',
      sender: '张经理', groupName: '课程项目-对接群', title: '课程项目-对接群',
      content: '用户访谈记录整理一下，按痛点分类，这周内给我。',
      dayOffset: -1, hour: 14, minute: 10,
      category: 'TODO', summary: '整理用户访谈记录并按痛点分类，' + dayLabel(3) + ' 18:00 前反馈',
      actionItem: '整理用户访谈记录',
      hasDue: true, dueOffset: 3, dueHour: 18, dueMinute: 0,
      location: '', person: '张经理', confidence: 0.83, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-013', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '', title: '王工',
      content: '接口文档我改了两处，@你 再看下，明早给我结论。',
      dayOffset: -1, hour: 19, minute: 20,
      category: 'MENTION_ME', summary: '@你 复核接口文档改动的两处字段定义',
      actionItem: '复核接口文档改动',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '王工', confidence: 0.9, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 前天 ———
    {
      notifId: 'demo-014', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '教务办', groupName: '学院-通知群', title: '学院-通知群',
      content: '竞赛报名表纸质版请于 ' + dayLabel(-2) + ' 17:00 前交到教务办 205。',
      dayOffset: -2, hour: 10, minute: 5,
      category: 'TODO', summary: '竞赛报名表纸质版 ' + dayLabel(-2) + ' 17:00 前交到教务办',
      actionItem: '提交竞赛报名表纸质版',
      hasDue: true, dueOffset: -2, dueHour: 17, dueMinute: 0,
      location: '教务办 205', person: '教务办', confidence: 0.88, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-015', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '爸爸', groupName: '家人群', title: '家人群',
      content: '体检报告出来了，都正常，照片发群里你们看看。',
      dayOffset: -2, hour: 15, minute: 30,
      category: 'OTHER', summary: '爸爸把体检报告照片发到家人群，指标正常',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '爸爸', confidence: 0.66, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 3 天前 ———
    {
      notifId: 'demo-016', appName: 'QQ', appBundle: 'com.tencent.mobileqq',
      sender: '陈工', groupName: '实验室-设备群', title: '实验室-设备群',
      content: 'GPU 服务器本周维护，' + dayLabel(5) + ' 恢复使用，别在上面跑长任务。',
      dayOffset: -3, hour: 11, minute: 15,
      category: 'IMPORTANT', summary: 'GPU 服务器维护至 ' + dayLabel(5) + '，期间勿跑长任务',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '实验室', person: '陈工', confidence: 0.8, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-017', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '学弟-小林', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '分镜脚本定稿了，按 8 分钟节奏走的，你确认下旁白就行。',
      dayOffset: -3, hour: 18, minute: 40,
      category: 'TODO', summary: '演示视频分镜脚本已定稿（8 分钟节奏）',
      actionItem: '确认旁白文案',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '学弟-小林', confidence: 0.82, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    },
    // ——— 4 天前 ———
    {
      notifId: 'demo-018', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '张经理', groupName: '课程项目-对接群', title: '课程项目-对接群',
      content: 'mock 数据按 v2.3 补齐了，字段命名跟文档对齐。',
      dayOffset: -4, hour: 9, minute: 50,
      category: 'TODO', summary: '接口 mock 数据已按 v2.3 字段对齐',
      actionItem: '核对 mock 字段命名',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '张经理', confidence: 0.9, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    },
    // ——— 5 天前 ———
    {
      notifId: 'demo-019', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '辅导员', groupName: '学院-通知群', title: '学院-通知群',
      content: '下周一升旗仪式 7:20 在操场集合，全员到齐，不许迟到。',
      dayOffset: -5, hour: 13, minute: 25,
      category: 'IMPORTANT', summary: '下周一升旗仪式 7:20 操场集合，全员到齐',
      actionItem: '参加升旗仪式',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '操场', person: '辅导员', confidence: 0.86, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    {
      notifId: 'demo-020', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '@你 讲稿时长压到 8 分钟，评委卡 10 分钟，留两分钟问答。',
      dayOffset: -5, hour: 21, minute: 5,
      category: 'MENTION_ME', summary: '@你 把答辩讲稿时长压缩到 8 分钟',
      actionItem: '压缩讲稿时长到 8 分钟',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '王工', confidence: 0.92, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 6 天前 ———
    {
      notifId: 'demo-021', appName: '邮件', appBundle: 'com.ohos.email',
      sender: '竞赛组委会', groupName: '', title: '初赛线上说明会回放',
      content: '初赛线上说明会回放已上传，提交前请务必看完，评分细则有调整。',
      dayOffset: -6, hour: 10, minute: 10,
      category: 'IMPORTANT', summary: '初赛说明会回放已上传，评分细则有调整，提交前需看完',
      actionItem: '观看初赛说明会回放',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '竞赛组委会', confidence: 0.84, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 8 天前 ———
    {
      notifId: 'demo-022', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '妈妈', groupName: '家人群', title: '家人群',
      content: '天冷了记得加衣服，别老熬夜。',
      dayOffset: -8, hour: 16, minute: 45,
      category: 'OTHER', summary: '妈妈提醒天冷加衣、少熬夜',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '妈妈', confidence: 0.6, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 11 天前 ———
    {
      notifId: 'demo-023', appName: '企业微信', appBundle: 'com.tencent.wework',
      sender: '李老师', groupName: '实验室-周会', title: '实验室-周会',
      content: '这次组会汇报材料提前发我，我周五上午统一看。',
      dayOffset: -11, hour: 9, minute: 5,
      category: 'TODO', summary: '组会汇报材料已提前提交给李老师',
      actionItem: '提交组会汇报材料',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '李老师', confidence: 0.87, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    },
    // ——— 14 天前 ———
    {
      notifId: 'demo-024', appName: 'QQ', appBundle: 'com.tencent.mobileqq',
      sender: '张经理', groupName: '课程项目-对接群', title: '课程项目-对接群',
      content: '甲方要求补一页竞品对比，这周内给结论，别拖到答辩前。',
      dayOffset: -14, hour: 14, minute: 30,
      category: 'IMPORTANT', summary: '需补充竞品对比结论，本周内给出',
      actionItem: '补充竞品对比页',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '张经理', confidence: 0.81, priority: 1,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 18 天前 ———
    {
      notifId: 'demo-025', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '王工', groupName: '智造小组·答辩筹备', title: '智造小组·答辩筹备',
      content: '抽签结果出来了，第 7 组，下午场，提前半小时到候场区。',
      dayOffset: -18, hour: 11, minute: 40,
      category: 'OTHER', summary: '答辩抽签结果：第 7 组，下午场',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '候场区', person: '王工', confidence: 0.75, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 22 天前 ———
    {
      notifId: 'demo-026', appName: '短信', appBundle: 'com.ohos.mms',
      sender: '菜鸟驿站', groupName: '', title: '取件提醒',
      content: '您的包裹已放至菜鸟驿站，取件码 3-2-4172，请及时领取。',
      dayOffset: -22, hour: 19, minute: 15,
      category: 'OTHER', summary: '包裹已到菜鸟驿站，取件码 3-2-4172',
      actionItem: '',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '菜鸟驿站', person: '菜鸟驿站', confidence: 0.55, priority: 0,
      isCompleted: false, isRead: true, processSource: 'api'
    },
    // ——— 26 天前 ———
    {
      notifId: 'demo-027', appName: '微信', appBundle: 'com.tencent.mm',
      sender: '辅导员', groupName: '学院-通知群', title: '学院-通知群',
      content: '奖学金材料收齐了，缺的那个证明下周补交也行。',
      dayOffset: -26, hour: 10, minute: 20,
      category: 'TODO', summary: '奖学金材料已交齐',
      actionItem: '补齐奖学金证明材料',
      hasDue: false, dueOffset: 0, dueHour: 0, dueMinute: 0,
      location: '', person: '辅导员', confidence: 0.85, priority: 0,
      isCompleted: true, isRead: true, processSource: 'api'
    }
  ];
}

/**
 * AI 助理演示对话：两个会话。
 * 会话 id 走 'demo_' 前缀，ChatPage 侧栏按 lastText 展示，与真实会话无差别；
 * 清除时按 session_id LIKE 'demo_%' 精确回收，不影响用户自己的会话。
 */
function buildChatSeeds(): DemoChatSeed[] {
  return [
    {
      sessionId: DEMO_SESSION_PREFIX + '1', role: 'user',
      content: '今天还有什么必须做掉的？',
      dayOffset: 0, hour: 21, minute: 5
    },
    {
      sessionId: DEMO_SESSION_PREFIX + '1', role: 'assistant',
      content: '今天 18:00 前要确认接口联调文档 v2.3 的字段（张经理，企业微信）；'
        + dayLabel(1) + ' 15:00 前把答辩 PPT 初稿发到小组群（王工）。'
        + '其余 3 项可以排到' + dayLabel(2) + '。',
      dayOffset: 0, hour: 21, minute: 6
    },
    {
      sessionId: DEMO_SESSION_PREFIX + '1', role: 'user',
      content: '把组会加到待办里',
      dayOffset: 0, hour: 21, minute: 7
    },
    {
      sessionId: DEMO_SESSION_PREFIX + '1', role: 'assistant',
      content: '已加入待办：' + dayLabel(2) + ' 10:00 第一会议室 组会，需要带实验数据。',
      dayOffset: 0, hour: 21, minute: 8
    },
    {
      sessionId: DEMO_SESSION_PREFIX + '2', role: 'user',
      content: '这周我被 @ 了几次？',
      dayOffset: -1, hour: 20, minute: 30
    },
    {
      sessionId: DEMO_SESSION_PREFIX + '2', role: 'assistant',
      content: '近 7 天有 2 次 @你：王工催答辩 PPT 初稿（今天 08:42）、'
        + '王工让你复核接口文档改动（昨天 19:20）。两次都在「智造小组·答辩筹备」相关场景。',
      dayOffset: -1, hour: 20, minute: 31
    }
  ];
}

/**
 * 演示数据服务（R39）。
 *
 * 定位：让答辩 / 首次安装的模拟器上有「像真实使用过一周」的数据，同时**绝不污染真实数据**。
 *
 * 可逆性设计（三条互不依赖的保险）：
 *  1. 情报行打 `is_demo = 1`（真实链路写入为 0，DAO 不写该列走默认值）；
 *  2. 通知行 `source_type = 'demo'`（真实链路固定写 'notification'）；
 *  3. 演示会话 id 前缀 `demo_`。
 *  → clearDemoData() 只按这三条标记删除，永远碰不到用户自己的记录。
 *
 * 首次启动自动注入由 `auto_seed_done` 标记保证只发生一次：
 * 用户点过「清除演示数据」或「清空本地数据」之后，不会在下次启动又冒出来。
 */
export class DemoDataService {
  private static instance: DemoDataService | null = null;
  private seeding: boolean = false;
  private clearing: boolean = false;

  private constructor() {}

  static getInstance(): DemoDataService {
    if (!DemoDataService.instance) {
      DemoDataService.instance = new DemoDataService();
    }
    return DemoDataService.instance;
  }

  /** 库里是否已有演示数据（is_demo = 1 的情报行） */
  async hasDemoData(): Promise<boolean> {
    const db: DatabaseHelper | null = DatabaseHelper.getInstance();
    if (!db) {
      return false;
    }
    try {
      const store: relationalStore.RdbStore = db.getStore();
      const result: relationalStore.ResultSet =
        await store.querySql('SELECT COUNT(*) AS c FROM intelligence_item WHERE is_demo = 1');
      let count: number = 0;
      if (result.goToFirstRow()) {
        count = result.getLong(0);
      }
      result.close();
      return count > 0;
    } catch (error) {
      // 老库可能尚未补列：按「没有演示数据」处理，不向上抛
      hilog.warn(DOMAIN, TAG, 'hasDemoData probe failed: %{public}s', formatDbError(error));
      return false;
    }
  }

  private async countRows(table: string): Promise<number> {
    const db: DatabaseHelper | null = DatabaseHelper.getInstance();
    if (!db) {
      return 0;
    }
    try {
      const store: relationalStore.RdbStore = db.getStore();
      const result: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS c FROM ' + table);
      let count: number = 0;
      if (result.goToFirstRow()) {
        count = result.getLong(0);
      }
      result.close();
      return count;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'countRows(%{public}s) failed: %{public}s', table, formatDbError(error));
      return 0;
    }
  }

  /**
   * 首次启动自动注入：只在一个「从未处理过演示数据」且「两个业务表都为空」的新环境执行。
   *
   * @param context UIAbility / 页面宿主 Context（Preferences 用）
   * @returns 实际注入结果；未触发时为 null
   */
  async seedOnFirstLaunch(context: common.Context | undefined): Promise<DemoSeedResult | null> {
    if (!context) {
      return null;
    }
    try {
      const pref: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
      const done: string = await pref.get(KEY_AUTO_SEEDED, '0') as string;
      if (done === '1') {
        return null;
      }
      // 先落标记再注入：即使注入中途失败，也不会在每次启动反复重试形成抖动
      await pref.put(KEY_AUTO_SEEDED, '1');
      await pref.flush();

      const intelligenceCount: number = await this.countRows('intelligence_item');
      const notificationCount: number = await this.countRows('notification_item');
      if (intelligenceCount > 0 || notificationCount > 0) {
        hilog.info(DOMAIN, TAG, 'skip auto seed: existing data (%d/%d)', intelligenceCount, notificationCount);
        return null;
      }
      return await this.seedDemoData(false);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'seedOnFirstLaunch failed: %{public}s', formatDbError(error));
      return null;
    }
  }

  /**
   * 注入演示数据。
   *
   * @param replace true = 先清除旧演示数据再注入（用于「重新生成」）；
   *                false = 已有演示数据时直接跳过（防重复叠加）
   * @throws Error 并发调用、数据库未就绪、或写入失败（事务已回滚）
   */
  async seedDemoData(replace: boolean = false): Promise<DemoSeedResult> {
    if (this.seeding) {
      throw new Error('DemoDataService: seed already in progress');
    }
    const db: DatabaseHelper | null = DatabaseHelper.getInstance();
    if (!db) {
      throw new Error('DemoDataService: database not initialized');
    }

    if (replace) {
      await this.clearDemoData();
    } else if (await this.hasDemoData()) {
      const skipped: DemoSeedResult = { notifications: 0, intelligence: 0, chatMessages: 0, skipped: true };
      hilog.info(DOMAIN, TAG, 'seed skipped: demo data already present');
      return skipped;
    }

    this.seeding = true;
    let tx: relationalStore.Transaction | null = null;
    let committed: boolean = false;
    let notifications: number = 0;
    let intelligence: number = 0;
    let chatMessages: number = 0;

    try {
      const store: relationalStore.RdbStore = db.getStore();
      tx = await store.createTransaction();

      const seeds: DemoSeed[] = buildSeeds();
      for (let i = 0; i < seeds.length; i++) {
        const seed: DemoSeed = seeds[i];
        const ts: number = timestampOf(seed.dayOffset, seed.hour, seed.minute);

        const notifBucket: relationalStore.ValuesBucket = {
          'notification_id': seed.notifId,
          'app_name': seed.appName,
          'app_bundle': seed.appBundle,
          'sender': seed.sender,
          'group_name': seed.groupName,
          'title': seed.title,
          'content': seed.content,
          'timestamp': ts,
          'raw_text': seed.content,
          'is_processed': 1,
          'source_type': DEMO_SOURCE
        };
        const notifRowId: number = await tx.insert('notification_item', notifBucket);
        if (notifRowId <= 0) {
          throw new Error('insert notification failed at seed #' + i.toString());
        }
        notifications = notifications + 1;

        const intelBucket: relationalStore.ValuesBucket = {
          'notification_id': notifRowId,
          'category': seed.category,
          'summary': seed.summary,
          'action_item': seed.actionItem,
          'due_time': seed.hasDue
            ? dueTimeOf(seed.dueOffset, seed.dueHour, seed.dueMinute) : '',
          'location': seed.location,
          'person': seed.person,
          'confidence': seed.confidence,
          'process_source': seed.processSource,
          'timestamp': ts,
          'is_read': seed.isRead ? 1 : 0,
          'is_completed': seed.isCompleted ? 1 : 0,
          'app_name': seed.appName,
          'sender': seed.sender,
          'group_name': seed.groupName,
          'priority': seed.priority,
          'is_demo': 1
        };
        const intelRowId: number = await tx.insert('intelligence_item', intelBucket);
        if (intelRowId <= 0) {
          throw new Error('insert intelligence failed at seed #' + i.toString());
        }
        intelligence = intelligence + 1;
      }

      const chats: DemoChatSeed[] = buildChatSeeds();
      for (let i = 0; i < chats.length; i++) {
        const chat: DemoChatSeed = chats[i];
        const chatBucket: relationalStore.ValuesBucket = {
          'session_id': chat.sessionId,
          'role': chat.role,
          'content': chat.content,
          'timestamp': timestampOf(chat.dayOffset, chat.hour, chat.minute)
        };
        const chatRowId: number = await tx.insert('chat_message', chatBucket);
        if (chatRowId <= 0) {
          throw new Error('insert chat failed at seed #' + i.toString());
        }
        chatMessages = chatMessages + 1;
      }

      await tx.commit();
      committed = true;

      const result: DemoSeedResult = {
        notifications: notifications,
        intelligence: intelligence,
        chatMessages: chatMessages,
        skipped: false
      };
      hilog.info(DOMAIN, TAG, 'demo seed committed: notif=%d, intel=%d, chat=%d',
        notifications, intelligence, chatMessages);
      notifyDataChanged();
      return result;
    } catch (error) {
      const detail: string = formatDbError(error);
      hilog.error(DOMAIN, TAG, 'demo seed failed, rolling back: %{public}s', detail);
      if (tx && !committed) {
        try {
          await tx.rollback();
        } catch (rollbackError) {
          hilog.error(DOMAIN, TAG, 'rollback failed: %{public}s', formatDbError(rollbackError));
        }
      }
      throw new Error('DemoDataService.seedDemoData failed: ' + detail);
    } finally {
      this.seeding = false;
    }
  }

  /**
   * 清除演示数据（只删三类标记行，真实数据不受影响）。
   *
   * @param context 传入时会写 `auto_seed_done = 1`，避免清除后下次启动被自动重新注入
   * @throws Error 并发调用或删除失败（事务已回滚）
   */
  async clearDemoData(context?: common.Context): Promise<DemoSeedResult> {
    if (this.clearing) {
      throw new Error('DemoDataService: clear already in progress');
    }
    const db: DatabaseHelper | null = DatabaseHelper.getInstance();
    if (!db) {
      throw new Error('DemoDataService: database not initialized');
    }

    this.clearing = true;
    let tx: relationalStore.Transaction | null = null;
    let committed: boolean = false;
    let notifications: number = 0;
    let intelligence: number = 0;
    let chatMessages: number = 0;

    try {
      const store: relationalStore.RdbStore = db.getStore();
      tx = await store.createTransaction();

      const intelPredicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates('intelligence_item');
      intelPredicates.equalTo('is_demo', 1);
      intelligence = await tx.delete(intelPredicates);

      const notifPredicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates('notification_item');
      notifPredicates.equalTo('source_type', DEMO_SOURCE);
      notifications = await tx.delete(notifPredicates);

      const chatPredicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates('chat_message');
      chatPredicates.like('session_id', DEMO_SESSION_PREFIX + '%');
      chatMessages = await tx.delete(chatPredicates);

      await tx.commit();
      committed = true;

      const result: DemoSeedResult = {
        notifications: notifications,
        intelligence: intelligence,
        chatMessages: chatMessages,
        skipped: false
      };
      hilog.info(DOMAIN, TAG, 'demo data cleared: notif=%d, intel=%d, chat=%d',
        notifications, intelligence, chatMessages);
      if (context) {
        await this.markAutoSeedDone(context);
      }
      notifyDataChanged();
      return result;
    } catch (error) {
      const detail: string = formatDbError(error);
      hilog.error(DOMAIN, TAG, 'clear demo data failed: %{public}s', detail);
      if (tx && !committed) {
        try {
          await tx.rollback();
        } catch (rollbackError) {
          hilog.error(DOMAIN, TAG, 'rollback failed: %{public}s', formatDbError(rollbackError));
        }
      }
      throw new Error('DemoDataService.clearDemoData failed: ' + detail);
    } finally {
      this.clearing = false;
    }
  }

  /** 落「已处理过演示数据」标记：此后不再自动注入 */
  async markAutoSeedDone(context: common.Context): Promise<void> {
    try {
      const pref: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
      await pref.put(KEY_AUTO_SEEDED, '1');
      await pref.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'markAutoSeedDone failed: %{public}s', formatDbError(error));
    }
  }
}
