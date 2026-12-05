import { UIContext } from '@kit.ArkUI';
import { MovieUrlInfo, PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';

export interface EpisodeEntry {
  info: MovieUrlInfo;
  origIndex: number;
}

/**
 * 选集计算与通用交互辅助工具（主面板与半屏抽屉复用）
 */
export class PlayEpisodeHelper {
  static readonly GROUP_SIZE: number = 100;
  static readonly WIDE_LEN_THRESHOLD: number = 6;

  static findSource(sources: PlaySource[], id: string): PlaySource | null {
    for (let i = 0; i < sources.length; i++) {
      if (sources[i].id === id) {
        return sources[i];
      }
    }
    return sources.length > 0 ? sources[0] : null;
  }

  static episodeListOf(sources: PlaySource[], sourceId: string): MovieUrlInfo[] {
    const source = PlayEpisodeHelper.findSource(sources, sourceId);
    return source ? source.linkList : [];
  }

  static displayPositionOf(origIndex: number, total: number, isReversed: boolean): number {
    if (total <= 0) {
      return 0;
    }
    const safe = Math.min(Math.max(origIndex, 0), total - 1);
    return isReversed ? (total - 1 - safe) : safe;
  }

  static groupLabelOf(index: number, total: number, isReversed: boolean): string {
    if (isReversed) {
      const start = total - index * PlayEpisodeHelper.GROUP_SIZE;
      const end = Math.max(1, total - (index + 1) * PlayEpisodeHelper.GROUP_SIZE + 1);
      return `${start}-${end}`;
    }
    const start = index * PlayEpisodeHelper.GROUP_SIZE + 1;
    const end = Math.min((index + 1) * PlayEpisodeHelper.GROUP_SIZE, total);
    return `${start}-${end}`;
  }

  /**
   * 仅当当前分片中超过 30% 的集数名称较长时才切换宽列模式
   */
  static usesWideTiles(list: MovieUrlInfo[]): boolean {
    if (list.length === 0) {
      return false;
    }
    let wideCount = 0;
    for (let i = 0; i < list.length; i++) {
      if (list[i].episode.length > PlayEpisodeHelper.WIDE_LEN_THRESHOLD) {
        wideCount++;
      }
    }
    return wideCount * 10 >= list.length * 3;
  }

  static statusLabel(remarks: string, episodeCount: number): string {
    const clean = remarks.trim();
    if (clean !== '') {
      return clean;
    }
    return episodeCount > 0 ? `共${episodeCount}集` : '';
  }

  static showEpisodeTitle(uiContext: UIContext, name: string): void {
    const text = name.trim();
    if (!text) {
      return;
    }
    uiContext.showAlertDialog({
      title: '剧集名称',
      message: text,
      autoCancel: true,
      confirm: { value: '知道了', action: () => {} }
    });
  }
}

/**
 * 紧凑单行横向播放源切换条（去除独立大标题行，节省首屏高度）
 */
@Component
export struct PlaySourceStrip {
  @Prop sources: PlaySource[] = [];
  @Prop viewingSourceId: string = '';
  @Prop horizontalPadding: number = 12;
  sourceScroller?: Scroller;
  onViewSource?: (sourceId: string) => void;

  @Builder
  sourceChip(source: PlaySource) {
    Row({ space: 3 }) {
      Text(source.name)
        .fontSize(12.5)
        .fontWeight(this.viewingSourceId === source.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.viewingSourceId === source.id ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .wordBreak(WordBreak.BREAK_ALL)
        .flexShrink(1)
      if (source.linkList.length > 0) {
        Text(`${source.linkList.length}`)
          .fontSize(AppTheme.FONT_2XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.viewingSourceId === source.id ? 'rgba(255, 255, 255, 0.85)' : AppTheme.TEXT_MUTED)
          .flexShrink(0)
          .margin({ bottom: 6 })
      }
    }
    .height(34)
    .constraintSize({ maxWidth: 240 })
    .padding({ left: 12, right: 12 })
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

  build() {
    if (this.sources.length > 0) {
      List({ space: 8, scroller: this.sourceScroller }) {
        ForEach(this.sources, (source: PlaySource) => {
          ListItem() {
            this.sourceChip(source)
          }
        }, (source: PlaySource, idx: number) => `${source.id}_${idx}`)
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      .width('100%')
      .height(34)
      .contentStartOffset(this.horizontalPadding)
      .contentEndOffset(this.horizontalPadding)
    }
  }
}
