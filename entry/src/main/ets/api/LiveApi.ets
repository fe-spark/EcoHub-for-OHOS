import { HttpClient } from '../common/network/HttpClient';
import { QueryParams } from '../common/utils/QueryParams';
import { ApiEndpoint, ServerCompat } from '../services/ServerCompat';
import { LiveChannelsPage, parseLiveChannelsPage } from '../types/LiveModels';

export const LIVE_DEFAULT_PAGE_SIZE = 200;

export class LiveApi {
  /** 获取聚合直播频道列表；服务端根据 EcoHub-OHOS UA 自动保留 HTTP 与 HTTPS 线路 */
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
}
