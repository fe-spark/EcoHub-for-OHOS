import { common, errorManager } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { http } from '@kit.NetworkKit';
import { TelemetryPublicConfig } from '../types/FilmModels';
import { AppVersionUtil } from '../common/utils/AppVersionUtil';

interface ParsedSentryDsn {
  storeUrl: string;
  publicKey: string;
  host: string;
}

interface SentrySdkMeta {
  name: string;
  version: string;
}

interface SentryPayload {
  event_id: string;
  timestamp: string;
  platform: string;
  level: string;
  environment: string;
  message: string;
  tags: Record<string, string>;
  extra: Record<string, string>;
  sdk: SentrySdkMeta;
}

const PREF_NAME = 'ecohub_telemetry_cache';
const KEY_CONFIG = 'telemetry_config_v1';
const SDK_NAME = 'ecohub.ohos.telemetry';
const SDK_VERSION = '1.0.0';
const MAX_EVENTS_PER_SESSION = 20;
const DEDUP_WINDOW_MS = 3000;

export class TelemetryReporter {
  private static instance: TelemetryReporter;
  private pref: preferences.Preferences | null = null;
  private config: TelemetryPublicConfig = {
    analyticsEnabled: true,
    sentry: {
      enabled: false,
      dsn: '',
      environment: 'production',
      tracesSampleRate: 0.1
    }
  };
  private parsedDsn: ParsedSentryDsn | null = null;
  private observerId: number = -1;
  private sentCount: number = 0;
  private recentFingerprints: Map<string, number> = new Map();

  private constructor() {}

  public static getInstance(): TelemetryReporter {
    if (!TelemetryReporter.instance) {
      TelemetryReporter.instance = new TelemetryReporter();
    }
    return TelemetryReporter.instance;
  }

  public isAnalyticsEnabled(): boolean {
    return this.config.analyticsEnabled !== false;
  }

  public static parseSentryDsn(raw: string): ParsedSentryDsn | null {
    const trimmed = raw.trim();
    if (!trimmed) {
      return null;
    }
    const schemeIdx = trimmed.indexOf('://');
    if (schemeIdx <= 0) {
      return null;
    }
    const scheme = trimmed.slice(0, schemeIdx).toLowerCase();
    if (scheme !== 'http' && scheme !== 'https') {
      return null;
    }
    const rest = trimmed.slice(schemeIdx + 3);
    const atIdx = rest.indexOf('@');
    if (atIdx <= 0) {
      return null;
    }
    const publicKey = rest.slice(0, atIdx).split(':')[0].trim();
    const afterAt = rest.slice(atIdx + 1);
    const slashIdx = afterAt.indexOf('/');
    if (!publicKey || slashIdx <= 0) {
      return null;
    }
    const hostPort = afterAt.slice(0, slashIdx).trim();
    const host = hostPort.split(':')[0];
    const pathParts = afterAt
      .slice(slashIdx + 1)
      .split('/')
      .filter((s: string) => s.length > 0);
    if (!hostPort || pathParts.length === 0) {
      return null;
    }
    const projectId = pathParts[pathParts.length - 1];
    const prefix = pathParts.length > 1 ? `/${pathParts.slice(0, pathParts.length - 1).join('/')}` : '';
    return {
      storeUrl: `${scheme}://${hostPort}${prefix}/api/${projectId}/store/`,
      publicKey: publicKey,
      host: host
    };
  }

  public async init(context: common.UIAbilityContext): Promise<void> {
    try {
      this.pref = await preferences.getPreferences(context, PREF_NAME);
      const raw = (await this.pref.get(KEY_CONFIG, '')) as string;
      if (raw && raw.trim().length > 0) {
        const parsed = JSON.parse(raw) as TelemetryPublicConfig;
        if (parsed && parsed.sentry) {
          this.applyConfig(parsed);
        }
      }
    } catch (_err) {
    }
    this.installErrorObserver();
  }

  public destroy(): void {
    if (this.observerId !== -1) {
      try {
        errorManager.off('error', this.observerId);
      } catch (_err) {
      }
      this.observerId = -1;
    }
  }

  public syncConfig(cfg?: TelemetryPublicConfig): void {
    if (!cfg) {
      return;
    }
    this.applyConfig(cfg);
    if (this.pref) {
      this.pref.put(KEY_CONFIG, JSON.stringify(cfg))
        .then(() => this.pref?.flush())
        .catch(() => {});
    }
  }

  private applyConfig(cfg: TelemetryPublicConfig): void {
    this.config = cfg;
    this.parsedDsn = cfg.sentry && cfg.sentry.enabled
      ? TelemetryReporter.parseSentryDsn(cfg.sentry.dsn)
      : null;
  }

  private installErrorObserver(): void {
    if (this.observerId !== -1) {
      return;
    }
    try {
      const observer: errorManager.ErrorObserver = {
        onUnhandledException: (errMsg: string) => {
          this.captureError(errMsg, '', 'ohos.unhandled');
        },
        onException: (errObject: Error) => {
          this.captureError(errObject.message || 'OHOS exception', errObject.stack || '', 'ohos.exception');
        }
      };
      this.observerId = errorManager.on('error', observer);
    } catch (_err) {
    }
  }

  public captureError(
    message: string,
    stack: string = '',
    category: string = 'ohos.error',
    extraTags?: Record<string, string>
  ): void {
    const dsn = this.parsedDsn;
    if (!this.config.sentry || !this.config.sentry.enabled || !dsn) {
      return;
    }
    if (this.sentCount >= MAX_EVENTS_PER_SESSION) {
      return;
    }
    const cleanMsg = (message || '').trim();
    if (!cleanMsg) {
      return;
    }
    const urlTag = extraTags ? (extraTags['url'] || '') : '';
    if (urlTag && urlTag.indexOf(dsn.host) >= 0) {
      return;
    }

    const statusTag = extraTags ? (extraTags['http.status'] || '') : '';
    const fp = `${category}:${cleanMsg}:${statusTag}`;
    const now = Date.now();
    const prev = this.recentFingerprints.get(fp);
    if (prev !== undefined && now - prev < DEDUP_WINDOW_MS) {
      return;
    }
    this.recentFingerprints.set(fp, now);
    if (this.recentFingerprints.size > 64) {
      this.recentFingerprints.clear();
    }

    this.sentCount++;
    this.dispatch(dsn, cleanMsg, stack, category, extraTags).catch(() => {});
  }

  private async dispatch(
    dsn: ParsedSentryDsn,
    message: string,
    stack: string,
    category: string,
    extraTags?: Record<string, string>
  ): Promise<void> {
    let version = '';
    try {
      version = await AppVersionUtil.getVersionName();
    } catch (_err) {
    }

    const tags: Record<string, string> = {
      'platform': 'harmony',
      'category': category
    };
    if (version) {
      tags['app.version'] = version;
    }
    if (extraTags) {
      const keys = Object.keys(extraTags);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        tags[k] = extraTags[k];
      }
    }

    const extra: Record<string, string> = {};
    if (stack) {
      extra['stack'] = stack;
    }

    const payload: SentryPayload = {
      event_id: TelemetryReporter.hexEventId(),
      timestamp: new Date().toISOString(),
      platform: 'javascript',
      level: 'error',
      environment: this.config.sentry.environment || 'production',
      message: message,
      tags: tags,
      extra: extra,
      sdk: {
        name: SDK_NAME,
        version: SDK_VERSION
      }
    };

    const req = http.createHttp();
    try {
      await req.request(dsn.storeUrl, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'X-Sentry-Auth': `Sentry sentry_version=7, sentry_client=${SDK_NAME}/${SDK_VERSION}, sentry_key=${dsn.publicKey}`
        },
        extraData: JSON.stringify(payload),
        connectTimeout: 6000,
        readTimeout: 6000
      });
    } catch (_err) {
    } finally {
      try {
        req.destroy();
      } catch (_err) {
      }
    }
  }

  private static hexEventId(): string {
    const chars = '0123456789abcdef';
    let out = '';
    for (let i = 0; i < 32; i++) {
      out += chars.charAt(Math.floor(Math.random() * 16));
    }
    return out;
  }
}
