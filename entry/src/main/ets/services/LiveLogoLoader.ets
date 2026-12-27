import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { ServerConfigManager } from './ServerConfigManager';

interface LogoCacheEntry {
  pixelMap: image.PixelMap;
  refs: number;
  evicted: boolean;
}

interface LogoQueueTask {
  url: string;
  cacheKey: string;
  headers: Record<string, string>;
  epoch: number;
  waiters: Map<number, (pm: image.PixelMap | null) => void>;
  started: boolean;
}

/** 带同源 Cookie 鉴权、解码限尺、引用计数释放、可取消队列与哈希缓存键的台标加载器 */
export class LiveLogoLoader {
  private static readonly MAX_CACHE_ENTRIES = 160;
  private static readonly MAX_CONCURRENCY = 6;
  private static readonly TIMEOUT_MS = 8000;
  private static readonly DECODE_SIZE = 96;

  private static cache: Map<string, LogoCacheEntry> = new Map<string, LogoCacheEntry>();
  private static retired: Map<image.PixelMap, LogoCacheEntry> = new Map<image.PixelMap, LogoCacheEntry>();
  private static inflight: Map<string, LogoQueueTask> = new Map<string, LogoQueueTask>();
  private static queue: LogoQueueTask[] = [];
  private static activeCount: number = 0;
  private static epoch: number = 0;

  /** 将相对台标路径补全为完整 URL */
  public static resolve(rawUrl: string): string {
    return ServerConfigManager.getInstance().resolveMediaUrl(rawUrl.trim());
  }

  public static needsAuthFetch(resolvedUrl: string): boolean {
    if (!resolvedUrl) return false;
    const headers = ServerConfigManager.getInstance().authHeadersForUrl(resolvedUrl);
    return typeof headers['Cookie'] === 'string' && headers['Cookie'].length > 0;
  }

  private static hashString(raw: string): string {
    let h = 2166136261;
    for (let i = 0; i < raw.length; i++) {
      h ^= raw.charCodeAt(i);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return h.toString(16);
  }

  /** 缓存键仅保留 Cookie 摘要哈希，避免明文凭据常驻内存 */
  public static cacheKeyOf(resolvedUrl: string): string {
    const headers = ServerConfigManager.getInstance().authHeadersForUrl(resolvedUrl);
    const cookie = headers['Cookie'] || '';
    const scope = cookie ? LiveLogoLoader.hashString(cookie) : 'pub';
    return `${resolvedUrl}|${scope}`;
  }

  public static retainCached(cacheKey: string): image.PixelMap | null {
    const entry = LiveLogoLoader.cache.get(cacheKey);
    if (!entry || entry.evicted) return null;
    entry.refs += 1;
    LiveLogoLoader.cache.delete(cacheKey);
    LiveLogoLoader.cache.set(cacheKey, entry);
    return entry.pixelMap;
  }

  public static release(cacheKey: string, pm: image.PixelMap | null): void {
    const entry = LiveLogoLoader.cache.get(cacheKey);
    if (entry && (!pm || entry.pixelMap === pm)) {
      entry.refs = Math.max(0, entry.refs - 1);
      if (entry.evicted && entry.refs === 0) {
        LiveLogoLoader.cache.delete(cacheKey);
        LiveLogoLoader.safeReleasePixelMap(entry.pixelMap);
      }
      return;
    }
    if (pm) {
      const retiredEntry = LiveLogoLoader.retired.get(pm);
      if (retiredEntry) {
        retiredEntry.refs = Math.max(0, retiredEntry.refs - 1);
        if (retiredEntry.refs === 0) {
          LiveLogoLoader.retired.delete(pm);
          LiveLogoLoader.safeReleasePixelMap(retiredEntry.pixelMap);
        }
      }
    }
  }

  public static load(resolvedUrl: string, token: number): Promise<image.PixelMap | null> {
    const cacheKey = LiveLogoLoader.cacheKeyOf(resolvedUrl);
    const cached = LiveLogoLoader.retainCached(cacheKey);
    if (cached) {
      return Promise.resolve(cached);
    }
    return new Promise<image.PixelMap | null>((resolve: (pm: image.PixelMap | null) => void) => {
      const existingTask = LiveLogoLoader.inflight.get(cacheKey);
      if (existingTask) {
        existingTask.waiters.set(token, resolve);
        return;
      }

      const headers = ServerConfigManager.getInstance().authHeadersForUrl(resolvedUrl);
      const epoch = LiveLogoLoader.epoch;
      const waiters = new Map<number, (pm: image.PixelMap | null) => void>();
      waiters.set(token, resolve);
      const task: LogoQueueTask = {
        url: resolvedUrl,
        cacheKey,
        headers,
        epoch,
        waiters,
        started: false
      };
      LiveLogoLoader.inflight.set(cacheKey, task);
      LiveLogoLoader.queue.push(task);
      LiveLogoLoader.pumpQueue();
    });
  }

  /** 组件离屏时取消订阅并立即以 null 结束该订阅者，避免与在屏订阅者发生引用计数双重扣减 */
  public static cancel(cacheKey: string, token: number): void {
    const task = LiveLogoLoader.inflight.get(cacheKey);
    if (!task) return;
    const waiter = task.waiters.get(token);
    if (!waiter) return;
    task.waiters.delete(token);
    waiter(null);
    if (task.waiters.size === 0 && !task.started) {
      LiveLogoLoader.inflight.delete(cacheKey);
      const idx = LiveLogoLoader.queue.indexOf(task);
      if (idx >= 0) {
        LiveLogoLoader.queue.splice(idx, 1);
      }
    }
  }

  /** 切换站点或重连时清空队列、通知全部在飞订阅者并清理台标缓存 */
  public static clear(): void {
    LiveLogoLoader.epoch += 1;
    LiveLogoLoader.queue.splice(0, LiveLogoLoader.queue.length);
    LiveLogoLoader.inflight.forEach((task: LogoQueueTask) => {
      task.waiters.forEach((resolveFn: (pm: image.PixelMap | null) => void) => resolveFn(null));
      task.waiters.clear();
    });
    LiveLogoLoader.inflight.clear();
    LiveLogoLoader.cache.forEach((entry: LogoCacheEntry) => {
      entry.evicted = true;
      if (entry.refs === 0) {
        LiveLogoLoader.safeReleasePixelMap(entry.pixelMap);
      } else {
        LiveLogoLoader.retired.set(entry.pixelMap, entry);
      }
    });
    LiveLogoLoader.cache.clear();
  }

  private static evictIfNeeded(): void {
    while (LiveLogoLoader.cache.size >= LiveLogoLoader.MAX_CACHE_ENTRIES) {
      let victimKey: string | null = null;
      const iter = LiveLogoLoader.cache.entries();
      let step = iter.next();
      while (!step.done) {
        const key = step.value[0];
        const entry = step.value[1];
        if (entry.refs === 0) {
          victimKey = key;
          break;
        }
        step = iter.next();
      }
      if (!victimKey) {
        break;
      }
      const victim = LiveLogoLoader.cache.get(victimKey);
      LiveLogoLoader.cache.delete(victimKey);
      if (victim) {
        victim.evicted = true;
        LiveLogoLoader.safeReleasePixelMap(victim.pixelMap);
      }
    }
  }

  private static safeReleasePixelMap(pm: image.PixelMap): void {
    try {
      pm.release();
    } catch (_e) {}
  }

  private static pumpQueue(): void {
    while (LiveLogoLoader.activeCount < LiveLogoLoader.MAX_CONCURRENCY && LiveLogoLoader.queue.length > 0) {
      const next = LiveLogoLoader.queue.shift();
      if (!next) return;
      if (next.epoch !== LiveLogoLoader.epoch || next.waiters.size === 0) {
        if (next.epoch === LiveLogoLoader.epoch) {
          LiveLogoLoader.inflight.delete(next.cacheKey);
        }
        next.waiters.forEach((resolveFn: (pm: image.PixelMap | null) => void) => resolveFn(null));
        next.waiters.clear();
        continue;
      }
      next.started = true;
      LiveLogoLoader.activeCount += 1;
      LiveLogoLoader.fetchPixelMap(next.url, next.headers).then((pm: image.PixelMap | null) => {
        if (next.epoch !== LiveLogoLoader.epoch) {
          if (pm) LiveLogoLoader.safeReleasePixelMap(pm);
          next.waiters.forEach((resolveFn: (pm: image.PixelMap | null) => void) => resolveFn(null));
          next.waiters.clear();
          return;
        }
        LiveLogoLoader.inflight.delete(next.cacheKey);
        const pendingResolvers: Array<(res: image.PixelMap | null) => void> = [];
        next.waiters.forEach((resolveFn: (res: image.PixelMap | null) => void) => pendingResolvers.push(resolveFn));
        next.waiters.clear();
        if (pm) {
          if (pendingResolvers.length === 0) {
            LiveLogoLoader.safeReleasePixelMap(pm);
            return;
          }
          const prev = LiveLogoLoader.cache.get(next.cacheKey);
          if (prev && prev.pixelMap !== pm) {
            prev.evicted = true;
            if (prev.refs === 0) {
              LiveLogoLoader.safeReleasePixelMap(prev.pixelMap);
            } else {
              LiveLogoLoader.retired.set(prev.pixelMap, prev);
            }
          } else if (!prev) {
            LiveLogoLoader.evictIfNeeded();
          }
          const entry: LogoCacheEntry = { pixelMap: pm, refs: pendingResolvers.length, evicted: false };
          LiveLogoLoader.cache.set(next.cacheKey, entry);
          for (let i = 0; i < pendingResolvers.length; i++) {
            pendingResolvers[i](pm);
          }
          return;
        }
        for (let i = 0; i < pendingResolvers.length; i++) {
          pendingResolvers[i](null);
        }
      }).finally(() => {
        LiveLogoLoader.activeCount = Math.max(0, LiveLogoLoader.activeCount - 1);
        LiveLogoLoader.pumpQueue();
      });
    }
  }

  private static async fetchPixelMap(
    url: string,
    headers: Record<string, string>
  ): Promise<image.PixelMap | null> {
    const req = http.createHttp();
    let imgSource: image.ImageSource | null = null;
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: LiveLogoLoader.TIMEOUT_MS,
        readTimeout: LiveLogoLoader.TIMEOUT_MS,
        header: headers
      });
      if (resp.responseCode !== 200 || !(resp.result instanceof ArrayBuffer)) {
        return null;
      }
      const buf = resp.result as ArrayBuffer;
      if (buf.byteLength === 0) {
        return null;
      }
      imgSource = image.createImageSource(buf);
      const opts: image.DecodingOptions = {
        desiredSize: { width: LiveLogoLoader.DECODE_SIZE, height: LiveLogoLoader.DECODE_SIZE }
      };
      return await imgSource.createPixelMap(opts);
    } catch (_e) {
      return null;
    } finally {
      if (imgSource) {
        try {
          await imgSource.release();
        } catch (_e) {}
      }
      try {
        req.destroy();
      } catch (_e) {}
    }
  }
}
