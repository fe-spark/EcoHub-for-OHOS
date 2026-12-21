import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

/** 软件源配置页的最近使用历史列表卡片（最多展示 3 条，支持一键填入与打开管理弹窗）。 */
@Component
export struct ServerQuickHistory {
  @Prop history: string[] = [];
  @Prop currentUrl: string = '';
  onSelect: (item: string) => void = (_item: string) => {};
  onManageAll: () => void = () => {};

  private displayHost(url: string): string {
    let text = url.trim();
    const lower = text.toLowerCase();
    if (lower.startsWith('https://')) {
      text = text.substring(8);
    } else if (lower.startsWith('http://')) {
      text = text.substring(7);
    }
    return text.replace(/\/+$/, '') || url;
  }

  private recentItems(): string[] {
    return this.history.slice(0, 3);
  }

  build() {
    if (this.history.length > 0) {
      Column() {
        Row() {
          Text('最近使用')
            .fontSize(12)
            .fontColor(AppTheme.TEXT_MUTED)

          Text(`管理全部 (${this.history.length})`)
            .fontSize(12)
            .fontColor(AppTheme.ACCENT)
            .onClick(() => {
              this.onManageAll();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 4, right: 4 })
        .margin({ bottom: 8 })

        Column() {
          ForEach(this.recentItems(), (item: string, idx: number) => {
            if (idx > 0) {
              Column()
                .width('100%')
                .height(0.5)
                .backgroundColor(AppTheme.BORDER)
            }
            Row() {
              AppIcon({
                src: $r('sys.symbol.clock_fill'),
                iconSize: 13,
                color: item === this.currentUrl ? AppTheme.ACCENT : AppTheme.TEXT_MUTED
              })

              Text(this.displayHost(item))
                .fontSize(13)
                .fontColor(item === this.currentUrl ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
                .fontWeight(item === this.currentUrl ? FontWeight.Medium : FontWeight.Normal)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .margin({ left: 10, right: 8 })

              if (item === this.currentUrl) {
                Text('当前')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppTheme.ACCENT)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(AppTheme.ACCENT_SOFT)
                  .borderRadius(AppTheme.RADIUS_SM)
                  .margin({ right: 6 })
              }

              AppIcon({
                src: $r('sys.symbol.chevron_right'),
                iconSize: 13,
                color: AppTheme.TEXT_MUTED
              })
            }
            .width('100%')
            .height(44)
            .padding({ left: 14, right: 12 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.onSelect(item);
            })
          }, (item: string) => item)
        }
        .width('100%')
        .backgroundColor(AppTheme.BG_ELEVATED)
        .borderRadius(AppTheme.RADIUS_LG)
        .border({ width: 0.5, color: AppTheme.BORDER })
        .clip(true)
      }
      .width('100%')
      .margin({ top: 18 })
    }
  }
}
