import { LIVE_DEFAULT_PAGE_SIZE, LiveApi } from '../api/LiveApi';
import { filterLiveChannelsLocally } from '../components/live/LiveStreamSwitch';
import { LiveChannelItem, LiveChannelsPage } from '../types/LiveModels';

export interface LiveFeedLoadResult {
  ok: boolean;
  localMatched?: LiveChannelItem[];
  payload?: LiveChannelsPage;
  errorText?: string;
}

/** 直播频道分页缓存与防竞态加载器 */
export class LiveFeedStore {
  private static readonly MAX_QUERY_CACHE = 20;

  private allChannelsCache: LiveChannelItem[] | null = null;
  private queryCache: Map<string, LiveChannelsPage> = new Map<string, LiveChannelsPage>();
  private requestSeq: number = 0;

  public clearCache(): void {
    this.allChannelsCache = null;
    this.queryCache.clear();
  }

  public cancelPending(): void {
    this.requestSeq += 1;
  }

  /** 若全量频道已缓存在本地，直接同步过滤返回，避免无谓的 loading 闪烁与微任务延迟 */
  public matchLocally(group: string, allGroupKey: string, keyword: string): LiveChannelItem[] | null {
    if (!this.allChannelsCache) {
      return null;
    }
    return filterLiveChannelsLocally(this.allChannelsCache, group, allGroupKey, keyword.trim());
  }

  /** 读取查询缓存（若命中则直接同步返回） */
  public getCachedQuery(group: string, allGroupKey: string, keyword: string): LiveChannelsPage | null {
    const normGroup = group === allGroupKey ? '' : group.trim();
    const normKw = keyword.trim();
    return this.queryCache.get(`${normGroup}::${normKw}`) || null;
  }

  private saveQueryCache(key: string, payload: LiveChannelsPage): void {
    if (!this.queryCache.has(key) && this.queryCache.size >= LiveFeedStore.MAX_QUERY_CACHE) {
      const oldest = this.queryCache.keys().next();
      if (!oldest.done) {
        this.queryCache.delete(oldest.value);
      }
    }
    this.queryCache.set(key, payload);
  }

  public async fetchPage(
    targetPage: number,
    append: boolean,
    group: string,
    allGroupKey: string,
    keyword: string,
    force: boolean
  ): Promise<LiveFeedLoadResult> {
    const normGroup = group === allGroupKey ? '' : group.trim();
    const normKw = keyword.trim();
    const cacheKey = `${normGroup}::${normKw}`;

    if (!append && !force) {
      if (this.allChannelsCache) {
        this.cancelPending();
        const matched = filterLiveChannelsLocally(this.allChannelsCache, group, allGroupKey, normKw);
        return { ok: true, localMatched: matched };
      }
      const cached = this.queryCache.get(cacheKey);
      if (cached) {
        this.cancelPending();
        return { ok: true, payload: cached };
      }
    }

    const seq = ++this.requestSeq;
    try {
      const payload = await LiveApi.getChannels(normGroup, normKw, targetPage, LIVE_DEFAULT_PAGE_SIZE);
      if (seq !== this.requestSeq) {
        return { ok: false };
      }
      if (!append) {
        if (!normGroup && !normKw && !payload.hasMore) {
          this.allChannelsCache = payload.channels;
        } else {
          this.saveQueryCache(cacheKey, payload);
        }
      }
      return { ok: true, payload };
    } catch (err) {
      if (seq !== this.requestSeq) {
        return { ok: false };
      }
      return {
        ok: false,
        errorText: err instanceof Error ? err.message : `${err}`
      };
    }
  }
}
