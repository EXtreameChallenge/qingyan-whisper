import { router, promptAction, TextModifier   , uiObserver } from '@kit.ArkUI';
import { LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import { common, bundleManager } from '@kit.AbilityKit';
import { emitter } from '@kit.BasicServicesKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Typography, Weight, Themes, ThemePalette, ThemeTone, FontSize, Radius, Spacing, ShadowToken, MotionToken, Layout } from '../constants/DesignTokens';
import { AgentPreferenceService } from '../services/AgentPreferenceService';
import { ThemeService, COLOR_MODE_EVENT_ID, readIsDarkSync } from '../services/ThemeService';
import { AuthService, AuthResult, AuthProfile } from '../services/AuthService';
import { AppPasswordService } from '../services/AppPasswordService';
import { WindowMetricsService } from '../services/WindowMetricsService';
import { EmptyState } from '../components/EmptyState';
import { AppLockService } from '../services/AppLockService';

/**
 * R19-NAV：「我的」页（ProfilePage）—— 个性化配置与账号中心
 *
 * 分组结构（任务书 §一.4）：
 *   顶部：华为账号登录/登出卡片
 *   分组 1（安全与隐私）：应用锁开关、隐私中心入口
 *   分组 2（个性化）：主题风格（深海蓝/晨曦橙/森林绿）
 *   分组 3（AI 引擎）：API 配置入口、提炼偏好（RAG）
 *   分组 4（关于）：版本信息、清空数据
 */
@ComponentV2
export struct ProfilePage {
  /** R26：统一断点状态（红线），判定收敛在 WindowMetricsService.isWideBp */
  @Env(SystemProperties.BREAK_POINT) bpInfo: uiObserver.WindowSizeLayoutBreakpointInfo;
  /** R26 Master-Detail：'' = 未选中（右侧 Empty State） */
  @Local menuKey: string = '';
  private menuKeys: string[] = ['account', 'security', 'personalize', 'ai', 'about'];
  private menuLabels: string[] = ['账号信息', '安全与隐私', '个性化', 'AI 引擎', '关于'];
  /** R25：系统底部避让（vp），由 Index @Provider 下发 */
  @Consumer('bottomInset') bottomInset: number = 0;
  @Local appLock: boolean = false;
  /** v1.11.2：关于页版本号，动态读取安装包 versionName */
  @Local versionLabel: string = '';
  @Local loggedIn: boolean = false;
  @Local unionLabel: string = '未登录';
  @Local extractPref: string = '';
  @Local paletteId: string = 'hearthly';
  @Local tone: ThemeTone = Themes.HEARTHLY.light;
  /** R21-DARKMODE：明暗档位。原实现写死 false（恒浅色档），深色模式下登录卡浅底浅字 */
  @Local isDark: boolean = false;
  // ===== R20 缺口一：华为账号真实登录 =====
  @Local showLoginPanel: boolean = false;
  @Local agreed: boolean = false;
  @Local loginStatus: string = '';
  @Local nickName: string = '';
  @Local avatarUri: string = '';
  private authService: AuthService = AuthService.getInstance();
  private loginCtrl: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController();

  private agentPref: AgentPreferenceService = AgentPreferenceService.getInstance();
  /** R25-D1：密码兜底的状态展示与开启引导 */
  private pwdService: AppPasswordService = AppPasswordService.getInstance();
  private lockService: AppLockService = AppLockService.getInstance();
  @Local hasAppPassword: boolean = false;
  private themeService: ThemeService = ThemeService.getInstance();
  private colorSubscribed: boolean = false;
  private colorEventCallback: (data: emitter.EventData) => void = (data: emitter.EventData): void => {
    this.refreshColorMode();
  };

  /** R22-FINAL：明暗档变化 → 重读 isDark 并刷新 tone */
  private refreshColorMode(): void {
    const hostContext = this.getUIContext().getHostContext();
    if (!hostContext) {
      return;
    }
    this.isDark = readIsDarkSync(hostContext);
    this.tone = Themes.tone(Themes.byId(this.paletteId), this.isDark);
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

  async aboutToAppear(): Promise<void> {
    // v1.11.2：版本号改为动态读取安装包真实 versionName，杜绝硬编码过期（原写死 1.10.0）
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.versionLabel = info.versionName;
    } catch (e) {
      this.versionLabel = '未知';
    }
    const hostCtx = this.getUIContext().getHostContext();
    if (hostCtx) {
      await this.themeService.init(hostCtx);
      await this.agentPref.init(hostCtx);
      await this.authService.init(hostCtx);
    }
    const palette = await this.themeService.getPalette();
    this.paletteId = palette.id;
    // R21-DARKMODE：按系统 colorMode 选明暗档（原写死 false 导致深色下登录卡浅底浅字）
    // R22-FINAL：抽成 readIsDarkSync + 订阅明暗档变化，闭合「热切换后 tone 停留旧档」缺口
    const hostContext = this.getUIContext().getHostContext();
    if (hostContext) {
      this.isDark = readIsDarkSync(hostContext);
    }
    this.tone = Themes.tone(palette, this.isDark);
    this.subscribeColorMode();
    this.appLock = await this.agentPref.isAppLockEnabled();
    this.hasAppPassword = await this.pwdService.hasPassword();
    this.loggedIn = this.authService.isLoggedIn();
    const uid: string = this.authService.getUnionId();
    this.unionLabel = this.loggedIn ? ('UnionID ' + this.maskId(uid)) : '未登录';
    this.nickName = this.authService.getNickName();
    this.avatarUri = this.authService.getAvatarUri();
    this.extractPref = await this.agentPref.getExtractPref();
    this.bindLoginButton();
    // R20：未登录时尝试静默登录（forceLogin=false，无 UI；失败仅记录，不打扰用户）
    if (!this.loggedIn && hostCtx) {
      this.trySilentLogin(hostCtx);
    }
  }

  /**
   * R25-D1：开启应用锁时的风险提示。
   * 设备没有生物识别又没设密码，就只剩「模拟验证」——虽然不会死锁，
   * 但等于没锁；这里主动把用户推到密码设置页，而不是让他事后才发现。
   */
  private async onLockEnabled(): Promise<void> {
    this.hasAppPassword = await this.pwdService.hasPassword();
    const bio: boolean = this.lockService.isBiometricAvailable();
    if (bio && this.hasAppPassword) {
      promptAction.showToast({ message: '应用锁已开启' });
      return;
    }
    if (!bio && !this.hasAppPassword) {
      promptAction.showToast({ message: '本机无生物识别，请先设置应用锁密码', duration: 4000 });
      router.pushUrl({ url: 'pages/AppLockPassword' });
      return;
    }
    if (!bio) {
      promptAction.showToast({ message: '应用锁已开启，解锁将使用密码' });
      return;
    }
    promptAction.showToast({ message: '应用锁已开启' });
  }

  private async refreshPwdState(): Promise<void> {
    const has: boolean = await this.pwdService.hasPassword();
    if (has !== this.hasAppPassword) {
      this.hasAppPassword = has;
    }
  }

  /** 官方登录按钮回调：成功即把 UnionID 落盘并刷新「我的」页状态 */
  private bindLoginButton(): void {
    this.loginCtrl.setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED);
    this.loginCtrl.onClickLoginWithHuaweiIDButton(
      (error: Error, credential: loginComponentManager.HuaweiIDCredential) => {
        if (error) {
          // R25：官方按钮回调的 error 带 BusinessError.code，1001500001 需给出 AGC 指纹排查指引
          const be = error as BusinessError;
          const code: number = be.code !== undefined ? be.code : 0;
          this.loginStatus = code > 0
            ? AuthService.describeAuthError(code)
            : ('登录失败：' + String(error.message ?? error));
          return;
        }
        const unionId: string = credential.unionID;
        this.authService.persistLogin(unionId)
          .then((): void => {
            this.loggedIn = true;
            this.unionLabel = 'UnionID ' + this.maskId(unionId);
            this.loginStatus = '登录成功';
            this.showLoginPanel = false;
            promptAction.showToast({ message: '华为账号登录成功' });
            const ctx = this.getUIContext().getHostContext();
            if (ctx) {
              this.loadProfile(ctx);
            }
          })
          .catch((err: Error): void => {
            this.loginStatus = '登录态保存失败：' + err.message;
          });
      });
  }

  /** 拉取昵称/头像（profile scope）；AGC 未配置时返回空，界面回退为脱敏 UnionID */
  private async loadProfile(context: common.Context): Promise<void> {
    const profile: AuthProfile = await this.authService.fetchProfile(context);
    this.nickName = profile.nickName;
    this.avatarUri = profile.avatarUri;
  }

  private trySilentLogin(context: common.Context): void {
    this.authService.silentLogin(context)
      .then((result: AuthResult): void => {
        if (result.ok) {
          this.loggedIn = true;
          this.unionLabel = 'UnionID ' + this.maskId(result.unionId);
          this.loginStatus = '已通过华为账号静默登录';
        } else {
          this.loginStatus = '未登录（' + result.message + '）';
        }
      })
      .catch((error: Error): void => {
        this.loginStatus = '静默登录异常：' + error.message;
      });
  }

  private async doLogout(): Promise<void> {
    await this.authService.logout();
    this.loggedIn = false;
    this.unionLabel = '未登录';
    this.nickName = '';
    this.avatarUri = '';
    this.showLoginPanel = false;
    promptAction.showToast({ message: '已退出登录' });
  }

  private maskId(id: string): string {
    if (id.length <= 8) {
      return id.length > 0 ? id : '未获取';
    }
    return id.substring(0, 4) + '****' + id.substring(id.length - 4);
  }

  @Builder
  secSecurity() {
          // ===== 分组 1：安全与隐私 =====
          Text('安全与隐私')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontColor($r('app.color.color_text_tertiary'))
            .width('100%')
            .padding({ left: 4, bottom: 8 })
            .margin({ top: 24 })

          Column({ space: 0 }) {
            // 应用锁
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('应用锁')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(15)
                  .fontWeight(Weight.TITLE)
                  .fontColor($r('app.color.color_text_primary'))
                Text('开启后每次启动需指纹/面容验证')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(FontSize.MICRO)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.appLock })
                .selectedColor(this.tone.accent)
                .onChange((isOn: boolean) => {
                  this.appLock = isOn;
                  this.agentPref.setAppLock(isOn);
                  if (isOn) {
                    this.onLockEnabled();
                  } else {
                    promptAction.showToast({ message: '应用锁已关闭' });
                  }
                })
            }
            .width('100%')
            .padding(16)
            .onClick(() => {})

            this.divider()

            // R25-D1：应用锁密码（生物识别失败/不可用时的唯一活路，必须可见可达）
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('应用锁密码')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(15)
                  .fontWeight(Weight.BODY)
                  .fontColor($r('app.color.color_text_primary'))
                Text(this.hasAppPassword
                  ? (this.lockService.isBiometricAvailable() ? '已设置 · 指纹失败时可改用密码' : '已设置 · 本机无生物识别，解锁将使用密码')
                  : (this.lockService.isBiometricAvailable() ? '未设置 · 建议设置，避免识别失败后进不去' : '未设置 · 本机无生物识别，强烈建议立即设置'))
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(FontSize.MICRO)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('›')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(18)
                .fontColor($r('app.color.color_text_tertiary'))
            }
            .width('100%')
            .padding(16)
            .onClick(() => {
              router.pushUrl({ url: 'pages/AppLockPassword' });
            })
            // 从密码页返回后本页不会重建，靠可见性变化回读一次密码状态
            .onVisibleAreaChange([0.0, 1.0], (isVisible: boolean) => {
              if (isVisible) {
                this.refreshPwdState();
              }
            })

            this.divider()

            // 隐私中心
            Row({ space: 12 }) {
              Text('隐私与安全中心')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(15)
                .fontWeight(Weight.BODY)
                .fontColor($r('app.color.color_text_primary'))
                .layoutWeight(1)
              Text('›')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(18)
                .fontColor($r('app.color.color_text_tertiary'))
            }
            .width('100%')
            .padding(16)
            .onClick(() => {
              router.pushUrl({ url: 'pages/PrivacyCenter' });
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.flat.near)
          .margin({ bottom: 24 })

  }
  @Builder
  secPersonalize() {
          // ===== 分组 2：个性化（主题风格） =====
          Text('个性化')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontColor($r('app.color.color_text_tertiary'))
            .width('100%')
            .padding({ left: 4, bottom: 8 })

          Column({ space: 0 }) {
            ForEach(Themes.ALL, (preset: ThemePalette) => {
              Row({ space: 10 }) {
                Circle().width(14).height(14).fill(preset.light.accent)
                Text(preset.label)
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(15)
                  .fontWeight(Weight.BODY)
                  .fontColor($r('app.color.color_text_primary'))
                  .layoutWeight(1)
                Text(this.paletteId === preset.id ? '✓' : '')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(16)
                  .fontColor(this.tone.accent)
              }
              .width('100%')
              .padding(16)
              .onClick(() => {
                this.setTheme(preset.id);
              })
            }, (preset: ThemePalette): string => preset.id)

            // R36：品牌强调色收口说明。
            // 用户明确要求「全局只允许赤陶 #C4704B，严禁系统蓝 / 默认绿」，
            // 故主题预设只保留品牌赤陶一项；深浅色外观仍在设置页单独切换。
            Text('品牌强调色固定为赤陶 #C4704B，深浅色外观随系统设置切换')
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(FontSize.MICRO)
              .fontColor($r('app.color.color_text_tertiary'))
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 14 })
          }
          .width('100%')
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.flat.near)
          .margin({ bottom: 24 })

  }
  @Builder
  secAI() {
          // ===== 分组 3：AI 引擎 =====
          Text('AI 引擎')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontColor($r('app.color.color_text_tertiary'))
            .width('100%')
            .padding({ left: 4, bottom: 8 })

          Column({ space: 12 }) {
            // API 配置入口
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('API 接口设置')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(15)
                  .fontWeight(Weight.BODY)
                  .fontColor($r('app.color.color_text_primary'))
                Text('配置大模型 API 地址和密钥')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(FontSize.MICRO)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text('›')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(18)
                .fontColor($r('app.color.color_text_tertiary'))
            }
            .width('100%')
            .onClick(() => {
              router.pushUrl({ url: 'pages/Settings' });
            })

            this.divider()

            // RAG 偏好
            Column({ space: 6 }) {
              Text('AI 提炼偏好')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(13)
                .fontWeight(Weight.TITLE)
                .fontColor($r('app.color.color_text_primary'))
                .alignSelf(ItemAlign.Start)
              TextInput({ text: this.extractPref, placeholder: '例如：提到周报一律设为高优先级' })
                .fontSize(FontSize.BODY)
                .backgroundColor($r('app.color.color_input_bg'))
                .borderRadius(Radius.BUTTON)
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .caretColor(this.tone.accent)
                .onChange((value: string) => {
                  this.extractPref = value;
                  this.agentPref.setExtractPref(value);
                })
              Text('这段偏好会作为 System Prompt 的一部分随每次提炼请求发送')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(FontSize.MICRO)
                .fontColor($r('app.color.color_text_tertiary'))
                .alignSelf(ItemAlign.Start)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.flat.near)
          .margin({ bottom: 24 })

  }
  @Builder
  secAbout() {
          // ===== 分组 4：关于 =====
          Text('关于')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontColor($r('app.color.color_text_tertiary'))
            .width('100%')
            .padding({ left: 4, bottom: 8 })

          Column({ space: 0 }) {
            Row() {
              Text('版本号')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(15)
                .fontColor($r('app.color.color_text_primary'))
                .layoutWeight(1)
              Text(this.versionLabel)
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(14)
                .fontColor($r('app.color.color_text_tertiary'))
            }
            .width('100%')
            .padding(16)

            this.divider()

            // R23-IA：开发者选项二级页入口（实况窗预览等答辩演示面板迁入此处）
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('开发者选项')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(15)
                  .fontWeight(Weight.BODY)
                  .fontColor($r('app.color.color_text_primary'))
                Text('实况窗预览等演示与调试工具')
                  .fontFamily(Typography.SANS_FAMILY)
                  .fontSize(FontSize.MICRO)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Text('›')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(18)
                .fontColor($r('app.color.color_text_tertiary'))
            }
            .width('100%')
            .padding(16)
            .onClick(() => {
              router.pushUrl({ url: 'pages/DevOptionsPage' });
            })

            this.divider()

            Row() {
              Text('清空所有数据')
                .fontFamily(Typography.SANS_FAMILY)
                .fontSize(15)
                // R21-DARKMODE：写死 #D04040 → color_danger 资源对
                .fontColor($r('app.color.color_danger'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding(16)
            .onClick(() => {
              promptAction.showDialog({
                title: '清空所有数据',
                message: '此操作不可恢复，确定删除全部本地记录？',
                buttons: [
                  // R21-DARKMODE：写死 #666666/#D04040 → 资源对
                  { text: '取消', color: $r('app.color.color_text_secondary') },
                  { text: '清空', color: $r('app.color.color_danger') }
                ]
              }).then((result) => {
                if (result.index === 1) {
                  promptAction.showToast({ message: '已清空（此页仅展示入口）' });
                }
              });
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.flat.near)
          .margin({ bottom: 24 })
  }

  /** R26 左导航菜单（平板） */
  @Builder
  menuPanel() {
    // R36：卡片间距统一 12vp（用户明确要求"不要挤在一起"）
    List({ space: Spacing.CARD_GAP_COMPACT }) {
      ListItem() {
        Row().width('100%').height(Layout.CONTENT_TOP_GAP)
      }
      ForEach(this.menuKeys, (key: string, idx: number) => {
        ListItem() {
          // R33：菜单项卡片化——暖沙底 + 圆角 + 选中态加深 + 左侧赤陶竖条
          Row({ space: 10 }) {
            // 选中态赤陶色竖条。R36：未选中位同样占 3vp（透明），
            // 否则切换菜单时文字会左右跳动 3vp，看起来像"布局错乱"。
            Column()
              .width(3)
              .height(20)
              .borderRadius(2)
              .backgroundColor(this.menuKey === key ? this.tone.accent : Color.Transparent)
            Text(this.menuLabels[idx])
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(14)
              .fontWeight(this.menuKey === key ? Weight.TITLE : Weight.BODY)
              .fontColor(this.menuKey === key
                ? $r('app.color.color_text_primary')
                : $r('app.color.color_text_secondary'))
              .layoutWeight(1)
            Text('›')
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(14)
              .fontColor($r('app.color.color_text_tertiary'))
          }
          .width('100%')
          .padding({ left: 16, right: 12, top: 14, bottom: 14 })
          // R36（DeepSeek 范式）：白底卡片 + 1px 极浅描边 + 微量阴影 + 16 圆角；
          // 选中态只把底色换成更浅一档的沙色，并加左侧赤陶竖条，
          // **不再使用 #F3EBE0 / #E6DAC9 这类大面积暖色块**（用户反馈像"粉色卡片"）。
          .borderRadius(Radius.CARD_COMPACT)
          .backgroundColor(this.menuKey === key
            ? $r('app.color.color_card_sand_selected')
            : $r('app.color.color_bg_card'))
          .border({ width: 1, color: $r('app.color.color_card_hairline') })
          .shadow(ShadowToken.hearthInner)
          .onClick(() => {
            this.menuKey = key;
          })
        }
      }, (key: string): string => key + '_' + this.menuKey)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12, bottom: 12 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  /** R26 右内容面板：未选中 → Empty State（红线：不留白） */
  @Builder
  contentPanel() {
    if (this.menuKey === '') {
      Column() {
        Row().width('100%').height(Layout.CONTENT_TOP_GAP)
        EmptyState({
          icon: $r('sys.symbol.square_grid_2x2'),
          title: '请从左侧选择一项设置',
          subtitle: '账号、安全与隐私、个性化、AI 引擎与关于都在这里'
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 0 }) {
        ListItem() {
          Column({ space: 0 }) {
            Row().width('100%').height(Layout.CONTENT_TOP_GAP)
            if (this.menuKey === 'account') {
              this.accountCard()
            } else if (this.menuKey === 'security') {
              this.secSecurity()
            } else if (this.menuKey === 'personalize') {
              this.secPersonalize()
            } else if (this.menuKey === 'ai') {
              this.secAI()
            } else if (this.menuKey === 'about') {
              this.secAbout()
            }
          }
          .width('100%')
          .padding({ left: 20, right: 20 })
        }
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(false)
      .contentEndOffset(Layout.LIST_BOTTOM_CLEARANCE + this.bottomInset)
    }
  }

  build() {
    // R26：>= 840vp（BREAK_POINT=lg）Master-Detail——左导航 / 右内容面板，独立滚动；
    // 窄屏保持原单栏（红线 2）。
    if (WindowMetricsService.isWideBp(this.bpInfo === undefined ? '' : String(this.bpInfo.widthBreakpoint))) {
      // R33：1:2 比例——左栏 Master 占 1/3，右栏 Detail 占 2/3
      Row() {
        Column() {
          this.menuPanel()
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor($r('app.color.color_bg_page'))
        // R36：发丝分割线（0.5vp 明确宽高），不用 vertical Divider —— 见 Index.splitHairline 注释
        Column()
          .width(0.5)
          .height('100%')
          .backgroundColor($r('app.color.color_card_hairline'))
        Column() {
          this.contentPanel()
        }
        .layoutWeight(2)
        .height('100%')
        .backgroundColor($r('app.color.color_bg_card'))
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.color_bg_page'))
    } else {
      Column({ space: 0 }) {
        // R21-STEP1：单一纵向 List（旧实现为 Column > Scroll > Column，滚动体不是 List，
        // 且末尾只留 100vp 缓冲，被 expandSafeArea 吃掉后「API 接口设置」被 Dock 压住）。
        // 同时补上 20vp 左右留白：旧版卡片是整幅满宽贴边，与其它 Tab 的 20vp 版心不一致。
        List({ space: 0 }) {
          ListItem() {
            Column({ space: 0 }) {
              Row().width('100%').height(Layout.CONTENT_TOP_GAP)

              // ===== 账号卡片 =====
              this.accountCard()

              // R23-IA：「实况窗场景预览（答辩用）」从一级页移除，迁往「关于 → 开发者选项」二级页，
              // 一级「我的」只保留账号卡/常用设置/隐私中心/关于（任务书第一部分·我的页瘦身）。

              this.secSecurity()
              this.secPersonalize()
              this.secAI()
              this.secAbout()
            }
            .width('100%')
            .padding({ left: 20, right: 20 })
          }
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(false)
        .contentEndOffset(Layout.LIST_BOTTOM_CLEARANCE + this.bottomInset)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  accountCard() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 14 }) {
        Row({ space: 14 }) {
          // 头像光球：有华为账号头像则显示头像，否则显示昵称首字/品牌字
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(48)
              .height(48)
              .backgroundColor(Color.Transparent)
              .radialGradient({
                center: [24, 24],
                radius: 24,
                // R21-DARKMODE：透明端点用 Color.Transparent，不再写死 #00000000
                colors: [[this.tone.accent, 0.0], [this.tone.accent, 0.35], [Color.Transparent, 1.0]]
              })
              .opacity(0.7)
            if (this.loggedIn && this.avatarUri.length > 0) {
              Image(this.avatarUri)
                .accessibilityText('用户头像')
                .width(44)
                .height(44)
                .borderRadius(22)
                .objectFit(ImageFit.Cover)
            } else {
              Text(this.loggedIn && this.nickName.length > 0 ? this.nickName.substring(0, 1) : '轻')
                .fontFamily(Typography.FAMILY)
                .fontSize(20)
                .fontWeight(FontWeight.Normal)
                .fontColor(this.tone.accent)
            }
          }
          .width(48)
          .height(48)

          Column({ space: 3 }) {
            Text(this.loggedIn && this.nickName.length > 0 ? this.nickName : (this.loggedIn ? '华为账号' : '未登录'))
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(16)
              .fontWeight(Weight.TITLE)
              .fontColor($r('app.color.color_text_primary'))
            Text(this.unionLabel)
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(FontSize.MICRO)
              .fontColor($r('app.color.color_text_tertiary'))
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Text(this.loggedIn ? '退出登录' : (this.showLoginPanel ? '收起' : '去登录'))
            .fontFamily(Typography.SANS_FAMILY)
            .fontSize(13)
            .fontWeight(Weight.TITLE)
            .fontColor(this.tone.accent)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor($r('app.color.color_surface_glass'))
            .borderRadius(Radius.CAPSULE)
            .onClick(() => {
              if (this.loggedIn) {
                this.doLogout();
              } else {
                this.showLoginPanel = !this.showLoginPanel;
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // R20 缺口一：官方华为账号登录组件（仅未登录且展开时渲染）
        if (!this.loggedIn && this.showLoginPanel) {
          this.loginPanel()
        }
      }
      .width('100%')
      .padding(20)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .linearGradient({
      angle: 160,
      colors: [
        [this.tone.gradientTop, 0.0],
        [this.tone.gradientMid, 0.6],
        [this.tone.accentSoft, 1.0]
      ]
    })
    .borderRadius(Radius.CARD)
    .clip(true)
    .shadow(ShadowToken.hearthInner)
  }

  /**
   * 官方登录组件区：协议勾选 + LoginWithHuaweiIDButton（官方组件，不自绘按钮）。
   * 未勾选协议时按钮禁用（双保险：enabled + AgreementStatus.NOT_ACCEPTED）。
   */
  @Builder
  loginPanel() {
    Column({ space: 10 }) {
      this.divider()

      Row({ space: 8 }) {
        Checkbox()
          .select(this.agreed)
          .selectedColor(this.tone.accent)
          .onChange((value: boolean) => {
            this.agreed = value;
            this.loginCtrl.setAgreementStatus(value
              ? loginComponentManager.AgreementStatus.ACCEPTED
              : loginComponentManager.AgreementStatus.NOT_ACCEPTED);
          })
        Text('我已阅读并同意《华为账号用户认证协议》')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(12)
          .fontColor($r('app.color.color_text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      LoginWithHuaweiIDButton({
        params: { style: loginComponentManager.Style.BUTTON_RED },
        controller: this.loginCtrl
      })
        .width('100%')
        .height(44)
        .enabled(this.agreed)
        .opacity(this.agreed ? 1.0 : 0.45)

      if (this.loginStatus.length > 0) {
        Text(this.loginStatus)
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(FontSize.MICRO)
          .fontColor($r('app.color.color_text_tertiary'))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  divider() {
    Divider()
      .strokeWidth(0.5)
      // R21-DARKMODE：写死 #14000000 → color_divider 资源对
      .color($r('app.color.color_divider'))
      .width('100%')
  }

  private async setTheme(id: string): Promise<void> {
    this.paletteId = id;
    // R21-DARKMODE：同上，按当前明暗档取 tone
    this.tone = Themes.tone(Themes.byId(id), this.isDark);
    await this.themeService.setPresetId(id);
    promptAction.showToast({ message: '主题已切换' });
  }
}
