import { MovieBasicInfo, MovieDescriptor, MovieUrlInfo, PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';
import { FilmDetailHeader } from './FilmDetailHeader';
import { PlayGroupBar } from './PlayGroupBar';
import { FilmCard } from './FilmCard';

const GROUP_SIZE = 100;
const EPISODE_MIN_H = 44, EP_COLS_COMPACT = 3, EP_COLS_WIDE = 2, EP_NAME_WIDE_LEN = 6;

interface EpisodeEntry {
  info: MovieUrlInfo;
  origIndex: number;
}

@Component
export struct PlayDetailPanel {
  @Prop filmId: string = '';
  @Prop picture: string = '';
  @Prop name: string = '';
  @Prop subTitle: string = '';
  @Prop actor: string = '';
  @Prop sourceName: string = '';
  @Prop plot: string = '';
  @Prop descriptor: MovieDescriptor | null = null;
  @Prop @Watch('onSourcesChange') sources: PlaySource[] = [];
  @Prop @Watch('onPlayIndexChange') playingSourceId: string = '';
  @Prop @Watch('onViewSourceChange') viewingSourceId: string = '';
  @Prop @Watch('onPlayIndexChange') episodeIndex: number = 0;
  @Prop @Watch('onSplitChange') isSplit: boolean = false;
  @Prop canDanmaku: boolean = false;
  @Prop danmakuEnabled: boolean = true;
  @Prop canCast: boolean = false;
  @Prop isCasting: boolean = false;
  @Prop related: MovieBasicInfo[] = [];
  @Prop relateLoading: boolean = false;
  @Prop relatedTitle: string = '相关推荐';
  onViewSource?: (id: string) => void;
  onSelectEpisode?: (sourceId: string, index: number) => void;
  onToggleDanmaku?: () => void;
  onCast?: () => void;
  onOpenRelated?: (film: MovieBasicInfo) => void;
  onViewAllRelated?: () => void;
  @State private groupSourceIds: string[] = [];
  @State private groupIndexes: number[] = [];
  @State private isReversed: boolean = false;
  @State private headerHeight: number = 64;
  @State private ready: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  private listScroller: Scroller = new Scroller();
  private groupScroller: Scroller = new Scroller();
  private sourceScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.syncGroupFromPlayingEpisode();
    this.checkReadyAndScroll();
    this.syncSourceBar(false);
  }

  private onSourcesChange(): void {
    this.syncGroupFromPlayingEpisode();
    this.checkReadyAndScroll();
    this.syncSourceBar(false);
  }

  private onViewSourceChange(): void {
    this.clampGroup(this.viewingSourceId);
    this.syncSourceBar(true);
    this.syncGroupBar(true);
  }

  private onPlayIndexChange(): void {
    if (this.viewingSourceId === this.playingSourceId) {
      const total = this.episodeList().length;
      const pos = this.displayPositionOf(this.episodeIndex, total);
      this.setGroup(this.viewingSourceId, Math.floor(pos / GROUP_SIZE), false);
      Promise.resolve().then(() => {
        this.scrollToFocusedEpisode(true);
      });
    }
  }

  private onSplitChange(): void {
    Promise.resolve().then(() => {
      this.scrollToFocusedEpisode(false);
    });
  }

  private displayPositionOf(origIndex: number, total: number): number {
    if (total <= 0) {
      return 0;
    }
    const safe = Math.min(Math.max(origIndex, 0), total - 1);
    return this.isReversed ? (total - 1 - safe) : safe;
  }

  private checkReadyAndScroll(): void {
    const total = this.episodeList().length;
    const pos = this.displayPositionOf(this.episodeIndex, total);
    const isTop = (this.groupOf(this.viewingSourceId) === 0 && Math.floor((pos % GROUP_SIZE) / this.epCols()) === 0) ||
      !this.needsGrouping();
    if (isTop) {
      this.ready = true;
      this.scrollToFocusedEpisode(false);
    } else {
      this.ready = false;
      this.scrollToFocusedEpisode(false);
      Promise.resolve().then(() => {
        this.ready = true;
      });
    }
  }

  private syncGroupFromPlayingEpisode(): void {
    if (!this.viewingSourceId && this.playingSourceId) {
      this.viewingSourceId = this.playingSourceId;
    }
    if (this.viewingSourceId === this.playingSourceId) {
      const pos = this.displayPositionOf(this.episodeIndex, this.episodeList().length);
      const targetGroup = Math.floor(pos / GROUP_SIZE);
      this.setGroup(this.viewingSourceId, targetGroup, false);
    } else {
      this.clampGroup(this.viewingSourceId);
    }
  }

  private syncGroupBar(smooth: boolean): void {
    if (this.needsGrouping()) {
      try {
        const g = this.groupOf(this.viewingSourceId);
        this.groupScroller.scrollToIndex(g, smooth, ScrollAlign.CENTER);
      } catch (_e) {}
    }
  }

  private syncSourceBar(smooth: boolean): void {
    if (this.sources.length <= 1) {
      return;
    }
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === this.viewingSourceId) {
        try {
          this.sourceScroller.scrollToIndex(i, smooth, ScrollAlign.CENTER);
        } catch (_err) {}
        break;
      }
    }
  }

  private toggleReverse(): void {
    this.isReversed = !this.isReversed;
    const total = this.episodeList().length;
    if (this.viewingSourceId === this.playingSourceId && total > 0) {
      const pos = this.displayPositionOf(this.episodeIndex, total);
      this.setGroup(this.viewingSourceId, Math.floor(pos / GROUP_SIZE), false);
    } else {
      this.setGroup(this.viewingSourceId, 0, false);
    }
    Promise.resolve().then(() => {
      this.scrollToFocusedEpisode(true);
    });
  }

  private scrollToFocusedEpisode(smooth: boolean = false): void {
    const list = this.episodeList();
    if (list.length === 0) {
      return;
    }
    const g = this.groupOf(this.viewingSourceId);
    const start = g * GROUP_SIZE;
    const end = start + GROUP_SIZE;
    const displayPos = this.displayPositionOf(this.episodeIndex, list.length);
    const inGroup = this.viewingSourceId === this.playingSourceId &&
      this.episodeIndex >= 0 &&
      this.episodeIndex < list.length &&
      displayPos >= start &&
      displayPos < end;

    // 1. 同步横向滚动分组栏与播放源栏，使选中的胶囊进入视野
    this.syncGroupBar(smooth);
    this.syncSourceBar(smooth);

    // 2. 纵向列表定位：基于 headerHeight 与行高精确推移，不被吸顶栏遮挡
    try {
      if (inGroup) {
        const localIndex = displayPos - start;
        const targetRow = Math.floor(localIndex / this.epCols());
        const maxRow = Math.max(0, Math.ceil(this.visibleEpisodes().length / this.epCols()) - 1);
        const safeRow = Math.min(targetRow, maxRow);

        if (!this.isSplit && ((g === 0 && safeRow === 0) || (safeRow <= 1 && !this.needsGrouping()))) {
          this.listScroller.scrollToIndex(0, smooth, ScrollAlign.START);
          return;
        }

        const rowH = 54;
        const targetOffset = Math.max(0, this.headerHeight + safeRow * rowH);
        this.listScroller.scrollTo({
          xOffset: 0,
          yOffset: targetOffset,
          animation: smooth ? { duration: 250, curve: Curve.EaseInOut } : undefined
        });
      } else {
        this.listScroller.scrollTo({
          xOffset: 0,
          yOffset: this.headerHeight,
          animation: smooth ? { duration: 200, curve: Curve.EaseInOut } : undefined
        });
      }
    } catch (_err) {
      try { this.listScroller.scrollToIndex(0, smooth, ScrollAlign.START); } catch (_e) {}
    }
  }

  private findSource(id: string): PlaySource | null {
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === id) {
        return this.sources[i];
      }
    }
    return this.sources.length > 0 ? this.sources[0] : null;
  }

  private episodeList(): MovieUrlInfo[] {
    const source = this.findSource(this.viewingSourceId);
    return source ? source.linkList : [];
  }

  private groupOf(sourceId: string): number {
    const index = this.groupSourceIds.indexOf(sourceId);
    return index >= 0 ? this.groupIndexes[index] : 0;
  }

  private setGroup(sourceId: string, groupIndex: number, scrollReset: boolean = true): void {
    if (!sourceId) {
      return;
    }
    const count = this.groupCount();
    const safe = count <= 0 ? 0 : Math.min(Math.max(groupIndex, 0), count - 1);
    const oldGroup = this.groupOf(sourceId);
    if (oldGroup === safe && this.groupSourceIds.indexOf(sourceId) >= 0) {
      if (scrollReset) {
        Promise.resolve().then(() => {
          this.scrollToFocusedEpisode(true);
        });
      }
      return;
    }
    const ids = this.groupSourceIds.slice();
    const values = this.groupIndexes.slice();
    const index = ids.indexOf(sourceId);
    if (index >= 0) {
      values[index] = safe;
    } else {
      ids.push(sourceId);
      values.push(safe);
    }
    this.groupSourceIds = ids;
    this.groupIndexes = values;
    if (scrollReset) {
      Promise.resolve().then(() => {
        this.scrollToFocusedEpisode(true);
      });
    }
  }

  private groupCount(): number {
    const total = this.episodeList().length;
    if (total <= 0) {
      return 0;
    }
    return Math.ceil(total / GROUP_SIZE);
  }

  private needsGrouping(): boolean {
    return this.episodeList().length > GROUP_SIZE;
  }

  private clampGroup(sourceId: string): void {
    this.setGroup(sourceId, this.groupOf(sourceId), false);
  }

  private groupStart(): number {
    return this.groupOf(this.viewingSourceId) * GROUP_SIZE;
  }

  private visibleEpisodes(): EpisodeEntry[] {
    const list = this.episodeList();
    const total = list.length;
    if (total === 0) {
      return [];
    }
    const start = this.needsGrouping() ? this.groupStart() : 0;
    const end = this.needsGrouping() ? Math.min(start + GROUP_SIZE, total) : total;
    const result: EpisodeEntry[] = [];
    for (let pos = start; pos < end; pos++) {
      const origIndex = this.isReversed ? (total - 1 - pos) : pos;
      result.push({ info: list[origIndex], origIndex: origIndex });
    }
    return result;
  }

  private groupLabel(index: number): string {
    const total = this.episodeList().length;
    if (this.isReversed) {
      const start = total - index * GROUP_SIZE;
      const end = Math.max(1, total - (index + 1) * GROUP_SIZE + 1);
      return `${start}-${end}`;
    }
    const start = index * GROUP_SIZE + 1;
    const end = Math.min((index + 1) * GROUP_SIZE, total);
    return `${start}-${end}`;
  }

  private groupIndexesOf(): number[] {
    return Array.from({ length: this.groupCount() }, (_v: Object, i: number) => i);
  }

  private usesWideTiles(): boolean {
    const list = this.visibleEpisodes();
    for (let i = 0; i < list.length; i++) {
      if (list[i].info.episode.length > EP_NAME_WIDE_LEN) {
        return true;
      }
    }
    return false;
  }

  private epCols(): number {
    if (this.isSplit) {
      return this.usesWideTiles() ? EP_COLS_WIDE : EP_COLS_COMPACT;
    }
    if (this.widthBp === 'lg' || this.widthBp === 'xl') {
      return this.usesWideTiles() ? 3 : 5;
    }
    if (this.widthBp === 'md') {
      return this.usesWideTiles() ? 3 : 4;
    }
    return this.usesWideTiles() ? EP_COLS_WIDE : EP_COLS_COMPACT;
  }

  private epMaxLines(): number {
    return this.usesWideTiles() ? 2 : 1;
  }

  private colIds(): number[] {
    return Array.from({ length: this.epCols() }, (_v: Object, i: number) => i);
  }

  private epRowIds(): number[] {
    const total = Math.ceil(this.visibleEpisodes().length / this.epCols());
    return Array.from({ length: total }, (_v: Object, i: number) => i);
  }

  private showEpisodeTitle(name: string): void {
    const text = name.trim();
    if (!text) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '剧集名称',
      message: text,
      autoCancel: true,
      confirm: { value: '知道了', action: () => {} }
    });
  }

  private isEpisodeOn(origIndex: number): boolean {
    return this.viewingSourceId === this.playingSourceId && this.episodeIndex === origIndex;
  }

  private hasGroupBar(): boolean {
    return this.sources.length > 0 || this.episodeList().length > 0;
  }

  @Builder
  groupBar() {
    if (this.hasGroupBar()) {
      PlayGroupBar({
        sources: this.sources,
        viewingSourceId: this.viewingSourceId,
        needsGrouping: this.needsGrouping(),
        groupIndexes: this.groupIndexesOf(),
        currentGroup: this.groupOf(this.viewingSourceId),
        episodeCount: this.episodeList().length,
        remarks: this.descriptor?.remarks || '',
        isReversed: this.isReversed,
        sourceScroller: this.sourceScroller,
        groupScroller: this.groupScroller,
        onViewSource: (id: string) => {
          if (this.onViewSource) {
            this.onViewSource(id);
          }
        },
        onSelectGroup: (index: number) => {
          this.setGroup(this.viewingSourceId, index, true);
        },
        onToggleReverse: () => {
          this.toggleReverse();
        },
        groupLabel: (index: number) => this.groupLabel(index)
      })
    }
  }

  @Builder
  epCell(index: number) {
    if (index < this.visibleEpisodes().length) {
      Column() {
        this.episodeTile(this.visibleEpisodes()[index].info, this.visibleEpisodes()[index].origIndex)
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
    } else {
      Column().layoutWeight(1).constraintSize({ minWidth: 0 })
    }
  }

  @Builder
  epRow(row: number) {
    Row({ space: AppTheme.SPACE_SM }) {
      ForEach(this.colIds(), (col: number) => {
        this.epCell(row * this.epCols() + col)
      }, (col: number) => `ep_col_${this.viewingSourceId}_${this.isReversed}_${row}_${col}`)
    }
    .width('100%')
    .height(54)
    .padding({ left: 12, right: 12, top: 4, bottom: 6 })
  }

  @Builder
  episodeTile(ep: MovieUrlInfo, origIndex: number) {
    Text(ep.episode)
      .fontSize(AppTheme.FONT_BASE)
      .fontWeight(this.isEpisodeOn(origIndex) ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.isEpisodeOn(origIndex) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
      .width('100%')
      .constraintSize({ minHeight: EPISODE_MIN_H })
      .padding({ left: this.isSplit ? 4 : AppTheme.SPACE_SM, right: this.isSplit ? 4 : AppTheme.SPACE_SM, top: 10, bottom: 10 })
      .textAlign(TextAlign.Center)
      .maxLines(this.epMaxLines())
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .backgroundColor(this.isEpisodeOn(origIndex) ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)
      .border({ width: this.isEpisodeOn(origIndex) ? 2 : 0, color: AppTheme.ACCENT })
      .gesture(LongPressGesture({ repeat: false }).onAction(() => { this.showEpisodeTitle(ep.episode); }))
      .onClick(() => {
        if (this.isEpisodeOn(origIndex) || !this.onSelectEpisode) {
          this.showEpisodeTitle(ep.episode);
          return;
        }
        this.onSelectEpisode(this.viewingSourceId, origIndex);
      })
  }

  @Builder
  relatedSection() {
    Column() {
      Row() {
        Text(this.relatedTitle)
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)

        if (this.onViewAllRelated && this.related.length > 0) {
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(AppTheme.FONT_SM)
              .fontColor(AppTheme.TEXT_MUTED)
            AppIcon({
              src: $r('sys.symbol.chevron_right'),
              iconSize: 11,
              color: AppTheme.TEXT_MUTED
            })
          }
          .padding({ left: 8, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onViewAllRelated) {
              this.onViewAllRelated();
            }
          })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 10 })

      if (this.relateLoading && this.related.length === 0) {
        Row() {
          LoadingProgress().width(18).height(18).color(AppTheme.ACCENT)
          Text('加载中...')
            .fontSize(AppTheme.FONT_SM)
            .fontColor(AppTheme.TEXT_MUTED)
            .margin({ left: 8 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 12, bottom: 18 })
      } else {
        Scroll() {
          Row({ space: AppTheme.SPACE_SM }) {
            ForEach(this.related, (film: MovieBasicInfo) => {
              FilmCard({
                film: film,
                cardWidth: this.isSplit ? 96 : 106,
                onClickCard: (clicked: MovieBasicInfo) => {
                  if (this.onOpenRelated) {
                    this.onOpenRelated(clicked);
                  }
                }
              })
            }, (film: MovieBasicInfo, idx: number) => `${film.sourceId}_${film.id}_${film.sourceMid}_${idx}`)
          }
          .padding({ left: 12, right: 12, bottom: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 4 })
  }

  build() {
    List({ scroller: this.listScroller }) {
      ListItem() {
        FilmDetailHeader({
          filmId: this.filmId,
          picture: this.picture,
          name: this.name,
          subTitle: this.subTitle,
          actor: this.actor,
          sourceName: this.sourceName,
          plot: this.plot,
          descriptor: this.descriptor,
          canDanmaku: this.canDanmaku,
          danmakuEnabled: this.danmakuEnabled,
          canCast: this.canCast,
          isCasting: this.isCasting,
          onToggleDanmaku: this.onToggleDanmaku,
          onCast: this.onCast
        })
      }
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const h = Number(newVal.height);
        if (h > 0 && Math.abs(this.headerHeight - h) > 1) this.headerHeight = h;
      })

      ListItemGroup({ header: this.groupBar }) {
        if (this.episodeList().length === 0) {
          ListItem() {
            Text('暂无数据')
              .fontSize(13)
              .fontColor(AppTheme.TEXT_MUTED)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 32, bottom: 32 })
          }
        } else {
          ForEach(this.epRowIds(), (row: number) => {
            ListItem() {
              this.epRow(row)
            }
          }, (row: number) => `ep_row_${this.viewingSourceId}_${this.groupStart()}_${this.isReversed}_${row}`)
        }
      }

      if (this.related.length > 0 || this.relateLoading) {
        ListItem() {
          this.relatedSection()
        }
      }
    }
    .sticky(StickyStyle.Header)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .opacity(this.ready ? 1 : 0)
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .onAppear(() => {
      this.scrollToFocusedEpisode(false);
      this.syncSourceBar(false);
    })
  }
}
