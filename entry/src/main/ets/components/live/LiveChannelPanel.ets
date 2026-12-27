import { AppTheme } from '../../common/constants/AppTheme';
import { LiveChannelItem, LiveEpgNow, LiveGroupItem } from '../../types/LiveModels';
import { AppIcon } from '../common/AppIcon';
import { EmptyState } from '../common/EmptyState';
import { LiveChannelDataSource } from './LiveChannelDataSource';
import { LiveChannelLogo } from './LiveControlPanel';

export const LIVE_ALL_GROUP = '__all__';

@Component
struct LiveChannelCardItem {
  @Prop name: string = '';
  @Prop logo: string = '';
  @Prop streamCount: number = 0;
  @Prop active: boolean = false;
  @Prop epgTitle: string = '';
  @Prop epgProgress: number = 0;
  onSelect: () => void = () => {};

  @Builder
  playingBars() {
    Row({ space: 2 }) {
      Row().width(2.5).height(6).borderRadius(1.5).backgroundColor(AppTheme.ACCENT)
      Row().width(2.5).height(11).borderRadius(1.5).backgroundColor(AppTheme.ACCENT)
      Row().width(2.5).height(8).borderRadius(1.5).backgroundColor(AppTheme.ACCENT)
    }
    .alignItems(VerticalAlign.Bottom)
    .height(12)
  }

  build() {
    Row() {
      Row()
        .width(3)
        .height('100%')
        .backgroundColor(this.active ? AppTheme.ACCENT : Color.Transparent)

      Row({ space: 9 }) {
        LiveChannelLogo({ name: this.name, logoUrl: this.logo, logoSize: 36 })
        Column({ space: 3 }) {
          Text(this.name)
            .fontSize(AppTheme.FONT_BASE)
            .fontWeight(this.active ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.active ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.epgTitle) {
            Text(this.epgTitle)
              .fontSize(AppTheme.FONT_XS)
              .fontColor(AppTheme.TEXT_MUTED)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Progress({ value: this.epgProgress, total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(2)
              .color(this.active ? AppTheme.ACCENT : 'rgba(255,255,255,0.28)')
              .backgroundColor(AppTheme.BG_CHIP)
          } else if (this.streamCount > 1) {
            Text(`${this.streamCount} 线路`)
              .fontSize(AppTheme.FONT_XS)
              .fontColor(AppTheme.TEXT_MUTED)
              .maxLines(1)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.active) {
          this.playingBars()
        }
      }
      .layoutWeight(1)
      .height('100%')
      .padding({ left: 8, right: 10 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(60)
    .clip(true)
    .borderRadius(10)
    .backgroundColor(this.active ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
    .onClick(() => this.onSelect())
  }
}

@Component
export struct LiveChannelPanel {
  @Prop groups: LiveGroupItem[] = [];
  @Prop @Watch('onActiveGroupChange') activeGroup: string = LIVE_ALL_GROUP;
  @Prop @Watch('onChannelsChange') channels: LiveChannelItem[] = [];
  @Prop activeChannelKey: string = '';
  @Prop epgVersion: number = 0;
  epgNowMap: Map<string, LiveEpgNow> = new Map<string, LiveEpgNow>();
  @Prop @Watch('onKeywordChangeScroll') keyword: string = '';
  @Prop totalChannels: number = 0;
  @Prop filteredTotal: number = 0;
  @Prop loading: boolean = false;
  @Prop loadingMore: boolean = false;
  @Prop hasMore: boolean = false;
  @Prop compact: boolean = false;
  @Prop bottomClearance: number = 0;
  onSelectGroup: (group: string) => void = () => {};
  onKeywordChange: (kw: string) => void = () => {};
  onSelectChannel: (ch: LiveChannelItem) => void = () => {};
  onLocateActive: () => void = () => {};
  onLoadMore: () => void = () => {};
  @Prop @Watch('onFocusToken') focusToken: number = 0;
  @State private searchFocused: boolean = false;
  @State private searchOpen: boolean = false;
  private searchInputId: string = 'live_search_input';
  private groupScroller: Scroller = new Scroller();
  private listScroller: Scroller = new Scroller();
  private dataSource: LiveChannelDataSource = new LiveChannelDataSource();

  private onChannelsChange(): void {
    this.dataSource.replaceAll(this.channels);
  }

  private onActiveGroupChange(): void {
    try {
      this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
    } catch (_e) {}
    setTimeout(() => this.focusActiveGroup(true), 32);
  }

  private onKeywordChangeScroll(): void {
    try {
      this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
    } catch (_e) {}
  }

  private openSearch(): void {
    this.searchOpen = true;
    setTimeout(() => {
      try {
        focusControl.requestFocus(this.searchInputId);
      } catch (_e) {}
    }, 60);
  }

  private closeSearch(): void {
    this.searchFocused = false;
    this.searchOpen = false;
    if (this.keyword.length > 0) {
      this.onKeywordChange('');
    }
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {}
  }

  aboutToAppear(): void {
    this.dataSource.replaceAll(this.channels);
    this.focusActiveGroup(false);
  }

  private groupIndexOf(key: string): number {
    if (key === LIVE_ALL_GROUP) return 0;
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].name === key) return i + 1;
    }
    return -1;
  }

  private focusActiveGroup(smooth: boolean): void {
    const index = this.groupIndexOf(this.activeGroup);
    if (index < 0) return;
    try {
      this.groupScroller.scrollToIndex(index, smooth, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  private selectGroup(key: string): void {
    this.onSelectGroup(key);
    setTimeout(() => this.focusActiveGroup(true), 32);
  }

  onFocusToken(): void {
    if (this.searchOpen && this.keyword.trim().length === 0) {
      this.searchOpen = false;
    }
    setTimeout(() => this.focusActiveGroup(true), 32);
    this.focusPlayingChannel();
  }

  private focusPlayingChannel(): void {
    if (this.focusToken <= 0 || !this.activeChannelKey) return;
    const index = this.channels.findIndex((ch: LiveChannelItem) => ch.key === this.activeChannelKey);
    if (index < 0) return;
    setTimeout(() => {
      try {
        this.listScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
      } catch (_e) {}
    }, 32);
  }

  private epgTitleOf(key: string, _ver: number): string {
    const epg = this.epgNowMap.get(key);
    return epg?.current?.title || '';
  }

  private epgProgressOf(key: string, _ver: number): number {
    const epg = this.epgNowMap.get(key);
    return epg ? Math.max(0, Math.min(100, Math.round(epg.progress * 100))) : 0;
  }

  @Builder
  roundIconBtn(src: Resource, iconSize: number, onClick: () => void) {
    Stack({ alignContent: Alignment.Center }) {
      AppIcon({ src, iconSize, color: AppTheme.TEXT_SECONDARY })
    }
    .width(34)
    .height(34)
    .borderRadius(17)
    .backgroundColor('rgba(255,255,255,0.05)')
    .border({ width: 0.8, color: 'rgba(255,255,255,0.07)' })
    .onClick(onClick)
  }

  @Builder
  compactHeaderBar() {
    Row({ space: 6 }) {
      if (this.groups.length > 0) {
        Stack({ alignContent: Alignment.End }) {
          List({ space: 6, scroller: this.groupScroller }) {
            ListItem() {
              this.groupChip(LIVE_ALL_GROUP, '全部', this.totalChannels)
            }
            ForEach(this.groups, (g: LiveGroupItem) => {
              ListItem() {
                this.groupChip(g.name, g.name, g.count)
              }
            }, (g: LiveGroupItem) => `lgrp_${g.name}`)
          }
          .listDirection(Axis.Horizontal)
          .alignListItem(ListItemAlign.Center)
          .scrollBar(BarState.Off)
          .width('100%')
          .height(34)
          .contentStartOffset(AppTheme.SPACE_LG)
          .contentEndOffset(14)
          .onAppear(() => {
            this.focusActiveGroup(false);
          })

          Row()
            .width(12)
            .height(34)
            .position({ x: 0, y: 0 })
            .hitTestBehavior(HitTestMode.None)
            .linearGradient({
              direction: GradientDirection.Left,
              colors: [
                [this.compact ? 'rgba(18, 20, 28, 0)' : 'rgba(10, 11, 16, 0)', 0.0],
                [this.compact ? AppTheme.BG_ELEVATED : AppTheme.BG, 1.0]
              ]
            })

          Row()
            .width(18)
            .height(34)
            .hitTestBehavior(HitTestMode.None)
            .linearGradient({
              direction: GradientDirection.Right,
              colors: [
                [this.compact ? 'rgba(18, 20, 28, 0)' : 'rgba(10, 11, 16, 0)', 0.0],
                [this.compact ? AppTheme.BG_ELEVATED : AppTheme.BG, 1.0]
              ]
            })
        }
        .layoutWeight(1)
        .height(34)
      } else {
        Text('频道列表')
          .layoutWeight(1)
          .padding({ left: AppTheme.SPACE_LG })
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }

      if (this.activeChannelKey.length > 0) {
        this.roundIconBtn($r('sys.symbol.scope'), 15, () => this.onLocateActive())
      }
      this.roundIconBtn($r('sys.symbol.magnifyingglass'), 15, () => this.openSearch())
    }
    .width('100%')
    .height(36)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  expandedSearchBar() {
    Row({ space: 10 }) {
      Row({ space: 8 }) {
        AppIcon({
          src: $r('sys.symbol.magnifyingglass'),
          iconSize: 15,
          color: this.searchFocused ? AppTheme.ACCENT : AppTheme.TEXT_MUTED
        })
        TextInput({ placeholder: '输入频道或分组', text: this.keyword })
          .id(this.searchInputId)
          .layoutWeight(1)
          .height(36)
          .fontSize(AppTheme.FONT_BASE)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_MUTED)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(Color.Transparent)
          .cancelButton({ style: CancelButtonStyle.INVISIBLE })
          .padding({ left: 0, right: 4 })
          .enterKeyType(EnterKeyType.Search)
          .onFocus(() => {
            this.searchFocused = true;
          })
          .onBlur(() => {
            this.searchFocused = false;
          })
          .onChange((val: string) => {
            this.onKeywordChange(val);
          })

        if (this.keyword.length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            AppIcon({
              src: $r('sys.symbol.xmark'),
              iconSize: 11,
              color: AppTheme.TEXT_SECONDARY
            })
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('rgba(255,255,255,0.10)')
          .onClick(() => this.onKeywordChange(''))
        }
      }
      .layoutWeight(1)
      .height(36)
      .padding({ left: 13, right: 6 })
      .backgroundColor(this.searchFocused ? 'rgba(255,255,255,0.08)' : 'rgba(255,255,255,0.05)')
      .borderRadius(18)
      .border({
        width: 0.8,
        color: this.searchFocused ? 'rgba(250, 140, 22, 0.55)' : 'rgba(255,255,255,0.08)'
      })
      .alignItems(VerticalAlign.Center)

      Text('取消')
        .fontSize(AppTheme.FONT_BASE)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .padding({ left: 2, right: 2, top: 6, bottom: 6 })
        .onClick(() => this.closeSearch())
    }
    .width('100%')
    .height(36)
    .padding({ left: AppTheme.SPACE_LG })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      // 一体化顶栏：平时展示分组 + 定位 + 搜索按钮，点击平滑展开搜索栏
      Row() {
        if (this.searchOpen || this.keyword.trim().length > 0) {
          this.expandedSearchBar()
        } else {
          this.compactHeaderBar()
        }
      }
      .width('100%')
      .padding({ left: 0, right: AppTheme.SPACE_LG, top: 10, bottom: 8 })
      .animation({ duration: 180, curve: Curve.EaseOut })

      if ((this.searchOpen || this.keyword.trim().length > 0) && this.keyword.trim().length > 0) {
        Row() {
          Text(this.activeGroup !== LIVE_ALL_GROUP
            ? `「${this.activeGroup}」匹配 ${this.filteredTotal} 台`
            : `匹配 ${this.filteredTotal} 台`)
            .fontSize(AppTheme.FONT_SM)
            .fontColor(AppTheme.TEXT_MUTED)
          if (this.activeGroup !== LIVE_ALL_GROUP) {
            Blank()
            Text('搜全部')
              .fontSize(AppTheme.FONT_SM)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppTheme.ACCENT)
              .onClick(() => this.onSelectGroup(LIVE_ALL_GROUP))
          }
        }
        .width('100%')
        .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, bottom: 8 })
      }

      if (this.loading && this.channels.length === 0) {
        Column({ space: 8 }) {
          LoadingProgress().color(AppTheme.ACCENT).width(30).height(30)
          Text('加载中...').fontSize(AppTheme.FONT_SM).fontColor(AppTheme.TEXT_MUTED)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (!this.loading && this.channels.length === 0) {
        Column() {
          EmptyState({ title: '未找到匹配频道', subtitle: '切换分组或清空搜索词' })
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ bottom: this.bottomClearance })
        .justifyContent(FlexAlign.Center)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Grid(this.listScroller) {
            LazyForEach(this.dataSource, (ch: LiveChannelItem) => {
              GridItem() {
                LiveChannelCardItem({
                  name: ch.name,
                  logo: ch.logo,
                  streamCount: ch.streams.length,
                  active: ch.key === this.activeChannelKey,
                  epgTitle: this.epgTitleOf(ch.key, this.epgVersion),
                  epgProgress: this.epgProgressOf(ch.key, this.epgVersion),
                  onSelect: () => this.onSelectChannel(ch)
                })
              }
            }, (ch: LiveChannelItem) => `lch_${ch.key}`)
          }
          .cachedCount(4)
          .columnsTemplate(this.compact ? '1fr' : '1fr 1fr')
          .columnsGap(8)
          .rowsGap(8)
          .width('100%')
          .height('100%')
          .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, bottom: this.bottomClearance + 10 })
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            if (this.hasMore && !this.loadingMore && !this.loading) {
              this.onLoadMore();
            }
          })

          if (this.loading) {
            Column({ space: 8 }) {
              LoadingProgress().color(AppTheme.ACCENT).width(28).height(28)
              Text('加载中...').fontSize(AppTheme.FONT_SM).fontColor(AppTheme.TEXT_SECONDARY)
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor('rgba(16, 18, 26, 0.72)')
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  groupChip(key: string, label: string, count: number) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(AppTheme.FONT_SM)
        .fontWeight(key === this.activeGroup ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(key === this.activeGroup ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      if (count > 0) {
        Text(`${count}`)
          .fontSize(AppTheme.FONT_XS)
          .fontColor(key === this.activeGroup ? 'rgba(250, 140, 22, 0.78)' : AppTheme.TEXT_MUTED)
      }
    }
    .height(30)
    .padding({ left: 11, right: 11 })
    .borderRadius(8)
    .backgroundColor(key === this.activeGroup ? AppTheme.ACCENT_SOFT : Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .onClick(() => this.selectGroup(key))
  }
}
