import { LiveStreamItem } from '../types/LiveModels';
import {
  ProbeCancelToken,
  ProbeTarget,
  SourceProbeResult,
  formatProbeLabel,
  pickBestProbeResult,
  probePlaySources
} from './PlaySourceProbe';

export interface LiveProbeSnapshot {
  isProbing: boolean;
  probingIndexes: number[];
  probeByIndex: Map<number, SourceProbeResult>;
  bestIndex: number;
}

/** 直播多线路并发测速与自动优选运行器 */
export class LiveProbeRunner {
  private static readonly TIMEOUT_MS = 3200;
  private static readonly CONCURRENCY = 6;

  private runId: number = 0;
  private cancelToken: ProbeCancelToken | null = null;
  private isProbing: boolean = false;
  private probingIndexes: number[] = [];
  private probeByIndex: Map<number, SourceProbeResult> = new Map<number, SourceProbeResult>();
  private bestIndex: number = -1;
  private manualLock: boolean = false;
  private playing: boolean = false;

  public snapshot(): LiveProbeSnapshot {
    return {
      isProbing: this.isProbing,
      probingIndexes: this.probingIndexes.slice(),
      probeByIndex: new Map<number, SourceProbeResult>(this.probeByIndex),
      bestIndex: this.bestIndex
    };
  }

  public markManualLock(): void {
    this.manualLock = true;
  }

  public markPlaying(): void {
    this.playing = true;
  }

  public abort(): void {
    this.runId += 1;
    if (this.cancelToken) {
      this.cancelToken.cancel();
      this.cancelToken = null;
    }
    this.isProbing = false;
    this.probingIndexes = [];
  }

  public resetForChannel(): void {
    this.abort();
    this.probeByIndex = new Map<number, SourceProbeResult>();
    this.bestIndex = -1;
    this.manualLock = false;
    this.playing = false;
  }

  public async run(
    streams: LiveStreamItem[],
    getCurrentIndex: () => number,
    forceAutoSelect: boolean,
    onChange: (snap: LiveProbeSnapshot) => void,
    onSelectBest: (nextIndex: number, label: string) => void
  ): Promise<void> {
    if (streams.length === 0) {
      return;
    }
    this.abort();
    const token = new ProbeCancelToken();
    this.cancelToken = token;
    const myRunId = this.runId;

    this.isProbing = true;
    this.probingIndexes = [];
    this.probeByIndex = new Map<number, SourceProbeResult>();
    this.bestIndex = -1;
    onChange(this.snapshot());

    const targets: ProbeTarget[] = [];
    for (let i = 0; i < streams.length; i++) {
      targets.push({ sourceId: `${i}`, url: streams[i].url });
    }

    try {
      const results = await probePlaySources(targets, {
        timeoutMs: LiveProbeRunner.TIMEOUT_MS,
        concurrency: LiveProbeRunner.CONCURRENCY,
        cancelToken: token,
        onStart: (sourceId: string) => {
          if (myRunId !== this.runId) return;
          const idx = Number(sourceId);
          if (!Number.isFinite(idx)) return;
          if (this.probingIndexes.indexOf(idx) === -1) {
            this.probingIndexes = [...this.probingIndexes, idx];
            onChange(this.snapshot());
          }
        },
        onResult: (res: SourceProbeResult) => {
          if (myRunId !== this.runId) return;
          const idx = Number(res.sourceId);
          if (!Number.isFinite(idx)) return;
          this.probingIndexes = this.probingIndexes.filter((v: number) => v !== idx);
          this.probeByIndex.set(idx, res);
          onChange(this.snapshot());
        }
      });
      if (myRunId !== this.runId || token.isCancelled()) {
        return;
      }
      const best = pickBestProbeResult(results);
      if (!best) {
        this.bestIndex = -1;
        return;
      }
      const nextBest = Number(best.sourceId);
      if (!Number.isFinite(nextBest)) {
        return;
      }
      this.bestIndex = nextBest;
      const activeIdx = getCurrentIndex();
      const shouldAuto = forceAutoSelect || !this.manualLock;
      if (!shouldAuto || nextBest === activeIdx) {
        return;
      }
      const curRes = activeIdx >= 0 && activeIdx < results.length ? results[activeIdx] : undefined;
      const curOk = curRes !== undefined && curRes.status === 'ok';
      if (!this.playing || !curOk || best.score > (curRes ? curRes.score : -1)) {
        onSelectBest(nextBest, formatProbeLabel(best));
      }
    } catch (_e) {
      // 测速中止或异常静默收尾
    } finally {
      if (myRunId === this.runId) {
        this.isProbing = false;
        this.probingIndexes = [];
        onChange(this.snapshot());
      }
    }
  }
}
