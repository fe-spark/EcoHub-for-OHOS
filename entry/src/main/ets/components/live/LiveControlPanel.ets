import { AppTheme } from '../../common/constants/AppTheme';
import { LiveChannelItem, LiveStreamItem } from '../../types/LiveModels';
import { SourceProbeResult, formatProbeLabel } from '../../services/PlaySourceProbe';
import { AppIcon } from '../common/AppIcon';

@Component
export struct LiveChannelLogo {
  @Prop name: string = '';
  @Prop @Watch('onLogoUrlChange') logoUrl: string = '';
  @Prop logoSize: number = 34;
  @State private failed: boolean = false;

  private onLogoUrlChange(): void {
    this.failed = false;
  }

  private initial(): string {
    const t = this.name.trim();
    return t.length > 0 ? t.substring(0, 1).toUpperCase() : 'T';
  }

  build() {
    if (!this.logoUrl || this.failed) {
      Column() {
        Text(this.initial())
          .fontSize(Math.round(this.logoSize * 0.42))
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.ACCENT)
      }
      .width(this.logoSize)
      .height(this.logoSize)
      .borderRadius(8)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Image(this.logoUrl)
          .width(this.logoSize - 4)
          .height(this.logoSize - 4)
          .objectFit(ImageFit.Contain)
          .onError(() => {
            this.failed = true;
          })
      }
      .width(this.logoSize)
      .height(this.logoSize)
      .borderRadius(8)
      .backgroundColor('#1F2230')
    }
  }
}

@Component
export struct LiveControlPanel {
  @Prop channel: LiveChannelItem | null = null;
  @Prop streamIndex: number = 0;
  @Prop preferEnabled: boolean = true;
  @Prop isProbing: boolean = false;
  @Prop probingIndexes: number[] = [];
  @Prop probeResults: SourceProbeResult[] = [];
  @Prop bestIndex: number = -1;
  @Prop canPrev: boolean = false;
  @Prop canNext: boolean = false;
  @Prop isCasting: boolean = false;
  onPrev: () => void = () => {};
  onNext: () => void = () => {};
  onReconnect: () => void = () => {};
  onCast: () => void = () => {};
  onSelectStream: (idx: number) => void = () => {};
  onTogglePrefer: (next: boolean) => void = () => {};
  onManualProbe: () => void = () => {};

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

  build() {
    if (this.channel) {
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          LiveChannelLogo({ name: this.channel.name, logoUrl: this.channel.logo, logoSize: 34 })

          Column({ space: 2 }) {
            Text(this.channel.name)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`${this.channel.groupName || '直播'} · 线路 ${this.streamIndex + 1}/${Math.max(1, this.channel.streams.length)}`)
              .fontSize(11)
              .fontColor(AppTheme.TEXT_MUTED)
              .maxLines(1)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 4 }) {
            Stack() {
              AppIcon({
                src: $r('sys.symbol.backward_end_fill'),
                iconSize: 18,
                color: this.canPrev ? AppTheme.TEXT_SECONDARY : 'rgba(255,255,255,0.22)'
              })
            }
            .width(34).height(34)
            .onClick(() => { if (this.canPrev) this.onPrev(); })

            Stack() {
              AppIcon({
                src: $r('sys.symbol.forward_end_fill'),
                iconSize: 18,
                color: this.canNext ? AppTheme.TEXT_SECONDARY : 'rgba(255,255,255,0.22)'
              })
            }
            .width(34).height(34)
            .onClick(() => { if (this.canNext) this.onNext(); })

            Stack() {
              AppIcon({ src: $r('sys.symbol.arrow_counterclockwise'), iconSize: 17, color: AppTheme.TEXT_SECONDARY })
            }
            .width(34).height(34)
            .onClick(() => this.onReconnect())

            Stack() {
              AppIcon({
                src: $r('sys.symbol.wireless_projection'),
                iconSize: 18,
                color: this.isCasting ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY
              })
            }
            .width(34).height(34)
            .onClick(() => this.onCast())
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.channel.streams.length > 1) {
          Column({ space: 6 }) {
            Row() {
              Text('线路切换')
                .fontSize(11.5)
                .fontColor(AppTheme.TEXT_SECONDARY)
              Blank()
              Row({ space: 4 }) {
                Text(this.preferEnabled ? '☑' : '☐')
                  .fontSize(12)
                  .fontColor(this.preferEnabled ? AppTheme.ACCENT : AppTheme.TEXT_MUTED)
                Text('自动优选')
                  .fontSize(11.5)
                  .fontColor(this.preferEnabled ? AppTheme.ACCENT : AppTheme.TEXT_MUTED)
              }
              .onClick(() => this.onTogglePrefer(!this.preferEnabled))

              Text(this.isProbing ? '测速中...' : '重新测速')
                .fontSize(11.5)
                .fontColor(this.isProbing ? AppTheme.TEXT_MUTED : AppTheme.TEXT_SECONDARY)
                .margin({ left: 10 })
                .onClick(() => { if (!this.isProbing) this.onManualProbe(); })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.channel.streams, (st: LiveStreamItem, idx: number) => {
                  Row({ space: 5 }) {
                    Text(st.sourceName ? `线路 ${idx + 1} · ${st.sourceName}` : `线路 ${idx + 1}`)
                      .fontSize(11.5)
                      .fontWeight(idx === this.streamIndex ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(idx === this.streamIndex ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
                    if (this.probeLabel(idx)) {
                      Text(this.probeLabel(idx))
                        .fontSize(10.5)
                        .fontColor(this.probeColor(idx))
                    }
                  }
                  .height(30)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(AppTheme.RADIUS_PILL)
                  .backgroundColor(idx === this.streamIndex ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
                  .border({
                    width: 0.8,
                    color: idx === this.streamIndex
                      ? AppTheme.ACCENT
                      : (idx === this.bestIndex ? 'rgba(82, 196, 26, 0.45)' : AppTheme.BORDER)
                  })
                  .onClick(() => this.onSelectStream(idx))
                }, (_st: LiveStreamItem, idx: number) => `live_st_${this.channel?.key || ''}_${idx}`)
              }
              .justifyContent(FlexAlign.Start)
            }
            .width('100%')
            .scrollable(ScrollDirection.Horizontal)
            .align(Alignment.Start)
            .scrollBar(BarState.Off)
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 10, bottom: 10 })
      .backgroundColor(AppTheme.BG_ELEVATED)
      .border({ width: { bottom: 0.6 }, color: AppTheme.BORDER_SOLID })
    }
  }
}
