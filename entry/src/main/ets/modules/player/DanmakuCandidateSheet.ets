import { DanmakuCandidate, DanmakuMeta } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../../components/common/AppIcon';
import { DanmakuSelectionManager } from '../../services/DanmakuSelectionManager';
import {
  DanmakuAnimeRef,
  DanmakuLoadState,
  DanmakuStatus,
  DanmakuStatusDot,
  DanmakuStatusTone,
  compactDanmakuReason,
  matchesDanmakuAnime
} from './DanmakuStatus';
import { DanmakuConfigPane } from './DanmakuConfigPane';

export const APP_KEY_DANMAKU_STATE: string = 'CURRENT_DANMAKU_STATE';

export function defaultDanmakuLoadState(): DanmakuLoadState {
  return {
    loading: false,
    loadingTarget: null,
    hasManualSelection: false,
    meta: null,
    status: null
  };
}

/**
 * 半屏弹幕管理与选片弹窗（开关控制、加载状态详情、失败重试与候选作品切换）
 */
@CustomDialog
export struct DanmakuCandidateSheet {
  controller?: CustomDialogController;
  filmId: string = '';
  episode: number = 1;
  isSplit: boolean = false;
  onToggleEnabled?: () => void;
  onReload?: () => void;

  @StorageProp(APP_KEY_DANMAKU_STATE) private loadState: DanmakuLoadState = defaultDanmakuLoadState();
  @StorageLink('SETTING_DANMAKU_ENABLED') private danmakuEnabled: boolean = true;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;
  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_BOTTOM') private bottomInset: number = 16;
  @State private submitting: boolean = false;
  @State private activeTab: number = 0; // 0: 全网选片, 1: 显示设置

  private useWideLayout(): boolean {
    return this.isSplit || (this.windowWidth > this.windowHeight && this.windowHeight > 0);
  }

  private sheetHeight(): number {
    if (this.useWideLayout()) {
      return this.windowHeight * 0.85;
    }
    const playerBottom = this.topInset + this.windowWidth * 9 / 16;
    const maxH = this.windowHeight * 0.72;
    const minH = Math.min(280, maxH);
    const raw = this.windowHeight - playerBottom;
    return Math.min(Math.max(minH, raw), maxH);
  }

  private async selectCandidate(item: DanmakuCandidate): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await DanmakuSelectionManager.save(this.filmId, item.animeId, item.animeTitle);
      if (this.onReload) {
        this.onReload();
      }
    } finally {
      this.submitting = false;
    }
  }

  private async resetAuto(): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await DanmakuSelectionManager.clear(this.filmId);
      if (this.onReload) {
        this.onReload();
      }
    } finally {
      this.submitting = false;
    }
  }

  private candidates(): DanmakuCandidate[] {
    const meta: DanmakuMeta | null = this.loadState.meta;
    return meta && meta.candidates ? meta.candidates : [];
  }

  private isErrorNow(): boolean {
    const meta: DanmakuMeta | null = this.loadState.meta;
    const status: DanmakuStatus | null = this.loadState.status;
    return (meta ? meta.networkStatus === 'error' : false) ||
      (status ? status.tone === DanmakuStatusTone.ERROR : false);
  }

  private unmatchedHint(): string {
    const meta: DanmakuMeta | null = this.loadState.meta;
    if (!meta || meta.networkStatus === 'ok' || !meta.networkReason) {
      return '';
    }
    return compactDanmakuReason(meta.networkReason);
  }

  private hasAttemptedCandidate(): boolean {
    const meta: DanmakuMeta | null = this.loadState.meta;
    if (!meta || meta.networkStatus === 'ok') {
      return false;
    }
    const list = this.candidates();
    const target: DanmakuAnimeRef = { animeId: meta.matchedAnimeId || 0, animeTitle: meta.matchedAnime || '' };
    for (let i = 0; i < list.length; i++) {
      if (matchesDanmakuAnime(list[i], target)) {
        return true;
      }
    }
    return false;
  }

  private isMatched(item: DanmakuCandidate): boolean {
    const meta: DanmakuMeta | null = this.loadState.meta;
    if (!meta) {
      return false;
    }
    const target: DanmakuAnimeRef = {
      animeId: meta.matchedAnimeId || 0,
      animeTitle: meta.matchedAnime || ''
    };
    return matchesDanmakuAnime(item, target);
  }

  private isItemLoading(item: DanmakuCandidate): boolean {
    return this.loadState.loading && matchesDanmakuAnime(item, this.loadState.loadingTarget);
  }

  private isItemActive(item: DanmakuCandidate): boolean {
    const meta: DanmakuMeta | null = this.loadState.meta;
    return !this.loadState.loading && (meta ? meta.networkStatus === 'ok' : false) && this.isMatched(item);
  }

  private isItemAttempted(item: DanmakuCandidate): boolean {
    const meta: DanmakuMeta | null = this.loadState.meta;
    return !this.loadState.loading && (meta ? meta.networkStatus !== 'ok' : false) && this.isMatched(item);
  }

  build() {
    Column() {
      // 1. 顶部标题栏
      Row() {
        Text('弹幕设置与选片')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)

        Blank()

        if (this.loadState.hasManualSelection) {
          Row({ space: 4 }) {
            AppIcon({
              src: $r('sys.symbol.arrow_clockwise'),
              iconSize: 13,
              color: AppTheme.ACCENT
            })
            Text('自动匹配')
              .fontSize(12)
              .fontColor(AppTheme.ACCENT)
          }
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .margin({ right: 6 })
          .opacity(this.loadState.loading ? 0.5 : 1)
          .onClick(() => {
            if (!this.loadState.loading) {
              this.resetAuto();
            }
          })
        }

        Row() {
          AppIcon({
            src: $r('sys.symbol.xmark'),
            iconSize: 14,
            color: AppTheme.TEXT_SECONDARY
          })
        }
        .width(30)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .borderRadius(15)
        .backgroundColor('rgba(255, 255, 255, 0.08)')
        .onClick(() => {
          if (this.controller) {
            this.controller.close();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 12, top: 12, bottom: 8 })

      // 2. 弹幕开关与状态汇总卡片
      Row({ space: 10 }) {
        if (this.loadState.status && this.loadState.status.tone !== DanmakuStatusTone.NONE) {
          DanmakuStatusDot({ tone: this.loadState.status.tone })
        }

        Column({ space: 2 }) {
          Text(this.danmakuEnabled ? '弹幕已开启' : '弹幕已关闭')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.TEXT_PRIMARY)
          Text(this.loadState.status && this.loadState.status.title !== ''
            ? this.loadState.status.title
            : (this.danmakuEnabled ? '等待加载弹幕' : '弹幕已关闭'))
            .fontSize(11.5)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.danmakuEnabled })
          .selectedColor(AppTheme.ACCENT)
          .onChange((isOn: boolean) => {
            if (isOn !== this.danmakuEnabled && this.onToggleEnabled) {
              this.onToggleEnabled();
            }
          })
      }
      .width('calc(100% - 28vp)')
      .margin({ left: 14, right: 14, bottom: 10 })
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor(AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)
      .border({ width: 0.5, color: AppTheme.BORDER })

      // 3. 异常或未匹配原因提示栏
      if (this.unmatchedHint() !== '') {
        Row() {
          Text(this.unmatchedHint())
            .fontSize(12)
            .fontColor(this.isErrorNow() ? '#FF7875' : '#FFC53D')
            .layoutWeight(1)
          if (this.isErrorNow() && (this.candidates().length === 0 || !this.hasAttemptedCandidate())) {
            Text(this.loadState.loading ? '重试中…' : '重试')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppTheme.ACCENT)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .opacity(this.loadState.loading ? 0.5 : 1)
              .onClick(() => {
                if (!this.loadState.loading && this.onReload) {
                  this.onReload();
                }
              })
          }
        }
        .width('calc(100% - 28vp)')
        .margin({ left: 14, right: 14, bottom: 10 })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(this.isErrorNow() ? 'rgba(255, 77, 79, 0.14)' : 'rgba(250, 173, 20, 0.14)')
        .borderRadius(AppTheme.RADIUS_SM)
        .border({
          width: 0.5,
          color: this.isErrorNow() ? 'rgba(255, 77, 79, 0.35)' : 'rgba(250, 173, 20, 0.35)'
        })
      }

      // 4. Tab 切换：全网选片 / 显示设置
      Row({ space: 8 }) {
        ForEach(['全网选片', '显示设置'], (title: string, idx: number) => {
          Text(title)
            .fontSize(13)
            .fontWeight(this.activeTab === idx ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.activeTab === idx ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.activeTab === idx ? AppTheme.ACCENT : AppTheme.BG_CARD)
            .borderRadius(AppTheme.RADIUS_MD)
            .border({
              width: 0.5,
              color: this.activeTab === idx ? AppTheme.ACCENT : AppTheme.BORDER
            })
            .onClick(() => { this.activeTab = idx; })
        }, (title: string) => title)
      }
      .width('calc(100% - 28vp)')
      .margin({ left: 14, right: 14, bottom: 10 })

      Row()
        .width('100%')
        .height(1)
        .backgroundColor(AppTheme.BORDER_SOLID)

      // 5. Tab 内容区
      if (this.activeTab === 1) {
        DanmakuConfigPane({ bottomInset: this.bottomInset })
      } else if (this.candidates().length === 0) {
        Column({ space: 12 }) {
          Text(this.loadState.loading
            ? '正在加载弹幕…'
            : (this.isErrorNow() ? '弹幕加载失败，暂无候选作品' : '暂无候选作品'))
            .fontSize(13)
            .fontColor(AppTheme.TEXT_MUTED)

          Row({ space: 6 }) {
            if (this.loadState.loading) {
              LoadingProgress().width(14).height(14).color(AppTheme.ACCENT)
            } else {
              AppIcon({
                src: $r('sys.symbol.arrow_clockwise'),
                iconSize: 14,
                color: AppTheme.TEXT_PRIMARY
              })
            }
            Text(this.loadState.loading ? '加载中…' : (this.isErrorNow() ? '重试' : '重新加载'))
              .fontSize(13)
              .fontColor(AppTheme.TEXT_PRIMARY)
          }
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(AppTheme.RADIUS_MD)
          .border({ width: 0.5, color: AppTheme.BORDER })
          .opacity(this.loadState.loading ? 0.6 : 1)
          .onClick(() => {
            if (!this.loadState.loading && this.onReload) {
              this.onReload();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.candidates(), (item: DanmakuCandidate, idx: number) => {
            ListItem() {
              Row({ space: 8 }) {
                Column({ space: 3 }) {
                  Text(item.animeTitle)
                    .fontSize(13.5)
                    .fontWeight(this.isItemActive(item) ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(AppTheme.TEXT_PRIMARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(`${item.episodeCount} 集 · ${item.episodeTitle !== '' ? item.episodeTitle : `第${this.episode}集`}`)
                    .fontSize(11.5)
                    .fontColor(AppTheme.TEXT_SECONDARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.isItemLoading(item)) {
                  LoadingProgress().width(16).height(16).color(AppTheme.ACCENT)
                } else if (this.isItemActive(item)) {
                  AppIcon({
                    src: $r('sys.symbol.checkmark'),
                    iconSize: 16,
                    color: AppTheme.ACCENT
                  })
                } else if (this.isItemAttempted(item)) {
                  AppIcon({
                    src: $r('sys.symbol.arrow_clockwise'),
                    iconSize: 15,
                    color: AppTheme.TEXT_MUTED
                  })
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .backgroundColor(this.isItemActive(item) ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
              .borderRadius(AppTheme.RADIUS_MD)
              .border({
                width: this.isItemActive(item) ? 1.2 : 0.5,
                color: this.isItemActive(item) ? AppTheme.ACCENT : AppTheme.BORDER
              })
              .onClick(() => {
                if (!this.loadState.loading && !this.submitting) {
                  this.selectCandidate(item);
                }
              })
            }
          }, (item: DanmakuCandidate, idx: number) => `${item.animeId}_${item.animeTitle}_${idx}`)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .padding({ left: 14, right: 14, top: 10, bottom: Math.max(16, this.bottomInset + 8) })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.useWideLayout() ? 540 : 1000 })
    .height(this.sheetHeight())
    .backgroundColor(AppTheme.BG_ELEVATED)
    .borderRadius({ topLeft: 16, topRight: 16 })
  }
}
