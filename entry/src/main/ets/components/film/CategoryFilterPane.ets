import { FilmApi } from '../../api/FilmApi';
import { FilterResult, FilterSearchMeta, MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { HttpClient } from '../../common/network/HttpClient';
import { FilterParams } from '../../common/utils/FilterParams';
import { FilterQueryHelper } from '../../common/utils/FilterQueryHelper';
import { RefreshHint } from '../../common/utils/RefreshHint';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { LoadingView } from '../common/LoadingView';
import { EmptyState } from '../common/EmptyState';
import { ScrollFab } from '../common/ScrollFab';
import { FloatingRefreshIndicator } from '../common/FloatingRefreshIndicator';
import { FilterBarPanel } from './FilterTagRow';
import { FilterErrorStateView, FilterFilmRow, FilterNavHeader } from './FilterNavHeader';
import { SourceGuard } from '../../services/SourceGuard';
import { FavoriteManager } from '../../services/FavoriteManager';

@Component
export struct CategoryFilterPane {
  @Prop @Watch('onQueryPropChange') pid: string = '';
  @Prop @Watch('onQueryPropChange') initialCategory: string = '';
  @Prop @Watch('onQueryPropChange') initialSort: string = '';
  @Prop @Watch('onQueryPropChange') queryToken: number = 0;
  @Prop @Watch('onReloadPropChange') reloadToken: number = 0;
  @Prop @Watch('onResetPropChange') resetToken: number = 0;
  @Prop topHeaderHeight: number = 0;
  @Prop embedded: boolean = false;
  @Prop bottomClearance: number = 0;
  @Prop @Watch('onActiveChange') isActive: boolean = true;
  onTotalChange?: (total: number) => void;
  onBack?: () => void;
  onReset?: () => void;
  onTabsCollapseChange?: (collapsed: boolean) => void;

  @State private titleName: string = '片库';
  @State private films: MovieBasicInfo[] = [];
  @State private total: number = 0;
  @State private current: number = 1;
  @State private pageCount: number = 1;
  @State private loading: boolean = true;
  @State private listLoading: boolean = false;
  @State private loadingMore: boolean = false;
  @State private refreshing: boolean = false;
  @State private pullDistance: number = 0;
  @State private isPulling: boolean = false;
  private touchStartY: number = 0;
  private touchStartX: number = 0;
  @State private errorText: string = '';
  @State private filterResult: FilterResult | null = null;
  @State private selectedKeys: string[] = [];
  @State private selectedValues: string[] = [];
  @State private fetchLock: boolean = false;
  @State private listHeight: number = 0;
  private scrollY: number = 0;
  @State private showTopFab: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('SAFE_INSET_BOTTOM') private bottomInset: number = 16;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  private reconnectCb: () => void = () => {};
  private scroller: Scroller = new Scroller();
  private lastAppliedQueryKey: string = '';
  private querySyncScheduled: boolean = false;
  private destroyed: boolean = false;
  private loadSeq: number = 0;
  private lastCollapseScrollY: number = 0;
  private tabsCollapsed: boolean = false;
  private lastCollapseAt: number = 0;
  private activeSyncTimer: number = -1;
  private refreshResetTimer: number = -1;

  private gridCols(): number { return Breakpoint.gridCols(this.widthBp, this.windowWidth); }

  aboutToAppear(): void {
    FavoriteManager.preload();
    this.syncInitialParamsAndLoad(false);
    this.reconnectCb = () => { FavoriteManager.preload(); this.loadData(true, false); };
    SourceGuard.onReconnect(this.reconnectCb);
  }

  aboutToDisappear(): void {
    this.destroyed = true;
    if (this.activeSyncTimer !== -1) {
      clearTimeout(this.activeSyncTimer);
      this.activeSyncTimer = -1;
    }
    if (this.refreshResetTimer !== -1) {
      clearTimeout(this.refreshResetTimer);
      this.refreshResetTimer = -1;
    }
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private onActiveChange(): void {
    if (!this.isActive || this.destroyed) { return; }
    this.syncScrollFromScroller(true);
    if (this.activeSyncTimer !== -1) { clearTimeout(this.activeSyncTimer); }
    this.activeSyncTimer = setTimeout(() => {
      this.activeSyncTimer = -1;
      this.syncScrollFromScroller(true);
    }, 32);
  }

  // ArkTS 多 @Prop 变更会按声明顺序逐一触发 @Watch，微任务合并后再同步，避免新 pid 配旧 initialCategory 误发请求。
  private onQueryPropChange(): void {
    if (this.querySyncScheduled) {
      return;
    }
    this.querySyncScheduled = true;
    Promise.resolve().then(() => {
      this.querySyncScheduled = false;
      if (this.destroyed) {
        return;
      }
      const key = `${this.pid}::${this.initialCategory}::${this.initialSort}::${this.queryToken}`;
      if (key !== this.lastAppliedQueryKey) {
        this.syncInitialParamsAndLoad(true);
      }
    });
  }

  private onReloadPropChange(): void { this.loadData(true, false); }

  private onResetPropChange(): void {
    if (this.resetToken <= 0) {
      return;
    }
    this.handleResetFilters(false);
  }

  private handleResetFilters(notify: boolean = true): void {
    this.lastAppliedQueryKey = `${this.pid}::::${this.queryToken}`;
    this.selectedKeys = [];
    this.selectedValues = [];
    this.setTabsCollapsed(false, true);
    this.scrollToTop();
    this.loadData(true, false);
    if (notify && this.onReset) {
      this.onReset();
    }
  }

  private setTabsCollapsed(collapsed: boolean, force: boolean = false): void {
    const now = Date.now();
    if (this.tabsCollapsed === collapsed) {
      if (force && this.onTabsCollapseChange) { this.onTabsCollapseChange(collapsed); }
      return;
    }
    if (!force && now - this.lastCollapseAt < 260) {
      return;
    }
    this.tabsCollapsed = collapsed;
    this.lastCollapseAt = now;
    if (this.onTabsCollapseChange) {
      this.onTabsCollapseChange(collapsed);
    }
  }

  private searchMeta(): FilterSearchMeta | null { return this.filterResult ? this.filterResult.search : null; }

  private syncTabsCollapse(y: number, forceSync: boolean = false): void {
    if (!this.embedded) {
      return;
    }
    const delta = y - this.lastCollapseScrollY;
    this.lastCollapseScrollY = y;
    const threshold = FilterQueryHelper.filterBarHeight(this.searchMeta());
    const now = Date.now();
    const next = FilterQueryHelper.nextTabsCollapsed(y, delta, this.tabsCollapsed, now - this.lastCollapseAt, threshold);
    this.setTabsCollapsed(next, forceSync || y <= (threshold > 0 ? threshold : 24));
  }

  private syncScrollState(y: number, forceTabsSync: boolean = false): void {
    const safeY = Math.max(0, y);
    this.scrollY = safeY;
    this.syncTopFab(safeY);
    this.syncTabsCollapse(safeY, forceTabsSync);
  }

  private syncScrollFromScroller(forceTabsSync: boolean = false): void {
    if (this.destroyed || this.loading) { return; }
    try {
      const offset = this.scroller.currentOffset();
      if (offset !== undefined && offset !== null) {
        this.syncScrollState(offset.yOffset, forceTabsSync);
      }
    } catch (_e) {}
  }

  private syncInitialParamsAndLoad(resetMeta: boolean): void {
    this.lastAppliedQueryKey = `${this.pid}::${this.initialCategory}::${this.initialSort}::${this.queryToken}`;
    this.selectedKeys = [];
    this.selectedValues = [];
    if (this.initialCategory) {
      this.setSelected('Category', this.initialCategory);
    }
    if (this.initialSort) {
      this.setSelected('Sort', this.initialSort);
    }
    if (resetMeta) {
      this.resetPullState();
      this.filterResult = null;
      this.films = [];
      this.total = 0;
      this.scrollY = 0;
      this.showTopFab = false;
      this.lastCollapseScrollY = 0;
      this.setTabsCollapsed(false, true);
      if (this.onTotalChange) {
        this.onTotalChange(0);
      }
    }
    if (this.pid) {
      HttpClient.getInstance().trackView('classify', this.pid, this.embedded ? 'LibraryTab' : 'FilterPage', '', this.initialCategory || '');
    }
    this.loadData(true, false);
  }

  private setSelected(key: string, value: string): void {
    const next = FilterQueryHelper.updateSelected(this.selectedKeys, this.selectedValues, key, value);
    this.selectedKeys = next.keys;
    this.selectedValues = next.values;
  }

  private pick(key: string, value: string): void {
    if (FilterQueryHelper.isChipOn(this.selectedKeys, this.selectedValues, key, value)) {
      return;
    }
    this.setSelected(key, value);
    if (key === 'Category' && value) {
      HttpClient.getInstance().trackView('classify', this.pid, this.embedded ? 'LibraryTab' : 'FilterPage', '', value);
    }
    this.loadData(true, false);
    this.scrollToTop();
  }

  private applyResult(result: FilterResult, reset: boolean): void {
    this.filterResult = result;
    this.titleName = result.titleName || '片库';
    this.total = result.page.total;
    if (this.onTotalChange) {
      this.onTotalChange(this.total);
    }
    this.current = result.page.current;
    this.pageCount = result.page.pageCount;
    this.films = reset ? result.list : this.films.concat(result.list);
    if (reset) {
      const merged = FilterParams.applyEcho(this.selectedKeys, this.selectedValues, result.paramKeys, result.params);
      this.selectedKeys = merged.keys;
      this.selectedValues = merged.values;
    }
  }

  private resetPullState(): void {
    if (this.refreshResetTimer !== -1) {
      clearTimeout(this.refreshResetTimer);
      this.refreshResetTimer = -1;
    }
    this.isPulling = false;
    this.refreshing = false;
    this.pullDistance = 0;
  }

  private async loadData(reset: boolean, fromPull: boolean = false): Promise<void> {
    if (!this.pid) {
      this.errorText = '缺少分类信息';
      this.loading = false; this.listLoading = false; this.resetPullState();
      return;
    }
    const page = reset ? 1 : this.current + 1;
    if ((!reset && (this.loadingMore || page > this.pageCount || this.fetchLock)) || (fromPull && this.fetchLock)) { return; }
    const seq = ++this.loadSeq;
    this.fetchLock = true;
    if (reset) {
      if (fromPull) {
        this.listLoading = false;
      } else {
        this.resetPullState();
        if (FilterQueryHelper.filterKeys(this.searchMeta()).length === 0) {
          this.films = []; this.loading = true; this.listLoading = false; this.errorText = '';
        } else {
          this.listLoading = true; this.loading = false; this.errorText = '';
        }
      }
    } else {
      this.loadingMore = true;
    }
    let ok = false;
    const minDelay = fromPull ? new Promise<void>((resolve) => setTimeout(resolve, 450)) : Promise.resolve();
    try {
      const result = await FilmApi.getFilter(FilterQueryHelper.buildQuery(this.pid, page, this.selectedKeys, this.selectedValues));
      if (fromPull) { await minDelay; }
      if (seq !== this.loadSeq || this.destroyed) { return; }
      this.applyResult(result, reset);
      this.errorText = this.titleName ? '' : '当前分类已失效';
      ok = !this.errorText;
    } catch (err) {
      if (seq !== this.loadSeq || this.destroyed) { return; }
      if (reset) { this.errorText = err instanceof Error ? err.message : `${err}`; }
    } finally {
      if (seq === this.loadSeq && !this.destroyed) {
        this.fetchLock = false; this.loading = false; this.listLoading = false; this.loadingMore = false;
        if (this.refreshResetTimer !== -1) {
          clearTimeout(this.refreshResetTimer);
          this.refreshResetTimer = -1;
        }
        if (this.pullDistance > 0 || this.refreshing) {
          this.getUIContext()?.animateTo({ duration: 240, curve: Curve.EaseIn }, () => { this.pullDistance = 0; });
          this.refreshResetTimer = setTimeout(() => {
            this.refreshResetTimer = -1;
            if (!this.destroyed) { this.refreshing = false; }
          }, 240);
        }
        if (reset) { Promise.resolve().then(() => { this.syncScrollFromScroller(true); }); }
        if (fromPull && ok) { RefreshHint.succeed(); }
      }
    }
  }

  private rowIds(): number[] { return Breakpoint.rowIds(this.films.length, this.gridCols()); }

  private scrollToTop(): void {
    this.scrollY = 0; this.showTopFab = false; this.lastCollapseScrollY = 0; this.setTabsCollapsed(false, true);
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: true });
  }

  private syncTopFab(y: number): void {
    const show = this.listHeight > 0 && y > this.listHeight;
    if (show !== this.showTopFab) { this.showTopFab = show; }
  }

  private handleTouch(event: TouchEvent): void {
    if (this.refreshing || this.fetchLock || this.loading || this.listLoading || this.errorText) { return; }
    if (event.type === TouchType.Down) {
      this.touchStartY = event.touches[0].y; this.touchStartX = event.touches[0].x; this.isPulling = false;
    } else if (event.type === TouchType.Move) {
      const currentY = event.touches[0].y; const currentX = event.touches[0].x;
      if (this.scrollY > 0) {
        this.touchStartY = currentY; this.touchStartX = currentX;
        if (this.isPulling) { this.isPulling = false; this.pullDistance = 0; }
        return;
      }
      const deltaY = currentY - this.touchStartY;
      if (this.scrollY <= 0 && deltaY > 0 && deltaY > Math.abs(currentX - this.touchStartX)) {
        this.isPulling = true; this.pullDistance = Math.min(68, deltaY * 0.42);
      } else if (this.isPulling && deltaY <= 0) {
        this.isPulling = false; this.pullDistance = 0;
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (!this.isPulling) { return; }
      this.isPulling = false;
      if (this.pullDistance >= 46 && !this.fetchLock) {
        this.refreshing = true;
        this.getUIContext()?.animateTo({ duration: 200, curve: Curve.EaseOut }, () => { this.pullDistance = 46; });
        this.loadData(true, true);
      } else {
        this.getUIContext()?.animateTo({ duration: 220, curve: Curve.EaseOut }, () => { this.pullDistance = 0; });
      }
    }
  }

  private rowFilms(row: number): MovieBasicInfo[] {
    const cols = this.gridCols();
    return this.films.slice(row * cols, (row + 1) * cols);
  }

  @Builder
  navHeader() {
    if (!this.embedded || FilterQueryHelper.selectedTags(this.searchMeta(), this.selectedKeys, this.selectedValues).length > 0) {
      FilterNavHeader({
        total: this.total,
        tags: FilterQueryHelper.selectedTags(this.searchMeta(), this.selectedKeys, this.selectedValues),
        topInset: 0,
        showBack: !this.embedded,
        showTotal: !this.embedded,
        showReset: this.embedded,
        onBack: () => {
          if (this.onBack) {
            this.onBack();
          }
        },
        onReset: () => {
          this.handleResetFilters(true);
        }
      }).zIndex(1)
    }
  }

  @Builder
  filterBodyItems() {
    if (this.listLoading) {
      ListItem() { LoadingView({ label: '列表加载中' }) }
    } else if (this.errorText) {
      ListItem() {
        FilterErrorStateView({
          errorText: this.errorText,
          onSwitchSource: () => {
            try { this.getUIContext().getRouter().pushUrl({ url: 'pages/ServerConfigPage' }); } catch (_e) {}
          },
          onRetry: () => {
            this.loadData(true, false);
          }
        })
      }
    } else if (this.films.length === 0) {
      ListItem() { EmptyState({ title: '没有符合条件的影片', icon: $r('sys.symbol.film') }) }
    } else {
      ForEach(this.rowIds(), (row: number) => {
        ListItem() {
          FilterFilmRow({
            rowFilms: this.rowFilms(row),
            cols: this.gridCols(),
            rowIndex: row,
            leftInset: this.leftInset,
            rightInset: this.rightInset
          })
        }
      }, (row: number) => `film_row_${this.pid}_${this.gridCols()}_${row}_${this.films[row * this.gridCols()].id}`)
    }
    ListItem() {
      Text(this.loadingMore ? '加载中...' : (this.current >= this.pageCount ? '没有更多了' : ''))
        .fontSize(12).fontColor(AppTheme.TEXT_MUTED).width('100%').height(40).textAlign(TextAlign.Center)
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        if (this.loading) {
          if (this.topHeaderHeight > 0) {
            Blank().height(this.topHeaderHeight)
          } else if (!this.embedded) {
            this.navHeader()
          }
          LoadingView({ label: '加载中', fullHeight: true }).layoutWeight(1)
        } else {
          List({ scroller: this.scroller }) {
            if (this.topHeaderHeight > 0) {
              ListItem() {
                Row().width('100%').height(this.topHeaderHeight)
              }
            }

            if (FilterQueryHelper.filterKeys(this.searchMeta()).length > 0) {
              ListItem() {
                FilterBarPanel({
                  pid: this.pid,
                  search: this.searchMeta(),
                  selectedKeys: this.selectedKeys,
                  selectedValues: this.selectedValues,
                  onPick: (k: string, v: string) => this.pick(k, v)
                })
              }
            }

            if (!this.embedded || FilterQueryHelper.selectedTags(this.searchMeta(), this.selectedKeys, this.selectedValues).length > 0) {
              ListItemGroup({ header: this.navHeader }) {
                this.filterBodyItems()
              }
            } else {
              this.filterBodyItems()
            }
          }
          .sticky(StickyStyle.Header)
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.None)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onAreaChange((_oldValue: Area, newValue: Area) => {
            const h = Number(newValue.height);
            if (h > 0) {
              this.listHeight = h;
              if (this.isActive) { this.syncScrollFromScroller(true); }
            }
          })
          .onVisibleAreaChange([0.0, 1.0], (isVisible: boolean, currentRatio: number) => {
            if (this.isActive && isVisible && currentRatio > 0) { this.syncScrollFromScroller(true); }
          })
          .onDidScroll((_offset: number, _state: ScrollState) => {
            this.syncScrollFromScroller(false);
          })
          .onReachEnd(() => { this.loadData(false); })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)

      if (!this.loading && !this.listLoading) {
        FloatingRefreshIndicator({
          pullDistance: this.pullDistance,
          refreshing: this.refreshing,
          topOffset: this.topHeaderHeight + 16
        })
      }

      if (!this.loading) {
        ScrollFab({
          visible: this.showTopFab,
          src: $r('sys.symbol.arrow_up'),
          bottom: (this.embedded
            ? (this.bottomClearance > 0 ? this.bottomClearance : 16)
            : this.bottomInset + AppTheme.SPACE_LG),
          right: this.rightInset + AppTheme.SPACE_LG,
          onClickFab: () => {
            this.scrollToTop();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
  }
}
