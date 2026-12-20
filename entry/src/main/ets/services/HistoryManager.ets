import { preferences } from '@kit.ArkData';
import { ServerConfigManager } from './ServerConfigManager';
import { HttpClient, HttpStatusError } from '../common/network/HttpClient';
import { QueryParams } from '../common/utils/QueryParams';
import { HistoryItem } from '../types/FilmModels';

const KEY_HISTORY = 'film_history';
const MAX_HISTORY = 200;

interface SaveProgressPayload {
  sourceId: string;
  episodeIndex: number;
  episode: string;
  currentTime: number;
  duration: number;
  baseRevision: string;
}

/** 观看历史记录管理器：已登录时走服务端账号接口，未登录时走本地按源隔离存储（对齐 Web 端）。 */
export class HistoryManager {
  private static cloudCache: Record<string, HistoryItem | null> = {};
  private static cloudKey: string = '';
  private static revisionMap: Record<string, string> = {};
  private static saveQueues: Record<string, Promise<void>> = {};

  static isCloud(): boolean {
    return ServerConfigManager.getInstance().hasAuthToken();
  }

  private static sessionKey(): string {
    if (!HistoryManager.isCloud()) {
      return '';
    }
    const manager = ServerConfigManager.getInstance();
    const origin = manager.getOrigin();
    if (!origin) {
      return '';
    }
    const token = manager.getAuthToken();
    const prefix = token.length > 8 ? token.substring(0, 8) : token;
    const user = manager.getCurrentUser();
    const uid = user ? user.id : 0;
    return `cloud:${origin}:${uid}:${prefix}`;
  }

  private static ensureCloudSession(key: string): void {
    if (HistoryManager.cloudKey !== key) {
      HistoryManager.cloudKey = key;
      HistoryManager.cloudCache = {};
      HistoryManager.revisionMap = {};
    }
  }

  static resetCache(): void {
    HistoryManager.cloudKey = '';
    HistoryManager.cloudCache = {};
    HistoryManager.revisionMap = {};
    HistoryManager.saveQueues = {};
  }

  private static store(): preferences.Preferences | null {
    return ServerConfigManager.getInstance().getPreferences();
  }

  private static dataKey(): string {
    return ServerConfigManager.getInstance().scopedKey(KEY_HISTORY);
  }

  private static isValidMid(id: string): boolean {
    return /^[1-9]\d*$/.test(id.trim());
  }

  private static parseTimeMs(raw: Object | undefined | null): number {
    if (typeof raw === 'number' && Number.isFinite(raw)) {
      return raw;
    }
    const text = `${raw ?? ''}`.trim();
    if (!text) {
      return Date.now();
    }
    const ms = Date.parse(text);
    return Number.isFinite(ms) ? ms : Date.now();
  }

  private static fromCloudRecord(rec: Record<string, Object>): HistoryItem {
    return {
      id: `${rec['id'] ?? ''}`,
      name: `${rec['name'] ?? ''}`,
      picture: `${rec['picture'] ?? ''}`,
      sourceId: `${rec['sourceId'] ?? ''}`,
      sourceName: `${rec['sourceName'] ?? ''}`,
      episodeIndex: Number(rec['episodeIndex'] ?? 0) || 0,
      episode: `${rec['episode'] ?? ''}`,
      currentTime: Number(rec['currentTime'] ?? 0) || 0,
      duration: Number(rec['duration'] ?? 0) || 0,
      timeStamp: HistoryManager.parseTimeMs(rec['updatedAt']),
      revision: `${rec['revision'] ?? ''}`,
      unavailable: rec['unavailable'] === true
    };
  }

  private static trimText(raw: string, maxLen: number): string {
    const trimmed = (raw || '').trim();
    return trimmed.length > maxLen ? trimmed.substring(0, maxLen) : trimmed;
  }

  private static clampSeconds(value: number): number {
    if (!Number.isFinite(value) || value < 0) {
      return 0;
    }
    return value > 864000 ? 864000 : value;
  }

  static async find(id: string): Promise<HistoryItem | null> {
    const cleanId = (id || '').trim();
    if (!cleanId) {
      return null;
    }
    if (HistoryManager.isCloud()) {
      if (!HistoryManager.isValidMid(cleanId)) {
        return null;
      }
      const key = HistoryManager.sessionKey();
      if (!key) {
        return null;
      }
      HistoryManager.ensureCloudSession(key);
      if (Object.keys(HistoryManager.cloudCache).indexOf(cleanId) >= 0) {
        return HistoryManager.cloudCache[cleanId];
      }
      try {
        return await HistoryManager.fetchSingleCloud(cleanId, key);
      } catch (_e) {
        return null;
      }
    }
    const map = await HistoryManager.readMap();
    const item = map[cleanId];
    return item ? item : null;
  }

  static async list(): Promise<HistoryItem[]> {
    if (HistoryManager.isCloud()) {
      const key = HistoryManager.sessionKey();
      if (!key) {
        return [];
      }
      HistoryManager.ensureCloudSession(key);
      // 走分页接口（pageSize 上限 100，服务端默认历史上限 500），确保已下架/隐藏分类的记录也能返回以便用户识别和清理
      const pageSize = 100;
      const maxPages = 5;
      const items: HistoryItem[] = [];
      const nextCache: Record<string, HistoryItem | null> = {};
      for (let page = 1; page <= maxPages; page++) {
        const params = new QueryParams()
          .set('current', `${page}`)
          .set('pageSize', `${pageSize}`);
        const res = await HttpClient.getInstance().get('/account/history', params);
        if (res.code !== 0 || !res.data || typeof res.data !== 'object') {
          throw new Error(res.msg || '无法读取观看历史');
        }
        const data = res.data as Record<string, Object>;
        if (!Array.isArray(data['list'])) {
          throw new Error(res.msg || '无法读取观看历史');
        }
        const rows = data['list'] as Object[];
        for (let i = 0; i < rows.length; i++) {
          const entry = rows[i] as Record<string, Object>;
          if (!entry || typeof entry !== 'object') {
            continue;
          }
          const item = HistoryManager.fromCloudRecord(entry);
          if (!item.id) {
            continue;
          }
          items.push(item);
          if (!item.unavailable) {
            nextCache[item.id] = item;
            if (item.revision) {
              HistoryManager.revisionMap[`${key}:${item.id}`] = item.revision;
            }
          }
        }
        const rawTotal = Number(data['total']);
        const total = Number.isFinite(rawTotal) ? rawTotal : items.length;
        if (rows.length === 0 || items.length >= total || rows.length < pageSize) {
          break;
        }
      }
      items.sort((a: HistoryItem, b: HistoryItem) => b.timeStamp - a.timeStamp);
      if (key === HistoryManager.sessionKey()) {
        HistoryManager.cloudCache = nextCache;
      }
      return items;
    }
    const map = await HistoryManager.readMap();
    const items: HistoryItem[] = [];
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      items.push(map[keys[i]]);
    }
    items.sort((a: HistoryItem, b: HistoryItem) => b.timeStamp - a.timeStamp);
    return items;
  }

  static async save(item: HistoryItem): Promise<void> {
    const cleanId = item && item.id ? item.id.trim() : '';
    if (!cleanId) {
      return;
    }
    if (HistoryManager.isCloud()) {
      if (!HistoryManager.isValidMid(cleanId)) {
        return;
      }
      const key = HistoryManager.sessionKey();
      if (!key) {
        return;
      }
      const queueKey = `${key}:${cleanId}`;
      const prevTask = HistoryManager.saveQueues[queueKey] || Promise.resolve();
      const nextTask = prevTask.then(() => HistoryManager.saveCloud(item, cleanId, key));
      HistoryManager.saveQueues[queueKey] = nextTask;
      try {
        await nextTask;
      } finally {
        if (HistoryManager.saveQueues[queueKey] === nextTask) {
          HistoryManager.saveQueues[queueKey] = Promise.resolve();
        }
      }
      return;
    }
    const map = await HistoryManager.readMap();
    map[cleanId] = item;
    const entries: HistoryItem[] = [];
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      entries.push(map[keys[i]]);
    }
    entries.sort((a: HistoryItem, b: HistoryItem) => b.timeStamp - a.timeStamp);
    const trimmed: Record<string, HistoryItem> = {};
    const limit = Math.min(MAX_HISTORY, entries.length);
    for (let i = 0; i < limit; i++) {
      trimmed[entries[i].id] = entries[i];
    }
    await HistoryManager.writeMap(trimmed);
  }

  private static async saveCloud(item: HistoryItem, mid: string, key: string): Promise<void> {
    if (key !== HistoryManager.sessionKey()) {
      return;
    }
    HistoryManager.ensureCloudSession(key);
    const revKey = `${key}:${mid}`;
    let baseRevision = HistoryManager.revisionMap[revKey] || item.revision || '';
    if (!baseRevision && Object.keys(HistoryManager.cloudCache).indexOf(mid) < 0) {
      try {
        const existing = await HistoryManager.fetchSingleCloud(mid, key);
        baseRevision = existing && existing.revision ? existing.revision : '';
      } catch (_e) {
      }
    }

    for (let attempt = 0; attempt < 2; attempt++) {
      const payload: SaveProgressPayload = {
        sourceId: HistoryManager.trimText(item.sourceId, 96),
        episodeIndex: item.episodeIndex < 0 ? 0 : (item.episodeIndex > 100000 ? 100000 : item.episodeIndex),
        episode: HistoryManager.trimText(item.episode, 128),
        currentTime: HistoryManager.clampSeconds(item.currentTime),
        duration: HistoryManager.clampSeconds(item.duration),
        baseRevision
      };
      try {
        const res = await HttpClient.getInstance().put(`/account/history/${encodeURIComponent(mid)}`, payload);
        if (res.code === 0 && res.data && typeof res.data === 'object' && key === HistoryManager.sessionKey()) {
          const data = res.data as Record<string, Object>;
          const nextRev = `${data['revision'] ?? ''}`;
          if (nextRev) {
            HistoryManager.revisionMap[revKey] = nextRev;
          }
          HistoryManager.cloudCache[mid] = {
            id: mid,
            name: item.name,
            picture: item.picture,
            sourceId: item.sourceId,
            sourceName: item.sourceName,
            episodeIndex: item.episodeIndex,
            episode: item.episode,
            currentTime: payload.currentTime,
            duration: payload.duration,
            timeStamp: item.timeStamp,
            revision: nextRev
          };
        }
        return;
      } catch (err) {
        if (err instanceof HttpStatusError && err.statusCode === 409 && attempt === 0) {
          try {
            const latest = await HistoryManager.fetchSingleCloud(mid, key);
            baseRevision = latest && latest.revision ? latest.revision : '';
            continue;
          } catch (_e) {
            return;
          }
        }
        console.warn('[HistoryManager] save cloud failed:', `${err}`);
        return;
      }
    }
  }

  private static async fetchSingleCloud(mid: string, key: string): Promise<HistoryItem | null> {
    const params = new QueryParams().set('mid', mid);
    const res = await HttpClient.getInstance().get('/account/history', params);
    if (res.code !== 0 || !Array.isArray(res.data)) {
      return null;
    }
    let found: HistoryItem | null = null;
    const rows = res.data as Object[];
    if (rows.length > 0 && rows[0] && typeof rows[0] === 'object') {
      found = HistoryManager.fromCloudRecord(rows[0] as Record<string, Object>);
    }
    if (key === HistoryManager.sessionKey()) {
      HistoryManager.cloudCache[mid] = found;
      if (found && found.revision) {
        HistoryManager.revisionMap[`${key}:${mid}`] = found.revision;
      } else {
        HistoryManager.revisionMap[`${key}:${mid}`] = '';
      }
    }
    return found;
  }

  static async remove(id: string): Promise<void> {
    const cleanId = (id || '').trim();
    if (!cleanId) {
      return;
    }
    if (HistoryManager.isCloud()) {
      if (!HistoryManager.isValidMid(cleanId)) {
        return;
      }
      const key = HistoryManager.sessionKey();
      const res = await HttpClient.getInstance().delete(`/account/history/${encodeURIComponent(cleanId)}`);
      if (res.code !== 0) {
        throw new Error(res.msg || '删除观看历史失败');
      }
      if (key === HistoryManager.sessionKey()) {
        HistoryManager.cloudCache[cleanId] = null;
        HistoryManager.revisionMap[`${key}:${cleanId}`] = '';
      }
      return;
    }
    const map = await HistoryManager.readMap();
    const next: Record<string, HistoryItem> = {};
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i] !== cleanId) {
        next[keys[i]] = map[keys[i]];
      }
    }
    await HistoryManager.writeMap(next);
  }

  static async clear(): Promise<void> {
    if (HistoryManager.isCloud()) {
      const key = HistoryManager.sessionKey();
      const res = await HttpClient.getInstance().delete('/account/history');
      if (res.code !== 0) {
        throw new Error(res.msg || '清空观看历史失败');
      }
      if (key === HistoryManager.sessionKey()) {
        HistoryManager.cloudCache = {};
        HistoryManager.revisionMap = {};
      }
      return;
    }
    await HistoryManager.writeMap({});
  }

  private static async readMap(): Promise<Record<string, HistoryItem>> {
    const store = HistoryManager.store();
    const key = HistoryManager.dataKey();
    if (!store || !key) {
      return {};
    }
    try {
      const raw = (await store.get(key, '{}')) as string;
      const parsed = JSON.parse(raw) as Record<string, HistoryItem>;
      return parsed ? parsed : {};
    } catch (_err) {
      return {};
    }
  }

  private static async writeMap(map: Record<string, HistoryItem>): Promise<void> {
    const store = HistoryManager.store();
    const key = HistoryManager.dataKey();
    if (!store || !key) {
      return;
    }
    try {
      await store.put(key, JSON.stringify(map));
      await store.flush();
    } catch (_err) {
    }
  }
}
