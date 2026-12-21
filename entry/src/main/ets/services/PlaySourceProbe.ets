import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import {
  LinkedDeadline,
  PROBE_CONCURRENCY,
  PROBE_DEFAULT_TIMEOUT_MS,
  PROBE_HANDSHAKE_TIMEOUT_MS,
  PROBE_MAX_DOWNLOAD_MS,
  PROBE_MAX_PLAYLIST_BYTES,
  PROBE_MAX_SAMPLE_SEGMENTS,
  PROBE_SAMPLE_BYTES,
  PROBE_USER_AGENT,
  ProbeCancelToken,
  ProbeOptions,
  ProbeTarget,
  SourceProbeResult,
  extractFirstUrl,
  isBinaryStreamContentType,
  isProgressiveUrl,
  parseMasterPlaylistUrl,
  parseSegmentUrls,
  resolveRelativeUrl
} from './PlaySourceProbeTypes';

export {
  ProbeCancelToken,
  ProbeOptions,
  ProbeStatus,
  ProbeTarget,
  SourceProbeResult,
  formatProbeLabel,
  formatSpeedLabel,
  pickBestProbeResult
} from './PlaySourceProbeTypes';

interface StreamSample {
  bytes: number;
  ttfbMs: number;
  downloadMs: number;
  totalMs: number;
}

interface PlaylistResult {
  text: string;
  finalUrl: string;
  ttfbMs: number;
}

interface InitialProbeResponse {
  statusCode: number;
  finalUrl: string;
  isBinary: boolean;
  bodyBytes: Uint8Array;
  receivedBytes: number;
  ttfbMs: number;
  downloadMs: number;
  totalMs: number;
}

function readHeaderValue(headerObj: Object | undefined, targetKey: string): string {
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

function decodeUtf8(bytes: Uint8Array): string {
  try {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  } catch (_e) {
    return '';
  }
}

function concatChunks(chunks: Uint8Array[], total: number): Uint8Array {
  const merged = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < chunks.length; i++) {
    merged.set(chunks[i], offset);
    offset += chunks[i].length;
  }
  return merged;
}

function buildProbeHeaders(): Record<string, string> {
  return {
    'User-Agent': PROBE_USER_AGENT,
    'Accept': '*/*'
  };
}

function streamRequest(
  url: string,
  maxBytes: number,
  deadline: LinkedDeadline,
  expectBinary: boolean,
  handshakeMs: number,
  timeoutMs: number
): Promise<InitialProbeResponse> {
  return new Promise<InitialProbeResponse>((resolve, reject) => {
    if (deadline.isOuterCancelled()) {
      reject(new Error('aborted'));
      return;
    }
    if (deadline.isTimedOut()) {
      reject(new Error('timeout'));
      return;
    }
    const client = http.createHttp();
    const start = Date.now();
    let currentUrl = url;
    let headersAt = 0;
    let firstChunkAt = 0;
    let lastChunkAt = 0;
    let binaryMode = expectBinary;
    let receivedBytes = 0;
    const chunks: Uint8Array[] = [];
    let settled = false;

    const finishOk = (statusCode: number) => {
      if (settled) {
        return;
      }
      settled = true;
      deadline.inner.removeListener(abortHandler);
      try {
        client.destroy();
      } catch (_e) {
      }
      const endAt = lastChunkAt > 0 ? lastChunkAt : Date.now();
      const safeHeaders = headersAt > 0 ? headersAt : endAt;
      resolve({
        statusCode,
        finalUrl: currentUrl,
        isBinary: binaryMode,
        bodyBytes: binaryMode ? new Uint8Array(0) : concatChunks(chunks, receivedBytes),
        receivedBytes,
        ttfbMs: Math.max(1, safeHeaders - start),
        downloadMs: Math.max(0, endAt - safeHeaders),
        totalMs: Math.max(0, endAt - start)
      });
    };

    const finishErr = (reason: string) => {
      if (settled) {
        return;
      }
      settled = true;
      deadline.inner.removeListener(abortHandler);
      try {
        client.destroy();
      } catch (_e) {
      }
      reject(new Error(reason));
    };

    const abortHandler = () => {
      if (settled) {
        return;
      }
      if (deadline.isOuterCancelled()) {
        finishErr('aborted');
        return;
      }
      // 已采样到部分媒体字节且触发总超时时，保留实测结果
      if (binaryMode && deadline.isTimedOut() && receivedBytes > 0) {
        finishOk(200);
        return;
      }
      finishErr(deadline.isTimedOut() ? 'timeout' : 'aborted');
    };

    deadline.inner.addListener(abortHandler);

    client.on('headersReceive', (header: Object) => {
      if (settled) {
        return;
      }
      // 跟踪 301/302 重定向目标地址，保证相对路径分片/子列表按真实最终地址解析
      const loc = readHeaderValue(header, 'location').trim();
      if (loc) {
        currentUrl = resolveRelativeUrl(currentUrl, loc);
        // 重定向中间跳可能附带 text/html，重置正文缓冲且不提前判定失败
        headersAt = 0;
        firstChunkAt = 0;
        lastChunkAt = 0;
        receivedBytes = 0;
        chunks.length = 0;
        return;
      }
      if (headersAt === 0) {
        headersAt = Date.now();
        deadline.clearHandshake();
      }
      const ctype = readHeaderValue(header, 'content-type').toLowerCase();
      if (!expectBinary && isBinaryStreamContentType(ctype)) {
        binaryMode = true;
      }
    });

    client.on('dataReceive', (chunk: ArrayBuffer) => {
      if (settled) {
        return;
      }
      const now = Date.now();
      if (headersAt === 0) {
        headersAt = now;
        deadline.clearHandshake();
      }
      if (firstChunkAt === 0) {
        firstChunkAt = now;
      }
      lastChunkAt = now;
      const view = new Uint8Array(chunk);
      const limit = binaryMode ? maxBytes : PROBE_MAX_PLAYLIST_BYTES;
      const remain = limit - receivedBytes;
      if (remain > 0) {
        const take = view.length > remain ? view.subarray(0, remain) : view;
        if (!binaryMode) {
          chunks.push(take.slice());
        }
        receivedBytes += take.length;
      }
      const elapsedSample = now - firstChunkAt;
      if (binaryMode && (receivedBytes >= limit || (elapsedSample >= PROBE_MAX_DOWNLOAD_MS && receivedBytes > 0))) {
        finishOk(200);
      } else if (!binaryMode && receivedBytes >= limit) {
        finishOk(200);
      }
    });

    client.requestInStream(url, {
      method: http.RequestMethod.GET,
      connectTimeout: handshakeMs,
      readTimeout: timeoutMs,
      header: buildProbeHeaders()
    }).then((statusCode: number) => {
      if (settled) {
        return;
      }
      if (statusCode < 200 || statusCode >= 300) {
        finishErr(`http_${statusCode}`);
        return;
      }
      finishOk(statusCode);
    }).catch((err: Object) => {
      if (settled) {
        return;
      }
      if (deadline.isOuterCancelled()) {
        finishErr('aborted');
        return;
      }
      if (binaryMode && deadline.isTimedOut() && receivedBytes > 0) {
        finishOk(200);
        return;
      }
      finishErr(deadline.isTimedOut() ? 'timeout' : `${err}`);
    });
  });
}

async function sampleBinaryStream(
  url: string,
  maxBytes: number,
  deadline: LinkedDeadline,
  handshakeMs: number,
  timeoutMs: number
): Promise<StreamSample> {
  const resp = await streamRequest(url, maxBytes, deadline, true, handshakeMs, timeoutMs);
  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    throw new Error(`http_${resp.statusCode}`);
  }
  if (resp.receivedBytes <= 0) {
    throw new Error('empty');
  }
  return {
    bytes: Math.min(resp.receivedBytes, maxBytes),
    ttfbMs: resp.ttfbMs,
    downloadMs: resp.downloadMs,
    totalMs: resp.totalMs
  };
}

async function fetchPlaylistText(
  url: string,
  deadline: LinkedDeadline,
  handshakeMs: number,
  timeoutMs: number
): Promise<PlaylistResult> {
  const resp = await streamRequest(url, PROBE_MAX_PLAYLIST_BYTES, deadline, false, handshakeMs, timeoutMs);
  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    throw new Error(`http_${resp.statusCode}`);
  }
  const text = decodeUtf8(resp.bodyBytes);
  if (text.indexOf('#EXTM3U') < 0) {
    throw new Error('invalid_m3u8');
  }
  return { text, finalUrl: resp.finalUrl || url, ttfbMs: resp.ttfbMs };
}

function buildOkResult(sourceId: string, bytes: number, downloadMs: number, totalMs: number, pingMs: number): SourceProbeResult {
  const speedKBps = bytes / 1024 / (Math.max(downloadMs, 15) / 1000);
  const score = bytes / 1024 / (Math.max(totalMs, 15) / 1000);
  return { sourceId, status: 'ok', pingMs: Math.round(pingMs), speedKBps, score };
}

async function probeOneUrl(
  sourceId: string,
  rawUrl: string,
  timeoutMs: number,
  handshakeMs: number,
  sampleBytes: number,
  maxSampleSegments: number,
  cancelToken?: ProbeCancelToken
): Promise<SourceProbeResult> {
  const url = extractFirstUrl(rawUrl);
  const deadline = new LinkedDeadline(timeoutMs, handshakeMs, cancelToken);
  const probeStart = Date.now();
  try {
    if (isProgressiveUrl(url)) {
      const sample = await sampleBinaryStream(url, sampleBytes, deadline, handshakeMs, timeoutMs);
      return buildOkResult(sourceId, sample.bytes, sample.downloadMs, sample.totalMs, sample.ttfbMs);
    }

    const firstResp = await streamRequest(url, sampleBytes, deadline, false, handshakeMs, timeoutMs);
    if (firstResp.statusCode < 200 || firstResp.statusCode >= 300) {
      console.warn(`[PlaySourceProbe] ${sourceId} http=${firstResp.statusCode} url=${url}`);
      return { sourceId, status: 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
    }
    if (firstResp.isBinary) {
      if (firstResp.receivedBytes <= 0) {
        return { sourceId, status: 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
      }
      const bytes = Math.min(firstResp.receivedBytes, sampleBytes);
      return buildOkResult(sourceId, bytes, firstResp.downloadMs, firstResp.totalMs, firstResp.ttfbMs);
    }

    const firstText = decodeUtf8(firstResp.bodyBytes);
    if (firstText.indexOf('#EXTM3U') < 0) {
      console.warn(`[PlaySourceProbe] ${sourceId} invalid_m3u8 finalUrl=${firstResp.finalUrl}`);
      return { sourceId, status: 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
    }
    const firstPlaylist: PlaylistResult = {
      text: firstText,
      finalUrl: firstResp.finalUrl || url,
      ttfbMs: firstResp.ttfbMs
    };
    const variantUrl = parseMasterPlaylistUrl(firstPlaylist.text, firstPlaylist.finalUrl);
    const mediaPlaylist = variantUrl
      ? await fetchPlaylistText(variantUrl, deadline, handshakeMs, timeoutMs)
      : firstPlaylist;

    const segments = parseSegmentUrls(mediaPlaylist.text, mediaPlaylist.finalUrl, maxSampleSegments);
    if (segments.length === 0) {
      console.warn(`[PlaySourceProbe] ${sourceId} no_segments finalUrl=${mediaPlaylist.finalUrl}`);
      return { sourceId, status: 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
    }

    let totalBytes = 0;
    let totalDownloadMs = 0;
    let firstSegTtfb = 0;
    for (let i = 0; i < segments.length; i++) {
      if (totalBytes >= sampleBytes || totalDownloadMs >= PROBE_MAX_DOWNLOAD_MS || deadline.isTimedOut() || deadline.isOuterCancelled()) {
        break;
      }
      try {
        const sample = await sampleBinaryStream(segments[i], sampleBytes - totalBytes, deadline, handshakeMs, timeoutMs);
        if (firstSegTtfb === 0) {
          firstSegTtfb = sample.ttfbMs;
        }
        totalBytes += sample.bytes;
        totalDownloadMs += sample.downloadMs;
      } catch (segErr) {
        if (deadline.isOuterCancelled()) {
          throw new Error('aborted');
        }
        if (deadline.isTimedOut() && totalBytes > 0) {
          break;
        }
        console.warn(`[PlaySourceProbe] ${sourceId} seg_err=${segErr} seg=${segments[i]}`);
        throw new Error(deadline.isTimedOut() ? 'timeout' : 'unreachable');
      }
    }

    if (deadline.isOuterCancelled()) {
      throw new Error('aborted');
    }
    if (totalBytes <= 0) {
      return { sourceId, status: deadline.isTimedOut() ? 'timeout' : 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
    }
    const totalElapsedMs = Math.max(Date.now() - probeStart, 15);
    return buildOkResult(sourceId, totalBytes, totalDownloadMs, totalElapsedMs, firstSegTtfb > 0 ? firstSegTtfb : mediaPlaylist.ttfbMs);
  } catch (err) {
    if (deadline.isOuterCancelled() || (err instanceof Error && err.message === 'aborted')) {
      throw new Error('aborted');
    }
    const timedOut = deadline.isTimedOut() || (err instanceof Error && err.message === 'timeout');
    console.warn(`[PlaySourceProbe] ${sourceId} fail timedOut=${timedOut} err=${err} url=${url}`);
    return { sourceId, status: timedOut ? 'timeout' : 'unreachable', pingMs: 0, speedKBps: 0, score: -1 };
  } finally {
    deadline.dispose();
  }
}

/** 测速多条播放源 */
export async function probePlaySources(
  targets: ProbeTarget[],
  options?: ProbeOptions
): Promise<SourceProbeResult[]> {
  if (targets.length === 0) {
    return [];
  }
  const timeoutMs = options?.timeoutMs ?? PROBE_DEFAULT_TIMEOUT_MS;
  const handshakeMs = options?.handshakeTimeoutMs ?? PROBE_HANDSHAKE_TIMEOUT_MS;
  const sampleBytes = options?.sampleBytes ?? PROBE_SAMPLE_BYTES;
  const maxSampleSegments = options?.maxSampleSegments ?? PROBE_MAX_SAMPLE_SEGMENTS;
  const concurrency = Math.max(1, options?.concurrency ?? PROBE_CONCURRENCY);
  const cancelToken = options?.cancelToken;
  const results: Array<SourceProbeResult | null> = new Array(targets.length).fill(null);
  let cursor = 0;

  const worker = async (): Promise<void> => {
    while (!(cancelToken ? cancelToken.isCancelled() : false)) {
      const index = cursor++;
      if (index >= targets.length) {
        return;
      }
      const target = targets[index];
      const url = (target.url || '').trim();
      if (!url) {
        const skipped: SourceProbeResult = { sourceId: target.sourceId, status: 'skipped', pingMs: 0, speedKBps: 0, score: -1 };
        results[index] = skipped;
        if (options?.onResult) {
          options.onResult(skipped);
        }
        continue;
      }
      if (options?.onStart) {
        options.onStart(target.sourceId);
      }
      try {
        const res = await probeOneUrl(
          target.sourceId,
          url,
          timeoutMs,
          handshakeMs,
          sampleBytes,
          maxSampleSegments,
          cancelToken
        );
        results[index] = res;
        if (!(cancelToken ? cancelToken.isCancelled() : false) && options?.onResult) {
          options.onResult(res);
        }
      } catch (workerErr) {
        if (cancelToken && cancelToken.isCancelled()) {
          return;
        }
        console.warn(`[PlaySourceProbe] ${target.sourceId} worker_err=${workerErr}`);
        const fallback: SourceProbeResult = {
          sourceId: target.sourceId,
          status: 'unreachable',
          pingMs: 0,
          speedKBps: 0,
          score: -1
        };
        results[index] = fallback;
        if (options?.onResult) {
          options.onResult(fallback);
        }
      }
    }
  };

  const workerCount = Math.min(concurrency, targets.length);
  const workers: Promise<void>[] = [];
  for (let i = 0; i < workerCount; i++) {
    workers.push(worker());
  }
  await Promise.all(workers);

  const finalList: SourceProbeResult[] = [];
  for (let i = 0; i < targets.length; i++) {
    finalList.push(results[i] || { sourceId: targets[i].sourceId, status: 'skipped', pingMs: 0, speedKBps: 0, score: -1 });
  }
  return finalList;
}
