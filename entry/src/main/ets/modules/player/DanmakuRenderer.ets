import { DanmakuParallaxTarget } from './DanmakuParallax';

export function parseDanmakuColor(raw: string): string {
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

export function danmakuShadowFor(color: string): string {
  const hex = color.replace('#', '');
  if (hex.length !== 6) {
    return 'rgba(0, 0, 0, 0.78)';
  }
  const r = parseInt(hex.substring(0, 2), 16) / 255;
  const g = parseInt(hex.substring(2, 4), 16) / 255;
  const b = parseInt(hex.substring(4, 6), 16) / 255;
  if (isNaN(r) || isNaN(g) || isNaN(b)) {
    return 'rgba(0, 0, 0, 0.78)';
  }
  const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return lum < 0.25 ? 'rgba(255, 255, 255, 0.85)' : 'rgba(0, 0, 0, 0.78)';
}

export class ActiveDanmaku implements DanmakuParallaxTarget {
  slotIdx: number = -1;
  text: string = '';
  color: string = '#FFFFFF';
  shadow: string = 'rgba(0, 0, 0, 0.78)';
  border: boolean = false;
  mode: number = 0; // 0: 滚动, 1: 顶部固定, 2: 底部固定
  time: number = 0;
  lane: number = 0;
  layer: number = 1;
  row: number = 0;
  fontSize: number = 14;
  alpha: number = 1.0;
  rank: number = 0;
  width: number = 0;
  height: number = 18;
  x: number = 0;
  endX: number = -20;
  y: number = 0;
  speed: number = 0;
  remainSec: number = 0;
}

/**
 * 固定槽位状态：每个槽位仅通过 @ObjectLink 独立刷新，不触发父组件与其他槽位重建。
 * 隐藏态仅通过 Visibility 控制，不使用 9999 哨兵位移值，杜绝动画起点被污染导致飞快穿越屏幕。
 */
@Observed
export class DanmakuSlot {
  id: number = 0;
  active: boolean = false;
  text: string = '';
  color: string = '#FFFFFF';
  shadowColor: string = 'rgba(0, 0, 0, 0.78)';
  border: boolean = false;
  mode: number = 0;
  fontSize: number = 14;
  alpha: number = 1.0;
  rank: number = 0;
  y: number = 0;
  startX: number = 0;
  targetX: number = 0;
  durationMs: number = 0;
  cmdSeq: number = 0;

  constructor(id: number) {
    this.id = id;
  }

  assign(item: ActiveDanmaku, durationMs: number): void {
    this.text = item.text;
    this.color = item.color;
    this.shadowColor = item.shadow;
    this.border = item.border;
    this.mode = item.mode;
    this.fontSize = item.fontSize;
    this.alpha = item.alpha;
    this.rank = item.rank;
    this.y = item.y;
    this.startX = item.x;
    this.targetX = item.mode === 0 ? item.endX : item.x;
    this.durationMs = item.mode === 0 ? durationMs : 0;
    this.active = true;
    this.cmdSeq += 1;
  }

  freezeAt(x: number): void {
    if (!this.active) {
      return;
    }
    this.startX = x;
    this.targetX = x;
    this.durationMs = 0;
    this.cmdSeq += 1;
  }

  resumeMotion(currentX: number, endX: number, durationMs: number): void {
    if (!this.active || this.mode !== 0) {
      return;
    }
    this.startX = currentX;
    this.targetX = endX;
    this.durationMs = durationMs;
    this.cmdSeq += 1;
  }

  release(): void {
    if (!this.active) {
      return;
    }
    this.active = false;
    this.durationMs = 0;
    this.cmdSeq += 1;
  }
}

@Component
export struct DanmakuSlotView {
  // 留出 2 个 VSync 周期确保 duration=0 的起点定位已提交到 RenderService，避免新旧 animateTo 合并
  private static readonly LAUNCH_DELAY_MS: number = 34;

  @ObjectLink @Watch('onSlotChange') slot: DanmakuSlot;
  @Prop modesMask: number = 7;
  @State private tx: number = 0;

  private lastCmdSeq: number = -1;
  private launchTimer: number = -1;

  aboutToAppear(): void {
    this.applySlotCommand();
  }

  aboutToDisappear(): void {
    this.clearLaunchTimer();
  }

  private clearLaunchTimer(): void {
    if (this.launchTimer !== -1) {
      clearTimeout(this.launchTimer);
      this.launchTimer = -1;
    }
  }

  private onSlotChange(): void {
    if (this.slot.cmdSeq === this.lastCmdSeq) {
      return;
    }
    this.applySlotCommand();
  }

  private applySlotCommand(): void {
    this.lastCmdSeq = this.slot.cmdSeq;
    this.clearLaunchTimer();

    const uiCtx = this.getUIContext();
    if (!this.slot.active) {
      // 仅打断正在进行的动画，不修改 tx 为屏幕外哨兵值
      uiCtx.animateTo({ duration: 0 }, () => {
        this.tx = this.slot.startX;
      });
      return;
    }

    const startX = this.slot.startX;
    const targetX = this.slot.targetX;
    const durMs = this.slot.durationMs;
    const seq = this.slot.cmdSeq;

    // 第一步：零时长立即打断旧动画并定位到精确起点
    uiCtx.animateTo({ duration: 0 }, () => {
      this.tx = startX;
    });

    // 第二步：跨帧后再下发 RenderService 硬件线性位移动画
    if (durMs > 0 && targetX < startX) {
      this.launchTimer = setTimeout(() => {
        this.launchTimer = -1;
        if (!this.slot.active || this.slot.cmdSeq !== seq) {
          return;
        }
        try {
          this.getUIContext().animateTo({ duration: durMs, curve: Curve.Linear }, () => {
            this.tx = targetX;
          });
        } catch (_e) {}
      }, DanmakuSlotView.LAUNCH_DELAY_MS);
    }
  }

  private isVisible(): boolean {
    return this.slot.active && (this.modesMask & (1 << this.slot.mode)) !== 0;
  }

  build() {
    Text(this.slot.text)
      .fontSize(this.slot.fontSize)
      .fontWeight(this.slot.border ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.slot.color)
      .maxLines(1)
      .textShadow({ radius: 0, color: this.slot.shadowColor, offsetX: 1, offsetY: 1 })
      .padding(this.slot.border ? { left: 6, right: 6, top: 1, bottom: 1 } : 0)
      .backgroundColor(this.slot.border ? 'rgba(0, 0, 0, 0.25)' : Color.Transparent)
      .border(this.slot.border ? { width: 1.2, color: this.slot.color, radius: 99 } : { width: 0 })
      .position({ x: 0, y: this.slot.y })
      .translate({ x: this.tx, y: 0 })
      .visibility(this.isVisible() ? Visibility.Visible : Visibility.None)
      .opacity(this.isVisible() ? this.slot.alpha : 0)
      .zIndex(this.slot.rank)
      .hitTestBehavior(HitTestMode.None)
  }
}
