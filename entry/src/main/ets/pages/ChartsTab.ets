import { FilmApi } from '../api/FilmApi';
import { HomeSection, MovieBasicInfo } from '../types/FilmModels';
import { AppTheme } from '../common/constants/AppTheme';
import { Breakpoint } from '../common/utils/Breakpoint';
import { NavUtil } from '../common/utils/NavUtil';
import { RefreshHint } from '../common/utils/RefreshHint';
import { AppIcon } from '../components/common/AppIcon';
import { LoadingView } from '../components/common/LoadingView';
import { EmptyState } from '../components/common/EmptyState';
import { FloatingRefreshIndicator } from '../components/common/FloatingRefreshIndicator';
import { ChartLeaderboard } from '../components/film/ChartLeaderboard';
import { SourceGuard } from '../services/SourceGuard';
import { FavoriteManager } from '../services/FavoriteManager';

interface ChartTabGroup {
  id: string;
  chipLabel: string;
  title: string;
  badgeText: string;
  isHotStyle: boolean;
  pid: number;
  films: MovieBasicInfo[];
}

@Component
export struct ChartsTab {
  onOpenSearch?: () => void;
  onOpenLibrary?: (pid: number) => void;
  @Prop bottomClearance: number = 0;
  @State private sections: HomeSection[] = [];
  @State private loading: boolean = true;
  @State private refreshing: boolean = false;
  @State private errorText: string = '';
  @State private activeChartId: string = '';
  @State private reloadToken: number = 0;
  @State private headerHeight: number = 0;
  @State private pullDistance: number = 0;
  @State private isPulling: boolean = false;
  @State private fetchLock: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  private scroller: Scroller = new Scroller();
  private chipsScroller: Scroller = new Scroller();
  private touchStartY: number = 0;
  private touchStartX: number = 0;
  private reconnectCb: () => void = () => {};

  aboutToAppear(): void {
    FavoriteManager.preload();
    this.reconnectCb = () => {
      FavoriteManager.preload();
      this.loadCharts(false, false);
    };
    SourceGuard.onReconnect(this.reconnectCb);
    this.loadCharts(false, false);
  }

  aboutToDisappear(): void {
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private isWide(): boolean {
    return Breakpoint.isWide(this.widthBp);
  }

  private buildChartGroups(list: HomeSection[]): ChartTabGroup[] {
    const groups: ChartTabGroup[] = [];
    for (let i = 0; i < list.length; i++) {
      const s = list[i];
      const isCat = (s.kind || 'category') === 'category' && s.nav.id > 0;
      if (isCat) {
        if (s.nav.show !== false && s.hot.length > 0) {
          const baseName = (s.title || s.nav.name || '').trim() || `分类${s.nav.id}`;
          groups.push({
            id: `hot_${s.nav.id}`,
            chipLabel: `${baseName}热播`,
            title: `热播${baseName}`,
            badgeText: '站内热播',
            isHotStyle: true,
            pid: s.nav.id,
            films: s.hot
          });
        }
      } else if (s.movies.length > 0) {
        const recTitle = (s.title || s.nav.name || '').trim() || '精选榜单';
        groups.push({
          id: `rec_${s.id || i}`,
          chipLabel: recTitle,
          title: recTitle,
          badgeText: s.syncChartKey ? '豆瓣口碑' : '精选推荐',
          isHotStyle: false,
          pid: 0,
          films: s.movies
        });
      }
    }
    return groups;
  }

  private chartGroups(): ChartTabGroup[] {
    return this.buildChartGroups(this.sections);
  }

  private activeGroup(): ChartTabGroup | undefined {
    const groups = this.chartGroups();
    if (groups.length === 0) {
      return undefined;
    }
    const hit = groups.find((g: ChartTabGroup) => g.id === this.activeChartId);
    return hit || groups[0];
  }

  private async loadCharts(fromPull: boolean, showHint: boolean): Promise<void> {
    if (this.fetchLock) {
      return;
    }
    this.fetchLock = true;
    if (!fromPull && this.sections.length === 0) {
      this.loading = true;
      this.errorText = '';
    }
    let ok = false;
    try {
      const home = await FilmApi.getHome();
      const nextSections = home.content;
      const groups = this.buildChartGroups(nextSections);
      this.sections = nextSections;
      if (groups.length > 0 && !groups.some((g: ChartTabGroup) => g.id === this.activeChartId)) {
        this.activeChartId = groups[0].id;
      }
      this.reloadToken = Date.now();
      this.errorText = '';
      ok = true;
    } catch (err) {
      if (this.sections.length === 0) {
        this.errorText = err instanceof Error ? err.message : `${err}`;
      }
    } finally {
      this.fetchLock = false;
      this.loading = false;
      this.getUIContext()?.animateTo({ duration: 240, curve: Curve.EaseIn }, () => {
        this.pullDistance = 0;
      });
      setTimeout(() => {
        this.refreshing = false;
      }, 240);
      if (showHint && ok) {
        RefreshHint.succeed();
      }
    }
  }

  private getHeaderHeight(): number {
    if (this.headerHeight > 0) {
      return this.headerHeight;
    }
    return 44 + this.topInset + 46;
  }

  private handleTouch(event: TouchEvent): void {
    if (this.refreshing || this.fetchLock || this.loading || this.errorText) {
      return;
    }
    if (event.type === TouchType.Down) {
      this.touchStartY = event.touches[0].y;
      this.touchStartX = event.touches[0].x;
      this.isPulling = false;
    } else if (event.type === TouchType.Move) {
      let scrollY: number = 0;
      try {
        scrollY = this.scroller.currentOffset().yOffset;
      } catch (_e) {
        scrollY = 0;
      }
      const currentY = event.touches[0].y;
      const currentX = event.touches[0].x;
      if (scrollY > 0) {
        this.touchStartY = currentY;
        this.touchStartX = currentX;
        if (this.isPulling) {
          this.isPulling = false;
          this.pullDistance = 0;
        }
        return;
      }
      const deltaY = currentY - this.touchStartY;
      const deltaX = Math.abs(currentX - this.touchStartX);
      if (scrollY <= 0 && deltaY > 0 && deltaY > deltaX) {
        this.isPulling = true;
        this.pullDistance = Math.min(68, deltaY * 0.42);
      } else if (this.isPulling && deltaY <= 0) {
        this.isPulling = false;
        this.pullDistance = 0;
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.isPulling) {
        this.isPulling = false;
        if (this.pullDistance >= 46 && !this.fetchLock) {
          this.refreshing = true;
          this.getUIContext()?.animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
            this.pullDistance = 46;
          });
          this.loadCharts(true, true);
        } else {
          this.getUIContext()?.animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
            this.pullDistance = 0;
          });
        }
      }
    }
  }

  private selectChart(group: ChartTabGroup, index: number): void {
    this.activeChartId = group.id;
    try {
      this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: true });
      this.chipsScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  @Builder
  chartChip(group: ChartTabGroup, index: number) {
    Text(group.chipLabel)
      .fontSize(this.isWide() ? 13.5 : 13)
      .fontWeight(this.activeGroup()?.id === group.id ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.activeGroup()?.id === group.id ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
      .height(this.isWide() ? 33 : 30)
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.activeGroup()?.id === group.id ? AppTheme.ACCENT : 'rgba(255, 255, 255, 0.06)')
      .borderRadius(AppTheme.RADIUS_PILL)
      .border({
        width: 0.6,
        color: this.activeGroup()?.id === group.id ? AppTheme.ACCENT : 'rgba(255, 255, 255, 0.09)'
      })
      .onClick(() => {
        this.selectChart(group, index);
      })
  }

  @Builder
  headerView() {
    Column() {
      Row() {
        Row({ space: 6 }) {
          AppIcon({ src: $r('sys.symbol.flame_fill'), iconSize: 20, color: '#FADB14' })
          Text('榜单')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.TEXT_PRIMARY)
        }
        .layoutWeight(1)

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

      if (this.chartGroups().length > 0) {
        List({ space: this.isWide() ? 8 : AppTheme.SPACE_SM, scroller: this.chipsScroller }) {
          ForEach(this.chartGroups(), (group: ChartTabGroup, index: number) => {
            ListItem() {
              this.chartChip(group, index)
            }
          }, (group: ChartTabGroup) => `chart_tab_${group.id}`)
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
      }
    }
    .width('100%')
    .padding({ top: this.topInset, bottom: 6 })
    .backgroundColor(AppTheme.BG)
    .border({ width: { bottom: 1 }, color: AppTheme.BORDER_SOLID })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const h = Number(newVal.height);
      if (h > 0 && Math.abs(this.headerHeight - h) > 1) {
        this.headerHeight = h;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.loading) {
        LoadingView({ label: '正在加载榜单', fullHeight: true })
          .width('100%')
          .height('100%')
          .padding({ top: this.getHeaderHeight(), left: this.leftInset, right: this.rightInset })
      } else if (this.errorText) {
        Column() {
          Blank().height(this.getHeaderHeight() + 20)
          EmptyState({
            title: '榜单加载失败',
            subtitle: this.errorText,
            icon: $r('sys.symbol.info_circle'),
            actionText: '刷新',
            onAction: () => {
              this.loadCharts(false, true);
            }
          })
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)
      } else if (!this.activeGroup()) {
        Column() {
          Blank().height(this.getHeaderHeight() + 20)
          EmptyState({
            title: '暂无榜单数据',
            subtitle: '当前软件源尚未配置推荐榜单或热播数据',
            icon: $r('sys.symbol.flame'),
            actionText: '刷新',
            onAction: () => {
              this.loadCharts(true, true);
            }
          })
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll(this.scroller) {
          Column() {
            Blank().height(this.getHeaderHeight() + 14)

            ChartLeaderboard({
              title: this.activeGroup()!.title,
              badgeText: this.activeGroup()!.badgeText,
              isHotStyle: this.activeGroup()!.isHotStyle,
              pid: this.activeGroup()!.pid,
              films: this.activeGroup()!.films,
              leftInset: this.leftInset,
              rightInset: this.rightInset,
              reloadToken: this.reloadToken,
              onOpenLibrary: this.onOpenLibrary
            })
          }
          .width('100%')
          .padding({ bottom: this.bottomClearance })
          .alignItems(HorizontalAlign.Start)
        }
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .width('100%')
        .height('100%')
      }

      if (!this.loading) {
        FloatingRefreshIndicator({
          pullDistance: this.pullDistance,
          refreshing: this.refreshing,
          topOffset: this.getHeaderHeight() + 8
        })
      }

      this.headerView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
  }
}
