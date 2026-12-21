import { AppTheme } from '../../common/constants/AppTheme';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { PlayerTipKind } from './PlayerPan';
import { PlayerBackBtn, PlayerIconBtn, PlayerLabelBtn, PlayerTextBtn } from './PlayerControl';
import { PlayerGestureLayer } from './PlayerGesture';
import { PlayerErrorPad, PlayerLoadingCard, PlayerTip } from './PlayerTip';
import { DanmakuStatusDot, DanmakuStatusTone } from './DanmakuStatus';

@Component
export struct PlayerSkin {
  @Prop reloadToken: number = 0;
  @Prop isFull: boolean = false;
  @Prop isLive: boolean = false;
  @Prop showHud: boolean = true;
  @Prop showBack: boolean = false;
  @Prop title: string = '';
  @Prop playRequested: boolean = false;
  @Prop isPlaying: boolean = false;
  @Prop completed: boolean = false;
  @Prop opening: boolean = false;
  @Prop seeking: boolean = false;
  @Prop errorText: string = '';
  @Prop currentTime: number = 0;
  @Prop duration: number = 0;
  @Prop muted: boolean = false;
  @Prop speedLabel: string = '1.0x';
  @Prop scaleLabel: string = '适应';
  @Prop canDanmaku: boolean = true;
  /** 弹幕加载状态：宽控制条在中间显示文字和状态点 */
  @Prop danmakuStatusText: string = '';
  @Prop danmakuStatusTone: string = DanmakuStatusTone.NONE;
  onDanmakuTap?: () => void;
  onReconnect?: () => void;
  @State private controlRowWidth: number = 0;
  @Prop hasPrev: boolean = false;
  @Prop hasNext: boolean = false;
  @Prop longPressing: boolean = false;
  @Prop feedback: string = '';
  @Prop feedbackKind: number = PlayerTipKind.NONE;
  @Prop topInset: number = 0;
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;
  @Prop bottomInset: number = 0;
  @Prop edgeHud: boolean = false;
  @Prop ready: boolean = false;
  @Prop stalled: boolean = false;
  @Prop castDeviceName: string = '';
  @State barWidth: number = 0;
  onBack?: () => void;
  onPlay?: () => void;
  onFull?: () => void;
  onMute?: () => void;
  onPrev?: () => void;
  onNext?: () => void;
  onSpeed?: () => void;
  onScale?: () => void;
  onRetry?: () => void;
  onErrorDetail?: () => void;
  onSeekBack?: () => void;
  onSeekForward?: () => void;
  onSeekStart?: (value: number) => void;
  onSeekUpdate?: (value: number) => void;
  onSeekEnd?: (value: number) => void;
  onToggleHud?: () => void;
  onLongPress?: () => void;
  onLongPressEnd?: () => void;
  onPanStart?: (event: GestureEvent) => void;
  onPanMove?: (event: GestureEvent) => void;
  onPanEnd?: () => void;
  onPanCancel?: () => void;
  onPip?: () => void;

  private continuing(): boolean {
    return this.playRequested && !this.completed && !this.errorText;
  }

  private loading(): boolean {
    if (this.castDeviceName) {
      return false;
    }
    if (this.errorText) {
      return false;
    }
    if (this.opening) {
      return true;
    }
    if (!this.continuing()) {
      return false;
    }
    return this.seeking || this.stalled;
  }

  private canRetryLoad(): boolean {
    if (this.errorText) {
      return false;
    }
    if (this.opening) {
      return true;
    }
    return this.continuing() && this.stalled && !this.seeking;
  }

  private showCenterPlay(): boolean {
    if (this.castDeviceName) {
      return false;
    }
    return this.showHud && this.ready && !this.loading() && !this.errorText && !this.continuing();
  }

  private showBottom(): boolean {
    if (this.castDeviceName) {
      return false;
    }
    return this.showHud && this.ready && !this.errorText;
  }

  /** 控制条宽度达到 560 时显示弹幕加载状态文字和状态点 */
  private showDanmakuStatusText(): boolean {
    return this.canDanmaku && this.danmakuStatusText.length > 0 && this.controlRowWidth >= 560;
  }

  private cinemaHud(): boolean {
    return this.isFull || this.edgeHud;
  }

  private isPortrait(): boolean {
    return !this.isFull && !this.edgeHud;
  }

  // 竖屏视频全屏时屏幕窄，右侧功能群组会把退出全屏按钮挤出屏幕
  private compact(): boolean {
    return this.isPortrait() || (this.barWidth > 0 && this.barWidth < 480);
  }

  private showTopFull(): boolean {
    return this.isFull && (this.showHud || !!this.errorText);
  }

  private timeText(): string {
    return `${FormatUtil.duration(this.currentTime)} / ${FormatUtil.duration(this.duration)}`;
  }

  private edge(base: number, inset: number): number {
    return Math.max(base, inset);
  }

  private progressPercent(): number {
    if (this.duration <= 0) {
      return 0;
    }
    return Math.min(100, Math.max(0, this.currentTime / this.duration * 100));
  }

  @Builder
  sliderBar() {
    Slider({
      value: this.currentTime,
      min: 0,
      max: this.duration > 0 ? this.duration : 1,
      step: 0.2,
      style: SliderStyle.OutSet
    })
      .width('100%')
      .height(18)
      .trackThickness(3)
      .blockSize({ width: 10, height: 10 })
      .blockColor('#FFFFFF')
      .trackColor('rgba(255,255,255,0.22)')
      .selectedColor(AppTheme.ACCENT)
      .enabled(this.duration > 0 && this.ready)
      .onChange((value: number, mode: SliderChangeMode) => {
        this.currentTime = value;
        if (mode === SliderChangeMode.Begin) {
          if (this.onSeekStart) {
            this.onSeekStart(value);
          }
        } else if (mode === SliderChangeMode.Moving) {
          if (this.onSeekUpdate) {
            this.onSeekUpdate(value);
          }
        } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
          if (this.onSeekEnd) {
            this.onSeekEnd(value);
          }
        }
      })
  }

  @Builder
  topBar() {
    if (this.showTopFull()) {
      Row() {
        PlayerBackBtn({ onTap: this.onBack })
          .zIndex(999)
        Text(this.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: 4, right: 8 })
        Row({ space: 4 }) {
          this.skipBtns()
          this.pipEntry()
        }
      }
      .width('100%')
      .padding({
        left: Math.max(8, this.leftInset + 4),
        right: Math.max(8, this.rightInset + 4),
        top: Math.max(8, this.topInset + 4),
        bottom: 8
      })
      .alignItems(VerticalAlign.Center)
      .linearGradient({
        angle: 180,
        colors: [['rgba(0,0,0,0.68)', 0], ['rgba(0,0,0,0.34)', 0.5], ['rgba(0,0,0,0)', 1]]
      })
    }
  }

  @Builder
  timeBlock(compact: boolean = false) {
    Row({ space: 2 }) {
      Text(FormatUtil.duration(this.currentTime))
        .fontSize(compact ? 11 : 12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
      Text('/')
        .fontSize(compact ? 10 : 11)
        .fontColor('rgba(255,255,255,0.40)')
        .margin({ left: 3, right: 3 })
      Text(FormatUtil.duration(this.duration))
        .fontSize(compact ? 11 : 12)
        .fontColor('rgba(255,255,255,0.65)')
    }
    .alignItems(VerticalAlign.Center)
    .margin({ left: 4 })
  }

  @Builder
  playToggle(boxSize: number = 36, iconSize: number = 22) {
    PlayerIconBtn({
      src: this.continuing() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'),
      iconSize: iconSize,
      boxSize: boxSize,
      onTap: this.onPlay
    })
  }

  @Builder
  pipEntry() {
    if (this.onPip && !this.castDeviceName && this.ready && !this.errorText) {
      PlayerIconBtn({
        src: $r('sys.symbol.smal_window_playback'),
        iconSize: 20,
        boxSize: 40,
        onTap: this.onPip
      })
    }
  }

  @Builder
  skipBtns() {
    if (this.hasPrev || this.hasNext) {
      PlayerLabelBtn({
        src: $r('sys.symbol.backward_end_fill'),
        label: this.isLive ? '上一台' : '上集',
        canTap: this.hasPrev,
        onTap: this.onPrev
      })
      PlayerLabelBtn({
        src: $r('sys.symbol.forward_end_fill'),
        label: this.isLive ? '下一台' : '下集',
        canTap: this.hasNext,
        onTap: this.onNext
      })
    }
  }

  @Builder
  bottomBar() {
    if (this.showBottom()) {
      Column({ space: 4 }) {
        if (!this.isLive) {
          this.sliderBar()
        }

        Row() {
          Row({ space: 4 }) {
            this.playToggle(36, 22)
            if (this.isLive) {
              if (this.onReconnect) {
                PlayerIconBtn({
                  src: $r('sys.symbol.arrow_counterclockwise'),
                  iconSize: 18,
                  boxSize: 32,
                  onTap: this.onReconnect
                })
              }
              Row({ space: 4 }) {
                Column()
                  .width(5)
                  .height(5)
                  .borderRadius(2.5)
                  .backgroundColor('#FFFFFF')
                Text('LIVE')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(999)
              .backgroundColor('rgba(255, 77, 79, 0.85)')
            } else {
              this.timeBlock(this.compact())
            }
          }
          .alignItems(VerticalAlign.Center)

          if (this.showDanmakuStatusText()) {
            Row({ space: 6 }) {
              if (this.danmakuStatusTone !== DanmakuStatusTone.NONE) {
                DanmakuStatusDot({ tone: this.danmakuStatusTone })
              }
              Text(this.danmakuStatusText)
                .fontSize(12)
                .fontColor('rgba(255,255,255,0.65)')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.canDanmaku) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(12)
                  .fontColor(['rgba(255,255,255,0.55)'])
              }
            }
            .layoutWeight(1)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              if (this.canDanmaku && this.onDanmakuTap) {
                this.onDanmakuTap();
              }
            })
          } else {
            Blank()
          }

          // 右侧留设置与全屏，弹幕开关由详情区操作栏统一控制
          Row({ space: this.compact() ? 4 : 6 }) {
            PlayerIconBtn({
              src: $r('sys.symbol.gearshape'),
              iconSize: this.compact() ? 18 : 20,
              boxSize: this.compact() ? 34 : 36,
              canTap: this.ready,
              iconColor: ((!this.isLive && this.speedLabel !== '1.0x') || this.scaleLabel !== '适应' || this.muted)
                ? AppTheme.ACCENT
                : '#FFFFFF',
              onTap: this.onSpeed
            })
            if (!this.castDeviceName) {
              PlayerIconBtn({
                src: this.isFull ? $r('sys.symbol.exit_full_screen') : $r('sys.symbol.full_screen'),
                iconSize: this.compact() ? 18 : 20,
                boxSize: this.compact() ? 34 : 36,
                onTap: this.onFull
              })
            }
          }
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
        }
        .width('100%')
        .height(38)
        .alignItems(VerticalAlign.Center)
        .onAreaChange((_old: Area, area: Area) => {
          this.controlRowWidth = Number(area.width);
        })
      }
      .width('100%')
      .onAreaChange((_old: Area, next: Area) => {
        this.barWidth = Number(next.width);
      })
      .padding({
        left: Math.max(12, this.leftInset + (this.isFull ? 10 : 4)),
        right: Math.max(12, this.rightInset + (this.isFull ? 10 : 4)),
        bottom: this.isFull ? Math.max(12, this.bottomInset) : (this.edgeHud ? Math.max(20, this.bottomInset + 4) : Math.max(8, this.bottomInset)),
        top: this.isPortrait() ? 2 : 8
      })
      .linearGradient({
        angle: 180,
        colors: [['rgba(0,0,0,0)', 0], ['rgba(0,0,0,0.36)', 0.45], ['rgba(0,0,0,0.78)', 1]]
      })
    } else if (!this.errorText && this.ready) {
      Row() {
        Row()
          .width(`${this.progressPercent()}%`)
          .height(2)
          .backgroundColor(AppTheme.ACCENT)
      }
      .width('100%')
      .height(2)
      .backgroundColor('rgba(255,255,255,0.18)')
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  centerPlay() {
    if (this.showCenterPlay()) {
      Row({ space: 28 }) {
        if (this.isFull && !this.isLive) {
          PlayerTextBtn({ label: '-10', boxSize: 48, onTap: this.onSeekBack })
        }
        PlayerIconBtn({
          src: this.completed ? $r('sys.symbol.arrow_counterclockwise') : $r('sys.symbol.play_fill'),
          iconSize: 36,
          boxSize: 64,
          circle: true,
          prominent: true,
          onTap: this.onPlay
        })
        if (this.isFull && !this.isLive) {
          PlayerTextBtn({ label: '+10', boxSize: 48, onTap: this.onSeekForward })
        }
      }
    }
  }

  @Builder
  centerGroup() {
    Column({ space: 12 }) {
      if (this.longPressing) {
        PlayerTip({ message: this.speedLabel, kind: PlayerTipKind.SPEED })
      } else if (this.feedback) {
        PlayerTip({ message: this.feedback, kind: this.feedbackKind })
      }
      PlayerLoadingCard({
        reloadToken: this.reloadToken,
        visible: this.loading(),
        opening: this.opening,
        seeking: this.seeking,
        allowRetry: this.canRetryLoad(),
        onRetry: this.onRetry
      })
      if (this.showCenterPlay()) {
        this.centerPlay()
      }
    }
  }

  build() {
    PlayerGestureLayer({
      ignoreHit: !!this.castDeviceName,
      onPlay: this.onPlay,
      onToggleHud: this.onToggleHud,
      onLongPress: this.onLongPress,
      onLongPressEnd: this.onLongPressEnd,
      onPanStart: this.onPanStart,
      onPanMove: this.onPanMove,
      onPanEnd: this.onPanEnd,
      onPanCancel: this.onPanCancel
    }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.showCenterPlay()) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(this.isFull ? 'rgba(0,0,0,0.20)' : 'rgba(0,0,0,0.24)')
            .hitTestBehavior(HitTestMode.None)
        }

        if (this.errorText && !this.castDeviceName) {
          PlayerErrorPad({
            onRetry: () => {
              if (this.onRetry) {
                this.onRetry();
              }
            },
            onErrorDetail: () => {
              if (this.onErrorDetail) {
                this.onErrorDetail();
              }
            }
          })
        }

        Column() {
          this.centerGroup()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(10)

        Column() {
          this.topBar()
          Blank().hitTestBehavior(HitTestMode.None)
          this.bottomBar()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(11)

        if (!this.isFull && (this.showBack || !!this.onPip)) {
          Row() {
            if (this.showBack) {
              PlayerBackBtn({ onTap: this.onBack })
            }
            Blank().hitTestBehavior(HitTestMode.None)
            Row({ space: 4 }) {
              this.pipEntry()
            }
          }
          .width('100%')
          .height(44 + this.topInset)
          .alignItems(VerticalAlign.Bottom)
          .padding({
            left: Math.max(12, this.leftInset + 6),
            right: Math.max(12, this.rightInset + 6),
            top: this.topInset,
            bottom: 4
          })
          .linearGradient({
            angle: 180,
            colors: [['rgba(0,0,0,0.60)', 0], ['rgba(0,0,0,0.20)', 0.6], ['rgba(0,0,0,0)', 1]]
          })
          .opacity((!this.isFull && this.showBack) ? 1 : (this.showHud ? 1 : 0))
          .hitTestBehavior(HitTestMode.Transparent)
          .zIndex(999)
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
