export interface TipChannel {
  key: string;
  label: string;
  qrImage: string;
  link: string;
}

export interface SentryPublicConfig {
  enabled: boolean;
  dsn: string;
  environment: string;
  tracesSampleRate: number;
}

export interface TelemetryPublicConfig {
  analyticsEnabled: boolean;
  sentry: SentryPublicConfig;
}

export interface BasicConfig {
  siteName: string;
  siteUrl: string;
  logo: string;
  keyword: string;
  describe: string;
  state: boolean;
  hint: string;
  privateAccess?: boolean;
  liveEnabled?: boolean;
  tipEnabled: boolean;
  tipTitle: string;
  tipMessage: string;
  tipChannels: TipChannel[];
  noticeEnabled?: boolean;
  noticeTitle?: string;
  noticeContent?: string;
  noticeShowInWeb?: boolean;
  noticeShowInApp?: boolean;
  noticeAppVersion?: string;
  noticeVersion?: string;
  danmakuEnabled?: boolean;
  telemetry?: TelemetryPublicConfig;
}

/**
 * 弹幕条目。服务端 GET /film/danmaku 返回归一化 JSON：
 * {text, time, color: "#rrggbb", mode: 0|1|2, border: boolean}
 */
export interface DanmakuComment {
  text: string;
  time: number; // 触发时间（秒）
  color: string; // #RRGGBB
  mode: number; // 0: 滚动, 1: 顶部固定, 2: 底部固定
  border: boolean; // 高亮（带边框），对应服务端 DanmakuItem.border
}
/** 弹幕候选作品条目，对齐服务端 DanmakuCandidate */
export interface DanmakuCandidate {
  animeId: number;
  animeTitle: string;
  episodeId: number;
  episodeTitle: string;
  episodeCount: number;
}
/** GET /film/danmaku 响应顶层的 meta：本站和全网弹幕各多少条，全网弹幕拉取结果及候选作品 */
export interface DanmakuMeta {
  local: number;
  network: number;
  networkStatus: string;
  networkReason: string;
  networkCached?: boolean;
  matchedAnimeId?: number;
  matchedAnime?: string;
  candidates?: DanmakuCandidate[];
}
export interface CategoryItem {
  id: number;
  pid: number;
  name: string;
  show: boolean;
  children: CategoryItem[];
}

export interface MovieBasicInfo {
  id: number;
  cid: number;
  pid: number;
  name: string;
  subTitle: string;
  cName: string;
  state: string;
  picture: string;
  pictureSlide: string;
  poster: string;
  actor: string;
  director: string;
  blurb: string;
  remarks: string;
  area: string;
  year: string;
  language: string;
  classTag: string;
  mid: string;
  sourceId: string;
  sourceMid: number;
  doubanScore?: string;
  rank?: number;
}

export interface BannerItem {
  id: string;
  mid: number;
  name: string;
  year: string;
  cName: string;
  poster: string;
  picture: string;
  pictureSlide: string;
  remark: string;
  blurb: string;
  area: string;
}

export interface HomeSection {
  id?: string;
  kind?: string;
  title?: string;
  autoSync?: boolean;
  syncChartKey?: string;
  nav: CategoryItem;
  movies: MovieBasicInfo[];
  hot: MovieBasicInfo[];
}

export interface HomeData {
  banners: BannerItem[];
  content: HomeSection[];
}

export interface PageInfo {
  pageSize: number;
  current: number;
  pageCount: number;
  total: number;
}

export interface DailyUpdateCategory {
  pid: number;
  name: string;
  count: number;
}

export interface DailyUpdateResult {
  list: MovieBasicInfo[];
  page: PageInfo;
  categories: DailyUpdateCategory[];
}

export interface SearchTag {
  Name: string;
  Value: string;
}

export interface FilterSearchMeta {
  titles: string[];
  titleKeys: string[];
  sortList: string[];
  tagKeys: string[];
  tagNames: string[][];
  tagValues: string[][];
}

export interface FilterResult {
  titleName: string;
  titleId: number;
  list: MovieBasicInfo[];
  page: PageInfo;
  params: string[];
  paramKeys: string[];
  search: FilterSearchMeta;
}

export interface ClassifyResult {
  titleName: string;
  titleId: number;
  children: CategoryItem[];
  news: MovieBasicInfo[];
  top: MovieBasicInfo[];
  recent: MovieBasicInfo[];
}

export interface MovieUrlInfo {
  episode: string;
  link: string;
}

export interface PlaySource {
  id: string;
  sourceId: string;
  name: string;
  linkList: MovieUrlInfo[];
}

export interface MovieDescriptor {
  subTitle: string;
  cName: string;
  enName: string;
  classTag: string;
  actor: string;
  director: string;
  writer: string;
  blurb: string;
  remarks: string;
  releaseDate: string;
  area: string;
  language: string;
  year: string;
  state: string;
  updateTime: string;
  dbScore: string;
  content: string;
}

export interface MovieDetail {
  id: number;
  cid: number;
  pid: number;
  name: string;
  picture: string;
  pictureSlide: string;
  descriptor: MovieDescriptor;
  list: PlaySource[];
  localUpdateTime: number;
  rawCid?: number;
}

export interface PlayInfo {
  detail: MovieDetail;
  current: MovieUrlInfo;
  currentPlayFrom: string;
  currentEpisode: number;
}

export interface HistoryItem {
  id: string;
  name: string;
  picture: string;
  sourceId: string;
  sourceName: string;
  episodeIndex: number;
  episode: string;
  currentTime: number;
  duration: number;
  timeStamp: number;
  revision?: string;
  unavailable?: boolean;
}

export interface SearchSourceTab {
  id: string;
  name: string;
  count: number;
  loading: boolean;
}

export interface SearchResult {
  list: MovieBasicInfo[];
  page: PageInfo;
  sources: SearchSourceTab[];
  error?: string;
}

export interface FavoriteItem {
  id: string;
  name: string;
  picture: string;
  cName?: string;
  remarks?: string;
  year?: string;
  area?: string;
  subTitle?: string;
  actor?: string;
  director?: string;
  createdAt: number;
  unavailable?: boolean;
}
