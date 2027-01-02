import { PlaySource } from '../types/FilmModels';
import {
  ProbeCancelToken,
  ProbeTarget,
  SourceProbeResult,
  pickBestProbeResult,
  probePlaySources
} from './PlaySourceProbe';

export interface PreferSnapshot {
  isProbing: boolean;
  probeBySourceId: Record<string, SourceProbeResult>;
  probingSourceIds: string[];
  preferredSourceId: string;
  statusText: string;
}

export interface PreferStartOptions {
  sources: PlaySource[];
  episodeIndex: number;
  prioritySourceId?: string;
  onUpdate: (snapshot: PreferSnapshot) => void;
}

/**
 * 播放页多线路静默测速控制器（自动后台测速，不自动切源，不因切源中断，支持切源单独重测）
 */
export class PlaySourcePreferRunner {
  private isProbing: boolean = false;
  private filmEpoch: number = 0;
  private totalTargets: number = 0;
  private doneTargets: number = 0;
  private cancelToken: ProbeCancelToken | null = null;
  private probeBySourceId: Record<string, SourceProbeResult> = {};
  private probingSourceIds: string[] = [];
  private singleProbingIds: string[] = [];
  private preferredSourceId: string = '';
  private statusText: string = '';

  private snapshot(): PreferSnapshot {
    const mapCopy: Record<string, SourceProbeResult> = {};
    const keys = Object.keys(this.probeBySourceId);
    for (let i = 0; i < keys.length; i++) {
      mapCopy[keys[i]] = this.probeBySourceId[keys[i]];
    }
    return {
      isProbing: this.isProbing,
      probeBySourceId: mapCopy,
      probingSourceIds: this.probingSourceIds.slice(),
      preferredSourceId: this.preferredSourceId,
      statusText: this.statusText
    };
  }

  private ensureToken(): ProbeCancelToken {
    if (this.cancelToken && !this.cancelToken.isCancelled()) {
      return this.cancelToken;
    }
    const token = new ProbeCancelToken();
    this.cancelToken = token;
    return token;
  }

  private collectTargets(sources: PlaySource[], episodeIndex: number, prioritySourceId?: string): ProbeTarget[] {
    const targets: ProbeTarget[] = [];
    for (let i = 0; i < sources.length; i++) {
      const source = sources[i];
      if (episodeIndex < 0 || episodeIndex >= source.linkList.length) {
        continue;
      }
      const link = (source.linkList[episodeIndex].link || '').trim();
      if (!link) {
        continue;
      }
      targets.push({ sourceId: source.id, url: link });
    }
    const priorityId = (prioritySourceId || '').trim();
    if (priorityId) {
      let priorityIdx = -1;
      for (let i = 0; i < targets.length; i++) {
        if (targets[i].sourceId === priorityId) {
          priorityIdx = i;
          break;
        }
      }
      // 将当前正在播放的源提前到测速队列首位，其余保持原顺序
      if (priorityIdx > 0) {
        const current = targets.splice(priorityIdx, 1)[0];
        targets.unshift(current);
      }
    }
    return targets;
  }

  private refreshSummary(sources: PlaySource[]): void {
    const values: SourceProbeResult[] = [];
    const keys = Object.keys(this.probeBySourceId);
    for (let i = 0; i < keys.length; i++) {
      values.push(this.probeBySourceId[keys[i]]);
    }
    const best = pickBestProbeResult(values);
    this.preferredSourceId = best ? best.sourceId : '';
    if (this.isProbing) {
      return;
    }
    if (!best) {
      this.statusText = '暂无可用线路测速结果';
      return;
    }
    let bestName = best.sourceId;
    for (let i = 0; i < sources.length; i++) {
      if (sources[i].id === best.sourceId) {
        bestName = sources[i].name;
        break;
      }
    }
    this.statusText = `最快 · ${bestName}`;
  }

  private removeProbingId(sourceId: string): void {
    this.probingSourceIds = this.probingSourceIds.filter((id: string) => id !== sourceId);
  }

  private removeSingleId(sourceId: string): void {
    this.singleProbingIds = this.singleProbingIds.filter((id: string) => id !== sourceId);
  }

  async startProbe(options: PreferStartOptions): Promise<void> {
    if (this.isProbing) {
      return;
    }
    const targets = this.collectTargets(options.sources, options.episodeIndex, options.prioritySourceId);
    const initialMap: Record<string, SourceProbeResult> = {};
    const targetIds: string[] = [];
    for (let i = 0; i < targets.length; i++) {
      targetIds.push(targets[i].sourceId);
    }
    // 缺少当前集数或链接为空的线路直接标记 skipped，避免一直停留在「待测速」
    for (let i = 0; i < options.sources.length; i++) {
      const src = options.sources[i];
      if (targetIds.indexOf(src.id) < 0) {
        initialMap[src.id] = {
          sourceId: src.id,
          status: 'skipped',
          pingMs: 0,
          speedKBps: 0,
          score: -1
        };
      }
    }
    if (targets.length === 0) {
      this.probeBySourceId = initialMap;
      this.probingSourceIds = [];
      this.preferredSourceId = '';
      this.statusText = '暂无可用线路测速结果';
      options.onUpdate(this.snapshot());
      return;
    }
    if (options.sources.length <= 1) {
      this.probeBySourceId = {};
      this.probingSourceIds = [];
      this.singleProbingIds = [];
      this.preferredSourceId = '';
      this.statusText = '';
      options.onUpdate(this.snapshot());
      return;
    }
    const token = this.ensureToken();
    const epoch = this.filmEpoch;

    this.isProbing = true;
    this.totalTargets = targets.length;
    this.doneTargets = 0;
    this.probeBySourceId = initialMap;
    this.probingSourceIds = this.singleProbingIds.slice();
    this.preferredSourceId = '';
    this.statusText = `测速中 0/${this.totalTargets}`;
    options.onUpdate(this.snapshot());

    try {
      await probePlaySources(targets, {
        cancelToken: token,
        onStart: (sourceId: string) => {
          if (epoch !== this.filmEpoch || token.isCancelled()) {
            return;
          }
          if (this.probingSourceIds.indexOf(sourceId) < 0) {
            this.probingSourceIds = this.probingSourceIds.concat([sourceId]);
            options.onUpdate(this.snapshot());
          }
        },
        onResult: (result: SourceProbeResult) => {
          if (epoch !== this.filmEpoch || token.isCancelled()) {
            return;
          }
          this.doneTargets += 1;
          this.removeProbingId(result.sourceId);
          this.probeBySourceId[result.sourceId] = result;
          this.statusText = `测速中 ${this.doneTargets}/${this.totalTargets}`;
          options.onUpdate(this.snapshot());
        }
      });

      if (epoch !== this.filmEpoch || token.isCancelled()) {
        return;
      }
      // 兜底补齐未回填结果的线路，防止任何异常路径留下永久「待测速」
      for (let i = 0; i < targets.length; i++) {
        const tid = targets[i].sourceId;
        if (!this.probeBySourceId[tid]) {
          this.probeBySourceId[tid] = {
            sourceId: tid,
            status: 'unreachable',
            pingMs: 0,
            speedKBps: 0,
            score: -1
          };
        }
      }
      this.isProbing = false;
      this.probingSourceIds = this.singleProbingIds.slice();
      this.refreshSummary(options.sources);
      options.onUpdate(this.snapshot());
    } finally {
      if (epoch === this.filmEpoch) {
        this.isProbing = false;
        this.probingSourceIds = this.singleProbingIds.slice();
        options.onUpdate(this.snapshot());
      }
    }
  }

  /** 切换源时单独重新测试指定源，不中断正在进行的批量测速 */
  async probeSingle(
    sources: PlaySource[],
    sourceId: string,
    episodeIndex: number,
    onUpdate: (snapshot: PreferSnapshot) => void
  ): Promise<void> {
    if (sources.length <= 1) {
      return;
    }
    const cleanId = (sourceId || '').trim();
    if (!cleanId || this.probingSourceIds.indexOf(cleanId) >= 0 || this.singleProbingIds.indexOf(cleanId) >= 0) {
      return;
    }
    let targetSource: PlaySource | null = null;
    for (let i = 0; i < sources.length; i++) {
      if (sources[i].id === cleanId) {
        targetSource = sources[i];
        break;
      }
    }
    if (!targetSource || episodeIndex < 0 || episodeIndex >= targetSource.linkList.length) {
      return;
    }
    const link = (targetSource.linkList[episodeIndex].link || '').trim();
    if (!link) {
      return;
    }

    const token = this.ensureToken();
    const epoch = this.filmEpoch;
    this.singleProbingIds.push(cleanId);
    this.probingSourceIds = this.probingSourceIds.concat([cleanId]);
    onUpdate(this.snapshot());

    try {
      const results = await probePlaySources([{ sourceId: cleanId, url: link }], {
        cancelToken: token
      });
      if (epoch !== this.filmEpoch || token.isCancelled() || results.length === 0) {
        return;
      }
      this.probeBySourceId[cleanId] = results[0];
      this.removeSingleId(cleanId);
      this.removeProbingId(cleanId);
      this.refreshSummary(sources);
      onUpdate(this.snapshot());
    } finally {
      this.removeSingleId(cleanId);
      if (epoch === this.filmEpoch) {
        this.removeProbingId(cleanId);
        onUpdate(this.snapshot());
      }
    }
  }

  /** 切换影片或退出页面时取消旧测速 */
  resetForFilm(onUpdate?: (snapshot: PreferSnapshot) => void): void {
    this.filmEpoch += 1;
    if (this.cancelToken) {
      this.cancelToken.cancel();
      this.cancelToken = null;
    }
    this.isProbing = false;
    this.probeBySourceId = {};
    this.probingSourceIds = [];
    this.singleProbingIds = [];
    this.preferredSourceId = '';
    this.statusText = '';
    if (onUpdate) {
      onUpdate(this.snapshot());
    }
  }
}
