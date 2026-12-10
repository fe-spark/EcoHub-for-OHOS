import { AnimatorResult } from '@kit.ArkUI';
import { DanmakuLoadResult, FilmApi } from '../../api/FilmApi';
import { DanmakuComment, DanmakuMeta } from '../../types/FilmModels';
import { DanmakuSelectionManager } from '../../services/DanmakuSelectionManager';
import {
  DANMAKU_LOADING_STATUS,
  DanmakuAnimeRef,
  DanmakuLoadState,
  DanmakuStatus,
  buildDanmakuErrorMeta,
  danmakuLoadedStatus,
  danmakuRequestFailedStatus
} from './DanmakuStatus';
import { ServerCompat } from '../../services/ServerCompat';
import { AppSettingsManager } from '../../services/AppSettingsManager';
import {
  DanmakuParallaxTarget,
  createDanmakuSprite,
  danmakuDepthAlpha,
  danmakuDepthLayer,
  danmakuFontScale,
  danmakuLayerRank,
  drawDanmakuBorder,
  findParallaxScrollY,
  parallaxSpeedFactor
} from './DanmakuParallax';

export class ActiveDanmaku implements DanmakuParallaxTarget {
  text: string = '';
  color: string = '#FFFFFF';
  shadow: string = 'rgba(0, 0, 0, 0.75)';
  border: boolean = false; // 高亮弹幕：加粗 + 圆角边框
  mode: number = 0; // 0: 滚动, 1: 顶部固定, 2: 底部固定
  time: number = 0; // 秒
  lane: number = 0; // 滚动：视差层号；固定：固定行序号
  layer: number = 1; // 视差景深层 0..3
  row: number = 0; // 固定弹幕行序号
  rowSpan: number = 1;
  fontSize: number = 14; // vp
  alpha: number = 1.0; // 近实远虚透明度
  rank: number = 0; // 绘制层序：白色(0) < 彩色(1) < 高亮框(2)
  width: number = 0; // vp
  height: number = 18; // vp
  x: number = 0; // vp
  y: number = 0; // vp
  speed: number = 0; // vp / 秒
  remainSec: number = 0;
  sprite: ImageBitmap | null = null;
  spritePad: number = 0;
  spriteW: number = 0;
  spriteH: number = 0;
}

class LanePick {
  lane: number = -1;
  row: number = 0;
  y: number = 0;
}

/**
 * 弹幕渲染层，与 Web 端 `danmakuParallax.ts` / Android `player_danmaku_layer.dart` 对齐：
 * - 四档错落字号 + 近快远慢视差速度 + 近实远虚透明层次 + 垂直错位
 * - 同视差层内防重叠与防追尾，跨层自由交错并按景深绘制排序（保密度且有层次）
 */
@Component
export struct PlayerDanmakuLayer {
  private static readonly FONT_SIZE_VP: number = 14; // 字号 14 vp
  private static readonly SHADOW_EXTENT: number = 2; // 阴影偏移 1 + 模糊 2，上下各溢出约 2vp
  private static readonly BORDER_EXTENT: number = 2; // 高亮圆角框比文字上下各多出 2vp
  private static readonly ROW_GAP: number = 2; // 相邻两行之间额外留白
  private static readonly SCROLL_DURATION: number = 7.0; // 滚动横屏基准时间 7 秒
  private static readonly FIXED_DURATION: number = 4.0; // 固定弹幕停留 4 秒
  private static readonly LANE_GAP: number = 20; // 同一行前后两条弹幕最小间距 vp
  private static readonly MAX_WAIT_SEC: number = 2.0; // 行满时最多排队等待的视频时长
  private static readonly CATCH_UP_WINDOW: number = 2.0; // 时钟对齐跳跃后仍补发的最大滞后
  private static readonly MAX_PENDING: number = 300;
  private static readonly MAX_SPAWN_PER_TICK: number = 16;
  private static readonly TOP_PAD: number = 6;
  private static readonly BOTTOM_PAD: number = 8;
  private static readonly BORDER_PAD: number = 4;

  @Prop @Watch('reload') filmId: string = '';
  @Prop @Watch('reload') episode: number = 1;
  @Prop @Watch('reload') filmTitle: string = '';
  @Prop @Watch('reload') reloadToken: number = 0;
  @Prop @Watch('onClock') currentTime: number = 0;
  @Prop @Watch('onPlaying') playing: boolean = false;
  @Prop @Watch('onVisibleChange') visible: boolean = true;
  @Prop playbackSpeed: number = 1.0;
  @Prop @Watch('onLayoutChange') isFull: boolean = false;
  @Prop @Watch('onLayoutChange') topInset: number = 0;
  @Prop @Watch('onLayoutChange') bottomInset: number = 0;
  /** 完整弹幕状态快照变化（包含服务端 meta、候选列表及手动选片标记） */
  onLoadState?: (state: DanmakuLoadState) => void;

  @StorageLink('SETTING_DANMAKU_OPACITY') @Watch('onOpacityConfigChange') private cfgOpacity: number = AppSettingsManager.DEFAULT_DANMAKU_OPACITY;
  @StorageLink('SETTING_DANMAKU_FONT_SIZE') @Watch('onFontSizeConfigChange') private cfgFontSize: number = AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE;
  @StorageLink('SETTING_DANMAKU_SPEED') @Watch('onSpeedConfigChange') private cfgSpeedSec: number = AppSettingsManager.DEFAULT_DANMAKU_SPEED;
  @StorageLink('SETTING_DANMAKU_AREA') @Watch('onLayoutChange') private cfgAreaRatio: number = AppSettingsManager.DEFAULT_DANMAKU_AREA;
  @StorageLink('SETTING_DANMAKU_MODES') @Watch('onModesConfigChange') private cfgModesMask: number = AppSettingsManager.DEFAULT_DANMAKU_MODES;
  private lastSpeedSec: number = AppSettingsManager.DEFAULT_DANMAKU_SPEED;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private isCanvasReady: boolean = false;

  private animator: AnimatorResult | null = null;
  private isAnimating: boolean = false;
  private lastTickMs: number = 0;

  private allComments: DanmakuComment[] = [];
  private activeList: ActiveDanmaku[] = [];
  private pending: DanmakuComment[] = [];
  private tickSpawned: number = 0; // 本帧已上屏条数
  private tickFull: boolean[] = [false, false, false, false, false, false]; // 0..3 滚动视差层, 4 顶, 5 底
  private nextIndex: number = 0;
  private currentVideoTime: number = 0;
  private loadKey: string = '';
  private gen: number = 0;
  private lastFilmId: string = '';
  private lastMeta: DanmakuMeta | null = null;
  private lastHadSelection: boolean = false;

  private viewWidth: number = 0;
  private viewHeight: number = 0;
  private rowHeightCache: number = 0; // 0 表示尚未测量
  private textHeightCache: number = 0;

  aboutToAppear(): void {
    this.currentVideoTime = this.currentTime;
    this.reload();
  }

  aboutToDisappear(): void {
    this.gen++;
    this.stopAnimator();
    this.retireAllActive();
    this.pending = [];
    this.allComments = [];
    this.isCanvasReady = false;
  }

  private retireSprite(item: ActiveDanmaku): void {
    if (item.sprite) {
      try {
        item.sprite.close();
      } catch (_e) {}
      item.sprite = null;
    }
  }

  private retireAllActive(): void {
    for (let i = 0; i < this.activeList.length; i++) {
      this.retireSprite(this.activeList[i]);
    }
    this.activeList = [];
  }

  private onVisibleChange(): void {
    this.syncAnimatorState();
    if (!this.visible) {
      this.clearCanvas();
    } else {
      this.renderDanmaku();
    }
  }

  private onPlaying(): void {
    this.syncAnimatorState();
  }

  private onClock(): void {
    const drift = this.currentTime - this.currentVideoTime;
    // 跨度大于 2.0 秒（拖拽进度条 Seek、重新进入、切集）时触发完整重排回填
    if (Math.abs(drift) > 2.0) {
      this.currentVideoTime = this.currentTime;
      this.handleSeek(this.currentVideoTime);
    } else if (Math.abs(drift) > 0.4) {
      // 微小时间差仅平滑对齐基准时钟，不重排已有在屏弹幕，避免画面闪现跳动
      this.currentVideoTime = this.currentTime;
    }
  }

  /**
   * 水平方向以播放器容器自身的左右边缘为界：滚动弹幕从容器右沿进入、左沿离开，并按容器裁剪。
   * 不再按左右安全区（挖孔 / 横屏分栏的 leftInset、全屏的 rightInset）内缩，否则弹幕会在容器内部凭空出现和消失。
   * 垂直方向仍避开状态栏 / 导航条（safeTop / safeBottom）。
   */
  private safeLeft(): number {
    return 0;
  }

  private safeRight(): number {
    return Math.max(100, this.viewWidth);
  }

  private safeTop(): number {
    return Math.max(0, this.topInset);
  }

  private safeBottom(): number {
    const minBottom = this.safeTop() + 60;
    const actualBottom = this.viewHeight - Math.max(0, this.bottomInset);
    return Math.max(minBottom, actualBottom);
  }

  private onLayoutChange(): void {
    if (this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }
    // 安全区或全屏状态变化：行网格随之变化，按当前进度重排在屏弹幕，避免新旧行位叠在一起
    this.handleSeek(this.currentVideoTime);
  }

  private isLandscapeView(): boolean {
    return this.viewWidth > this.viewHeight && this.viewHeight > 0;
  }

  private gridTop(): number {
    // 弹幕起始 Y 轴锚定在安全区顶沿以下，绝不侵入状态栏/挖孔
    return this.safeTop() + PlayerDanmakuLayer.TOP_PAD;
  }

  /** 安全区内可用高度上的总行数 */
  private totalRows(): number {
    const usable = this.safeBottom() - PlayerDanmakuLayer.BOTTOM_PAD - this.gridTop();
    return Math.max(1, Math.floor(usable / this.rowHeight()));
  }

  private baseFontSize(): number {
    return this.cfgFontSize >= 11 && this.cfgFontSize <= 20 ? this.cfgFontSize : PlayerDanmakuLayer.FONT_SIZE_VP;
  }

  private scrollDurationSec(): number {
    return this.cfgSpeedSec > 0 ? this.cfgSpeedSec : PlayerDanmakuLayer.SCROLL_DURATION;
  }

  private isModeAllowed(mode: number): boolean {
    return (this.cfgModesMask & (1 << mode)) !== 0;
  }

  private onFontSizeConfigChange(): void {
    this.textHeightCache = 0;
    this.rowHeightCache = 0;
    this.onLayoutChange();
  }

  private onSpeedConfigChange(): void {
    const nextSec = this.scrollDurationSec();
    const prevSec = this.lastSpeedSec > 0 ? this.lastSpeedSec : nextSec;
    this.lastSpeedSec = nextSec;
    if (Math.abs(nextSec - prevSec) > 0.01) {
      const ratio = prevSec / nextSec;
      for (let i = 0; i < this.activeList.length; i++) {
        const item = this.activeList[i];
        if (item.mode === 0 && item.speed > 0) {
          item.speed *= ratio;
          item.remainSec /= ratio;
        }
      }
    }
  }

  private onModesConfigChange(): void {
    this.renderDanmaku();
  }

  private onOpacityConfigChange(): void {
    this.renderDanmaku();
  }

  /** 滚动弹幕显示区域按用户配置比例（1/4 / 半屏 / 3/4 / 满屏） */
  private scrollRows(): number {
    const total = this.totalRows();
    const ratio = this.cfgAreaRatio > 0 ? this.cfgAreaRatio : (this.isLandscapeView() ? 0.55 : 0.75);
    const rows = Math.floor(total * ratio);
    return Math.min(total, Math.max(Math.min(2, total), rows));
  }

  /** 顶部、底部固定弹幕各自最多占几行 */
  private fixedRows(): number {
    return Math.max(1, Math.min(4, Math.floor(this.totalRows() / 3)));
  }

  private maxActive(): number {
    return this.isLandscapeView() ? 150 : 80;
  }

  private rowY(row: number): number {
    return this.gridTop() + row * this.rowHeight();
  }

  /** 滚动弹幕显示区域底边 */
  private scrollMaxBottom(): number {
    return this.gridTop() + this.scrollRows() * this.rowHeight();
  }

  private textHeight(): number {
    if (this.textHeightCache > 0) {
      return this.textHeightCache;
    }
    const baseSize = this.baseFontSize();
    let h = 0;
    if (this.isCanvasReady) {
      try {
        this.context.font = this.fontFor(true, baseSize);
        const metrics = this.context.measureText('国Ag弹幕');
        if (metrics && metrics.height > 0) {
          h = metrics.height;
        }
      } catch (_e) {}
    }
    if (h <= 0) {
      return Math.ceil(baseSize * 1.4);
    }
    this.textHeightCache = Math.max(h, baseSize);
    return this.textHeightCache;
  }

  private textHeightFor(fontSize: number): number {
    return Math.ceil(this.textHeight() * (fontSize / this.baseFontSize()));
  }

  /** 行高 = 基准文字高度 + 上下阴影/高亮框溢出 + 行间隙 */
  private rowHeight(): number {
    if (this.rowHeightCache > 0) {
      return this.rowHeightCache;
    }
    const extent = Math.max(PlayerDanmakuLayer.SHADOW_EXTENT, PlayerDanmakuLayer.BORDER_EXTENT);
    const h = Math.ceil(this.textHeight() + extent * 2 + PlayerDanmakuLayer.ROW_GAP);
    if (this.textHeightCache > 0) {
      this.rowHeightCache = h;
    }
    return h;
  }

  private static cleanTitle(raw: string): string {
    let s = (raw || '').trim();
    const dotIdx = s.indexOf('·');
    if (dotIdx > 0) {
      s = s.substring(0, dotIdx).trim();
    }
    return s;
  }

  private static parseColor(raw: string): string {
    if (!raw) {
      return '#FFFFFF';
    }
    const hex = raw.replace('#', '').trim();
    if (hex.length === 6) {
      return '#' + hex;
    }
    if (hex.length === 8) {
      return '#' + hex.substring(2);
    }
    return '#FFFFFF';
  }

  /** 深色弹幕配浅色描边阴影，浅色弹幕配深色阴影，保证在任意画面上都看得清 */
  private static shadowFor(color: string): string {
    const hex = color.replace('#', '');
    if (hex.length !== 6) {
      return 'rgba(0, 0, 0, 0.75)';
    }
    const r = parseInt(hex.substring(0, 2), 16) / 255;
    const g = parseInt(hex.substring(2, 4), 16) / 255;
    const b = parseInt(hex.substring(4, 6), 16) / 255;
    if (isNaN(r) || isNaN(g) || isNaN(b)) {
      return 'rgba(0, 0, 0, 0.75)';
    }
    const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return lum < 0.25 ? 'rgba(255, 255, 255, 0.8)' : 'rgba(0, 0, 0, 0.75)';
  }

  private reload(): void {
    void this.loadDanmakuAsync();
  }

  private async loadDanmakuAsync(): Promise<void> {
    if (!ServerCompat.getInstance().canDanmaku || !this.filmId || this.filmId.trim().length === 0) {
      this.gen++;
      this.loadKey = '';
      this.lastFilmId = '';
      this.lastMeta = null;
      this.lastHadSelection = false;
      this.allComments = [];
      this.retireAllActive();
      this.pending = [];
      this.nextIndex = 0;
      this.stopAnimator();
      this.clearCanvas();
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

    this.allComments = [];
    this.retireAllActive();
    this.pending = [];
    this.nextIndex = 0;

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
      this.allComments = list;
      this.handleSeek(this.currentVideoTime);
      this.syncAnimatorState();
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

  /**
   * Canvas 默认单位是 vp（measureText、坐标都是 vp），字号直接写 vp。
   */
  private fontFor(bold: boolean, fontSize: number = PlayerDanmakuLayer.FONT_SIZE_VP): string {
    return `${bold ? 800 : 600} ${fontSize}vp sans-serif`;
  }

  private measureText(text: string, bold: boolean, fontSize: number = this.baseFontSize()): number {
    if (this.isCanvasReady) {
      try {
        this.context.textBaseline = 'top';
        this.context.font = this.fontFor(bold, fontSize);
        const metrics = this.context.measureText(text);
        if (metrics && metrics.width > 0) {
          return metrics.width + 6.0;
        }
      } catch (_e) {}
    }
    const scale = fontSize / this.baseFontSize();
    let w = 0;
    for (let i = 0; i < text.length; i++) {
      const code = text.charCodeAt(i);
      w += (code > 255 ? 16.5 : 9.5) * scale;
    }
    return w + 6.0;
  }

  private handleSeek(seekTime: number): void {
    this.retireAllActive();
    this.pending = [];

    if (this.allComments.length === 0) {
      this.nextIndex = 0;
      this.renderDanmaku();
      return;
    }

    let low = 0;
    let high = this.allComments.length;
    while (low < high) {
      const mid = Math.floor((low + high) / 2);
      if (this.allComments[mid].time < seekTime) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    this.nextIndex = low;

    if (!this.visible || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }

    // 回填最近滚动窗口内本应在屏的弹幕（按已飞行时长摆位，排不下的直接跳过，不进队列）
    const scrollDur = this.scrollDurationSec();
    const minTime = seekTime - scrollDur;
    let startIdx = low - 1;
    while (startIdx >= 0 && this.allComments[startIdx].time >= minTime) {
      startIdx--;
    }
    startIdx = Math.max(0, startIdx + 1);

    const maxActive = this.maxActive();
    for (let i = startIdx; i < low; i++) {
      if (this.activeList.length >= maxActive) {
        break;
      }
      const c = this.allComments[i];
      const elapsed = seekTime - c.time;
      if (elapsed < 0 || elapsed >= scrollDur) {
        continue;
      }
      this.spawnSingleComment(c, elapsed);
    }
    this.sortActiveList();

    this.renderDanmaku();
  }

  private spawnBetween(fromTime: number, toTime: number): void {
    if (!this.visible || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }
    const maxActive = this.maxActive();
    this.tickSpawned = 0;
    this.tickFull = [false, false, false, false, false, false];

    // 1. 先处理排队中的弹幕（先来先上），超过等待上限的丢弃
    if (this.pending.length > 0) {
      const keep: DanmakuComment[] = [];
      for (let i = 0; i < this.pending.length; i++) {
        const c = this.pending[i];
        if (toTime - c.time > PlayerDanmakuLayer.MAX_WAIT_SEC) {
          continue;
        }
        if (!this.trySpawn(c, 0, maxActive)) {
          keep.push(c);
        }
      }
      this.pending = keep;
    }

    // 2. 时间轴上新到点的弹幕
    while (this.nextIndex < this.allComments.length) {
      const c = this.allComments[this.nextIndex];
      if (c.time > toTime) {
        break;
      }
      this.nextIndex++;

      // 时钟对齐跳跃造成的滞后在 2 秒内仍补发（按已飞行时长摆位），更早的视为过期
      if (toTime - c.time > PlayerDanmakuLayer.CATCH_UP_WINDOW) {
        continue;
      }

      if (!this.trySpawn(c, Math.max(0, toTime - c.time), maxActive)) {
        this.enqueue(c);
      }
    }
    if (this.tickSpawned > 0) {
      this.sortActiveList();
    }
  }

  private sortActiveList(): void {
    if (this.activeList.length > 1) {
      this.activeList.sort((a: ActiveDanmaku, b: ActiveDanmaku) => {
        if (a.rank !== b.rank) {
          return a.rank - b.rank;
        }
        return a.fontSize - b.fontSize;
      });
    }
  }

  private static modeOf(c: DanmakuComment): number {
    return c.mode === 1 ? 1 : (c.mode === 2 ? 2 : 0);
  }

  private static bucketOf(c: DanmakuComment): number {
    const mode = PlayerDanmakuLayer.modeOf(c);
    if (mode !== 0) {
      return 3 + mode;
    }
    const scale = c.border === true ? 1.0 : danmakuFontScale(c.text);
    return danmakuDepthLayer(scale);
  }

  /** 尝试立即上屏；某视差层或固定轨本帧已满时跳过同桶重试；被屏蔽类型直接跳过 */
  private trySpawn(c: DanmakuComment, elapsed: number, maxActive: number): boolean {
    const mode = PlayerDanmakuLayer.modeOf(c);
    if (!this.isModeAllowed(mode)) {
      return true;
    }
    const bucket = PlayerDanmakuLayer.bucketOf(c);
    if (this.tickFull[bucket] || this.tickSpawned >= PlayerDanmakuLayer.MAX_SPAWN_PER_TICK ||
      this.activeList.length >= maxActive) {
      return false;
    }
    if (this.spawnSingleComment(c, elapsed)) {
      this.tickSpawned++;
      return true;
    }
    this.tickFull[bucket] = true;
    return false;
  }

  private enqueue(c: DanmakuComment): void {
    if (this.pending.length >= PlayerDanmakuLayer.MAX_PENDING) {
      this.pending.shift();
    }
    this.pending.push(c);
  }

  private getScrollSpeed(): number {
    const safeW = this.safeRight() - this.safeLeft();
    return Math.max(60.0, (safeW + 160.0) / this.scrollDurationSec());
  }

  private pickFixedLane(mode: number): LanePick {
    const pick = new LanePick();
    const maxFixed = this.fixedRows();
    const total = this.totalRows();
    for (let t = 0; t < maxFixed; t++) {
      let busy = false;
      for (let i = 0; i < this.activeList.length; i++) {
        const act = this.activeList[i];
        if (act.mode === mode && act.lane === t) {
          busy = true;
          break;
        }
      }
      if (!busy) {
        pick.lane = t;
        pick.row = mode === 1 ? t : Math.max(0, total - 1 - t);
        pick.y = this.rowY(pick.row);
        return pick;
      }
    }
    return pick;
  }

  private spawnSingleComment(c: DanmakuComment, elapsed: number = 0.0): boolean {
    const mode = PlayerDanmakuLayer.modeOf(c);
    if (!this.isModeAllowed(mode)) {
      return false;
    }
    if (mode !== 0 && elapsed >= PlayerDanmakuLayer.FIXED_DURATION) {
      return false;
    }
    const baseFs = this.baseFontSize();
    const highlight = c.border === true;
    const scale = highlight ? 1.0 : danmakuFontScale(c.text);
    const fontSize = Math.round(baseFs * scale * 2) / 2;
    const layer = mode === 0 ? danmakuDepthLayer(scale) : 2;
    const safeL = this.safeLeft();
    const safeR = this.safeRight();
    const safeW = safeR - safeL;
    const baseSpeed = this.getScrollSpeed();
    const speed = mode === 0 ? baseSpeed * parallaxSpeedFactor(scale) : 0;
    const startX = safeR - (speed * elapsed);

    const fixedPick = mode === 0 ? null : this.pickFixedLane(mode);
    if (fixedPick !== null && fixedPick.lane < 0) {
      return false;
    }

    const pad = highlight ? PlayerDanmakuLayer.BORDER_PAD : 0;
    const itemWidth = this.measureText(c.text, highlight, fontSize) + pad * 2;
    if (mode === 0 && startX + itemWidth < safeL - 10) {
      return false;
    }

    const textH = this.textHeightFor(fontSize);
    const remainSec = mode === 0
      ? Math.max(0.1, (startX + itemWidth - (safeL - 10)) / Math.max(1, speed))
      : Math.max(0.1, PlayerDanmakuLayer.FIXED_DURATION - elapsed);

    let y = 0;
    let lane = layer;
    let row = 0;
    if (mode === 0) {
      y = findParallaxScrollY(
        this.activeList,
        layer,
        startX,
        itemWidth,
        speed,
        remainSec,
        textH,
        this.gridTop(),
        this.scrollMaxBottom(),
        baseFs,
        PlayerDanmakuLayer.LANE_GAP
      );
      if (y < 0) {
        return false;
      }
    } else {
      lane = fixedPick!.lane;
      row = fixedPick!.row;
      y = fixedPick!.y + (this.rowHeight() - textH) / 2;
    }

    const color = PlayerDanmakuLayer.parseColor(c.color);
    const item = new ActiveDanmaku();
    item.text = c.text;
    item.color = color;
    item.shadow = PlayerDanmakuLayer.shadowFor(color);
    item.border = highlight;
    item.mode = mode;
    item.time = c.time;
    item.lane = lane;
    item.layer = layer;
    item.row = row;
    item.fontSize = fontSize;
    item.alpha = danmakuDepthAlpha(highlight, color, scale);
    item.rank = danmakuLayerRank(highlight, color);
    item.width = itemWidth;
    item.height = textH;
    item.x = mode === 0 ? startX : safeL + Math.max(0, (safeW - itemWidth) / 2);
    item.y = y;
    item.speed = speed;
    item.remainSec = remainSec;
    if (this.isCanvasReady) {
      const sp = createDanmakuSprite(
        this.settings,
        item.text,
        item.color,
        item.shadow,
        this.fontFor(highlight, fontSize),
        itemWidth,
        textH,
        highlight,
        PlayerDanmakuLayer.BORDER_PAD,
        PlayerDanmakuLayer.BORDER_EXTENT
      );
      if (sp) {
        item.sprite = sp.bitmap;
        item.spritePad = sp.pad;
        item.spriteW = sp.width;
        item.spriteH = sp.height;
      }
    }
    this.activeList.push(item);
    return true;
  }

  private onTick(): void {
    if (!this.visible || !this.playing || !this.isCanvasReady) {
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
    const dt = Math.min(0.05, rawDt);

    const speedFactor = Math.max(0.2, this.playbackSpeed > 0 ? this.playbackSpeed : 1.0);
    const lastTime = this.currentVideoTime;
    this.currentVideoTime += dt * speedFactor;

    this.spawnBetween(lastTime, this.currentVideoTime);

    const safeL = this.safeLeft();
    let writeIdx = 0;
    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      let expired = false;
      if (item.mode === 0) {
        item.x -= item.speed * dt * speedFactor;
        expired = item.x + item.width < safeL - 10;
      } else {
        item.remainSec -= dt * speedFactor;
        expired = item.remainSec <= 0;
      }
      if (expired) {
        this.retireSprite(item);
      } else {
        this.activeList[writeIdx++] = item;
      }
    }
    this.activeList.length = writeIdx;

    this.renderDanmaku();
  }

  private renderDanmaku(): void {
    if (!this.isCanvasReady || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }
    const ctx = this.context;
    ctx.clearRect(0, 0, this.viewWidth, this.viewHeight);
    if (!this.visible || this.activeList.length === 0) {
      return;
    }

    const safeL = this.safeLeft();
    const safeR = this.safeRight();
    const safeT = this.safeTop();
    const safeB = this.safeBottom();
    const safeW = safeR - safeL;
    const safeH = safeB - safeT;

    if (safeW <= 0 || safeH <= 0) {
      return;
    }

    const needClip = safeL > 0 || safeT > 0 || safeW < this.viewWidth || safeH < this.viewHeight;
    if (needClip) {
      ctx.save();
      ctx.beginPath();
      ctx.rect(safeL, safeT, safeW, safeH);
      ctx.clip();
    }

    ctx.textBaseline = 'top';
    let lastFont = '';
    let lastAlpha = -1;
    const baseOpacity = Math.min(1.0, Math.max(0.1, this.cfgOpacity));

    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      if (!this.isModeAllowed(item.mode) || item.y < safeT || item.y + item.height > safeB) {
        continue;
      }
      const nextAlpha = item.alpha * baseOpacity;
      if (nextAlpha !== lastAlpha) {
        ctx.globalAlpha = nextAlpha;
        lastAlpha = nextAlpha;
      }
      if (item.sprite) {
        ctx.drawImage(
          item.sprite,
          item.x - item.spritePad,
          item.y - item.spritePad,
          item.spriteW,
          item.spriteH
        );
        continue;
      }
      let textX = item.x;
      if (item.border) {
        drawDanmakuBorder(
          ctx,
          item.x,
          item.y,
          item.width,
          item.height,
          item.color,
          PlayerDanmakuLayer.BORDER_EXTENT
        );
        textX = item.x + PlayerDanmakuLayer.BORDER_PAD + 2;
      }
      const nextFont = this.fontFor(item.border, item.fontSize);
      if (nextFont !== lastFont) {
        ctx.font = nextFont;
        lastFont = nextFont;
      }
      ctx.fillStyle = item.color;
      ctx.fillText(item.text, textX, item.y);
    }
    ctx.globalAlpha = 1;
    if (needClip) {
      ctx.restore();
    }
  }

  private clearCanvas(): void {
    if (this.isCanvasReady && this.viewWidth > 0 && this.viewHeight > 0) {
      try {
        this.context.clearRect(0, 0, this.viewWidth, this.viewHeight);
      } catch (_e) {}
    }
  }

  private syncAnimatorState(): void {
    const shouldAnimate = this.visible && this.playing && ServerCompat.getInstance().canDanmaku;
    if (shouldAnimate) {
      if (!this.isAnimating) {
        this.lastTickMs = 0;
        this.startAnimator();
      }
    } else {
      this.stopAnimator();
      if (!this.visible) {
        this.clearCanvas();
      }
    }
  }

  private startAnimator(): void {
    if (this.isAnimating) {
      return;
    }
    if (!this.animator) {
      this.animator = this.getUIContext().createAnimator({
        duration: 60000,
        easing: 'linear',
        begin: 0,
        end: 1,
        iterations: -1,
        fill: 'none',
        direction: 'normal',
        delay: 0
      });
      this.animator.setExpectedFrameRateRange({
        min: 60,
        max: 120,
        expected: 120
      });
      this.animator.onFrame = (_val: number) => {
        this.onTick();
      };
      this.animator.onFinish = () => {
        this.isAnimating = false;
      };
    }
    this.isAnimating = true;
    this.animator.play();
  }

  private stopAnimator(): void {
    if (this.animator) {
      try {
        this.animator.finish();
      } catch (_e) {}
      this.animator = null;
    }
    this.isAnimating = false;
  }

  build() {
    Stack() {
      Canvas(this.context)
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .backgroundColor(Color.Transparent)
        .onReady(() => {
          this.isCanvasReady = true;
          // Canvas 就绪后才能实测文字高度：清掉兜底行高并按实测行高重排
          this.textHeightCache = 0;
          this.rowHeightCache = 0;
          if (this.allComments.length > 0) {
            this.handleSeek(this.currentVideoTime);
          }
          this.renderDanmaku();
          this.syncAnimatorState();
        })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
    .visibility(this.visible ? Visibility.Visible : Visibility.None)
    .onAreaChange((_old: Area, area: Area) => {
      const w = Number(area.width);
      const h = Number(area.height);
      if (w > 0 && h > 0 && (w !== this.viewWidth || h !== this.viewHeight)) {
        this.viewWidth = w;
        this.viewHeight = h;
        // 尺寸或横竖屏变化：行网格与滚动速度都变了，按当前视频进度根据新视口平滑重排在屏弹幕
        this.handleSeek(this.currentVideoTime);
      }
    })
  }
}
