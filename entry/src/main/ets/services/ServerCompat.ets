export enum ApiEndpoint {
  HOME,
  DAILY_UPDATES,
  CATEGORIES,
  CATEGORY_OVERVIEW,
  PLAY_INFO,
  RELATED,
  SEARCH,
  FILTER,
  HOT_KEYWORDS,
  STATS_VIEW,
  DANMAKU,
  LIVE_CHANNELS,
  LIVE_EPG_NOW,
  LIVE_EPG,
}

/** 服务端接口路径映射。 */
export class ServerCompat {
  private static instance: ServerCompat;

  private constructor() {}

  public static getInstance(): ServerCompat {
    if (!ServerCompat.instance) {
      ServerCompat.instance = new ServerCompat();
    }
    return ServerCompat.instance;
  }

  public endpoint(ep: ApiEndpoint): string {
    switch (ep) {
      case ApiEndpoint.HOME:
        return '/home';
      case ApiEndpoint.DAILY_UPDATES:
        return '/daily-updates';
      case ApiEndpoint.CATEGORIES:
        return '/categories';
      case ApiEndpoint.CATEGORY_OVERVIEW:
        return '/categories/overview';
      case ApiEndpoint.PLAY_INFO:
        return '/films/play-info';
      case ApiEndpoint.RELATED:
        return '/films/related';
      case ApiEndpoint.SEARCH:
        return '/films/search';
      case ApiEndpoint.FILTER:
        return '/films/filter';
      case ApiEndpoint.HOT_KEYWORDS:
        return '/search/hot-keywords';
      case ApiEndpoint.STATS_VIEW:
        return '/stats/view';
      case ApiEndpoint.DANMAKU:
        return '/film/danmaku';
      case ApiEndpoint.LIVE_CHANNELS:
        return '/live/channels';
      case ApiEndpoint.LIVE_EPG_NOW:
        return '/live/epg/now';
      case ApiEndpoint.LIVE_EPG:
        return '/live/epg';
    }
  }
}
