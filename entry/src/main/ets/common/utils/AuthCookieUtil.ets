import { deviceInfo } from '@kit.BasicServicesKit';

export const AUTH_COOKIE_NAME = 'ecohub_auth_token';
export const DEVICE_COOKIE_NAME = 'ecohub_browser_device';

export interface AuthUser {
  id: number;
  userName: string;
  nickName: string;
  email: string;
  avatar: string;
  role: number;
}

export interface ParsedAuthCookies {
  authToken: string;
  deviceCookie: string;
  authTokenCleared: boolean;
}

export interface ClientDevicePayload {
  type: string;
  platform: string;
  model: string;
}

export function authUserDisplayName(user: AuthUser | null): string {
  if (!user) {
    return '';
  }
  const nick = (user.nickName || '').trim();
  if (nick.length > 0) {
    return nick;
  }
  return (user.userName || '').trim();
}

export function parseAuthUser(raw: Object | null | undefined): AuthUser | null {
  if (!raw || typeof raw !== 'object') {
    return null;
  }
  const rec = raw as Record<string, Object>;
  const rawId = Number(rec['id'] ?? 0);
  const rawRole = Number(rec['role'] ?? 0);
  const user: AuthUser = {
    id: Number.isFinite(rawId) ? rawId : 0,
    userName: `${rec['userName'] ?? ''}`.trim(),
    nickName: `${rec['nickName'] ?? ''}`.trim(),
    email: `${rec['email'] ?? ''}`.trim(),
    avatar: `${rec['avatar'] ?? ''}`.trim(),
    role: Number.isFinite(rawRole) ? rawRole : 0
  };
  return (user.userName.length > 0 || user.id > 0) ? user : null;
}

export function decodeAuthUser(raw: string): AuthUser | null {
  if (!raw || raw.trim().length === 0) {
    return null;
  }
  try {
    return parseAuthUser(JSON.parse(raw) as Object);
  } catch (_err) {
    return null;
  }
}

/** 拆分可能被逗号合并的多条 Set-Cookie（跳过 Expires 日期里的逗号）。 */
export function splitSetCookieHeader(raw: string): string[] {
  const result: string[] = [];
  let buffer = '';
  let inExpires = false;
  for (let i = 0; i < raw.length; i++) {
    const ch = raw.charAt(i);
    if (ch === ',') {
      if (inExpires) {
        buffer += ch;
        inExpires = false;
        continue;
      }
      const entry = buffer.trim();
      if (entry.length > 0) {
        result.push(entry);
      }
      buffer = '';
      continue;
    }
    buffer += ch;
    if (ch === ';') {
      inExpires = false;
    } else if (ch === '=' && buffer.length >= 8) {
      const lower = buffer.toLowerCase();
      if (lower.endsWith('; expires=') || lower.endsWith(';expires=')) {
        inExpires = true;
      }
    }
  }
  const last = buffer.trim();
  if (last.length > 0) {
    result.push(last);
  }
  return result;
}

/** 从响应头读取 Set-Cookie（兼容 string 或 string[]）。 */
export function readSetCookieHeaders(header: Object | undefined): string[] {
  if (!header || typeof header !== 'object') {
    return [];
  }
  const bag = header as Record<string, Object>;
  const keys = Object.keys(bag);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === 'set-cookie') {
      const raw = bag[keys[i]];
      if (typeof raw === 'string') {
        return [raw];
      }
      if (Array.isArray(raw)) {
        const list: string[] = [];
        for (let j = 0; j < raw.length; j++) {
          if (typeof raw[j] === 'string') {
            list.push(raw[j]);
          }
        }
        return list;
      }
    }
  }
  return [];
}

/** 解析 Set-Cookie，提取 ecohub_auth_token 与 ecohub_browser_device。 */
export function parseSetCookieHeaders(rawHeaders: string[]): ParsedAuthCookies {
  let authToken = '';
  let deviceCookie = '';
  let authTokenCleared = false;

  for (let i = 0; i < rawHeaders.length; i++) {
    const header = rawHeaders[i];
    if (!header || header.trim().length === 0) {
      continue;
    }
    const entries = splitSetCookieHeader(header);
    for (let j = 0; j < entries.length; j++) {
      const parts = entries[j].split(';');
      if (parts.length === 0) {
        continue;
      }
      const kv = parts[0].trim();
      const eq = kv.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = kv.substring(0, eq).trim();
      const value = kv.substring(eq + 1).trim();
      let cleared = value.length === 0;
      if (!cleared) {
        for (let k = 1; k < parts.length; k++) {
          const attr = parts[k].trim().toLowerCase();
          if (attr === 'max-age=0' || attr.indexOf('max-age=-') === 0) {
            cleared = true;
            break;
          }
        }
      }
      if (name === AUTH_COOKIE_NAME) {
        if (cleared) {
          authToken = '';
          authTokenCleared = true;
        } else {
          authToken = value;
          authTokenCleared = false;
        }
      } else if (name === DEVICE_COOKIE_NAME && !cleared) {
        deviceCookie = value;
      }
    }
  }

  return { authToken, deviceCookie, authTokenCleared };
}

/** 组装发送给服务端的 Cookie 请求头。 */
export function buildAuthCookieHeader(authToken: string = '', deviceCookie: string = ''): string {
  const parts: string[] = [];
  const token = authToken.trim();
  const device = deviceCookie.trim();
  if (token.length > 0) {
    parts.push(`${AUTH_COOKIE_NAME}=${token}`);
  }
  if (device.length > 0) {
    parts.push(`${DEVICE_COOKIE_NAME}=${device}`);
  }
  return parts.join('; ');
}

/** 构造登录上报设备信息。 */
export function buildClientDevicePayload(isTablet: boolean = false): ClientDevicePayload {
  let model = '';
  try {
    model = (deviceInfo.marketName || deviceInfo.productModel || '').trim();
  } catch (_err) {
    model = '';
  }
  if (model.length > 48) {
    model = model.substring(0, 48);
  }
  return {
    type: isTablet ? 'tablet' : 'phone',
    platform: 'HarmonyOS',
    model
  };
}
