import { UIContext } from '@kit.ArkUI';
import { ServerConfigManager } from './ServerConfigManager';

export interface ServerConfigRouteParams {
  mode: string;
}

export interface LoginRouteParams {
  required: string;
  hint: string;
}

export class SourceGuard {
  private static intercepting: boolean = false;
  private static skipCount: number = 0;
  private static listeners: Array<() => void> = [];
  public static onContinueDefault: (() => void) | null = null;

  public static beginSkip(): void {
    SourceGuard.skipCount++;
  }

  public static endSkip(): void {
    if (SourceGuard.skipCount > 0) {
      SourceGuard.skipCount--;
    }
  }

  public static isSkipping(): boolean {
    return SourceGuard.skipCount > 0;
  }

  public static onReconnect(listener: () => void): void {
    if (SourceGuard.listeners.indexOf(listener) < 0) {
      SourceGuard.listeners.push(listener);
    }
  }

  public static offReconnect(listener: () => void): void {
    const next: Array<() => void> = [];
    for (let i = 0; i < SourceGuard.listeners.length; i++) {
      if (SourceGuard.listeners[i] !== listener) {
        next.push(SourceGuard.listeners[i]);
      }
    }
    SourceGuard.listeners = next;
  }

  public static intercept(uiContext?: UIContext, onContinue?: () => void, mode: string = 'reconnect'): boolean {
    if (SourceGuard.skipCount > 0 || SourceGuard.intercepting) {
      return false;
    }
    if (!ServerConfigManager.getInstance().getCachedServerUrl()) {
      return false;
    }
    const ctx = uiContext || AppStorage.get<UIContext>('UI_CONTEXT');
    if (!ctx) {
      return false;
    }
    const r = ctx.getRouter();
    if (!r) {
      return false;
    }
    try {
      const state = r.getState();
      if (state && (
        (state.path && (state.path.indexOf('ServerConfigPage') >= 0 || state.path.indexOf('LoginPage') >= 0)) ||
        (state.name && (state.name.indexOf('ServerConfigPage') >= 0 || state.name.indexOf('LoginPage') >= 0))
      )) {
        return false;
      }
      // 处于播放页面时采用确认弹窗，不直接抢占全屏观影画面
      const p = (state && state.path) || '';
      const n = (state && state.name) || '';
      if (p.indexOf('PlayPage') >= 0 || n.indexOf('PlayPage') >= 0) {
        const isLogin = mode === 'login';
        const handleContinue = () => {
          SourceGuard.intercepting = false;
          if (onContinue) {
            onContinue();
          } else if (SourceGuard.onContinueDefault) {
            SourceGuard.onContinueDefault();
          }
        };
        SourceGuard.intercepting = true;
        ctx.showAlertDialog({
          title: isLogin ? '登录已失效' : '软件源失联',
          message: isLogin
            ? '当前账号登录状态已失效，是否前往重新登录？'
            : '检测到当前软件源连接异常，是否前往重新配置？',
          autoCancel: false,
          cancel: handleContinue,
          primaryButton: {
            value: isLogin ? '重新登录' : '更换软件源',
            fontColor: '#FA8C16',
            action: () => {
              SourceGuard.doNavigate(ctx, mode);
            }
          },
          secondaryButton: {
            value: '继续观看',
            action: handleContinue
          }
        });
        return true;
      }
    } catch (_err) {
    }
    SourceGuard.doNavigate(ctx, mode);
    return true;
  }

  private static doNavigate(ctx: UIContext, mode: string = 'reconnect'): void {
    const r = ctx.getRouter();
    if (!r) {
      SourceGuard.intercepting = false;
      return;
    }
    SourceGuard.intercepting = true;
    try {
      const targetUrl = mode === 'login' ? 'pages/LoginPage' : 'pages/ServerConfigPage';
      if (mode === 'login') {
        const loginParams: LoginRouteParams = { required: 'true', hint: '登录状态已失效，请重新登录' };
        r.pushUrl({
          url: targetUrl,
          params: loginParams
        }, (err: Error) => {
          if (err) {
            SourceGuard.intercepting = false;
          }
        });
      } else {
        const params: ServerConfigRouteParams = { mode };
        r.pushUrl({
          url: targetUrl,
          params: params
        }, (err: Error) => {
          if (err) {
            SourceGuard.intercepting = false;
          }
        });
      }
    } catch (_err) {
      SourceGuard.intercepting = false;
    }
  }

  private static reconnectSkipTimer: number = -1;

  public static markReconnectedCooldown(durationMs: number = 4000): void {
    SourceGuard.intercepting = false;
    if (SourceGuard.reconnectSkipTimer !== -1) {
      clearTimeout(SourceGuard.reconnectSkipTimer);
      SourceGuard.reconnectSkipTimer = -1;
      SourceGuard.endSkip();
    }
    SourceGuard.beginSkip();
    SourceGuard.reconnectSkipTimer = setTimeout(() => {
      SourceGuard.endSkip();
      SourceGuard.reconnectSkipTimer = -1;
    }, durationMs);
  }

  public static markClosed(): void {
    SourceGuard.intercepting = false;
  }

  public static notifyReconnected(): void {
    SourceGuard.intercepting = false;
    const list = SourceGuard.listeners.slice();
    for (let i = 0; i < list.length; i++) {
      list[i]();
    }
  }
}
