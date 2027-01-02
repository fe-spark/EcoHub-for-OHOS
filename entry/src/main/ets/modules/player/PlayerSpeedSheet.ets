import { AppTheme } from '../../common/constants/AppTheme';
import { PlayerSettingsDialog } from './PlayerTip';
import { PlayerScaleMode } from './PlayerScale';
import { DanmakuStatusTone } from './DanmakuStatus';

/** 播放设置半屏弹窗（统一使用原生 bindSheet，支持下拉关闭） */
@Component
export struct PlayerSpeedSheet {
  @Prop @Watch('onOpenChange') openSeq: number = 0;
  @Prop speedLabel: string = '1.0x';
  @Prop scaleMode: number = PlayerScaleMode.FIT;
  @Prop isPortrait: boolean = false;
  @Prop isLive: boolean = false;
  @Prop muted: boolean = false;
  @Prop canDanmaku: boolean = false;
  @Prop danmakuEnabled: boolean = true;
  @Prop danmakuShortLabel: string = '';
  @Prop danmakuStatusTone: string = DanmakuStatusTone.NONE;
  onPick: (index: number) => void = (_index: number) => {};
  onPickScale: (mode: number) => void = (_mode: number) => {};
  onToggleMute: () => void = () => {};
  onOpenDanmaku?: () => void;
  onClosed: () => void = () => {};

  @State private showSheet: boolean = false;
  private closedNotified: boolean = true;
  private pendingReopen: boolean = false;

  aboutToDisappear(): void {
    this.pendingReopen = false;
    this.showSheet = false;
    if (!this.closedNotified) {
      this.closedNotified = true;
      this.onClosed();
    }
  }

  onOpenChange(): void {
    if (this.openSeq <= 0) {
      this.pendingReopen = false;
      this.showSheet = false;
      return;
    }
    if (this.showSheet) {
      return;
    }
    if (!this.closedNotified) {
      this.pendingReopen = true;
      return;
    }
    this.closedNotified = false;
    this.showSheet = true;
  }

  @Builder
  settingsSheetContent() {
    PlayerSettingsDialog({
      speedLabel: this.speedLabel,
      scaleMode: this.scaleMode,
      isPortrait: this.isPortrait,
      isLive: this.isLive,
      muted: this.muted,
      canDanmaku: this.canDanmaku,
      danmakuEnabled: this.danmakuEnabled,
      danmakuShortLabel: this.danmakuShortLabel,
      danmakuStatusTone: this.danmakuStatusTone,
      onPickSpeed: (index: number) => {
        this.onPick(index);
      },
      onPickScale: (mode: number) => {
        this.onPickScale(mode);
      },
      onToggleMute: () => {
        this.onToggleMute();
      },
      onOpenDanmaku: this.onOpenDanmaku,
      onClose: () => {
        this.pendingReopen = false;
        this.showSheet = false;
      }
    })
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .hitTestBehavior(HitTestMode.None)
      .bindSheet($$this.showSheet, this.settingsSheetContent(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        backgroundColor: AppTheme.BG_ELEVATED,
        onDisappear: () => {
          this.showSheet = false;
          if (this.pendingReopen) {
            this.pendingReopen = false;
            this.closedNotified = false;
            this.showSheet = true;
            return;
          }
          if (!this.closedNotified) {
            this.closedNotified = true;
            this.onClosed();
          }
        }
      })
  }
}
