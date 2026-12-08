/**
 * AppText —— 全局排印组件（R17C-FINAL 模块二）
 *
 * 统一 fontFamily / lineHeight / halfLeading / letterSpacing，
 * 中英文混排呼吸感由 halfLeading + 正负字距共同控制。
 * 应用级字体另由 EntryAbility 通过 ApplicationContext.setFont() 全局兜底，
 * 未迁移到此组件的历史 Text 同样会落到同一衬线体。
 */
import { Typography } from '../constants/DesignTokens';

@ComponentV2
export struct AppText {
  @Param content: ResourceStr = '';
  @Param textSize: number = 14;
  @Param textColor: ResourceColor = $r('app.color.color_text_primary');
  @Param textWeight: number = 400;
  @Param textAlign: TextAlign = TextAlign.Start;
  @Param maxLines: number = 2;
  @Param textOverflow: TextOverflow = TextOverflow.Ellipsis;
  @Param lineHeight: number = Typography.LINE_HEIGHT_BODY;
  /** 大标题传 Typography.TITLE_TRACKING，正文用默认 BODY_TRACKING */
  @Param tracking: number = Typography.BODY_TRACKING;
  @Param halfLeading: boolean = Typography.HALF_LEADING;
  /** 展示文案用 Typography.FAMILY；功能正文/标签显式传 Typography.SANS_FAMILY */
  @Param fontFamily: string = Typography.FAMILY;

  build() {
    Text(this.content)
      .fontFamily(this.fontFamily)
      .fontSize(this.textSize)
      .fontColor(this.textColor)
      .fontWeight(this.textWeight)
      .textAlign(this.textAlign)
      .maxLines(this.maxLines)
      .textOverflow({ overflow: this.textOverflow })
      .lineHeight(this.lineHeight)
      .halfLeading(this.halfLeading)
      .letterSpacing(this.tracking)
  }
}
