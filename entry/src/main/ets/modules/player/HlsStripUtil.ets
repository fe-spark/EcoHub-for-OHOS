import { util } from '@kit.ArkTS';
import { resolveRelativeUrl } from '../../services/PlaySourceProbeTypes';

export const TS_PACKET_SIZE = 188;
export const TS_SYNC_BYTE = 0x47;
export const MAX_PLAYLIST_BYTES = 2 * 1024 * 1024;

const DISGUISED_EXT_REG = /\.(jpeg|jpg|png|webp|gif|bmp|ico|svg|avif|tiff|tif|css|js|html|htm|txt|json|xml)$/i;
const URI_ATTR_REG = /URI="([^"]+)"/i;
const HTTP_URL_PREFIX_REG = /^https?:\/\/([^/?#]+)/i;

export interface HttpRequestLine {
  method: string;
  path: string;
}

export function encodeUtf8(text: string): Uint8Array {
  const encoder = new util.TextEncoder();
  return encoder.encodeInto(text);
}

export function decodeUtf8(bytes: Uint8Array): string {
  try {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  } catch (_e) {
    return '';
  }
}

export function toExactBuffer(bytes: Uint8Array): ArrayBuffer {
  if (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength) {
    return bytes.buffer as ArrayBuffer;
  }
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer as ArrayBuffer;
}

export function concatUint8(chunks: Uint8Array[], total: number): Uint8Array {
  const merged = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < chunks.length; i++) {
    merged.set(chunks[i], offset);
    offset += chunks[i].length;
  }
  return merged;
}

export function buildChunkFrame(payload: Uint8Array): ArrayBuffer {
  const head = encodeUtf8(`${payload.byteLength.toString(16)}\r\n`);
  const frame = new Uint8Array(head.byteLength + payload.byteLength + 2);
  frame.set(head, 0);
  frame.set(payload, head.byteLength);
  frame[frame.byteLength - 2] = 0x0d;
  frame[frame.byteLength - 1] = 0x0a;
  return frame.buffer as ArrayBuffer;
}

export function readHeaderValue(headerObj: Object | undefined, targetKey: string): string {
  if (!headerObj || typeof headerObj !== 'object') {
    return '';
  }
  const rec = headerObj as Record<string, Object>;
  const keys = Object.keys(rec);
  const lowerTarget = targetKey.toLowerCase();
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lowerTarget) {
      return `${rec[keys[i]] ?? ''}`;
    }
  }
  return '';
}

export function parseRequestLine(rawHeader: string): HttpRequestLine | null {
  const lineEnd = rawHeader.indexOf('\r\n');
  const line = (lineEnd >= 0 ? rawHeader.substring(0, lineEnd) : rawHeader).trim();
  const parts = line.split(' ');
  if (parts.length < 2) {
    return null;
  }
  const method = parts[0].trim().toUpperCase();
  const rawPath = parts[1].trim();
  const qIdx = rawPath.indexOf('?');
  const path = qIdx >= 0 ? rawPath.substring(0, qIdx) : rawPath;
  return { method, path };
}

/** 提取 URL 主机名（去除用户信息与端口）并拒绝非 HTTP(S) 协议和本地回环地址，防止代理自引用递归 */
export function isAllowedUpstreamUrl(rawUrl: string): boolean {
  const trimmed = (rawUrl || '').trim();
  const matched = HTTP_URL_PREFIX_REG.exec(trimmed);
  if (!matched) {
    return false;
  }
  let authority = matched[1].toLowerCase();
  const atIdx = authority.lastIndexOf('@');
  if (atIdx >= 0) {
    authority = authority.substring(atIdx + 1);
  }
  let host = authority;
  if (authority.indexOf('[') === 0) {
    const closeIdx = authority.indexOf(']');
    if (closeIdx < 0) {
      return false;
    }
    host = authority.substring(1, closeIdx);
  } else {
    const colonIdx = authority.lastIndexOf(':');
    if (colonIdx >= 0) {
      host = authority.substring(0, colonIdx);
    }
  }
  if (!host || host === 'localhost' || host === '0.0.0.0' || host === '::1' || host.indexOf('127.') === 0) {
    return false;
  }
  return true;
}

/** 在指定范围 [startOffset, length - 377] 严格查找连续 3 个间距 188B 的 TS 同步字节 0x47 */
export function findStrictTsSyncOffsetFrom(bytes: Uint8Array, length: number, startOffset: number): number {
  const needed = TS_PACKET_SIZE * 2 + 1;
  if (length < needed) {
    return -1;
  }
  const start = Math.max(0, startOffset);
  const limit = length - needed;
  for (let i = start; i <= limit; i++) {
    if (
      bytes[i] === TS_SYNC_BYTE &&
      bytes[i + TS_PACKET_SIZE] === TS_SYNC_BYTE &&
      bytes[i + TS_PACKET_SIZE * 2] === TS_SYNC_BYTE
    ) {
      return i;
    }
  }
  return -1;
}

export const STREAM_200_HEADER =
  'HTTP/1.1 200 OK\r\n' +
  'Content-Type: video/mp2t\r\n' +
  'Transfer-Encoding: chunked\r\n' +
  'Connection: close\r\n\r\n';

export function buildSimpleHttpHeader(status: number, reason: string, contentType: string, bodyLen: number): string {
  return (
    `HTTP/1.1 ${status} ${reason}\r\n` +
    `Content-Type: ${contentType}\r\n` +
    `Content-Length: ${bodyLen}\r\n` +
    `Connection: close\r\n\r\n`
  );
}

/** 判断媒体清单是否包含伪装后缀分片 */
export function hasDisguisedPlaylistSegment(text: string): boolean {
  if (!text || text.indexOf('#EXTM3U') < 0) {
    return false;
  }
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || line.charAt(0) === '#') {
      continue;
    }
    if (hasDisguisedSegmentExt(line)) {
      return true;
    }
  }
  return false;
}

export function hasDisguisedSegmentExt(rawUrl: string): boolean {
  const hashIdx = rawUrl.indexOf('#');
  const noHash = hashIdx >= 0 ? rawUrl.substring(0, hashIdx) : rawUrl;
  const qIdx = noHash.indexOf('?');
  const clean = qIdx >= 0 ? noHash.substring(0, qIdx) : noHash;
  return DISGUISED_EXT_REG.test(clean);
}

/** 将上游 m3u8 中的分片与子清单改写为本地代理 URL，并把 KEY/MAP URI 转为绝对路径（拒绝非法/回环目标） */
export function rewriteHlsPlaylist(
  text: string,
  baseUrl: string,
  proxyOrigin: string,
  registerUrl: (absUrl: string) => string
): string {
  const lines = text.split(/\r?\n/);
  const out: string[] = [];
  let expectVariant = false;
  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    const line = raw.trim();
    if (!line) {
      out.push(raw);
      continue;
    }
    if (line.charAt(0) === '#') {
      if (line.toUpperCase().indexOf('#EXT-X-STREAM-INF') === 0) {
        expectVariant = true;
        out.push(line);
        continue;
      }
      const uriMatch = URI_ATTR_REG.exec(line);
      if (uriMatch) {
        const absUri = resolveRelativeUrl(baseUrl, uriMatch[1]);
        if (isAllowedUpstreamUrl(absUri)) {
          out.push(line.replace(URI_ATTR_REG, `URI="${absUri}"`));
        }
      } else {
        out.push(line);
      }
      continue;
    }
    const absUrl = resolveRelativeUrl(baseUrl, line);
    if (!isAllowedUpstreamUrl(absUrl)) {
      expectVariant = false;
      continue;
    }
    const id = registerUrl(absUrl);
    if (expectVariant) {
      expectVariant = false;
      out.push(`${proxyOrigin}/m/${id}.m3u8`);
    } else {
      out.push(`${proxyOrigin}/s/${id}.ts`);
    }
  }
  return out.join('\n');
}
