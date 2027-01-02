import { DanmakuComment } from '../../types/FilmModels';
import {
  DanmakuEngineConfig,
  danmakuLayerRank,
  danmakuModeOf,
  estimateDanmakuWidth,
  findScrollY,
  pickFixedDanmakuLane
} from './DanmakuParallax';
import { ActiveDanmaku, DanmakuSlot, danmakuShadowFor, parseDanmakuColor } from './DanmakuRenderer';

export { ActiveDanmaku, DanmakuEngineConfig, DanmakuSlot };

/**
 * 鸿蒙端 GPU 槽位池弹幕调度引擎：
 * - 预分配固定槽位池（MAX_SLOTS = 48），零节点频繁增删，零 Canvas 全屏重绘
 * - 由低频定时调度器（48ms）推进逻辑时钟、回收过期槽位并为新弹幕下发一次性线性动画
 * - 暂停/恢复/倍速切换时按逻辑物理位置精准定格或续飞
 */
export class DanmakuEngine {
  static readonly MAX_SLOTS: number = 48;
  static readonly FONT_SIZE_VP: number = 14;
  static readonly BORDER_EXTENT: number = 2;
  static readonly ROW_GAP: number = 3;
  static readonly SCROLL_DURATION: number = 7.0;
  static readonly FIXED_DURATION: number = 4.0;
  static readonly LANE_GAP: number = 20;
  static readonly MAX_WAIT_SEC: number = 1.6;
  static readonly CATCH_UP_WINDOW: number = 2.0;
  static readonly MAX_PENDING: number = 64;
  static readonly MAX_SPAWN_PER_TICK: number = 1;
  static readonly TOP_PAD: number = 6;
  static readonly BOTTOM_PAD: number = 8;
  static readonly BORDER_PAD: number = 6;

  readonly slots: DanmakuSlot[] = [];
  private freeSlotIndices: number[] = [];

  allComments: DanmakuComment[] = [];
  activeList: ActiveDanmaku[] = [];
  private pending: DanmakuComment[] = [];
  private tickSpawned: number = 0;
  private tickFull: boolean[] = [false, false, false];
  private nextIndex: number = 0;
  private lastScrollSpawnTime: number = -999;

  currentVideoTime: number = 0;
  viewWidth: number = 0;
  viewHeight: number = 0;

  constructor() {
    for (let i = 0; i < DanmakuEngine.MAX_SLOTS; i++) {
      this.slots.push(new DanmakuSlot(i));
      this.freeSlotIndices.push(i);
    }
  }

  clearAll(): void {
    this.releaseAllSlots();
    this.allComments = [];
    this.pending = [];
    this.nextIndex = 0;
    this.lastScrollSpawnTime = -999;
  }

  releaseAllSlots(): void {
    for (let i = 0; i < this.activeList.length; i++) {
      const idx = this.activeList[i].slotIdx;
      if (idx >= 0 && idx < this.slots.length) {
        this.slots[idx].release();
        this.freeSlotIndices.push(idx);
      }
    }
    this.activeList = [];
  }

  private acquireSlot(): number {
    if (this.freeSlotIndices.length === 0) {
      return -1;
    }
    // FIFO 队列复用：刚释放的槽位排到队尾获得最长冷却期，防止动画竞态
    const idx = this.freeSlotIndices.shift();
    return idx !== undefined ? idx : -1;
  }

  private releaseSlot(idx: number): void {
    if (idx >= 0 && idx < this.slots.length) {
      this.slots[idx].release();
      this.freeSlotIndices.push(idx);
    }
  }

  private safeRight(): number {
    return Math.max(100, this.viewWidth);
  }

  private safeTop(cfg: DanmakuEngineConfig): number {
    return Math.max(0, cfg.topInset);
  }

  private safeBottom(cfg: DanmakuEngineConfig): number {
    const minBottom = this.safeTop(cfg) + 60;
    const actualBottom = this.viewHeight - Math.max(0, cfg.bottomInset);
    return Math.max(minBottom, actualBottom);
  }

  private isLandscapeView(): boolean {
    return this.viewWidth > this.viewHeight && this.viewHeight > 0;
  }

  private gridTop(cfg: DanmakuEngineConfig): number {
    return this.safeTop(cfg) + DanmakuEngine.TOP_PAD;
  }

  private textHeightFor(fontSize: number): number {
    return Math.ceil(fontSize * 1.38);
  }

  private rowHeight(baseSize: number): number {
    return Math.ceil(this.textHeightFor(baseSize) + DanmakuEngine.BORDER_EXTENT * 2 + DanmakuEngine.ROW_GAP);
  }

  private totalRows(cfg: DanmakuEngineConfig): number {
    const usable = this.safeBottom(cfg) - DanmakuEngine.BOTTOM_PAD - this.gridTop(cfg);
    return Math.max(1, Math.floor(usable / this.rowHeight(cfg.baseFontSize)));
  }

  private fixedRows(cfg: DanmakuEngineConfig): number {
    return Math.max(1, Math.min(4, Math.floor(this.totalRows(cfg) / 3)));
  }

  private maxActive(): number {
    return this.isLandscapeView() ? DanmakuEngine.MAX_SLOTS : Math.min(30, DanmakuEngine.MAX_SLOTS);
  }

  private scrollMaxBottom(cfg: DanmakuEngineConfig): number {
    const usable = Math.max(0, this.safeBottom(cfg) - DanmakuEngine.BOTTOM_PAD - this.gridTop(cfg));
    const ratio = cfg.areaRatio > 0 ? cfg.areaRatio : (this.isLandscapeView() ? 0.55 : 0.75);
    return this.gridTop(cfg) + usable * ratio;
  }

  private getScrollSpeed(cfg: DanmakuEngineConfig): number {
    return Math.max(60.0, (this.safeRight() + 160.0) / cfg.scrollDurationSec);
  }

  private calcRemainDurationMs(item: ActiveDanmaku, playbackSpeed: number): number {
    const speedFactor = Math.max(0.2, playbackSpeed > 0 ? playbackSpeed : 1.0);
    const effSpeed = Math.max(10.0, item.speed * speedFactor);
    const dist = item.x - item.endX;
    if (dist <= 0) {
      return 0;
    }
    return Math.max(50, Math.round((dist / effSpeed) * 1000));
  }

  advanceLogicPositions(dt: number, playbackSpeed: number): void {
    if (dt <= 0) {
      return;
    }
    const speedFactor = Math.max(0.2, playbackSpeed > 0 ? playbackSpeed : 1.0);
    let writeIdx = 0;
    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      let expired = false;
      if (item.mode === 0) {
        item.x -= item.speed * dt * speedFactor;
        item.remainSec = Math.max(0, (item.x - item.endX) / Math.max(1, item.speed));
        expired = item.x <= item.endX;
      } else {
        item.remainSec -= dt * speedFactor;
        expired = item.remainSec <= 0;
      }
      if (expired) {
        this.releaseSlot(item.slotIdx);
      } else {
        this.activeList[writeIdx++] = item;
      }
    }
    this.activeList.length = writeIdx;
  }

  freezeAll(extraDt: number, playbackSpeed: number): void {
    if (extraDt > 0) {
      const speedFactor = Math.max(0.2, playbackSpeed > 0 ? playbackSpeed : 1.0);
      this.currentVideoTime += extraDt * speedFactor;
      this.advanceLogicPositions(extraDt, playbackSpeed);
    }
    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      if (item.mode === 0 && item.slotIdx >= 0) {
        this.slots[item.slotIdx].freezeAt(item.x);
      }
    }
  }

  resumeAll(playbackSpeed: number): void {
    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      if (item.mode === 0 && item.slotIdx >= 0) {
        const durMs = this.calcRemainDurationMs(item, playbackSpeed);
        this.slots[item.slotIdx].resumeMotion(item.x, item.endX, durMs);
      }
    }
  }

  applySpeedRatio(ratio: number, playing: boolean, playbackSpeed: number): void {
    for (let i = 0; i < this.activeList.length; i++) {
      const item = this.activeList[i];
      if (item.mode === 0 && item.speed > 0) {
        item.speed *= ratio;
        item.remainSec /= ratio;
        if (playing && item.slotIdx >= 0) {
          const durMs = this.calcRemainDurationMs(item, playbackSpeed);
          this.slots[item.slotIdx].resumeMotion(item.x, item.endX, durMs);
        }
      }
    }
  }

  handleSeek(
    seekTime: number,
    playing: boolean,
    playbackSpeed: number,
    visible: boolean,
    cfg: DanmakuEngineConfig
  ): void {
    this.releaseAllSlots();
    this.pending = [];
    this.lastScrollSpawnTime = -999;

    if (this.allComments.length === 0) {
      this.nextIndex = 0;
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

    if (!visible || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }

    const scrollDur = cfg.scrollDurationSec;
    const minTime = seekTime - scrollDur;
    let startIdx = low - 1;
    while (startIdx >= 0 && this.allComments[startIdx].time >= minTime) {
      startIdx--;
    }
    startIdx = Math.max(0, startIdx + 1);

    const maxActive = this.maxActive();
    for (let i = startIdx; i < low; i++) {
      if (this.activeList.length >= maxActive || this.freeSlotIndices.length === 0) {
        break;
      }
      const c = this.allComments[i];
      const elapsed = seekTime - c.time;
      if (elapsed < 0 || elapsed >= scrollDur) {
        continue;
      }
      this.spawnSingleComment(c, elapsed, playing, playbackSpeed, cfg);
    }
  }

  tick(dt: number, playbackSpeed: number, playing: boolean, visible: boolean, cfg: DanmakuEngineConfig): void {
    const speedFactor = Math.max(0.2, playbackSpeed > 0 ? playbackSpeed : 1.0);
    const lastTime = this.currentVideoTime;
    this.currentVideoTime += dt * speedFactor;

    // 先推进逻辑坐标并回收已飞出屏幕的槽位，再发射新弹幕
    this.advanceLogicPositions(dt, playbackSpeed);
    this.spawnBetween(lastTime, this.currentVideoTime, playing, playbackSpeed, visible, cfg);
  }

  private spawnBetween(
    fromTime: number,
    toTime: number,
    playing: boolean,
    playbackSpeed: number,
    visible: boolean,
    cfg: DanmakuEngineConfig
  ): void {
    if (!visible || this.viewWidth <= 0 || this.viewHeight <= 0) {
      return;
    }
    const maxActive = this.maxActive();
    this.tickSpawned = 0;
    this.tickFull = [false, false, false];

    if (this.pending.length > 0) {
      const keep: DanmakuComment[] = [];
      for (let i = 0; i < this.pending.length; i++) {
        const c = this.pending[i];
        if (toTime - c.time > DanmakuEngine.MAX_WAIT_SEC) {
          continue;
        }
        if (!this.trySpawn(c, 0, maxActive, playing, playbackSpeed, cfg)) {
          keep.push(c);
        }
      }
      this.pending = keep;
    }

    while (this.nextIndex < this.allComments.length) {
      const c = this.allComments[this.nextIndex];
      if (c.time > toTime) {
        break;
      }
      this.nextIndex++;

      if (toTime - c.time > DanmakuEngine.CATCH_UP_WINDOW) {
        continue;
      }
      if (!this.trySpawn(c, Math.max(0, toTime - c.time), maxActive, playing, playbackSpeed, cfg)) {
        this.enqueue(c);
      }
    }
  }

  private calcMinScrollInterval(cfg: DanmakuEngineConfig, maxActive: number): number {
    // 稳态匀速节拍（Little's Law）：使进场速率 ≈ 离屏速率，消除“塞满-空窗-再塞满”的拥塞震荡
    const steady = cfg.scrollDurationSec / Math.max(1, maxActive);
    const activeRatio = this.activeList.length / Math.max(1, maxActive);
    const raw = activeRatio < 0.35 ? steady * 0.65 : steady;
    return Math.min(0.45, Math.max(0.10, raw));
  }

  private trySpawn(
    c: DanmakuComment,
    elapsed: number,
    maxActive: number,
    playing: boolean,
    playbackSpeed: number,
    cfg: DanmakuEngineConfig
  ): boolean {
    const mode = danmakuModeOf(c.mode);
    if ((cfg.modesMask & (1 << mode)) === 0) {
      return true;
    }
    const bucket = mode;
    const maxPerTick = mode === 0 ? DanmakuEngine.MAX_SPAWN_PER_TICK : 2;
    if (mode === 0) {
      const minInterval = this.calcMinScrollInterval(cfg, maxActive);
      if ((this.currentVideoTime - this.lastScrollSpawnTime) < minInterval) {
        return false;
      }
    }
    if (this.tickFull[bucket] || (mode === 0 && this.tickSpawned >= maxPerTick) ||
      this.activeList.length >= maxActive || this.freeSlotIndices.length === 0) {
      return false;
    }
    // 实时发射的滚动弹幕统一从右沿滑入，避免抖动造成屏幕内侧突兀闪现
    const effectiveElapsed = mode === 0 ? 0 : elapsed;
    if (this.spawnSingleComment(c, effectiveElapsed, playing, playbackSpeed, cfg)) {
      if (mode === 0) {
        this.tickSpawned++;
        this.lastScrollSpawnTime = this.currentVideoTime;
      }
      return true;
    }
    this.tickFull[bucket] = true;
    return false;
  }

  private enqueue(c: DanmakuComment): void {
    if (this.pending.length >= DanmakuEngine.MAX_PENDING) {
      this.pending.shift();
    }
    if (c.border === true) {
      this.pending.unshift(c);
    } else {
      this.pending.push(c);
    }
  }

  private spawnSingleComment(
    c: DanmakuComment,
    elapsed: number,
    playing: boolean,
    playbackSpeed: number,
    cfg: DanmakuEngineConfig
  ): boolean {
    const mode = danmakuModeOf(c.mode);
    if ((cfg.modesMask & (1 << mode)) === 0) {
      return false;
    }
    if (mode !== 0 && elapsed >= DanmakuEngine.FIXED_DURATION) {
      return false;
    }
    if (this.freeSlotIndices.length === 0) {
      return false;
    }

    const baseFs = cfg.baseFontSize;
    const highlight = c.border === true;
    const fontSize = baseFs;
    const layer = mode === 0 ? 0 : 2;
    const safeR = this.safeRight();
    const baseSpeed = this.getScrollSpeed(cfg);
    const speed = mode === 0 ? baseSpeed : 0;
    const startX = safeR - (speed * elapsed);

    const fixedPick = mode === 0
      ? null
      : pickFixedDanmakuLane(
          this.activeList,
          mode,
          this.fixedRows(cfg),
          this.totalRows(cfg),
          this.gridTop(cfg),
          this.rowHeight(baseFs)
        );
    if (fixedPick !== null && fixedPick.lane < 0) {
      return false;
    }

    const itemWidth = estimateDanmakuWidth(c.text, fontSize, highlight, DanmakuEngine.BORDER_PAD);
    const endX = -itemWidth - 20;
    if (mode === 0 && startX <= endX) {
      return false;
    }

    // 高亮弹幕包含上下 padding(1*2) 与 border(1.2*2) 合计 4.4vp，向上取整补齐
    const textH = this.textHeightFor(fontSize) + (highlight ? 5 : 0);
    const remainSec = mode === 0
      ? Math.max(0.1, (startX - endX) / Math.max(1, speed))
      : Math.max(0.1, DanmakuEngine.FIXED_DURATION - elapsed);

    let y = 0;
    let lane = layer;
    let row = 0;
    if (mode === 0) {
      y = findScrollY(this.activeList, startX, itemWidth, speed, remainSec, textH, this.gridTop(cfg), this.scrollMaxBottom(cfg), DanmakuEngine.LANE_GAP);
      if (y < 0) {
        return false;
      }
    } else {
      lane = fixedPick!.lane;
      row = fixedPick!.row;
      y = fixedPick!.y + (this.rowHeight(baseFs) - textH) / 2;
    }

    const slotIdx = this.acquireSlot();
    if (slotIdx < 0) {
      return false;
    }

    const color = parseDanmakuColor(c.color);
    const item = new ActiveDanmaku();
    item.slotIdx = slotIdx;
    item.text = c.text;
    item.color = color;
    item.shadow = danmakuShadowFor(color);
    item.border = highlight;
    item.mode = mode;
    item.time = c.time;
    item.lane = lane;
    item.layer = layer;
    item.row = row;
    item.fontSize = fontSize;
    item.alpha = 1.0;
    item.rank = danmakuLayerRank(highlight, color);
    item.width = itemWidth;
    item.height = textH;
    item.x = mode === 0 ? startX : Math.max(0, (safeR - itemWidth) / 2);
    item.endX = endX;
    item.y = y;
    item.speed = speed;
    item.remainSec = remainSec;

    const durMs = (mode === 0 && playing) ? this.calcRemainDurationMs(item, playbackSpeed) : 0;
    this.slots[slotIdx].assign(item, durMs);
    this.activeList.push(item);
    return true;
  }
}
