import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit';
import { UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'testTag';
const TEST_ABILITY_NAME = 'TestAbility';

function onAbilityCreateCallback(ability: UIAbility): void {
  hilog.info(DOMAIN, TAG, '%{public}s', 'onAbilityCreateCallback');
}

function addAbilityMonitorCallback(err: BusinessError): void {
  hilog.info(DOMAIN, TAG, 'addAbilityMonitorCallback : %{public}s', JSON.stringify(err));
}

/**
 * ohosTest 测试运行器。
 * 位置约定：ets/testrunner/OpenHarmonyTestRunner.ets（aa test -s unittest 按此路径加载）。
 * 关键点：必须 implements TestRunner（TestRunner 是 interface，不可 extends），
 * 且 onRun 必须启动 TestAbility，否则用例不会被执行。
 * 模板来源：DevEco Studio 内置 ohosTest 模板 OpenHarmonyTestRunner.ets。
 */
export default class OpenHarmonyTestRunner implements TestRunner {
  constructor() {
  }

  onPrepare(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'OpenHarmonyTestRunner OnPrepare');
  }

  onRun(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'OpenHarmonyTestRunner onRun run');
    const abilityDelegatorArguments: abilityDelegatorRegistry.AbilityDelegatorArgs =
      abilityDelegatorRegistry.getArguments();
    const abilityDelegator: abilityDelegatorRegistry.AbilityDelegator =
      abilityDelegatorRegistry.getAbilityDelegator();
    const bundleName: string = abilityDelegatorArguments.bundleName;
    const moduleName: string = abilityDelegatorArguments.parameters['-m'];

    const monitor: abilityDelegatorRegistry.AbilityMonitor = {
      abilityName: TEST_ABILITY_NAME,
      moduleName: moduleName,
      onAbilityCreate: onAbilityCreateCallback
    };
    abilityDelegator.addAbilityMonitor(monitor, addAbilityMonitorCallback);

    const want: Want = {
      bundleName: bundleName,
      abilityName: TEST_ABILITY_NAME,
      moduleName: moduleName
    };
    abilityDelegator.startAbility(want, (err: BusinessError) => {
      hilog.info(DOMAIN, TAG, 'startAbility : err : %{public}s', JSON.stringify(err));
    });
    hilog.info(DOMAIN, TAG, '%{public}s', 'OpenHarmonyTestRunner onRun end');
  }
}
