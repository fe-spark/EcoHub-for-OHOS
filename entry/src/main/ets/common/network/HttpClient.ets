import { http } from '@kit.NetworkKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ServerConfigManager } from '../../services/ServerConfigManager';
import { ApiEndpoint, ServerCompat } from '../../services/ServerCompat';
import { QueryParams } from '../utils/QueryParams';
import { SourceGuard } from '../../services/SourceGuard';
import { SiteHeartbeat } from '../../services/SiteHeartbeat';
import { TelemetryReporter } from '../../services/TelemetryReporter';
import { AppVersionUtil } from '../utils/AppVersionUtil';
import { Breakpoint } from '../utils/Breakpoint';

export interface ApiResponse {
  code: number;
  msg: string;
  data: Object | Object[] | string | number | boolean | null;
  /** 响应顶层的 meta（如弹幕接口的本站 / 全网条数与全网拉取结果），没有时为空 */
  meta?: Object | null;
}

interface TrackViewPayload {
  source: string;
  collect_source?: string;
  action: string;
  resource: string;
  page: string;
  resource_cat?: string;
  resource_title?: string;
  app_version?: string;
  device_model?: string;
  device_id?: string;
  screen?: string;
}

export class HttpStatusError extends Error {
  public readonly statusCode: number;

  constructor(statusCode: number, message: string) {
    super(message);
    this.name = 'HttpStatusError';
    this.statusCode = statusCode;
  }
}

export interface ConnectionResult {
  ok: boolean;
  message?: string;
  isPrivate?: boolean;
}

interface ThrownLike {
  name?: string;
  message?: string;
  code?: number | string;
}

export class HttpClient {
  private static instance: HttpClient;
  public static onMaintenance: ((hint: string) => void) | null = null;
  private userAgent: string = '';

  public static isServiceMaintenanceError(error: Object): boolean {
    if (error instanceof HttpStatusError) {
      return error.statusCode === 503;
    }
    const msg = (error instanceof Error) ? error.message : `${error}`;
    const lower = msg.toLowerCase();
    return lower.indexOf('503') >= 0 || lower.indexOf('service unavailable') >= 0;
  }

  private constructor() {
  }

  private async resolveUserAgent(): Promise<string> {
    if (this.userAgent) {
      return this.userAgent;
    }
    try {
      const version = await AppVersionUtil.getVersionName();
      this.userAgent = version ? `EcoHub-OHOS/${version}` : 'EcoHub-OHOS';
    } catch (_err) {
      this.userAgent = 'EcoHub-OHOS';
    }
    return this.userAgent;
  }

  public static getInstance(): HttpClient {
    if (!HttpClient.instance) {
      HttpClient.instance = new HttpClient();
    }
    return HttpClient.instance;
  }

  public async get(path: string, params?: QueryParams, timeout: number = 15000): Promise<ApiResponse> {
    const manager = ServerConfigManager.getInstance();
    let url = '';
    try {
      url = manager.buildApiUrl(path);
    } catch (err) {
      SourceGuard.intercept();
      if (err instanceof Error) {
        throw err;
      }
      throw new Error('未配置软件源');
    }
    if (params) {
      const query: string = params.toQuery();
      if (query.length > 0) {
        url = `${url}?${query}`;
      }
    }
    try {
      return await this.send(url, timeout);
    } catch (err) {
      throw HttpClient.wrapError(err);
    }
  }

  public async post(path: string, payload?: Record<string, Object | string | number | boolean>, timeout: number = 15000): Promise<ApiResponse> {
    const manager = ServerConfigManager.getInstance();
    let url = '';
    try {
      url = manager.buildApiUrl(path);
    } catch (err) {
      SourceGuard.intercept();
      if (err instanceof Error) {
        throw err;
      }
      throw new Error('未配置软件源');
    }
    const httpRequest = http.createHttp();
    const userAgent = await this.resolveUserAgent();
    let deviceId = '';
    try {
      deviceId = await ServerConfigManager.getInstance().getDeviceId();
    } catch (_err) {}
    const header: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'User-Agent': userAgent
    };
    if (deviceId) {
      header['X-Device-Id'] = deviceId;
      header['Device-Id'] = deviceId;
    }
    const provideKey = ServerConfigManager.getInstance().getProvideKey();
    if (provideKey) {
      header['X-Provide-Key'] = provideKey;
    }
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.POST,
        header: header,
        extraData: payload ? JSON.stringify(payload) : undefined,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout
      });
      httpRequest.destroy();
      if (response.responseCode === 200) {
        return JSON.parse(response.result as string) as ApiResponse;
      }
      let errMsg = `HTTP ${response.responseCode}`;
      const rawBody = typeof response.result === 'string' ? response.result : '';
      try {
        if (rawBody) {
          const errBody = JSON.parse(rawBody) as ApiResponse;
          if (errBody && errBody.msg) {
            errMsg = errBody.msg;
          }
        }
      } catch (_e) {}
      this.checkPrivateIntercept(response.responseCode, rawBody, errMsg);
      this.checkMaintenanceIntercept(response.responseCode, errMsg);
      if (response.responseCode >= 500 && response.responseCode !== 503) {
        TelemetryReporter.getInstance().captureError(errMsg, '', 'ohos.api', {
          'http.status': `${response.responseCode}`,
          'url': url
        });
      }
      throw new HttpStatusError(response.responseCode, errMsg);
    } catch (err) {
      httpRequest.destroy();
      throw HttpClient.wrapError(err);
    }
  }

  public trackView(action: string, resource: string = '', page: string = '', deviceModel: string = '', resourceCat: string = '', resourceTitle: string = '', collectSource: string = ''): void {
    if (!TelemetryReporter.getInstance().isAnalyticsEnabled()) {
      return;
    }
    this.sendTrack(action, resource, page, deviceModel, resourceCat, resourceTitle, collectSource).catch(() => {});
  }

  private currentScreen(): string {
    const w = Math.round(Breakpoint.windowWidth());
    const h = Math.round(Breakpoint.windowHeight());
    if (w <= 0 || h <= 0) {
      return '';
    }
    return `${w}x${h}`;
  }

  private resolveDeviceModel(customModel: string = ''): string {
    if (customModel && customModel.trim().length > 0) {
      return customModel.trim();
    }
    try {
      const market = (deviceInfo.marketName || '').trim();
      const product = (deviceInfo.productModel || '').trim();
      if (market && product && market !== product) {
        return `${market} (${product})`;
      }
      return market || product || '';
    } catch (_err) {
      return '';
    }
  }

  private async sendTrack(action: string, resource: string, page: string, deviceModel: string, resourceCat: string = '', resourceTitle: string = '', collectSource: string = ''): Promise<void> {
    const manager = ServerConfigManager.getInstance();
    let url = '';
    try {
      url = manager.buildApiUrl(ServerCompat.getInstance().endpoint(ApiEndpoint.STATS_VIEW));
    } catch (_err) {
      return;
    }
    const httpRequest = http.createHttp();
    const userAgent = await this.resolveUserAgent();
    let version = '';
    try {
      version = await AppVersionUtil.getVersionName();
    } catch (_err) {}

    let deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_err) {}

    const resolvedModel = this.resolveDeviceModel(deviceModel);

    const payload: TrackViewPayload = {
      source: 'harmony',
      action: action,
      resource: resource,
      page: page || action,
      resource_cat: resourceCat,
      resource_title: resourceTitle,
      app_version: version,
      device_model: resolvedModel,
      device_id: deviceId,
      screen: this.currentScreen()
    };
    const station = collectSource.trim();
    if (station.length > 0) {
      payload.collect_source = station;
    }
    try {
      const headers: Record<string, string> = {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent': userAgent
      };
      if (deviceId) {
        headers['X-Device-Id'] = deviceId;
        headers['Device-Id'] = deviceId;
      }
      const provideKey = ServerConfigManager.getInstance().getProvideKey();
      if (provideKey) {
        headers['X-Provide-Key'] = provideKey;
      }
      await httpRequest.request(url, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: JSON.stringify(payload),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: 5000
      });
    } catch (_err) {
    } finally {
      httpRequest.destroy();
    }
  }

  private formatConnectionError(error: Object): string {
    const msg = (error instanceof Error) ? error.message : `${error}`;
    const lower = msg.toLowerCase();

    // 1. 服务未启动、网关异常或拒绝连接，统一归为服务错误
    if (lower.indexOf('502') >= 0 ||
        lower.indexOf('503') >= 0 ||
        lower.indexOf('504') >= 0 ||
        lower.indexOf('bad gateway') >= 0 ||
        lower.indexOf('gateway timeout') >= 0 ||
        lower.indexOf('service unavailable') >= 0 ||
        lower.indexOf('connection refused') >= 0 ||
        lower.indexOf('connection reset') >= 0 ||
        lower.indexOf('failed to connect') >= 0 ||
        lower.indexOf('connection failed') >= 0) {
      return '服务未启动或网关异常 (服务错误)';
    }

    // 2. 超时
    if (lower.indexOf('timeout') >= 0 || lower.indexOf('timed out') >= 0) {
      return '连接超时，服务可能未启动或网络不可达';
    }

    // 3. 域名解析失败
    if (lower.indexOf('resolve') >= 0 || lower.indexOf('dns') >= 0 || lower.indexOf('host') >= 0) {
      return '无法解析软件源地址，请检查域名或网络';
    }

    return msg ? msg : '服务未启动或网关异常 (服务错误)';
  }

  public async testConnection(baseUrl: string): Promise<ConnectionResult> {
    const raw = baseUrl ? baseUrl.trim() : '';
    if (!raw) {
      return { ok: false, message: '请输入有效的软件源地址' };
    }
    const manager = ServerConfigManager.getInstance();
    const origin = ServerConfigManager.stripApiSuffix(manager.normalizeRaw(baseUrl));
    if (!origin || origin === 'https://' || origin === 'http://') {
      return { ok: false, message: '请输入有效的软件源地址' };
    }
    const key = ServerConfigManager.extractProvideKey(baseUrl);
    SourceGuard.beginSkip();
    try {
      const query = key ? `?key=${encodeURIComponent(key)}` : '';
      // 优先探测专有端点 /api/provide/app，可直接检验私有化与订阅密钥
      try {
        const res = await this.send(`${origin}/api/provide/app${query}`, 5000, key);
        if (res.code === 1 || res.code === 0) {
          await ServerCompat.getInstance().updateFromProvideApp(res.data as Object, ServerConfigManager.hostScope(origin));
          return { ok: true };
        }
        throw new Error(res.msg || '软件源响应异常');
      } catch (appErr) {
        if (HttpClient.isServiceMaintenanceError(appErr as Object)) {
          return { ok: false, message: '站点系统维护中，请稍后再试' };
        }
        const msg = (appErr instanceof Error) ? appErr.message : '';
        const lower = msg.toLowerCase();

        // 优先拦截 502/504 与拒绝连接等服务错误，防止误判为私有化
        if (lower.indexOf('502') >= 0 ||
            lower.indexOf('504') >= 0 ||
            lower.indexOf('bad gateway') >= 0 ||
            lower.indexOf('gateway timeout') >= 0 ||
            lower.indexOf('connection refused') >= 0 ||
            lower.indexOf('connection reset') >= 0) {
          return { ok: false, message: this.formatConnectionError(appErr as Object) };
        }

        // 若服务端明确返回私有化相关报错，向用户明确反馈
        if (msg.indexOf('私有化') >= 0 || msg.indexOf('订阅密钥') >= 0) {
          return { ok: false, isPrivate: true, message: msg };
        }

        // TODO(清理v2兼容): 若 /api/provide/app 返回 404（早期 v2.x 服务端），兜底探测 /api/health 并降级为 v2。
        // 停止支持 v2.x 时移除此 404 降级分支；服务端 /api/health 现已作为就绪/维护健康检查公开端点长期保留。
        if (msg.indexOf('404') >= 0) {
          const healthRes = await this.send(`${origin}/api/health${query}`, 5000, key);
          if (healthRes.code === 0) {
            await ServerCompat.getInstance().markFallbackV2(ServerConfigManager.hostScope(origin));
            return { ok: true };
          }
        }
        if (appErr instanceof Error) {
          throw appErr;
        }
        throw new Error(`${appErr}`);
      }
      return { ok: true };
    } catch (err) {
      if (HttpClient.isServiceMaintenanceError(err as Object)) {
        return { ok: false, message: '站点系统维护中，请稍后再试' };
      }
      return { ok: false, message: this.formatConnectionError(err as Object) };
    } finally {
      SourceGuard.endSkip();
    }
  }

  public async checkPrivateAccessValid(timeout: number = 5000): Promise<boolean> {
    const manager = ServerConfigManager.getInstance();
    const cachedUrl = manager.getCachedServerUrl();
    if (!cachedUrl) {
      return true;
    }
    const origin = ServerConfigManager.stripApiSuffix(manager.normalizeRaw(cachedUrl));
    if (!origin || origin === 'https://' || origin === 'http://') {
      return true;
    }
    const key = manager.getProvideKey();
    if (!key) {
      return false;
    }
    try {
      await this.send(`${origin}/api/provide/app`, timeout, key, false);
      return true;
    } catch (err) {
      if (err instanceof HttpStatusError && (err.statusCode === 401 || err.statusCode === 403)) {
        return false;
      }
      const msg = (err instanceof Error) ? err.message : `${err}`;
      if (msg.indexOf('私有化') >= 0 || msg.indexOf('订阅密钥') >= 0 || msg.indexOf('HTTP 401') >= 0 || msg.indexOf('HTTP 403') >= 0) {
        return false;
      }
      return true;
    }
  }

  private checkMaintenanceIntercept(statusCode: number, errMsg: string): void {
    if (statusCode !== 503 || SourceGuard.isSkipping()) {
      return;
    }
    const trimmed = errMsg ? errMsg.trim() : '';
    const hint = (trimmed && trimmed !== 'HTTP 503') ? trimmed : '';
    if (HttpClient.onMaintenance) {
      HttpClient.onMaintenance(hint);
    }
  }

  private checkPrivateIntercept(statusCode: number, rawBody: string, errMsg: string): void {
    if (statusCode !== 401 && statusCode !== 403) {
      return;
    }
    const hasPrivateFlag = rawBody.indexOf('"private_access":true') >= 0 || rawBody.indexOf('"private_access": true') >= 0;
    if (hasPrivateFlag || errMsg.indexOf('私有化') >= 0 || errMsg.indexOf('订阅密钥') >= 0) {
      SourceGuard.intercept();
    }
  }

  private async send(url: string, timeout: number, customKey?: string, interceptOnAuthFail: boolean = true): Promise<ApiResponse> {
    const httpRequest = http.createHttp();
    const userAgent = await this.resolveUserAgent();
    let deviceId = '';
    try {
      deviceId = await ServerConfigManager.getInstance().getDeviceId();
    } catch (_err) {}
    const header: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'User-Agent': userAgent
    };
    if (deviceId) {
      header['X-Device-Id'] = deviceId;
      header['Device-Id'] = deviceId;
    }
    const provideKey = customKey !== undefined ? customKey : ServerConfigManager.getInstance().getProvideKey();
    if (provideKey) {
      header['X-Provide-Key'] = provideKey;
    }
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        header: header,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout
      });
      httpRequest.destroy();
      if (response.responseCode === 200) {
        return JSON.parse(response.result as string) as ApiResponse;
      }
      let errMsg = `HTTP ${response.responseCode}`;
      const rawBody = typeof response.result === 'string' ? response.result : '';
      try {
        if (rawBody) {
          const errBody = JSON.parse(rawBody) as ApiResponse;
          if (errBody && errBody.msg) {
            errMsg = errBody.msg;
          }
        }
      } catch (_e) {}
      if (interceptOnAuthFail) {
        this.checkPrivateIntercept(response.responseCode, rawBody, errMsg);
        this.checkMaintenanceIntercept(response.responseCode, errMsg);
      }
      if (response.responseCode >= 500 && response.responseCode !== 503) {
        TelemetryReporter.getInstance().captureError(errMsg, '', 'ohos.api', {
          'http.status': `${response.responseCode}`,
          'url': url
        });
      }
      throw new HttpStatusError(response.responseCode, errMsg);
    } catch (err) {
      httpRequest.destroy();
      throw HttpClient.wrapError(err);
    }
  }

  /** 保留网络层原始异常文案，避免被收成「网络请求失败」 */
  private static wrapError(err: Object): Error {
    const emptyBodyHint = '服务器没有返回数据，请检查软件源地址或稍后重试';
    if (err instanceof Error) {
      if (err.message.indexOf('2300052') >= 0) {
        return new Error(emptyBodyHint);
      }
      return err;
    }
    const thrown = err as ThrownLike;
    const bits: string[] = [];
    if (thrown && thrown.name) {
      bits.push(`${thrown.name}`);
    }
    if (thrown && thrown.message) {
      bits.push(`${thrown.message}`);
    }
    if (thrown && thrown.code !== undefined && thrown.code !== null) {
      bits.push(`code: ${thrown.code}`);
    }
    const joined = bits.join(' ');
    if (joined.indexOf('2300052') >= 0) {
      return new Error(emptyBodyHint);
    }
    if (bits.length > 0) {
      return new Error(joined);
    }
    try {
      const rawJson = JSON.stringify(err);
      if (rawJson && rawJson !== '{}' && rawJson !== 'null') {
        return new Error(rawJson);
      }
    } catch (_e) {}
    const raw = `${err}`;
    return new Error(raw && raw !== '[object Object]' ? raw : '网络请求失败');
  }
}
