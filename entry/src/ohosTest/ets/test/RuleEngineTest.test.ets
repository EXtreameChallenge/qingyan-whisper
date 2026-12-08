/**
 * TASK-03-R1：规则引擎分类测试。
 * 直接导入生产逻辑 RuleClassifier.classifyByRules（与 AIExtractService 同源），
 * 不复制关键词规则。
 *
 * 测试集：TASK-03 正式冻结的 10 条样本。
 * TASK-05-IMPLEMENT-001：新增行动项提取和时间解析测试。
 * TASK-05-IMPLEMENT-FIX-002：修复中文数字、星期前缀、时间边界测试。
 */

import { describe, it, expect, TestType } from '@ohos/hypium';
import { IntelligenceCategory } from '../../../main/ets/models/IntelligenceItem';
import { classifyByRules, extractActionItem, extractDueTime, extractTodoDetails, TodoExtractionResult } from '../../../main/ets/ai/RuleClassifier';

/**
 * TASK-03 冻结测试用例结构（ArkTS 严格类型 interface）。
 */
interface FrozenTestCase {
  input: string;
  expected: IntelligenceCategory;
}

/** 时间解析测试用例结构 */
interface DueTimeTestCase {
  input: string;
  baseTimestamp: number; // 消息基准时间
  expected: string;
  description: string;
}

/** 行动项提取测试用例结构 */
interface ActionItemTestCase {
  input: string;
  expected: string;
}

export default function testRuleEngine() {
  // ==================== TASK-03 冻结样本（逐字保留） ====================
  describe('RuleEngineTests', () => {
    const frozenT03Cases: Array<FrozenTestCase> = [
      { input: '请注意查收快递', expected: IntelligenceCategory.OTHER },
      { input: '@我 请注意明天交报告', expected: IntelligenceCategory.MENTION_ME },
      { input: '今天要写好多代码，烦死了', expected: IntelligenceCategory.OTHER },
      { input: '@所有人 明天下午3点开会', expected: IntelligenceCategory.IMPORTANT },
      { input: '@我 请确认一下明天的会议时间', expected: IntelligenceCategory.MENTION_ME },
      { input: '请大家本周五前提交项目报告', expected: IntelligenceCategory.TODO },
      { input: '关于调休的通知已发布，供大家参考', expected: IntelligenceCategory.OTHER },
      { input: '重要通知：本季度报告下周一截止', expected: IntelligenceCategory.IMPORTANT },
      { input: '这个文件发群里吧', expected: IntelligenceCategory.TODO },
      { input: '哈哈哈哈哈这个表情包太好笑了', expected: IntelligenceCategory.OTHER }
    ];

    frozenT03Cases.forEach((testCase: FrozenTestCase, index: number) => {
      it(`case ${index + 1}: ${testCase.input}`, TestType.FUNCTION, () => {
        const result: IntelligenceCategory = classifyByRules(testCase.input);
        expect(result).assertEqual(testCase.expected);
      });
    });
  });

  // ==================== 行动项提取测试 ====================
  describe('ActionItemExtractionTests', () => {
    const actionItemCases: Array<ActionItemTestCase> = [
      { input: '请大家本周五前提交项目报告', expected: '提交项目报告' },
      { input: '这个文件发群里吧', expected: '这个文件发群里吧' },
      { input: '@我 请确认一下明天的会议时间', expected: '确认一下明天的会议时间' },
      { input: '@所有人 明天下午3点开会', expected: '开会' },
      { input: '请大家在明天下午三点之前提交项目报告', expected: '提交项目报告' },
      { input: '@我 麻烦今天晚上八点确认会议安排', expected: '确认会议安排' },
      // TASK-05-IMPLEMENT-FIX-003 新增
      { input: '本周五截止提交项目报告', expected: '提交项目报告' },
      { input: '请大家今天提前准备会议材料', expected: '提前准备会议材料' },
      { input: '重点工作明天15点提交', expected: '重点工作提交' }
    ];

    actionItemCases.forEach((testCase: ActionItemTestCase, index: number) => {
      it(`actionItem ${index + 1}: ${testCase.input}`, TestType.FUNCTION, () => {
        const result: string = extractActionItem(testCase.input);
        expect(result).assertEqual(testCase.expected);
      });
    });
  });

  // ==================== 时间解析测试 ====================
  describe('DueTimeExtractionTests', () => {
    // 基准时间：2026-11-08 10:00:00（周日，getDay()=0）
    const baseTime = new Date(2026, 10, 8, 10, 0, 0).getTime();

    const dueTimeCases: Array<DueTimeTestCase> = [
      // ---- 基础时间解析 ----
      {
        input: '明天下午三点交报告',
        baseTimestamp: baseTime,
        expected: '2026-11-09T15:00:00',
        description: '明天下午三点 → 第二天 15:00'
      },
      {
        input: '今天晚上八点记得开会',
        baseTimestamp: baseTime,
        expected: '2026-11-08T20:00:00',
        description: '今天晚上八点 → 当天 20:00'
      },
      {
        input: '后天上午十点提交作业',
        baseTimestamp: baseTime,
        expected: '2026-11-10T10:00:00',
        description: '后天上午十点 → 第三天 10:00'
      },
      {
        input: '明天下午三点半开会',
        baseTimestamp: baseTime,
        expected: '2026-11-09T15:30:00',
        description: '明天下午三点半 → 第二天 15:30'
      },
      // ---- 截止表达 ----
      {
        input: '下周一截止提交',
        baseTimestamp: baseTime,
        expected: '2026-11-16T23:59:59',
        description: '下周一截止 → 下周一 23:59:59'
      },
      {
        input: '本周五前提交项目报告',
        baseTimestamp: baseTime,
        expected: '2026-11-13T23:59:59',
        description: '本周五前 → 本周五 23:59:59'
      },
      // ---- 星期前缀精确匹配 ----
      {
        input: '周五下午三点开会',
        baseTimestamp: baseTime,
        expected: '2026-11-13T15:00:00',
        description: '周五下午三点（无前缀）→ 本周五 15:00'
      },
      {
        input: '下周五下午三点开会',
        baseTimestamp: baseTime,
        expected: '2026-11-20T15:00:00',
        description: '下周五下午三点 → 下周五 15:00'
      },
      {
        input: '本周五截止',
        baseTimestamp: baseTime,
        expected: '2026-11-13T23:59:59',
        description: '本周五截止 → 本周五 23:59:59'
      },
      // ---- 时间边界 ----
      {
        input: '今天晚上12点开会',
        baseTimestamp: baseTime,
        expected: '2026-11-09T00:00:00',
        description: '今天晚上12点 → 次日 00:00'
      },
      {
        input: '今天上午12点起床',
        baseTimestamp: baseTime,
        expected: '2026-11-08T00:00:00',
        description: '今天上午12点 → 当日 00:00'
      },
      {
        input: '今天中午12点吃饭',
        baseTimestamp: baseTime,
        expected: '2026-11-08T12:00:00',
        description: '今天中午12点 → 当日 12:00'
      },
      {
        input: '今天凌晨2点出发',
        baseTimestamp: baseTime,
        expected: '2026-11-08T02:00:00',
        description: '今天凌晨2点 → 当日 02:00'
      },
      {
        input: '明天15点开会',
        baseTimestamp: baseTime,
        expected: '2026-11-09T15:00:00',
        description: '明天15点（24小时制）→ 第二天 15:00'
      },
      {
        input: '半小时后开会',
        baseTimestamp: baseTime,
        expected: '2026-11-08T10:30:00',
        description: '半小时后 → 基准时间 + 30 分钟'
      },
      // ---- 不明确时间留空 ----
      {
        input: '今天要写好多代码',
        baseTimestamp: baseTime,
        expected: '',
        description: '只有今天没有时间点 → 留空'
      },
      {
        input: '这个文件发群里吧',
        baseTimestamp: baseTime,
        expected: '',
        description: '无日期无时间 → 留空'
      },
      // TASK-05-IMPLEMENT-FIX-003 新增反例
      {
        input: '今天要提前准备会议材料',
        baseTimestamp: baseTime,
        expected: '',
        description: '今天+提前（非截止词）→ 留空'
      },
      {
        input: '明天提前确认项目安排',
        baseTimestamp: baseTime,
        expected: '',
        description: '明天+提前（非截止词）→ 留空'
      },
      {
        input: '明天下午三点之前提交报告',
        baseTimestamp: baseTime,
        expected: '2026-11-09T15:00:00',
        description: '明天下午三点之前 → 有具体时间点，用15:00而非23:59:59'
      }
    ];

    dueTimeCases.forEach((testCase: DueTimeTestCase, index: number) => {
      it(`dueTime ${index + 1}: ${testCase.description}`, TestType.FUNCTION, () => {
        const result: string = extractDueTime(testCase.input, testCase.baseTimestamp);
        expect(result).assertEqual(testCase.expected);
      });
    });
  });

  // ==================== 集成测试 ====================
  describe('TodoExtractionIntegrationTests', () => {
    const baseTime = new Date(2026, 10, 8, 10, 0, 0).getTime();

    it('TODO message with due time', TestType.FUNCTION, () => {
      const result: TodoExtractionResult = extractTodoDetails('请大家明天下午三点提交项目报告', baseTime);
      expect(result.actionItem.length > 0).assertTrue();
      expect(result.dueTime).assertEqual('2026-11-09T15:00:00');
    });

    it('TODO message without due time', TestType.FUNCTION, () => {
      const result: TodoExtractionResult = extractTodoDetails('这个文件发群里吧', baseTime);
      expect(result.actionItem.length > 0).assertTrue();
      expect(result.dueTime).assertEqual('');
    });
  });
}
