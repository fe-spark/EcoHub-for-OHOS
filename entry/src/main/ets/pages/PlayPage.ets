import { FilmApi } from '../api/FilmApi';

import { HistoryItem, MovieBasicInfo, MovieDescriptor, MovieUrlInfo, PlaySource } from '../types/FilmModels';
import { AppTheme } from '../common/constants/AppTheme';
import { FormatUtil } from '../common/utils/FormatUtil';
import { HistoryManager } from '../services/HistoryManager';
import { NavUtil } from '../common/utils/NavUtil';
import { ServerConfigManager } from '../services/ServerConfigManager';
import { WindowBar } from '../common/utils/WindowBar';
import { AppOrientation } from '../common/utils/AppOrientation';
import { PlayerWindow } from '../modules/player/PlayerWindow';
import { common } from '@kit.AbilityKit';
import { VideoPlayer } from '../modules/player/VideoPlayer';
import { DanmakuLoadState, DanmakuStatusTone } from '../modules/player/DanmakuStatus';
import { APP_KEY_DANMAKU_STATE, DanmakuCandidateSheet, defaultDanmakuLoadState } from '../modules/player/DanmakuCandidateSheet';
import { PlayerBackBtn } from '../modules/player/PlayerControl';
import { PlayDetailPanel } from '../components/film/PlayDetailPanel';
import { FilmGrid } from '../components/film/FilmGrid';
import { LoadingView } from '../components/common/LoadingView';
import { EmptyState } from '../components/common/EmptyState';
import { SourceGuard } from '../services/SourceGuard';
import { HttpClient } from '../common/network/HttpClient';
import { SiteHeartbeat } from '../services/SiteHeartbeat';
import { Breakpoint } from '../common/utils/Breakpoint';
import { AppToast } from '../common/utils/AppToast';
import { SourceProbeResult } from '../services/PlaySourceProbe';
import { PlaySourcePreferRunner, PreferSnapshot } from '../services/PlaySourcePreferRunner';

@Entry
@Component
struct PlayPage {
  @State private filmId: string = '';
  @State private errorText: string = '';
  @State private name: string = '';
  @State private picture: string = '';
  @State private subTitle: string = '';
  @State private actor: string = '';
  @State private plot: string = '';
  @State private loading: boolean = true;
  @State private descriptor: MovieDescriptor | null = null;
  @State private sources: PlaySource[] = [];
  @State private playingSourceId: string = '';
  @State private viewingSourceId: string = '';
  @State private episodeIndex: number = 0;
  @State @Watch('onPlayUrlChange') private playUrl: string = '';
  @State private frameRatio: number = 16 / 9;
  @State private playToken: number = 0;
  @State private playTitle: string = '';
  @State private initialTime: number = 0;
  @State private related: MovieBasicInfo[] = [];
  @State private relateLoading: boolean = false;
  @State private activeTab: number = 0;
  @State private topInset: number = 0;
  @State private bottomInset: number = 16;
  @State private leftInset: number = 0;
  @State private rightInset: number = 0;
  @State private viewW: number = 16;
  @State private viewH: number = 9;
  @State private playerFull: boolean = false;
  @State private playerActive: boolean = true;
  @State private castTrigger: number = 0;
  @State private isCasting: boolean = false;
  @State private danmakuStatusTone: string = DanmakuStatusTone.NONE;
  @State private danmakuShortLabel: string = '';
  @State private danmakuReloadToken: number = 0;
  @State private playReady: boolean = false;
  @StorageLink('SETTING_DANMAKU_ENABLED') private danmakuEnabled: boolean = true;
  @State private isProbing: boolean = false;
  @State private probeStatusText: string = '';
  @State private probeBySourceId: Record<string, SourceProbeResult> = {};
  @State private probingSourceIds: string[] = [];
  @State private preferredSourceId: string = '';
  private preferRunner: PlaySourcePreferRunner = new PlaySourcePreferRunner();
  private hasProbedForFilm: boolean = false;
  private danmakuSheetDialog: CustomDialogController | null = null;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @StorageLink('SETTING_AUTO_PLAY_NEXT') private settingAutoPlayNext: boolean = true;
  private sourceName: string = '';
  private reconnectCb: () => void = () => {};
  private loadToken: number = 0;
  private relateToken: number = 0;
  private historySeq: number = 0;
  private persistEnabled: boolean = true;
  private lastCurrentTime: number = 0;
  private lastDuration: number = 0;
  private reportedPlaySources: Set<string> = new Set();

  private applyWindowBar(): void {
    WindowBar.apply(this.getUIContext().getHostContext() as common.UIAbilityContext,
      (top: number, bottom: number, left: number, right: number) => {
        this.topInset = top;
        this.bottomInset = bottom;
        this.leftInset = left;
        this.rightInset = right;
      }, (left: number, right: number, width: number, height: number) => {
        this.leftInset = left;
        this.rightInset = right;
        this.viewW = width;
        this.viewH = height;
      });
  }

  private onPlayUrlChange(): void {
    this.frameRatio = 16 / 9;
  }

  async aboutToAppear(): Promise<void> {
    this.applyWindowBar();
    const params = this.getUIContext().getRouter().getParams() as Object;
    this.filmId = NavUtil.param(params, 'id');
    const paramTitle = NavUtil.param(params, 'title');
    if (paramTitle) {
      this.name = paramTitle;
    }
    const paramSourceId = NavUtil.param(params, 'sourceId'), paramEp = NavUtil.param(params, 'episodeIndex'), paramTime = NavUtil.param(params, 'currentTime');
    let targetSourceId = paramSourceId, targetEpIndex = paramEp !== '' ? Number(paramEp) : -1, targetTime = paramTime !== '' ? Number(paramTime) : -1;

    if (this.filmId) {
      try {
        const prev = await HistoryManager.find(this.filmId);
        if (prev) {
          if (!targetSourceId && prev.sourceId) targetSourceId = prev.sourceId;
          if (targetEpIndex < 0 && prev.episodeIndex !== undefined && prev.episodeIndex !== null) targetEpIndex = prev.episodeIndex;
          if (targetTime < 0) {
            targetTime = (prev.duration > 0 && prev.currentTime >= prev.duration - 3) ? 0 : (prev.currentTime || 0);
          }
          this.lastDuration = prev.duration || 0;
        }
      } catch (_e) {}
    }

    this.episodeIndex = Math.max(0, targetEpIndex >= 0 ? targetEpIndex : 0);
    this.initialTime = Math.max(0, targetTime >= 0 ? targetTime : 0);
    this.lastCurrentTime = this.initialTime;
    this.loadPlay(targetSourceId);
    this.loadRelate();

    this.reconnectCb = () => {
      this.persistEnabled = false;
      this.historySeq++;
      this.playUrl = '';
      if (!this.filmId) return;
      this.loadPlay(this.playingSourceId);
      this.loadRelate();
    };
    SourceGuard.onReconnect(this.reconnectCb);
  }

  onPageShow(): void {
    this.applyWindowBar();
    this.playerActive = true;
    SiteHeartbeat.getInstance().start();
  }

  onPageHide(): void {
    this.playerActive = false;
    this.closeDanmakuSheet();
    if (this.lastCurrentTime > 0) this.persistHistory(this.lastCurrentTime, this.lastDuration);
  }

  onBackPress(): boolean {
    if (this.playerFull) { this.setPlayerFull(false); return true; }
    return false;
  }
  aboutToDisappear(): void {
    this.preferRunner.resetForFilm();
    this.closeDanmakuSheet();
    this.resetDanmakuState();
    if (this.playerFull) this.setPlayerFull(false);
    if (this.lastCurrentTime > 0) this.persistHistory(this.lastCurrentTime, this.lastDuration);
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private closeDanmakuSheet(): void {
    if (this.danmakuSheetDialog) {
      this.danmakuSheetDialog.close();
      this.danmakuSheetDialog = null;
    }
  }

  private resetDanmakuState(): void {
    this.danmakuStatusTone = DanmakuStatusTone.NONE;
    this.danmakuShortLabel = '';
    AppStorage.setOrCreate<DanmakuLoadState>(APP_KEY_DANMAKU_STATE, defaultDanmakuLoadState());
  }

  private setPlayerFull(full: boolean, isPortrait: boolean = false, isLandscape: boolean = false): void {
    if (full === this.playerFull) {
      return;
    }
    this.playerFull = full;
    AppOrientation.setFullscreenRotation(full, isLandscape);
    PlayerWindow.setFullscreen(this.getUIContext().getHostContext() as common.UIAbilityContext, full, isPortrait);
  }

  private async loadPlay(sourceId: string): Promise<void> {
    if (!this.filmId) {
      this.errorText = '未找到影片参数';
      this.loading = false;
      return;
    }
    const token = ++this.loadToken;
    const firstOpen = !this.name;
    if (firstOpen) {
      this.loading = true;
    }
    this.playUrl = '';
    try {
      const info = await FilmApi.getPlayInfo(this.filmId, sourceId, this.episodeIndex);
      if (token !== this.loadToken) {
        return;
      }
      const detail = info.detail;
      const resolvedPlayingId = info.currentPlayFrom || (detail.list.length > 0 ? detail.list[0].id : sourceId);
      let resolvedSource: PlaySource | null = null;
      for (let i = 0; i < detail.list.length; i++) {
        if (detail.list[i].id === resolvedPlayingId) {
          resolvedSource = detail.list[i];
          break;
        }
      }
      this.trackPlaySource(
        resolvedPlayingId,
        resolvedSource,
        detail.descriptor?.cName || '',
        detail.name || ''
      );
      this.name = detail.name;
      this.picture = detail.picture;
      this.descriptor = detail.descriptor;
      this.subTitle = detail.descriptor.subTitle;
      this.actor = detail.descriptor.actor;
      this.plot = detail.descriptor.content || detail.descriptor.blurb;
      this.sources = detail.list;
      this.playingSourceId = info.currentPlayFrom || (detail.list.length > 0 ? detail.list[0].id : '');
      this.viewingSourceId = this.playingSourceId;
      this.episodeIndex = info.currentEpisode;
      this.playUrl = info.current.link;
      console.info(`[VideoLink] 播放页接口地址: ${this.playUrl}`);
      this.playTitle = `${detail.name} · ${info.current.episode}`;
      this.sourceName = this.findSource(this.playingSourceId)?.name || '默认源';
      this.errorText = '';
      this.playReady = true;
      this.persistEnabled = true;
      this.persistHistory();
      if (!this.hasProbedForFilm && this.sources.length > 1) {
        this.hasProbedForFilm = true;
        this.startPreferProbe();
      }
    } catch (err) {
      if (token !== this.loadToken) return;
      const msg = err instanceof Error ? err.message : '播放数据获取失败';
      if (this.name) {
        try { AppToast.show(msg); } catch (_e) {}
      } else {
        this.errorText = msg;
      }
    } finally {
      if (token === this.loadToken) this.loading = false;
    }
  }

  private async loadRelate(): Promise<void> {
    if (!this.filmId) return;
    const token = ++this.relateToken;
    this.relateLoading = true;
    try {
      const list = await FilmApi.getRelate(this.filmId);
      if (token !== this.relateToken) return;
      this.related = list;
    } catch (_err) {
      if (token !== this.relateToken) return;
      this.related = [];
    } finally {
      if (token === this.relateToken) this.relateLoading = false;
    }
  }

  private applyPreferSnapshot(snap: PreferSnapshot): void {
    this.isProbing = snap.isProbing;
    this.probeStatusText = snap.statusText;
    this.probeBySourceId = snap.probeBySourceId;
    this.probingSourceIds = snap.probingSourceIds;
    this.preferredSourceId = snap.preferredSourceId;
  }

  private startPreferProbe(): void {
    if (this.sources.length <= 1) {
      return;
    }
    this.preferRunner.startProbe({
      sources: this.sources,
      episodeIndex: this.episodeIndex,
      onUpdate: (snap: PreferSnapshot) => this.applyPreferSnapshot(snap)
    });
  }

  private findSource(id: string): PlaySource | null {
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === id) return this.sources[i];
    }
    return this.sources.length > 0 ? this.sources[0] : null;
  }

  private trackPlaySource(
    targetSourceId: string,
    source: PlaySource | null = null,
    cName: string = '',
    filmName: string = ''
  ): void {
    const resolvedId = (targetSourceId || '').trim();
    if (!this.filmId || !resolvedId) return;
    const resolvedSource = source || this.findSource(resolvedId);
    const collectSource = resolvedSource && resolvedSource.sourceId && resolvedSource.sourceId.trim().length > 0
      ? resolvedSource.sourceId.trim()
      : resolvedId;
    const dedupKey = `${this.filmId}:${collectSource}`;
    if (this.reportedPlaySources.has(dedupKey)) return;
    this.reportedPlaySources.add(dedupKey);
    HttpClient.getInstance().trackView(
      'play',
      this.filmId,
      'PlayPage',
      '',
      cName || this.descriptor?.cName || '',
      filmName || this.name || '',
      collectSource
    );
  }

  private selectEpisode(sourceId: string, index: number): void {
    const source = this.findSource(sourceId);
    if (!source || index < 0 || index >= source.linkList.length) return;
    this.closeDanmakuSheet();
    const episode: MovieUrlInfo = source.linkList[index];
    const sourceChanged = this.playingSourceId !== sourceId;
    this.playingSourceId = sourceId;
    this.viewingSourceId = sourceId;
    this.episodeIndex = index;
    this.initialTime = 0;
    this.lastCurrentTime = 0;
    this.lastDuration = 0;
    this.playUrl = episode.link;
    console.info(`[VideoLink] 切换选集: ${this.playUrl}`);
    this.playToken += 1;
    this.playTitle = `${this.name} · ${episode.episode}`;
    this.sourceName = source.name;
    if (sourceChanged) {
      this.trackPlaySource(sourceId, source);
    }
    this.preferRunner.probeSingle(
      this.sources,
      sourceId,
      index,
      (snap: PreferSnapshot) => this.applyPreferSnapshot(snap)
    );
    this.persistHistory(0, 0);
  }

  private hasNext(): boolean {
    const s = this.findSource(this.playingSourceId);
    return !!s && this.episodeIndex < s.linkList.length - 1;
  }

  private hasPrev(): boolean {
    return this.episodeIndex > 0 && !!this.findSource(this.playingSourceId);
  }

  private playPrev(): void {
    if (!this.hasPrev()) {
      try { AppToast.show('已经是第一集了'); } catch (_e) {}
      return;
    }
    this.selectEpisode(this.playingSourceId, this.episodeIndex - 1);
  }

  private playNext(): void {
    if (!this.hasNext()) {
      try { AppToast.show('已经是最后一集了'); } catch (_e) {}
      return;
    }
    this.selectEpisode(this.playingSourceId, this.episodeIndex + 1);
  }

  private persistHistory(currentTime?: number, duration?: number): void {
    if (!this.persistEnabled || !this.filmId || !this.name || !ServerConfigManager.getInstance().storageScope()) return;
    const seq = ++this.historySeq, filmId = this.filmId, sourceId = this.playingSourceId;
    const source = this.findSource(sourceId), episodeIndex = this.episodeIndex;
    const fallback: MovieUrlInfo = { episode: this.playTitle, link: this.playUrl };
    const episode: MovieUrlInfo = source && source.linkList.length > episodeIndex ? source.linkList[episodeIndex] : fallback;

    HistoryManager.find(filmId).then((previous: HistoryItem | null) => {
      if (seq !== this.historySeq || !this.persistEnabled) return;
      HistoryManager.save({
        id: filmId, name: this.name, picture: this.picture,
        sourceId: sourceId, sourceName: source ? source.name : this.sourceName,
        episodeIndex: episodeIndex, episode: episode.episode,
        currentTime: currentTime !== undefined ? currentTime : (previous ? previous.currentTime : 0),
        duration: duration !== undefined ? duration : (previous ? previous.duration : 0),
        timeStamp: Date.now()
      });
    });
  }

  private async openRelated(film: MovieBasicInfo): Promise<void> {
    const id = FormatUtil.filmId(film);
    if (!id || id === this.filmId) return;
    this.closeDanmakuSheet();
    this.resetDanmakuState();
    this.playReady = false;
    this.hasProbedForFilm = false;
    this.preferRunner.resetForFilm((snap: PreferSnapshot) => this.applyPreferSnapshot(snap));
    this.reportedPlaySources.clear();
    this.filmId = id;
    this.name = '';
    this.sources = [];
    this.playUrl = '';
    this.activeTab = 0;
    this.loading = true;

    let targetSourceId = '', targetEpisodeIndex = -1, targetTime = -1;
    try {
      const prev = await HistoryManager.find(this.filmId);
      if (prev) {
        if (prev.sourceId) targetSourceId = prev.sourceId;
        if (prev.episodeIndex !== undefined && prev.episodeIndex !== null && prev.episodeIndex >= 0) targetEpisodeIndex = prev.episodeIndex;
        if (targetTime < 0) {
          const isEnded = prev.duration > 0 && prev.currentTime >= prev.duration - 3;
          targetTime = isEnded ? 0 : (prev.currentTime || 0);
        }
        this.lastDuration = prev.duration || 0;
      }
    } catch (_e) {}

    this.episodeIndex = Math.max(0, targetEpisodeIndex >= 0 ? targetEpisodeIndex : 0);
    this.initialTime = Math.max(0, targetTime >= 0 ? targetTime : 0);
    this.lastCurrentTime = this.initialTime;
    this.loadPlay(targetSourceId);
    this.loadRelate();
  }

  private isLandscape(): boolean {
    const w = this.windowWidth > 0 ? this.windowWidth : Breakpoint.windowWidth();
    const h = this.windowHeight > 0 ? this.windowHeight : Breakpoint.windowHeight();
    return w > h && h > 0;
  }

  private isPortrait(): boolean {
    const w = this.windowWidth > 0 ? this.windowWidth : Breakpoint.windowWidth();
    const h = this.windowHeight > 0 ? this.windowHeight : Breakpoint.windowHeight();
    return w <= h;
  }

  private sidebarWidth(): number {
    const w = this.windowWidth > 0 ? this.windowWidth : 780;
    return Math.min(360, Math.max(280, w * 0.38));
  }

  private hudLeftInset(): number {
    return this.playerFull ? Math.max(this.leftInset, AppTheme.SAFE_EDGE) : 0;
  }
  private hudRightInset(): number {
    return this.playerFull ? Math.max(this.rightInset, AppTheme.SAFE_EDGE) : 0;
  }
  private hudTopInset(): number {
    return this.playerFull ? Math.max(this.topInset, AppTheme.SAFE_EDGE) : 0;
  }
  private hudBottomInset(): number {
    return (this.isLandscape() || this.playerFull) ? this.bottomInset : 0;
  }

  private canDanmakuNow(): boolean {
    return this.filmId.trim().length > 0;
  }

  private toggleDanmaku(): void {
    if (!this.canDanmakuNow()) {
      return;
    }
    this.danmakuEnabled = !this.danmakuEnabled;
    try {
      AppToast.show(this.danmakuEnabled ? '已开启弹幕' : '已关闭弹幕');
    } catch (_e) {}
  }

  private openDanmakuSheet(): void {
    if (!this.canDanmakuNow()) {
      return;
    }
    if (this.danmakuSheetDialog) {
      this.danmakuSheetDialog.close();
      this.danmakuSheetDialog = null;
    }
    this.danmakuSheetDialog = new CustomDialogController({
      builder: DanmakuCandidateSheet({
        filmId: this.filmId,
        episode: this.episodeIndex + 1,
        isSplit: this.isLandscape() && !this.playerFull,
        onToggleEnabled: () => {
          this.toggleDanmaku();
        },
        onReload: () => {
          this.danmakuReloadToken += 1;
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      backgroundColor: Color.Transparent,
      maskColor: 'rgba(0, 0, 0, 0.45)',
      cancel: () => {
        this.danmakuSheetDialog = null;
      }
    });
    this.danmakuSheetDialog.open();
  }
  @Builder
  playTabItem(title: string, index: number) {
    Column() {
      Text(title)
        .fontSize(16).fontWeight(FontWeight.Bold)
        .fontColor(this.activeTab === index ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_MUTED)
      Column()
        .width(18).height(3).borderRadius(2).margin({ top: 6 })
        .backgroundColor(this.activeTab === index ? AppTheme.ACCENT : Color.Transparent)
    }
    .padding({ right: 20 })
    .onClick(() => { this.activeTab = index; })
  }

  @Builder
  playVideo() {
    VideoPlayer({
      videoUrl: this.playUrl,
      reloadToken: this.playToken,
      title: this.playTitle,
      poster: this.picture,
      initialTime: this.initialTime,
      showBack: true,
      isFull: this.playerFull,
      edgeHud: this.isLandscape(),
      pageActive: this.playerActive,
      hasPrev: this.hasPrev(),
      hasNext: this.hasNext(),
      filmId: this.playReady ? this.filmId : '',
      episode: this.episodeIndex + 1,
      filmTitle: this.name,
      danmakuReloadToken: this.danmakuReloadToken,
      onDanmakuStateChange: (state: DanmakuLoadState) => {
        this.danmakuStatusTone = state.status ? state.status.tone : DanmakuStatusTone.NONE;
        this.danmakuShortLabel = state.status ? state.status.shortLabel : '';
      },
      onOpenDanmakuSheet: () => {
        this.openDanmakuSheet();
      },
      castTrigger: this.castTrigger,
      topInset: this.hudTopInset(),
      leftInset: this.hudLeftInset(),
      rightInset: this.hudRightInset(),
      bottomInset: this.hudBottomInset(),
      onBack: () => {
        if (this.playerFull) this.setPlayerFull(false);
        else { try { this.getUIContext().getRouter().back(); } catch (_e) {} }
      },
      onCastStateChange: (casting: boolean) => {
        this.isCasting = casting;
      },
      onEnded: () => { if (this.settingAutoPlayNext && this.hasNext()) this.playNext(); },
      onPrev: () => this.playPrev(),
      onNext: () => this.playNext(),
      onFullscreenChange: (full: boolean, isPortrait?: boolean, isLandscape?: boolean) => {
        this.setPlayerFull(full, isPortrait === true, isLandscape === true);
      },
      onVideoSize: (width: number, height: number) => {
        if (width > 0 && height > 0) {
          this.frameRatio = width / height;
        }
      },
      onProgress: (current: number, duration: number) => {
        this.lastCurrentTime = current;
        this.lastDuration = duration;
        this.persistHistory(current, duration);
      }
    })
      .width('100%')
      .height((this.playerFull || this.isLandscape()) ? '100%' : undefined)
      .aspectRatio((this.playerFull || this.isLandscape()) ? undefined : 16 / 9)
  }

  @Builder
  playDetail() {
    PlayDetailPanel({
      filmId: this.filmId,
      picture: this.picture,
      name: this.name,
      subTitle: this.subTitle,
      actor: this.actor,
      sourceName: this.sourceName,
      plot: this.plot,
      descriptor: this.descriptor,
      sources: this.sources,
      playingSourceId: this.playingSourceId,
      viewingSourceId: this.viewingSourceId,
      episodeIndex: this.episodeIndex,
      isSplit: this.isLandscape() && !this.playerFull,
      bottomInset: this.bottomInset,
      canDanmaku: this.canDanmakuNow(),
      danmakuEnabled: this.danmakuEnabled,
      danmakuStatusTone: this.danmakuStatusTone,
      danmakuShortLabel: this.danmakuShortLabel,
      canCast: this.playUrl.trim().length > 0,
      isCasting: this.isCasting,
      related: this.related,
      relateLoading: this.relateLoading,
      relatedTitle: '相关推荐',
      onViewSource: (id: string) => { this.viewingSourceId = id; },
      onSelectEpisode: (sourceId: string, index: number) => { this.selectEpisode(sourceId, index); },
      onToggleDanmaku: () => { this.openDanmakuSheet(); },
      onCast: () => { this.castTrigger += 1; },
      onOpenRelated: (film: MovieBasicInfo) => { this.openRelated(film); },
      onViewAllRelated: () => { this.activeTab = 1; },
      isProbing: this.isProbing,
      probeStatusText: this.probeStatusText,
      probeBySourceId: this.probeBySourceId,
      probingSourceIds: this.probingSourceIds,
      preferredSourceId: this.preferredSourceId,
      onRetestPrefer: () => { this.startPreferProbe(); }
    })
  }

  @Builder
  relatedPane() {
    if (this.relateLoading) {
      LoadingView({ label: '加载相关推荐' })
    } else if (this.related.length === 0) {
      EmptyState({ title: '暂无相关推荐', subtitle: '换一部片子再看看', icon: $r('sys.symbol.film') })
    } else {
      FilmGrid({
        films: this.related,
        columns: this.isLandscape() ? 3 : Breakpoint.gridCols(this.widthBp),
        onClickFilm: (film: MovieBasicInfo) => this.openRelated(film)
      })
        .padding({ left: 12, right: 12, top: 4, bottom: Math.max(12, this.bottomInset) })
    }
  }

  @Builder
  sideTabs() {
    Row() {
      this.playTabItem('影视', 0)
      this.playTabItem('相关推荐', 1)
    }
    .width('100%')
    .height(44)
    .justifyContent(FlexAlign.Start)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 12 })

    Stack() {
      Column() { this.playDetail() }.width('100%').height('100%')
        .visibility(this.activeTab === 0 ? Visibility.Visible : Visibility.Hidden)
      if (this.activeTab === 1) {
        Column() { this.relatedPane() }.width('100%').height('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }
  @Builder
  playBody() {
    Row() {
      // 1. 左侧主区域 (所有模式下单例常驻播放器；竖屏或平板横屏时下方自适应内容)
      Column() {
        this.playVideo()

        // 竖屏非全屏：直接展示详情面板（隐藏顶部 Tab 栏以释放首屏空间）
        if (this.isPortrait() && !this.playerFull) {
          Column().width('100%').height(8).backgroundColor(AppTheme.BG_ELEVATED)
          Column() {
            this.playDetail()
          }
          .layoutWeight(1)
          .width('100%')
          .padding({
            left: this.leftInset,
            right: this.rightInset
          })
        }
      }
      .layoutWeight(1)
      .height('100%')
      .backgroundColor((this.playerFull || this.isLandscape()) ? '#000000' : AppTheme.BG)
      .padding({
        top: this.playerFull ? 0 : this.topInset,
        left: (!this.playerFull && this.isLandscape()) ? this.leftInset : 0
      })

      // 2. 右侧 iPad 专属全高侧边栏 (仅在 iPad 平板横屏且未全屏时出现)
      if (this.isLandscape() && !this.playerFull) {
        Column() {
          this.sideTabs()
        }
        .width(this.sidebarWidth())
        .height('100%')
        .backgroundColor(AppTheme.BG_ELEVATED)
        .border({ width: { left: 0.5 }, color: 'rgba(255, 255, 255, 0.10)' })
        .padding({
          top: this.topInset,
          right: this.rightInset
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.loading && !this.name) {
          LoadingView({ label: '正在打开播放页', fullHeight: true })
            .layoutWeight(1)
            .padding({
              top: this.topInset,
              bottom: this.bottomInset,
              left: this.leftInset,
              right: this.rightInset
            })
        } else if (this.errorText && !this.name) {
          EmptyState({ title: '当前内容无法播放', subtitle: this.errorText, icon: $r('sys.symbol.play_circle'), fullHeight: true })
            .layoutWeight(1)
            .padding({
              top: this.topInset,
              bottom: this.bottomInset,
              left: this.leftInset,
              right: this.rightInset
            })
        } else {
          this.playBody()
        }
      }
      .width('100%')
      .height('100%')
      .padding({
        top: 0,
        bottom: 0,
        left: 0,
        right: 0
      })
      .backgroundColor(this.playerFull ? '#000000' : AppTheme.BG)

      if (!this.playerFull && (this.loading && !this.name || this.errorText && !this.name)) {
        Row() {
          PlayerBackBtn({
            onTap: () => {
              try { this.getUIContext().getRouter().back(); } catch (_e) {}
            }
          })
        }
        .padding({
          left: Math.max(8, this.leftInset + 4),
          top: this.topInset + 4
        })
        .zIndex(9999)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.playerFull ? '#000000' : AppTheme.BG)
  }
}
