import { LiveApi } from '../api/LiveApi';
import { LiveEpgNow, LiveEpgProgram } from '../types/LiveModels';

const EPG_BATCH_SIZE = 50;
const EPG_REFRESH_MS = 60000;

/** 直播 EPG 当前节目与节目单状态管理（分批缓存 + 定时静默刷新） */
export class LiveEpgStore {
  private nowMap: Map<string, LiveEpgNow> = new Map<string, LiveEpgNow>();
  private requestedKeys: Set<string> = new Set<string>();
  private channelKeys: Set<string> = new Set<string>();
  private nowSeq: number = 0;
  private programSeq: number = 0;
  private timer: number = -1;
  private disposed: boolean = false;
  private onNowChange: (map: Map<string, LiveEpgNow>) => void = () => {};

  start(onNowChange: (map: Map<string, LiveEpgNow>) => void): void {
    this.disposed = false;
    this.onNowChange = onNowChange;
    if (this.timer === -1) {
      this.timer = setInterval(() => {
        if (!this.disposed && this.channelKeys.size > 0) {
          const all: string[] = [];
          this.channelKeys.forEach((k: string) => all.push(k));
          this.loadNowForKeys(all, true);
        }
      }, EPG_REFRESH_MS);
    }
  }

  dispose(): void {
    this.disposed = true;
    this.nowSeq += 1;
    this.programSeq += 1;
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  reset(): void {
    this.nowSeq += 1;
    this.programSeq += 1;
    this.nowMap = new Map<string, LiveEpgNow>();
    this.requestedKeys.clear();
    this.channelKeys.clear();
    this.onNowChange(new Map<string, LiveEpgNow>());
  }

  async loadNowForKeys(keys: string[], force: boolean = false): Promise<void> {
    const uniqueKeys: string[] = [];
    const seen = new Set<string>();
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i].trim();
      if (k && !seen.has(k)) {
        seen.add(k);
        uniqueKeys.push(k);
      }
    }
    for (let i = 0; i < uniqueKeys.length; i++) {
      this.channelKeys.add(uniqueKeys[i]);
    }
    if (uniqueKeys.length === 0) return;
    const target = force
      ? uniqueKeys
      : uniqueKeys.filter((k: string) => !this.requestedKeys.has(k));
    if (target.length === 0) return;
    for (let i = 0; i < target.length; i++) {
      this.requestedKeys.add(target[i]);
    }
    const seq = this.nowSeq;
    for (let i = 0; i < target.length; i += EPG_BATCH_SIZE) {
      if (this.disposed || seq !== this.nowSeq) return;
      const chunk = target.slice(i, i + EPG_BATCH_SIZE);
      try {
        const fetched = await LiveApi.getEpgNow(chunk);
        if (this.disposed || seq !== this.nowSeq) return;
        let changed = false;
        const nextMap = new Map<string, LiveEpgNow>(this.nowMap);
        for (let j = 0; j < chunk.length; j++) {
          const k = chunk[j];
          const val = fetched.get(k);
          if (val) {
            nextMap.set(k, val);
            changed = true;
          } else if (force && nextMap.has(k)) {
            nextMap.delete(k);
            changed = true;
          }
        }
        if (changed) {
          this.nowMap = nextMap;
          this.onNowChange(nextMap);
        }
      } catch (_e) {
        if (!force) {
          for (let j = 0; j < chunk.length; j++) {
            this.requestedKeys.delete(chunk[j]);
          }
        }
      }
    }
  }

  async loadPrograms(
    key: string,
    onDone: (list: LiveEpgProgram[], currentKey: string) => void
  ): Promise<void> {
    const trimmed = key.trim();
    const seq = ++this.programSeq;
    if (!trimmed) {
      onDone([], '');
      return;
    }
    try {
      const list = await LiveApi.getChannelEpg(trimmed);
      if (this.disposed || seq !== this.programSeq) return;
      onDone(list, trimmed);
    } catch (_e) {
      if (this.disposed || seq !== this.programSeq) return;
      onDone([], trimmed);
    }
  }
}
