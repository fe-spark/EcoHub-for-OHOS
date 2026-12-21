import { FilmApi } from '../api/FilmApi';
import { HttpClient } from '../common/network/HttpClient';
import { CategoryItem, DailyUpdateCategory } from '../types/FilmModels';
import { AppTheme } from '../common/constants/AppTheme';
import { Breakpoint } from '../common/utils/Breakpoint';
import { NavUtil } from '../common/utils/NavUtil';
import { AppIcon } from '../components/common/AppIcon';
import { LoadingView } from '../components/common/LoadingView';
import { EmptyState } from '../components/common/EmptyState';
import { CategoryFilterPane } from '../components/film/CategoryFilterPane';
import { SourceGuard } from '../services/SourceGuard';
import { FavoriteManager } from '../services/FavoriteManager';

interface LibraryTabChip {
  pid: number;
  name: string;
}

@Component
export struct LibraryTab {
  onOpenSearch?: () => void;
  @Prop targetPid: number = 0;
  @Prop targetCategory: string = '';
  @Prop @Watch('onTargetChange') targetToken: number = 0;
  @Prop isActive: boolean = true;
  @Prop bottomClearance: number = 0;

  @State private tabs: LibraryTabChip[] = [];
  @State private selectedPid: number = 0;
  @State private selectedCategory: string = '';
  @State private filterTotal: number = 0;
  @State private loading: boolean = true;
  @State private errorText: string = '';
  @State private ready: boolean = false;
  @State private reloadToken: number = 0;
  @State private queryToken: number = 0;
  @State private fetchLock: boolean = false;
  @State private tabsCollapsed: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  private chipsScroller: Scroller = new Scroller();
  private reconnectCb: () => void = () => {};
  private destroyed: boolean = false;
  private focusTimer: number = -1;

  aboutToAppear(): void {
    this.destroyed = false;
    FavoriteManager.preload();
    this.applyTarget();
    this.reconnectCb = () => {
      FavoriteManager.preload();
      this.loadCategories();
    };
    SourceGuard.onReconnect(this.reconnectCb);
    this.loadCategories();
  }

  aboutToDisappear(): void {
    this.destroyed = true;
    if (this.focusTimer !== -1) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private onTargetChange(): void {
    this.applyTarget();
  }

  private applyTarget(): void {
    if (this.targetToken <= 0 || this.targetPid <= 0) {
      return;
    }
    this.selectedPid = this.targetPid;
    this.selectedCategory = this.targetCategory;
    this.queryToken = this.queryToken + 1;
    this.tabsCollapsed = false;
    this.scheduleFocusChip(true);
  }

  private isWide(): boolean {
    return Breakpoint.isWide(this.widthBp);
  }

  private focusSelectedChip(smooth: boolean = true): void {
    const idx = this.tabs.findIndex((t: LibraryTabChip) => t.pid === this.selectedPid);
    if (idx < 0) {
      return;
    }
    try {
      this.chipsScroller.scrollToIndex(idx, smooth, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  private scheduleFocusChip(smooth: boolean = true): void {
    if (this.focusTimer !== -1) {
      clearTimeout(this.focusTimer);
    }
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      if (!this.destroyed) {
        this.focusSelectedChip(smooth);
      }
    }, 32);
  }

  private resolveCategories(navCats: CategoryItem[], dailyCats: DailyUpdateCategory[]): LibraryTabChip[] {
    const out: LibraryTabChip[] = [];
    const seen = new Set<number>();
    for (let i = 0; i < navCats.length; i++) {
      const item = navCats[i];
      if (item.id > 0 && item.show !== false && !seen.has(item.id)) {
        seen.add(item.id);
        out.push({ pid: item.id, name: item.name });
      }
    }
    if (out.length === 0) {
      for (let i = 0; i < dailyCats.length; i++) {
        const c = dailyCats[i];
        if (c.pid > 0 && !seen.has(c.pid)) {
          seen.add(c.pid);
          out.push({ pid: c.pid, name: c.name });
        }
      }
    }
    return out;
  }

  private async loadCategories(): Promise<void> {
    if (this.fetchLock) {
      return;
    }
    this.fetchLock = true;
    if (!this.ready) {
      this.loading = true;
      this.errorText = '';
    }
    try {
      let navCats = await FilmApi.getNavCategory().catch(() => ([] as CategoryItem[]));
      let dailyCats: DailyUpdateCategory[] = [];
      if (navCats.length === 0) {
        const dailyRes = await FilmApi.getDailyUpdates(0, 1, 1);
        dailyCats = dailyRes.categories;
      }
      const nextTabs = this.resolveCategories(navCats, dailyCats);
      this.tabs = nextTabs;
      if (nextTabs.length > 0 && !nextTabs.some((t: LibraryTabChip) => t.pid === this.selectedPid)) {
        this.selectedPid = nextTabs[0].pid;
        this.selectedCategory = '';
      }
      this.reloadToken = this.reloadToken + 1;
      this.ready = true;
      this.errorText = '';
      this.scheduleFocusChip(false);
    } catch (err) {
      if (!this.ready) {
        this.errorText = err instanceof Error ? err.message : '片库加载失败';
      }
    } finally {
      this.fetchLock = false;
      this.loading = false;
    }
  }

  private selectChip(pid: number): void {
    if (this.selectedPid === pid && !this.selectedCategory) {
      return;
    }
    this.selectedPid = pid;
    this.selectedCategory = '';
    this.queryToken = this.queryToken + 1;
    this.filterTotal = 0;
    this.tabsCollapsed = false;
    this.scheduleFocusChip(true);
    if (pid > 0) {
      HttpClient.getInstance().trackView('classify', `${pid}`, 'LibraryTab');
    }
  }

  @Builder
  tabChip(item: LibraryTabChip) {
    Text(item.name)
      .fontSize(this.isWide() ? 13.5 : 13)
      .fontWeight(this.selectedPid === item.pid ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.selectedPid === item.pid ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
      .height(this.isWide() ? 34 : 31)
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.selectedPid === item.pid ? AppTheme.ACCENT : 'rgba(255, 255, 255, 0.06)')
      .borderRadius(AppTheme.RADIUS_PILL)
      .border({
        width: 0.6,
        color: this.selectedPid === item.pid ? AppTheme.ACCENT : 'rgba(255, 255, 255, 0.09)'
      })
      .onClick(() => {
        this.selectChip(item.pid);
      })
  }

  @Builder
  headerView() {
    Column() {
      Row() {
        Row({ space: 6 }) {
          AppIcon({ src: $r('sys.symbol.play_square_stack_fill'), iconSize: 20, color: AppTheme.ACCENT })
          Text('片库')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.TEXT_PRIMARY)

          if (this.ready && this.selectedPid > 0 && this.filterTotal > 0) {
            Text(`· 共 ${this.filterTotal} 部`)
              .fontSize(12)
              .fontColor(AppTheme.TEXT_MUTED)
              .margin({ left: 4 })
          }
        }
        .layoutWeight(1)
        .onClick(() => {
          if (this.tabsCollapsed) {
            this.tabsCollapsed = false;
          }
        })

        Row() {
          AppIcon({ src: $r('sys.symbol.magnifyingglass'), iconSize: 19, color: 'rgba(255, 255, 255, 0.85)' })
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.End)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (this.onOpenSearch) {
            this.onOpenSearch();
          } else {
            NavUtil.openSearch();
          }
        })
      }
      .width('100%')
      .height(44)
      .alignItems(VerticalAlign.Center)
      .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })

      if (this.tabs.length > 0) {
        Column() {
          List({ space: this.isWide() ? 8 : AppTheme.SPACE_SM, scroller: this.chipsScroller }) {
            ForEach(this.tabs, (item: LibraryTabChip) => {
              ListItem() {
                this.tabChip(item)
              }
            }, (item: LibraryTabChip) => `lib_chip_${item.pid}`)
          }
          .listDirection(Axis.Horizontal)
          .width('100%')
          .height(this.isWide() ? 40 : 36)
          .contentStartOffset(AppTheme.SPACE_LG + this.leftInset)
          .contentEndOffset(AppTheme.SPACE_LG + this.rightInset)
          .scrollBar(BarState.Off)
          .alignListItem(ListItemAlign.Center)
          .margin({ top: 2, bottom: 4 })
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onAppear(() => {
            this.focusSelectedChip(false);
          })
        }
        .width('100%')
        .height(this.tabsCollapsed ? 0 : (this.isWide() ? 46 : 42))
        .opacity(this.tabsCollapsed ? 0 : 1)
        .clip(true)
        .animation({ duration: 200, curve: Curve.EaseOut })
      }
    }
    .width('100%')
    .padding({ top: this.topInset, bottom: 6 })
    .backgroundColor(AppTheme.BG)
    .border({ width: { bottom: 1 }, color: AppTheme.BORDER_SOLID })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .animation({ duration: 200, curve: Curve.EaseOut })
  }

  build() {
    Column() {
      this.headerView()

      if (this.loading && !this.ready) {
        LoadingView({ label: '正在加载片库', fullHeight: true })
          .width('100%')
          .layoutWeight(1)
          .padding({ left: this.leftInset, right: this.rightInset })
      } else if (!this.ready && this.errorText) {
        Column() {
          EmptyState({
            title: '加载失败',
            subtitle: this.errorText,
            icon: $r('sys.symbol.info_circle'),
            actionText: '重试',
            onAction: () => {
              this.loadCategories();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.tabs.length === 0 || this.selectedPid <= 0) {
        Column() {
          EmptyState({
            title: '暂无片库分类',
            subtitle: '当前软件源尚未配置片库分类',
            icon: $r('sys.symbol.film'),
            actionText: '刷新',
            onAction: () => {
              this.loadCategories();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        CategoryFilterPane({
          pid: `${this.selectedPid}`,
          initialCategory: this.selectedCategory,
          queryToken: this.queryToken,
          reloadToken: this.reloadToken,
          isActive: this.isActive,
          topHeaderHeight: 0,
          embedded: true,
          bottomClearance: this.bottomClearance,
          onReset: () => {
            this.selectedCategory = '';
            this.tabsCollapsed = false;
          },
          onTabsCollapseChange: (collapsed: boolean) => {
            this.tabsCollapsed = collapsed;
          },
          onTotalChange: (total: number) => {
            this.filterTotal = total;
          }
        })
          .width('100%')
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
