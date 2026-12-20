import { ServerConfigManager } from './ServerConfigManager';
import { HttpClient } from '../common/network/HttpClient';
import { QueryParams } from '../common/utils/QueryParams';
import { FavoriteItem, MovieBasicInfo } from '../types/FilmModels';
import { FormatUtil } from '../common/utils/FormatUtil';

const CLOUD_PAGE_SIZE = 100;
const MAX_CLOUD_PAGES = 3;

interface RemoveFavoritesPayload {
  ids: string[];
  all: boolean;
}

/** 收藏管理器：已登录时走服务端账号接口，未登录时保持空状态（对齐 Web 端）。 */
export class FavoriteManager {
  private static listeners: Array<() => void> = [];
  private static cachedMap: Record<string, FavoriteItem> | null = null;
  private static cachedKey: string = '';
  private static inflight: Promise<Record<string, FavoriteItem>> | null = null;
  private static inflightKey: string = '';

  static isCloud(): boolean {
    return ServerConfigManager.getInstance().hasAuthToken();
  }

  private static sessionKey(): string {
    if (!FavoriteManager.isCloud()) {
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

  private static fromCloudRecord(rec: Record<string, Object>): FavoriteItem {
    return {
      id: `${rec['id'] ?? ''}`,
      name: `${rec['name'] ?? ''}`,
      picture: `${rec['picture'] ?? ''}`,
      createdAt: FavoriteManager.parseTimeMs(rec['createdAt']),
      unavailable: rec['unavailable'] === true
    };
  }

  static onFavoriteChange(cb: () => void): void {
    if (FavoriteManager.listeners.indexOf(cb) < 0) {
      FavoriteManager.listeners.push(cb);
    }
  }

  static offFavoriteChange(cb: () => void): void {
    const idx = FavoriteManager.listeners.indexOf(cb);
    if (idx >= 0) {
      FavoriteManager.listeners.splice(idx, 1);
    }
  }

  static resetCache(): void {
    FavoriteManager.cachedMap = null;
    FavoriteManager.cachedKey = '';
    FavoriteManager.inflight = null;
    FavoriteManager.inflightKey = '';
    FavoriteManager.notifyChange();
  }

  private static notifyChange(): void {
    AppStorage.setOrCreate<number>('FAVORITE_VERSION', Date.now());
    for (let i = 0; i < FavoriteManager.listeners.length; i++) {
      try {
        FavoriteManager.listeners[i]();
      } catch (_e) {
      }
    }
  }

  static isFavoriteSync(id: string): boolean {
    if (!id || !FavoriteManager.isCloud() || !FavoriteManager.cachedMap) {
      return false;
    }
    if (FavoriteManager.cachedKey !== FavoriteManager.sessionKey()) {
      return false;
    }
    return !!FavoriteManager.cachedMap[id];
  }

  static isFavoriteFilmSync(film: MovieBasicInfo): boolean {
    if (!film || !FavoriteManager.isCloud()) {
      return false;
    }
    const id = FormatUtil.filmId(film);
    if (id && FavoriteManager.isFavoriteSync(id)) {
      return true;
    }
    if (film.id > 0 && `${film.id}` !== id && FavoriteManager.isFavoriteSync(`${film.id}`)) {
      return true;
    }
    if (film.mid && film.mid !== id && FavoriteManager.isFavoriteSync(film.mid)) {
      return true;
    }
    return false;
  }

  static async preload(): Promise<void> {
    const key = FavoriteManager.sessionKey();
    if (!key) {
      if (FavoriteManager.cachedMap !== null || FavoriteManager.cachedKey !== '') {
        FavoriteManager.cachedMap = null;
        FavoriteManager.cachedKey = '';
        FavoriteManager.notifyChange();
      }
      return;
    }
    try {
      await FavoriteManager.readMap(false);
      FavoriteManager.notifyChange();
    } catch (_e) {
    }
  }

  static async isFavorite(id: string): Promise<boolean> {
    if (!id || !FavoriteManager.isCloud()) {
      return false;
    }
    const key = FavoriteManager.sessionKey();
    if (FavoriteManager.cachedMap !== null && FavoriteManager.cachedKey === key) {
      return !!FavoriteManager.cachedMap[id];
    }
    if (!FavoriteManager.isValidMid(id)) {
      return false;
    }
    try {
      const params = new QueryParams().set('statusOnly', '1').set('mid', id);
      const res = await HttpClient.getInstance().get('/account/favorites', params);
      if (res.code === 0 && res.data && typeof res.data === 'object') {
        const rec = res.data as Record<string, Object>;
        return rec['saved'] === true;
      }
    } catch (_e) {
    }
    return false;
  }

  static async find(id: string): Promise<FavoriteItem | null> {
    if (!id || !FavoriteManager.isCloud()) {
      return null;
    }
    const map = await FavoriteManager.readMap(false);
    const item = map[id];
    return item ? item : null;
  }

  static async count(): Promise<number> {
    if (!FavoriteManager.isCloud()) {
      return 0;
    }
    const map = await FavoriteManager.readMap(false);
    return Object.keys(map).length;
  }

  static async list(force: boolean = false): Promise<FavoriteItem[]> {
    if (!FavoriteManager.isCloud()) {
      return [];
    }
    const map = await FavoriteManager.readMap(force);
    const items: FavoriteItem[] = [];
    const keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      items.push(map[keys[i]]);
    }
    items.sort((a: FavoriteItem, b: FavoriteItem) => b.createdAt - a.createdAt);
    return items;
  }

  static async toggle(item: FavoriteItem): Promise<boolean> {
    const exists = await FavoriteManager.isFavorite(item.id);
    if (exists) {
      await FavoriteManager.remove(item.id);
      return false;
    }
    await FavoriteManager.save(item);
    return true;
  }

  static async toggleFavorite(item: FavoriteItem): Promise<boolean> {
    return FavoriteManager.toggle(item);
  }

  static async save(item: FavoriteItem): Promise<void> {
    if (!FavoriteManager.isCloud()) {
      throw new Error('请先登录');
    }
    const id = item && item.id ? item.id.trim() : '';
    if (!FavoriteManager.isValidMid(id)) {
      throw new Error('影片编号无效');
    }
    const key = FavoriteManager.sessionKey();
    const res = await HttpClient.getInstance().put(`/account/favorites/${encodeURIComponent(id)}`);
    if (res.code !== 0) {
      throw new Error(res.msg || '收藏失败');
    }
    if (key === FavoriteManager.sessionKey()) {
      const next: Record<string, FavoriteItem> = {};
      if (FavoriteManager.cachedMap) {
        const keys = Object.keys(FavoriteManager.cachedMap);
        for (let i = 0; i < keys.length; i++) {
          next[keys[i]] = FavoriteManager.cachedMap[keys[i]];
        }
      }
      next[id] = item;
      FavoriteManager.cachedMap = next;
      FavoriteManager.cachedKey = key;
      FavoriteManager.notifyChange();
    }
  }

  static async remove(id: string): Promise<void> {
    if (!FavoriteManager.isCloud()) {
      throw new Error('请先登录');
    }
    const cleanId = id ? id.trim() : '';
    if (!FavoriteManager.isValidMid(cleanId)) {
      return;
    }
    const key = FavoriteManager.sessionKey();
    const res = await HttpClient.getInstance().delete(`/account/favorites/${encodeURIComponent(cleanId)}`);
    if (res.code !== 0) {
      throw new Error(res.msg || '取消收藏失败');
    }
    if (key === FavoriteManager.sessionKey() && FavoriteManager.cachedMap && FavoriteManager.cachedKey === key) {
      const next: Record<string, FavoriteItem> = {};
      const keys = Object.keys(FavoriteManager.cachedMap);
      for (let i = 0; i < keys.length; i++) {
        if (keys[i] !== cleanId) {
          next[keys[i]] = FavoriteManager.cachedMap[keys[i]];
        }
      }
      FavoriteManager.cachedMap = next;
      FavoriteManager.notifyChange();
    }
  }

  static async clear(): Promise<void> {
    if (!FavoriteManager.isCloud()) {
      throw new Error('请先登录');
    }
    const key = FavoriteManager.sessionKey();
    const payload: RemoveFavoritesPayload = { ids: [], all: true };
    const res = await HttpClient.getInstance().post('/account/favorites/remove', payload);
    if (res.code !== 0) {
      throw new Error(res.msg || '清空收藏失败');
    }
    if (key === FavoriteManager.sessionKey()) {
      FavoriteManager.cachedMap = {};
      FavoriteManager.cachedKey = key;
      FavoriteManager.notifyChange();
    }
  }

  private static async readMap(force: boolean): Promise<Record<string, FavoriteItem>> {
    const key = FavoriteManager.sessionKey();
    if (!key) {
      FavoriteManager.cachedMap = null;
      FavoriteManager.cachedKey = '';
      return {};
    }
    if (!force && FavoriteManager.cachedMap !== null && FavoriteManager.cachedKey === key) {
      return FavoriteManager.cachedMap;
    }
    if (!force && FavoriteManager.inflight && FavoriteManager.inflightKey === key) {
      return FavoriteManager.inflight;
    }
    const promise = FavoriteManager.fetchAllCloud(key);
    FavoriteManager.inflight = promise;
    FavoriteManager.inflightKey = key;
    try {
      return await promise;
    } finally {
      if (FavoriteManager.inflight === promise) {
        FavoriteManager.inflight = null;
        FavoriteManager.inflightKey = '';
      }
    }
  }

  private static async fetchAllCloud(key: string): Promise<Record<string, FavoriteItem>> {
    const result: Record<string, FavoriteItem> = {};
    let total = 0;
    for (let page = 1; page <= MAX_CLOUD_PAGES; page++) {
      const params = new QueryParams().set('current', page).set('pageSize', CLOUD_PAGE_SIZE);
      const res = await HttpClient.getInstance().get('/account/favorites', params);
      if (res.code !== 0 || !res.data || typeof res.data !== 'object') {
        throw new Error(res.msg || '无法读取收藏');
      }
      const data = res.data as Record<string, Object>;
      total = Number(data['total'] ?? 0);
      const rawList = data['list'];
      if (!Array.isArray(rawList) || rawList.length === 0) {
        break;
      }
      for (let i = 0; i < rawList.length; i++) {
        const entry = rawList[i] as Record<string, Object>;
        if (!entry || typeof entry !== 'object') {
          continue;
        }
        const item = FavoriteManager.fromCloudRecord(entry);
        if (item.id) {
          result[item.id] = item;
        }
      }
      if (rawList.length < CLOUD_PAGE_SIZE || Object.keys(result).length >= total) {
        break;
      }
    }
    if (key === FavoriteManager.sessionKey()) {
      FavoriteManager.cachedMap = result;
      FavoriteManager.cachedKey = key;
    }
    return result;
  }
}
