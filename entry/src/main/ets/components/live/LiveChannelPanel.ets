import { AppTheme } from '../../common/constants/AppTheme';
import { LiveChannelItem, LiveGroupItem } from '../../types/LiveModels';
import { AppIcon } from '../common/AppIcon';
import { EmptyState } from '../common/EmptyState';
import { LiveChannelLogo } from './LiveControlPanel';

export const LIVE_ALL_GROUP = '__all__';

@Component
export struct LiveChannelPanel {
  @Prop groups: LiveGroupItem[] = [];
  @Prop activeGroup: string = LIVE_ALL_GROUP;
  @Prop channels: LiveChannelItem[] = [];
  @Prop activeChannelKey: string = '';
  @Prop keyword: string = '';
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
  onLoadMore: () => void = () => {};
  @Prop @Watch('onFocusToken') focusToken: number = 0;
  @State private searchFocused: boolean = false;
  private groupScroller: Scroller = new Scroller();
  private listScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.focusActiveGroup(false);
  }

  private groupIndexOf(key: string): number {
    if (key === LIVE_ALL_GROUP) {
      return 0;
    }
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].name === key) {
        return i + 1;
      }
    }
    return -1;
  }

  private focusActiveGroup(smooth: boolean): void {
    const index = this.groupIndexOf(this.activeGroup);
    if (index < 0) {
      return;
    }
    try {
      this.groupScroller.scrollToIndex(index, smooth, ScrollAlign.CENTER);
    } catch (_e) {}
  }

  private selectGroup(key: string): void {
    this.onSelectGroup(key);
    setTimeout(() => {
      this.focusActiveGroup(true);
    }, 32);
  }

  onFocusToken(): void {
    this.focusPlayingChannel();
  }

  private focusPlayingChannel(): void {
    if (this.focusToken <= 0 || !this.activeChannelKey) {
      return;
    }
    const index = this.channels.findIndex((ch: LiveChannelItem) => ch.key === this.activeChannelKey);
    if (index < 0) {
      return;
    }
    setTimeout(() => {
      try {
        this.listScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
      } catch (_e) {}
    }, 32);
  }

  build() {
    Column() {
      Row() {
        Row() {
          AppIcon({
            src: $r('sys.symbol.magnifyingglass'),
            iconSize: 17,
            color: this.searchFocused ? AppTheme.ACCENT : AppTheme.TEXT_MUTED
          })
          TextInput({ placeholder: '搜索频道名或分组', text: this.keyword })
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .placeholderColor(AppTheme.TEXT_MUTED)
            .caretColor(AppTheme.ACCENT)
            .backgroundColor(Color.Transparent)
            .cancelButton({ style: CancelButtonStyle.INVISIBLE })
            .padding({ left: 8, right: 6 })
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
            Row() {
              AppIcon({
                src: $r('sys.symbol.xmark_circle_fill'),
                iconSize: 16,
                color: AppTheme.TEXT_MUTED
              })
            }
            .width(30)
            .height(30)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.onKeywordChange('');
            })
          }
        }
        .width('100%')
        .height(40)
        .padding({ left: 13, right: 6 })
        .backgroundColor(AppTheme.BG_CARD)
        .borderRadius(AppTheme.RADIUS_PILL)
        .border({
          width: this.searchFocused ? 0.9 : 0.6,
          color: this.searchFocused ? 'rgba(250, 140, 22, 0.55)' : AppTheme.BORDER
        })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 8, bottom: 10 })

      if (this.groups.length > 0) {
        List({ space: 8, scroller: this.groupScroller }) {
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
        .height(32)
        .contentStartOffset(AppTheme.SPACE_LG)
        .contentEndOffset(AppTheme.SPACE_LG)
        .margin({ bottom: 8 })
        .onAppear(() => {
          this.focusActiveGroup(false);
        })
      }

      if (this.loading && this.channels.length === 0) {
        Column() {
          LoadingProgress().color(AppTheme.ACCENT).width(32).height(32)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.channels.length === 0) {
        Column() {
          EmptyState({ title: '未找到匹配频道', subtitle: '尝试切换分组或清空搜索词' })
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ bottom: this.bottomClearance })
        .justifyContent(FlexAlign.Center)
      } else {
        Grid(this.listScroller) {
          ForEach(this.channels, (ch: LiveChannelItem) => {
            GridItem() {
              Row({ space: 9 }) {
                LiveChannelLogo({ name: ch.name, logoUrl: ch.logo, logoSize: 34 })
                Column({ space: 2 }) {
                  Text(ch.name)
                    .fontSize(13)
                    .fontWeight(ch.key === this.activeChannelKey ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(ch.key === this.activeChannelKey ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(`${ch.streams.length} 条线路`)
                    .fontSize(10.5)
                    .fontColor(AppTheme.TEXT_MUTED)
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .height(58)
              .padding({ left: 10, right: 10 })
              .borderRadius(AppTheme.RADIUS_MD)
              .backgroundColor(ch.key === this.activeChannelKey ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
              .border({
                width: ch.key === this.activeChannelKey ? 0.9 : 0.5,
                color: ch.key === this.activeChannelKey ? AppTheme.ACCENT : AppTheme.BORDER
              })
              .onClick(() => this.onSelectChannel(ch))
            }
          }, (ch: LiveChannelItem) => `lch_${ch.key}`)
        }
        .columnsTemplate(this.compact ? '1fr' : '1fr 1fr')
        .columnsGap(8)
        .rowsGap(8)
        .width('100%')
        .layoutWeight(1)
        .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, bottom: this.bottomClearance + 8 })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          if (this.hasMore && !this.loadingMore) {
            this.onLoadMore();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  groupChip(key: string, label: string, count: number) {
    Text(count > 0 ? `${label} ${count}` : label)
      .fontSize(12)
      .fontWeight(key === this.activeGroup ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(key === this.activeGroup ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(AppTheme.RADIUS_PILL)
      .backgroundColor(key === this.activeGroup ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
      .border({
        width: 0.7,
        color: key === this.activeGroup ? AppTheme.ACCENT : AppTheme.BORDER
      })
      .onClick(() => this.selectGroup(key))
  }
}
