import { LiveChannelItem } from '../../types/LiveModels';
import { SourceProbeResult } from '../../services/PlaySourceProbe';

/** 在当前线路播放失败后选择下一个未失败的可用线路；无可用线路时返回 -1 */
export function pickNextFallbackStreamIndex(
  streamCount: number,
  currentIndex: number,
  bestIndex: number,
  probeByIndex: Map<number, SourceProbeResult>,
  failedIndexes: Set<number>
): number {
  if (streamCount <= 1) {
    return -1;
  }
  if (
    bestIndex >= 0 &&
    bestIndex < streamCount &&
    bestIndex !== currentIndex &&
    !failedIndexes.has(bestIndex)
  ) {
    const bestRes = probeByIndex.get(bestIndex);
    if (bestRes && bestRes.status === 'ok') {
      return bestIndex;
    }
  }
  for (let offset = 1; offset < streamCount; offset++) {
    const idx = (currentIndex + offset) % streamCount;
    if (failedIndexes.has(idx)) {
      continue;
    }
    const probe = probeByIndex.get(idx);
    if (probe && (probe.status === 'timeout' || probe.status === 'unreachable')) {
      continue;
    }
    return idx;
  }
  return -1;
}

/** 在本地全量频道快照上按分组和关键词过滤 */
export function filterLiveChannelsLocally(
  allChannels: LiveChannelItem[],
  groupFilter: string,
  allGroupKey: string,
  keywordFilter: string
): LiveChannelItem[] {
  const grp = groupFilter === allGroupKey ? '' : groupFilter.trim();
  const kw = keywordFilter.trim().toLowerCase();
  if (!grp && !kw) {
    return allChannels;
  }
  const result: LiveChannelItem[] = [];
  for (let i = 0; i < allChannels.length; i++) {
    const ch = allChannels[i];
    if (grp && ch.groupName !== grp) {
      continue;
    }
    if (
      kw &&
      !ch.name.toLowerCase().includes(kw) &&
      !ch.groupName.toLowerCase().includes(kw)
    ) {
      continue;
    }
    result.push(ch);
  }
  return result;
}
