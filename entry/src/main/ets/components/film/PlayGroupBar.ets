import { UIContext } from '@kit.ArkUI';
import { MovieUrlInfo, PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { SourceProbeResult, formatProbeLabel } from '../../services/PlaySourceProbe';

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
 * 横向播放源切换条：多线路时展示固定高度双行卡片（对齐选中选集风格，避免测速回填造成跳动），单线路保持紧凑胶囊
 */
@Component
export struct PlaySourceStrip {
  @Prop sources: PlaySource[] = [];
  @Prop viewingSourceId: string = '';
  @Prop horizontalPadding: number = 12;
  @Prop probeBySourceId: Record<string, SourceProbeResult> = {};
  @Prop probingSourceIds: string[] = [];
  @Prop preferredSourceId: string = '';
  @Prop isProbing: boolean = false;
  sourceScroller?: Scroller;
  onViewSource?: (sourceId: string) => void;

  private useCards(): boolean {
    return this.sources.length > 1;
  }

  private probeLabelOf(sourceId: string): string {
    const testing = this.probingSourceIds.indexOf(sourceId) >= 0;
    const result = this.probeBySourceId[sourceId];
    return formatProbeLabel(result, testing, this.isProbing);
  }

  private estimateTextWidth(text: string, fontSizeVp: number, fontWeight: FontWeight): number {
    try {
      const px = this.getUIContext().getMeasureUtils().measureText({
        textContent: text,
        fontSize: `${fontSizeVp}vp`,
        fontWeight
      });
      return this.getUIContext().px2vp(px);
    } catch (_e) {
      let width = 0;
      for (let i = 0; i < text.length; i++) {
        width += text.charCodeAt(i) > 127 ? fontSizeVp : fontSizeVp * 0.6;
      }
      return width;
    }
  }

  private cardWidthOf(source: PlaySource): number {
    const isActive = this.viewingSourceId === source.id;
    const nameW = this.estimateTextWidth(source.name, 12.5, isActive ? FontWeight.Bold : FontWeight.Medium);
    const epText = source.linkList.length > 0 ? `${source.linkList.length}集` : '';
    const epW = epText ? this.estimateTextWidth(epText, 10.5, FontWeight.Normal) : 0;
    const label = this.probeLabelOf(source.id) || '—';
    const dotW = this.probeLabelOf(source.id) !== '' ? 10 : 0;
    const speedW = this.estimateTextWidth(
      label,
      11,
      this.isPreferredOf(source.id) ? FontWeight.Medium : FontWeight.Normal
    ) + dotW;
    const row2W = epW + (epW > 0 ? 14 : 0) + speedW;
    return Math.ceil(Math.max(118, nameW, row2W)) + 26;
  }

  private isPreferredOf(sourceId: string): boolean {
    const result = this.probeBySourceId[sourceId];
    return this.preferredSourceId !== '' && this.preferredSourceId === sourceId && !!result && result.status === 'ok';
  }

  private probeColorOf(sourceId: string): ResourceColor {
    if (this.probingSourceIds.indexOf(sourceId) >= 0) {
      return AppTheme.ACCENT;
    }
    const result = this.probeBySourceId[sourceId];
    if (!result) {
      return AppTheme.TEXT_MUTED;
    }
    if (result.status === 'ok') {
      return this.isPreferredOf(sourceId) ? '#4ADE80' : '#34D399';
    }
    if (result.status === 'timeout') {
      return '#FBBF24';
    }
    if (result.status === 'unreachable') {
      return AppTheme.DANGER;
    }
    return AppTheme.TEXT_MUTED;
  }

  private chipKey(source: PlaySource, idx: number): string {
    const active = this.viewingSourceId === source.id ? 'a' : '0';
    const testing = this.probingSourceIds.indexOf(source.id) >= 0 ? '1' : '0';
    const res = this.probeBySourceId[source.id];
    const metric = res ? `${res.status}_${Math.round(res.score)}_${res.pingMs}` : (this.isProbing ? 'w' : 'n');
    const pref = this.preferredSourceId === source.id ? 'p' : '0';
    return `${source.id}_${idx}_${active}_${testing}_${metric}_${pref}_${this.isProbing ? '1' : '0'}`;
  }

  @Builder
  singleChip(source: PlaySource) {
    Row({ space: 4 }) {
      Text(source.name)
        .fontSize(12.5)
        .fontWeight(this.viewingSourceId === source.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.viewingSourceId === source.id ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      if (source.linkList.length > 0) {
        Text(`${source.linkList.length}`)
          .fontSize(10)
          .fontColor(AppTheme.TEXT_MUTED)
          .flexShrink(0)
      }
    }
    .height(34)
    .constraintSize({ maxWidth: 240 })
    .padding({ left: 12, right: 12 })
    .backgroundColor(this.viewingSourceId === source.id ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: this.viewingSourceId === source.id ? 1.2 : 0.5,
      color: this.viewingSourceId === source.id ? AppTheme.ACCENT : AppTheme.BORDER
    })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.onViewSource) {
        this.onViewSource(source.id);
      }
    })
  }

  @Builder
  sourceCard(source: PlaySource) {
    Column() {
      Text(source.name)
        .fontSize(12.5)
        .fontWeight(this.viewingSourceId === source.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.viewingSourceId === source.id ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
        .maxLines(1)

      Row() {
        if (source.linkList.length > 0) {
          Text(`${source.linkList.length}集`)
            .fontSize(10.5)
            .fontColor(this.viewingSourceId === source.id ? 'rgba(255, 255, 255, 0.78)' : AppTheme.TEXT_MUTED)
            .maxLines(1)
        }

        Blank()

        Row({ space: 5 }) {
          if (this.probeLabelOf(source.id) !== '') {
            Row()
              .width(5)
              .height(5)
              .flexShrink(0)
              .borderRadius(2.5)
              .backgroundColor(this.probeColorOf(source.id))
              .opacity(!this.probeBySourceId[source.id] && this.probingSourceIds.indexOf(source.id) < 0 ? 0.45 : 1)
          }
          Text(this.probeLabelOf(source.id) !== '' ? this.probeLabelOf(source.id) : '—')
            .fontSize(11)
            .fontWeight(this.isPreferredOf(source.id) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.probeLabelOf(source.id) !== '' ? this.probeColorOf(source.id) : AppTheme.TEXT_MUTED)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width(this.cardWidthOf(source))
    .height(56)
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.viewingSourceId === source.id ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: this.viewingSourceId === source.id ? 1.2 : 0.5,
      color: this.viewingSourceId === source.id ? AppTheme.ACCENT : AppTheme.BORDER
    })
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
            if (this.useCards()) {
              this.sourceCard(source)
            } else {
              this.singleChip(source)
            }
          }
        }, (source: PlaySource, idx: number) => this.chipKey(source, idx))
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      .width('100%')
      .height(this.useCards() ? 56 : 34)
      .contentStartOffset(this.horizontalPadding)
      .contentEndOffset(this.horizontalPadding)
    }
  }
}
