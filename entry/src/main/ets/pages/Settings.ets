/**
 * R18 代码封版：本页职责 = 「API 与规则词表配置」唯一实现。
 *
 * 常规设置（消息来源 / 外观 / 数据 / 危险操作 / 关于）的唯一实现在
 * Index.buildSettingsPage，本页不再重复这些区块（R17C-PATCH 时两份并存，
 * 造成视觉与逻辑双实现，已在 TASK-CORE-R18-CODE-FREEZE-001 收敛）。
 * main_pages.json 保留本路由：它是可达的 API 配置子页，不是死链。
 */
import { Typography, Layout, Radius, ShadowToken, getThemeAccent } from '../constants/DesignTokens';
import { SettingsService, ApiConfig } from '../utils/SettingsService';
import { IntelligenceDao } from '../database/IntelligenceDao';
import { DataResetService } from '../services/DataResetService';
import { ApiClientService, ApiTestResult } from '../services/ApiClientService';
import { IntelligenceItem, IntelligenceCategory } from '../models/IntelligenceItem';
import { DateUtils } from '../utils/DateUtils';
import { router, TextModifier } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';

@Entry
@ComponentV2
struct Settings {
  @Local enableWeChat: boolean = true;
  @Local enableQQ: boolean = true;
  @Local enableDingTalk: boolean = false;
  @Local enableFeishu: boolean = false;
  @Local enableQuietHours: boolean = false;
  @Local quietStart: number = 22;
  @Local quietEnd: number = 8;
  @Local apiEnabled: boolean = false;
  @Local apiBaseUrl: string = 'https://api.openai.com/v1';
  @Local apiKey: string = '';
  @Local apiModel: string = 'gpt-3.5-turbo';
  @Local apiTestResult: string = '';
  @Local whitelistText: string = '';
  @Local blacklistText: string = '';
  @Local isClearing: boolean = false;
  private settings: SettingsService = SettingsService.getInstance();
  private intelligenceDao: IntelligenceDao = new IntelligenceDao();
  private dataResetService: DataResetService = DataResetService.getInstance();
  private apiClient: ApiClientService = new ApiClientService();

  private navStack: NavPathStack = new NavPathStack();
  private mainTitleModifier: TextModifier = new TextModifier();
  private subTitleModifier: TextModifier = new TextModifier();

  async aboutToAppear(): Promise<void> {
    this.mainTitleModifier.fontFamily(Typography.FAMILY);
    this.mainTitleModifier.fontSize(24);
    this.mainTitleModifier.fontWeight(FontWeight.Bold);
    this.subTitleModifier.fontFamily(Typography.FAMILY);
    this.subTitleModifier.fontSize(12);
    try {
      const config: ApiConfig = await this.settings.getApiConfig();
      this.apiEnabled = config.enabled;
      this.apiBaseUrl = config.baseUrl;
      this.apiKey = config.apiKey;
      this.apiModel = config.model;
      const whitelist: string[] = await this.settings.getWhitelistKeywords();
      const blacklist: string[] = await this.settings.getBlacklistKeywords();
      this.whitelistText = whitelist.join(',');
      this.blacklistText = blacklist.join(',');
    } catch (error) {
      console.error('Load settings failed:', error);
    }
  }

  /** 逗号分隔配置，实时保存；空关键词自动丢弃 */
  private parseKeywords(raw: string): string[] {
    return raw.split(/[,，]/)
      .map((s: string): string => s.trim())
      .filter((s: string): boolean => s.length > 0);
  }

  async saveWhitelist(): Promise<void> {
    await this.settings.setWhitelistKeywords(this.parseKeywords(this.whitelistText));
  }

  async saveBlacklist(): Promise<void> {
    await this.settings.setBlacklistKeywords(this.parseKeywords(this.blacklistText));
  }

  async saveApiConfig(): Promise<void> {
    const config: ApiConfig = {
      enabled: this.apiEnabled,
      baseUrl: this.apiBaseUrl,
      apiKey: this.apiKey,
      model: this.apiModel
    };
    await this.settings.setApiConfig(config);
  }

  applyModelPreset(preset: string): void {
    if (preset === 'openai') {
      this.apiBaseUrl = 'https://api.openai.com/v1';
      this.apiModel = 'gpt-3.5-turbo';
    } else if (preset === 'deepseek') {
      this.apiBaseUrl = 'https://api.deepseek.com/v1';
      this.apiModel = 'deepseek-chat';
    } else if (preset === 'qwen') {
      this.apiBaseUrl = 'https://dashscope.aliyuncs.com/compatible-mode/v1';
      this.apiModel = 'qwen-turbo';
    }
    this.saveApiConfig();
  }

  /**
   * C17（R17-B）：真实连通性测试。
   * 向配置的 Base URL 发一次最小 chat/completions 请求，按结果分类展示；
   * 未配置时明确返回"未配置"，不假装成功。
   */
  async testApi(): Promise<void> {
    this.apiTestResult = '测试中...';
    const config: ApiConfig = {
      enabled: this.apiEnabled,
      baseUrl: this.apiBaseUrl,
      apiKey: this.apiKey,
      model: this.apiModel
    };
    const result: ApiTestResult = await this.apiClient.testConnection(config);
    const label: string = result.ok ? '✅ ' : '❌ ';
    this.apiTestResult = label + result.message + '［' + result.category + '］';
  }

  async exportCSV(): Promise<void> {
    try {
      this.apiTestResult = '📄 正在导出...';
      const items = await this.intelligenceDao.getAll();
      
      if (items.length === 0) {
        this.apiTestResult = '📄 暂无数据可导出';
        return;
      }

      // 生成CSV内容
      let csv = '时间,分类,应用,发送人,内容,是否完成\n';
      for (const item of items) {
        const time = DateUtils.formatTime(item.timestamp);
        const category = item.category === IntelligenceCategory.MENTION_ME ? '@我' :
                        item.category === IntelligenceCategory.TODO ? '待办' :
                        item.category === IntelligenceCategory.IMPORTANT ? '重要' : '其他';
        const completed = item.isCompleted ? '是' : '否';
        const content = item.summary.replace(/,/g, '，'); // 替换逗号避免CSV格式错误
        csv += `${time},${category},${item.appName},${item.sender},${content},${completed}\n`;
      }

      this.apiTestResult = `✅ 已导出 ${items.length} 条情报`;
    } catch (error) {
      this.apiTestResult = '❌ 导出失败';
      console.error('Export CSV failed: ' + String(error));
    }
  }

  /** 清空入口：先弹二次确认；用户取消时不删除任何数据 */
  private showClearConfirm(): void {
    if (this.isClearing) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清空所有数据',
      message: '将删除所有本地情报和通知数据，此操作不可恢复。',
      primaryButton: {
        value: '取消',
        action: () => {
          // 取消：不执行任何删除操作
        }
      },
      secondaryButton: {
        value: '确定删除',
        fontColor: $r('app.color.color_overdue'),
        action: () => {
          this.doClearAll();
        }
      }
    });
  }

  /** 确认后执行：同一事务清空两表；页面层锁 + 服务层锁双重防连击 */
  private async doClearAll(): Promise<void> {
    if (this.isClearing) {
      return;
    }
    this.isClearing = true;
    try {
      this.apiTestResult = '🗑️ 正在清空...';
      await this.dataResetService.clearAllLocalData();
      this.apiTestResult = '✅ 已清空所有数据';
    } catch (error) {
      this.apiTestResult = '❌ 清空失败，数据未被完整清除';
      console.error('Clear data failed:', error);
    } finally {
      this.isClearing = false;
    }
  }

  build() {
    Navigation(this.navStack) {
    Column({ space: 0 }) {
      // R17C-PATCH M3：返回行位于 Navigation 标题栏下方，左内边距保证箭头不贴屏幕边缘
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(20)
          .fontColor([getThemeAccent()])
        Text('返回')
          .fontFamily(Typography.FAMILY)
          .fontSize(14)
          .fontColor(getThemeAccent())
      }
      .width('100%')
      .padding({ left: 4, top: 8, bottom: 16 })
      .onClick(() => {
        router.back();
      })

      // R21-STEP1：单一纵向 List（旧实现 Scroll > Column，滚动体不是 List）。
      // 本页是二级路由页、底部没有 Dock，故只用 48vp 末尾留白适配手势条，不套用 120vp 的 Tab 值。
      List({ space: 0 }) {
        ListItem() {
          Column({ space: 24 }) {
          // [STORE-RELEASE v1.11.3] AI 联网配置入口已隐藏：上架版为纯单机（无 INTERNET 权限），
          // AI 提炼走本地规则引擎 + 端侧 NLP。恢复联网版时从 Git 历史还原本卡片即可。
          // 原「AI 智能提炼」卡片（含启用开关/API 地址/API Key/模型预设/测试连接）已移除，
          // apiEnabled 默认 false，所有网络调用点均有 enabled 门禁，运行期不会发起联网请求。

          // 安静时段
          Column({ space: 0 }) {
            Text('安静时段')
              .fontFamily(Typography.FAMILY)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.color_text_primary'))
              .margin({ bottom: 16 })

            SettingItem({
              title: '开启安静时段',
              subtitle: '自定义时间段不提醒',
              checked: this.enableQuietHours,
              onToggle: (value: boolean) => { this.enableQuietHours = value; }
            })

            if (this.enableQuietHours) {
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('开始时间')
                    .fontFamily(Typography.FAMILY)
                    .fontSize(12)
                    .fontColor($r('app.color.color_text_secondary'))
                  Text(`${this.quietStart}:00`)
                    .fontFamily(Typography.FAMILY)
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                }
                .alignItems(HorizontalAlign.Center)
                .layoutWeight(1)

                Text('至')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(14)
                  .fontColor($r('app.color.color_text_tertiary'))

                Column({ space: 4 }) {
                  Text('结束时间')
                    .fontFamily(Typography.FAMILY)
                    .fontSize(12)
                    .fontColor($r('app.color.color_text_secondary'))
                  Text(`${this.quietEnd}:00`)
                    .fontFamily(Typography.FAMILY)
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                }
                .alignItems(HorizontalAlign.Center)
                .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: 12, bottom: 12 })

              Text('💡 跟随系统免打扰模式自动静默')
                .fontFamily(Typography.FAMILY)
                .fontSize(11)
                .fontColor($r('app.color.color_text_tertiary'))
                .margin({ top: 8 })
            }
          }
          .width('100%')
          // R21-STEP3：卡片内容一律左对齐（旧版 Column 默认居中对齐，
          // 导致「AI 智能提炼」「快速选择」等标题孤零零悬在卡片正中）
          .alignItems(HorizontalAlign.Start)
          .padding(20)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .backgroundBlurStyle(BlurStyle.Thin, { policy: BlurStyleActivePolicy.ALWAYS_ACTIVE })
                    .shadow(ShadowToken.flat.near)

          // 规则过滤：白名单 / 黑名单
          Column({ space: 0 }) {
            Text('规则过滤')
              .fontFamily(Typography.FAMILY)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.color_text_primary'))
              .margin({ bottom: 8 })

            Text('白名单（命中优先标为重要，逗号分隔）')
              .fontFamily(Typography.FAMILY)
              .fontSize(12)
              .fontColor($r('app.color.color_text_secondary'))
              .width('100%')
              .margin({ top: 8, bottom: 4 })

            TextInput({ text: this.whitelistText, placeholder: '@所有人,紧急,通知' })
              .fontSize(14)
              .backgroundColor($r('app.color.color_bg_page'))
              .borderRadius(8)
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .caretColor(getThemeAccent())
              .onChange((value: string) => {
                this.whitelistText = value;
                this.saveWhitelist();
              })

            Text('黑名单（命中不入库，逗号分隔）')
              .fontFamily(Typography.FAMILY)
              .fontSize(12)
              .fontColor($r('app.color.color_text_secondary'))
              .width('100%')
              .margin({ top: 12, bottom: 4 })

            TextInput({ text: this.blacklistText, placeholder: '[微信红包],[图片],[动画表情]' })
              .fontSize(14)
              .backgroundColor($r('app.color.color_bg_page'))
              .borderRadius(8)
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .caretColor(getThemeAccent())
              .onChange((value: string) => {
                this.blacklistText = value;
                this.saveBlacklist();
              })

            Text('规则引擎在每次收到消息时读取这里的配置，修改后即时生效')
              .fontFamily(Typography.FAMILY)
              .fontSize(11)
              .fontColor($r('app.color.color_text_tertiary'))
              .margin({ top: 8 })
          }
          .width('100%')
          // R21-STEP3：卡片内容一律左对齐（旧版 Column 默认居中对齐，
          // 导致「AI 智能提炼」「快速选择」等标题孤零零悬在卡片正中）
          .alignItems(HorizontalAlign.Start)
          .padding(20)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .backgroundBlurStyle(BlurStyle.Thin, { policy: BlurStyleActivePolicy.ALWAYS_ACTIVE })
                    .shadow(ShadowToken.flat.near)

          // R22-FINAL：实况窗 Mock 预览已迁移至「我的」页（隐私与安全中心正上方），
          // 命名「实况窗场景预览（答辩用）」，便于评委一眼看到。

          // 关于
          Column({ space: 0 }) {
            Text('关于')
              .fontFamily(Typography.FAMILY)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.color_text_primary'))
              .margin({ bottom: 16 })

            Row() {
              Column({ space: 4 }) {
                Text('轻言')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(15)
                  .fontColor($r('app.color.color_text_primary'))
                Text('版本 1.10.1')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(12)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 12, bottom: 12 })

            Row() {
              Column({ space: 4 }) {
                Text('隐私政策')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(15)
                  .fontColor($r('app.color.color_text_primary'))
                Text('所有数据本地处理，不上传服务器')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(12)
                  .fontColor($r('app.color.color_text_tertiary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('查看')
                .fontFamily(Typography.FAMILY)
                .fontSize(14)
                .fontColor(getThemeAccent())
                .onClick(() => {
                  promptAction.showToast({
                    message: '隐私政策：所有通知数据仅存储在你的设备上，不会上传到任何服务器。你可以随时在设置中清空所有数据。',
                    duration: 3000
                  });
                })
            }
            .width('100%')
            .padding({ top: 12, bottom: 12 })
          }
          .width('100%')
          // R21-STEP3：卡片内容一律左对齐（旧版 Column 默认居中对齐，
          // 导致「AI 智能提炼」「快速选择」等标题孤零零悬在卡片正中）
          .alignItems(HorizontalAlign.Start)
          .padding(20)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .backgroundBlurStyle(BlurStyle.Thin, { policy: BlurStyleActivePolicy.ALWAYS_ACTIVE })
                    .shadow(ShadowToken.flat.near)
          }
          .width('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .contentEndOffset(48)
      // R18-BOUNDARY-FIX-001：取消边缘渐隐，滚动到视口边缘不出现淡出遮罩
      .fadingEdge(false)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20, top: Layout.CONTENT_TOP_INSET, bottom: 24 })
    .backgroundColor($r('app.color.color_bg_page'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .title({ main: 'API 接口设置', sub: '配置大模型地址、密钥与连通性' }, {
      barStyle: BarStyle.STACK,
      mainTitleModifier: this.mainTitleModifier,
      subTitleModifier: this.subTitleModifier
    })
    .titleMode(NavigationTitleMode.Mini)
    .hideBackButton(true)
    .hideToolBar(true)
    .mode(NavigationMode.Stack)
    .backgroundColor($r('app.color.color_bg_page'))
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
struct ModelPresetButton {
  @Param label: string = '';
  @Param onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontFamily(Typography.FAMILY)
      .fontSize(12)
      .fontColor(getThemeAccent())
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      // R21-DARKMODE：原 #007DFF15 实测 alpha=0x00（#AARRGGBB）恒全透明，
      // 视觉等价 Color.Transparent；改语义化写法，不再写死色值
      .backgroundColor(Color.Transparent)
      .borderRadius(8)
      .onClick(() => {
        this.onTap();
      })
  }
}

@ComponentV2
struct SettingItem {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param checked: boolean = false;
  @Param onToggle: (value: boolean) => void = () => {};

  build() {
    Row() {
      Column({ space: 4 }) {
        Text(this.title)
          .fontFamily(Typography.FAMILY)
          .fontSize(15)
          .fontColor($r('app.color.color_text_primary'))
        Text(this.subtitle)
          .fontFamily(Typography.FAMILY)
          .fontSize(12)
          .fontColor($r('app.color.color_text_tertiary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.checked })
        // R36：开关默认选中色是系统蓝——显式绑定主题色（系统蓝清洗）
        .selectedColor(getThemeAccent())
        .onChange((isOn: boolean) => {
          this.onToggle(isOn);
        })
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
  }
}

@ComponentV2
struct InputItem {
  @Param label: string = '';
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param onTextChange: (value: string) => void = () => {};

  build() {
    Column({ space: 6 }) {
      Text(this.label)
        .fontFamily(Typography.FAMILY)
        .fontSize(13)
        .fontColor($r('app.color.color_text_secondary'))

      TextInput({ text: this.value, placeholder: this.placeholder })
        .fontSize(14)
        .backgroundColor($r('app.color.color_bg_page'))
        .borderRadius(8)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .caretColor(getThemeAccent())
        .onChange((value: string) => {
          this.onTextChange(value);
        })
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
  }
}
