import { M3u8PlaylistParser, MediaBlock } from './M3u8PlaylistParser';
import {
  M3u8AdFilter,
  MAX_ISLAND_SEGMENTS,
  MAX_MIDROLL_DURATION,
  MAX_PREROLL_DURATION,
  NON_SEQ_FORMATS,
  StripM3u8Result,
} from './M3u8AdFilter';
import { MpegTsHeader, TsSegmentSignature } from './MpegTsHeader';

const DEFAULT_TIMEOUT_MS = 4500;
const DEFAULT_MAX_PROBES = 32;
const PROBE_CONCURRENCY = 8;
const OFFSET_MATCH_TOLERANCE_SEC = 1.5;
const TIMELINE_CONSERVATION_TOLERANCE_SEC = 2.5;
const MIN_AD_OFFSET_JUMP_SEC = 3.0;

class TimelineRun {
  blockIndices: number[] = [];
  startTime: number = 0;
  duration: number = 0;
  segmentCount: number = 0;
  hasPts: boolean = false;
  firstPts: number = 0;
  offset: number = 0;
  codecSig: string = '';
  hasUnresolved: boolean = true;
  dropped: boolean = false;
}

export class M3u8TsProbe {
  private static computeBlockStarts(blocks: MediaBlock[]): number[] {
    const starts: number[] = [];
    let acc = 0;
    for (let i = 0; i < blocks.length; i++) {
      starts.push(acc);
      acc += blocks[i].duration;
    }
    return starts;
  }

  private static hasSameContinuity(
    sigA: TsSegmentSignature | undefined,
    startA: number,
    sigB: TsSegmentSignature | undefined,
    startB: number
  ): boolean {
    if (!sigA || !sigB || !sigA.hasPts || !sigB.hasPts) return false;
    if (sigA.codecSig.length > 0 && sigB.codecSig.length > 0 && sigA.codecSig !== sigB.codecSig) return false;
    return Math.abs(sigA.pts - startA - (sigB.pts - startB)) <= OFFSET_MATCH_TOLERANCE_SEC;
  }

  private static buildRuns(
    blocks: MediaBlock[],
    blockStarts: number[],
    sigs: Array<TsSegmentSignature | undefined>
  ): TimelineRun[] {
    const runs: TimelineRun[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const blk = blocks[i];
      const sig = sigs[i];
      const hasPts = sig !== undefined && sig.hasPts;
      const offset = hasPts ? sig.pts - blockStarts[i] : 0;
      const prev = runs.length > 0 ? runs[runs.length - 1] : undefined;

      if (prev && !prev.hasUnresolved && hasPts &&
        (!prev.codecSig || !sig.codecSig || prev.codecSig === sig.codecSig) &&
        Math.abs(prev.offset - offset) <= OFFSET_MATCH_TOLERANCE_SEC) {
        prev.blockIndices.push(i);
        prev.duration += blk.duration;
        prev.segmentCount += blk.segments.length;
        if (!prev.codecSig && sig.codecSig) prev.codecSig = sig.codecSig;
      } else {
        const run = new TimelineRun();
        run.blockIndices.push(i);
        run.startTime = blockStarts[i];
        run.duration = blk.duration;
        run.segmentCount = blk.segments.length;
        run.hasPts = hasPts;
        run.firstPts = hasPts ? sig.pts : 0;
        run.offset = offset;
        run.codecSig = sig ? sig.codecSig : '';
        run.hasUnresolved = !hasPts;
        runs.push(run);
      }
    }
    return runs;
  }

  private static findDominantCodec(runs: TimelineRun[]): string {
    const durMap = new Map<string, number>();
    let totalDur = 0;
    for (let i = 0; i < runs.length; i++) {
      const c = runs[i].codecSig;
      if (!c) continue;
      durMap.set(c, (durMap.get(c) ?? 0) + runs[i].duration);
      totalDur += runs[i].duration;
    }
    if (totalDur <= 0) return '';
    let dom = '';
    durMap.forEach((dur, codec) => {
      if (!dom && dur / totalDur >= 0.65) dom = codec;
    });
    return dom;
  }

  private static markAdRuns(runs: TimelineRun[]): void {
    const dominantCodec = M3u8TsProbe.findDominantCodec(runs);
    for (let r = 1; r < runs.length - 1; r++) {
      const run = runs[r];
      if (run.hasUnresolved || run.dropped) continue;
      if (run.duration > MAX_MIDROLL_DURATION || run.segmentCount > MAX_ISLAND_SEGMENTS) continue;
      let prevIdx = r - 1;
      while (prevIdx >= 0 && runs[prevIdx].dropped) prevIdx--;
      let nextIdx = r + 1;
      while (nextIdx < runs.length && runs[nextIdx].dropped) nextIdx++;
      if (prevIdx < 0 || nextIdx >= runs.length) continue;

      const prev = runs[prevIdx];
      const next = runs[nextIdx];
      if (prev.hasUnresolved || next.hasUnresolved) continue;
      if (prev.duration <= run.duration || next.duration <= run.duration) continue;

      const sameFlankCodec = dominantCodec.length > 0
        ? prev.codecSig === dominantCodec && next.codecSig === dominantCodec
        : (!prev.codecSig || !next.codecSig || prev.codecSig === next.codecSig);
      const codecMismatch = dominantCodec.length > 0 && sameFlankCodec && run.codecSig.length > 0 && run.codecSig !== dominantCodec;
      const conservation = sameFlankCodec &&
        Math.abs(prev.offset - run.offset) > MIN_AD_OFFSET_JUMP_SEC &&
        Math.abs(prev.offset - next.offset - run.duration) <= TIMELINE_CONSERVATION_TOLERANCE_SEC;
      const ptsReset = sameFlankCodec && run.hasPts && run.firstPts < 5 && run.startTime > 20 &&
        Math.abs(prev.offset - run.offset) > 5;
      if (codecMismatch || conservation || ptsReset) run.dropped = true;
    }

    if (runs.length >= 2 && !runs[0].hasUnresolved && !runs[0].dropped) {
      const first = runs[0];
      let second: TimelineRun | undefined = undefined;
      for (let i = 1; i < runs.length; i++) {
        if (!runs[i].dropped && !runs[i].hasUnresolved) {
          second = runs[i];
          break;
        }
      }
      if (second && first.duration <= MAX_PREROLL_DURATION && first.segmentCount <= MAX_ISLAND_SEGMENTS && second.segmentCount >= 20) {
        const codecMismatch = dominantCodec.length > 0 && second.codecSig === dominantCodec && first.codecSig.length > 0 && first.codecSig !== dominantCodec;
        const nextStartsAtZero = first.duration >= 3 && second.hasPts && second.firstPts < 5 &&
          Math.abs(first.offset - second.offset) >= first.duration * 0.6;
        if (codecMismatch || nextStartsAtZero) first.dropped = true;
      }
    }

    if (runs.length >= 2) {
      const last = runs[runs.length - 1];
      let prev: TimelineRun | undefined = undefined;
      for (let i = runs.length - 2; i >= 0; i--) {
        if (!runs[i].dropped && !runs[i].hasUnresolved) {
          prev = runs[i];
          break;
        }
      }
      if (!last.hasUnresolved && !last.dropped && prev && last.duration <= MAX_PREROLL_DURATION && last.segmentCount <= MAX_ISLAND_SEGMENTS && prev.segmentCount >= 20) {
        const codecMismatch = dominantCodec.length > 0 && prev.codecSig === dominantCodec && last.codecSig.length > 0 && last.codecSig !== dominantCodec;
        const ptsResetTail = last.hasPts && last.firstPts < 5 && last.startTime > 20 &&
          Math.abs(prev.offset - last.offset) > 5;
        if (codecMismatch || ptsResetTail) last.dropped = true;
      }
    }
  }

  static shouldProbe(m3u8Text: string, baseUrl: string): boolean {
    if (!m3u8Text || m3u8Text.indexOf('#EXTM3U') < 0 || M3u8AdFilter.isMasterPlaylist(m3u8Text) || !M3u8AdFilter.isVodMediaPlaylist(m3u8Text)) {
      return false;
    }
    if (/#EXT-X-MAP:/i.test(m3u8Text) || !/^https?:\/\//i.test(baseUrl)) return false;

    const parsed = M3u8PlaylistParser.parse(m3u8Text, baseUrl, false);
    if (parsed.blocks.length < 2) return false;

    let totalSegs = 0;
    const fmtCounts = new Map<string, number>();
    for (let i = 0; i < parsed.blocks.length; i++) {
      const segs = parsed.blocks[i].segments;
      for (let j = 0; j < segs.length; j++) {
        if (M3u8PlaylistParser.normalizeKey(segs[j].activeKey).length > 0) return false;
        totalSegs++;
        fmtCounts.set(segs[j].format, (fmtCounts.get(segs[j].format) ?? 0) + 1);
      }
    }
    if (totalSegs < 20) return false;

    if (parsed.blocks.length === 2) {
      const b0 = parsed.blocks[0];
      const b1 = parsed.blocks[1];
      const shortPre = b0.segments.length <= MAX_ISLAND_SEGMENTS && b0.duration <= MAX_PREROLL_DURATION && b1.segments.length >= 20;
      const shortPost = b1.segments.length <= MAX_ISLAND_SEGMENTS && b1.duration <= MAX_PREROLL_DURATION && b0.segments.length >= 20;
      return shortPre || shortPost;
    }

    let dominantFormat = '';
    fmtCounts.forEach((cnt, fmt) => {
      if (!dominantFormat && cnt / totalSegs >= 0.8) dominantFormat = fmt;
    });
    return NON_SEQ_FORMATS.indexOf(dominantFormat) >= 0 || dominantFormat === 'other' || parsed.blocks.length >= 8;
  }

  static async stripWithProbe(m3u8Text: string, baseUrl: string, absolutize: boolean = false): Promise<StripM3u8Result> {
    const textResult = M3u8AdFilter.strip(m3u8Text, baseUrl, absolutize);
    if (!M3u8TsProbe.shouldProbe(textResult.content, baseUrl)) return textResult;

    const parsed = M3u8PlaylistParser.parse(textResult.content, baseUrl, absolutize);
    const blocks = parsed.blocks;
    if (blocks.length < 2) return textResult;

    const blockStarts = M3u8TsProbe.computeBlockStarts(blocks);
    let totalSegments = 0;
    let totalDuration = 0;
    for (let i = 0; i < blocks.length; i++) {
      totalSegments += blocks[i].segments.length;
      totalDuration += blocks[i].duration;
    }

    const probed: boolean[] = [];
    const rawProbes: Array<TsSegmentSignature | undefined> = [];
    for (let i = 0; i < blocks.length; i++) {
      probed.push(false);
      rawProbes.push(undefined);
    }
    const deadlineAt = Date.now() + DEFAULT_TIMEOUT_MS;
    let probesUsed = 0;

    const probeIndices = async (indices: number[]): Promise<void> => {
      const pending: number[] = [];
      for (let i = 0; i < indices.length; i++) {
        const idx = indices[i];
        if (!probed[idx]) pending.push(idx);
      }
      for (let i = 0; i < pending.length && probesUsed < DEFAULT_MAX_PROBES && Date.now() < deadlineAt; i += PROBE_CONCURRENCY) {
        const remain = DEFAULT_MAX_PROBES - probesUsed;
        const count = Math.min(PROBE_CONCURRENCY, remain, pending.length - i);
        const batch = pending.slice(i, i + count);
        probesUsed += batch.length;
        await Promise.all(batch.map(async (idx) => {
          probed[idx] = true;
          const segUrl = M3u8PlaylistParser.resolveRef(baseUrl, blocks[idx].segments[0].uri);
          rawProbes[idx] = segUrl ? await MpegTsHeader.fetchSignature(segUrl, 2500) : undefined;
        }));
      }
    };

    const anchorCandidates = [0, Math.floor(blocks.length / 4), Math.floor(blocks.length / 2), Math.floor((blocks.length * 3) / 4), blocks.length - 1];
    const anchors: number[] = [];
    for (let i = 0; i < anchorCandidates.length; i++) {
      if (anchors.indexOf(anchorCandidates[i]) < 0) anchors.push(anchorCandidates[i]);
    }
    anchors.sort((a, b) => a - b);
    await probeIndices(anchors);

    let anyPts = false;
    for (let i = 0; i < rawProbes.length; i++) {
      const s = rawProbes[i];
      if (s && s.hasPts) {
        anyPts = true;
        break;
      }
    }
    if (!anyPts || Date.now() >= deadlineAt) return textResult;

    while (probesUsed < DEFAULT_MAX_PROBES && Date.now() < deadlineAt) {
      const valid: number[] = [];
      for (let i = 0; i < rawProbes.length; i++) {
        const s = rawProbes[i];
        if (s && s.hasPts) valid.push(i);
      }
      const next: number[] = [];
      for (let i = 0; i + 1 < valid.length; i++) {
        const left = valid[i];
        const right = valid[i + 1];
        if (M3u8TsProbe.hasSameContinuity(rawProbes[left], blockStarts[left], rawProbes[right], blockStarts[right])) continue;
        const cands: number[] = [];
        for (let k = left + 1; k < right; k++) {
          if (!probed[k]) cands.push(k);
        }
        if (cands.length === 0) continue;
        if (cands.length <= 3) {
          for (let j = 0; j < cands.length; j++) next.push(cands[j]);
        } else if (cands.length >= 8 && DEFAULT_MAX_PROBES - probesUsed >= 8) {
          next.push(cands[Math.floor(cands.length / 3)], cands[Math.floor((cands.length * 2) / 3)]);
        } else {
          next.push(cands[Math.floor(cands.length / 2)]);
        }
      }
      if (next.length === 0) break;
      await probeIndices(next);
    }

    const resolved = rawProbes.slice();
    const finalValid: number[] = [];
    for (let i = 0; i < resolved.length; i++) {
      const s = resolved[i];
      if (s && s.hasPts) finalValid.push(i);
    }
    for (let i = 0; i + 1 < finalValid.length; i++) {
      const left = finalValid[i];
      const right = finalValid[i + 1];
      if (right > left + 1 && M3u8TsProbe.hasSameContinuity(resolved[left], blockStarts[left], resolved[right], blockStarts[right])) {
        const leftSig = resolved[left] as TsSegmentSignature;
        const rightSig = resolved[right] as TsSegmentSignature;
        const baseOffset = leftSig.pts - blockStarts[left];
        const sharedCodec = leftSig.codecSig || rightSig.codecSig;
        for (let k = left + 1; k < right; k++) {
          if (!resolved[k]) resolved[k] = { hasPts: true, pts: baseOffset + blockStarts[k], codecSig: sharedCodec };
        }
      }
    }

    const runs = M3u8TsProbe.buildRuns(blocks, blockStarts, resolved);
    M3u8TsProbe.markAdRuns(runs);

    let tsRemovedCount = 0;
    let tsRemovedDuration = 0;
    for (let i = 0; i < runs.length; i++) {
      if (!runs[i].dropped) continue;
      for (let j = 0; j < runs[i].blockIndices.length; j++) {
        const blk = blocks[runs[i].blockIndices[j]];
        M3u8PlaylistParser.dropBlock(blk);
        tsRemovedCount += blk.segments.length;
        tsRemovedDuration += blk.duration;
      }
    }
    if (tsRemovedCount === 0) return textResult;

    const combinedCount = textResult.removedCount + tsRemovedCount;
    const combinedDuration = textResult.removedDuration + tsRemovedDuration;
    if (!M3u8AdFilter.passesSafety(totalSegments + textResult.removedCount, totalDuration + textResult.removedDuration, combinedCount, combinedDuration)) {
      return textResult;
    }

    return {
      content: M3u8AdFilter.renderFiltered(parsed),
      removedCount: combinedCount,
      removedDuration: Math.round(combinedDuration * 1000) / 1000,
    };
  }
}
