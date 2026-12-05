import { DanmakuCandidate, DanmakuMeta } from '../../types/FilmModels';

/** 状态点颜色：加载中 / 正常 / 没有全网弹幕 / 失败；none 不显示状态点 */
export class DanmakuStatusTone {
  static readonly LOADING: string = 'loading';
  static readonly OK: string = 'ok';
  static readonly WARN: string = 'warn';
  static readonly ERROR: string = 'error';
  static readonly NONE: string = 'none';
}

export interface DanmakuAnimeRef {
  animeId: number;
  animeTitle: string;
}

export interface DanmakuLoadState {
  loading: boolean;
  loadingTarget: DanmakuAnimeRef | null;
  hasManualSelection: boolean;
  meta: DanmakuMeta | null;
  status: DanmakuStatus | null;
}

/**
 * 弹幕加载状态，文案与网页端 danmakuStatus.ts 保持一致：
 * placeholder 是控制条上的灰字，title 是完整说明（含失败原因），shortLabel 用于紧凑按钮反馈。
 */
export interface DanmakuStatus {
  placeholder: string;
  title: string;
  shortLabel: string;
  total: number;
  tone: string;
}

/** 没有任何弹幕时沿用的占位文字 */
export const DEFAULT_DANMAKU_PLACEHOLDER: string = '发个友善的弹幕见证当下';

/** 将弹幕条数压缩为紧凑上标文案（向下保留 1 位小数，千用 k/k+、万用 w/w+） */
export function formatCompactDanmakuCount(total: number): string {
  if (!isFinite(total) || total <= 0) {
    return '';
  }
  const n = Math.floor(total);
  if (n <= 0) {
    return '';
  }
  if (n < 1000) {
    return `${n}`;
  }
  if (n < 10000) {
    const tenths = Math.floor(n / 100);
    const hasRem = n % 100 !== 0;
    const major = Math.floor(tenths / 10);
    const minor = tenths % 10;
    const numStr = minor === 0 ? `${major}` : `${major}.${minor}`;
    return `${numStr}${hasRem ? 'k+' : 'k'}`;
  }
  const tenths = Math.floor(n / 1000);
  const hasRem = n % 1000 !== 0;
  const major = Math.floor(tenths / 10);
  const minor = tenths % 10;
  const numStr = minor === 0 ? `${major}` : `${major}.${minor}`;
  return `${numStr}${hasRem ? 'w+' : 'w'}`;
}

export const DANMAKU_LOADING_STATUS: DanmakuStatus = {
  placeholder: '弹幕加载中…',
  title: '弹幕加载中…',
  shortLabel: '加载中',
  total: 0,
  tone: DanmakuStatusTone.LOADING
};

export function matchesDanmakuAnime(candidate: DanmakuCandidate, target: DanmakuAnimeRef | null): boolean {
  if (!target) {
    return false;
  }
  if (target.animeId > 0 && candidate.animeId > 0) {
    return target.animeId === candidate.animeId;
  }
  return target.animeTitle !== '' && candidate.animeTitle === target.animeTitle;
}

export function compactDanmakuReason(raw?: string): string {
  const s = (raw || '').trim();
  if (!s) {
    return '未知原因';
  }
  if (s.indexOf('超时') >= 0 || /timeout/i.test(s)) {
    return '请求超时';
  }
  if (s.indexOf('无法连接') >= 0 || /network\s*error/i.test(s)) {
    return '连接失败';
  }
  if (s.indexOf('鉴权失败') >= 0) {
    return '鉴权失败';
  }
  if (s.indexOf('拒绝访问') >= 0) {
    return '接口拒绝访问';
  }
  if (s.indexOf('无法解析') >= 0) {
    return '返回格式异常';
  }
  if (s.indexOf('并发繁忙') >= 0) {
    return '请求繁忙，稍后再试';
  }
  if (s.indexOf('过于频繁') >= 0) {
    return '请求频繁，稍后再试';
  }
  if (s.indexOf('未配置') >= 0) {
    return '未配置弹幕源';
  }
  if (s.indexOf('代理配置') >= 0) {
    return '代理配置异常';
  }
  if (s.indexOf('地址无效') >= 0) {
    return '接口地址无效';
  }
  const httpMatch = s.match(/HTTP\s*(\d+)/i);
  if (httpMatch && httpMatch.length > 1) {
    return `接口 HTTP ${httpMatch[1]}`;
  }
  if (s.indexOf('多个同名候选') >= 0) {
    return '多个同名候选';
  }
  if (s.indexOf('未找到第') >= 0) {
    return s.replace(/^.*?，/, '');
  }
  const stripped = s.replace(/^(弹幕接口|全网弹幕)/, '').trim();
  return stripped !== '' ? stripped : s;
}

/** 接口本身失败（非成功返回码或网络错误） */
export function danmakuRequestFailedStatus(msg?: string): DanmakuStatus {
  const reason = msg ? msg : '未知原因';
  return {
    placeholder: `弹幕加载失败：${reason}`,
    title: `弹幕加载失败：${reason}`,
    shortLabel: '失败',
    total: 0,
    tone: DanmakuStatusTone.ERROR
  };
}

export function buildDanmakuErrorMeta(
  reason: string | undefined,
  prevMeta: DanmakuMeta | null,
  loadingTarget: DanmakuAnimeRef | null
): DanmakuMeta {
  const msg = reason && reason.trim() !== '' ? reason.trim() : '未知原因';
  const useTarget = !!loadingTarget && (loadingTarget.animeId > 0 || loadingTarget.animeTitle !== '');
  return {
    local: 0,
    network: 0,
    networkStatus: 'error',
    networkReason: msg,
    matchedAnimeId: useTarget ? loadingTarget!.animeId : (prevMeta ? (prevMeta.matchedAnimeId || 0) : 0),
    matchedAnime: useTarget ? loadingTarget!.animeTitle : (prevMeta ? (prevMeta.matchedAnime || '') : ''),
    candidates: prevMeta ? (prevMeta.candidates || []) : []
  };
}

/** 弹幕列表装载完成后的状态。total 是本站和全网合计条数 */
export function danmakuLoadedStatus(total: number, meta: DanmakuMeta | null): DanmakuStatus {
  const say = total > 0 ? `共 ${total} 条弹幕，说点什么吧` : DEFAULT_DANMAKU_PLACEHOLDER;
  const networkStatus = meta ? meta.networkStatus : '';
  if (meta && networkStatus === 'ok') {
    const matched = meta.matchedAnime ? ` · ${meta.matchedAnime}` : '';
    return {
      placeholder: say,
      title: `已加载 ${total} 条弹幕（全网 ${meta.network} 条${matched}）`,
      shortLabel: total > 0 ? formatCompactDanmakuCount(total) : '已加载',
      total: total,
      tone: DanmakuStatusTone.OK
    };
  }
  if (meta && networkStatus === 'empty') {
    const reason = meta.networkReason ? `：${meta.networkReason}` : '';
    const hasCandidates = (meta.candidates ? meta.candidates.length : 0) > 0;
    const ambiguous = hasCandidates && meta.networkReason.indexOf('多个同名候选') >= 0;
    if (ambiguous) {
      return {
        placeholder: total > 0 ? `共 ${total} 条弹幕（多同名候选）` : '存在多个同名候选',
        title: `${total > 0 ? `已加载 ${total} 条弹幕，` : ''}${meta.networkReason}`,
        shortLabel: '多候选',
        total: total,
        tone: DanmakuStatusTone.WARN
      };
    }
    return {
      placeholder: total > 0
        ? `共 ${total} 条弹幕，未找到全网弹幕`
        : (hasCandidates ? '未匹配到全网弹幕' : '未找到全网弹幕，说点什么吧'),
      title: `${total > 0 ? `已加载 ${total} 条弹幕，` : ''}未找到全网弹幕${reason}`,
      shortLabel: total > 0 ? formatCompactDanmakuCount(total) : '未匹配',
      total: total,
      tone: DanmakuStatusTone.WARN
    };
  }
  if (meta && networkStatus === 'error') {
    const reason = meta.networkReason ? meta.networkReason : '未知原因';
    return {
      placeholder: `全网弹幕加载失败：${reason}`,
      title: `全网弹幕加载失败：${reason}${total > 0 ? `（已加载本站 ${total} 条）` : ''}`,
      shortLabel: total > 0 ? formatCompactDanmakuCount(total) : '失败',
      total: total,
      tone: DanmakuStatusTone.ERROR
    };
  }
  // 没开全网弹幕（或老接口没有 meta）：只报本站条数，不显示状态点
  return {
    placeholder: say,
    title: total > 0 ? `已加载 ${total} 条弹幕` : '',
    shortLabel: total > 0 ? formatCompactDanmakuCount(total) : '',
    total: total,
    tone: DanmakuStatusTone.NONE
  };
}

export function danmakuToneColor(tone: string): string {
  if (tone === DanmakuStatusTone.OK) {
    return '#52C41A';
  }
  if (tone === DanmakuStatusTone.WARN) {
    return '#FAAD14';
  }
  if (tone === DanmakuStatusTone.ERROR) {
    return '#FF4D4F';
  }
  return 'rgba(255,255,255,0.5)';
}

/** 6vp 状态点，颜色与网页端一致；加载中闪烁，none 不显示（由调用方判断） */
@Component
export struct DanmakuStatusDot {
  @Prop @Watch('syncPulse') tone: string = DanmakuStatusTone.NONE;
  @State private dotOpacity: number = 1;
  private pulsing: boolean = false;

  aboutToDisappear(): void {
    this.pulsing = false;
  }

  private syncPulse(): void {
    if (this.tone === DanmakuStatusTone.LOADING) {
      if (this.pulsing) {
        return;
      }
      this.pulsing = true;
      this.dotOpacity = 1;
      this.getUIContext()?.animateTo({ duration: 500, iterations: -1, playMode: PlayMode.Alternate }, () => {
        this.dotOpacity = 0.3;
      });
    } else if (this.pulsing || this.dotOpacity !== 1) {
      this.pulsing = false;
      this.getUIContext()?.animateTo({ duration: 0 }, () => {
        this.dotOpacity = 1;
      });
    }
  }

  build() {
    Row()
      .width(6)
      .height(6)
      .borderRadius(3)
      .backgroundColor(danmakuToneColor(this.tone))
      .opacity(this.dotOpacity)
      .hitTestBehavior(HitTestMode.None)
      .onAppear(() => this.syncPulse())
  }
}
