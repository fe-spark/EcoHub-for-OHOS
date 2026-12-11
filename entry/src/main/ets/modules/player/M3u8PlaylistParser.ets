export class ParsedSegment {
  uri: string = '';
  dirPrefix: string = '';
  stem: string = '';
  format: string = '';
  duration: number = 0;
  activeKey: string = '';
  activeMap: string = '';
  inCueOut: boolean = false;
  preTags: string[] = [];
  matchPath: string = '';
  dropped: boolean = false;
}

export class MediaBlock {
  hasLeadingDiscontinuity: boolean = false;
  segments: ParsedSegment[] = [];
  duration: number = 0;
  singleDir: string = '';
  hasSingleDir: boolean = false;
}

export interface ParsedVodPlaylist {
  eol: string;
  hasTrailingNewline: boolean;
  headerLines: string[];
  blocks: MediaBlock[];
  hasEndList: boolean;
}

interface SegmentLocation {
  dirPrefix: string;
  stem: string;
  matchPath: string;
}

const FALLBACK_BASE_URL = 'https://m3u8.local/_base_/index.m3u8';
const KEY_NONE_SENTINEL = '__NONE__';

const RE_STREAM_INF = /#EXT-X-STREAM-INF\b/i;
const RE_VOD_TYPE = /#EXT-X-PLAYLIST-TYPE\s*:\s*VOD\b/i;
const RE_ENDLIST = /#EXT-X-ENDLIST\b/i;
const RE_CUE_OUT = /^#EXT-X-CUE-OUT(?::|-CONT\b|$)/i;
const RE_CUE_IN = /^#EXT-X-CUE-IN(?::|$)/i;
const RE_EXTINF_DUR = /^#EXTINF:([\d.]+)/;
const RE_URI_ATTR = /(URI=")([^"]*)(")/i;
const RE_KEY_METHOD_NONE = /METHOD\s*=\s*NONE\b/i;
const RE_TRAIL_DIGITS = /^(.*?)(\d+)$/;
const RE_ALL_DIGITS = /^\d+$/;
const RE_HEX32 = /^[0-9a-f]{32}$/i;
const RE_HEX16_PLUS = /^[0-9a-f]{16,}$/i;
const RE_SEP_PREFIX = /^([a-zA-Z][a-zA-Z0-9_-]*?[_-])(\d+)$/;
const RE_WORD_PREFIX = /^([a-z]{2,12}|[A-Z]{2,12})(\d+)$/;
const RE_RANDOM_ALNUM = /^[a-zA-Z0-9]{6,14}$/;
const RE_ALL_NINES = /^9+$/;

export class M3u8PlaylistParser {
  static isMasterPlaylist(text: string): boolean {
    return RE_STREAM_INF.test(text);
  }

  static isVodMediaPlaylist(text: string): boolean {
    return !M3u8PlaylistParser.isMasterPlaylist(text) && (RE_ENDLIST.test(text) || RE_VOD_TYPE.test(text));
  }

  static resolveRef(baseUrl: string, rawRef: string): string {
    const trimmed = rawRef.trim();
    if (!trimmed || !baseUrl) return trimmed;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
    const proto = baseUrl.indexOf('://');
    if (proto < 0) return trimmed;
    const q = baseUrl.indexOf('?');
    const cleanBase = q >= 0 ? baseUrl.substring(0, q) : baseUrl;
    const pathStart = cleanBase.indexOf('/', proto + 3);
    const origin = pathStart >= 0 ? cleanBase.substring(0, pathStart) : cleanBase;
    if (trimmed.startsWith('//')) return `${baseUrl.substring(0, proto)}:${trimmed}`;
    if (trimmed.startsWith('/')) return `${origin}${trimmed}`;
    const slash = cleanBase.lastIndexOf('/');
    const dir = slash >= proto + 3 ? cleanBase.substring(0, slash + 1) : `${origin}/`;
    return M3u8PlaylistParser.normalizeDotSegments(`${dir}${trimmed}`);
  }

  private static normalizeDotSegments(fullUrl: string): string {
    const proto = fullUrl.indexOf('://');
    const pathStart = fullUrl.indexOf('/', proto + 3);
    if (pathStart < 0) return fullUrl;
    const q = fullUrl.indexOf('?', pathStart);
    const origin = fullUrl.substring(0, pathStart);
    const pathPart = q >= 0 ? fullUrl.substring(pathStart, q) : fullUrl.substring(pathStart);
    const suffix = q >= 0 ? fullUrl.substring(q) : '';
    const parts = pathPart.split('/');
    const stack: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i];
      if (p.length === 0 || p === '.') {
        if (i === 0) stack.push('');
        continue;
      }
      if (p === '..') {
        if (stack.length > 1) stack.pop();
        continue;
      }
      stack.push(p);
    }
    return `${origin}${stack.length > 0 ? stack.join('/') : '/'}${suffix}`;
  }

  private static absolutizeUriAttr(tagLine: string, baseUrl: string): string {
    if (!baseUrl) return tagLine;
    const m = RE_URI_ATTR.exec(tagLine);
    if (!m || m.length < 4) return tagLine;
    const abs = M3u8PlaylistParser.resolveRef(baseUrl, m[2]);
    return tagLine.replace(m[0], `${m[1]}${abs}${m[3]}`);
  }

  private static incrementDecimal(digits: string): string {
    const arr = digits.split('');
    let carry = 1;
    for (let i = arr.length - 1; i >= 0; i--) {
      const sum = Number(arr[i]) + carry;
      if (sum >= 10) {
        arr[i] = String(sum - 10);
        carry = 1;
      } else {
        arr[i] = String(sum);
        carry = 0;
      }
    }
    return carry > 0 ? `1${arr.join('')}` : arr.join('');
  }

  static isContiguousSequence(stemA: string, stemB: string): boolean {
    const mA = RE_TRAIL_DIGITS.exec(stemA);
    const mB = RE_TRAIL_DIGITS.exec(stemB);
    if (!mA || !mB || mA[1] !== mB[1]) return false;
    const dA = mA[2];
    const dB = mB[2];
    const normA = dA.replace(/^0+/, '') || '0';
    const normB = dB.replace(/^0+/, '') || '0';
    if (M3u8PlaylistParser.incrementDecimal(normA) !== normB) return false;
    if (dA.length === dB.length) return true;
    return dB.length === dA.length + 1 && RE_ALL_NINES.test(normA);
  }

  static hasStrongDigitJump(stemA: string, stemB: string): boolean {
    const mA = RE_TRAIL_DIGITS.exec(stemA);
    const mB = RE_TRAIL_DIGITS.exec(stemB);
    if (!mA || !mB) return false;
    return Math.abs(mA[2].length - mB[2].length) >= 3 && !M3u8PlaylistParser.isContiguousSequence(stemA, stemB);
  }

  private static classifyFormat(stem: string): string {
    if (RE_ALL_DIGITS.test(stem)) return 'digits';
    if (RE_HEX32.test(stem)) return 'hex32';
    if (RE_HEX16_PLUS.test(stem)) return 'hex16_plus';
    const sep = RE_SEP_PREFIX.exec(stem);
    if (sep) return `prefix_digits:${sep[1]}`;
    const word = RE_WORD_PREFIX.exec(stem);
    if (word) return `prefix_digits:${word[1]}`;
    if (RE_RANDOM_ALNUM.test(stem)) return 'random_alnum';
    return 'other';
  }

  static normalizeKey(keyLine: string): string {
    return !keyLine || RE_KEY_METHOD_NONE.test(keyLine) ? '' : keyLine;
  }

  static normalizedKeyTag(seg: ParsedSegment): string {
    return M3u8PlaylistParser.normalizeKey(seg.activeKey) || KEY_NONE_SENTINEL;
  }

  private static parseLocation(rawUri: string, baseUrl: string): SegmentLocation {
    const effectiveBase = baseUrl || FALLBACK_BASE_URL;
    const resolved = M3u8PlaylistParser.resolveRef(effectiveBase, rawUri);
    const proto = resolved.indexOf('://');
    if (proto >= 0) {
      const hostStart = proto + 3;
      const pathStart = resolved.indexOf('/', hostStart);
      const q = resolved.indexOf('?', hostStart);
      const hash = resolved.indexOf('#', hostStart);
      const queryEnd = hash >= 0 ? hash : resolved.length;
      const pathEnd = q >= 0 ? Math.min(q, queryEnd) : queryEnd;
      const host = pathStart >= 0 ? resolved.substring(hostStart, pathStart) : resolved.substring(hostStart, pathEnd);
      const pathname = pathStart >= 0 ? resolved.substring(pathStart, pathEnd) || '/' : '/';
      const query = q >= 0 && q < queryEnd ? resolved.substring(q, queryEnd) : '';
      const lastSlash = pathname.lastIndexOf('/');
      const dirPath = lastSlash >= 0 ? pathname.substring(0, lastSlash + 1) : '/';
      const filename = lastSlash >= 0 ? pathname.substring(lastSlash + 1) : pathname;
      const dotIdx = filename.lastIndexOf('.');
      const stem = dotIdx > 0 ? filename.substring(0, dotIdx) : filename;
      const isSynth = host.toLowerCase() === 'm3u8.local';
      const cleanedPath = isSynth ? pathname.replace(/^\/_base_/, '') : pathname;
      const hostPart = isSynth ? '' : host;
      const origin = resolved.substring(0, hostStart) + host;
      return { dirPrefix: `${origin}${dirPath}`, stem, matchPath: `${hostPart}${cleanedPath}${query}` };
    }
    const clean = rawUri.split('#')[0].split('?')[0];
    const lastSlash = clean.lastIndexOf('/');
    const dirPrefix = lastSlash >= 0 ? clean.substring(0, lastSlash + 1) : '';
    const filename = lastSlash >= 0 ? clean.substring(lastSlash + 1) : clean;
    const dotIdx = filename.lastIndexOf('.');
    return { dirPrefix, stem: dotIdx > 0 ? filename.substring(0, dotIdx) : filename, matchPath: rawUri };
  }

  private static computeBlockStats(blk: MediaBlock): void {
    let dur = 0;
    let single = '';
    let mixed = false;
    for (let i = 0; i < blk.segments.length; i++) {
      const s = blk.segments[i];
      dur += s.duration;
      if (i === 0) single = s.dirPrefix;
      else if (s.dirPrefix !== single) mixed = true;
    }
    blk.duration = dur;
    blk.hasSingleDir = !mixed && blk.segments.length > 0;
    blk.singleDir = blk.hasSingleDir ? single : '';
  }

  static isFullyDropped(blk: MediaBlock): boolean {
    for (let i = 0; i < blk.segments.length; i++) {
      if (!blk.segments[i].dropped) return false;
    }
    return true;
  }

  static dropBlock(blk: MediaBlock): void {
    for (let i = 0; i < blk.segments.length; i++) blk.segments[i].dropped = true;
  }

  static remainingDir(blk: MediaBlock): string {
    let dir = '';
    let has = false;
    for (let i = 0; i < blk.segments.length; i++) {
      if (blk.segments[i].dropped) continue;
      if (!has) {
        dir = blk.segments[i].dirPrefix;
        has = true;
      } else if (blk.segments[i].dirPrefix !== dir) {
        return '';
      }
    }
    return has ? dir : '';
  }

  /**
   * 将点播 M3U8 清单解析为媒体块列表及上下文元数据。
   */
  static parse(m3u8Text: string, baseUrl: string, absolutize: boolean): ParsedVodPlaylist {
    const eol = m3u8Text.indexOf('\r\n') >= 0 ? '\r\n' : '\n';
    const hasTrailingNewline = /\r?\n$/.test(m3u8Text);
    const rawLines = m3u8Text.replace(/\r\n/g, '\n').split('\n');
    const headerLines: string[] = [];
    const blocks: MediaBlock[] = [];
    let currentBlock = new MediaBlock();

    let inBody = false;
    let currentKey = '';
    let currentMap = '';
    let inCueOut = false;
    let pendingDuration = 0;
    let pendingSegTags: string[] = [];
    let hasEndList = false;

    for (let i = 0; i < rawLines.length; i++) {
      const trimmed = rawLines[i].trim();
      if (!trimmed) continue;
      if (trimmed === '#EXT-X-ENDLIST') {
        hasEndList = true;
        break;
      }
      if (trimmed.startsWith('#EXT-X-KEY:')) {
        currentKey = absolutize ? M3u8PlaylistParser.absolutizeUriAttr(trimmed, baseUrl) : trimmed;
        continue;
      }
      if (trimmed.startsWith('#EXT-X-MAP:')) {
        currentMap = absolutize ? M3u8PlaylistParser.absolutizeUriAttr(trimmed, baseUrl) : trimmed;
        continue;
      }
      if (RE_CUE_OUT.test(trimmed)) {
        inBody = true;
        inCueOut = true;
        continue;
      }
      if (RE_CUE_IN.test(trimmed)) {
        inBody = true;
        inCueOut = false;
        continue;
      }
      if (trimmed === '#EXT-X-DISCONTINUITY') {
        inBody = true;
        if (currentBlock.segments.length > 0) {
          M3u8PlaylistParser.computeBlockStats(currentBlock);
          blocks.push(currentBlock);
          currentBlock = new MediaBlock();
        }
        currentBlock.hasLeadingDiscontinuity = true;
        pendingSegTags = [];
        pendingDuration = 0;
        continue;
      }
      if (trimmed.startsWith('#')) {
        if (trimmed.startsWith('#EXTINF:')) {
          inBody = true;
          const m = RE_EXTINF_DUR.exec(trimmed);
          if (m) pendingDuration = Number.parseFloat(m[1]) || 0;
          pendingSegTags.push(trimmed);
        } else if (!inBody) {
          headerLines.push(trimmed);
        } else {
          pendingSegTags.push(trimmed);
        }
        continue;
      }

      inBody = true;
      const loc = M3u8PlaylistParser.parseLocation(trimmed, baseUrl);
      const seg = new ParsedSegment();
      seg.uri = absolutize ? M3u8PlaylistParser.resolveRef(baseUrl, trimmed) : trimmed;
      seg.dirPrefix = loc.dirPrefix;
      seg.stem = loc.stem;
      seg.format = M3u8PlaylistParser.classifyFormat(loc.stem);
      seg.duration = pendingDuration;
      seg.activeKey = currentKey;
      seg.activeMap = currentMap;
      seg.inCueOut = inCueOut;
      seg.preTags = pendingSegTags;
      seg.matchPath = loc.matchPath;
      currentBlock.segments.push(seg);
      pendingSegTags = [];
      pendingDuration = 0;
    }

    if (currentBlock.segments.length > 0) {
      M3u8PlaylistParser.computeBlockStats(currentBlock);
      blocks.push(currentBlock);
    }
    return { eol, hasTrailingNewline, headerLines, blocks, hasEndList };
  }
}
