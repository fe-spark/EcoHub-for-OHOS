/** 单条播放源测速状态（对齐 Web 端 `playSourceProbe.ts` 与 Android 端） */
export type ProbeStatus = 'ok' | 'timeout' | 'unreachable' | 'skipped';

export interface SourceProbeResult {
  sourceId: string;
  status: ProbeStatus;
  pingMs: number;
  speedKBps: number;
  score: number;
}

export interface ProbeTarget {
  sourceId: string;
  url: string;
}

export interface ProbeOptions {
  timeoutMs?: number;
  handshakeTimeoutMs?: number;
  sampleBytes?: number;
  maxSampleSegments?: number;
  concurrency?: number;
  cancelToken?: ProbeCancelToken;
  onStart?: (sourceId: string) => void;
  onResult?: (result: SourceProbeResult) => void;
}

export const PROBE_DEFAULT_TIMEOUT_MS = 5000;
export const PROBE_HANDSHAKE_TIMEOUT_MS = 2500;
export const PROBE_SAMPLE_BYTES = 512 * 1024;
export const PROBE_MAX_DOWNLOAD_MS = 1800;
export const PROBE_MAX_SAMPLE_SEGMENTS = 2;
export const PROBE_CONCURRENCY = 1;
export const PROBE_MAX_PLAYLIST_BYTES = 1024 * 1024;
export const PROBE_USER_AGENT = 'Mozilla/5.0 (Mobile; OpenHarmony)';

const PROGRESSIVE_EXT_REG = /\.(mp4|webm|mkv|mov|flv|avi|ts)$/i;
const BANDWIDTH_REG = /(?:^|[,:\s])BANDWIDTH=(\d+)/i;

/** 提取字符串中首个有效 http(s) 地址（兼容采集站带 $$$ / # 拼接的格式） */
export function extractFirstUrl(raw: string): string {
  const text = (raw || '').trim();
  const httpAt = text.indexOf('http://');
  const httpsAt = text.indexOf('https://');
  let start = -1;
  if (httpAt >= 0 && httpsAt >= 0) {
    start = httpAt < httpsAt ? httpAt : httpsAt;
  } else if (httpAt >= 0) {
    start = httpAt;
  } else if (httpsAt >= 0) {
    start = httpsAt;
  }
  if (start < 0) {
    return text;
  }
  let end = text.length;
  const stops: string[] = ['$$$', '#', ' ', '\n', '\r', '"', '\''];
  for (let i = 0; i < stops.length; i++) {
    const at = text.indexOf(stops[i], start);
    if (at >= 0 && at < end) {
      end = at;
    }
  }
  return text.substring(start, end).trim();
}

/** 可取消令牌：支持中止正在进行的全部 HTTP 探测请求 */
export class ProbeCancelToken {
  private cancelled: boolean = false;
  private listeners: Array<() => void> = [];

  isCancelled(): boolean {
    return this.cancelled;
  }

  addListener(cb: () => void): void {
    if (this.cancelled) {
      cb();
      return;
    }
    this.listeners.push(cb);
  }

  removeListener(cb: () => void): void {
    const idx = this.listeners.indexOf(cb);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  cancel(): void {
    if (this.cancelled) {
      return;
    }
    this.cancelled = true;
    const copy = this.listeners.slice();
    this.listeners = [];
    for (let i = 0; i < copy.length; i++) {
      try {
        copy[i]();
      } catch (_e) {
      }
    }
  }
}

export class LinkedDeadline {
  readonly inner: ProbeCancelToken = new ProbeCancelToken();
  readonly outer?: ProbeCancelToken;
  private totalTimer: number = -1;
  private handshakeTimer: number = -1;
  private timedOut: boolean = false;
  private outerCb: () => void;

  constructor(timeoutMs: number, handshakeMs: number, outer?: ProbeCancelToken) {
    this.outer = outer;
    this.outerCb = () => {
      this.inner.cancel();
    };
    if (outer) {
      outer.addListener(this.outerCb);
    }
    this.totalTimer = setTimeout(() => {
      this.timedOut = true;
      this.inner.cancel();
    }, timeoutMs);
    if (handshakeMs > 0 && handshakeMs < timeoutMs) {
      this.handshakeTimer = setTimeout(() => {
        this.timedOut = true;
        this.inner.cancel();
      }, handshakeMs);
    }
  }

  isTimedOut(): boolean {
    return this.timedOut && !(this.outer ? this.outer.isCancelled() : false);
  }

  isOuterCancelled(): boolean {
    return this.outer ? this.outer.isCancelled() : false;
  }

  clearHandshake(): void {
    if (this.handshakeTimer >= 0) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = -1;
    }
  }

  dispose(): void {
    if (this.totalTimer >= 0) {
      clearTimeout(this.totalTimer);
      this.totalTimer = -1;
    }
    this.clearHandshake();
    if (this.outer) {
      this.outer.removeListener(this.outerCb);
    }
  }
}

export function formatSpeedLabel(speedKBps: number): string {
  if (speedKBps >= 1024) {
    return `${(speedKBps / 1024).toFixed(1)} MB/s`;
  }
  if (speedKBps > 0) {
    return `${Math.max(1, Math.round(speedKBps))} KB/s`;
  }
  return '';
}

export function formatProbeLabel(
  result?: SourceProbeResult | null,
  testing: boolean = false,
  pending: boolean = false
): string {
  if (testing) {
    return '测速中...';
  }
  if (!result) {
    return pending ? '待测速' : '';
  }
  if (result.status === 'timeout') {
    return '连接超时';
  }
  if (result.status === 'unreachable') {
    return '不可用';
  }
  if (result.status === 'skipped') {
    return '无此集';
  }
  const speed = formatSpeedLabel(result.speedKBps);
  if (speed) {
    return speed;
  }
  if (result.pingMs > 0) {
    return `${Math.round(result.pingMs)}ms`;
  }
  return '可用';
}

export function pickBestProbeResult(results: SourceProbeResult[]): SourceProbeResult | null {
  const okList = results.filter((item: SourceProbeResult) => item.status === 'ok');
  if (okList.length === 0) {
    return null;
  }
  okList.sort((a: SourceProbeResult, b: SourceProbeResult) => b.score - a.score);
  return okList[0];
}

export function isProgressiveUrl(rawUrl: string): boolean {
  const clean = rawUrl.split('?')[0].split('#')[0];
  return PROGRESSIVE_EXT_REG.test(clean);
}

export function isBinaryStreamContentType(contentType: string): boolean {
  const lower = (contentType || '').toLowerCase();
  if (!lower || lower.indexOf('mpegurl') >= 0 || lower.indexOf('text/') >= 0) {
    return false;
  }
  return lower.indexOf('video/') === 0 || lower.indexOf('audio/') === 0 || lower.indexOf('octet-stream') >= 0;
}

function queryKey(part: string): string {
  const eq = part.indexOf('=');
  return eq >= 0 ? part.substring(0, eq) : part;
}

function mergeQuery(refQuery: string, baseQuery: string): string {
  if (!baseQuery) {
    return refQuery;
  }
  if (!refQuery) {
    return baseQuery;
  }
  const seen: string[] = [];
  const refParts = refQuery.split('&');
  for (let i = 0; i < refParts.length; i++) {
    const key = queryKey(refParts[i]);
    if (key) {
      seen.push(key);
    }
  }
  let merged = refQuery;
  const baseParts = baseQuery.split('&');
  for (let i = 0; i < baseParts.length; i++) {
    const part = baseParts[i];
    if (!part) {
      continue;
    }
    const key = queryKey(part);
    if (key && seen.indexOf(key) >= 0) {
      continue;
    }
    merged = `${merged}&${part}`;
  }
  return merged;
}

export function resolveRelativeUrl(baseUrl: string, relative: string): string {
  const rel = (relative || '').trim();
  if (!rel) {
    return '';
  }
  if (/^https?:\/\//i.test(rel)) {
    return rel;
  }
  const hashIdx = baseUrl.indexOf('#');
  const noHash = hashIdx >= 0 ? baseUrl.substring(0, hashIdx) : baseUrl;
  const qIdx = noHash.indexOf('?');
  const baseQuery = qIdx >= 0 ? noHash.substring(qIdx + 1) : '';
  const cleanBase = qIdx >= 0 ? noHash.substring(0, qIdx) : noHash;
  const match = /^(https?:\/\/[^/?#]+)(\/[^?#]*)?/i.exec(cleanBase);
  if (!match) {
    return rel;
  }
  const origin = match[1];
  if (rel.indexOf('//') === 0) {
    const scheme = origin.indexOf('https:') === 0 ? 'https:' : 'http:';
    return `${scheme}${rel}`;
  }
  const relQ = rel.indexOf('?');
  const relPath = relQ >= 0 ? rel.substring(0, relQ) : rel;
  const relQuery = relQ >= 0 ? rel.substring(relQ + 1) : '';
  let joined = '';
  if (relPath.indexOf('/') === 0) {
    joined = `${origin}${relPath}`;
  } else {
    const basePath = match[2] || '/';
    const lastSlash = basePath.lastIndexOf('/');
    const dir = lastSlash >= 0 ? basePath.substring(0, lastSlash + 1) : '/';
    const rawParts = `${dir}${relPath}`.split('/');
    const resolvedParts: string[] = [];
    for (let i = 0; i < rawParts.length; i++) {
      const part = rawParts[i];
      if (!part || part === '.') {
        continue;
      }
      if (part === '..') {
        if (resolvedParts.length > 0) {
          resolvedParts.pop();
        }
        continue;
      }
      resolvedParts.push(part);
    }
    joined = `${origin}/${resolvedParts.join('/')}`;
  }
  const merged = mergeQuery(relQuery, baseQuery);
  return merged ? `${joined}?${merged}` : joined;
}

export function parseMasterPlaylistUrl(text: string, baseUrl: string): string {
  const lines = text.split(/\r?\n/);
  let bestUrl = '';
  let bestBandwidth = -1;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line.indexOf('#EXT-X-STREAM-INF') !== 0) {
      continue;
    }
    const matched = BANDWIDTH_REG.exec(line);
    const bandwidth = matched ? Number(matched[1]) : 0;
    for (let j = i + 1; j < lines.length; j++) {
      const next = lines[j].trim();
      if (!next || next.indexOf('#') === 0) {
        continue;
      }
      if (bandwidth > bestBandwidth) {
        bestBandwidth = bandwidth;
        bestUrl = resolveRelativeUrl(baseUrl, next);
      }
      break;
    }
  }
  return bestUrl;
}

export function parseSegmentUrls(text: string, baseUrl: string, limit: number): string[] {
  const urls: string[] = [];
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || line.indexOf('#') === 0) {
      continue;
    }
    const resolved = resolveRelativeUrl(baseUrl, line);
    if (resolved) {
      urls.push(resolved);
    }
    if (urls.length >= limit) {
      break;
    }
  }
  return urls;
}
