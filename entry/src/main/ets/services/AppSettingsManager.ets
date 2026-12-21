import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo, storageStatistics } from '@kit.CoreFileKit';

export class AppSettingsManager {
  private static instance: AppSettingsManager;
  private pref: preferences.Preferences | null = null;
  private context: common.UIAbilityContext | null = null;

  public static readonly PREF_NAME: string = 'ecohub_app_settings';
  public static readonly KEY_PIP_AUTO_START: string = 'setting_pip_auto_start';
  public static readonly KEY_AUTO_PLAY_NEXT: string = 'setting_auto_play_next';
  public static readonly KEY_CLIPBOARD_SNIFFER: string = 'setting_clipboard_sniffer';
  public static readonly KEY_AD_FILTER: string = 'setting_ad_filter_enabled';
  public static readonly KEY_SHOW_HOME_LIVE_FAB: string = 'setting_show_home_live_fab';
  public static readonly KEY_DANMAKU_OPACITY: string = 'setting_danmaku_opacity';
  public static readonly KEY_DANMAKU_FONT_SIZE: string = 'setting_danmaku_font_size';
  public static readonly KEY_DANMAKU_SPEED: string = 'setting_danmaku_speed';
  public static readonly KEY_DANMAKU_AREA: string = 'setting_danmaku_area';
  public static readonly KEY_DANMAKU_MODES: string = 'setting_danmaku_modes';

  public static readonly STORAGE_KEY_PIP_AUTO_START: string = 'SETTING_PIP_AUTO_START';
  public static readonly STORAGE_KEY_AUTO_PLAY_NEXT: string = 'SETTING_AUTO_PLAY_NEXT';
  public static readonly STORAGE_KEY_CLIPBOARD_SNIFFER: string = 'SETTING_CLIPBOARD_SNIFFER';
  public static readonly STORAGE_KEY_AD_FILTER: string = 'SETTING_AD_FILTER';
  public static readonly STORAGE_KEY_SHOW_HOME_LIVE_FAB: string = 'SETTING_SHOW_HOME_LIVE_FAB';
  public static readonly STORAGE_KEY_DANMAKU_OPACITY: string = 'SETTING_DANMAKU_OPACITY';
  public static readonly STORAGE_KEY_DANMAKU_FONT_SIZE: string = 'SETTING_DANMAKU_FONT_SIZE';
  public static readonly STORAGE_KEY_DANMAKU_SPEED: string = 'SETTING_DANMAKU_SPEED';
  public static readonly STORAGE_KEY_DANMAKU_AREA: string = 'SETTING_DANMAKU_AREA';
  public static readonly STORAGE_KEY_DANMAKU_MODES: string = 'SETTING_DANMAKU_MODES';

  public static readonly DEFAULT_DANMAKU_OPACITY: number = 0.85;
  public static readonly DEFAULT_DANMAKU_FONT_SIZE: number = 14;
  public static readonly DEFAULT_DANMAKU_SPEED: number = 7.0;
  public static readonly DEFAULT_DANMAKU_AREA: number = 0.55;
  public static readonly DEFAULT_DANMAKU_MODES: number = 7;

  private constructor() {}

  public static getInstance(): AppSettingsManager {
    if (!AppSettingsManager.instance) {
      AppSettingsManager.instance = new AppSettingsManager();
    }
    return AppSettingsManager.instance;
  }

  public async init(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    try {
      this.pref = await preferences.getPreferences(context, AppSettingsManager.PREF_NAME);
      const pipAuto = (await this.pref.get(AppSettingsManager.KEY_PIP_AUTO_START, true)) as boolean;
      const autoPlayNext = (await this.pref.get(AppSettingsManager.KEY_AUTO_PLAY_NEXT, true)) as boolean;
      const clipboardSniffer = (await this.pref.get(AppSettingsManager.KEY_CLIPBOARD_SNIFFER, true)) as boolean;
      const adFilter = (await this.pref.get(AppSettingsManager.KEY_AD_FILTER, false)) as boolean;
      const showHomeLiveFab = (await this.pref.get(AppSettingsManager.KEY_SHOW_HOME_LIVE_FAB, true)) as boolean;
      const dmOpacity = (await this.pref.get(AppSettingsManager.KEY_DANMAKU_OPACITY, AppSettingsManager.DEFAULT_DANMAKU_OPACITY)) as number;
      const dmFontSize = (await this.pref.get(AppSettingsManager.KEY_DANMAKU_FONT_SIZE, AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE)) as number;
      const dmSpeed = (await this.pref.get(AppSettingsManager.KEY_DANMAKU_SPEED, AppSettingsManager.DEFAULT_DANMAKU_SPEED)) as number;
      const dmArea = (await this.pref.get(AppSettingsManager.KEY_DANMAKU_AREA, AppSettingsManager.DEFAULT_DANMAKU_AREA)) as number;
      const dmModes = (await this.pref.get(AppSettingsManager.KEY_DANMAKU_MODES, AppSettingsManager.DEFAULT_DANMAKU_MODES)) as number;

      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_PIP_AUTO_START, pipAuto);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AUTO_PLAY_NEXT, autoPlayNext);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_CLIPBOARD_SNIFFER, clipboardSniffer);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AD_FILTER, adFilter);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_SHOW_HOME_LIVE_FAB, showHomeLiveFab);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_OPACITY, Math.min(1, Math.max(0.2, dmOpacity)));
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_FONT_SIZE, Math.min(20, Math.max(11, Math.round(dmFontSize))));
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_SPEED, dmSpeed > 0 ? dmSpeed : AppSettingsManager.DEFAULT_DANMAKU_SPEED);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_AREA, dmArea > 0 ? dmArea : AppSettingsManager.DEFAULT_DANMAKU_AREA);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_MODES, dmModes);
      console.info(`[AppSettingsManager] init loaded: pipAuto=${pipAuto}, autoNext=${autoPlayNext}, sniffer=${clipboardSniffer}`);
    } catch (err) {
      console.error('[AppSettingsManager] init failed:', JSON.stringify(err));
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_PIP_AUTO_START, true);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AUTO_PLAY_NEXT, true);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_CLIPBOARD_SNIFFER, true);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AD_FILTER, false);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_SHOW_HOME_LIVE_FAB, true);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_OPACITY, AppSettingsManager.DEFAULT_DANMAKU_OPACITY);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_FONT_SIZE, AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_SPEED, AppSettingsManager.DEFAULT_DANMAKU_SPEED);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_AREA, AppSettingsManager.DEFAULT_DANMAKU_AREA);
      AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_DANMAKU_MODES, AppSettingsManager.DEFAULT_DANMAKU_MODES);
    }
  }

  public async setPipAutoStart(enabled: boolean): Promise<void> {
    AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_PIP_AUTO_START, enabled);
    if (this.pref) {
      try {
        await this.pref.put(AppSettingsManager.KEY_PIP_AUTO_START, enabled);
        await this.pref.flush();
      } catch (_e) {}
    }
  }

  public async setAutoPlayNext(enabled: boolean): Promise<void> {
    AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AUTO_PLAY_NEXT, enabled);
    if (this.pref) {
      try {
        await this.pref.put(AppSettingsManager.KEY_AUTO_PLAY_NEXT, enabled);
        await this.pref.flush();
      } catch (_e) {}
    }
  }

  public async setAdFilter(enabled: boolean): Promise<void> {
    AppStorage.setOrCreate(AppSettingsManager.STORAGE_KEY_AD_FILTER, enabled);
    if (this.pref) {
      try {
        await this.pref.put(AppSettingsManager.KEY_AD_FILTER, enabled);
        await this.pref.flush();
      } catch (_e) {}
    }
  }

  public async setClipboardSniffer(enabled: boolean): Promise<void> {
    await this.putSetting(AppSettingsManager.STORAGE_KEY_CLIPBOARD_SNIFFER, AppSettingsManager.KEY_CLIPBOARD_SNIFFER, enabled);
  }

  public async setShowHomeLiveFab(enabled: boolean): Promise<void> {
    await this.putSetting(AppSettingsManager.STORAGE_KEY_SHOW_HOME_LIVE_FAB, AppSettingsManager.KEY_SHOW_HOME_LIVE_FAB, enabled);
  }

  public async setDanmakuOpacity(opacity: number): Promise<void> {
    const val = Math.round(Math.min(1, Math.max(0.2, opacity)) * 100) / 100;
    await this.putSetting(AppSettingsManager.STORAGE_KEY_DANMAKU_OPACITY, AppSettingsManager.KEY_DANMAKU_OPACITY, val);
  }

  public async setDanmakuFontSize(size: number): Promise<void> {
    const val = Math.min(20, Math.max(11, Math.round(size)));
    await this.putSetting(AppSettingsManager.STORAGE_KEY_DANMAKU_FONT_SIZE, AppSettingsManager.KEY_DANMAKU_FONT_SIZE, val);
  }

  public async setDanmakuSpeed(speedSec: number): Promise<void> {
    await this.putSetting(AppSettingsManager.STORAGE_KEY_DANMAKU_SPEED, AppSettingsManager.KEY_DANMAKU_SPEED, speedSec);
  }

  public async setDanmakuArea(areaRatio: number): Promise<void> {
    await this.putSetting(AppSettingsManager.STORAGE_KEY_DANMAKU_AREA, AppSettingsManager.KEY_DANMAKU_AREA, areaRatio);
  }

  public async setDanmakuModes(modesMask: number): Promise<void> {
    await this.putSetting(AppSettingsManager.STORAGE_KEY_DANMAKU_MODES, AppSettingsManager.KEY_DANMAKU_MODES, modesMask);
  }

  public async resetDanmakuConfig(): Promise<void> {
    await this.setDanmakuOpacity(AppSettingsManager.DEFAULT_DANMAKU_OPACITY);
    await this.setDanmakuFontSize(AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE);
    await this.setDanmakuSpeed(AppSettingsManager.DEFAULT_DANMAKU_SPEED);
    await this.setDanmakuArea(AppSettingsManager.DEFAULT_DANMAKU_AREA);
    await this.setDanmakuModes(AppSettingsManager.DEFAULT_DANMAKU_MODES);
  }

  private async putSetting(storageKey: string, prefKey: string, value: preferences.ValueType): Promise<void> {
    AppStorage.setOrCreate(storageKey, value);
    if (this.pref) {
      try {
        await this.pref.put(prefKey, value);
        await this.pref.flush();
      } catch (_e) {}
    }
  }

  private getCacheDirs(context?: common.UIAbilityContext): string[] {
    const ctx = context || this.context;
    const dirs: string[] = [];

    const addIfValid = (dirPath: string | undefined | null) => {
      if (!dirPath || dirs.includes(dirPath)) return;
      try {
        if (fileIo.accessSync(dirPath)) {
          dirs.push(dirPath);
        }
      } catch (_e) {}
    };

    if (ctx) {
      // 1. Ability-level cache/temp
      addIfValid(ctx.cacheDir);
      addIfValid(ctx.tempDir);

      // 2. Base application-level dirs (el2)
      // ctx.cacheDir is typically: "/data/storage/el2/base/haps/entry/cache"
      if (ctx.cacheDir) {
        const hapsIdx = ctx.cacheDir.indexOf('/haps/');
        if (hapsIdx > 0) {
          const el2Base = ctx.cacheDir.substring(0, hapsIdx);
          addIfValid(`${el2Base}/cache`);
          addIfValid(`${el2Base}/temp`);

          // 3. Base application-level dirs (el1)
          if (el2Base.includes('/el2/')) {
            const el1Base = el2Base.replace('/el2/', '/el1/');
            addIfValid(`${el1Base}/cache`);
            addIfValid(`${el1Base}/temp`);
          }
        }
      }
    }

    // 4. Explicit standard sandbox root caches
    addIfValid('/data/storage/el2/base/cache');
    addIfValid('/data/storage/el2/base/temp');
    addIfValid('/data/storage/el1/base/cache');
    addIfValid('/data/storage/el1/base/temp');

    return dirs;
  }

  public async getCacheSize(context?: common.UIAbilityContext): Promise<string> {
    let systemCacheBytes = 0;
    try {
      const stats = await storageStatistics.getCurrentBundleStats();
      if (stats && stats.cacheSize >= 0) {
        systemCacheBytes = stats.cacheSize;
        console.info(`[AppSettingsManager] storageStatistics.cacheSize: ${systemCacheBytes}`);
      }
    } catch (err) {
      console.warn('[AppSettingsManager] getCurrentBundleStats failed:', JSON.stringify(err));
    }

    const dirsToScan = this.getCacheDirs(context);
    let dirBytes = 0;
    for (let i = 0; i < dirsToScan.length; i++) {
      const sz = this.getDirSize(dirsToScan[i]);
      dirBytes += sz;
    }
    console.info(`[AppSettingsManager] dirs size: ${dirBytes}, systemCacheBytes: ${systemCacheBytes}`);

    const totalBytes = Math.max(systemCacheBytes, dirBytes);
    return this.formatBytes(totalBytes);
  }

  private formatBytes(bytes: number): string {
    if (bytes <= 0) {
      return '0.0 MB';
    }
    if (bytes < 1024 * 1024) {
      const kb = bytes / 1024;
      return `${kb.toFixed(1)} KB`;
    }
    const mb = bytes / (1024 * 1024);
    return `${mb.toFixed(1)} MB`;
  }

  private getDirSize(path: string): number {
    let size = 0;
    try {
      if (!fileIo.accessSync(path)) {
        return 0;
      }
      const filenames = fileIo.listFileSync(path);
      for (let i = 0; i < filenames.length; i++) {
        try {
          const fullPath = `${path}/${filenames[i]}`;
          const stat = fileIo.statSync(fullPath);
          if (stat.isDirectory()) {
            size += this.getDirSize(fullPath);
          } else {
            size += stat.size;
          }
        } catch (_fileErr) {}
      }
    } catch (_dirErr) {}
    return size;
  }

  public async clearCache(context?: common.UIAbilityContext): Promise<void> {
    const dirsToClear = this.getCacheDirs(context);
    console.info(`[AppSettingsManager] clearing cache dirs: ${JSON.stringify(dirsToClear)}`);
    for (let i = 0; i < dirsToClear.length; i++) {
      this.deleteDirContents(dirsToClear[i]);
    }
  }

  private deleteDirContents(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        return;
      }
      const filenames = fileIo.listFileSync(path);
      for (let i = 0; i < filenames.length; i++) {
        const fullPath = `${path}/${filenames[i]}`;
        try {
          const stat = fileIo.statSync(fullPath);
          if (stat.isDirectory()) {
            this.deleteDirContents(fullPath);
            try {
              fileIo.rmdirSync(fullPath);
            } catch (_e) {}
          } else {
            fileIo.unlinkSync(fullPath);
          }
        } catch (_e) {}
      }
    } catch (_e) {}
  }
}
