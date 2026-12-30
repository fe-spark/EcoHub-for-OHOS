import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { AppSettingsManager } from '../../services/AppSettingsManager';
import { ServerConfigManager } from '../../services/ServerConfigManager';
import { HlsStripProxy } from './HlsStripProxy';
import { MAX_PLAYLIST_BYTES } from './HlsStripUtil';
import { resolveRelativeUrl } from '../../services/PlaySourceProbeTypes';

interface FetchedPlaylist {
  text: string;
  finalUrl: string;
}

/**
 * 把采集站塞进一条字符串里的多地址，以及只含 EXT-X-STREAM-INF 的主列表，
 * 收成播放器能直接打开的媒体地址。开启去广时改为云端 /api/hls/clean。
 */
export interface PlayableSource {
  playUrl: string;
  fallbackUrl: string;
}

export class PlayerPlayableUrl {
  private static readonly FETCH_MS: number = 3500;

  static firstUrl(raw: string): string {
    const text = raw.trim();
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

  private static isM3u8(url: string): boolean {
    const q = url.indexOf('?');
    const path = (q >= 0 ? url.substring(0, q) : url).toLowerCase();
    return path.indexOf('.m3u8') >= 0;
  }

  private static async fetchPlaylist(url: string, timeoutMs: number = PlayerPlayableUrl.FETCH_MS): Promise<FetchedPlaylist> {
    const client = http.createHttp();
    let finalUrl = url;
    const chunks: Uint8Array[] = [];
    let total = 0;
    let overflowed = false;
    try {
      client.on('headersReceive', (header: Object) => {
        const loc = PlayerPlayableUrl.headerOf(header, 'location').trim();
        if (loc.length > 0) {
          finalUrl = resolveRelativeUrl(finalUrl, loc);
          chunks.length = 0;
          total = 0;
        }
      });
      client.on('dataReceive', (chunk: ArrayBuffer) => {
        if (overflowed) {
          return;
        }
        if (total + chunk.byteLength > MAX_PLAYLIST_BYTES) {
          overflowed = true;
          try { client.destroy(); } catch (_e) {}
          return;
        }
        const copy = new Uint8Array(chunk).slice();
        chunks.push(copy);
        total += copy.byteLength;
      });
      const statusCode = await client.requestInStream(url, {
        method: http.RequestMethod.GET,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        header: {
          'User-Agent': 'Mozilla/5.0 (Mobile; OpenHarmony)',
          'Accept': '*/*'
        }
      });
      if (overflowed || statusCode < 200 || statusCode >= 300) {
        return { text: '', finalUrl };
      }
      const merged = new Uint8Array(total);
      let offset = 0;
      for (let i = 0; i < chunks.length; i++) {
        merged.set(chunks[i], offset);
        offset += chunks[i].byteLength;
      }
      const decoder = util.TextDecoder.create('utf-8');
      return { text: decoder.decodeToString(merged), finalUrl };
    } catch (err) {
      console.error(`[PlayerPlayableUrl] 读取列表失败: ${JSON.stringify(err)}`);
      return { text: '', finalUrl };
    } finally {
      client.destroy();
    }
  }

  private static bodyText(result: string | Object | ArrayBuffer): string {
    if (typeof result === 'string') {
      return result;
    }
    if (result instanceof ArrayBuffer) {
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(new Uint8Array(result));
    }
    return '';
  }

  private static bestVariant(text: string): string {
    const lines = text.split('\n');
    let pendingScore = -1;
    let bestScore = -1;
    let bestUri = '';
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      if (line.toUpperCase().indexOf('#EXT-X-STREAM-INF') === 0) {
        pendingScore = PlayerPlayableUrl.resolutionPixels(line);
        continue;
      }
      if (line.charAt(0) === '#') {
        continue;
      }
      if (pendingScore >= 0) {
        if (pendingScore >= bestScore) {
          bestScore = pendingScore;
          bestUri = line;
        }
        pendingScore = -1;
      }
    }
    return bestUri;
  }

  private static resolutionPixels(line: string): number {
    const upper = line.toUpperCase();
    const at = upper.indexOf('RESOLUTION=');
    if (at < 0) {
      return 0;
    }
    const rest = upper.substring(at + 'RESOLUTION='.length);
    const x = rest.indexOf('X');
    if (x <= 0) {
      return 0;
    }
    const w = Number.parseInt(rest.substring(0, x));
    let hEnd = x + 1;
    while (hEnd < rest.length && rest.charAt(hEnd) >= '0' && rest.charAt(hEnd) <= '9') {
      hEnd++;
    }
    const h = Number.parseInt(rest.substring(x + 1, hEnd));
    if (w > 0 && h > 0) {
      return w * h;
    }
    return 0;
  }

  private static resolve(base: string, ref: string): string {
    if (ref.indexOf('http://') === 0 || ref.indexOf('https://') === 0) {
      return ref;
    }
    const hash = base.indexOf('#');
    const noHash = hash >= 0 ? base.substring(0, hash) : base;
    const q = noHash.indexOf('?');
    const masterQuery = q >= 0 ? noHash.substring(q + 1) : '';
    const clean = q >= 0 ? noHash.substring(0, q) : noHash;
    const refQ = ref.indexOf('?');
    const refPath = refQ >= 0 ? ref.substring(0, refQ) : ref;
    const refQuery = refQ >= 0 ? ref.substring(refQ + 1) : '';
    let joined: string;
    if (refPath.charAt(0) === '/') {
      const proto = clean.indexOf('://');
      const hostStart = proto >= 0 ? proto + 3 : 0;
      const pathStart = clean.indexOf('/', hostStart);
      const origin = pathStart >= 0 ? clean.substring(0, pathStart) : clean;
      joined = origin + refPath;
    } else {
      const slash = clean.lastIndexOf('/');
      const dir = slash >= 0 ? clean.substring(0, slash + 1) : clean;
      joined = dir + refPath;
    }
    joined = PlayerPlayableUrl.normalizePath(joined);
    const query = PlayerPlayableUrl.mergeQuery(refQuery, masterQuery);
    if (query.length === 0) {
      return joined;
    }
    return joined + '?' + query;
  }

  private static normalizePath(url: string): string {
    const proto = url.indexOf('://');
    const hostStart = proto >= 0 ? proto + 3 : 0;
    const pathStart = url.indexOf('/', hostStart);
    if (pathStart < 0) {
      return url;
    }
    const origin = url.substring(0, pathStart);
    const parts = url.substring(pathStart).split('/');
    const stack: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const part = parts[i];
      if (part.length === 0 || part === '.') {
        if (i === 0) {
          stack.push('');
        }
        continue;
      }
      if (part === '..') {
        if (stack.length > 1) {
          stack.pop();
        }
        continue;
      }
      stack.push(part);
    }
    if (stack.length === 0) {
      return origin + '/';
    }
    return origin + stack.join('/');
  }

  private static mergeQuery(refQuery: string, masterQuery: string): string {
    if (masterQuery.length === 0) {
      return refQuery;
    }
    if (refQuery.length === 0) {
      return masterQuery;
    }
    const seen: string[] = [];
    const refParts = refQuery.split('&');
    for (let i = 0; i < refParts.length; i++) {
      const key = PlayerPlayableUrl.queryKey(refParts[i]);
      if (key.length > 0) {
        seen.push(key);
      }
    }
    let merged = refQuery;
    const masterParts = masterQuery.split('&');
    for (let i = 0; i < masterParts.length; i++) {
      const part = masterParts[i];
      if (part.length === 0) {
        continue;
      }
      const key = PlayerPlayableUrl.queryKey(part);
      if (key.length > 0 && seen.indexOf(key) >= 0) {
        continue;
      }
      merged = merged + '&' + part;
      if (key.length > 0) {
        seen.push(key);
      }
    }
    return merged;
  }

  private static queryKey(part: string): string {
    const eq = part.indexOf('=');
    return eq >= 0 ? part.substring(0, eq) : part;
  }

  static isHttpM3u8(raw: string): boolean {
    const trimmed = raw.trim();
    const lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return false;
    }
    return PlayerPlayableUrl.isM3u8(trimmed);
  }

  private static isMasterPlaylist(text: string): boolean {
    return /#EXT-X-STREAM-INF\b/i.test(text);
  }

  private static adFilterOn(): boolean {
    return AppStorage.get<boolean>(AppSettingsManager.STORAGE_KEY_AD_FILTER) === true;
  }

  /** 私有化站点鉴权改由请求头 Cookie 携带登录态，不再拼接 query key。 */
  static cloudCleanUrl(rawUrl: string): string {
    const manager = ServerConfigManager.getInstance();
    const apiBase = manager.getApiBase();
    if (!apiBase || !PlayerPlayableUrl.isHttpM3u8(rawUrl)) {
      return '';
    }
    return `${apiBase}/hls/clean?u=${encodeURIComponent(rawUrl)}`;
  }

  static formatSummary(removedCount: number, removedDuration: number): string {
    if (removedCount <= 0) {
      return '广告过滤已开启 · 跳过 0 段广告';
    }
    const sec = Math.max(1, Math.round(removedDuration));
    return `已跳过 ${removedCount} 段插播广告 · 约 ${sec} 秒`;
  }

  private static headerOf(header: Object | undefined, name: string): string {
    if (!header) {
      return '';
    }
    const bag = header as Record<string, Object>;
    const target = name.toLowerCase();
    const keys = Object.keys(bag);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === target) {
        const raw = bag[keys[i]];
        if (typeof raw === 'string') {
          return raw;
        }
        if (Array.isArray(raw) && raw.length > 0 && typeof raw[0] === 'string') {
          return raw[0];
        }
      }
    }
    return '';
  }

  private static resolveCleanSubUrl(baseUrl: string, ref: string): string {
    if (ref.indexOf('http://') === 0 || ref.indexOf('https://') === 0) {
      return ref;
    }
    if (ref.charAt(0) === '/') {
      const proto = baseUrl.indexOf('://');
      const hostStart = proto >= 0 ? proto + 3 : 0;
      const pathStart = baseUrl.indexOf('/', hostStart);
      const origin = pathStart >= 0 ? baseUrl.substring(0, pathStart) : baseUrl;
      return origin + ref;
    }
    return PlayerPlayableUrl.resolve(baseUrl, ref);
  }

  private static summaryFromPlaylist(header: string, body: string): string {
    if (body.indexOf('#EXTM3U') < 0 || PlayerPlayableUrl.isMasterPlaylist(body)) {
      return '';
    }
    if (header.length === 0) {
      return PlayerPlayableUrl.formatSummary(0, 0);
    }
    const comma = header.indexOf(',');
    const count = Number(comma >= 0 ? header.substring(0, comma) : header);
    const duration = comma >= 0 ? Number(header.substring(comma + 1)) : 0;
    if (!Number.isFinite(count) || count < 0) {
      return PlayerPlayableUrl.formatSummary(0, 0);
    }
    return PlayerPlayableUrl.formatSummary(count, Number.isFinite(duration) ? duration : 0);
  }

  /** 与播放器并行请求同一清洗地址，只读 X-AdFilter-Removed。遇到主清单时继续跟进子清单，失败返回空串。 */
  static async readCleanSummary(cleanUrl: string): Promise<string> {
    let currentUrl = cleanUrl;
    for (let hop = 0; hop < 3; hop++) {
      const client = http.createHttp();
      try {
        const headers: Record<string, string> = { 'Accept': '*/*' };
        const authHeaders = ServerConfigManager.getInstance().authHeadersForUrl(currentUrl);
        if (authHeaders['Cookie']) {
          headers['Cookie'] = authHeaders['Cookie'];
        }
        const res = await client.request(currentUrl, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: 15000,
          readTimeout: 20000,
          header: headers
        });
        if (res.responseCode < 200 || res.responseCode >= 300) {
          return '';
        }
        const body = PlayerPlayableUrl.bodyText(res.result);
        const summary = PlayerPlayableUrl.summaryFromPlaylist(
          PlayerPlayableUrl.headerOf(res.header, 'x-adfilter-removed'),
          body
        );
        if (summary.length > 0) {
          return summary;
        }
        if (!PlayerPlayableUrl.isMasterPlaylist(body)) {
          return '';
        }
        const variant = PlayerPlayableUrl.bestVariant(body);
        if (variant.length === 0) {
          return '';
        }
        const nextUrl = PlayerPlayableUrl.resolveCleanSubUrl(currentUrl, variant);
        if (nextUrl.length === 0 || nextUrl === currentUrl) {
          return '';
        }
        currentUrl = nextUrl;
      } catch (_err) {
        return '';
      } finally {
        client.destroy();
      }
    }
    return '';
  }

  /**
   * 多地址取首链。去广开启时直接换成云端清洗地址；否则展开主清单到一条媒体地址。
   */
  static async preparePlayableSource(raw: string, allowAdFilter: boolean): Promise<PlayableSource> {
    const first = PlayerPlayableUrl.firstUrl(raw);
    if (allowAdFilter && PlayerPlayableUrl.adFilterOn() && PlayerPlayableUrl.isHttpM3u8(first)) {
      const clean = PlayerPlayableUrl.cloudCleanUrl(first);
      if (clean.length > 0) {
        return { playUrl: clean, fallbackUrl: first };
      }
    }

    let curUrl = first;
    let curText = '';
    for (let hop = 0; hop < 3; hop++) {
      if (!PlayerPlayableUrl.isM3u8(curUrl)) {
        break;
      }
      const fetched = await PlayerPlayableUrl.fetchPlaylist(curUrl, PlayerPlayableUrl.FETCH_MS);
      const text = fetched.text;
      if (text.length === 0) {
        break;
      }
      curUrl = fetched.finalUrl || curUrl;
      curText = text;
      if (!PlayerPlayableUrl.isMasterPlaylist(text)) {
        break;
      }
      const variant = PlayerPlayableUrl.bestVariant(text);
      if (variant.length === 0) {
        break;
      }
      const next = PlayerPlayableUrl.resolve(curUrl, variant);
      if (next === curUrl) {
        break;
      }
      curUrl = next;
      curText = '';
    }
    if (curText.length > 0 && HlsStripProxy.shouldProxyPlaylist(curText)) {
      try {
        const proxyUrl = await HlsStripProxy.getInstance().registerPlaylist(curUrl, curText);
        console.info(`[PlayerPlayableUrl] 检测到伪装分片后缀，切换本地剥头代理`);
        return { playUrl: proxyUrl, fallbackUrl: '' };
      } catch (err) {
        console.error(`[PlayerPlayableUrl] 启动本地剥头代理失败，回退直连: ${JSON.stringify(err)}`);
      }
    }
    return { playUrl: curUrl, fallbackUrl: '' };
  }
}
