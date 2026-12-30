import { http, socket } from '@kit.NetworkKit';
import { resolveRelativeUrl } from '../../services/PlaySourceProbeTypes';
import {
  MAX_PLAYLIST_BYTES,
  STREAM_200_HEADER,
  TS_PACKET_SIZE,
  buildChunkFrame,
  buildSimpleHttpHeader,
  concatUint8,
  decodeUtf8,
  encodeUtf8,
  findStrictTsSyncOffsetFrom,
  hasDisguisedPlaylistSegment,
  isAllowedUpstreamUrl,
  parseRequestLine,
  readHeaderValue,
  rewriteHlsPlaylist,
  toExactBuffer
} from './HlsStripUtil';

const PROXY_HOST = '127.0.0.1';
const PROXY_USER_AGENT = 'Mozilla/5.0 (Mobile; OpenHarmony)';
const MAX_REGISTRY_ENTRIES = 4000;
const MAX_REQ_HEADER_BYTES = 16 * 1024;
const MAX_TS_SNIFF_BYTES = 64 * 1024;
const MAX_PENDING_SEND_BYTES = 8 * 1024 * 1024;
const STREAM_CONNECT_TIMEOUT_MS = 8000;
const STREAM_READ_TIMEOUT_MS = 20000;
const PLAYLIST_TIMEOUT_MS = 8000;

/**
 * 端侧本地 HTTP 流式代理（127.0.0.1 随机端口）：
 * 仅对分片使用 .jpeg/.png 等伪装后缀的 HLS 清单启用；
 * 将分片后缀改写为 .ts、响应头改为 video/mp2t，并剥离分片开头假图片头后透传 MPEG-TS。
 */
export class HlsStripProxy {
  private static instance: HlsStripProxy | null = null;
  private server: socket.TCPSocketServer | null = null;
  private port: number = 0;
  private startPromise: Promise<number> | null = null;
  private nextId: number = 1;
  private urlRegistry: Map<string, string> = new Map<string, string>();
  private urlToId: Map<string, string> = new Map<string, string>();
  private urlOrder: string[] = [];
  private seedPlaylists: Map<string, string> = new Map<string, string>();

  static getInstance(): HlsStripProxy {
    if (!HlsStripProxy.instance) {
      HlsStripProxy.instance = new HlsStripProxy();
    }
    return HlsStripProxy.instance;
  }

  /** 判断媒体清单是否包含伪装后缀分片 */
  static shouldProxyPlaylist(text: string): boolean {
    return hasDisguisedPlaylistSegment(text);
  }

  private async ensureStarted(): Promise<number> {
    if (this.port > 0 && this.server) {
      return this.port;
    }
    if (this.startPromise) {
      return this.startPromise;
    }
    this.startPromise = this.startServerInternal();
    try {
      return await this.startPromise;
    } catch (err) {
      this.startPromise = null;
      this.server = null;
      this.port = 0;
      throw err instanceof Error ? err : new Error(`${err}`);
    }
  }

  private async startServerInternal(): Promise<number> {
    const server = socket.constructTCPSocketServerInstance();
    server.on('connect', (conn: socket.TCPSocketConnection) => {
      this.handleConnection(conn);
    });
    const addr: socket.NetAddress = { address: PROXY_HOST, port: 0, family: 1 };
    let boundPort = 0;
    try {
      await server.listen(addr);
      const local = await server.getLocalAddress();
      boundPort = local && local.port !== undefined ? local.port : 0;
    } catch (err) {
      throw err instanceof Error ? err : new Error(`${err}`);
    }
    if (boundPort <= 0) {
      throw new Error('HlsStripProxy failed to bind local port');
    }
    this.server = server;
    this.port = boundPort;
    console.info(`[HlsStripProxy] started on http://${PROXY_HOST}:${this.port}`);
    return this.port;
  }

  private registerUrl(url: string): string {
    const existing = this.urlToId.get(url);
    if (existing !== undefined) {
      return existing;
    }
    const id = `${this.nextId++}`;
    this.urlRegistry.set(id, url);
    this.urlToId.set(url, id);
    this.urlOrder.push(id);
    if (this.urlOrder.length > MAX_REGISTRY_ENTRIES) {
      const oldest = this.urlOrder.shift();
      if (oldest !== undefined) {
        const oldUrl = this.urlRegistry.get(oldest);
        this.urlRegistry.delete(oldest);
        this.seedPlaylists.delete(oldest);
        if (oldUrl !== undefined && this.urlToId.get(oldUrl) === oldest) {
          this.urlToId.delete(oldUrl);
        }
      }
    }
    return id;
  }

  /** 注册需要剥离伪装头的媒体清单并返回本地代理播放地址 */
  async registerPlaylist(playlistUrl: string, playlistText: string): Promise<string> {
    if (!isAllowedUpstreamUrl(playlistUrl)) {
      throw new Error('Disallowed upstream playlist URL');
    }
    const port = await this.ensureStarted();
    const id = this.registerUrl(playlistUrl);
    const proxyOrigin = `http://${PROXY_HOST}:${port}`;
    const rewritten = rewriteHlsPlaylist(playlistText, playlistUrl, proxyOrigin, (absUrl: string) => {
      return this.registerUrl(absUrl);
    });
    this.seedPlaylists.set(id, rewritten);
    return `${proxyOrigin}/m/${id}.m3u8`;
  }

  private handleConnection(conn: socket.TCPSocketConnection): void {
    const chunks: Uint8Array[] = [];
    let totalBytes = 0;
    let handled = false;
    let closed = false;
    let pendingBytes = 0;
    let upstream: http.HttpRequest | null = null;
    let sendChain: Promise<void> = Promise.resolve();

    const markClosed = () => {
      if (closed) {
        return;
      }
      closed = true;
      if (upstream) {
        const req = upstream;
        upstream = null;
        try { req.destroy(); } catch (_e) {}
      }
    };

    const setUpstream = (req: http.HttpRequest | null) => {
      upstream = req;
    };

    const enqueueSend = (data: ArrayBuffer | string) => {
      if (closed) {
        return;
      }
      const size = typeof data === 'string' ? data.length : data.byteLength;
      if (pendingBytes + size > MAX_PENDING_SEND_BYTES) {
        markClosed();
        conn.close().catch(() => {});
        return;
      }
      pendingBytes += size;
      sendChain = sendChain.then(() => {
        if (closed) {
          pendingBytes = Math.max(0, pendingBytes - size);
          return Promise.resolve();
        }
        return conn.send({ data }).catch(() => {
          markClosed();
        }).finally(() => {
          pendingBytes = Math.max(0, pendingBytes - size);
        });
      });
    };

    const enqueueClose = () => {
      sendChain = sendChain.then(() => {
        markClosed();
        return conn.close().catch(() => {});
      });
    };

    const sendSimpleResponse = (status: number, reason: string, contentType: string, bodyBytes?: Uint8Array) => {
      const len = bodyBytes ? bodyBytes.byteLength : 0;
      enqueueSend(buildSimpleHttpHeader(status, reason, contentType, len));
      if (bodyBytes && bodyBytes.byteLength > 0) {
        enqueueSend(toExactBuffer(bodyBytes));
      }
      enqueueClose();
    };

    conn.on('close', () => { markClosed(); });
    conn.on('error', () => { markClosed(); });
    conn.on('message', (info: socket.SocketMessageInfo) => {
      if (handled || closed) {
        return;
      }
      const chunk = new Uint8Array(info.message).slice();
      chunks.push(chunk);
      totalBytes += chunk.byteLength;
      if (totalBytes > MAX_REQ_HEADER_BYTES) {
        handled = true;
        sendSimpleResponse(431, 'Request Header Fields Too Large', 'text/plain');
        return;
      }
      const text = decodeUtf8(concatUint8(chunks, totalBytes));
      if (text.indexOf('\r\n\r\n') < 0) {
        return;
      }
      handled = true;
      const reqLine = parseRequestLine(text);
      if (!reqLine) {
        sendSimpleResponse(400, 'Bad Request', 'text/plain');
        return;
      }
      if (reqLine.method !== 'GET' && reqLine.method !== 'HEAD') {
        sendSimpleResponse(405, 'Method Not Allowed', 'text/plain');
        return;
      }
      if (reqLine.path.indexOf('/m/') === 0 && reqLine.path.endsWith('.m3u8')) {
        const id = reqLine.path.substring(3, reqLine.path.length - 5);
        this.servePlaylist(id, reqLine.method === 'HEAD', sendSimpleResponse, setUpstream, () => closed);
        return;
      }
      if (reqLine.path.indexOf('/s/') === 0 && reqLine.path.endsWith('.ts')) {
        const id = reqLine.path.substring(3, reqLine.path.length - 3);
        if (reqLine.method === 'HEAD') {
          sendSimpleResponse(200, 'OK', 'video/mp2t');
          return;
        }
        this.serveSegment(id, enqueueSend, enqueueClose, sendSimpleResponse, setUpstream, () => closed);
        return;
      }
      sendSimpleResponse(404, 'Not Found', 'text/plain');
    });
  }

  private async servePlaylist(
    id: string,
    headOnly: boolean,
    sendSimple: (status: number, reason: string, contentType: string, body?: Uint8Array) => void,
    setUpstream: (req: http.HttpRequest | null) => void,
    isClosed: () => boolean
  ): Promise<void> {
    const upstreamUrl = this.urlRegistry.get(id);
    if (!upstreamUrl) {
      sendSimple(404, 'Not Found', 'text/plain');
      return;
    }
    if (!isAllowedUpstreamUrl(upstreamUrl)) {
      sendSimple(403, 'Forbidden', 'text/plain');
      return;
    }
    const contentType = 'application/vnd.apple.mpegurl; charset=utf-8';
    if (headOnly) {
      sendSimple(200, 'OK', contentType);
      return;
    }
    const seeded = this.seedPlaylists.get(id);
    if (seeded !== undefined) {
      this.seedPlaylists.delete(id);
      sendSimple(200, 'OK', contentType, encodeUtf8(seeded));
      return;
    }
    const client = http.createHttp();
    setUpstream(client);
    let finalUrl = upstreamUrl;
    const bodyChunks: Uint8Array[] = [];
    let bodyLen = 0;
    let overflowed = false;
    let blocked = false;
    try {
      client.on('headersReceive', (header: Object) => {
        const loc = readHeaderValue(header, 'location').trim();
        if (loc) {
          const nextUrl = resolveRelativeUrl(finalUrl, loc);
          if (!isAllowedUpstreamUrl(nextUrl)) {
            blocked = true;
            try { client.destroy(); } catch (_e) {}
            return;
          }
          finalUrl = nextUrl;
          bodyChunks.length = 0;
          bodyLen = 0;
        }
      });
      client.on('dataReceive', (chunk: ArrayBuffer) => {
        if (isClosed() || overflowed || blocked) {
          return;
        }
        if (bodyLen + chunk.byteLength > MAX_PLAYLIST_BYTES) {
          overflowed = true;
          try { client.destroy(); } catch (_e) {}
          return;
        }
        const copy = new Uint8Array(chunk).slice();
        bodyChunks.push(copy);
        bodyLen += copy.byteLength;
      });
      const code = await client.requestInStream(upstreamUrl, {
        method: http.RequestMethod.GET,
        connectTimeout: PLAYLIST_TIMEOUT_MS,
        readTimeout: PLAYLIST_TIMEOUT_MS,
        header: { 'User-Agent': PROXY_USER_AGENT, 'Accept': '*/*' }
      });
      if (isClosed()) {
        return;
      }
      if (blocked) {
        sendSimple(403, 'Forbidden', 'text/plain');
        return;
      }
      if (overflowed || code < 200 || code >= 300) {
        sendSimple(code >= 400 ? code : 502, 'Bad Gateway', 'text/plain');
        return;
      }
      const rawText = decodeUtf8(concatUint8(bodyChunks, bodyLen));
      if (rawText.indexOf('#EXTM3U') < 0) {
        sendSimple(502, 'Bad Gateway', 'text/plain');
        return;
      }
      const proxyOrigin = `http://${PROXY_HOST}:${this.port}`;
      const rewritten = rewriteHlsPlaylist(rawText, finalUrl, proxyOrigin, (absUrl: string) => {
        return this.registerUrl(absUrl);
      });
      sendSimple(200, 'OK', contentType, encodeUtf8(rewritten));
    } catch (_e) {
      if (!isClosed()) {
        sendSimple(blocked ? 403 : 502, blocked ? 'Forbidden' : 'Bad Gateway', 'text/plain');
      }
    } finally {
      setUpstream(null);
      try { client.destroy(); } catch (_e) {}
    }
  }

  private serveSegment(
    id: string,
    enqueueSend: (data: ArrayBuffer | string) => void,
    enqueueClose: () => void,
    sendSimple: (status: number, reason: string, contentType: string) => void,
    setUpstream: (req: http.HttpRequest | null) => void,
    isClosed: () => boolean
  ): void {
    const upstreamUrl = this.urlRegistry.get(id);
    if (!upstreamUrl) {
      sendSimple(404, 'Not Found', 'text/plain');
      return;
    }
    if (!isAllowedUpstreamUrl(upstreamUrl)) {
      sendSimple(403, 'Forbidden', 'text/plain');
      return;
    }
    const client = http.createHttp();
    setUpstream(client);

    let finalUrl = upstreamUrl;
    let headerSent = false;
    let blocked = false;
    let sniffBuf: Uint8Array | null = null;
    let sniffLen = 0;

    const sendStreamHeader = () => {
      if (headerSent || isClosed()) {
        return;
      }
      headerSent = true;
      enqueueSend(STREAM_200_HEADER);
    };

    const flushRemainingSniff = () => {
      if (headerSent || sniffLen <= 0 || !sniffBuf || isClosed()) {
        return;
      }
      const offset = findStrictTsSyncOffsetFrom(sniffBuf, sniffLen, 0);
      sendStreamHeader();
      const start = offset > 0 ? offset : 0;
      enqueueSend(buildChunkFrame(sniffBuf.subarray(start, sniffLen)));
      sniffBuf = null;
      sniffLen = 0;
    };

    client.on('headersReceive', (header: Object) => {
      const loc = readHeaderValue(header, 'location').trim();
      if (loc) {
        const nextUrl = resolveRelativeUrl(finalUrl, loc);
        if (!isAllowedUpstreamUrl(nextUrl)) {
          blocked = true;
          try { client.destroy(); } catch (_e) {}
          return;
        }
        finalUrl = nextUrl;
        sniffLen = 0;
      }
    });

    client.on('dataReceive', (chunk: ArrayBuffer) => {
      if (isClosed() || blocked) {
        return;
      }
      const copy = new Uint8Array(chunk).slice();
      if (copy.byteLength === 0) {
        return;
      }
      if (headerSent) {
        enqueueSend(buildChunkFrame(copy));
        return;
      }
      // 预分配单缓冲 + 增量扫描（避免 O(n^2) 重复拼接与全量扫描）
      if (!sniffBuf && copy.byteLength >= MAX_TS_SNIFF_BYTES) {
        const offset = findStrictTsSyncOffsetFrom(copy, MAX_TS_SNIFF_BYTES, 0);
        sendStreamHeader();
        enqueueSend(buildChunkFrame(offset > 0 ? copy.subarray(offset) : copy));
        return;
      }
      if (!sniffBuf) {
        sniffBuf = new Uint8Array(MAX_TS_SNIFF_BYTES);
      }
      const prevLen = sniffLen;
      const take = Math.min(copy.byteLength, MAX_TS_SNIFF_BYTES - sniffLen);
      sniffBuf.set(copy.subarray(0, take), sniffLen);
      sniffLen += take;
      const scanStart = Math.max(0, prevLen - TS_PACKET_SIZE * 2);
      const offset = findStrictTsSyncOffsetFrom(sniffBuf, sniffLen, scanStart);
      if (offset >= 0 || sniffLen >= MAX_TS_SNIFF_BYTES) {
        sendStreamHeader();
        const start = offset > 0 ? offset : 0;
        enqueueSend(buildChunkFrame(sniffBuf.subarray(start, sniffLen)));
        sniffBuf = null;
        sniffLen = 0;
        if (take < copy.byteLength) {
          enqueueSend(buildChunkFrame(copy.subarray(take)));
        }
      }
    });

    client.requestInStream(upstreamUrl, {
      method: http.RequestMethod.GET,
      connectTimeout: STREAM_CONNECT_TIMEOUT_MS,
      readTimeout: STREAM_READ_TIMEOUT_MS,
      header: { 'User-Agent': PROXY_USER_AGENT, 'Accept': '*/*' }
    }).then((code: number) => {
      if (isClosed()) {
        return;
      }
      if (blocked) {
        if (!headerSent) sendSimple(403, 'Forbidden', 'text/plain');
        else enqueueClose();
        return;
      }
      if (code < 200 || code >= 300) {
        if (!headerSent) sendSimple(code >= 400 ? code : 502, 'Bad Gateway', 'text/plain');
        else enqueueClose();
        return;
      }
      flushRemainingSniff();
      if (headerSent) {
        enqueueSend('0\r\n\r\n');
        enqueueClose();
      } else {
        sendSimple(200, 'OK', 'video/mp2t');
      }
    }).catch(() => {
      if (isClosed()) return;
      if (!headerSent) sendSimple(blocked ? 403 : 502, blocked ? 'Forbidden' : 'Bad Gateway', 'text/plain');
      else enqueueClose();
    }).finally(() => {
      setUpstream(null);
      try { client.destroy(); } catch (_e) {}
    });
  }
}
