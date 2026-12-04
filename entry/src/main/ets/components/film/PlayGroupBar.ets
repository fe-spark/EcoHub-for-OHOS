import { PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

@Component
export struct PlayGroupBar {
  @Prop sources: PlaySource[] = [];
  @Prop viewingSourceId: string = '';
  @Prop needsGrouping: boolean = false;
  @Prop groupIndexes: number[] = [];
  @Prop currentGroup: number = 0;
  @Prop episodeCount: number = 0;
  @Prop remarks: string = '';
  @Prop isReversed: boolean = false;
  sourceScroller?: Scroller;
  groupScroller?: Scroller;
  onViewSource?: (sourceId: string) => void;
  onSelectGroup?: (index: number) => void;
  onToggleReverse?: () => void;
  groupLabel?: (index: number) => string;

  private statusLabel(): string {
    const cleanRemarks = this.remarks.trim();
    if (cleanRemarks !== '') {
      return cleanRemarks;
    }
    return this.episodeCount > 0 ? `共${this.episodeCount}集` : '';
  }

  @Builder
  sourceChip(source: PlaySource) {
    Row({ space: 3 }) {
      Text(source.name)
        .fontSize(AppTheme.FONT_BASE)
        .fontWeight(this.viewingSourceId === source.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.viewingSourceId === source.id ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
      if (source.linkList.length > 0) {
        Text(`${source.linkList.length}`)
          .fontSize(AppTheme.FONT_2XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.viewingSourceId === source.id ? 'rgba(255, 255, 255, 0.85)' : AppTheme.TEXT_MUTED)
          .margin({ bottom: 6 })
      }
    }
    .height(38)
    .padding({ left: 14, right: 14 })
    .backgroundColor(this.viewingSourceId === source.id ? AppTheme.ACCENT : AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: this.viewingSourceId === source.id ? 0 : 0.5,
      color: AppTheme.BORDER
    })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.onViewSource) {
        this.onViewSource(source.id);
      }
    })
  }

  @Builder
  groupChip(index: number) {
    Text(this.groupLabel ? this.groupLabel(index) : `${index + 1}`)
      .fontSize(12.5)
      .fontWeight(this.currentGroup === index ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.currentGroup === index ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
      .height(30)
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.currentGroup === index ? AppTheme.ACCENT : AppTheme.BG_CHIP)
      .borderRadius(AppTheme.RADIUS_PILL)
      .onClick(() => {
        if (this.onSelectGroup) {
          this.onSelectGroup(index);
        }
      })
  }

  build() {
    Column() {
      // 实色分割线：保留视觉分区层次，同时阻断下层滚动内容透光
      Row()
        .width('100%')
        .height(1)
        .backgroundColor(AppTheme.BORDER_SOLID)

      // 1. 播放源区块
      if (this.sources.length > 0) {
        Text('播放源')
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .padding({ left: 12, right: 12 })
          .margin({ top: 10, bottom: 8 })

        List({ space: 8, scroller: this.sourceScroller }) {
          ForEach(this.sources, (source: PlaySource) => {
            ListItem() {
              this.sourceChip(source)
            }
          }, (source: PlaySource) => source.id)
        }
        .listDirection(Axis.Horizontal)
        .alignListItem(ListItemAlign.Center)
        .scrollBar(BarState.Off)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        .width('100%')
        .height(38)
        .contentEndOffset(AppTheme.SPACE_LG)
        .padding({ left: 12, right: 16 })
      }

      // 2. 选集标题与正/逆序切换行
      Row() {
        Row({ space: 10 }) {
          Text('选集')
            .fontSize(AppTheme.FONT_MD)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.TEXT_PRIMARY)

          if (this.episodeCount > 1) {
            Row({ space: 3 }) {
              AppIcon({
                src: this.isReversed ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'),
                iconSize: 12,
                color: this.isReversed ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY
              })
              Text(this.isReversed ? '逆序' : '正序')
                .fontSize(AppTheme.FONT_SM)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isReversed ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.isReversed ? AppTheme.ACCENT_SOFT : AppTheme.BG_CHIP)
            .borderRadius(AppTheme.RADIUS_PILL)
            .onClick(() => {
              if (this.onToggleReverse) {
                this.onToggleReverse();
              }
            })
          }
        }
        .alignItems(VerticalAlign.Center)

        Blank()

        if (this.statusLabel() !== '') {
          Text(this.statusLabel())
            .fontSize(AppTheme.FONT_SM)
            .fontColor(AppTheme.TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .height(30)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12 })
      .margin({ top: this.sources.length > 0 ? 12 : 10 })

      // 3. 大选集分段分组条 (>100集时显示)
      if (this.needsGrouping) {
        List({ space: 8, scroller: this.groupScroller }) {
          ForEach(this.groupIndexes, (index: number) => {
            ListItem() {
              this.groupChip(index)
            }
          }, (index: number) => `group_${this.viewingSourceId}_${this.isReversed}_${index}`)
        }
        .listDirection(Axis.Horizontal)
        .alignListItem(ListItemAlign.Center)
        .scrollBar(BarState.Off)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        .width('100%')
        .height(30)
        .contentEndOffset(AppTheme.SPACE_LG)
        .padding({ left: 12, right: 16 })
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: 8 })
    .backgroundColor(AppTheme.BG)
  }
}
