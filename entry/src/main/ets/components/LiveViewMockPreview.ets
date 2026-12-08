import { Typography, Radius, ShadowToken, Weight } from '../constants/DesignTokens';
import {
  LV_COLOR_BRAND,
  LV_COLOR_TRACK,
  LV_COLOR_ON_BRAND
} from '../services/LiveViewService';

/**
 * LiveViewMockPreview —— 实况窗 UI 演示（Mock）
 *
 * 真机上胶囊/卡片由系统渲染，App 只能提供 LiveViewData 数据模板
 * （见 LiveViewService.buildLiveView 的 Mock 模板注释）。
 * 没有真机时，用本组件在应用内模拟两态视觉效果，并标注色值与排版，
 * 供评审截图核对。所有文字色走 $r() 资源，深浅色模式均安全。
 *
 * 注意：进度环不用 Circle().trim()——实测该 API 编译通过但运行时
 * 会炸毁整棵组件树（本组件曾因此整块不渲染），改用双描边圆近似。
 */
@ComponentV2
export struct LiveViewMockPreview {
  build() {
    Column({ space: 14 }) {
      Text('实况窗场景预览（答辩用）')
        .fontFamily(Typography.FAMILY)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.color_text_primary'))
        .width('100%')

      Text('真机上胶囊与卡片由系统渲染，App 仅提供 LiveViewData 数据；以下为对应视觉模拟与色值标注。')
        .fontFamily(Typography.SANS_FAMILY)
        .fontSize(11)
        .fontColor($r('app.color.color_text_tertiary'))
        .width('100%')

      // ———— 场景一：AI 提炼进度 ————
      Text('场景一 · AI 提炼进度（LAYOUT_TYPE_PROGRESS）')
        .fontFamily(Typography.SANS_FAMILY)
        .fontSize(12)
        .fontWeight(Weight.TITLE)
        .fontColor($r('app.color.color_text_secondary'))
        .width('100%')

      // R22-FINAL 合规裁决注记
      Text('合规裁决：官方无匹配 EVENT，推送默认关闭（Index LV_SCENE1_PUSH_ENABLED=false），仅走页内降级进度条')
        .fontFamily(Typography.SANS_FAMILY)
        .fontSize(10)
        .fontColor($r('app.color.color_text_tertiary'))
        .width('100%')

      // 场景一胶囊态模拟：进度环 + 进度文案
      Column({ space: 0 }) {
        Row({ space: 8 }) {
          // 进度环 Mock：外圈轨道 + 内圈填充（62% 弧用双环近似，真机由 ProgressCapsule 渲染）
          Stack({ alignContent: Alignment.Center }) {
            Circle()
              .width(16)
              .height(16)
              .fill(Color.Transparent)
              .stroke(LV_COLOR_ON_BRAND)
              .strokeWidth(2)
              .opacity(0.35)
            Circle()
              .width(10)
              .height(10)
              .fill(Color.Transparent)
              .stroke(LV_COLOR_ON_BRAND)
              .strokeWidth(2)
          }
          .width(16)
          .height(16)

          Text('正在提炼… 62%')
            .fontFamily(Typography.SANS_FAMILY)
            .fontSize(12)
            .fontColor(LV_COLOR_ON_BRAND)
        }
        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
        .borderRadius(20)
        .backgroundColor(LV_COLOR_BRAND)

        Text('胶囊态 · ProgressCapsule · 底色 #10B981 · 白字 12sp · 平滑推进（更新节流 150ms）')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(9)
          .fontColor($r('app.color.color_text_tertiary'))
          .margin({ top: 4 })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 场景一卡片态模拟：进度可视化模板
      Column({ space: 10 }) {
        Text('AI 正在解析群消息')
          .fontFamily(Typography.FAMILY)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.color_text_primary'))
          .width('100%')

        Text('正在提炼… 62%')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(12)
          .fontColor($r('app.color.color_text_secondary'))
          .width('100%')

        // 进度线：轨道 #E6F7F0（品牌绿 10%）/ 填充 #10B981
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(6)
            .borderRadius(3)
            .backgroundColor(LV_COLOR_TRACK)
          Row()
            .width('62%')
            .height(6)
            .borderRadius(3)
            .backgroundColor(LV_COLOR_BRAND)
        }
        .width('100%')
        .height(6)

        Text('卡片态 · ProgressLayout · 指示图标 OVERLAY · 粗实线 · 进度填充 #10B981 / 轨道 #E6F7F0')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(9)
          .fontColor($r('app.color.color_text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .backgroundColor($r('app.color.color_bg_card'))
      .borderRadius(Radius.CARD)
      .shadow(ShadowToken.hearthInner)

      Divider().strokeWidth(0.5).color($r('app.color.color_text_tertiary')).opacity(0.2)

      // ———— 场景二：专注倒计时 ————
      Text('场景二 · 专注倒计时（官方 TIMER 场景）')
        .fontFamily(Typography.SANS_FAMILY)
        .fontSize(12)
        .fontWeight(Weight.TITLE)
        .fontColor($r('app.color.color_text_secondary'))
        .width('100%')

      // 场景二胶囊态模拟：沙漏 + 标签 + 衬线倒计时数字
      Column({ space: 0 }) {
        Row({ space: 8 }) {
          Text('⏳')
            .fontSize(13)
          Text('专注中')
            .fontFamily(Typography.SANS_FAMILY)
            .fontSize(12)
            .fontColor(LV_COLOR_ON_BRAND)
          // 衬线大数字近似系统 TimerCapsule 的倒计时读数
          Text('24:37')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(LV_COLOR_ON_BRAND)
        }
        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
        .borderRadius(20)
        .backgroundColor(LV_COLOR_BRAND)

        Text('胶囊态 · TimerCapsule · 底色 #10B981 · time=毫秒时长初值，系统每秒自走字（字体系统渲染）')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(9)
          .fontColor($r('app.color.color_text_tertiary'))
          .margin({ top: 4 })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 场景二卡片态模拟：任务名 + 剩余时间 + 标记完成按钮
      Column({ space: 10 }) {
        Text('提交报名表')
          .fontFamily(Typography.FAMILY)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.color_text_primary'))
          .width('100%')

        Row({ space: 4 }) {
          Text('专注中 · 剩余 ')
            .fontFamily(Typography.SANS_FAMILY)
            .fontSize(12)
            .fontColor($r('app.color.color_text_secondary'))
          // ${placeholder.timer} 官方占位符：系统每秒自动替换剩余时间
          Text('24:37')
            .fontFamily(Typography.FAMILY)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(LV_COLOR_BRAND)
        }
        .width('100%')

        Row({ space: 10 }) {
          Text('标记完成')
            .fontFamily(Typography.SANS_FAMILY)
            .fontSize(12)
            .fontWeight(Weight.TITLE)
            .fontColor(LV_COLOR_ON_BRAND)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(LV_COLOR_BRAND)
            .borderRadius(16)
          Blank()
        }
        .width('100%')

        Text('卡片态 · 标题 16sp 加粗 · 剩余时间=${placeholder.timer} 系统自刷新 · ' +
          'ServiceButton「标记完成」(WantAgent 回调落库) · 按钮 #10B981 底白字')
          .fontFamily(Typography.SANS_FAMILY)
          .fontSize(9)
          .fontColor($r('app.color.color_text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .backgroundColor($r('app.color.color_bg_card'))
      .borderRadius(Radius.CARD)
      .shadow(ShadowToken.hearthInner)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(20)
    .backgroundColor($r('app.color.color_surface_glass'))
    .borderRadius(Radius.CARD)
    .shadow(ShadowToken.flat.near)
  }
}
