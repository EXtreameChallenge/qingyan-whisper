/**
 * TASK-03-D009-IMPLEMENT-FINAL-002：D-009 分层语义规则公开回归测试。
 * 本文件为独立测试文件，不修改冻结的 RuleEngineTest.test.ets。
 * 测试直接导入生产 classifyByRules，不复制规则副本。
 * 词表与守卫以 ERRATA-001 唯一最终方案为准，不自行扩充动作短语。
 *
 * 覆盖分组：
 * - 六条公开验收锚点（Anchor）
 * - 十条冻结样本回归镜像（FrozenRegression，输入/预期与冻结集逐字一致）
 * - 七条总调度裁决（Arbitration）
 * - 名词性/名词化/名词中心语（Nominal）
 * - 否定与控制动词嵌套（Negation）
 * - 已完成态（Completed）
 * - 接收宾语 vs 独立后续动作（ReceiveObject）
 * - B 类「交」复合词与交接/交付（JiaoCompound）
 * - 合法待办防漏判（LegalTodo）
 * - 辅助信号/礼貌/疑问（AuxSignal）
 * - 分类优先级（Priority）
 */

import { describe, it, expect, TestType } from '@ohos/hypium';
import { IntelligenceCategory } from '../../../main/ets/models/IntelligenceItem';
import { classifyByRules } from '../../../main/ets/ai/RuleClassifier';

interface SemanticTestCase {
  input: string;
  expected: IntelligenceCategory;
  description: string;
}

function runCases(groupName: string, cases: Array<SemanticTestCase>): void {
  describe(groupName, () => {
    cases.forEach((testCase: SemanticTestCase, index: number) => {
      it(`${groupName} ${index + 1}: ${testCase.description}`, TestType.FUNCTION, () => {
        const result: IntelligenceCategory = classifyByRules(testCase.input);
        expect(result).assertEqual(testCase.expected);
      });
    });
  });
}

export default function testRuleClassifierSemantic() {
  // ==================== 六条公开验收锚点 ====================
  const anchorCases: Array<SemanticTestCase> = [
    { input: '请明天交报告', expected: IntelligenceCategory.TODO, description: '锚点1：明确请求+动作「交」+对象「报告」' },
    { input: '请注意查收快递里的提交材料', expected: IntelligenceCategory.OTHER, description: '锚点2：名词性「提交材料」不触发' },
    { input: '截止日期为明天', expected: IntelligenceCategory.OTHER, description: '锚点3：只有日期说明，无行动意图' },
    { input: '需要帮忙吗', expected: IntelligenceCategory.OTHER, description: '锚点4：疑问中的「需要」不触发' },
    { input: '请在周五前提交最终报告', expected: IntelligenceCategory.TODO, description: '锚点5：明确请求、动作、对象' },
    { input: '需要在今天下班前完成部署', expected: IntelligenceCategory.TODO, description: '锚点6：明确行动要求、动作、对象' }
  ];
  runCases('D009AnchorTests', anchorCases);

  // ==================== 十条冻结样本回归镜像（不修改冻结文件） ====================
  const frozenCases: Array<SemanticTestCase> = [
    { input: '请注意查收快递', expected: IntelligenceCategory.OTHER, description: '冻结1：查收非动作词' },
    { input: '@我 请注意明天交报告', expected: IntelligenceCategory.MENTION_ME, description: '冻结2：@我 优先于 TODO' },
    { input: '今天要写好多代码，烦死了', expected: IntelligenceCategory.OTHER, description: '冻结3：「写」不在词表+情绪叙述' },
    { input: '@所有人 明天下午3点开会', expected: IntelligenceCategory.IMPORTANT, description: '冻结4：@所有人 强重要' },
    { input: '@我 请确认一下明天的会议时间', expected: IntelligenceCategory.MENTION_ME, description: '冻结5：@我/请确认' },
    { input: '请大家本周五前提交项目报告', expected: IntelligenceCategory.TODO, description: '冻结6：提交+请+本周五语境' },
    { input: '关于调休的通知已发布，供大家参考', expected: IntelligenceCategory.OTHER, description: '冻结7：无动作短语' },
    { input: '重要通知：本季度报告下周一截止', expected: IntelligenceCategory.IMPORTANT, description: '冻结8：重要通知 强重要' },
    { input: '这个文件发群里吧', expected: IntelligenceCategory.TODO, description: '冻结9：发群里 A 类' },
    { input: '哈哈哈哈哈这个表情包太好笑了', expected: IntelligenceCategory.OTHER, description: '冻结10：无动作短语' }
  ];
  runCases('D009FrozenRegressionTests', frozenCases);

  // ==================== 七条总调度裁决 ====================
  const arbitrationCases: Array<SemanticTestCase> = [
    { input: '已安排周五提交报告', expected: IntelligenceCategory.TODO, description: '裁决1：已完成的是「安排」，未来「提交」仍待执行' },
    { input: '请准时', expected: IntelligenceCategory.OTHER, description: '裁决2：缺乏明确可执行动作与对象' },
    { input: '我负责周五提交报告', expected: IntelligenceCategory.TODO, description: '裁决3：承诺标记「负责」保留真实任务承诺' },
    { input: '别忘记交报告', expected: IntelligenceCategory.TODO, description: '裁决4：否定作用于「忘记」，内嵌「交报告」保留' },
    { input: '不要安排提交报告', expected: IntelligenceCategory.OTHER, description: '裁决5：取消型控制动词「安排」排除内嵌动作' },
    { input: '我不希望他提交报告', expected: IntelligenceCategory.OTHER, description: '裁决6：取消型控制动词「希望」排除内嵌动作' },
    { input: '我记得明天开会', expected: IntelligenceCategory.OTHER, description: '裁决7：「开会」不在词表，自然归 OTHER，无第一人称兜底' }
  ];
  runCases('D009ArbitrationTests', arbitrationCases);

  // ==================== 名词性/名词化/名词中心语 ====================
  const nominalCases: Array<SemanticTestCase> = [
    { input: '完成情况已统计', expected: IntelligenceCategory.OTHER, description: 'G6：「完成」右邻「情况」名词化' },
    { input: '项目处理流程已更新', expected: IntelligenceCategory.OTHER, description: 'G6：「处理」右邻「流程」名词化且无语境' },
    { input: '会议安排已发布', expected: IntelligenceCategory.OTHER, description: 'G6-NOUNLEFT：「安排」左邻「会议」名词中心语' },
    { input: '本次活动准备事项', expected: IntelligenceCategory.OTHER, description: 'G6：「准备」无语境+右邻「事项」' },
    { input: '参加人数已经统计', expected: IntelligenceCategory.OTHER, description: 'G6：「参加」右邻「人数」且无语境' },
    { input: '交报告的流程已发布', expected: IntelligenceCategory.OTHER, description: 'G1：「交报告」右邻「的」名词修饰' },
    { input: '发群里的文件已经整理好', expected: IntelligenceCategory.OTHER, description: 'G1：「发群里」右邻「的」名词修饰' },
    { input: '交材料清单已更新', expected: IntelligenceCategory.OTHER, description: 'G6：「交材料」右邻「清单」名词化' },
    { input: '会议安排明天发布', expected: IntelligenceCategory.OTHER, description: 'G6-NOUNLEFT：「安排」左邻「会议」' },
    { input: '处理流程已经更新', expected: IntelligenceCategory.OTHER, description: 'G6：「处理」右邻「流程」' },
    { input: '入职提交材料清单', expected: IntelligenceCategory.OTHER, description: '名词中心语「清单」+无指令语境' },
    { input: '关于提交报告的流程已发布', expected: IntelligenceCategory.OTHER, description: '子串绕过：提交位于名词性流程说明中' },
    { input: '交作业是学生的事', expected: IntelligenceCategory.OTHER, description: 'G5：「交作业」右邻「是」主语/定义' },
    { input: '请查收附件中的提交文档', expected: IntelligenceCategory.OTHER, description: 'G1(的)+G2(查收宾语)' },
    { input: '请查收附件中的提交材料', expected: IntelligenceCategory.OTHER, description: 'G1(的)+G2(查收宾语)' },
    { input: '请交文件清单', expected: IntelligenceCategory.OTHER, description: '「交」后「文」非续字白名单、非 A 类短语，清单名词化，无动作候选' }
  ];
  runCases('D009NominalTests', nominalCases);

  // ==================== 否定与控制动词嵌套 ====================
  const negationCases: Array<SemanticTestCase> = [
    { input: '今天不要交报告', expected: IntelligenceCategory.OTHER, description: 'G3 直接否定：不要+交报告，无介入动词' },
    { input: '不要安排提交报告', expected: IntelligenceCategory.OTHER, description: 'G3 取消型「安排」排除内嵌提交' },
    { input: '我不希望他提交报告', expected: IntelligenceCategory.OTHER, description: 'G3 取消型「希望」排除内嵌提交' },
    { input: '不要忘记交报告', expected: IntelligenceCategory.TODO, description: 'G3 保留型「忘记」内嵌交报告保留' },
    { input: '别忘记交报告', expected: IntelligenceCategory.TODO, description: 'G3 保留型「忘记」内嵌交报告保留' },
    { input: '别忘了交报告', expected: IntelligenceCategory.TODO, description: 'G3 保留型「忘了」内嵌交报告保留' }
  ];
  runCases('D009NegationTests', negationCases);

  // ==================== 已完成态 ====================
  const completedCases: Array<SemanticTestCase> = [
    { input: '我已经提交报告', expected: IntelligenceCategory.OTHER, description: 'G4：左侧「已经」排除' },
    { input: '我昨天提交了报告', expected: IntelligenceCategory.OTHER, description: 'G4：右侧「了」排除' },
    { input: '我已经完成了部署', expected: IntelligenceCategory.OTHER, description: 'G4：左侧「已经」排除' },
    { input: '我已经交了报告', expected: IntelligenceCategory.OTHER, description: 'G4：左侧「已经」+右侧「了」排除' },
    { input: '我记得已经提交报告', expected: IntelligenceCategory.OTHER, description: 'G4：「已经」排除提交' }
  ];
  runCases('D009CompletedTests', completedCases);

  // ==================== G2 接收宾语 vs 独立后续动作 ====================
  const receiveCases: Array<SemanticTestCase> = [
    { input: '请查收附件中的提交材料', expected: IntelligenceCategory.OTHER, description: 'G2：提交为查收宾语，无时序/介入动词' },
    { input: '请查收附件，并于周五前提交报告', expected: IntelligenceCategory.TODO, description: 'G2 不触发：逗号分隔+距离>6，提交独立动作' },
    { input: '请查收附件后提交报告', expected: IntelligenceCategory.TODO, description: 'G2 不触发：含时序标记「后」，提交独立动作' },
    { input: '请收到材料后安排人员提交报告', expected: IntelligenceCategory.TODO, description: 'G2 不触发：含「后」+介入动词「安排」' }
  ];
  runCases('D009ReceiveObjectTests', receiveCases);

  // ==================== B 类「交」复合词与交接/交付 ====================
  const jiaoCases: Array<SemanticTestCase> = [
    { input: '我去交通局办事', expected: IntelligenceCategory.OTHER, description: '「交通」为复合名词，不触发交' },
    { input: '请交警协助处理', expected: IntelligenceCategory.TODO, description: '「交警」不误触发交；处理+请→C类 TODO' },
    { input: '请交', expected: IntelligenceCategory.TODO, description: 'B类：请交，交位于句末' },
    { input: '请交作业', expected: IntelligenceCategory.TODO, description: 'A类交作业' },
    { input: '请交报告', expected: IntelligenceCategory.TODO, description: 'A类交报告' },
    { input: '请交接工作', expected: IntelligenceCategory.TODO, description: 'B类：交后「接」白名单，交接真实行动' },
    { input: '请交付方案', expected: IntelligenceCategory.TODO, description: 'B类：交后「付」白名单，交付真实行动' },
    { input: '交通', expected: IntelligenceCategory.OTHER, description: '复合名词不触发' },
    { input: '交流', expected: IntelligenceCategory.OTHER, description: '复合名词不触发' },
    { input: '交叉', expected: IntelligenceCategory.OTHER, description: '复合名词不触发' },
    { input: '交换', expected: IntelligenceCategory.OTHER, description: '复合名词不触发' },
    { input: '交朋友', expected: IntelligenceCategory.OTHER, description: '复合名词不触发' },
    { input: '请交文件', expected: IntelligenceCategory.OTHER, description: '「交」后「文」非续字白名单，「文件」不在 A 类短语表，不触发 TODO' }
  ];
  runCases('D009JiaoCompoundTests', jiaoCases);

  // ==================== 合法待办防漏判 ====================
  const legalTodoCases: Array<SemanticTestCase> = [
    { input: '请准时参加会议', expected: IntelligenceCategory.TODO, description: '参加+请指令语境' },
    { input: '记得提交报告', expected: IntelligenceCategory.TODO, description: '提交+记得近距指令语境' },
    { input: '安排周五提交报告', expected: IntelligenceCategory.TODO, description: '提交+周五时限语境' },
    { input: '明天提交报告', expected: IntelligenceCategory.TODO, description: '提交+明天时限语境' },
    { input: '请完成部署', expected: IntelligenceCategory.TODO, description: '完成+请指令语境' },
    { input: '完成部署后同步通知', expected: IntelligenceCategory.TODO, description: '完成+时序「后」语境' },
    { input: '下周一截止提交', expected: IntelligenceCategory.TODO, description: '提交+截止时限语境' },
    { input: '交作业', expected: IntelligenceCategory.TODO, description: 'A类交作业' },
    { input: '请在周五前提交', expected: IntelligenceCategory.TODO, description: '提交+请+周五语境' },
    { input: '明天交报告', expected: IntelligenceCategory.TODO, description: 'A类交报告+明天' },
    { input: '我负责周五提交报告', expected: IntelligenceCategory.TODO, description: '承诺标记「负责」+周五语境' },
    { input: '我需要准备一下简历', expected: IntelligenceCategory.TODO, description: '准备+需要指令语境' }
  ];
  runCases('D009LegalTodoTests', legalTodoCases);

  // ==================== 辅助信号/礼貌/疑问 ====================
  const auxSignalCases: Array<SemanticTestCase> = [
    { input: '请多关照', expected: IntelligenceCategory.OTHER, description: '礼貌套语无动作' },
    { input: '请慢走', expected: IntelligenceCategory.OTHER, description: '礼貌用语无待办动作' },
    { input: '今天要加班到好晚啊', expected: IntelligenceCategory.OTHER, description: '个人情绪叙述' },
    { input: '你需要什么帮助吗', expected: IntelligenceCategory.OTHER, description: '疑问句中的需要，无动作' },
    { input: '截止时间是明天下午5点', expected: IntelligenceCategory.OTHER, description: '只有时间说明无动作' },
    { input: '这个需要再确认一下', expected: IntelligenceCategory.OTHER, description: '「确认」不在动作词表（仅请确认属 MENTION）' }
  ];
  runCases('D009AuxSignalTests', auxSignalCases);

  // ==================== 分类优先级 ====================
  const priorityCases: Array<SemanticTestCase> = [
    { input: '重要通知：请大家提交报告', expected: IntelligenceCategory.IMPORTANT, description: 'L1 强重要优先级高于 TODO' },
    { input: '@我 请确认提交时间', expected: IntelligenceCategory.MENTION_ME, description: 'L2 @我 优先级高于 TODO' }
  ];
  runCases('D009PriorityTests', priorityCases);
}
