/**
 * 移动端弹幕视差排版模型，对齐 Web 端 `danmakuParallax.ts` / `danmakuPlacement.ts`：
 * - 四档字号比例错落分布（同一句弹幕永远落在同一档）
 * - 近快远慢、近实远虚、垂直微错位、同层防重叠而跨层自由交错
 */

const DANMAKU_SIZE_SCALES: number[] = [0.88, 0.88, 0.88, 1.0, 1.0, 1.0, 1.1, 1.2];
const LAYER_OFFSET_FACTORS: number[] = [0, 0.38, 0.2, 0.55];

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

export function danmakuFontScale(text: string): number {
  let h = 0;
  for (let i = 0; i < text.length; i++) {
    h = (h * 31 + text.charCodeAt(i)) >>> 0;
  }
  return DANMAKU_SIZE_SCALES[h % DANMAKU_SIZE_SCALES.length];
}

export function normalizeFontScale(fontScale: number): number {
  return isFinite(fontScale) && fontScale > 0 ? fontScale : 1.0;
}

export function danmakuDepthLayer(fontScale: number): number {
  const scale = normalizeFontScale(fontScale);
  if (scale < 0.94) {
    return 0;
  }
  if (scale < 1.05) {
    return 1;
  }
  if (scale < 1.15) {
    return 2;
  }
  return 3;
}

/** 近快远慢：大字前景敏捷、小字远景从容 */
export function parallaxSpeedFactor(fontScale: number): number {
  const scale = normalizeFontScale(fontScale);
  return Math.min(1.42, Math.max(0.78, 0.32 + scale * 0.72));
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

/** 近实远虚：远景白色小字适度降透明度退作氛围层 */
export function danmakuDepthAlpha(border: boolean, color: string, fontScale: number): number {
  if (border) {
    return 1.0;
  }
  const layer = danmakuDepthLayer(fontScale);
  if (isColoredDanmaku(color)) {
    return layer === 0 ? 0.92 : 1.0;
  }
  if (layer === 0) {
    return 0.68;
  }
  if (layer === 1) {
    return 0.82;
  }
  if (layer === 2) {
    return 0.94;
  }
  return 1.0;
}

/** 各视差平面在垂直方向错位，打破单一水平网格感 */
export function parallaxLayerOffset(layer: number, baseFontSize: number): number {
  const factor = (layer >= 0 && layer < LAYER_OFFSET_FACTORS.length) ? LAYER_OFFSET_FACTORS[layer] : 0;
  return Math.round(Math.max(0, baseFontSize) * factor);
}

/**
 * 为滚动弹幕寻找可用 Y 坐标（按视差同层防重叠+防追尾，跨层可交错掠过；同时避开顶部/底部固定弹幕）
 * 找不到空位返回 -1。
 */
export function findParallaxScrollY(
  activeList: DanmakuParallaxTarget[],
  layer: number,
  startX: number,
  width: number,
  speed: number,
  remainSec: number,
  height: number,
  minTop: number,
  maxBottom: number,
  baseFontSize: number,
  laneGap: number
): number {
  if (height <= 0 || maxBottom - minTop < height) {
    return -1;
  }
  const offset = parallaxLayerOffset(layer, baseFontSize);
  const startTop = minTop + offset + height <= maxBottom + 0.5 ? minTop + offset : minTop;
  const gap = Math.max(2, Math.round(height * 0.16));

  const peers: DanmakuParallaxTarget[] = [];
  for (let i = 0; i < activeList.length; i++) {
    const item = activeList[i];
    if (item.y > maxBottom) {
      continue;
    }
    // 滚动弹幕只避让同视差层和在屏固定弹幕；不同视差层允许前后交错
    if (item.mode === 0 && item.layer !== layer) {
      continue;
    }
    peers.push(item);
  }
  peers.sort((a: DanmakuParallaxTarget, b: DanmakuParallaxTarget) => a.y - b.y);

  let cursorTop = startTop;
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
        if (startX >= itemRight + laneGap) {
          if (speed > item.speed) {
            const gapRight = startX - itemRight - laneGap;
            if (gapRight <= 0 || gapRight / (speed - item.speed) <= item.remainSec) {
              canFit = false;
            }
          }
        } else if (item.x >= newRight + laneGap) {
          if (item.speed > speed) {
            const gapLeft = item.x - newRight - laneGap;
            if (gapLeft <= 0 || gapLeft / (item.speed - speed) <= remainSec) {
              canFit = false;
            }
          }
        } else {
          canFit = false;
        }
      }
    }

    if (!hasOverlap || canFit) {
      return cursorTop;
    }
    const nextTop = lowestBottom + gap;
    cursorTop = nextTop > cursorTop ? nextTop : cursorTop + Math.max(height + gap, 1);
  }
  return -1;
}

export interface DanmakuSpriteResult {
  bitmap: ImageBitmap;
  pad: number;
  width: number;
  height: number;
}

/** 绘制圆角高亮边框到目标 2D 上下文 */
export function drawDanmakuBorder(
  ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D,
  x: number,
  y: number,
  width: number,
  height: number,
  color: string,
  borderExtent: number
): void {
  const bx = x;
  const by = y - borderExtent;
  const bw = width - 2;
  const bh = height + borderExtent * 2;
  const r = bh / 2;
  ctx.beginPath();
  ctx.moveTo(bx + r, by);
  ctx.lineTo(bx + bw - r, by);
  ctx.arcTo(bx + bw, by, bx + bw, by + r, r);
  ctx.arcTo(bx + bw, by + bh, bx + bw - r, by + bh, r);
  ctx.lineTo(bx + r, by + bh);
  ctx.arcTo(bx, by + bh, bx, by + bh - r, r);
  ctx.arcTo(bx, by, bx + r, by, r);
  ctx.closePath();
  ctx.fillStyle = 'rgba(0, 0, 0, 0.25)';
  ctx.fill();
  ctx.lineWidth = 1.2;
  ctx.strokeStyle = color;
  ctx.stroke();
}

/** 离屏光栅化单条弹幕（含阴影与边框），全屏每帧仅需 drawImage，避免重复文字排版与 Gaussian 阴影模糊 */
export function createDanmakuSprite(
  settings: RenderingContextSettings,
  text: string,
  color: string,
  shadow: string,
  font: string,
  width: number,
  height: number,
  border: boolean,
  borderPad: number,
  borderExtent: number
): DanmakuSpriteResult | null {
  try {
    const pad = 4;
    const sw = Math.max(1, Math.ceil(width + pad * 2));
    const sh = Math.max(1, Math.ceil(height + pad * 2));
    const off = new OffscreenCanvas(sw, sh);
    const octx = off.getContext('2d', settings);
    if (!octx) {
      return null;
    }
    let textX = pad;
    if (border) {
      drawDanmakuBorder(octx, pad, pad, width, height, color, borderExtent);
      textX = pad + borderPad + 2;
    }
    octx.textBaseline = 'top';
    octx.font = font;
    octx.shadowColor = shadow;
    octx.shadowBlur = 2;
    octx.shadowOffsetX = 1;
    octx.shadowOffsetY = 1;
    octx.fillStyle = color;
    octx.fillText(text, textX, pad);
    return {
      bitmap: off.transferToImageBitmap(),
      pad,
      width: sw,
      height: sh
    };
  } catch (_e) {
    return null;
  }
}
