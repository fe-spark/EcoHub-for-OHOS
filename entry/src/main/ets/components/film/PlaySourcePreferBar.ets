import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

/**
 * 播放源区块标题栏（与下方「选集」标题对齐）：展示线路数 / 测速进度与「重测」入口
 */
@Component
export struct PlaySourcePreferBar {
  @Prop sourceCount: number = 0;
  @Prop isProbing: boolean = false;
  @Prop statusText: string = '';
  @Prop horizontalPadding: number = 12;
  onRetest?: () => void;

  private hintText(): string {
    return this.statusText !== '' ? this.statusText : `共${this.sourceCount}条`;
  }

  build() {
    Row() {
      Text('线路')
        .fontSize(AppTheme.FONT_MD)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.TEXT_PRIMARY)

      if (this.isProbing) {
        LoadingProgress()
          .width(12)
          .height(12)
          .color(AppTheme.ACCENT)
          .margin({ left: 8 })
      }

      Text(this.hintText())
        .fontSize(12)
        .fontColor(this.statusText.indexOf('最快') === 0 ? '#4ADE80' : AppTheme.TEXT_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: this.isProbing ? 5 : 8 })
        .layoutWeight(1)

      if (!this.isProbing && this.onRetest) {
        Row({ space: 2 }) {
          AppIcon({
            src: $r('sys.symbol.arrow_clockwise'),
            iconSize: 13,
            color: AppTheme.TEXT_SECONDARY
          })
          Text('重测')
            .fontSize(12)
            .fontColor(AppTheme.TEXT_SECONDARY)
        }
        .padding({ left: 6, right: 6, top: 3, bottom: 3 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (this.onRetest) {
            this.onRetest();
          }
        })
      }
    }
    .width('100%')
    .padding({ left: this.horizontalPadding, right: this.horizontalPadding, top: 10, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }
}
