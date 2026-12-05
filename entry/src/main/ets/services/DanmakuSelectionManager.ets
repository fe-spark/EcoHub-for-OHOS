import { preferences } from '@kit.ArkData';
import { ServerConfigManager } from './ServerConfigManager';

const KEY_DANMAKU_SELECTION = 'ecohub_danmaku_selection';
const MAX_ENTRIES = 200;

export interface DanmakuSelection {
  animeId: number;
  animeTitle: string;
  updatedAt: number;
}

/**
 * 按影片 ID 本地记住手动确认的全网弹幕作品（对齐 Web danmakuSelection.ts）
 */
export class DanmakuSelectionManager {
  private static cachedMap: Record<string, DanmakuSelection> | null = null;
  private static cachedKey: string = '';
  private static inFlightKey: string = '';
  private static inFlightRead: Promise<Record<string, DanmakuSelection>> | null = null;
  private static opChain: Promise<void> = Promise.resolve();

  private static store(): preferences.Preferences | null {
    return ServerConfigManager.getInstance().getPreferences();
  }

  private static dataKey(): string {
    return ServerConfigManager.getInstance().scopedKey(KEY_DANMAKU_SELECTION);
  }

  private static cloneMap(src: Record<string, DanmakuSelection>): Record<string, DanmakuSelection> {
    const copy: Record<string, DanmakuSelection> = {};
    const keys = Object.keys(src);
    for (let i = 0; i < keys.length; i++) {
      copy[keys[i]] = src[keys[i]];
    }
    return copy;
  }

  private static async readMap(): Promise<Record<string, DanmakuSelection>> {
    const key = DanmakuSelectionManager.dataKey();
    const store = DanmakuSelectionManager.store();
    if (!store || !key) {
      return {};
    }
    if (DanmakuSelectionManager.cachedMap && DanmakuSelectionManager.cachedKey === key) {
      return DanmakuSelectionManager.cloneMap(DanmakuSelectionManager.cachedMap);
    }
    if (DanmakuSelectionManager.inFlightRead && DanmakuSelectionManager.inFlightKey === key) {
      const res = await DanmakuSelectionManager.inFlightRead;
      return DanmakuSelectionManager.cloneMap(res);
    }

    const reqKey = key;
    const task = (async (): Promise<Record<string, DanmakuSelection>> => {
      const out: Record<string, DanmakuSelection> = {};
      try {
        const raw = await store.get(reqKey, '') as string;
        if (raw && raw.trim() !== '') {
          const parsed = JSON.parse(raw) as Record<string, Object>;
          if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
            const keys = Object.keys(parsed);
            for (let i = 0; i < keys.length; i++) {
              const k = keys[i];
              const item = parsed[k] as Record<string, Object>;
              if (!item || typeof item !== 'object' || Array.isArray(item)) {
                continue;
              }
              const animeTitle = typeof item['animeTitle'] === 'string' ? (item['animeTitle'] as string).trim() : '';
              const animeIdNum = typeof item['animeId'] === 'number' ? (item['animeId'] as number) : 0;
              const animeId = Number.isFinite(animeIdNum) && animeIdNum > 0 ? Math.floor(animeIdNum) : 0;
              const updatedAtRaw = typeof item['updatedAt'] === 'number' ? (item['updatedAt'] as number) : 0;
              const updatedAt = Number.isFinite(updatedAtRaw) ? updatedAtRaw : 0;
              if (!animeTitle && animeId <= 0) {
                continue;
              }
              out[k] = { animeId, animeTitle, updatedAt };
            }
          }
        }
        DanmakuSelectionManager.cachedKey = reqKey;
        DanmakuSelectionManager.cachedMap = out;
      } catch (e) {
        console.warn('[DanmakuSelectionManager] readMap failed:', e);
      }
      return out;
    })();

    DanmakuSelectionManager.inFlightKey = reqKey;
    DanmakuSelectionManager.inFlightRead = task;
    try {
      const res = await task;
      return DanmakuSelectionManager.cloneMap(res);
    } finally {
      if (DanmakuSelectionManager.inFlightRead === task) {
        DanmakuSelectionManager.inFlightRead = null;
        DanmakuSelectionManager.inFlightKey = '';
      }
    }
  }

  private static async writeMap(map: Record<string, DanmakuSelection>): Promise<void> {
    const key = DanmakuSelectionManager.dataKey();
    const store = DanmakuSelectionManager.store();
    if (!store || !key) {
      return;
    }
    const keys = Object.keys(map);
    let nextMap = map;
    if (keys.length > MAX_ENTRIES) {
      keys.sort((a: string, b: string) => map[b].updatedAt - map[a].updatedAt);
      const trimmed: Record<string, DanmakuSelection> = {};
      for (let i = 0; i < MAX_ENTRIES; i++) {
        trimmed[keys[i]] = map[keys[i]];
      }
      nextMap = trimmed;
    }
    DanmakuSelectionManager.cachedKey = key;
    DanmakuSelectionManager.cachedMap = nextMap;
    try {
      await store.put(key, JSON.stringify(nextMap));
      await store.flush();
    } catch (e) {
      console.warn('[DanmakuSelectionManager] writeMap failed:', e);
    }
  }

  private static enqueue(task: () => Promise<void>): Promise<void> {
    const next = DanmakuSelectionManager.opChain.then(task, task);
    DanmakuSelectionManager.opChain = next;
    return next;
  }

  static async load(filmId: string): Promise<DanmakuSelection | null> {
    const id = filmId.trim();
    if (!id) {
      return null;
    }
    const map = await DanmakuSelectionManager.readMap();
    return map[id] ? map[id] : null;
  }

  static save(filmId: string, animeId: number, animeTitle: string): Promise<void> {
    const id = filmId.trim();
    const cleanTitle = animeTitle.trim();
    const safeAnimeId = Number.isFinite(animeId) && animeId > 0 ? Math.floor(animeId) : 0;
    if (!id || (!cleanTitle && safeAnimeId <= 0)) {
      return Promise.resolve();
    }
    return DanmakuSelectionManager.enqueue(async () => {
      const nextMap = await DanmakuSelectionManager.readMap();
      nextMap[id] = {
        animeId: safeAnimeId,
        animeTitle: cleanTitle,
        updatedAt: Date.now()
      };
      await DanmakuSelectionManager.writeMap(nextMap);
    });
  }

  static clear(filmId: string): Promise<void> {
    const id = filmId.trim();
    if (!id) {
      return Promise.resolve();
    }
    return DanmakuSelectionManager.enqueue(async () => {
      const prev = await DanmakuSelectionManager.readMap();
      if (!prev[id]) {
        return;
      }
      const nextMap: Record<string, DanmakuSelection> = {};
      const keys = Object.keys(prev);
      for (let i = 0; i < keys.length; i++) {
        if (keys[i] !== id) {
          nextMap[keys[i]] = prev[keys[i]];
        }
      }
      await DanmakuSelectionManager.writeMap(nextMap);
    });
  }
}
