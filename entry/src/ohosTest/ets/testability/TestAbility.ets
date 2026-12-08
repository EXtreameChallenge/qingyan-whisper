import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Hypium } from '@ohos/hypium';
import testsuite from '../test/List.test';

const ON_DESTROY_ERROR = -2;

/**
 * 测试运行状态（B1）。
 * 说明：曾尝试用 afterAll + 静态字段标记"用例已跑完"，实测在本打包结构下不可靠
 * （测试入口与 Ability 可能各自持有模块副本，静态字段不共享），故改用确定性判据：
 * 只有"能力从未进入前台"（测试根本没起来）才上报 -2；正常拆卸不再误报。
 * 用例完整性由 numtests / current / STATUS_CODE 判定（见 B3）。
 */
export class OhosTestState {
  static allDone: boolean = false;
}

/**
 * ohosTest 测试宿主 Ability。
 * 关键点：onCreate 必须调用 Hypium.hypiumTest，否则 List.test 中注册的用例不会执行。
 * 模板来源：DevEco Studio 内置 ohosTest 模板 TestAbility_withKit.ets。
 */
export default class TestAbility extends UIAbility {
  abilityDelegator: abilityDelegatorRegistry.AbilityDelegator;
  /** 是否已进入前台：用于区分"测试根本没起来"与"跑完后正常拆卸" */
  private hasForeground: boolean = false;

  constructor() {
    super();
    this.abilityDelegator = abilityDelegatorRegistry.getAbilityDelegator();
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onCreate');
    // 每轮开始时复位状态，防止上一轮残留导致看门狗失效
    OhosTestState.allDone = false;
    this.hasForeground = false;
    const abilityDelegatorArguments: abilityDelegatorRegistry.AbilityDelegatorArgs =
      abilityDelegatorRegistry.getArguments();
    hilog.info(0x0000, 'testTag', '%{public}s', 'start run testcase!!!');
    Hypium.hypiumTest(this.abilityDelegator, abilityDelegatorArguments, testsuite);
  }

  onDestroy(): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onDestroy');
    // B1（R17-B）：仅当"全部用例未跑完"时才以 -2 上报异常中断。
    // 原实现无条件上报，导致正常拆卸也会产出 TestFinished-ResultCode:-2，
    // 使按 ResultCode 判定的工具把一次全部通过的运行误判为失败。
    if (this.hasForeground) {
      // 已进入前台说明测试宿主正常启动过；此处属正常运行结束后的拆卸，不再上报 -2。
      // 用例是否全部跑完由调用方用 numtests / current / STATUS_CODE 判定。
      hilog.info(0x0000, 'testTag', '%{public}s',
        'Teardown after test host was active: skip -2 watchdog');
      return;
    }
    hilog.error(0x0000, 'testTag', '%{public}s', 'Test host never became active: report -2');
    try {
      this.abilityDelegator.finishTest('TestAbility onDestroy unexpectedly!', ON_DESTROY_ERROR, () => {});
    } catch (err) {
      const bizErr: BusinessError = err as BusinessError;
      hilog.warn(0x0000, 'testTag', 'onDestroy finishTest skipped, code: %{public}d', bizErr.code);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onWindowStageCreate');
    windowStage.loadContent('testability/pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(0x0000, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(0x0000, 'testTag', '%{public}s', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onForeground');
    this.hasForeground = true;
  }

  onBackground(): void {
    hilog.info(0x0000, 'testTag', '%{public}s', 'TestAbility onBackground');
  }
}
