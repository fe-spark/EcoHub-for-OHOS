import { AppTheme } from '../../common/constants/AppTheme';
import { LiveChannelItem, LiveEpgNow, LiveEpgProgram, LiveStreamItem, formatEpgTime } from '../../types/LiveModels';
import { SourceProbeResult, formatProbeLabel } from '../../services/PlaySourceProbe';
import { AppIcon } from '../common/AppIcon';
import { LiveChannelLogo } from './LiveChannelLogo';

export { LiveChannelLogo };

/** 控制栏底部等宽操作按钮（使用 @Component 确保投屏状态变更实时刷新） */
@Component
struct LiveActionBarBtn {
  @Prop icon: Resource = $r('sys.symbol.clock_fill');
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop compact: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row({ space: 5 }) {
      AppIcon({
        src: this.icon,
        iconSize: 16,
        color: this.active ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY
      })
      Text(this.label)
        .fontSize(12.5)
        .fontWeight(this.active ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.active ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height(this.compact ? 34 : 36)
    .padding({ left: 6, right: 6 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.active ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: 0.5,
      color: this.active ? 'rgba(250, 140, 22, 0.35)' : AppTheme.BORDER
    })
    .onClick(() => this.onTap())
  }
}

/** 控制栏右上角小图标按钮（使用 @Component 避免 @Builder 值传递导致禁用态不刷新） */
@Component
struct LiveIconAction {
  @Prop src: Resource = $r('sys.symbol.arrow_counterclockwise');
  @Prop isEnabled: boolean = true;
  @Prop active: boolean = false;
  onTap: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      AppIcon({
        src: this.src,
        iconSize: 15,
        color: !this.isEnabled
          ? 'rgba(255,255,255,0.22)'
          : (this.active ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
      })
    }
    .width(30)
    .height(30)
    .borderRadius(8)
    .backgroundColor(this.active ? AppTheme.ACCENT_SOFT : AppTheme.BG_CHIP)
    .onClick(() => {
      if (this.isEnabled) this.onTap();
    })
  }
}

/** 直播当前频道与线路控制面板（固定行高零跳动；节目单使用底部抽屉） */
@Component
export struct LiveControlPanel {
  @Prop channel: LiveChannelItem | null = null;
  @Prop epgCurrentTitle: string = '';
  @Prop epgProgress: number = 0;
  @Prop programs: LiveEpgProgram[] = [];
  @Prop epgLoading: boolean = false;
  @Prop streamIndex: number = 0;
  @Prop preferEnabled: boolean = true;
  @Prop isProbing: boolean = false;
  @Prop probingIndexes: number[] = [];
  @Prop probeResults: SourceProbeResult[] = [];
  @Prop bestIndex: number = -1;
  @Prop canPrev: boolean = false;
  @Prop canNext: boolean = false;
  @Prop isCasting: boolean = false;
  @Prop compact: boolean = false;
  @Prop leftInset: number = 0;
  @Prop bottomInset: number = 0;
  onPrev: () => void = () => {};
  onNext: () => void = () => {};
  onReconnect: () => void = () => {};
  onCast: () => void = () => {};
  onSelectStream: (idx: number) => void = () => {};
  onTogglePrefer: (next: boolean) => void = () => {};
  onManualProbe: () => void = () => {};

  @State private showEpgSheet: boolean = false;
  private epgScroller: Scroller = new Scroller();

  private isProgramNow(p: LiveEpgProgram): boolean {
    const nowSec = Math.floor(Date.now() / 1000);
    return p.start <= nowSec && nowSec < p.end;
  }

  private isProgramPast(p: LiveEpgProgram): boolean {
    const nowSec = Math.floor(Date.now() / 1000);
    return p.end <= nowSec;
  }

  private programProgress(p: LiveEpgProgram): number {
    if (p.end <= p.start) return 0;
    const nowSec = Math.floor(Date.now() / 1000);
    return Math.max(0, Math.min(100, Math.round(((nowSec - p.start) / (p.end - p.start)) * 100)));
  }

  private scrollEpgToNow(): void {
    const idx = this.programs.findIndex((p: LiveEpgProgram) => this.isProgramNow(p));
    if (idx <= 0) return;
    setTimeout(() => {
      try {
        this.epgScroller.scrollToIndex(Math.max(0, idx - 1), false, ScrollAlign.START);
      } catch (_e) {}
    }, 60);
  }

  private probeFor(idx: number): SourceProbeResult | undefined {
    const key = `${idx}`;
    for (let i = 0; i < this.probeResults.length; i++) {
      if (this.probeResults[i].sourceId === key) {
        return this.probeResults[i];
      }
    }
    return undefined;
  }

  private probeLabel(idx: number): string {
    if (this.probingIndexes.indexOf(idx) >= 0) {
      return '测速中';
    }
    const res = this.probeFor(idx);
    return res ? formatProbeLabel(res) : '';
  }

  private probeColor(idx: number): string {
    if (this.probingIndexes.indexOf(idx) >= 0) {
      return AppTheme.TEXT_MUTED;
    }
    const res = this.probeFor(idx);
    if (!res) return AppTheme.TEXT_MUTED;
    if (res.status === 'ok') return '#52C41A';
    if (res.status === 'timeout') return '#FAAD14';
    if (res.status === 'unreachable') return AppTheme.DANGER;
    return AppTheme.TEXT_MUTED;
  }

  private hasMultiStream(): boolean {
    return this.channel !== null && this.channel.streams.length > 1;
  }

  private progressPct(): number {
    return Math.max(0, Math.min(100, Math.round(this.epgProgress * 100)));
  }

  @Builder
  epgSheetContent() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text(`${this.channel?.name || '频道'} · 节目单`)
          .layoutWeight(1)
          .fontSize(AppTheme.FONT_LG)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.programs.length > 0) {
          Text(`${this.programs.length} 档`)
            .fontSize(AppTheme.FONT_SM)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        Stack({ alignContent: Alignment.Center }) {
          AppIcon({
            src: $r('sys.symbol.xmark'),
            iconSize: 13,
            color: AppTheme.TEXT_SECONDARY
          })
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(AppTheme.BG_CHIP)
        .onClick(() => {
          this.showEpgSheet = false;
        })
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)

      if (this.epgLoading && this.programs.length === 0) {
        Column() {
          LoadingProgress().color(AppTheme.ACCENT).width(28).height(28)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.programs.length === 0) {
        Column() {
          Text('暂无节目单')
            .fontSize(AppTheme.FONT_BASE)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 6, scroller: this.epgScroller }) {
          ForEach(this.programs, (p: LiveEpgProgram, idx: number) => {
            ListItem() {
              this.epgSheetRow(p)
            }
          }, (p: LiveEpgProgram, idx: number) => `epgs_${p.start}_${idx}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .onAppear(() => this.scrollEpgToNow())
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 14, bottom: 24 })
    .backgroundColor(AppTheme.BG_ELEVATED)
  }

  @Builder
  epgSheetRow(p: LiveEpgProgram) {
    Column({ space: 6 }) {
      Row({ space: 12 }) {
        Text(formatEpgTime(p.start))
          .fontSize(AppTheme.FONT_BASE)
          .fontWeight(this.isProgramNow(p) ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isProgramNow(p)
            ? AppTheme.ACCENT
            : (this.isProgramPast(p) ? AppTheme.TEXT_MUTED : AppTheme.TEXT_SECONDARY))
        Text(p.title)
          .layoutWeight(1)
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(this.isProgramNow(p) ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.isProgramNow(p)
            ? AppTheme.TEXT_PRIMARY
            : (this.isProgramPast(p) ? AppTheme.TEXT_MUTED : AppTheme.TEXT_SECONDARY))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.isProgramNow(p)) {
          Text('直播中')
            .fontSize(AppTheme.FONT_XS)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.ACCENT)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.isProgramNow(p)) {
        Progress({ value: this.programProgress(p), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2.5)
          .color(AppTheme.ACCENT)
          .backgroundColor(AppTheme.BG_CHIP)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(10)
    .backgroundColor(this.isProgramNow(p) ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
  }

  build() {
    if (this.channel) {
      Column({ space: this.compact ? 7 : 9 }) {
        Row({ space: 10 }) {
          LiveChannelLogo({ name: this.channel.name, logoUrl: this.channel.logo, logoSize: 38 })

          Column({ space: 3 }) {
            Row({ space: 6 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(AppTheme.ACCENT)
              Text(this.channel.name)
                .fontSize(AppTheme.FONT_LG)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '64%' })
              if (this.channel.groupName) {
                Text(this.channel.groupName)
                  .fontSize(AppTheme.FONT_XS)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                  .borderRadius(4)
                  .backgroundColor(AppTheme.BG_CHIP)
                  .maxLines(1)
              }
            }
            .width('100%')
            .height(21)
            .alignItems(VerticalAlign.Center)

            // 固定 16px 副标题行：EPG 到达/清空不引起任何高度跳动
            Row({ space: 8 }) {
              if (this.epgCurrentTitle) {
                Text(this.epgCurrentTitle)
                  .fontSize(AppTheme.FONT_SM)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Progress({ value: this.progressPct(), total: 100, type: ProgressType.Linear })
                  .width(44)
                  .height(2.5)
                  .color(AppTheme.ACCENT)
                  .backgroundColor(AppTheme.BG_CHIP)
              } else {
                Text(this.hasMultiStream()
                  ? `线路 ${this.streamIndex + 1}/${this.channel.streams.length}`
                  : '直播中')
                  .fontSize(AppTheme.FONT_SM)
                  .fontColor(AppTheme.TEXT_MUTED)
                  .maxLines(1)
              }
            }
            .width('100%')
            .height(16)
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 6 }) {
            LiveIconAction({
              src: $r('sys.symbol.backward_end_fill'),
              isEnabled: this.canPrev,
              active: false,
              onTap: () => this.onPrev()
            })
            LiveIconAction({
              src: $r('sys.symbol.forward_end_fill'),
              isEnabled: this.canNext,
              active: false,
              onTap: () => this.onNext()
            })
            LiveIconAction({
              src: $r('sys.symbol.arrow_counterclockwise'),
              isEnabled: true,
              active: false,
              onTap: () => this.onReconnect()
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 6 }) {
          LiveActionBarBtn({
            icon: $r('sys.symbol.clock_fill'),
            label: '节目单',
            active: false,
            compact: this.compact,
            onTap: () => {
              this.showEpgSheet = true;
            }
          })
          LiveActionBarBtn({
            icon: $r('sys.symbol.wireless_projection'),
            label: this.isCasting ? '投屏中' : '投屏',
            active: this.isCasting,
            compact: this.compact,
            onTap: () => this.onCast()
          })
        }
        .width('100%')

        if (this.hasMultiStream()) {
          Row({ space: 8 }) {
            Scroll() {
              Row({ space: 7 }) {
                ForEach(this.channel.streams, (st: LiveStreamItem, idx: number) => {
                  Row({ space: 5 }) {
                    if (this.probeLabel(idx) || idx === this.bestIndex) {
                      Row()
                        .width(6)
                        .height(6)
                        .borderRadius(3)
                        .backgroundColor(this.probeColor(idx))
                    }
                    Text(`线路 ${idx + 1}`)
                      .fontSize(AppTheme.FONT_SM)
                      .fontWeight(idx === this.streamIndex ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(idx === this.streamIndex ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
                    if (this.probeLabel(idx)) {
                      Text(this.probeLabel(idx))
                        .fontSize(AppTheme.FONT_XS)
                        .fontColor(this.probeColor(idx))
                    }
                  }
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(8)
                  .backgroundColor(idx === this.streamIndex ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
                  .onClick(() => this.onSelectStream(idx))
                }, (_st: LiveStreamItem, idx: number) => `live_st_${this.channel?.key || ''}_${idx}`)
              }
              .justifyContent(FlexAlign.Start)
            }
            .layoutWeight(1)
            .height(28)
            .scrollable(ScrollDirection.Horizontal)
            .align(Alignment.Start)
            .scrollBar(BarState.Off)

            Row({ space: 3 }) {
              Text('优选')
                .fontSize(AppTheme.FONT_SM)
                .fontColor(this.preferEnabled ? AppTheme.ACCENT : AppTheme.TEXT_MUTED)
              Toggle({ type: ToggleType.Switch, isOn: this.preferEnabled })
                .width(28)
                .height(16)
                .selectedColor(AppTheme.ACCENT)
                .onChange((isOn: boolean) => {
                  if (isOn !== this.preferEnabled) {
                    this.onTogglePrefer(isOn);
                  }
                })
            }
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Center }) {
              AppIcon({
                src: $r('sys.symbol.arrow_clockwise'),
                iconSize: 13,
                color: this.isProbing ? AppTheme.TEXT_MUTED : AppTheme.TEXT_SECONDARY
              })
            }
            .width(24)
            .height(28)
            .onClick(() => {
              if (!this.isProbing) this.onManualProbe();
            })
          }
          .width('100%')
          .height(30)
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({
        left: AppTheme.SPACE_LG + this.leftInset,
        right: AppTheme.SPACE_LG,
        top: this.compact ? 8 : 10,
        bottom: this.bottomInset > 0 ? this.bottomInset : (this.compact ? 8 : 10)
      })
      .backgroundColor(AppTheme.BG_ELEVATED)
      .border({ width: { bottom: this.compact ? 0 : 0.6 }, color: AppTheme.BORDER_SOLID })
      .bindSheet($$this.showEpgSheet, this.epgSheetContent(), {
        height: '58%',
        dragBar: true,
        showClose: false,
        preferType: SheetType.BOTTOM,
        backgroundColor: AppTheme.BG_ELEVATED
      })
    }
  }
}

export function extractEpgNow(map: Map<string, LiveEpgNow>, key: string): LiveEpgNow | undefined {
  return key ? map.get(key) : undefined;
}
