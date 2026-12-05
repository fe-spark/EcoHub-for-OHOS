import { MovieUrlInfo, PlaySource } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';
import { EpisodeEntry, PlayEpisodeHelper, PlaySourceStrip } from './PlayGroupBar';

const SHEET_ROW_H = 46;
const SHEET_WIDE_ROW_H = 56;
const SHEET_TILE_MIN_H = 38;
const SHEET_WIDE_TILE_MIN_H = 48;

/**
 * 半屏全部选集弹窗（支持换源、正逆序切换、大集数分组与高密度网格）
 */
@CustomDialog
export struct PlayEpisodeSheet {
  controller?: CustomDialogController;
  sources: PlaySource[] = [];
  playingSourceId: string = '';
  initViewingSourceId: string = '';
  episodeIndex: number = 0;
  initReversed: boolean = false;
  isSplit: boolean = false;
  remarks: string = '';
  onViewSource?: (sourceId: string) => void;
  onSelectEpisode?: (sourceId: string, index: number) => void;
  onReversedChange?: (reversed: boolean) => void;

  @State private viewingSourceId: string = '';
  @State private isReversed: boolean = false;
  @State private groupSourceIds: string[] = [];
  @State private groupIndexes: number[] = [];
  @State private cachedVisibleEps: EpisodeEntry[] = [];
  @State private cachedIsWide: boolean = false;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_BOTTOM') private bottomInset: number = 16;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';

  private listScroller: Scroller = new Scroller();
  private groupScroller: Scroller = new Scroller();
  private sourceScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const initialId = this.initViewingSourceId || this.playingSourceId;
    this.viewingSourceId = PlayEpisodeHelper.findSource(this.sources, initialId)?.id || '';
    this.isReversed = this.initReversed;
    this.syncGroupFromPlayingEpisode();
    this.refreshVisibleCache();
  }

  private useWideLayout(): boolean {
    return this.isSplit || (this.windowWidth > this.windowHeight && this.windowHeight > 0);
  }

  private sheetHeight(): number {
    if (this.useWideLayout()) {
      return this.windowHeight * 0.85;
    }
    const playerBottom = this.topInset + this.windowWidth * 9 / 16;
    const maxH = this.windowHeight * 0.72;
    const minH = Math.min(280, maxH);
    const raw = this.windowHeight - playerBottom;
    return Math.min(Math.max(minH, raw), maxH);
  }

  private episodeList(): MovieUrlInfo[] {
    return PlayEpisodeHelper.episodeListOf(this.sources, this.viewingSourceId);
  }

  private groupCount(): number {
    const total = this.episodeList().length;
    if (total <= 0) {
      return 0;
    }
    return Math.ceil(total / PlayEpisodeHelper.GROUP_SIZE);
  }

  private needsGrouping(): boolean {
    return this.episodeList().length > PlayEpisodeHelper.GROUP_SIZE;
  }

  private groupOf(sourceId: string): number {
    const idx = this.groupSourceIds.indexOf(sourceId);
    return idx >= 0 ? this.groupIndexes[idx] : 0;
  }

  private setGroup(sourceId: string, groupIndex: number, scrollReset: boolean): void {
    if (!sourceId) {
      return;
    }
    const count = this.groupCount();
    const safe = count <= 0 ? 0 : Math.min(Math.max(groupIndex, 0), count - 1);
    const ids = this.groupSourceIds.slice();
    const vals = this.groupIndexes.slice();
    const idx = ids.indexOf(sourceId);
    if (idx >= 0) {
      vals[idx] = safe;
    } else {
      ids.push(sourceId);
      vals.push(safe);
    }
    this.groupSourceIds = ids;
    this.groupIndexes = vals;
    this.refreshVisibleCache();
    if (scrollReset) {
      Promise.resolve().then(() => {
        this.scrollToFocusedEpisode(true);
      });
    }
  }

  private syncGroupFromPlayingEpisode(): void {
    const list = this.episodeList();
    if (this.viewingSourceId === this.playingSourceId && list.length > 0) {
      const pos = PlayEpisodeHelper.displayPositionOf(this.episodeIndex, list.length, this.isReversed);
      this.setGroup(this.viewingSourceId, Math.floor(pos / PlayEpisodeHelper.GROUP_SIZE), false);
    } else {
      this.setGroup(this.viewingSourceId, this.groupOf(this.viewingSourceId), false);
    }
  }

  private refreshVisibleCache(): void {
    const list = this.episodeList();
    const total = list.length;
    if (total === 0) {
      this.cachedVisibleEps = [];
      this.cachedIsWide = false;
      return;
    }
    const rawStart = this.needsGrouping() ? this.groupOf(this.viewingSourceId) * PlayEpisodeHelper.GROUP_SIZE : 0;
    const start = Math.min(Math.max(0, rawStart), total);
    const end = this.needsGrouping() ? Math.min(start + PlayEpisodeHelper.GROUP_SIZE, total) : total;
    const result: EpisodeEntry[] = [];
    const infos: MovieUrlInfo[] = [];
    for (let pos = start; pos < end; pos++) {
      const origIndex = this.isReversed ? (total - 1 - pos) : pos;
      const info = list[origIndex];
      result.push({ info: info, origIndex: origIndex });
      infos.push(info);
    }
    this.cachedVisibleEps = result;
    this.cachedIsWide = PlayEpisodeHelper.usesWideTiles(infos);
  }

  private epCols(): number {
    const isWide = this.cachedIsWide;
    if (this.isSplit) {
      return isWide ? 2 : 3;
    }
    if (this.widthBp === 'lg' || this.widthBp === 'xl') {
      return isWide ? 4 : 6;
    }
    if (this.widthBp === 'md') {
      return isWide ? 3 : 5;
    }
    return isWide ? 2 : 4;
  }

  private toggleReverse(): void {
    const nextReversed = !this.isReversed;
    this.isReversed = nextReversed;
    const total = this.episodeList().length;
    if (this.viewingSourceId === this.playingSourceId && total > 0) {
      const pos = PlayEpisodeHelper.displayPositionOf(this.episodeIndex, total, nextReversed);
      this.setGroup(this.viewingSourceId, Math.floor(pos / PlayEpisodeHelper.GROUP_SIZE), false);
    } else {
      this.setGroup(this.viewingSourceId, 0, false);
    }
    this.refreshVisibleCache();
    if (this.onReversedChange) {
      this.onReversedChange(nextReversed);
    }
    Promise.resolve().then(() => {
      this.syncGroupBar(true);
      this.scrollToFocusedEpisode(true);
    });
  }

  private switchSource(sourceId: string): void {
    if (sourceId === this.viewingSourceId) {
      return;
    }
    this.viewingSourceId = sourceId;
    this.syncGroupFromPlayingEpisode();
    this.refreshVisibleCache();
    if (this.onViewSource) {
      this.onViewSource(sourceId);
    }
    Promise.resolve().then(() => {
      this.syncSourceBar(true);
      this.syncGroupBar(true);
      this.scrollToFocusedEpisode(true);
    });
  }

  private syncSourceBar(smooth: boolean): void {
    if (this.sources.length <= 1) {
      return;
    }
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === this.viewingSourceId) {
        try {
          this.sourceScroller.scrollToIndex(i, smooth, ScrollAlign.CENTER);
        } catch (_e) {}
        break;
      }
    }
  }

  private syncGroupBar(smooth: boolean): void {
    if (!this.needsGrouping()) {
      return;
    }
    try {
      this.groupScroller.scrollToIndex(this.groupOf(this.viewingSourceId), smooth, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  private scrollToFocusedEpisode(smooth: boolean): void {
    const list = this.episodeList();
    if (list.length === 0) {
      return;
    }
    const g = this.groupOf(this.viewingSourceId);
    const start = g * PlayEpisodeHelper.GROUP_SIZE;
    const end = start + PlayEpisodeHelper.GROUP_SIZE;
    const displayPos = PlayEpisodeHelper.displayPositionOf(this.episodeIndex, list.length, this.isReversed);
    const inGroup = this.viewingSourceId === this.playingSourceId &&
      this.episodeIndex >= 0 &&
      this.episodeIndex < list.length &&
      displayPos >= start &&
      displayPos < end;

    if (!inGroup) {
      try {
        this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
      } catch (_e) {}
      return;
    }

    const cols = this.epCols();
    const localIndex = displayPos - start;
    const targetRow = Math.floor(localIndex / cols);
    const maxRow = Math.max(0, Math.ceil(this.cachedVisibleEps.length / cols) - 1);
    const safeRow = Math.min(targetRow, maxRow);
    try {
      this.listScroller.scrollToIndex(safeRow, smooth, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  private groupIndexesOf(): number[] {
    return Array.from({ length: this.groupCount() }, (_v: Object, i: number) => i);
  }

  private colIds(cols: number): number[] {
    return Array.from({ length: cols }, (_v: Object, i: number) => i);
  }

  private epRowIds(cols: number): number[] {
    const total = Math.ceil(this.cachedVisibleEps.length / cols);
    return Array.from({ length: total }, (_v: Object, i: number) => i);
  }

  private isEpisodeOn(origIndex: number): boolean {
    return this.viewingSourceId === this.playingSourceId && this.episodeIndex === origIndex;
  }

  @Builder
  groupChip(index: number, total: number) {
    Text(PlayEpisodeHelper.groupLabelOf(index, total, this.isReversed))
      .fontSize(12)
      .fontWeight(this.groupOf(this.viewingSourceId) === index ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.groupOf(this.viewingSourceId) === index ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
      .height(28)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.groupOf(this.viewingSourceId) === index ? AppTheme.ACCENT : AppTheme.BG_CHIP)
      .borderRadius(AppTheme.RADIUS_PILL)
      .onClick(() => {
        this.setGroup(this.viewingSourceId, index, true);
        this.syncGroupBar(true);
      })
  }

  @Builder
  episodeTile(ep: MovieUrlInfo, origIndex: number, isWide: boolean) {
    Text(ep.episode)
      .fontSize(12.5)
      .fontWeight(this.isEpisodeOn(origIndex) ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.isEpisodeOn(origIndex) ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
      .width('100%')
      .constraintSize({ minHeight: isWide ? SHEET_WIDE_TILE_MIN_H : SHEET_TILE_MIN_H })
      .padding({ left: 6, right: 6, top: 6, bottom: 6 })
      .textAlign(TextAlign.Center)
      .maxLines(isWide ? 2 : 1)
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
        if (this.controller) {
          this.controller.close();
        }
        this.onSelectEpisode(this.viewingSourceId, origIndex);
      })
  }

  @Builder
  epCell(index: number, isWide: boolean) {
    if (index < this.cachedVisibleEps.length) {
      Column() {
        this.episodeTile(this.cachedVisibleEps[index].info, this.cachedVisibleEps[index].origIndex, isWide)
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
    } else {
      Column().layoutWeight(1).constraintSize({ minWidth: 0 })
    }
  }

  @Builder
  epRow(row: number, cols: number, isWide: boolean, group: number) {
    Row({ space: 8 }) {
      ForEach(this.colIds(cols), (col: number) => {
        this.epCell(row * cols + col, isWide)
      }, (col: number) => `sheet_col_${this.viewingSourceId}_${group}_${this.isReversed}_${cols}_${row}_${col}`)
    }
    .width('100%')
    .height(isWide ? SHEET_WIDE_ROW_H : SHEET_ROW_H)
    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  }

  build() {
    Column() {
      // 1. 顶部标题栏：左侧全部选集 + 状态副文案；右侧正逆序切换 + 关闭
      Row() {
        Row() {
          Text('全部选集')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .maxLines(1)
            .flexShrink(0)

          if (PlayEpisodeHelper.statusLabel(this.remarks, this.episodeList().length) !== '') {
            Text(PlayEpisodeHelper.statusLabel(this.remarks, this.episodeList().length))
              .fontSize(12)
              .fontColor(AppTheme.TEXT_MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
              .margin({ left: 6 })
          }
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        if (this.episodeList().length > 1) {
          Row({ space: 3 }) {
            AppIcon({
              src: this.isReversed ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'),
              iconSize: 12,
              color: this.isReversed ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY
            })
            Text(this.isReversed ? '逆序' : '正序')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isReversed ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .margin({ left: 6, right: 6 })
          .flexShrink(0)
          .backgroundColor(this.isReversed ? AppTheme.ACCENT_SOFT : AppTheme.BG_CHIP)
          .borderRadius(AppTheme.RADIUS_PILL)
          .onClick(() => {
            this.toggleReverse();
          })
        }

        Row() {
          AppIcon({
            src: $r('sys.symbol.xmark'),
            iconSize: 14,
            color: AppTheme.TEXT_SECONDARY
          })
        }
        .width(30)
        .height(30)
        .flexShrink(0)
        .justifyContent(FlexAlign.Center)
        .borderRadius(15)
        .backgroundColor('rgba(255, 255, 255, 0.08)')
        .onClick(() => {
          if (this.controller) {
            this.controller.close();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 12, top: 12, bottom: 8 })

      // 2. 抽屉内播放源切换（多源时支持直接换源）
      if (this.sources.length > 1) {
        Column() {
          PlaySourceStrip({
            sources: this.sources,
            viewingSourceId: this.viewingSourceId,
            horizontalPadding: 14,
            sourceScroller: this.sourceScroller,
            onViewSource: (id: string) => {
              this.switchSource(id);
            }
          })
        }
        .margin({ bottom: 8 })
      }

      // 3. 大选集分段分组胶囊 (>100集时显示)
      if (this.needsGrouping()) {
        List({ space: 8, scroller: this.groupScroller }) {
          ForEach(this.groupIndexesOf(), (index: number) => {
            ListItem() {
              this.groupChip(index, this.episodeList().length)
            }
          }, (index: number) => `sheet_group_${this.viewingSourceId}_${this.isReversed}_${index}`)
        }
        .listDirection(Axis.Horizontal)
        .alignListItem(ListItemAlign.Center)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(28)
        .contentStartOffset(14)
        .contentEndOffset(14)
        .margin({ bottom: 8 })
      }

      Row()
        .width('100%')
        .height(1)
        .backgroundColor(AppTheme.BORDER_SOLID)

      // 4. 高密度选集网格区
      if (this.cachedVisibleEps.length === 0) {
        Column() {
          Text('暂无数据')
            .fontSize(13)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ scroller: this.listScroller }) {
          ForEach(this.epRowIds(this.epCols()), (row: number) => {
            ListItem() {
              this.epRow(row, this.epCols(), this.cachedIsWide, this.groupOf(this.viewingSourceId))
            }
          }, (row: number) => `sheet_row_${this.viewingSourceId}_${this.groupOf(this.viewingSourceId)}_${this.isReversed}_${this.epCols()}_${row}`)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .padding({ top: 4, bottom: Math.max(16, this.bottomInset + 8) })
        .onAppear(() => {
          this.syncSourceBar(false);
          this.syncGroupBar(false);
          this.scrollToFocusedEpisode(false);
        })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.useWideLayout() ? 540 : 1000 })
    .height(this.sheetHeight())
    .backgroundColor(AppTheme.BG_ELEVATED)
    .borderRadius({ topLeft: 16, topRight: 16 })
  }
}
