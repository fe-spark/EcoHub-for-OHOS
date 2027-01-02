import { DanmakuLoadResult, FilmApi } from '../../api/FilmApi';
import { DanmakuComment, DanmakuMeta } from '../../types/FilmModels';
import { DanmakuSelectionManager } from '../../services/DanmakuSelectionManager';
import {
  DANMAKU_LOADING_STATUS,
  DanmakuAnimeRef,
  DanmakuLoadState,
  buildDanmakuErrorMeta,
  danmakuLoadedStatus,
  danmakuRequestFailedStatus
} from './DanmakuStatus';
import { AppSettingsManager } from '../../services/AppSettingsManager';
import { DanmakuEngine, DanmakuEngineConfig, DanmakuSlot } from './DanmakuEngine';
import { DanmakuSlotView } from './DanmakuRenderer';

/**
 * 弹幕渲染层（RenderService 硬件合成版）：
 * - 固定槽位池复用原生 Text 节点，移动由 animateTo(Curve.Linear) + translate 硬件驱动
 * - 仅用 120ms 低频调度器管理进场与退场，飞行期间主线程 0 重绘、0 fillText、0 Canvas 分配
 */
@Component
export struct PlayerDanmakuLayer {
  private static readonly SCHEDULER_INTERVAL_MS: number = 48;
  private static readonly LAYOUT_REFLOW_DEBOUNCE_MS: number = 120;
  private static readonly SEEK_DEBOUNCE_MS: number = 250;

  @Prop @Watch('reload') filmId: string = '';
  @Prop @Watch('reload') episode: number = 1;
  @Prop @Watch('reload') filmTitle: string = '';
  @Prop @Watch('reload') reloadToken: number = 0;
  @Prop @Watch('onClock') currentTime: number = 0;
  @Prop @Watch('onPlayingChange') playing: boolean = false;
  @Prop @Watch('onVisibleChange') visible: boolean = true;
  @Prop @Watch('onPlaybackSpeedChange') playbackSpeed: number = 1.0;
  @Prop @Watch('onLayoutChange') isFull: boolean = false;
  @Prop @Watch('onLayoutChange') topInset: number = 0;
  @Prop @Watch('onLayoutChange') bottomInset: number = 0;
  /** 完整弹幕状态快照变化（包含服务端 meta、候选列表及手动选片标记） */
  onLoadState?: (state: DanmakuLoadState) => void;

  @StorageLink('SETTING_DANMAKU_OPACITY') private cfgOpacity: number = AppSettingsManager.DEFAULT_DANMAKU_OPACITY;
  @StorageLink('SETTING_DANMAKU_FONT_SIZE') @Watch('onLayoutChange') private cfgFontSize: number = AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE;
  @StorageLink('SETTING_DANMAKU_SPEED') @Watch('onSpeedConfigChange') private cfgSpeedSec: number = AppSettingsManager.DEFAULT_DANMAKU_SPEED;
  @StorageLink('SETTING_DANMAKU_AREA') @Watch('onLayoutChange') private cfgAreaRatio: number = AppSettingsManager.DEFAULT_DANMAKU_AREA;
  @StorageLink('SETTING_DANMAKU_MODES') private cfgModesMask: number = AppSettingsManager.DEFAULT_DANMAKU_MODES;
  private lastSpeedSec: number = AppSettingsManager.DEFAULT_DANMAKU_SPEED;

  private engine: DanmakuEngine = new DanmakuEngine();
  private schedulerTimer: number = -1;
  private layoutTimer: number = -1;
  private seekTimer: number = -1;
  private lastTickMs: number = 0;
  private hasPendingSeek: boolean = false;
  private pendingSeekTime: number = 0;

  private loadKey: string = '';
  private gen: number = 0;
  private lastFilmId: string = '';
  private lastMeta: DanmakuMeta | null = null;
  private lastHadSelection: boolean = false;

  aboutToAppear(): void {
    this.engine.currentVideoTime = this.currentTime;
    this.reload();
  }

  aboutToDisappear(): void {
    this.gen++;
    this.clearLayoutTimer();
    this.clearSeekTimer();
    this.stopScheduler();
    this.engine.clearAll();
  }

  private clearSeekTimer(): void {
    if (this.seekTimer !== -1) {
      clearTimeout(this.seekTimer);
      this.seekTimer = -1;
    }
  }

  /** 对 Seek / 快进快退 / 连续进度跳变做防抖合并，且仅在真实播放态执行重排 */
  private scheduleSeek(targetTime: number): void {
    this.pendingSeekTime = targetTime;
    this.hasPendingSeek = true;
    this.clearSeekTimer();
    if (!this.visible || !this.playing) {
      return;
    }
    this.seekTimer = setTimeout(() => {
      this.seekTimer = -1;
      if (!this.visible || !this.playing || !this.hasPendingSeek) {
        return;
      }
      this.hasPendingSeek = false;
      this.engine.currentVideoTime = this.pendingSeekTime;
      this.handleSeek(this.pendingSeekTime);
    }, PlayerDanmakuLayer.SEEK_DEBOUNCE_MS);
  }

  private clearLayoutTimer(): void {
    if (this.layoutTimer !== -1) {
      clearTimeout(this.layoutTimer);
      this.layoutTimer = -1;
    }
  }

  private engineConfig(): DanmakuEngineConfig {
    return {
      baseFontSize: this.cfgFontSize >= 11 && this.cfgFontSize <= 20
        ? this.cfgFontSize
        : DanmakuEngine.FONT_SIZE_VP,
      scrollDurationSec: this.cfgSpeedSec > 0 ? this.cfgSpeedSec : DanmakuEngine.SCROLL_DURATION,
      areaRatio: this.cfgAreaRatio,
      modesMask: this.cfgModesMask,
      opacity: this.cfgOpacity,
      topInset: this.topInset,
      bottomInset: this.bottomInset
    };
  }

  private onVisibleChange(): void {
    if (!this.visible) {
      this.clearSeekTimer();
      this.stopScheduler();
      this.engine.releaseAllSlots();
      return;
    }
    if (this.hasPendingSeek) {
      if (this.playing) {
        this.scheduleSeek(this.pendingSeekTime);
      }
      return;
    }
    this.handleSeek(this.engine.currentVideoTime);
    this.syncSchedulerState();
  }

  private onPlayingChange(): void {
    if (this.visible && this.playing) {
      if (this.hasPendingSeek) {
        this.scheduleSeek(this.pendingSeekTime);
      } else {
        this.engine.resumeAll(this.playbackSpeed);
      }
      this.syncSchedulerState();
    } else {
      this.clearSeekTimer();
      const extraDt = this.lastTickMs > 0 ? Math.min(0.25, (Date.now() - this.lastTickMs) / 1000.0) : 0;
      this.stopScheduler();
      this.engine.freezeAll(extraDt, this.playbackSpeed);
    }
  }

  private onPlaybackSpeedChange(): void {
    if (this.visible && this.playing) {
      const extraDt = this.lastTickMs > 0 ? Math.min(0.25, (Date.now() - this.lastTickMs) / 1000.0) : 0;
      if (extraDt > 0) {
        this.lastTickMs = Date.now();
        this.engine.advanceLogicPositions(extraDt, this.playbackSpeed);
      }
      this.engine.resumeAll(this.playbackSpeed);
    }
  }

  private onClock(): void {
    const baseTime = this.hasPendingSeek ? this.pendingSeekTime : this.engine.currentVideoTime;
    const drift = this.currentTime - baseTime;
    if (Math.abs(drift) > 2.0) {
      this.scheduleSeek(this.currentTime);
    } else if (Math.abs(drift) > 0.4) {
      if (this.hasPendingSeek) {
        this.pendingSeekTime = this.currentTime;
      } else {
        this.engine.currentVideoTime = this.currentTime;
      }
    }
  }

  private onLayoutChange(): void {
    if (this.engine.viewWidth <= 0 || this.engine.viewHeight <= 0) {
      return;
    }
    this.scheduleLayoutReflow();
  }

  /**
   * 切换/退出全屏时 isFull、安全区与 onAreaChange 会连续触发多次：
   * 先停止调度并释放旧尺寸槽位，等布局动画稳定后仅执行一次 handleSeek 回填。
   */
  private scheduleLayoutReflow(): void {
    this.stopScheduler();
    this.engine.releaseAllSlots();
    this.clearLayoutTimer();
    this.layoutTimer = setTimeout(() => {
      this.layoutTimer = -1;
      if (this.engine.viewWidth <= 0 || this.engine.viewHeight <= 0) {
        return;
      }
      this.handleSeek(this.engine.currentVideoTime);
      this.syncSchedulerState();
    }, PlayerDanmakuLayer.LAYOUT_REFLOW_DEBOUNCE_MS);
  }

  private onSpeedConfigChange(): void {
    const nextSec = this.cfgSpeedSec > 0 ? this.cfgSpeedSec : DanmakuEngine.SCROLL_DURATION;
    const prevSec = this.lastSpeedSec > 0 ? this.lastSpeedSec : nextSec;
    this.lastSpeedSec = nextSec;
    if (Math.abs(nextSec - prevSec) > 0.01) {
      this.engine.applySpeedRatio(prevSec / nextSec, this.visible && this.playing, this.playbackSpeed);
    }
  }

  private static cleanTitle(raw: string): string {
    let s = (raw || '').trim();
    const dotIdx = s.indexOf('·');
    if (dotIdx > 0) {
      s = s.substring(0, dotIdx).trim();
    }
    return s;
  }

  private reload(): void {
    void this.loadDanmakuAsync();
  }

  private async loadDanmakuAsync(): Promise<void> {
    if (!this.filmId || this.filmId.trim().length === 0) {
      this.gen++;
      this.loadKey = '';
      this.lastFilmId = '';
      this.lastMeta = null;
      this.lastHadSelection = false;
      this.hasPendingSeek = false;
      this.clearSeekTimer();
      this.engine.clearAll();
      this.stopScheduler();
      this.emitLoadState({
        loading: false,
        loadingTarget: null,
        hasManualSelection: false,
        meta: null,
        status: null
      });
      return;
    }

    const reqFilmId = this.filmId;
    const reqEpisode = this.episode > 0 ? this.episode : 1;
    const title = PlayerDanmakuLayer.cleanTitle(this.filmTitle);
    const key = `${reqFilmId}_${reqEpisode}_${this.reloadToken}_${title}`;
    if (key === this.loadKey) {
      return;
    }
    this.loadKey = key;
    const token = ++this.gen;

    this.engine.clearAll();

    const sameFilm = this.lastFilmId === reqFilmId;
    this.lastFilmId = reqFilmId;
    if (!sameFilm) {
      this.lastMeta = null;
      this.lastHadSelection = false;
    }
    const prevMeta = this.lastMeta;
    const selection = await DanmakuSelectionManager.load(reqFilmId);
    if (token !== this.gen) {
      return;
    }

    const loadingTarget: DanmakuAnimeRef | null = selection
      ? { animeId: selection.animeId, animeTitle: selection.animeTitle }
      : (!this.lastHadSelection && prevMeta && ((prevMeta.matchedAnimeId || 0) > 0 || (prevMeta.matchedAnime || '') !== ''))
        ? { animeId: prevMeta.matchedAnimeId || 0, animeTitle: prevMeta.matchedAnime || '' }
        : null;
    this.lastHadSelection = selection !== null;

    this.emitLoadState({
      loading: true,
      loadingTarget: loadingTarget,
      hasManualSelection: this.lastHadSelection,
      meta: prevMeta,
      status: DANMAKU_LOADING_STATUS
    });

    try {
      const res: DanmakuLoadResult = await FilmApi.getDanmaku(
        reqFilmId,
        reqEpisode,
        title,
        selection ? selection.animeId : 0,
        selection ? selection.animeTitle : ''
      );
      if (token !== this.gen) {
        return;
      }
      const list = res.list;
      this.lastMeta = res.meta;
      const status = danmakuLoadedStatus(list.length, res.meta);
      this.emitLoadState({
        loading: false,
        loadingTarget: null,
        hasManualSelection: this.lastHadSelection,
        meta: res.meta,
        status: status
      });
      if (list.length === 0) {
        return;
      }
      list.sort((a: DanmakuComment, b: DanmakuComment) => a.time - b.time);
      this.engine.allComments = list;
      if (this.visible && this.playing) {
        this.hasPendingSeek = false;
        this.handleSeek(this.engine.currentVideoTime);
        this.syncSchedulerState();
      } else {
        this.pendingSeekTime = this.currentTime > 0 ? this.currentTime : this.engine.currentVideoTime;
        this.hasPendingSeek = true;
      }
    } catch (err) {
      if (token !== this.gen) {
        return;
      }
      const msg = err instanceof Error ? err.message : '';
      console.error(`[DanmakuLayer] 弹幕加载失败: ${msg || JSON.stringify(err)}`);
      const errMeta = buildDanmakuErrorMeta(msg, prevMeta, loadingTarget);
      this.lastMeta = errMeta;
      this.emitLoadState({
        loading: false,
        loadingTarget: null,
        hasManualSelection: this.lastHadSelection,
        meta: errMeta,
        status: danmakuRequestFailedStatus(msg)
      });
    }
  }

  private emitLoadState(state: DanmakuLoadState): void {
    if (this.onLoadState) {
      this.onLoadState(state);
    }
  }

  private handleSeek(seekTime: number): void {
    this.engine.handleSeek(seekTime, this.playing, this.playbackSpeed, this.visible, this.engineConfig());
  }

  private onSchedulerTick(): void {
    if (!this.visible || !this.playing) {
      return;
    }
    const now = Date.now();
    if (this.lastTickMs === 0) {
      this.lastTickMs = now;
      return;
    }
    const rawDt = (now - this.lastTickMs) / 1000.0;
    this.lastTickMs = now;
    if (rawDt <= 0) {
      return;
    }
    const dt = Math.min(0.25, rawDt);
    this.engine.tick(dt, this.playbackSpeed, this.playing, this.visible, this.engineConfig());
  }

  private syncSchedulerState(): void {
    if (this.visible && this.playing) {
      if (this.schedulerTimer === -1) {
        this.lastTickMs = Date.now();
        this.schedulerTimer = setInterval(() => {
          this.onSchedulerTick();
        }, PlayerDanmakuLayer.SCHEDULER_INTERVAL_MS);
      }
    } else {
      this.stopScheduler();
    }
  }

  private stopScheduler(): void {
    if (this.schedulerTimer !== -1) {
      clearInterval(this.schedulerTimer);
      this.schedulerTimer = -1;
    }
    this.lastTickMs = 0;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.engine.slots, (slot: DanmakuSlot) => {
        DanmakuSlotView({
          slot: slot,
          modesMask: this.cfgModesMask
        })
      }, (slot: DanmakuSlot) => `${slot.id}`)
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .opacity(Math.min(1.0, Math.max(0.1, this.cfgOpacity)))
    .hitTestBehavior(HitTestMode.None)
    .visibility(this.visible ? Visibility.Visible : Visibility.None)
    .onAreaChange((_old: Area, area: Area) => {
      const w = Number(area.width);
      const h = Number(area.height);
      if (w <= 0 || h <= 0) {
        return;
      }
      const changed = Math.abs(w - this.engine.viewWidth) >= 2 || Math.abs(h - this.engine.viewHeight) >= 2;
      if (!changed) {
        return;
      }
      const wasZero = this.engine.viewWidth <= 0 || this.engine.viewHeight <= 0;
      this.engine.viewWidth = w;
      this.engine.viewHeight = h;
      if (wasZero) {
        this.handleSeek(this.engine.currentVideoTime);
        this.syncSchedulerState();
      } else {
        this.scheduleLayoutReflow();
      }
    })
  }
}
