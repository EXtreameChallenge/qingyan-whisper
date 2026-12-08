import { router, promptAction } from '@kit.ArkUI';
import { LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import { emitter, BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Typography, Weight, Themes, ThemeTone } from '../constants/DesignTokens';
import { AgentPreferenceService } from '../services/AgentPreferenceService';
import { ThemeService, COLOR_MODE_EVENT_ID, readIsDarkSync } from '../services/ThemeService';
import { AuthService } from '../services/AuthService';

const DOMAIN = 0x0009;
const TAG = 'LoginPage';

/**
 * R19-3 华为账号登录页。
 *
 * 全部走官方 `@kit.AccountKit` 的 LoginWithHuaweiIDButton + LoginWithHuaweiIDButtonController，
 * 不自绘登录按钮、不使用任何非官方接口。
 * 协议勾选未通过时：`setAgreementStatus(NOT_ACCEPTED)` + 按钮禁用（双保险）。
 *
 * 诚实边界：登录成功需要 AGC 创建应用后的真实 `client_id`（module.json5 metadata）
 * 与签名证书 SHA256 指纹；本工程当前为占位值，端到端登录 **NOT VERIFIED**（见交付报告）。
 */
@Entry
@ComponentV2
struct LoginPage {
  @Local agreed: boolean = false;
  @Local status: string = '';
  @Local tone: ThemeTone = Themes.HEARTHLY.light;
  private agentPref: AgentPreferenceService = AgentPreferenceService.getInstance();
  private themeService: ThemeService = ThemeService.getInstance();
  private colorSubscribed: boolean = false;
  private colorEventCallback: (data: emitter.EventData) => void = (data: emitter.EventData): void => {
    this.refreshColorMode();
  };
  private loginCtrl: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController();

  async aboutToAppear(): Promise<void> {
    // R21-DARKMODE：初始化主题明暗档（原实现恒为 OCEAN.light，深色下浅底浅字）
    const hostCtx = this.getUIContext().getHostContext();
    if (hostCtx) {
      await this.themeService.init(hostCtx);
    }
    await this.refreshColorMode();
    this.subscribeColorMode();
    if (this.agentPref.isLoggedInSync()) {
      this.status = '已登录（UnionID ' + this.maskId(this.agentPref.getUnionIdSync()) + '）';
    } else {
      this.status = '未登录';
    }
    // 协议状态：默认未同意，登录按钮不可用
    this.loginCtrl.setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED);
    // 登录结果回调：成功后把 UnionID 作为本地唯一标识落盘
    this.loginCtrl.onClickLoginWithHuaweiIDButton(
      (error: Error, credential: loginComponentManager.HuaweiIDCredential) => {
        if (error) {
          // R25：1001500001（应用指纹校验失败）必须在控制台给出明确的 AGC 排查指引，
          // 否则真机上只看到一句「登录失败」，无从下手。
          const be = error as BusinessError;
          const code: number = be.code !== undefined ? be.code : 0;
          if (code === 1001500001) {
            hilog.error(DOMAIN, TAG, 'HuaweiID login fingerprint check FAILED: code=%{public}d — %{public}s',
              code, AuthService.describeAuthError(code));
          } else {
            hilog.error(DOMAIN, TAG, 'HuaweiID login failed: code=%{public}d msg=%{public}s',
              code, String(error.message ?? error));
          }
          this.status = code > 0 ? AuthService.describeAuthError(code) : ('登录失败：' + String(error.message ?? error));
          return;
        }
        const unionId: string = credential.unionID;
        this.agentPref.setLoginState(true, unionId);
        this.status = '已登录（UnionID ' + this.maskId(unionId) + '）';
        promptAction.showToast({ message: '登录成功' });
      });
  }

  /** R22-FINAL：明暗档变化 → 重读 isDark 并刷新 tone（本页是 @Entry，onPageShow 可兜底） */
  private async refreshColorMode(): Promise<void> {
    const hostCtx = this.getUIContext().getHostContext();
    if (!hostCtx) {
      return;
    }
    const isDark: boolean = readIsDarkSync(hostCtx);
    const palette = await this.themeService.getPalette();
    this.tone = Themes.tone(palette, isDark);
  }

  private subscribeColorMode(): void {
    if (this.colorSubscribed) {
      return;
    }
    try {
      emitter.on({ eventId: COLOR_MODE_EVENT_ID }, this.colorEventCallback);
      this.colorSubscribed = true;
    } catch (error) {
      console.error('subscribe color mode failed: ' + String(error));
    }
  }

  onPageShow(): void {
    this.refreshColorMode();
  }

  aboutToDisappear(): void {
    if (this.colorSubscribed) {
      try {
        emitter.off(COLOR_MODE_EVENT_ID, this.colorEventCallback);
      } catch (error) {
        // 卸载路径不抛错
      }
      this.colorSubscribed = false;
    }
  }

  private maskId(id: string): string {
    if (id.length <= 8) {
      return id.length > 0 ? id : '未获取';
    }
    return id.substring(0, 4) + '****' + id.substring(id.length - 4);
  }

  build() {
    Column({ space: 0 }) {
      // 沉浸式画报头（与首页同语言）
      Column({ space: 10 }) {
        Text('欢迎使用')
          .fontFamily(Typography.FAMILY)
          .fontSize(13)
          .fontWeight(Weight.LIGHT)
          .fontColor($r('app.color.color_text_tertiary'))
          .letterSpacing(3)
        Text('轻言')
          .fontFamily(Typography.FAMILY)
          .fontSize(34)
          .fontWeight(Weight.TITLE)
          .fontColor($r('app.color.color_text_primary'))
        Text('登录后可同步偏好设置；情报数据始终保存在本机，不会上传。')
          .fontFamily(Typography.FAMILY)
          .fontSize(13)
          .fontWeight(Weight.LIGHT)
          .fontColor($r('app.color.color_text_secondary'))
          .lineHeight(22)
          .width('86%')
          .margin({ top: 6 })
      }
      .width('100%')
      .padding({ left: 24, right: 24, top: 40, bottom: 44 })
      .alignItems(HorizontalAlign.Start)
      .linearGradient({
        angle: 168,
        colors: [
          [this.tone.gradientTop, 0.0],
          [this.tone.gradientMid, 0.55],
          [this.tone.gradientBottom, 1.0]
        ]
      })

      Column({ space: 18 }) {
        // 协议勾选：未勾选禁止登录
        Row({ space: 10 }) {
          Checkbox()
            .select(this.agreed)
            .selectedColor(this.tone.accent)
            .onChange((value: boolean) => {
              this.agreed = value;
              this.loginCtrl.setAgreementStatus(
                value ? loginComponentManager.AgreementStatus.ACCEPTED
                      : loginComponentManager.AgreementStatus.NOT_ACCEPTED);
            })
          Text('我已阅读并同意《华为账号用户认证协议》')
            .fontFamily(Typography.FAMILY)
            .fontSize(13)
            .fontWeight(Weight.LIGHT)
            .fontColor($r('app.color.color_text_secondary'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 官方华为账号登录按钮
        LoginWithHuaweiIDButton({
          params: { style: loginComponentManager.Style.BUTTON_RED },
          controller: this.loginCtrl
        })
          .width('100%')
          .height(48)
          .enabled(this.agreed)
          .opacity(this.agreed ? 1.0 : 0.45)

        Text(this.status)
          .fontFamily(Typography.FAMILY)
          .fontSize(12)
          .fontWeight(Weight.LIGHT)
          .fontColor($r('app.color.color_text_tertiary'))

        Text('返回首页')
          .fontFamily(Typography.FAMILY)
          .fontSize(14)
          .fontColor(this.tone.accent)
          .margin({ top: 8 })
          .onClick(() => {
            router.back();
          })
      }
      .width('100%')
      .padding({ left: 24, right: 24, top: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.color_bg_page'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
