import { http } from '@kit.NetworkKit';

export interface TsSegmentSignature {
  hasPts: boolean;
  pts: number;
  codecSig: string;
}

interface PmtVideoInfo {
  videoPid: number;
  streamType: number;
}

interface PesHeaderInfo {
  hasPts: boolean;
  pts: number;
  esOffset: number;
}

const TS_PACKET_SIZE = 188;
const TS_SYNC_BYTE = 0x47;
const STREAM_TYPE_H264 = 0x1b;
const STREAM_TYPE_H265 = 0x24;
const STREAM_TYPE_MPEG2 = 0x02;
const PROBE_RANGE_BYTES = 32 * 1024;
const MAX_VIDEO_ES_BYTES = 24 * 1024;

export class MpegTsHeader {
  private static toHex(bytes: Uint8Array, start: number, len: number): string {
    const end = Math.min(bytes.length, start + len);
    let out = '';
    for (let i = start; i < end; i++) {
      out += bytes[i].toString(16).padStart(2, '0');
    }
    return out;
  }

  private static findSyncOffset(bytes: Uint8Array): number {
    const limit = Math.min(bytes.length, TS_PACKET_SIZE * 2);
    for (let i = 0; i < limit; i++) {
      if (bytes[i] !== TS_SYNC_BYTE) continue;
      const nextOk = i + TS_PACKET_SIZE >= bytes.length || bytes[i + TS_PACKET_SIZE] === TS_SYNC_BYTE;
      const thirdOk = i + TS_PACKET_SIZE * 2 >= bytes.length || bytes[i + TS_PACKET_SIZE * 2] === TS_SYNC_BYTE;
      if (nextOk && thirdOk) return i;
    }
    return -1;
  }

  private static parsePatForPmtPid(payload: Uint8Array): number {
    if (payload.length < 13) return -1;
    const secStart = 1 + payload[0];
    if (secStart + 12 > payload.length || payload[secStart] !== 0x00) return -1;
    const secLen = ((payload[secStart + 1] & 0x0f) << 8) | payload[secStart + 2];
    const loopStart = secStart + 8;
    const loopEnd = Math.min(payload.length, secStart + 3 + secLen - 4);
    for (let i = loopStart; i + 4 <= loopEnd; i += 4) {
      const programNum = (payload[i] << 8) | payload[i + 1];
      const pid = ((payload[i + 2] & 0x1f) << 8) | payload[i + 3];
      if (programNum !== 0) return pid;
    }
    return -1;
  }

  private static parsePmtForVideoPid(payload: Uint8Array): PmtVideoInfo | undefined {
    if (payload.length < 17) return undefined;
    const secStart = 1 + payload[0];
    if (secStart + 12 > payload.length || payload[secStart] !== 0x02) return undefined;
    const secLen = ((payload[secStart + 1] & 0x0f) << 8) | payload[secStart + 2];
    const progInfoLen = ((payload[secStart + 10] & 0x0f) << 8) | payload[secStart + 11];
    let pos = secStart + 12 + progInfoLen;
    const loopEnd = Math.min(payload.length, secStart + 3 + secLen - 4);
    while (pos + 5 <= loopEnd) {
      const streamType = payload[pos];
      const elemPid = ((payload[pos + 1] & 0x1f) << 8) | payload[pos + 2];
      const esInfoLen = ((payload[pos + 3] & 0x0f) << 8) | payload[pos + 4];
      if (streamType === STREAM_TYPE_H264 || streamType === STREAM_TYPE_H265 || streamType === STREAM_TYPE_MPEG2) {
        return { videoPid: elemPid, streamType };
      }
      pos += 5 + esInfoLen;
    }
    return undefined;
  }

  private static parsePesHeader(payload: Uint8Array): PesHeaderInfo | undefined {
    if (payload.length < 9 || payload[0] !== 0x00 || payload[1] !== 0x00 || payload[2] !== 0x01) {
      return undefined;
    }
    const streamId = payload[3];
    if (streamId < 0xe0 || streamId > 0xef) return undefined;
    const ptsDtsFlags = (payload[7] >> 6) & 0x03;
    const headerDataLen = payload[8];
    const esOffset = 9 + headerDataLen;
    if (esOffset > payload.length) return undefined;

    let hasPts = false;
    let pts = 0;
    if ((ptsDtsFlags === 2 || ptsDtsFlags === 3) && payload.length >= 14) {
      const pts90k =
        (payload[9] & 0x0e) * 536870912 +
        payload[10] * 4194304 +
        (payload[11] & 0xfe) * 16384 +
        payload[12] * 128 +
        (payload[13] >> 1);
      hasPts = true;
      pts = pts90k / 90000;
    }
    return { hasPts, pts, esOffset };
  }

  private static extractSpsFromVideoEs(es: Uint8Array, streamType: number): string {
    for (let i = 0; i + 4 < es.length; i++) {
      if (es[i] !== 0x00 || es[i + 1] !== 0x00) continue;
      let nalOffset = -1;
      if (es[i + 2] === 0x01) nalOffset = i + 3;
      else if (i + 4 < es.length && es[i + 2] === 0x00 && es[i + 3] === 0x01) nalOffset = i + 4;
      if (nalOffset < 0 || nalOffset + 2 >= es.length) continue;

      const nalHeader = es[nalOffset];
      const isH265 = streamType === STREAM_TYPE_H265;
      const isSps = isH265 ? ((nalHeader >> 1) & 0x3f) === 33 : (nalHeader & 0x1f) === 7;
      if (!isSps) continue;

      const bodyStart = isH265 ? nalOffset + 2 : nalOffset + 1;
      let bodyEnd = Math.min(es.length, bodyStart + 12);
      for (let k = bodyStart; k + 2 < bodyEnd; k++) {
        if (
          es[k] === 0x00 &&
          es[k + 1] === 0x00 &&
          (es[k + 2] === 0x01 || (k + 3 < es.length && es[k + 2] === 0x00 && es[k + 3] === 0x01))
        ) {
          bodyEnd = k;
          break;
        }
      }
      if (bodyEnd <= bodyStart) continue;
      return (isH265 ? 'h265:' : 'h264:') + MpegTsHeader.toHex(es, bodyStart, bodyEnd - bodyStart);
    }
    return '';
  }

  static parse(bytes: Uint8Array): TsSegmentSignature {
    const syncOffset = MpegTsHeader.findSyncOffset(bytes);
    if (syncOffset < 0) return { hasPts: false, pts: 0, codecSig: '' };

    let pmtPid = -1;
    let videoPid = -1;
    let videoStreamType = -1;
    let hasPts = false;
    let firstPts = 0;
    const esChunks: Uint8Array[] = [];
    let esTotalLen = 0;

    for (let i = syncOffset; i + TS_PACKET_SIZE <= bytes.length; i += TS_PACKET_SIZE) {
      if (bytes[i] !== TS_SYNC_BYTE) continue;
      const pusi = (bytes[i + 1] & 0x40) !== 0;
      const pid = ((bytes[i + 1] & 0x1f) << 8) | bytes[i + 2];
      const afc = (bytes[i + 3] >> 4) & 0x03;
      if (afc === 0 || afc === 2) continue;

      let payloadOffset = i + 4;
      if (afc === 3) payloadOffset += 1 + bytes[i + 4];
      const packetEnd = i + TS_PACKET_SIZE;
      if (payloadOffset >= packetEnd) continue;
      const payload = bytes.subarray(payloadOffset, packetEnd);

      if (pid === 0x0000 && pusi && pmtPid < 0) {
        pmtPid = MpegTsHeader.parsePatForPmtPid(payload);
        continue;
      }
      if (pmtPid >= 0 && pid === pmtPid && pusi && videoPid < 0) {
        const info = MpegTsHeader.parsePmtForVideoPid(payload);
        if (info) {
          videoPid = info.videoPid;
          videoStreamType = info.streamType;
        }
        continue;
      }

      const isKnownVideoPid = videoPid >= 0 && pid === videoPid;
      let sliceToAppend: Uint8Array | undefined = undefined;
      if (pusi) {
        const pes = MpegTsHeader.parsePesHeader(payload);
        if (pes && (isKnownVideoPid || videoPid < 0)) {
          if (videoPid < 0) videoPid = pid;
          if (!hasPts && pes.hasPts) {
            hasPts = true;
            firstPts = pes.pts;
          }
          if (pes.esOffset < payload.length) {
            sliceToAppend = payload.subarray(pes.esOffset);
          }
        }
      } else if (isKnownVideoPid) {
        sliceToAppend = payload;
      }

      if (sliceToAppend && esTotalLen < MAX_VIDEO_ES_BYTES) {
        const take = Math.min(sliceToAppend.length, MAX_VIDEO_ES_BYTES - esTotalLen);
        esChunks.push(sliceToAppend.subarray(0, take));
        esTotalLen += take;
      }
    }

    let codecSig = '';
    if (esTotalLen > 0) {
      const merged = new Uint8Array(esTotalLen);
      let cursor = 0;
      for (let i = 0; i < esChunks.length; i++) {
        merged.set(esChunks[i], cursor);
        cursor += esChunks[i].length;
      }
      codecSig = MpegTsHeader.extractSpsFromVideoEs(merged, videoStreamType);
    }
    return { hasPts, pts: firstPts, codecSig };
  }

  static async fetchSignature(url: string, timeoutMs: number = 2500): Promise<TsSegmentSignature | undefined> {
    const client = http.createHttp();
    try {
      const res = await client.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        header: {
          'User-Agent': 'Mozilla/5.0 (Mobile; OpenHarmony)',
          'Range': `bytes=0-${PROBE_RANGE_BYTES - 1}`,
          'Accept': '*/*',
        }
      });
      if (res.responseCode < 200 || res.responseCode >= 300) {
        return undefined;
      }
      if (res.result instanceof ArrayBuffer) {
        const len = Math.min(res.result.byteLength, PROBE_RANGE_BYTES);
        if (len === 0) return undefined;
        return MpegTsHeader.parse(new Uint8Array(res.result, 0, len));
      }
      return undefined;
    } catch (_err) {
      return undefined;
    } finally {
      client.destroy();
    }
  }
}
