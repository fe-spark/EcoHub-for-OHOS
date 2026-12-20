import { http } from '@kit.NetworkKit';
import { ServerConfigManager } from '../../services/ServerConfigManager';
import { ApiEndpoint, ServerCompat } from '../../services/ServerCompat';
import { QueryParams } from '../utils/QueryParams';
import { SourceGuard } from '../../services/SourceGuard';
import { TelemetryReporter } from '../../services/TelemetryReporter';
import { AppVersionUtil } from '../utils/AppVersionUtil';
import { Breakpoint } from '../utils/Breakpoint';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  AuthUser,
  buildAuthCookieHeader,
  buildClientDevicePayload,
  parseAuthUser,
  parseSetCookieHeaders,
  readSetCookieHeaders
} from '../utils/AuthCookieUtil';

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
  public readonly isAuthFailure: boolean;

  constructor(statusCode: number, message: string, isAuthFailure: boolean = false) {
    super(message);
    this.name = 'HttpStatusError';
    this.statusCode = statusCode;
    this.isAuthFailure = isAuthFailure;
  }
}

export interface ConnectionResult {
  ok: boolean;
  message?: string;
  isPrivate?: boolean;
  needLogin?: boolean;
  siteName?: string;
  siteLogo?: string;
}

export interface LoginResult {
  ok: boolean;
  message?: string;
  authToken?: string;
  deviceCookie?: string;
  user?: AuthUser | null;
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

  public static isSessionInvalidError(error: Object): boolean {
    if (error instanceof HttpStatusError) {
      return error.statusCode === 401 || (error.statusCode === 403 && error.isAuthFailure);
    }
    return false;
  }

  public static isPrivateAuthError(error: Object): boolean {
    if (error instanceof HttpStatusError) {
      return error.statusCode === 401 || (error.statusCode === 403 && error.isAuthFailure);
    }
    const msg = (error instanceof Error) ? error.message : `${error}`;
    return msg.indexOf('私有化') >= 0 ||
      msg.indexOf('请先登录') >= 0 ||
      msg.indexOf('请登录') >= 0 ||
      msg.indexOf('HTTP 401') >= 0;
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

  private async buildHeaders(cookieOverride?: string): Promise<Record<string, string>> {
    const userAgent = await this.resolveUserAgent();
    const manager = ServerConfigManager.getInstance();
    let deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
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
    const cookie = cookieOverride !== undefined ? cookieOverride : manager.authCookieHeader();
    if (cookie) {
      header['Cookie'] = cookie;
    }
    return header;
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

  public async post(
    path: string,
    payload?: Object,
    timeout: number = 15000,
    interceptOnAuthFail: boolean = true
  ): Promise<ApiResponse> {
    return this.sendWithBody(http.RequestMethod.POST, path, payload, timeout, interceptOnAuthFail);
  }

  public async put(
    path: string,
    payload?: Object,
    timeout: number = 15000,
    interceptOnAuthFail: boolean = true
  ): Promise<ApiResponse> {
    return this.sendWithBody(http.RequestMethod.PUT, path, payload, timeout, interceptOnAuthFail);
  }

  public async delete(
    path: string,
    payload?: Object,
    timeout: number = 15000,
    interceptOnAuthFail: boolean = true
  ): Promise<ApiResponse> {
    return this.sendWithBody(http.RequestMethod.DELETE, path, payload, timeout, interceptOnAuthFail);
  }

  private async sendWithBody(
    method: http.RequestMethod,
    path: string,
    payload?: Object,
    timeout: number = 15000,
    interceptOnAuthFail: boolean = true
  ): Promise<ApiResponse> {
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
    const requestOrigin = manager.getOrigin();
    const requestToken = manager.getAuthToken();
    const httpRequest = http.createHttp();
    const header = await this.buildHeaders();
    try {
      const response = await httpRequest.request(url, {
        method,
        header: header,
        extraData: payload !== undefined ? JSON.stringify(payload) : undefined,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout
      });
      httpRequest.destroy();
      return this.handleResponse(
        response.responseCode,
        response.result as string,
        url,
        interceptOnAuthFail,
        requestOrigin,
        requestToken
      );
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
    let version = '';
    try {
      version = await AppVersionUtil.getVersionName();
    } catch (_err) {}
    let deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_err) {}
    const payload: TrackViewPayload = {
      source: 'harmony',
      action: action,
      resource: resource,
      page: page || action,
      resource_cat: resourceCat,
      resource_title: resourceTitle,
      app_version: version,
      device_model: this.resolveDeviceModel(deviceModel),
      device_id: deviceId,
      screen: this.currentScreen()
    };
    const station = collectSource.trim();
    if (station.length > 0) {
      payload.collect_source = station;
    }
    try {
      const headers = await this.buildHeaders();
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
    if (lower.indexOf('timeout') >= 0 || lower.indexOf('timed out') >= 0) {
      return '连接超时，服务可能未启动或网络不可达';
    }
    if (lower.indexOf('resolve') >= 0 || lower.indexOf('dns') >= 0 || lower.indexOf('host') >= 0) {
      return '无法解析软件源地址，请检查域名或网络';
    }
    return msg ? msg : '服务未启动或网关异常 (服务错误)';
  }

  private normalizeOrigin(baseUrl: string): string {
    const raw = baseUrl ? baseUrl.trim() : '';
    if (!raw) {
      return '';
    }
    const origin = ServerConfigManager.stripApiSuffix(ServerConfigManager.getInstance().normalizeRaw(raw));
    if (!origin || origin === 'https://' || origin === 'http://') {
      return '';
    }
    return origin;
  }

  public async testConnection(baseUrl: string): Promise<ConnectionResult> {
    const origin = this.normalizeOrigin(baseUrl);
    if (!origin) {
      return { ok: false, message: '请输入有效的软件源地址' };
    }
    const manager = ServerConfigManager.getInstance();
    const saved = manager.readSessionForOrigin(origin);
    const cookie = buildAuthCookieHeader(saved.authToken, saved.deviceCookie);
    SourceGuard.beginSkip();
    try {
      const res = await this.send(`${origin}/api/config/basic`, 5000, cookie, false);
      if (res.code !== 0 || !res.data || typeof res.data !== 'object') {
        return { ok: false, message: res.msg || '软件源响应异常' };
      }
      const data = res.data as Record<string, Object>;
      const siteName = `${data['siteName'] ?? ''}`.trim();
      const rawLogo = `${data['logo'] ?? ''}`.trim();
      const siteLogo = !rawLogo
        ? ''
        : ((rawLogo.indexOf('http://') === 0 || rawLogo.indexOf('https://') === 0)
          ? rawLogo
          : (rawLogo.charAt(0) === '/' ? `${origin}${rawLogo}` : `${origin}/${rawLogo}`));
      const state = data['state'] !== false;
      const privateAccess = data['privateAccess'] === true;
      if (!state) {
        return { ok: false, siteName, siteLogo, message: '站点系统维护中，请稍后再试' };
      }
      if (!privateAccess) {
        if (saved.authToken) {
          this.fetchAccountInfo(origin, saved.authToken, saved.deviceCookie).then((user: AuthUser | null) => {
            if (user) {
              manager.setCurrentUserForOrigin(origin, user);
            }
          }).catch(() => {});
        }
        return { ok: true, siteName, siteLogo };
      }
      if (!saved.authToken) {
        return {
          ok: false,
          isPrivate: true,
          needLogin: true,
          siteName,
          siteLogo,
          message: '该站点已开启前台需登录访问，请登录账号'
        };
      }
      try {
        const user = await this.fetchAccountInfo(origin, saved.authToken, saved.deviceCookie);
        await manager.setCurrentUserForOrigin(origin, user);
        return { ok: true, isPrivate: true, siteName, siteLogo };
      } catch (err) {
        if (HttpClient.isPrivateAuthError(err as Object)) {
          await manager.clearAuthToken(origin);
          return {
            ok: false,
            isPrivate: true,
            needLogin: true,
            siteName,
            siteLogo,
            message: '登录状态已失效，请重新登录'
          };
        }
        if (err instanceof Error) {
          throw err;
        }
        throw new Error(`${err}`);
      }
    } catch (err) {
      if (HttpClient.isServiceMaintenanceError(err as Object)) {
        return { ok: false, message: '站点系统维护中，请稍后再试' };
      }
      return { ok: false, message: this.formatConnectionError(err as Object) };
    } finally {
      SourceGuard.endSkip();
    }
  }

  public async login(baseUrl: string, userName: string, password: string, isTablet: boolean = false): Promise<LoginResult> {
    const origin = this.normalizeOrigin(baseUrl);
    if (!origin) {
      return { ok: false, message: '请输入有效的软件源地址' };
    }
    const manager = ServerConfigManager.getInstance();
    const saved = manager.readSessionForOrigin(origin);
    const cookie = buildAuthCookieHeader('', saved.deviceCookie);
    const headers = await this.buildHeaders(cookie);
    const url = `${origin}/api/login`;
    const httpRequest = http.createHttp();
    SourceGuard.beginSkip();
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: JSON.stringify({
          userName: userName.trim(),
          password,
          clientDevice: buildClientDevicePayload(isTablet)
        }),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 15000
      });
      const apiRes = this.handleResponse(response.responseCode, response.result as string, url, false, origin, '');
      if (apiRes.code !== 0) {
        return { ok: false, message: apiRes.msg || '登录失败，请检查账号或密码' };
      }
      const parsed = parseSetCookieHeaders(readSetCookieHeaders(response.header as Object));
      if (!parsed.authToken) {
        return { ok: false, message: '登录成功但未收到会话凭据' };
      }
      const deviceCookie = parsed.deviceCookie || saved.deviceCookie;
      let user: AuthUser | null = null;
      try {
        user = await this.fetchAccountInfo(origin, parsed.authToken, deviceCookie);
      } catch (_err) {
      }
      return {
        ok: true,
        authToken: parsed.authToken,
        deviceCookie,
        user
      };
    } catch (err) {
      return { ok: false, message: this.formatConnectionError(err as Object) };
    } finally {
      httpRequest.destroy();
      SourceGuard.endSkip();
    }
  }

  public async fetchAccountInfo(
    origin?: string,
    authToken?: string,
    deviceCookie?: string,
    timeout: number = 8000
  ): Promise<AuthUser | null> {
    const manager = ServerConfigManager.getInstance();
    const targetOrigin = (origin && origin.trim().length > 0) ? this.normalizeOrigin(origin) : manager.getOrigin();
    if (!targetOrigin) {
      return null;
    }
    const token = authToken !== undefined ? authToken : manager.getAuthToken();
    if (!token) {
      return null;
    }
    const cookie = buildAuthCookieHeader(token, deviceCookie !== undefined ? deviceCookie : manager.getDeviceCookie());
    const res = await this.send(`${targetOrigin}/api/account/info`, timeout, cookie, false);
    if (res.code !== 0 || !res.data || typeof res.data !== 'object') {
      return null;
    }
    return parseAuthUser(res.data as Object);
  }

  public async logout(): Promise<void> {
    const manager = ServerConfigManager.getInstance();
    const origin = manager.getOrigin();
    if (origin && manager.hasAuthToken()) {
      const httpRequest = http.createHttp();
      try {
        const headers = await this.buildHeaders();
        await httpRequest.request(`${origin}/api/logout`, {
          method: http.RequestMethod.POST,
          header: headers,
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: 5000,
          readTimeout: 5000
        });
      } catch (_err) {
      } finally {
        httpRequest.destroy();
      }
    }
    await manager.clearAuthToken();
  }

  public async checkPrivateAccessValid(timeout: number = 5000): Promise<boolean> {
    const manager = ServerConfigManager.getInstance();
    const origin = manager.getOrigin();
    if (!origin) {
      return true;
    }
    const token = manager.getAuthToken();
    if (!token) {
      return false;
    }
    try {
      const user = await this.fetchAccountInfo(origin, token, undefined, timeout);
      if (user && origin === manager.getOrigin() && token === manager.getAuthToken()) {
        await manager.setCurrentUserForOrigin(origin, user);
      }
      return true;
    } catch (err) {
      if (HttpClient.isSessionInvalidError(err as Object)) {
        if (origin === manager.getOrigin() && token === manager.getAuthToken()) {
          await manager.clearAuthToken(origin);
        }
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

  private static isBackendAuthFailure(rawBody: string, errMsg: string): boolean {
    const hasPrivateFlag = rawBody.indexOf('"private_access":true') >= 0 || rawBody.indexOf('"private_access": true') >= 0;
    if (hasPrivateFlag) {
      return true;
    }
    return errMsg.indexOf('私有化') >= 0 ||
      errMsg.indexOf('请先登录') >= 0 ||
      errMsg.indexOf('请登录') >= 0 ||
      errMsg.indexOf('禁用') >= 0 ||
      errMsg.indexOf('身份验证信息已失效') >= 0 ||
      errMsg.indexOf('登录已失效') >= 0;
  }

  private checkPrivateIntercept(
    statusCode: number,
    rawBody: string,
    errMsg: string,
    requestOrigin: string,
    requestToken: string
  ): void {
    if (SourceGuard.isSkipping() || (statusCode !== 401 && statusCode !== 403)) {
      return;
    }
    const manager = ServerConfigManager.getInstance();
    if (requestOrigin !== manager.getOrigin() || requestToken !== manager.getAuthToken()) {
      return;
    }
    if (HttpClient.isBackendAuthFailure(rawBody, errMsg)) {
      manager.clearAuthToken(requestOrigin).catch(() => {});
      SourceGuard.intercept(undefined, undefined, 'login');
    }
  }

  private handleResponse(
    statusCode: number,
    rawResult: string,
    url: string,
    interceptOnAuthFail: boolean,
    requestOrigin: string,
    requestToken: string
  ): ApiResponse {
    if (statusCode === 200) {
      return JSON.parse(rawResult) as ApiResponse;
    }
    let errMsg = `HTTP ${statusCode}`;
    const rawBody = typeof rawResult === 'string' ? rawResult : '';
    try {
      if (rawBody) {
        const errBody = JSON.parse(rawBody) as ApiResponse;
        if (errBody && errBody.msg) {
          errMsg = errBody.msg;
        }
      }
    } catch (_e) {}
    const isAuthFailure = HttpClient.isBackendAuthFailure(rawBody, errMsg);
    if (interceptOnAuthFail) {
      this.checkPrivateIntercept(statusCode, rawBody, errMsg, requestOrigin, requestToken);
      this.checkMaintenanceIntercept(statusCode, errMsg);
    }
    if (statusCode >= 500 && statusCode !== 503) {
      TelemetryReporter.getInstance().captureError(errMsg, '', 'ohos.api', {
        'http.status': `${statusCode}`,
        'url': url
      });
    }
    throw new HttpStatusError(statusCode, errMsg, isAuthFailure);
  }

  private async send(url: string, timeout: number, cookieOverride?: string, interceptOnAuthFail: boolean = true): Promise<ApiResponse> {
    const manager = ServerConfigManager.getInstance();
    const requestOrigin = manager.getOrigin();
    const requestToken = manager.getAuthToken();
    const httpRequest = http.createHttp();
    const header = await this.buildHeaders(cookieOverride);
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        header: header,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout
      });
      httpRequest.destroy();
      return this.handleResponse(
        response.responseCode,
        response.result as string,
        url,
        interceptOnAuthFail,
        requestOrigin,
        requestToken
      );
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
    const like = err as ThrownLike;
    const code = like && like.code !== undefined ? `${like.code}` : '';
    const msg = like && like.message ? like.message : `${err}`;
    if (code === '2300052' || msg.indexOf('2300052') >= 0) {
      return new Error(emptyBodyHint);
    }
    return new Error(msg || '网络请求失败');
  }
}
