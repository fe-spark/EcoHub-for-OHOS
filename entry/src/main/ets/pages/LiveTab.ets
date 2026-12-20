import { AppTheme } from '../common/constants/AppTheme';
import { NavUtil } from '../common/utils/NavUtil';
import { EmptyState } from '../components/common/EmptyState';
import { LIVE_ALL_GROUP, LiveChannelPanel } from '../components/live/LiveChannelPanel';
import { LiveFeedStore } from '../services/LiveFeedStore';
import { SourceGuard } from '../services/SourceGuard';
import { LiveChannelItem, LiveChannelsPage, LiveGroupItem } from '../types/LiveModels';
import { LIVE_LAST_CHANNEL_KEY, LIVE_PLAY_SNAPSHOT_KEY, LivePlaySnapshot } from './LivePlayPage';

/** 电视直播一级频道大厅（点击频道进入二级 `LivePlayPage`） */
@Component
export struct LiveTab {
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  @StorageLink(LIVE_LAST_CHANNEL_KEY) private lastChannelKey: string = '';

  @State private groups: LiveGroupItem[] = [];
  @State private channels: LiveChannelItem[] = [];
  @State private activeGroup: string = LIVE_ALL_GROUP;
  @State private keyword: string = '';
  @State private page: number = 1;
  @State private totalChannels: number = 0;
  @State private filteredTotal: number = 0;
  @State private hasMore: boolean = false;
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private errorText: string = '';

  private feedStore: LiveFeedStore = new LiveFeedStore();
  private debounceTimer: number = -1;
  private debouncedKeyword: string = '';
  private reconnectCb: () => void = () => {};

  aboutToAppear(): void {
    this.reconnectCb = () => {
      AppStorage.setOrCreate<string>(LIVE_LAST_CHANNEL_KEY, '');
      this.refreshList();
    };
    SourceGuard.onReconnect(this.reconnectCb);
    this.loadPage(1, false, this.activeGroup, '', false);
  }

  aboutToDisappear(): void {
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    this.feedStore.cancelPending();
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private refreshList(): void {
    this.feedStore.clearCache();
    this.loadPage(1, false, this.activeGroup, this.debouncedKeyword, true);
  }

  private async loadPage(
    targetPage: number,
    append: boolean,
    group: string,
    keyword: string,
    force: boolean
  ): Promise<boolean> {
    if (append) {
      this.loadingMore = true;
    } else {
      this.loading = true;
      this.errorText = '';
    }
    const res = await this.feedStore.fetchPage(targetPage, append, group, LIVE_ALL_GROUP, keyword, force);
    if (!res.ok) {
      if (res.errorText !== undefined) {
        this.loading = false;
        this.loadingMore = false;
        this.errorText = res.errorText;
      }
      return false;
    }
    if (res.localMatched) {
      this.channels = res.localMatched;
      this.filteredTotal = res.localMatched.length;
      this.page = 1;
      this.hasMore = false;
      this.loading = false;
      this.loadingMore = false;
      this.errorText = '';
      return true;
    }
    if (res.payload) {
      this.applyPayload(res.payload, targetPage, append);
      return true;
    }
    return false;
  }

  private applyPayload(data: LiveChannelsPage, targetPage: number, append: boolean): void {
    this.groups = data.groups;
    this.totalChannels = data.totalChannels;
    this.filteredTotal = data.total;
    this.page = data.page > 0 ? data.page : targetPage;
    this.hasMore = data.hasMore;
    this.loading = false;
    this.loadingMore = false;
    this.errorText = '';
    if (append) {
      const seen = new Set<string>(this.channels.map((c: LiveChannelItem) => c.key));
      const merged = this.channels.slice();
      for (let i = 0; i < data.channels.length; i++) {
        if (!seen.has(data.channels[i].key)) merged.push(data.channels[i]);
      }
      this.channels = merged;
    } else {
      this.channels = data.channels;
    }
  }

  private openChannel(ch: LiveChannelItem): void {
    const snap: LivePlaySnapshot = {
      channel: ch,
      groups: this.groups,
      channels: this.channels,
      activeGroup: this.activeGroup,
      keyword: this.debouncedKeyword,
      totalChannels: this.totalChannels,
      filteredTotal: this.filteredTotal,
      page: this.page,
      hasMore: this.hasMore
    };
    AppStorage.setOrCreate<string>(LIVE_LAST_CHANNEL_KEY, ch.key);
    AppStorage.setOrCreate<LivePlaySnapshot>(LIVE_PLAY_SNAPSHOT_KEY, snap);
    NavUtil.openLivePlay(this.getUIContext());
  }

  @Builder
  emptyOverlay(title: string, subtitle: string, actionText: string) {
    Column() {
      EmptyState({ title, subtitle, actionText, onAction: () => this.refreshList() })
    }
    .width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor(AppTheme.BG)
  }

  build() {
    if (this.loading && this.totalChannels === 0) {
      Column() { LoadingProgress().color(AppTheme.ACCENT).width(36).height(36) }
        .width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor(AppTheme.BG)
    } else if (this.errorText && this.totalChannels === 0) {
      this.emptyOverlay('直播加载失败', this.errorText, '重试')
    } else if (this.totalChannels === 0) {
      this.emptyOverlay('暂无可用直播频道', '请先在站点后台配置并启用直播源', '刷新')
    } else {
      Column() {
        Text('电视直播')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .width('100%')
          .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 12, bottom: 2 })

        Column() {
          LiveChannelPanel({
            groups: this.groups,
            activeGroup: this.activeGroup,
            channels: this.channels,
            activeChannelKey: this.lastChannelKey,
            keyword: this.keyword,
            totalChannels: this.totalChannels,
            filteredTotal: this.filteredTotal,
            loading: this.loading,
            loadingMore: this.loadingMore,
            hasMore: this.hasMore,
            compact: false,
            bottomClearance: 0,
            onSelectGroup: (g: string) => {
              if (g === this.activeGroup) return;
              this.activeGroup = g;
              this.loadPage(1, false, g, this.debouncedKeyword, false);
            },
            onKeywordChange: (val: string) => {
              this.keyword = val;
              if (this.debounceTimer !== -1) clearTimeout(this.debounceTimer);
              this.debounceTimer = setTimeout(() => {
                const kw = val.trim();
                if (kw === this.debouncedKeyword) return;
                this.debouncedKeyword = kw;
                this.loadPage(1, false, this.activeGroup, kw, false);
              }, 220);
            },
            onSelectChannel: (ch: LiveChannelItem) => this.openChannel(ch),
            onLoadMore: () => {
              this.loadPage(this.page + 1, true, this.activeGroup, this.debouncedKeyword, false);
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.topInset, left: this.leftInset, right: this.rightInset })
      .backgroundColor(AppTheme.BG)
    }
  }
}
