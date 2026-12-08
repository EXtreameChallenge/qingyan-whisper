/**
 * ErrorState —— 统一错误反馈组件（设计基础设施 P1-B）
 * 展示错误图标、标题、说明与可选重试操作。内部按钮复用 AppButton。
 */
import { Typography } from '../constants/DesignTokens';
import { AppButton } from './AppButton';

@ComponentV2
export struct ErrorState {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param actionLabel: string = '重试';
  @Param onRetry: () => void = () => {};

  build() {
    Column({ space: $r('app.float.space_inner_m') }) {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(48)
        .fontColor([$r('app.color.color_overdue')])

      Text(this.title)
        .fontFamily(Typography.FAMILY)
        .fontSize($r('app.float.font_title'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.color_text_primary'))
        .textAlign(TextAlign.Center)

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontFamily(Typography.FAMILY)
          .fontSize($r('app.float.font_body'))
          .fontColor($r('app.color.color_text_secondary'))
          .textAlign(TextAlign.Center)
      }

      if (this.actionLabel.length > 0) {
        AppButton({
          label: this.actionLabel,
          variant: 'primary',
          fullWidth: true,
          onTap: () => this.onRetry()
        })
      }
    }
    .width('100%')
    .padding($r('app.float.space_section'))
    .alignItems(HorizontalAlign.Center)
  }
}
