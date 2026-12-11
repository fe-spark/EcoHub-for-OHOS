import { MediaBlock, M3u8PlaylistParser, ParsedSegment, ParsedVodPlaylist } from './M3u8PlaylistParser';

export interface StripM3u8Result {
  content: string;
  removedCount: number;
  removedDuration: number;
}

const MAX_REMOVAL_RATIO = 0.2;
const MIN_DOMINANT_SEGMENTS = 20;
const MIN_DOMINANT_DIR_RATIO = 0.65;
export const MAX_MIDROLL_DURATION = 45;
export const MAX_PREROLL_DURATION = 45;
export const MAX_ISLAND_SEGMENTS = 25;
const SOFT_MAX_REMOVED_SECONDS = 180;
const SOFT_MAX_REMOVED_DUR_RATIO = 0.05;
const HARD_MAX_REMOVED_SECONDS = 360;
export const NON_SEQ_FORMATS: string[] = ['hex32', 'hex16_plus', 'random_alnum'];
const AD_PATH_PATTERNS: RegExp[] = [/adjump/i, /guanggao/i, /adplayer/i, /\/cms\/ad\//i, /redtraffic/i];

export class M3u8AdFilter {
  static isMasterPlaylist(text: string): boolean {
    return M3u8PlaylistParser.isMasterPlaylist(text);
  }

  static isVodMediaPlaylist(text: string): boolean {
    return M3u8PlaylistParser.isVodMediaPlaylist(text);
  }

  static formatSummary(removedCount: number, removedDuration: number): string {
    if (removedCount <= 0) {
      return '广告过滤已开启 · 跳过 0 段广告';
    }
    const sec = Math.max(1, Math.round(removedDuration));
    return `已跳过 ${removedCount} 段插播广告 · 约 ${sec} 秒`;
  }

  static passesSafety(totalSegs: number, totalDur: number, removedCount: number, removedDur: number): boolean {
    if (removedCount <= 0 || totalSegs <= 0 || totalSegs - removedCount === 0) return false;
    const durRatio = totalDur > 0 ? removedDur / totalDur : 1;
    return !(
      removedCount / totalSegs > MAX_REMOVAL_RATIO ||
      removedDur > HARD_MAX_REMOVED_SECONDS ||
      (removedDur > SOFT_MAX_REMOVED_SECONDS && durRatio > SOFT_MAX_REMOVED_DUR_RATIO)
    );
  }

  private static applyDiscontinuityRules(
    blocks: MediaBlock[],
    dominantDir: string,
    dominantFormat: string,
    dominantKey: string
  ): void {
    const midRollDirs = new Set<string>();
    const domBefore = (idx: number): boolean => {
      for (let i = 0; i < idx; i++) {
        if (!M3u8PlaylistParser.isFullyDropped(blocks[i]) && M3u8PlaylistParser.remainingDir(blocks[i]) === dominantDir) {
          return true;
        }
      }
      return false;
    };
    const domAfter = (idx: number): boolean => {
      for (let i = idx + 1; i < blocks.length; i++) {
        if (!M3u8PlaylistParser.isFullyDropped(blocks[i]) && M3u8PlaylistParser.remainingDir(blocks[i]) === dominantDir) {
          return true;
        }
      }
      return false;
    };

    for (let b = 0; b < blocks.length; b++) {
      const blk = blocks[b];
      if (blk.hasSingleDir && blk.singleDir !== dominantDir && blk.hasLeadingDiscontinuity &&
        M3u8PlaylistParser.isFullyDropped(blk) && blk.duration <= MAX_MIDROLL_DURATION &&
        blk.segments.length <= MAX_ISLAND_SEGMENTS && domBefore(b) && domAfter(b)) {
        midRollDirs.add(blk.singleDir);
      }
    }

    for (let b = 0; b < blocks.length; b++) {
      const blk = blocks[b];
      if (M3u8PlaylistParser.isFullyDropped(blk) || !blk.hasSingleDir || blk.singleDir === dominantDir) continue;
      if (blk.segments.length > MAX_ISLAND_SEGMENTS) continue;
      const nextBlk = b + 1 < blocks.length ? blocks[b + 1] : undefined;
      const before = domBefore(b);
      const after = domAfter(b);
      if (blk.hasLeadingDiscontinuity && before && after && blk.duration <= MAX_MIDROLL_DURATION &&
        nextBlk && nextBlk.hasLeadingDiscontinuity) {
        M3u8PlaylistParser.dropBlock(blk);
        midRollDirs.add(blk.singleDir);
      } else if (!before && after && blk.duration <= MAX_PREROLL_DURATION &&
        nextBlk && nextBlk.hasLeadingDiscontinuity && M3u8PlaylistParser.remainingDir(nextBlk) === dominantDir) {
        M3u8PlaylistParser.dropBlock(blk);
        midRollDirs.add(blk.singleDir);
      }
    }

    for (let b = 1; b < blocks.length; b++) {
      const blk = blocks[b];
      if (M3u8PlaylistParser.isFullyDropped(blk) || !blk.hasLeadingDiscontinuity) continue;
      if (!blk.hasSingleDir || blk.singleDir === dominantDir || !midRollDirs.has(blk.singleDir)) continue;
      if (blk.duration > MAX_PREROLL_DURATION || blk.segments.length > MAX_ISLAND_SEGMENTS) continue;
      if (!domBefore(b) || domAfter(b)) continue;
      M3u8PlaylistParser.dropBlock(blk);
    }

    if (blocks.length >= 2) {
      const first = blocks[0];
      const second = blocks[1];
      if (!M3u8PlaylistParser.isFullyDropped(first) && first.hasSingleDir && first.singleDir === dominantDir &&
        first.duration <= MAX_PREROLL_DURATION && first.segments.length <= MAX_ISLAND_SEGMENTS &&
        second.hasLeadingDiscontinuity && !M3u8PlaylistParser.isFullyDropped(second) &&
        M3u8PlaylistParser.remainingDir(second) === dominantDir) {
        let nextSeg: ParsedSegment | undefined = undefined;
        for (let i = 0; i < second.segments.length; i++) {
          if (!second.segments[i].dropped) {
            nextSeg = second.segments[i];
            break;
          }
        }
        const lastPre = first.segments.length > 0 ? first.segments[first.segments.length - 1] : undefined;
        if (nextSeg && lastPre) {
          let allKeyDiff = true;
          let allFmtDiff = true;
          for (let i = 0; i < first.segments.length; i++) {
            if (M3u8PlaylistParser.normalizedKeyTag(first.segments[i]) === dominantKey) allKeyDiff = false;
            if (first.segments[i].format === dominantFormat) allFmtDiff = false;
          }
          const keyMismatch = dominantKey.length > 0 && M3u8PlaylistParser.normalizedKeyTag(nextSeg) === dominantKey && allKeyDiff;
          const fmtMismatch = dominantFormat.length > 0 && dominantFormat !== 'other' &&
            nextSeg.format === dominantFormat && (dominantFormat !== 'random_alnum' || first.segments.length >= 2) && allFmtDiff;
          const digitJump = dominantFormat === 'digits' && nextSeg.format === 'digits' &&
            M3u8PlaylistParser.hasStrongDigitJump(lastPre.stem, nextSeg.stem);
          if (keyMismatch || fmtMismatch || digitJump) M3u8PlaylistParser.dropBlock(first);
        }
      }
    }

    let shortCount = 0;
    for (let i = 0; i < blocks.length; i++) {
      if (blocks[i].segments.length <= 8 || blocks[i].duration <= MAX_MIDROLL_DURATION) shortCount++;
    }
    const isFragmented = blocks.length >= 10 && shortCount / blocks.length > 0.45;
    for (let b = 1; b < blocks.length - 1; b++) {
      const blk = blocks[b];
      const prev = blocks[b - 1];
      const next = blocks[b + 1];
      if (M3u8PlaylistParser.isFullyDropped(blk) || !blk.hasLeadingDiscontinuity || !next.hasLeadingDiscontinuity) continue;
      if (!blk.hasSingleDir || blk.singleDir !== dominantDir) continue;
      if (blk.duration > MAX_MIDROLL_DURATION || blk.segments.length > MAX_ISLAND_SEGMENTS) continue;
      if (M3u8PlaylistParser.isFullyDropped(prev) || M3u8PlaylistParser.isFullyDropped(next)) continue;
      if (M3u8PlaylistParser.remainingDir(prev) !== dominantDir || M3u8PlaylistParser.remainingDir(next) !== dominantDir) continue;

      let prevSeg: ParsedSegment | undefined = undefined;
      for (let i = prev.segments.length - 1; i >= 0; i--) {
        if (!prev.segments[i].dropped) {
          prevSeg = prev.segments[i];
          break;
        }
      }
      let nextSeg: ParsedSegment | undefined = undefined;
      for (let i = 0; i < next.segments.length; i++) {
        if (!next.segments[i].dropped) {
          nextSeg = next.segments[i];
          break;
        }
      }
      if (!prevSeg || !nextSeg || blk.segments.length === 0) continue;

      const contiguousAround = M3u8PlaylistParser.isContiguousSequence(prevSeg.stem, nextSeg.stem) &&
        !M3u8PlaylistParser.isContiguousSequence(prevSeg.stem, blk.segments[0].stem);
      let allFmtDiff = true;
      let allKeyDiff = true;
      for (let i = 0; i < blk.segments.length; i++) {
        if (blk.segments[i].format === dominantFormat) allFmtDiff = false;
        if (M3u8PlaylistParser.normalizedKeyTag(blk.segments[i]) === dominantKey) allKeyDiff = false;
      }
      const fmtMismatch = !contiguousAround && dominantFormat.length > 0 && dominantFormat !== 'other' &&
        prevSeg.format === dominantFormat && nextSeg.format === dominantFormat &&
        (dominantFormat !== 'random_alnum' || blk.segments.length >= 2) && allFmtDiff;
      const keyMismatch = dominantKey.length > 0 && M3u8PlaylistParser.normalizedKeyTag(prevSeg) === dominantKey &&
        M3u8PlaylistParser.normalizedKeyTag(nextSeg) === dominantKey && allKeyDiff;
      const nonSeqIsland = !isFragmented && NON_SEQ_FORMATS.indexOf(dominantFormat) >= 0 &&
        prev.segments.length >= 10 && next.segments.length >= 10 &&
        prev.duration >= blk.duration * 2 && next.duration >= blk.duration * 2;
      if (contiguousAround || fmtMismatch || keyMismatch || nonSeqIsland) M3u8PlaylistParser.dropBlock(blk);
    }
  }

  static renderFiltered(parsed: ParsedVodPlaylist): string {
    const outLines: string[] = [];
    for (let i = 0; i < parsed.headerLines.length; i++) outLines.push(parsed.headerLines[i]);
    let lastEmittedKey = '';
    let lastEmittedMap = '';
    let lastKept: ParsedSegment | undefined = undefined;
    let hadDropSinceLastKept = false;

    for (let i = 0; i < parsed.blocks.length; i++) {
      const blk = parsed.blocks[i];
      let firstInBlock = true;
      for (let j = 0; j < blk.segments.length; j++) {
        const seg = blk.segments[j];
        if (seg.dropped) {
          hadDropSinceLastKept = true;
          continue;
        }
        if (!lastKept || !hadDropSinceLastKept) {
          if (firstInBlock && blk.hasLeadingDiscontinuity && !hadDropSinceLastKept) {
            outLines.push('#EXT-X-DISCONTINUITY');
          }
        } else {
          const contiguous = lastKept.dirPrefix === seg.dirPrefix &&
            M3u8PlaylistParser.isContiguousSequence(lastKept.stem, seg.stem);
          if (!contiguous) outLines.push('#EXT-X-DISCONTINUITY');
        }

        const normK = M3u8PlaylistParser.normalizeKey(seg.activeKey);
        if (normK !== lastEmittedKey) {
          outLines.push(normK || '#EXT-X-KEY:METHOD=NONE');
          lastEmittedKey = normK;
        }
        if (seg.activeMap && seg.activeMap !== lastEmittedMap) {
          outLines.push(seg.activeMap);
          lastEmittedMap = seg.activeMap;
        }
        for (let k = 0; k < seg.preTags.length; k++) outLines.push(seg.preTags[k]);
        outLines.push(seg.uri);
        lastKept = seg;
        hadDropSinceLastKept = false;
        firstInBlock = false;
      }
    }
    if (parsed.hasEndList) outLines.push('#EXT-X-ENDLIST');
    return outLines.join(parsed.eol) + (parsed.hasTrailingNewline ? parsed.eol : '');
  }

  /**
   * 纯文本/结构规则过滤点播 M3U8 清单中的广告切片；可选将输出相对路径绝对化（用于本地缓存播放）。
   */
  static strip(m3u8Text: string, baseUrl: string, absolutize: boolean = false): StripM3u8Result {
    const noop: StripM3u8Result = { content: m3u8Text, removedCount: 0, removedDuration: 0 };
    if (!m3u8Text || m3u8Text.indexOf('#EXTM3U') < 0 || !M3u8AdFilter.isVodMediaPlaylist(m3u8Text)) return noop;

    const parsed = M3u8PlaylistParser.parse(m3u8Text, baseUrl, absolutize);
    let totalSegments = 0;
    let totalDuration = 0;
    const dirDur = new Map<string, number>();
    const fmtCount = new Map<string, number>();
    const keyDur = new Map<string, number>();

    for (let i = 0; i < parsed.blocks.length; i++) {
      const segs = parsed.blocks[i].segments;
      for (let j = 0; j < segs.length; j++) {
        const s = segs[j];
        totalSegments++;
        totalDuration += s.duration;
        dirDur.set(s.dirPrefix, (dirDur.get(s.dirPrefix) ?? 0) + s.duration);
        fmtCount.set(s.format, (fmtCount.get(s.format) ?? 0) + 1);
        const kt = M3u8PlaylistParser.normalizedKeyTag(s);
        keyDur.set(kt, (keyDur.get(kt) ?? 0) + s.duration);
      }
    }
    if (totalSegments === 0) return noop;

    let dominantDir = '';
    let dominantDirDur = -1;
    dirDur.forEach((dur, dir) => {
      if (dur > dominantDirDur) {
        dominantDirDur = dur;
        dominantDir = dir;
      }
    });
    const dominantDirRatio = totalDuration > 0 ? dominantDirDur / totalDuration : 0;

    let dominantFormat = '';
    fmtCount.forEach((cnt, fmt) => {
      if (!dominantFormat && cnt / totalSegments >= 0.8) dominantFormat = fmt;
    });
    let dominantKey = '';
    if (totalDuration > 0) {
      keyDur.forEach((dur, k) => {
        if (!dominantKey && dur / totalDuration >= 0.8) dominantKey = k;
      });
    }

    for (let i = 0; i < parsed.blocks.length; i++) {
      const segs = parsed.blocks[i].segments;
      for (let j = 0; j < segs.length; j++) {
        const s = segs[j];
        if (s.inCueOut) {
          s.dropped = true;
          continue;
        }
        for (let p = 0; p < AD_PATH_PATTERNS.length; p++) {
          if (AD_PATH_PATTERNS[p].test(s.matchPath)) {
            s.dropped = true;
            break;
          }
        }
      }
    }

    if (totalSegments >= MIN_DOMINANT_SEGMENTS && dominantDirRatio >= MIN_DOMINANT_DIR_RATIO) {
      M3u8AdFilter.applyDiscontinuityRules(parsed.blocks, dominantDir, dominantFormat, dominantKey);
    }

    let removedCount = 0;
    let removedDuration = 0;
    for (let i = 0; i < parsed.blocks.length; i++) {
      const segs = parsed.blocks[i].segments;
      for (let j = 0; j < segs.length; j++) {
        if (segs[j].dropped) {
          removedCount++;
          removedDuration += segs[j].duration;
        }
      }
    }
    if (!M3u8AdFilter.passesSafety(totalSegments, totalDuration, removedCount, removedDuration)) return noop;

    return {
      content: M3u8AdFilter.renderFiltered(parsed),
      removedCount,
      removedDuration: Math.round(removedDuration * 1000) / 1000,
    };
  }
}
