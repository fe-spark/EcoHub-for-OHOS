/**
 * 移动端单层弹幕排版模型：
 * - 统一字号、统一滚动速度、统一透明度
 * - 从上往下规整排布，严格防重叠与防追尾
 */

export interface DanmakuEngineConfig {
  baseFontSize: number;
  scrollDurationSec: number;
  areaRatio: number;
  modesMask: number;
  opacity: number;
  topInset: number;
  bottomInset: number;
}

export class DanmakuLanePick {
  lane: number = -1;
  row: number = 0;
  y: number = 0;
}

export function danmakuModeOf(mode: number): number {
  return mode === 1 ? 1 : (mode === 2 ? 2 : 0);
}

export interface DanmakuParallaxTarget {
  mode: number;
  layer: number;
  row: number;
  x: number;
  y: number;
  width: number;
  height: number;
  speed: number;
  remainSec: number;
}

export function isColoredDanmaku(color: string): boolean {
  const c = (color || '').trim().toLowerCase();
  if (!c) {
    return false;
  }
  return c !== '#ffffff' && c !== '#fff' && c !== '#ffffffff' && c !== 'white';
}

/** 绘制层级权重：白色(0) < 彩色(1) < 高亮框(2) */
export function danmakuLayerRank(border: boolean, color: string): number {
  if (border) {
    return 2;
  }
  return isColoredDanmaku(color) ? 1 : 0;
}

/** 纯 JS 估算弹幕文本宽度（vp），零 NAPI 同步测量阻塞 */
export function estimateDanmakuWidth(text: string, fontSize: number, border: boolean, borderPad: number): number {
  let w = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    w += code > 255 ? fontSize * 1.05 : fontSize * 0.62;
  }
  const pad = border ? borderPad : 0;
  return w + 10.0 + pad * 2;
}

/**
 * 为滚动弹幕寻找可用 Y 坐标（单层严格防重叠+防追尾，同时避开顶部/底部固定弹幕）
 * 找不到空位返回 -1。
 */
export function findScrollY(
  activeList: DanmakuParallaxTarget[],
  startX: number,
  width: number,
  speed: number,
  remainSec: number,
  height: number,
  minTop: number,
  maxBottom: number,
  laneGap: number
): number {
  if (height <= 0 || maxBottom - minTop < height) {
    return -1;
  }
  const gap = Math.max(2, Math.round(height * 0.16));
  const rowStep = Math.max(height + gap, 1);

  const peers: DanmakuParallaxTarget[] = [];
  for (let i = 0; i < activeList.length; i++) {
    const item = activeList[i];
    if (item.y > maxBottom) {
      continue;
    }
    peers.push(item);
  }
  peers.sort((a: DanmakuParallaxTarget, b: DanmakuParallaxTarget) => a.y - b.y);

  let cursorTop = minTop;
  while (cursorTop + height <= maxBottom + 0.5) {
    let hasOverlap = false;
    let canFit = true;
    let lowestBottom = cursorTop;

    for (let i = 0; i < peers.length; i++) {
      const item = peers[i];
      if (item.y >= cursorTop + height + gap - 0.5) {
        break;
      }
      if (item.y + item.height + gap <= cursorTop + 0.5) {
        continue;
      }
      hasOverlap = true;
      if (item.y + item.height > lowestBottom) {
        lowestBottom = item.y + item.height;
      }
      if (item.mode !== 0) {
        canFit = false;
      } else if (canFit) {
        const itemRight = item.x + item.width;
        const newRight = startX + width;
        if (startX < itemRight + laneGap && item.x < newRight + laneGap) {
          canFit = false;
        }
      }
    }

    if (!hasOverlap || canFit) {
      return cursorTop;
    }
    const nextTop = lowestBottom + gap;
    cursorTop = nextTop > cursorTop ? nextTop : cursorTop + rowStep;
  }
  return -1;
}

/** 为固定弹幕挑选空闲行（顶部从上往下，底部从下往上），无空位返回 lane = -1 */
export function pickFixedDanmakuLane(
  activeList: DanmakuParallaxTarget[],
  mode: number,
  maxFixed: number,
  totalRows: number,
  gridTop: number,
  rowHeight: number
): DanmakuLanePick {
  const pick = new DanmakuLanePick();
  for (let t = 0; t < maxFixed; t++) {
    let busy = false;
    for (let i = 0; i < activeList.length; i++) {
      if (activeList[i].mode === mode && activeList[i].row === (mode === 1 ? t : Math.max(0, totalRows - 1 - t))) {
        busy = true;
        break;
      }
    }
    if (!busy) {
      pick.lane = t;
      pick.row = mode === 1 ? t : Math.max(0, totalRows - 1 - t);
      pick.y = gridTop + pick.row * rowHeight;
      return pick;
    }
  }
  return pick;
}
