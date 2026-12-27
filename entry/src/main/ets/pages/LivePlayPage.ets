import { common } from '@kit.AbilityKit';
import { AppTheme } from '../common/constants/AppTheme';
import { HttpClient } from '../common/network/HttpClient';
import { AppOrientation } from '../common/utils/AppOrientation';
import { AppToast } from '../common/utils/AppToast';
import { AppIcon } from '../components/common/AppIcon';
import { EmptyState } from '../components/common/EmptyState';
import { LIVE_ALL_GROUP, LiveChannelPanel } from '../components/live/LiveChannelPanel';
import { LiveControlPanel } from '../components/live/LiveControlPanel';
import { pickNextFallbackStreamIndex } from '../components/live/LiveStreamSwitch';
import { PlayerWindow } from '../modules/player/PlayerWindow';
import { VideoPlayer } from '../modules/player/VideoPlayer';
import { LiveFeedStore } from '../services/LiveFeedStore';
import { LiveLogoLoader } from '../services/LiveLogoLoader';
import { LiveEpgStore } from '../services/LiveEpgStore';
import { LiveProbeRunner, LiveProbeSnapshot } from '../services/LiveProbeRunner';
import { SourceProbeResult } from '../services/PlaySourceProbe';
import { SourceGuard } from '../services/SourceGuard';
import { LiveChannelItem, LiveChannelsPage, LiveEpgNow, LiveEpgProgram, LiveGroupItem, LiveStreamItem } from '../types/LiveModels';

/** 电视直播二级播放页（进入即加载频道并起播；退出即销毁播放器与测速任务） */
@Entry
@Component
struct LivePlayPage {
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  @StorageLink('SAFE_INSET_BOTTOM') private bottomInset: number = 0;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';

  @State private groups: LiveGroupItem[] = [];
  @State private channels: LiveChannelItem[] = [];
  @State private activeChannel: LiveChannelItem | null = null;
  @State private activeGroup: string = LIVE_ALL_GROUP;
  @State private channelFocusToken: number = 0;
  @State private keyword: string = '';
  @State private streamIndex: number = 0;
  @State private reloadToken: number = 0;
  @State private castTrigger: number = 0;
  @State private isCasting: boolean = false;
  @State private isFullscreen: boolean = false;
  @State private page: number = 1;
  @State private totalChannels: number = 0;
  @State private filteredTotal: number = 0;
  @State private hasMore: boolean = false;
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private errorText: string = '';
  @State private preferEnabled: boolean = true;
  @State private isProbing: boolean = false;
  @State private probingIndexes: number[] = [];
  @State private probeResults: SourceProbeResult[] = [];
  @State private bestIndex: number = -1;
  @State private epgVersion: number = 0;
  @State private epgPrograms: LiveEpgProgram[] = [];
  @State private epgLoading: boolean = false;

  private epgNowMap: Map<string, LiveEpgNow> = new Map<string, LiveEpgNow>();
  private epgStore: LiveEpgStore = new LiveEpgStore();
  private feedStore: LiveFeedStore = new LiveFeedStore();
  private failedStreams: Set<number> = new Set<number>();
  private probeMap: Map<number, SourceProbeResult> = new Map<number, SourceProbeResult>();
  private probeRunner: LiveProbeRunner = new LiveProbeRunner();
  private debounceTimer: number = -1;
  private debouncedKeyword: string = '';
  private lastTrackedKey: string = '';
  private reconnectCb: () => void = () => {};

  aboutToAppear(): void {
    this.epgStore.start((nextMap: Map<string, LiveEpgNow>) => {
      this.epgNowMap = nextMap;
      this.epgVersion += 1;
    });
    this.reconnectCb = () => {
      this.activeChannel = null;
      this.lastTrackedKey = '';
      this.epgStore.reset();
      this.epgPrograms = [];
      LiveLogoLoader.clear();
      this.probeRunner.resetForChannel();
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
    this.epgStore.dispose();
    this.feedStore.cancelPending();
    this.probeRunner.abort();
    SourceGuard.offReconnect(this.reconnectCb);
    if (this.isFullscreen) {
      this.setFullscreen(false);
    }
  }

  onBackPress(): boolean {
    if (this.isFullscreen) {
      this.setFullscreen(false);
      return true;
    }
    return false;
  }

  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (_e) {}
  }

  private setFullscreen(full: boolean, isPortrait: boolean = false, isLandscape: boolean = false): void {
    if (this.isFullscreen === full) return;
    this.isFullscreen = full;
    AppOrientation.setFullscreenRotation(full, isLandscape);
    PlayerWindow.setFullscreen(
      this.getUIContext().getHostContext() as common.UIAbilityContext,
      full,
      isPortrait
    );
  }

  private isLandscape(): boolean {
    return this.widthBp === 'md' || this.widthBp === 'lg' || this.widthBp === 'xl';
  }

  private currentStream(): LiveStreamItem | null {
    if (!this.activeChannel || this.activeChannel.streams.length === 0) return null;
    const idx = this.streamIndex >= 0 && this.streamIndex < this.activeChannel.streams.length ? this.streamIndex : 0;
    return this.activeChannel.streams[idx];
  }

  private applyProbeSnapshot(snap: LiveProbeSnapshot): void {
    this.isProbing = snap.isProbing;
    this.probingIndexes = snap.probingIndexes;
    this.probeMap = snap.probeByIndex;
    const arr: SourceProbeResult[] = [];
    snap.probeByIndex.forEach((v: SourceProbeResult) => arr.push(v));
    this.probeResults = arr;
    this.bestIndex = snap.bestIndex;
  }

  private startProbe(streams: LiveStreamItem[], forceAutoSelect: boolean): void {
    if (streams.length <= 1) return;
    this.probeRunner.run(
      streams,
      () => this.streamIndex,
      forceAutoSelect,
      (snap: LiveProbeSnapshot) => this.applyProbeSnapshot(snap),
      (nextIdx: number, label: string) => {
        if (this.failedStreams.has(nextIdx)) return;
        this.streamIndex = nextIdx;
        this.reloadToken += 1;
        AppToast.show(label ? `已切换至线路 ${nextIdx + 1}（${label}）` : `已切换至线路 ${nextIdx + 1}`);
      }
    );
  }

  private refreshList(): void {
    this.feedStore.clearCache();
    this.loadPage(1, false, this.activeGroup, this.debouncedKeyword, true);
  }

  private async loadPage(targetPage: number, append: boolean, group: string, keyword: string, force: boolean): Promise<boolean> {
    if (!append && !force) {
      const local = this.feedStore.matchLocally(group, LIVE_ALL_GROUP, keyword);
      if (local) {
        this.feedStore.cancelPending();
        this.channels = local;
        this.filteredTotal = local.length;
        this.page = 1;
        this.hasMore = false;
        this.loading = false;
        this.loadingMore = false;
        this.errorText = '';
        this.epgStore.loadNowForKeys(local.map((c: LiveChannelItem) => c.key), false);
        return true;
      }
      const cached = this.feedStore.getCachedQuery(group, LIVE_ALL_GROUP, keyword);
      if (cached) {
        this.feedStore.cancelPending();
        this.applyPayload(cached, 1, false);
        return true;
      }
    }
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
      this.epgStore.loadNowForKeys(res.localMatched.map((c: LiveChannelItem) => c.key), false);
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
      this.epgStore.loadNowForKeys(merged.map((c: LiveChannelItem) => c.key), false);
      return;
    }
    this.channels = data.channels;
    this.epgStore.loadNowForKeys(data.channels.map((c: LiveChannelItem) => c.key), false);
    const current = this.activeChannel;
    if (current) {
      const matched = data.channels.find((c: LiveChannelItem) => c.key === current.key);
      if (matched) {
        this.activeChannel = matched;
        return;
      }
    }
    if (!current && data.channels.length > 0) {
      this.selectChannel(data.channels[0]);
    } else if (data.totalChannels === 0) {
      this.activeChannel = null;
    }
  }

  private locateActiveChannel(): void {
    const ch = this.activeChannel;
    if (!ch) return;
    const targetGroup = (this.activeGroup === LIVE_ALL_GROUP || this.activeGroup === ch.groupName)
      ? this.activeGroup
      : (ch.groupName ? ch.groupName : LIVE_ALL_GROUP);
    const kw = this.debouncedKeyword.trim().toLowerCase();
    const matchesKw = kw === '' ||
      ch.name.toLowerCase().includes(kw) ||
      ch.groupName.toLowerCase().includes(kw);
    const targetKw = matchesKw ? this.debouncedKeyword : '';
    const needReload = targetGroup !== this.activeGroup || targetKw !== this.debouncedKeyword;

    if (!needReload) {
      this.ensurePlayingChannelLoaded(targetGroup, targetKw);
      return;
    }

    if (targetKw === '' && (this.keyword !== '' || this.debouncedKeyword !== '')) {
      if (this.debounceTimer !== -1) {
        clearTimeout(this.debounceTimer);
        this.debounceTimer = -1;
      }
      this.keyword = '';
      this.debouncedKeyword = '';
    }
    this.activeGroup = targetGroup;
    this.loadPage(1, false, targetGroup, targetKw, false).then((ok: boolean) => {
      if (ok) {
        this.ensurePlayingChannelLoaded(targetGroup, targetKw);
      }
    });
  }

  private async ensurePlayingChannelLoaded(group: string, keyword: string): Promise<void> {
    const playing = this.activeChannel;
    if (!playing) return;
    let guard = 0;
    while (
      this.hasMore &&
      this.activeGroup === group &&
      this.debouncedKeyword === keyword &&
      !this.channels.some((c: LiveChannelItem) => c.key === playing.key) &&
      guard < 40
    ) {
      guard += 1;
      const ok = await this.loadPage(this.page + 1, true, group, keyword, false);
      if (!ok) break;
    }
    this.channelFocusToken += 1;
  }

  private selectChannel(ch: LiveChannelItem): void {
    if (this.activeChannel && this.activeChannel.key === ch.key) return;
    this.failedStreams.clear();
    this.probeRunner.resetForChannel();
    this.applyProbeSnapshot(this.probeRunner.snapshot());
    this.activeChannel = ch;
    this.streamIndex = 0;
    this.reloadToken += 1;
    this.epgLoading = true;
    this.epgPrograms = [];
    this.epgStore.loadPrograms(ch.key, (list: LiveEpgProgram[], currentKey: string) => {
      if (this.activeChannel && this.activeChannel.key === currentKey) {
        this.epgPrograms = list;
        this.epgLoading = false;
      }
    });
    if (this.preferEnabled && ch.streams.length > 1) {
      this.startProbe(ch.streams, false);
    }
  }

  private activeListIndex(): number {
    if (!this.activeChannel) return -1;
    const key = this.activeChannel.key;
    return this.channels.findIndex((c: LiveChannelItem) => c.key === key);
  }

  private canPrev(): boolean { return this.activeListIndex() > 0; }
  private canNext(): boolean {
    const idx = this.activeListIndex();
    return this.channels.length > 0 && (idx < 0 || idx < this.channels.length - 1);
  }
  private prevChannel(): void {
    if (!this.canPrev()) return;
    this.selectChannel(this.channels[this.activeListIndex() - 1]);
    this.channelFocusToken += 1;
  }
  private nextChannel(): void {
    const idx = this.activeListIndex();
    if (idx < 0 && this.channels.length > 0) {
      this.selectChannel(this.channels[0]);
      this.channelFocusToken += 1;
    } else if (idx < this.channels.length - 1) {
      this.selectChannel(this.channels[idx + 1]);
      this.channelFocusToken += 1;
    }
  }
  private reconnectCurrent(): void {
    this.failedStreams.delete(this.streamIndex);
    this.reloadToken += 1;
  }

  private handleStreamError(): void {
    if (!this.activeChannel || this.activeChannel.streams.length <= 1) return;
    this.failedStreams.add(this.streamIndex);
    const nextIdx = pickNextFallbackStreamIndex(
      this.activeChannel.streams.length,
      this.streamIndex,
      this.bestIndex,
      this.probeMap,
      this.failedStreams
    );
    if (nextIdx >= 0) {
      this.streamIndex = nextIdx;
      this.reloadToken += 1;
      AppToast.show(`已自动切换至线路 ${nextIdx + 1}`);
      return;
    }
    AppToast.show('暂无可用线路');
  }

  private handlePlayStart(): void {
    this.probeRunner.markPlaying();
    const ch = this.activeChannel;
    if (!ch || this.lastTrackedKey === ch.key) return;
    this.lastTrackedKey = ch.key;
    HttpClient.getInstance().trackView('live', ch.name, '/live', '', ch.groupName, ch.name);
  }

  @Builder
  stateHeader() {
    Row({ space: 6 }) {
      Row() {
        AppIcon({ src: $r('sys.symbol.chevron_left'), iconSize: 20, color: AppTheme.TEXT_PRIMARY })
      }
      .width(36).height(36).justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
      .onClick(() => this.goBack())

      Text('电视直播')
        .fontSize(18).fontWeight(FontWeight.Bold).fontColor(AppTheme.TEXT_PRIMARY)
    }
    .width('100%').height(46).alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: AppTheme.SPACE_LG })
  }

  @Builder
  emptyOverlay(title: string, subtitle: string, actionText: string) {
    Column() {
      this.stateHeader()
      Column() {
        EmptyState({ title, subtitle, actionText, onAction: () => this.refreshList() })
      }
      .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
    }
    .width('100%').height('100%')
    .padding({ top: this.topInset, left: this.leftInset, right: this.rightInset, bottom: this.bottomInset })
    .backgroundColor(AppTheme.BG)
  }

  @Builder
  playerView() {
    VideoPlayer({
      videoUrl: this.currentStream()?.url || '',
      title: this.activeChannel?.name || '电视直播',
      isLive: true,
      allowDanmaku: false,
      allowAdFilter: false,
      pageActive: true,
      isFull: this.isFullscreen,
      showBack: true,
      hasPrev: this.canPrev(),
      hasNext: this.canNext(),
      reloadToken: this.reloadToken,
      castTrigger: this.castTrigger,
      topInset: this.isFullscreen ? this.topInset : 0,
      leftInset: this.isFullscreen ? this.leftInset : 0,
      rightInset: this.isFullscreen ? this.rightInset : 0,
      bottomInset: this.isFullscreen ? this.bottomInset : 0,
      onBack: () => {
        if (this.isFullscreen) this.setFullscreen(false);
        else this.goBack();
      },
      onPrev: () => this.prevChannel(),
      onNext: () => this.nextChannel(),
      onFullscreenChange: (full: boolean, isPortrait?: boolean, isLandscape?: boolean) => {
        this.setFullscreen(full, isPortrait === true, isLandscape === true);
      },
      onPlayStart: () => this.handlePlayStart(),
      onPlaybackError: () => this.handleStreamError(),
      onReconnect: () => this.reconnectCurrent(),
      onCastStateChange: (casting: boolean) => { this.isCasting = casting; }
    })
      .width('100%')
      .height('100%')
  }

  private activeEpgNow(): LiveEpgNow | undefined {
    const _v = this.epgVersion;
    if (!this.activeChannel || _v < 0) return undefined;
    return this.epgNowMap.get(this.activeChannel.key);
  }

  @Builder
  controlPanelView() {
    LiveControlPanel({
      channel: this.activeChannel,
      epgCurrentTitle: this.activeEpgNow()?.current?.title || '',
      epgProgress: this.activeEpgNow()?.progress || 0,
      programs: this.epgPrograms,
      epgLoading: this.epgLoading,
      streamIndex: this.streamIndex,
      preferEnabled: this.preferEnabled,
      isProbing: this.isProbing,
      probingIndexes: this.probingIndexes,
      probeResults: this.probeResults,
      bestIndex: this.bestIndex,
      canPrev: this.canPrev(),
      canNext: this.canNext(),
      isCasting: this.isCasting,
      compact: this.isLandscape(),
      leftInset: this.isLandscape() ? this.leftInset : 0,
      bottomInset: this.isLandscape() ? this.bottomInset : 0,
      onPrev: () => this.prevChannel(),
      onNext: () => this.nextChannel(),
      onReconnect: () => this.reconnectCurrent(),
      onCast: () => { this.castTrigger += 1; },
      onSelectStream: (idx: number) => {
        this.failedStreams.delete(idx);
        this.probeRunner.markManualLock();
        this.streamIndex = idx;
        this.reloadToken += 1;
      },
      onTogglePrefer: (next: boolean) => {
        this.preferEnabled = next;
        if (!next) {
          this.probeRunner.abort();
          this.applyProbeSnapshot(this.probeRunner.snapshot());
        } else if (this.activeChannel && this.activeChannel.streams.length > 1) {
          this.startProbe(this.activeChannel.streams, true);
        }
      },
      onManualProbe: () => {
        if (!this.activeChannel) return;
        this.failedStreams.clear();
        this.startProbe(this.activeChannel.streams, this.preferEnabled);
      }
    })
  }

  @Builder
  channelPanelView() {
    LiveChannelPanel({
      groups: this.groups,
      activeGroup: this.activeGroup,
      channels: this.channels,
      activeChannelKey: this.activeChannel?.key || '',
      epgVersion: this.epgVersion,
      epgNowMap: this.epgNowMap,
      keyword: this.keyword,
      totalChannels: this.totalChannels,
      filteredTotal: this.filteredTotal,
      loading: this.loading,
      loadingMore: this.loadingMore,
      hasMore: this.hasMore,
      compact: this.isLandscape(),
      bottomClearance: this.bottomInset,
      focusToken: this.channelFocusToken,
      onSelectGroup: (g: string) => {
        if (g === this.activeGroup) return;
        const focusPlaying = this.activeChannel !== null && (g === LIVE_ALL_GROUP || this.activeChannel.groupName === g);
        const kw = this.debouncedKeyword;
        this.activeGroup = g;
        this.loadPage(1, false, g, kw, false).then((ok: boolean) => {
          if (ok && focusPlaying) this.ensurePlayingChannelLoaded(g, kw);
        });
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
      onSelectChannel: (ch: LiveChannelItem) => this.selectChannel(ch),
      onLocateActive: () => {
        this.locateActiveChannel();
      },
      onLoadMore: () => {
        this.loadPage(this.page + 1, true, this.activeGroup, this.debouncedKeyword, false);
      }
    })
  }

  build() {
    if (this.loading && this.totalChannels === 0) {
      Column() {
        this.stateHeader()
        Column() { LoadingProgress().color(AppTheme.ACCENT).width(36).height(36) }
          .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }
      .width('100%').height('100%')
      .padding({ top: this.topInset, left: this.leftInset, right: this.rightInset, bottom: this.bottomInset })
      .backgroundColor(AppTheme.BG)
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    } else if (this.errorText && this.totalChannels === 0) {
      this.emptyOverlay('直播加载失败', this.errorText, '重试')
    } else if (this.totalChannels === 0) {
      this.emptyOverlay('暂无可用直播频道', '请先在站点后台配置并启用直播源', '刷新')
    } else {
      Row() {
        Column() {
          Column() { this.playerView() }
            .width('100%')
            .layoutWeight(!this.isFullscreen && this.isLandscape() ? 1 : 0)
            .height(this.isFullscreen ? '100%' : undefined)
            .aspectRatio(this.isFullscreen || this.isLandscape() ? undefined : 16 / 9)
            .padding(this.isFullscreen
              ? { top: 0, left: 0 }
              : {
                  top: this.topInset,
                  left: this.isLandscape() ? this.leftInset : 0
                })
            .backgroundColor('#000000')

          if (!this.isFullscreen) {
            this.controlPanelView()
            if (!this.isLandscape()) {
              Column() { this.channelPanelView() }.width('100%').layoutWeight(1)
            }
          }
        }
        .layoutWeight(1).height('100%')
        .backgroundColor(this.isFullscreen ? '#000000' : (this.isLandscape() ? AppTheme.BG_ELEVATED : AppTheme.BG))

        if (!this.isFullscreen && this.isLandscape()) {
          Column() { this.channelPanelView() }
            .width(320).height('100%')
            .padding({ top: this.topInset, right: this.rightInset })
            .backgroundColor(AppTheme.BG_ELEVATED)
            .border({ width: { left: 0.6 }, color: AppTheme.BORDER_SOLID })
        }
      }
      .width('100%').height('100%')
      .backgroundColor(this.isFullscreen ? '#000000' : AppTheme.BG)
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    }
  }
}
