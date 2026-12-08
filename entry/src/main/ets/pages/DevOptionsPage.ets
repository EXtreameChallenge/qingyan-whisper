import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { Layout, Radius, ShadowToken, Typography, getThemeAccent } from '../constants/DesignTokens';
import { LiveViewMockPreview } from '../components/LiveViewMockPreview';
import { DemoDataService, DemoSeedResult } from '../services/DemoDataService';

/**
 * R23 产品级 IA 重构：「开发者选项」二级页。
 *
 * 一级「我的」页按产品要求大幅瘦身——「实况窗场景预览（答辩用）」这类
 * 开发/答辩演示面板从一级页移入本二级页，仅作答辩展示入口，
 * 保证一级页面只保留账号、常用设置、隐私中心、关于等面向用户的模块。
 */
@Entry
@ComponentV2
export struct DevOptionsPage {
  private navStack: NavPathStack = new NavPathStack();
  private demoService: DemoDataService = DemoDataService.getInstance();
  @Local demoBusy: boolean = false;
  @Local demoStatus: string = '27 条群聊情报 + 2 组 AI 对话，全部标记为演示数据，可一键清除。';

  private hostContext(): common.Context | undefined {
    return this.getUIContext().getHostContext();
  }

  /** 注入演示数据：已在库则跳过并提示，不重复叠加 */
  private async onSeedDemo(replace: boolean): Promise<void> {
    if (this.demoBusy) {
      return;
    }
    this.demoBusy = true;
    this.demoStatus = '正在写入演示数据…';
    try {
      const result: DemoSeedResult = await this.demoService.seedDemoData(replace);
      if (result.skipped) {
        this.demoStatus = '库里已有演示数据，未重复写入。需要重来请点「重新生成」。';
      } else {
        this.demoStatus = '已写入 ' + result.intelligence.toString() + ' 条情报 / '
          + result.notifications.toString() + ' 条原始通知 / '
          + result.chatMessages.toString() + ' 条对话。';
        promptAction.showToast({ message: '演示数据已就绪' });
      }
    } catch (error) {
      this.demoStatus = '注入失败：' + String(error);
    } finally {
      this.demoBusy = false;
    }
  }

  /** 清除演示数据：只删 is_demo / source_type='demo' / session_id LIKE 'demo_%' 三类标记行 */
  private async onClearDemo(): Promise<void> {
    if (this.demoBusy) {
      return;
    }
    this.demoBusy = true;
    this.demoStatus = '正在清除…';
    try {
      const result: DemoSeedResult = await this.demoService.clearDemoData(this.hostContext());
      this.demoStatus = '已清除 ' + result.intelligence.toString() + ' 条情报 / '
        + result.notifications.toString() + ' 条通知 / '
        + result.chatMessages.toString() + ' 条对话，真实数据未受影响。';
      promptAction.showToast({ message: '演示数据已清除' });
    } catch (error) {
      this.demoStatus = '清除失败：' + String(error);
    } finally {
      this.demoBusy = false;
    }
  }

  /**
   * 演示数据小胶囊按钮。
   * 不用公共 AppButton：其 `width(LayoutPolicy.wrapContent)` 在本页 Row + Blank 组合下
   * 会把「注入演示数据」压到文字溢出（R39 实机 d1 截图）。胶囊用 Text + padding 自绘，
   * 宽度随文字自然撑开，窄屏也不截字。
   */
  @Builder
  demoButton(label: string, primary: boolean, action: () => void) {
    Text(label)
      .fontFamily(Typography.SANS_FAMILY)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(primary ? Color.White : getThemeAccent())
      .backgroundColor(primary ? getThemeAccent() : $r('app.color.color_bg_card'))
      .border({
        width: 1,
        color: primary ? getThemeAccent() : $r('app.color.color_stroke')
      })
      .borderRadius(999)
      .padding({ left: 16, right: 16, top: 9, bottom: 9 })
      .opacity(this.demoBusy ? 0.5 : 1)
      .onClick(() => {
        if (!this.demoBusy) {
          action();
        }
      })
  }

  build() {
    Navigation(this.navStack) {
      List({ space: 0 }) {
        ListItem() {
          Column({ space: 0 }) {
            Row().width('100%').height(Layout.CONTENT_TOP_INSET)

            // 返回行
            Row({ space: 8 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(20)
                  .fontColor([getThemeAccent()])
                Text('返回')
                  .fontFamily(Typography.FAMILY)
                  .fontSize(14)
                  .fontColor(getThemeAccent())
              }
              .onClick(() => {
                router.back();
              })
              Blank()
            }
            .width('100%')
            .padding({ left: 4, right: 4, top: 8, bottom: 12 })
          }
          .width('100%')
        }

        ListItem() {
          Column({ space: 0 }) {
            Text('开发者选项')
              .fontFamily(Typography.FAMILY)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.color_text_primary'))
              .width('100%')
            Text('仅用于答辩演示与开发调试，普通用户无需关注')
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(12)
              .fontColor($r('app.color.color_text_secondary'))
              .width('100%')
              .margin({ top: 4, bottom: 16 })
          }
          .width('100%')
        }

        // 实况窗场景预览（答辩用）——R22-FINAL 挂「我的」一级页，R23 迁入本页
        ListItem() {
          Column() {
            LiveViewMockPreview()
          }
          .width('100%')
          .padding(20)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.hearthCard)
          .margin({ bottom: 24 })
        }

        // R39：演示数据（答辩 / 首装演示用）——注入 / 重新生成 / 清除三态
        ListItem() {
          Column({ space: 12 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(18)
                .fontColor([getThemeAccent()])
              Text('演示数据')
                .fontFamily(Typography.FAMILY)
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.color_text_primary'))
              Blank()
            }
            .width('100%')

            Text('按项目的真实字段（分类 / 摘要 / 截止时间 / 地点 / 人物 / 置信度）生成一周的使用痕迹，'
              + '首页、待办、日历、洞察四个页面都会有内容。全部行带演示标记，可随时清除，不会动你的真实数据。')
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(12)
              .lineHeight(19)
              .fontColor($r('app.color.color_text_secondary'))
              .width('100%')

            Row({ space: 10 }) {
              this.demoButton('注入演示数据', true, (): void => {
                this.onSeedDemo(false);
              })
              this.demoButton('重新生成', false, (): void => {
                this.onSeedDemo(true);
              })
            }
            .width('100%')

            Row({ space: 10 }) {
              this.demoButton('清除演示数据', false, (): void => {
                this.onClearDemo();
              })
              Blank()
              if (this.demoBusy) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color(getThemeAccent())
              }
            }
            .width('100%')

            Text(this.demoStatus)
              .fontFamily(Typography.SANS_FAMILY)
              .fontSize(11)
              .lineHeight(17)
              .fontColor($r('app.color.color_text_tertiary'))
              .width('100%')
          }
          .width('100%')
          .padding(20)
          .backgroundColor($r('app.color.color_surface_glass'))
          .borderRadius(Radius.CARD)
          .shadow(ShadowToken.hearthCard)
          .margin({ bottom: 24 })
        }
      }
      .width('100%')
      .height('100%')
      // R23-PART4：列表原来没有横向版心，标题「开发者选项」与返回行直接贴屏左沿被切
      .padding({ left: 20, right: 20 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(false)
      .contentEndOffset(Layout.LIST_BOTTOM_CLEARANCE)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .title({ main: '开发者选项', sub: '' })
    .titleMode(NavigationTitleMode.Mini)
    .hideTitleBar(true)
    .hideBackButton(true)
    .hideToolBar(true)
    .mode(NavigationMode.Stack)
    .backgroundColor($r('app.color.color_bg_page'))
    .width('100%')
    .height('100%')
  }
}
