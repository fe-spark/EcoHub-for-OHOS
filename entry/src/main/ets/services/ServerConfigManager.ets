import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AuthUser, buildAuthCookieHeader, decodeAuthUser } from '../common/utils/AuthCookieUtil';

const PREF_NAME = 'ecohub_settings';
const KEY_SERVER_URL = 'server_base_url';
const KEY_SERVER_HISTORY = 'server_url_history';
const KEY_DEVICE_ID = 'device_unique_id';
const KEY_AUTH_TOKEN_PREFIX = 'auth_token';
const KEY_DEVICE_COOKIE_PREFIX = 'device_cookie';
const KEY_AUTH_USER_PREFIX = 'auth_user';
const MAX_SERVER_HISTORY = 10;

export interface SavedAuthSession {
  authToken: string;
  deviceCookie: string;
  user: AuthUser | null;
}

export class ServerConfigManager {
  private static instance: ServerConfigManager;
  private pref: preferences.Preferences | null = null;
  private cachedUrl: string = '';
  private cachedDeviceId: string = '';
  private cachedAuthToken: string = '';
  private cachedDeviceCookie: string = '';
  private cachedUser: AuthUser | null = null;
  private deviceIdInflight: Promise<string> | null = null;

  private constructor() {
  }

  public static getInstance(): ServerConfigManager {
    if (!ServerConfigManager.instance) {
      ServerConfigManager.instance = new ServerConfigManager();
    }
    return ServerConfigManager.instance;
  }

  public async init(context: common.UIAbilityContext): Promise<void> {
    try {
      this.pref = await preferences.getPreferences(context, PREF_NAME);
      this.cachedUrl = (await this.pref.get(KEY_SERVER_URL, '')) as string;
      this.loadSessionFromPrefs(this.storageScope());
    } catch (err) {
      console.error('Failed to get preferences:', JSON.stringify(err));
    }
  }

  public getAuthToken(): string {
    return this.cachedAuthToken;
  }

  public getDeviceCookie(): string {
    return this.cachedDeviceCookie;
  }

  public getCurrentUser(): AuthUser | null {
    return this.cachedUser;
  }

  public hasAuthToken(): boolean {
    return this.cachedAuthToken.length > 0;
  }

  public authCookieHeader(authTokenOverride?: string, deviceCookieOverride?: string): string {
    return buildAuthCookieHeader(
      authTokenOverride !== undefined ? authTokenOverride : this.cachedAuthToken,
      deviceCookieOverride !== undefined ? deviceCookieOverride : this.cachedDeviceCookie
    );
  }

  private scopeKeyFor(prefix: string, scope: string): string {
    return scope ? `${prefix}@${scope}` : '';
  }

  private loadSessionFromPrefs(scope: string): void {
    if (!scope || !this.pref) {
      this.cachedAuthToken = '';
      this.cachedDeviceCookie = '';
      this.cachedUser = null;
      return;
    }
    try {
      this.cachedAuthToken = (this.pref.getSync(this.scopeKeyFor(KEY_AUTH_TOKEN_PREFIX, scope), '') as string) || '';
      this.cachedDeviceCookie = (this.pref.getSync(this.scopeKeyFor(KEY_DEVICE_COOKIE_PREFIX, scope), '') as string) || '';
      const rawUser = (this.pref.getSync(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope), '') as string) || '';
      this.cachedUser = decodeAuthUser(rawUser);
    } catch (_err) {
      this.cachedAuthToken = '';
      this.cachedDeviceCookie = '';
      this.cachedUser = null;
    }
  }

  public readSessionForOrigin(origin: string): SavedAuthSession {
    const scope = ServerConfigManager.hostScope(ServerConfigManager.stripApiSuffix(this.normalizeRaw(origin)));
    if (!scope) {
      return { authToken: '', deviceCookie: '', user: null };
    }
    if (scope === this.storageScope()) {
      return {
        authToken: this.cachedAuthToken,
        deviceCookie: this.cachedDeviceCookie,
        user: this.cachedUser
      };
    }
    if (!this.pref) {
      return { authToken: '', deviceCookie: '', user: null };
    }
    try {
      const authToken = (this.pref.getSync(this.scopeKeyFor(KEY_AUTH_TOKEN_PREFIX, scope), '') as string) || '';
      const deviceCookie = (this.pref.getSync(this.scopeKeyFor(KEY_DEVICE_COOKIE_PREFIX, scope), '') as string) || '';
      const rawUser = (this.pref.getSync(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope), '') as string) || '';
      return { authToken, deviceCookie, user: decodeAuthUser(rawUser) };
    } catch (_err) {
      return { authToken: '', deviceCookie: '', user: null };
    }
  }

  public async setAuthSessionForOrigin(
    origin: string,
    authToken: string,
    deviceCookie?: string,
    user?: AuthUser | null
  ): Promise<void> {
    const scope = ServerConfigManager.hostScope(ServerConfigManager.stripApiSuffix(this.normalizeRaw(origin)));
    if (!scope || !this.pref) {
      return;
    }
    try {
      await this.pref.put(this.scopeKeyFor(KEY_AUTH_TOKEN_PREFIX, scope), authToken);
      if (deviceCookie && deviceCookie.length > 0) {
        await this.pref.put(this.scopeKeyFor(KEY_DEVICE_COOKIE_PREFIX, scope), deviceCookie);
      }
      if (user) {
        await this.pref.put(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope), JSON.stringify(user));
      } else {
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope));
      }
      await this.pref.flush();
    } catch (_err) {
    }
    if (scope === this.storageScope()) {
      this.cachedAuthToken = authToken;
      if (deviceCookie && deviceCookie.length > 0) {
        this.cachedDeviceCookie = deviceCookie;
      }
      this.cachedUser = user || null;
    }
  }

  public async setCurrentUserForOrigin(origin: string, user: AuthUser | null): Promise<void> {
    const scope = ServerConfigManager.hostScope(ServerConfigManager.stripApiSuffix(this.normalizeRaw(origin)));
    if (!scope || !this.pref) {
      return;
    }
    try {
      if (user) {
        await this.pref.put(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope), JSON.stringify(user));
      } else {
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope));
      }
      await this.pref.flush();
    } catch (_err) {
    }
    if (scope === this.storageScope()) {
      this.cachedUser = user;
    }
  }

  public async clearAuthToken(origin?: string): Promise<void> {
    const scope = (origin && origin.trim().length > 0)
      ? ServerConfigManager.hostScope(ServerConfigManager.stripApiSuffix(this.normalizeRaw(origin)))
      : this.storageScope();
    if (!scope) {
      return;
    }
    if (this.pref) {
      try {
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_TOKEN_PREFIX, scope));
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope));
        await this.pref.flush();
      } catch (_err) {
      }
    }
    if (scope === this.storageScope()) {
      this.cachedAuthToken = '';
      this.cachedUser = null;
    }
  }

  public async getServerUrl(): Promise<string> {
    if (this.cachedUrl) {
      return this.cachedUrl;
    }
    if (!this.pref) {
      return '';
    }
    try {
      this.cachedUrl = (await this.pref.get(KEY_SERVER_URL, '')) as string;
      this.loadSessionFromPrefs(this.storageScope());
      return this.cachedUrl;
    } catch (_err) {
      return '';
    }
  }

  public async getDeviceId(): Promise<string> {
    if (this.cachedDeviceId) {
      return this.cachedDeviceId;
    }
    if (this.deviceIdInflight) {
      return this.deviceIdInflight;
    }
    this.deviceIdInflight = this.loadOrCreateDeviceId();
    try {
      return await this.deviceIdInflight;
    } finally {
      this.deviceIdInflight = null;
    }
  }

  private async loadOrCreateDeviceId(): Promise<string> {
    if (this.cachedDeviceId) {
      return this.cachedDeviceId;
    }
    if (!this.pref) {
      return '';
    }
    try {
      let id = (await this.pref.get(KEY_DEVICE_ID, '')) as string;
      if (!id) {
        id = this.newDeviceId();
        await this.pref.put(KEY_DEVICE_ID, id);
        await this.pref.flush();
      }
      this.cachedDeviceId = id;
      return id;
    } catch (_err) {
      return '';
    }
  }

  private newDeviceId(): string {
    let rand = '';
    try {
      rand = util.generateRandomUUID(true).replace(/-/g, '');
    } catch (_err) {
      rand = Math.floor(Math.random() * 0x100000000).toString(36);
    }
    return `ohos_${Date.now().toString(36)}_${rand}`;
  }

  public getCachedServerUrl(): string {
    return this.cachedUrl;
  }

  public getPreferences(): preferences.Preferences | null {
    return this.pref;
  }

  public getOrigin(): string {
    if (!this.cachedUrl.trim()) {
      return '';
    }
    return ServerConfigManager.stripApiSuffix(this.normalizeRaw(this.cachedUrl));
  }

  public storageScope(): string {
    return ServerConfigManager.hostScope(this.getOrigin());
  }

  public scopedKey(name: string): string {
    const scope = this.storageScope();
    if (!scope) {
      return '';
    }
    return `${name}@${scope}`;
  }

  public static hostScope(origin: string): string {
    let value = origin.trim().toLowerCase();
    if (!value) {
      return '';
    }
    if (value.indexOf('https://') === 0) {
      value = value.substring(8);
    } else if (value.indexOf('http://') === 0) {
      value = value.substring(7);
    }
    const slash = value.indexOf('/');
    if (slash >= 0) {
      value = value.substring(0, slash);
    }
    return value;
  }

  public isSameOrigin(url: string): boolean {
    const origin = this.getOrigin().toLowerCase();
    if (!origin) {
      return false;
    }
    const target = url.trim().toLowerCase();
    if (target.indexOf(origin) !== 0) {
      return false;
    }
    if (target.length === origin.length) {
      return true;
    }
    const next = target.charAt(origin.length);
    return next === '/' || next === '?' || next === '#';
  }

  /** 仅对同源请求附带登录 Cookie，防止会话凭据泄露给第三方域名。 */
  public authHeadersForUrl(url: string): Record<string, string> {
    if (!this.isSameOrigin(url)) {
      return {};
    }
    const cookie = this.authCookieHeader();
    if (!cookie) {
      return {};
    }
    return { 'Cookie': cookie };
  }

  public getApiBase(): string {
    const origin = this.getOrigin();
    return origin ? `${origin}/api` : '';
  }

  public resolveMediaUrl(path: string): string {
    if (!path) {
      return '';
    }
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    const origin = this.getOrigin();
    if (!origin) {
      return path;
    }
    return path.startsWith('/') ? `${origin}${path}` : `${origin}/${path}`;
  }

  public async getServerHistory(): Promise<string[]> {
    if (!this.pref) {
      return this.cachedUrl ? [this.cachedUrl] : [];
    }
    try {
      const raw = (await this.pref.get(KEY_SERVER_HISTORY, '[]')) as string;
      const list = JSON.parse(raw) as string[];
      if (Array.isArray(list) && list.length > 0) {
        return list;
      }
      if (this.cachedUrl) {
        return [this.cachedUrl];
      }
      return [];
    } catch (_err) {
      return this.cachedUrl ? [this.cachedUrl] : [];
    }
  }

  public async addServerHistory(url: string): Promise<void> {
    const cleanUrl = ServerConfigManager.stripApiSuffix(this.normalizeRaw(url));
    if (!cleanUrl || !this.pref) {
      return;
    }
    try {
      const current = await this.getServerHistory();
      const filtered = current.filter((item: string) => item !== cleanUrl);
      filtered.unshift(cleanUrl);
      if (filtered.length > MAX_SERVER_HISTORY) {
        filtered.length = MAX_SERVER_HISTORY;
      }
      await this.pref.put(KEY_SERVER_HISTORY, JSON.stringify(filtered));
      await this.pref.flush();
    } catch (_err) {
    }
  }

  public async removeServerHistory(url: string): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      const current = await this.getServerHistory();
      const filtered = current.filter((item: string) => item !== url);
      await this.pref.put(KEY_SERVER_HISTORY, JSON.stringify(filtered));
      await this.pref.flush();
    } catch (_err) {
    }
  }

  public async clearServerHistory(): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put(KEY_SERVER_HISTORY, '[]');
      await this.pref.flush();
    } catch (_err) {
    }
  }

  public async setServerUrl(url: string): Promise<void> {
    const cleanUrl = ServerConfigManager.stripApiSuffix(this.normalizeRaw(url));
    console.info(`[ServerConfig] 切换软件源: ${cleanUrl}`);
    this.cachedUrl = cleanUrl;
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put(KEY_SERVER_URL, cleanUrl);
      await this.pref.flush();
      await this.addServerHistory(cleanUrl);
      this.loadSessionFromPrefs(this.storageScope());
    } catch (_err) {
    }
  }

  public async clearServerUrl(): Promise<void> {
    const scope = this.storageScope();
    this.cachedUrl = '';
    this.cachedAuthToken = '';
    this.cachedDeviceCookie = '';
    this.cachedUser = null;
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.delete(KEY_SERVER_URL);
      if (scope) {
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_TOKEN_PREFIX, scope));
        await this.pref.delete(this.scopeKeyFor(KEY_AUTH_USER_PREFIX, scope));
      }
      await this.pref.flush();
    } catch (_err) {
    }
  }

  public normalizeRaw(url: string): string {
    let cleanUrl = url.trim();
    if (cleanUrl.endsWith('/')) {
      cleanUrl = cleanUrl.replace(/\/+$/g, '');
    }
    if (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://')) {
      cleanUrl = `https://${cleanUrl}`;
    }
    return cleanUrl;
  }

  /** 解析站点根地址（移除查询参数、尾部斜杠与 `/api` 后缀）。 */
  public static stripApiSuffix(url: string): string {
    let base = url.trim();
    const queryIndex = base.indexOf('?');
    if (queryIndex >= 0) {
      base = base.substring(0, queryIndex);
    }
    base = base.replace(/\/+$/g, '');
    while (/\/api$/i.test(base)) {
      base = base.replace(/\/api$/i, '').replace(/\/+$/g, '');
    }
    return base;
  }

  public buildApiUrl(path: string): string {
    const apiBase = this.getApiBase();
    if (!apiBase) {
      throw new Error('未配置软件源');
    }
    const apiPath = path.startsWith('/') ? path : `/${path}`;
    return `${apiBase}${apiPath}`;
  }
}
