export interface LiveStreamItem {
  sourceId: number;
  sourceName: string;
  url: string;
  isM3u8: boolean;
}

export interface LiveChannelItem {
  key: string;
  groupName: string;
  name: string;
  logo: string;
  tvgId: string;
  streams: LiveStreamItem[];
}

export interface LiveGroupItem {
  name: string;
  count: number;
}

export interface LiveChannelsPage {
  groups: LiveGroupItem[];
  channels: LiveChannelItem[];
  total: number;
  totalChannels: number;
  page: number;
  pageSize: number;
  hasMore: boolean;
}

function asStr(v: Object | undefined | null): string {
  return v === undefined || v === null ? '' : `${v}`.trim();
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
}

export function parseLiveChannelsPage(data: Object | undefined | null): LiveChannelsPage {
  const empty: LiveChannelsPage = {
    groups: [],
    channels: [],
    total: 0,
    totalChannels: 0,
    page: 1,
    pageSize: 200,
    hasMore: false
  };
  if (!data || typeof data !== 'object') {
    return empty;
  }
  const rec = data as Record<string, Object>;
  const groups: LiveGroupItem[] = [];
  if (Array.isArray(rec['groups'])) {
    const rawGroups = rec['groups'] as Object[];
    for (let i = 0; i < rawGroups.length; i++) {
      const g = rawGroups[i] as Record<string, Object>;
      if (!g || typeof g !== 'object') continue;
      const name = asStr(g['name']);
      if (name) {
        groups.push({ name, count: asNum(g['count'], 0) });
      }
    }
  }

  const channels: LiveChannelItem[] = [];
  if (Array.isArray(rec['channels'])) {
    const rawChannels = rec['channels'] as Object[];
    for (let i = 0; i < rawChannels.length; i++) {
      const ch = rawChannels[i] as Record<string, Object>;
      if (!ch || typeof ch !== 'object') continue;
      const streams: LiveStreamItem[] = [];
      if (Array.isArray(ch['streams'])) {
        const rawStreams = ch['streams'] as Object[];
        for (let j = 0; j < rawStreams.length; j++) {
          const st = rawStreams[j] as Record<string, Object>;
          if (!st || typeof st !== 'object') continue;
          const url = asStr(st['url']);
          if (!url) continue;
          const isM3u8 = typeof st['isM3u8'] === 'boolean'
            ? (st['isM3u8'] as boolean)
            : url.toLowerCase().includes('.m3u8');
          streams.push({
            sourceId: asNum(st['sourceId'], 0),
            sourceName: asStr(st['sourceName']),
            url,
            isM3u8
          });
        }
      }
      const key = asStr(ch['key']);
      const name = asStr(ch['name']);
      if (key || name) {
        channels.push({
          key: key || name,
          groupName: asStr(ch['groupName']),
          name,
          logo: asStr(ch['logo']),
          tvgId: asStr(ch['tvgId']),
          streams
        });
      }
    }
  }

  return {
    groups,
    channels,
    total: asNum(rec['total'], channels.length),
    totalChannels: asNum(rec['totalChannels'], channels.length),
    page: Math.max(1, asNum(rec['page'], 1)),
    pageSize: Math.max(1, asNum(rec['pageSize'], 200)),
    hasMore: rec['hasMore'] === true
  };
}

export interface LiveEpgProgram {
  start: number;
  end: number;
  title: string;
  desc: string;
}

export interface LiveEpgNow {
  current?: LiveEpgProgram;
  next?: LiveEpgProgram;
  progress: number;
}

export function parseLiveEpgProgram(raw: Object | undefined | null): LiveEpgProgram | undefined {
  if (!raw || typeof raw !== 'object') return undefined;
  const rec = raw as Record<string, Object>;
  const title = asStr(rec['title']);
  if (!title) return undefined;
  return {
    start: asNum(rec['start'], 0),
    end: asNum(rec['end'], 0),
    title,
    desc: asStr(rec['desc'])
  };
}

export function parseLiveEpgNowMap(data: Object | undefined | null): Map<string, LiveEpgNow> {
  const out = new Map<string, LiveEpgNow>();
  if (!data || typeof data !== 'object') return out;
  const rec = data as Record<string, Object>;
  const keys = Object.keys(rec);
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i];
    const item = rec[k];
    if (!item || typeof item !== 'object') continue;
    const itemRec = item as Record<string, Object>;
    const rawProg = asNum(itemRec['progress'], 0);
    const prog = Math.max(0, Math.min(1, rawProg));
    out.set(k, {
      current: parseLiveEpgProgram(itemRec['current']),
      next: parseLiveEpgProgram(itemRec['next']),
      progress: prog
    });
  }
  return out;
}

export function parseLiveEpgPrograms(data: Object | undefined | null): LiveEpgProgram[] {
  if (!data || typeof data !== 'object') return [];
  const rec = data as Record<string, Object>;
  if (!Array.isArray(rec['programs'])) return [];
  const rawList = rec['programs'] as Object[];
  const out: LiveEpgProgram[] = [];
  for (let i = 0; i < rawList.length; i++) {
    const p = parseLiveEpgProgram(rawList[i]);
    if (p) out.push(p);
  }
  return out;
}

export function formatEpgTime(epochSec: number): string {
  if (epochSec <= 0) return '--:--';
  const d = new Date(epochSec * 1000);
  const hh = d.getHours().toString().padStart(2, '0');
  const mm = d.getMinutes().toString().padStart(2, '0');
  return `${hh}:${mm}`;
}
