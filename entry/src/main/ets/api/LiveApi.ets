import { HttpClient } from '../common/network/HttpClient';
import { QueryParams } from '../common/utils/QueryParams';
import { ApiEndpoint, ServerCompat } from '../services/ServerCompat';
import {
  LiveChannelsPage,
  LiveEpgNow,
  LiveEpgProgram,
  parseLiveChannelsPage,
  parseLiveEpgNowMap,
  parseLiveEpgPrograms
} from '../types/LiveModels';

// 对齐服务端 maxLivePageSize=2000，常规规模单次拉全并在本地筛选
export const LIVE_DEFAULT_PAGE_SIZE = 2000;

export class LiveApi {
  /** 获取聚合直播频道列表；服务端保留 HTTP 与 HTTPS 全部线路 */
  static async getChannels(
    group: string = '',
    keyword: string = '',
    page: number = 1,
    pageSize: number = LIVE_DEFAULT_PAGE_SIZE,
    timeoutMs: number = 15000
  ): Promise<LiveChannelsPage> {
    const params = new QueryParams()
      .set('page', Math.max(1, page))
      .set('pageSize', Math.min(LIVE_DEFAULT_PAGE_SIZE, Math.max(1, pageSize)));
    const g = group.trim();
    const kw = keyword.trim();
    if (g) {
      params.set('group', g);
    }
    if (kw) {
      params.set('keyword', kw);
    }
    const res = await HttpClient.getInstance().get(
      ServerCompat.getInstance().endpoint(ApiEndpoint.LIVE_CHANNELS),
      params,
      timeoutMs
    );
    if (res.code !== 0 || !res.data) {
      throw new Error(res.msg || '直播频道获取失败');
    }
    return parseLiveChannelsPage(res.data as Object);
  }

  /** 批量获取频道当前节目与进度 */
  static async getEpgNow(keys: string[], timeoutMs: number = 10000): Promise<Map<string, LiveEpgNow>> {
    const clean = keys.map((k: string) => k.trim()).filter((k: string) => k.length > 0);
    if (clean.length === 0) return new Map<string, LiveEpgNow>();
    const params = new QueryParams().set('keys', clean.join(','));
    const res = await HttpClient.getInstance().get(
      ServerCompat.getInstance().endpoint(ApiEndpoint.LIVE_EPG_NOW),
      params,
      timeoutMs
    );
    if (res.code !== 0 || !res.data) {
      return new Map<string, LiveEpgNow>();
    }
    return parseLiveEpgNowMap(res.data as Object);
  }

  /** 获取单频道当日节目单 */
  static async getChannelEpg(key: string, timeoutMs: number = 10000): Promise<LiveEpgProgram[]> {
    const trimmed = key.trim();
    if (!trimmed) return [];
    const params = new QueryParams().set('key', trimmed);
    const res = await HttpClient.getInstance().get(
      ServerCompat.getInstance().endpoint(ApiEndpoint.LIVE_EPG),
      params,
      timeoutMs
    );
    if (res.code !== 0 || !res.data) {
      return [];
    }
    return parseLiveEpgPrograms(res.data as Object);
  }
}
