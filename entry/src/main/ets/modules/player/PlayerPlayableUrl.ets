import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { AppOrientation } from '../../common/utils/AppOrientation';
import { AppSettingsManager } from '../../services/AppSettingsManager';
import { M3u8AdFilter } from './M3u8AdFilter';
import { M3u8TsProbe } from './M3u8TsProbe';

/**
 * 把采集站塞进一条字符串里的多地址，以及只含 EXT-X-STREAM-INF 的主列表，
 * 收成播放器能直接打开的媒体地址；开启去广时在客户端本地清洗 M3U8。
 */
export interface ClientAdFilterResult {
  originUrl: string;
  playUrl: string;
  removedCount: number;
  removedDuration: number;
  tempFilePath: string;
  checked: boolean;
  fetchFailed: boolean;
}

export class PlayerPlayableUrl {
  private static readonly FETCH_MS: number = 1500;
  private static readonly FILTER_FETCH_MS: number = 3500;
  private static tempSeq: number = 0;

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

  private static async fetchText(url: string, timeoutMs: number = PlayerPlayableUrl.FETCH_MS): Promise<string> {
    const client = http.createHttp();
    try {
      const res = await client.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        header: {
          'User-Agent': 'Mozilla/5.0 (Mobile; OpenHarmony)',
          'Accept': '*/*'
        }
      });
      if (res.responseCode < 200 || res.responseCode >= 300) {
        return '';
      }
      return PlayerPlayableUrl.bodyText(res.result);
    } catch (err) {
      console.error(`[PlayerPlayableUrl] 读取列表失败: ${JSON.stringify(err)}`);
      return '';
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
      if (line.indexOf('#EXT-X-STREAM-INF') === 0) {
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

  /**
   * 一次链路内完成“多地址首链提取 + Master->Media 展开 +（开启时）本地 M3U8 广告剔除”，避免双重请求挤占超时预算。
   */
  static async preparePlayableSource(raw: string, allowAdFilter: boolean): Promise<ClientAdFilterResult> {
    const first = PlayerPlayableUrl.firstUrl(raw);
    const shouldFilter = allowAdFilter &&
      first.length > 0 &&
      PlayerPlayableUrl.isHttpM3u8(first) &&
      AppStorage.get<boolean>(AppSettingsManager.STORAGE_KEY_AD_FILTER) === true;
    const timeoutMs = shouldFilter ? PlayerPlayableUrl.FILTER_FETCH_MS : PlayerPlayableUrl.FETCH_MS;

    let curUrl = first;
    let text = '';
    for (let hop = 0; hop < 2; hop++) {
      if (!PlayerPlayableUrl.isM3u8(curUrl)) {
        break;
      }
      text = await PlayerPlayableUrl.fetchText(curUrl, timeoutMs);
      if (text.length === 0 || !M3u8AdFilter.isMasterPlaylist(text)) {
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
      text = '';
    }

    const baseResult: ClientAdFilterResult = {
      originUrl: curUrl,
      playUrl: curUrl,
      removedCount: 0,
      removedDuration: 0,
      tempFilePath: '',
      checked: false,
      fetchFailed: false,
    };
    if (!shouldFilter) {
      return baseResult;
    }
    if (text.length === 0 && PlayerPlayableUrl.isM3u8(curUrl)) {
      text = await PlayerPlayableUrl.fetchText(curUrl, timeoutMs);
    }
    if (text.length === 0) {
      baseResult.fetchFailed = true;
      return baseResult;
    }
    if (!M3u8AdFilter.isVodMediaPlaylist(text)) {
      return baseResult;
    }

    try {
      const cleaned = await M3u8TsProbe.stripWithProbe(text, curUrl, true);
      baseResult.checked = true;
      if (cleaned.removedCount <= 0) {
        return baseResult;
      }
      const ctx = AppOrientation.getContext();
      if (!ctx || !ctx.cacheDir) {
        return baseResult;
      }
      const tempPath = `${ctx.cacheDir}/ecohub_clean_${++PlayerPlayableUrl.tempSeq}.m3u8`;
      const file = fileIo.openSync(tempPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, cleaned.content);
      } finally {
        fileIo.closeSync(file);
      }
      return {
        originUrl: curUrl,
        playUrl: tempPath,
        removedCount: cleaned.removedCount,
        removedDuration: cleaned.removedDuration,
        tempFilePath: tempPath,
        checked: true,
        fetchFailed: false,
      };
    } catch (_err) {
      baseResult.checked = false;
      baseResult.fetchFailed = true;
      return baseResult;
    }
  }
}
