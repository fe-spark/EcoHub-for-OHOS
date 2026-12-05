import { MovieBasicInfo, MovieDescriptor, MovieUrlInfo, PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { AppIcon } from '../common/AppIcon';
import { FilmDetailHeader } from './FilmDetailHeader';
import { EpisodeEntry, PlayEpisodeHelper, PlaySourceStrip } from './PlayGroupBar';
import { PlayEpisodeSheet } from './PlayEpisodeSheet';
import { FilmCard } from './FilmCard';
import { DanmakuStatusTone } from '../../modules/player/DanmakuStatus';

/**
 * 播放页详情面板：紧凑头部 + 播放源条 + 横向单行速选 + 半屏抽屉 + 相关推荐
 */
@Component
export struct PlayDetailPanel {
  @Prop @Watch('onFilmIdChange') filmId: string = '';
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
  @Prop isSplit: boolean = false;
  @Prop canDanmaku: boolean = false;
  @Prop danmakuEnabled: boolean = true;
  @Prop danmakuStatusTone: string = DanmakuStatusTone.NONE;
  @Prop danmakuShortLabel: string = '';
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

  @State private isReversed: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  private sourceScroller: Scroller = new Scroller();
  private episodeScroller: Scroller = new Scroller();
  private episodeDialog: CustomDialogController | null = null;

  aboutToAppear(): void {
    this.syncSourceBar(false);
    this.syncEpisodeBar(false);
  }

  aboutToDisappear(): void {
    this.closeEpisodeDialog();
  }

  private closeEpisodeDialog(): void {
    if (this.episodeDialog) {
      this.episodeDialog.close();
      this.episodeDialog = null;
    }
  }

  private onFilmIdChange(): void {
    this.isReversed = false;
    this.closeEpisodeDialog();
  }

  private effectiveViewingSourceId(): string {
    const id = this.viewingSourceId || this.playingSourceId;
    return PlayEpisodeHelper.findSource(this.sources, id)?.id || '';
  }

  private onSourcesChange(): void {
    if (!this.viewingSourceId && this.playingSourceId) {
      this.viewingSourceId = this.playingSourceId;
    }
    Promise.resolve().then(() => {
      this.syncSourceBar(false);
      this.syncEpisodeBar(false);
    });
  }

  private onViewSourceChange(): void {
    Promise.resolve().then(() => {
      this.syncSourceBar(true);
      this.syncEpisodeBar(true);
    });
  }

  private onPlayIndexChange(): void {
    if (this.viewingSourceId === this.playingSourceId) {
      Promise.resolve().then(() => {
        this.syncEpisodeBar(true);
      });
    }
  }

  private episodeList(): MovieUrlInfo[] {
    return PlayEpisodeHelper.episodeListOf(this.sources, this.effectiveViewingSourceId());
  }

  /**
   * 横向速选条仅渲染当前所在 100 集窗口，避免超大剧集一次性创建过多节点
   */
  private stripEpisodes(): EpisodeEntry[] {
    const list = this.episodeList();
    const total = list.length;
    if (total === 0) {
      return [];
    }
    let start = 0;
    if (total > PlayEpisodeHelper.GROUP_SIZE && this.effectiveViewingSourceId() === this.playingSourceId) {
      const pos = PlayEpisodeHelper.displayPositionOf(this.episodeIndex, total, this.isReversed);
      start = Math.floor(pos / PlayEpisodeHelper.GROUP_SIZE) * PlayEpisodeHelper.GROUP_SIZE;
    }
    const end = Math.min(total, start + PlayEpisodeHelper.GROUP_SIZE);
    const result: EpisodeEntry[] = [];
    for (let pos = start; pos < end; pos++) {
      const origIndex = this.isReversed ? (total - 1 - pos) : pos;
      result.push({ info: list[origIndex], origIndex: origIndex });
    }
    return result;
  }

  private syncSourceBar(smooth: boolean): void {
    if (this.sources.length <= 1) {
      return;
    }
    const activeId = this.effectiveViewingSourceId();
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === activeId) {
        try {
          this.sourceScroller.scrollToIndex(i, smooth, ScrollAlign.CENTER);
        } catch (_e) {}
        break;
      }
    }
  }

  private syncEpisodeBar(smooth: boolean): void {
    const strip = this.stripEpisodes();
    if (strip.length === 0) {
      return;
    }
    if (this.effectiveViewingSourceId() !== this.playingSourceId) {
      try {
        this.episodeScroller.scrollToIndex(0, smooth, ScrollAlign.START);
      } catch (_e) {}
      return;
    }
    for (let i = 0; i < strip.length; i++) {
      if (strip[i].origIndex === this.episodeIndex) {
        try {
          this.episodeScroller.scrollToIndex(i, smooth, ScrollAlign.CENTER);
        } catch (_e) {}
        break;
      }
    }
  }

  private openEpisodeSheet(): void {
    this.closeEpisodeDialog();
    this.episodeDialog = new CustomDialogController({
      builder: PlayEpisodeSheet({
        sources: this.sources,
        playingSourceId: this.playingSourceId,
        initViewingSourceId: this.effectiveViewingSourceId(),
        episodeIndex: this.episodeIndex,
        initReversed: this.isReversed,
        isSplit: this.isSplit,
        remarks: this.descriptor?.remarks || '',
        onViewSource: (id: string) => {
          if (this.onViewSource) {
            this.onViewSource(id);
          }
        },
        onSelectEpisode: (sourceId: string, index: number) => {
          if (this.onSelectEpisode) {
            this.onSelectEpisode(sourceId, index);
          }
        },
        onReversedChange: (rev: boolean) => {
          this.isReversed = rev;
          Promise.resolve().then(() => {
            this.syncEpisodeBar(true);
          });
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      backgroundColor: Color.Transparent,
      maskColor: 'rgba(0, 0, 0, 0.45)',
      cancel: () => {
        this.episodeDialog = null;
      }
    });
    this.episodeDialog.open();
  }

  private isEpisodeOn(origIndex: number): boolean {
    return this.effectiveViewingSourceId() === this.playingSourceId && this.episodeIndex === origIndex;
  }

  @Builder
  episodeChip(ep: MovieUrlInfo, origIndex: number) {
    Text(ep.episode)
      .fontSize(12.5)
      .fontWeight(this.isEpisodeOn(origIndex) ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.isEpisodeOn(origIndex) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
      .height(38)
      .constraintSize({ minWidth: 68, maxWidth: 168 })
      .padding({ left: 12, right: 12 })
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .backgroundColor(this.isEpisodeOn(origIndex) ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)
      .border({ width: this.isEpisodeOn(origIndex) ? 1.5 : 0, color: AppTheme.ACCENT })
      .gesture(LongPressGesture({ repeat: false }).onAction(() => {
        PlayEpisodeHelper.showEpisodeTitle(this.getUIContext(), ep.episode);
      }))
      .onClick(() => {
        if (this.isEpisodeOn(origIndex) || !this.onSelectEpisode) {
          PlayEpisodeHelper.showEpisodeTitle(this.getUIContext(), ep.episode);
          return;
        }
        this.onSelectEpisode(this.effectiveViewingSourceId(), origIndex);
      })
  }

  @Builder
  episodeSection() {
    Column() {
      Row() {
        Text('选集')
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)

        if (PlayEpisodeHelper.statusLabel(this.descriptor?.remarks || '', this.episodeList().length) !== '') {
          Text(PlayEpisodeHelper.statusLabel(this.descriptor?.remarks || '', this.episodeList().length))
            .fontSize(12)
            .fontColor(AppTheme.TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8 })
            .layoutWeight(1)
        } else {
          Blank()
        }

        if (this.episodeList().length > 0) {
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(12.5)
              .fontColor(AppTheme.TEXT_SECONDARY)
            AppIcon({
              src: $r('sys.symbol.chevron_right'),
              iconSize: 12,
              color: AppTheme.TEXT_MUTED
            })
          }
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .margin({ left: 8 })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 36 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .margin({ bottom: 4 })
      .onClick(() => {
        if (this.episodeList().length > 0) {
          this.openEpisodeSheet();
        }
      })

      if (this.stripEpisodes().length === 0) {
        Text('暂无数据')
          .fontSize(13)
          .fontColor(AppTheme.TEXT_MUTED)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 16 })
      } else {
        List({ space: 8, scroller: this.episodeScroller }) {
          ForEach(this.stripEpisodes(), (entry: EpisodeEntry) => {
            ListItem() {
              this.episodeChip(entry.info, entry.origIndex)
            }
          }, (entry: EpisodeEntry) => `strip_${this.viewingSourceId}_${this.isReversed}_${entry.origIndex}`)

          if (this.episodeList().length > this.stripEpisodes().length) {
            ListItem() {
              Text(`共${this.episodeList().length}集 >`)
                .fontSize(12)
                .fontColor(AppTheme.TEXT_SECONDARY)
                .height(38)
                .padding({ left: 12, right: 12 })
                .textAlign(TextAlign.Center)
                .backgroundColor(AppTheme.BG_CHIP)
                .borderRadius(AppTheme.RADIUS_MD)
                .onClick(() => {
                  this.openEpisodeSheet();
                })
            }
          }
        }
        .listDirection(Axis.Horizontal)
        .alignListItem(ListItemAlign.Center)
        .scrollBar(BarState.Off)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        .width('100%')
        .height(38)
        .contentStartOffset(12)
        .contentEndOffset(12)
        .onAppear(() => {
          this.syncEpisodeBar(false);
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private relatedCols(): number {
    return this.isSplit ? 3 : Breakpoint.gridCols(this.widthBp);
  }

  private relatedRowIds(cols: number): number[] {
    return Array.from({ length: Math.ceil(this.related.length / cols) }, (_v: Object, i: number) => i);
  }

  private relatedColIds(cols: number): number[] {
    return Array.from({ length: cols }, (_v: Object, i: number) => i);
  }

  @Builder
  relatedCell(idx: number) {
    if (idx < this.related.length) {
      Column() {
        FilmCard({
          film: this.related[idx],
          onClickCard: (clicked: MovieBasicInfo) => {
            if (this.onOpenRelated) {
              this.onOpenRelated(clicked);
            }
          }
        }).width('100%')
      }.layoutWeight(1)
    } else {
      Column().layoutWeight(1)
    }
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

        if (this.isSplit && this.onViewAllRelated && this.related.length > 0) {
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
        Column({ space: 12 }) {
          ForEach(this.relatedRowIds(this.relatedCols()), (row: number) => {
            Row({ space: 8 }) {
              ForEach(this.relatedColIds(this.relatedCols()), (col: number) => {
                this.relatedCell(row * this.relatedCols() + col)
              }, (col: number) => `rel_cell_${this.filmId}_${this.relatedCols()}_${row}_${col}`)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (row: number) => `rel_row_${this.filmId}_${this.relatedCols()}_${row}`)
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 16 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 4 })
  }

  build() {
    List() {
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
          danmakuStatusTone: this.danmakuStatusTone,
          danmakuShortLabel: this.danmakuShortLabel,
          canCast: this.canCast,
          isCasting: this.isCasting,
          onToggleDanmaku: this.onToggleDanmaku,
          onCast: this.onCast
        })
      }

      if (this.sources.length > 0 || this.episodeList().length > 0) {
        ListItem() {
          Column() {
            Row()
              .width('100%')
              .height(1)
              .backgroundColor(AppTheme.BORDER_SOLID)

            if (this.sources.length > 0) {
              Column() {
                PlaySourceStrip({
                  sources: this.sources,
                  viewingSourceId: this.effectiveViewingSourceId(),
                  sourceScroller: this.sourceScroller,
                  onViewSource: (id: string) => {
                    if (this.onViewSource) {
                      this.onViewSource(id);
                    }
                  }
                })
              }
              .margin({ top: 12, bottom: 8 })
              .onAppear(() => {
                this.syncSourceBar(false);
              })
            }

            this.episodeSection()
          }
          .width('100%')
        }
      }

      if (this.related.length > 0 || this.relateLoading) {
        ListItem() {
          this.relatedSection()
        }
      }
    }
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
