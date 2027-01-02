import {
  IjkMediaPlayer,
  OnPreparedListener,
  OnCompletionListener,
  OnErrorListener,
  OnVideoSizeChangedListener,
  OnBufferingUpdateListener,
  OnSeekCompleteListener,
  OnInfoListener,
  VideoCodecMode,
} from '@ohos/ijkplayer';
import { PlayerSpeed } from './PlayerSpeed';
import { PlayerPlayableUrl } from './PlayerPlayableUrl';
import { ServerConfigManager } from '../../services/ServerConfigManager';

export class PlayerAvListener {
  onPrepared: (duration: number) => void = (_duration: number) => {};
  onStart: () => void = () => {};
  onPause: () => void = () => {};
  onTime: (time: number) => void = (_time: number) => {};
  onFinish: () => void = () => {};
  onError: (detail?: string) => void = (_detail?: string) => {};
  onAdFilterFallback: () => void = () => {};
  onAdFiltered: (message: string) => void = (_message: string) => {};
  onSeeked: (timeSec: number, seq: number) => void = (_timeSec: number, _seq: number) => {};
  onBuffer: (buffered: number) => void = (_buffered: number) => {};
  onStalled: (stalled: boolean) => void = (_stalled: boolean) => {};
  onMediaAdvancing: (advancing: boolean) => void = (_advancing: boolean) => {};
  onVideoSize: (width: number, height: number) => void = (_width: number, _height: number) => {};
}

/**
 * 基于 ijkplayer (FFmpeg 内核) 的高性能音视频播放驱动
 */
export class PlayerAv {
  static readonly MS_PER_SEC: number = 1000;
  static readonly STALL_THRESHOLD_MS: number = 2000;
  static readonly ADVANCING_PAUSE_MS: number = 500;
  static readonly EOF_STALL_GUARD_MS: number = 300;

  readonly listener: PlayerAvListener = new PlayerAvListener();
  private ijk: IjkMediaPlayer | undefined = undefined;
  private xContext: object | undefined = undefined;
  private surfaceId: string = '';
  private url: string = '';
  private gen: number = 0;
  private speedIndex: number = PlayerSpeed.DEFAULT_INDEX;
  private muted: boolean = false;
  private seekGen: number = 0;
  private progressTimer: number = -1;
  private pendingUrl: string = '';
  private pendingGen: number = 0;
  private filteredOrigin: string = '';
  private filterFallbackTried: boolean = false;
  private userPaused: boolean = false;
  private lastProgressMs: number = -1;
  private lastProgressAdvanceAt: number = 0;
  private stallEmitted: boolean = false;
  private advancingEmitted: boolean = false;

  setXComponentContext(context: object, surfaceId: string): void {
    console.info(`[PlayerAv] setXComponentContext: ${surfaceId}`);
    this.xContext = context;
    this.surfaceId = surfaceId;
    if (this.pendingUrl) {
      const url = this.pendingUrl;
      const gen = this.pendingGen;
      this.pendingUrl = '';
      this.pendingGen = 0;
      this.startPlayInternal(url, gen);
    }
  }

  setSpeedIndex(index: number): void {
    this.speedIndex = index;
    this.applySpeed();
  }

  setMuted(muted: boolean): void {
    this.muted = muted;
    this.applyVolume();
  }

  setScaleMode(_mode: number): void {
    // 画面比例由 PlayerVideoLayer 外层容器与 XComponent 布局自适应控制
  }

  getVideoWidth(): number {
    return this.ijk ? this.ijk.getVideoWidth() : 0;
  }

  getVideoHeight(): number {
    return this.ijk ? this.ijk.getVideoHeight() : 0;
  }
  async open(url: string, allowAdFilter: boolean = true): Promise<void> {
    const gen = ++this.gen;
    this.userPaused = false;
    this.resetProgressWatch(true);
    if (allowAdFilter) {
      this.filterFallbackTried = false;
      this.filteredOrigin = '';
    }
    console.info(`[PlayerAv] ijkplayer 开始打开: ${url}`);
    this.stopProgressTimer();
    this.pendingUrl = '';
    this.pendingGen = 0;
    await this.resetPlayer();
    if (gen !== this.gen || !url) {
      return;
    }

    const prepared = await PlayerPlayableUrl.preparePlayableSource(url, allowAdFilter);
    if (gen !== this.gen) {
      return;
    }
    const playable = prepared.playUrl;
    if (prepared.fallbackUrl.length > 0) {
      this.filteredOrigin = prepared.fallbackUrl;
      this.notifyCleanSummary(gen, playable);
    }
    this.url = playable;

    // 若 XComponent 尚未完成 onLoad，暂存等待 onLoad 触发
    if (!this.xContext || !this.surfaceId) {
      console.info(`[PlayerAv] xComponentContext 尚未就绪，暂存播放地址等待加载: ${PlayerAv.logTarget(playable)}`);
      this.pendingUrl = playable;
      this.pendingGen = gen;
      return;
    }

    await this.startPlayInternal(playable, gen);
  }

  private notifyCleanSummary(gen: number, cleanUrl: string): void {
    PlayerPlayableUrl.readCleanSummary(cleanUrl).then((summary: string) => {
      if (gen !== this.gen || summary.length === 0 || this.filterFallbackTried) {
        return;
      }
      this.listener.onAdFiltered(summary);
    });
  }

  private static logTarget(url: string): string {
    const at = url.indexOf('/hls/clean');
    if (at < 0) {
      return url;
    }
    const q = url.indexOf('?', at);
    return q >= 0 ? url.substring(0, q) : url;
  }

  private async startPlayInternal(playable: string, gen: number): Promise<void> {
    if (gen !== this.gen || !playable || !this.xContext || !this.surfaceId) {
      return;
    }
    try {
      console.info(`[PlayerAv] startPlayInternal: ${PlayerAv.logTarget(playable)}, surfaceId: ${this.surfaceId}`);
      const ijk = IjkMediaPlayer.getInstance();
      this.ijk = ijk;
      ijk.setDebug(false);

      // 1. 绑定 XComponent 上下文并指定 SURFACE 硬件渲染模式（核心！必须为 SURFACE 才能渲染画面）
      ijk.setContext(this.xContext, this.surfaceId);
      ijk.native_setup(VideoCodecMode.SURFACE);
      // 2. 配置 FFmpeg / ijkplayer 选项
      // 禁用强制硬件硬解，启用软件解码与标准 YUV420P 输出，确保在虚拟机(无物理 VPU 硬解)与真机上 100% 渲染视频画面，绝不黑屏！
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "mediacodec-all-videos", "0");
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "auto-mediacodec", "0");
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "overlay-format", "808596553");
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "opensles", "1");   // 音频驱动
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "soundtouch", "1"); // 倍速变调补偿
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, "framedrop", "1");  // 丢帧保同步
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, "reconnect", "1");  // 网络断线重连
      // 放开 HLS 分片后缀校验；伪装图片头分片由 HlsStripProxy 在端侧剥离
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, "allowed_extensions", "ALL");
      // 云端清洗含上游拉取和 TS 探测，首包可能超过普通 15s
      const timeoutUs = this.filteredOrigin.length > 0 ? "25000000" : "15000000";
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, "timeout", timeoutUs);
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, "dns_cache_clear", "1");
      // 与测速端保持一致的 User-Agent，避免部分源拦截自定义 UA
      ijk.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, "user_agent", "Mozilla/5.0 (Mobile; OpenHarmony)");

      // 3. 绑定事件监听
      this.bindListeners(ijk, gen);

      // 4. 设置播放源并预加载（同源清洗地址自动附带登录 Cookie）
      ijk.setDataSource(playable);
      const authHeaders = ServerConfigManager.getInstance().authHeadersForUrl(playable);
      if (authHeaders['Cookie']) {
        const headerMap = new Map<string, string>();
        headerMap.set('Cookie', authHeaders['Cookie']);
        ijk.setDataSourceHeader(headerMap);
      }
      ijk.setMessageListener();
      ijk.prepareAsync();
    } catch (err) {
      console.error(`[PlayerAv] startPlayInternal 异常: ${JSON.stringify(err)}`);
      if (gen === this.gen) {
        if (this.tryAdFilterFallback()) {
          return;
        }
        const msg = err instanceof Error ? (err.message || String(err)) : String(err);
        this.listener.onError(msg || 'ijkplayer open error');
      }
    }
  }

  tryAdFilterFallback(): boolean {
    if (this.filteredOrigin.length === 0 || this.filterFallbackTried) {
      return false;
    }
    const origin = this.filteredOrigin;
    this.filteredOrigin = '';
    this.filterFallbackTried = true;
    this.listener.onAdFilterFallback();
    this.open(origin, false);
    return true;
  }

  play(): void {
    const ijk = this.ijk;
    if (ijk) {
      console.info(`[PlayerAv] ijkplayer.start()`);
      try {
        this.userPaused = false;
        this.resetProgressWatch(true);
        this.lastProgressAdvanceAt = Date.now();
        ijk.start();
        this.startProgressTimer();
        this.listener.onStart();
      } catch (err) {
        console.error(`[PlayerAv] ijk.start 失败: ${JSON.stringify(err)}`);
      }
    }
  }

  pause(): void {
    const ijk = this.ijk;
    if (ijk) {
      console.info(`[PlayerAv] ijkplayer.pause()`);
      try {
        this.userPaused = true;
        ijk.pause();
        this.stopProgressTimer();
        this.resetProgressWatch(true);
        this.listener.onPause();
      } catch (err) {
        console.error(`[PlayerAv] ijk.pause 失败: ${JSON.stringify(err)}`);
      }
    }
  }

  seek(timeSec: number): number {
    const ijk = this.ijk;
    if (!ijk) {
      return 0;
    }
    const targetMs = Math.max(0, Math.floor(timeSec * PlayerAv.MS_PER_SEC));
    const seq = ++this.seekGen;
    console.info(`[PlayerAv] ijkplayer.seekTo(${timeSec}s / ${targetMs}ms) seq=${seq}`);
    this.resetProgressWatch(false);
    this.lastProgressAdvanceAt = Date.now();
    try {
      ijk.seekTo(targetMs.toString());
      return seq;
    } catch (e) {
      console.error(`[PlayerAv] ijkplayer.seekTo 异常: ${JSON.stringify(e)}`);
      return 0;
    }
  }

  abandonSeeksUpTo(_seq: number): void {
  }

  async release(): Promise<void> {
    this.gen++;
    this.url = '';
    this.pendingUrl = '';
    this.stopProgressTimer();
    await this.resetPlayer(true);
  }

  private bindListeners(ijk: IjkMediaPlayer, gen: number): void {
    const onPrepared: OnPreparedListener = {
      onPrepared: () => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        const durMs = ijk.getDuration();
        const duration = durMs > 0 ? durMs / PlayerAv.MS_PER_SEC : 0;
        console.info(`[PlayerAv] ijkplayer prepared! duration: ${duration}s`);
        this.applyVolume();
        this.applySpeed();
        const w = ijk.getVideoWidth();
        const h = ijk.getVideoHeight();
        if (w > 0 && h > 0) {
          this.listener.onVideoSize(w, h);
        }
        this.listener.onPrepared(duration);
      }
    };
    ijk.setOnPreparedListener(onPrepared);

    const onCompletion: OnCompletionListener = {
      onCompletion: () => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        console.info(`[PlayerAv] ijkplayer 播放完成`);
        this.stopProgressTimer();
        this.resetProgressWatch(true);
        this.listener.onFinish();
      }
    };
    ijk.setOnCompletionListener(onCompletion);

    const onError: OnErrorListener = {
      onError: (what: number, extra: number) => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        console.error(`[PlayerAv] ijkplayer onError: what=${what}, extra=${extra}`);
        this.stopProgressTimer();
        this.resetProgressWatch(true);
        if (this.tryAdFilterFallback()) {
          return;
        }
        this.listener.onError(`播放异常 (${what}, ${extra})`);
      }
    };
    ijk.setOnErrorListener(onError);

    const onVideoSize: OnVideoSizeChangedListener = {
      onVideoSizeChanged: (width: number, height: number) => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        if (width > 0 && height > 0) {
          this.listener.onVideoSize(width, height);
        }
      }
    };
    ijk.setOnVideoSizeChangedListener(onVideoSize);

    const onBuffer: OnBufferingUpdateListener = {
      onBufferingUpdate: (percent: number) => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        this.listener.onBuffer(percent);
      }
    };
    ijk.setOnBufferingUpdateListener(onBuffer);

    const onSeek: OnSeekCompleteListener = {
      onSeekComplete: () => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        const curMs = ijk.getCurrentPosition();
        this.lastProgressMs = curMs >= 0 ? curMs : -1;
        this.lastProgressAdvanceAt = Date.now();
        const curSec = curMs > 0 ? curMs / PlayerAv.MS_PER_SEC : 0;
        this.listener.onSeeked(curSec, this.seekGen);
      }
    };
    ijk.setOnSeekCompleteListener(onSeek);

    const onInfo: OnInfoListener = {
      onInfo: (what: number, _extra: number) => {
        if (gen !== this.gen || this.ijk !== ijk) return;
        if (what === 701) {
          this.lastProgressAdvanceAt = Date.now();
          this.emitAdvancing(false);
          this.emitStalled(true);
        } else if (what === 702 || what === 3) {
          // 重置卡顿计时；若后续进度仍未推进，轮询看门狗会再次切回 stalled
          this.lastProgressAdvanceAt = Date.now();
          this.emitStalled(false);
        }
      }
    };
    ijk.setOnInfoListener(onInfo);
  }

  private emitStalled(stalled: boolean): void {
    if (this.stallEmitted === stalled) {
      return;
    }
    this.stallEmitted = stalled;
    this.listener.onStalled(stalled);
  }

  private emitAdvancing(advancing: boolean): void {
    if (this.advancingEmitted === advancing) {
      return;
    }
    this.advancingEmitted = advancing;
    this.listener.onMediaAdvancing(advancing);
  }

  private resetProgressWatch(clearStall: boolean): void {
    this.lastProgressMs = -1;
    this.lastProgressAdvanceAt = 0;
    this.emitAdvancing(false);
    if (clearStall) {
      this.emitStalled(false);
    }
  }

  private startProgressTimer(): void {
    this.stopProgressTimer();
    this.progressTimer = setInterval(() => {
      const ijk = this.ijk;
      if (!ijk) {
        return;
      }
      const now = Date.now();
      const playing = ijk.isPlaying();
      const curMs = ijk.getCurrentPosition();
      const durMs = ijk.getDuration();
      // 只要播放位置发生实际变化（含 seek 回退或 HLS discontinuity 时间戳重置），即视为正常推进
      const advanced = playing && curMs >= 0 && (this.lastProgressMs < 0 ? curMs > 0 : curMs !== this.lastProgressMs);
      if (advanced) {
        this.lastProgressMs = curMs;
        this.lastProgressAdvanceAt = now;
        this.emitStalled(false);
        this.emitAdvancing(true);
      } else if (!this.userPaused) {
        const nearEof = durMs > 0 && curMs >= durMs - PlayerAv.EOF_STALL_GUARD_MS;
        if (!playing) {
          this.emitAdvancing(false);
        }
        if (!nearEof) {
          if (this.lastProgressAdvanceAt <= 0) {
            this.lastProgressAdvanceAt = now;
          } else {
            const idleMs = now - this.lastProgressAdvanceAt;
            if (idleMs >= PlayerAv.ADVANCING_PAUSE_MS) {
              this.emitAdvancing(false);
            }
            if (idleMs >= PlayerAv.STALL_THRESHOLD_MS) {
              this.emitStalled(true);
            }
          }
        }
      } else {
        this.emitAdvancing(false);
      }
      if (playing) {
        const curSec = curMs > 0 ? curMs / PlayerAv.MS_PER_SEC : 0;
        this.listener.onTime(curSec);
      }
    }, 250);
  }

  private stopProgressTimer(): void {
    if (this.progressTimer !== -1) {
      clearInterval(this.progressTimer);
      this.progressTimer = -1;
    }
  }

  private applySpeed(): void {
    const ijk = this.ijk;
    if (!ijk) return;
    try {
      const rate = PlayerSpeed.of(this.speedIndex);
      ijk.setSpeed(rate.toString());
    } catch (_e) {}
  }

  private applyVolume(): void {
    const ijk = this.ijk;
    if (!ijk) return;
    try {
      const vol = this.muted ? "0" : "1";
      ijk.setVolume(vol, vol);
    } catch (_e) {}
  }

  private async resetPlayer(fullRelease: boolean = false): Promise<void> {
    const ijk = this.ijk;
    this.ijk = undefined;
    if (!ijk) return;
    try {
      ijk.stop();
      ijk.reset();
      if (fullRelease) {
        ijk.release();
      }
    } catch (_err) {}
  }
}
