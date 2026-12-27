import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../../components/common/AppIcon';
import { AppToast } from '../../common/utils/AppToast';
import { DlnaClient } from './DlnaClient';
import { DlnaDevice, DlnaScanState, soapErrorMessage } from '../../types/DlnaTypes';

let launchStartSec: number = 0;

export function markCastStartSec(sec: number): void {
  launchStartSec = Math.max(0, sec);
  console.info(`[PlayerCastSheet] markCastStartSec=${launchStartSec}`);
}

export function peekCastStartSec(): number {
  return launchStartSec;
}

@Component
struct PlayerCastPicker {
  mediaUrl: string = '';
  mediaTitle: string = '';
  startPosition: number = 0;
  startDuration: number = 0;
  connectedUsn: string = '';
  seedDevice: DlnaDevice | null = null;
  getStartPosition: () => number = () => 0;
  onCasted: (device: DlnaDevice) => void = (_d: DlnaDevice) => {};
  onClose: () => void = () => {};
  private dismissed: boolean = false;

  @State private devices: DlnaDevice[] = [];
  @State private scanState: number = DlnaScanState.IDLE;
  @State private errorText: string = '';
  @State private casting: boolean = false;

  private client: DlnaClient = new DlnaClient();

  aboutToAppear(): void {
    this.dismissed = false;
    this.startScan();
  }

  aboutToDisappear(): void {
    this.dismissed = true;
    this.client.cancelDiscover();
  }

  private statusText(): string {
    if (this.casting) {
      return '正在投屏…';
    }
    if (this.scanState === DlnaScanState.SCANNING) {
      return '正在搜索同一 Wi‑Fi 下的电视/盒子…';
    }
    if (this.scanState === DlnaScanState.ERROR) {
      return this.errorText || '搜索失败，请确认已连接 Wi‑Fi 后重试';
    }
    if (this.devices.length === 0) {
      return '未发现可投屏设备，请确认电视已开启投屏且与手机同一局域网';
    }
    return `发现 ${this.devices.length} 台设备，点选即可投屏`;
  }

  private toast(msg: string): void {
    try {
      AppToast.show(msg);
    } catch (_e) {}
  }

  private startScan(): void {
    this.client.cancelDiscover();
    this.scanState = DlnaScanState.SCANNING;
    this.errorText = '';
    const keep: DlnaDevice[] = [];
    if (this.seedDevice && this.connectedUsn) {
      keep.push(this.seedDevice);
    }
    this.devices = keep;
    this.client.discover((list: DlnaDevice[]) => {
      this.mergeDevices(list);
    }).then((list: DlnaDevice[]) => {
      this.mergeDevices(list);
      this.scanState = DlnaScanState.DONE;
    }).catch((err: Object) => {
      const msg: string = err instanceof Error ? err.message : '搜索失败';
      this.errorText = msg;
      this.scanState = DlnaScanState.ERROR;
    });
  }

  private mergeDevices(list: DlnaDevice[]): void {
    const map: Map<string, DlnaDevice> = new Map();
    if (this.seedDevice && this.connectedUsn) {
      map.set(this.deviceKey(this.seedDevice), this.seedDevice);
    }
    for (let i = 0; i < list.length; i++) {
      const d: DlnaDevice = list[i];
      if (d.controlURL) {
        map.set(this.deviceKey(d), d);
      }
    }
    const merged: DlnaDevice[] = [];
    map.forEach((d: DlnaDevice) => {
      merged.push(d);
    });
    this.devices = merged;
  }

  private deviceKey(d: DlnaDevice): string {
    const usn: string = d.usn || '';
    if (usn.indexOf('uuid:') === 0) {
      const cut: number = usn.indexOf('::');
      return cut >= 0 ? usn.substring(0, cut) : usn;
    }
    return d.location || d.controlURL || usn;
  }

  private async castTo(device: DlnaDevice): Promise<void> {
    if (!this.mediaUrl) {
      this.toast('当前没有可投屏的视频地址');
      return;
    }
    if (this.casting || this.connectedUsn === device.usn) {
      return;
    }
    this.casting = true;
    this.errorText = '';
    this.toast(`正在投屏到 ${device.friendlyName}…`);
    try {
      const startSec: number = Math.max(this.startPosition, launchStartSec);
      await this.client.cast(device, this.mediaUrl, this.mediaTitle || 'EcoHub',
        startSec, this.startDuration);
      if (this.dismissed) {
        this.client.stop(device).catch((_e: Object) => {});
        return;
      }
      this.onCasted(device);
      this.onClose();
    } catch (err) {
      const msg: string = soapErrorMessage(err);
      this.errorText = msg;
      this.toast(msg);
    } finally {
      this.casting = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text('投屏到电视')
          .layoutWeight(1)
          .fontSize(AppTheme.FONT_LG)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('刷新')
          .fontSize(AppTheme.FONT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.scanState === DlnaScanState.SCANNING ? AppTheme.TEXT_MUTED : AppTheme.ACCENT)
          .padding({ left: 6, right: 2, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.scanState !== DlnaScanState.SCANNING && !this.casting) {
              this.startScan();
            }
          })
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
        .onClick(() => this.onClose())
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)

      Text(this.statusText())
        .fontSize(AppTheme.FONT_SM)
        .fontColor(AppTheme.TEXT_MUTED)
        .width('100%')

      if (this.scanState === DlnaScanState.SCANNING && this.devices.length === 0) {
        Row({ space: 10 }) {
          LoadingProgress().width(24).height(24).color(AppTheme.ACCENT)
          Text('扫描中…').fontSize(AppTheme.FONT_BASE).fontColor(AppTheme.TEXT_SECONDARY)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.devices.length === 0) {
        Column() {
          Text(this.scanState === DlnaScanState.ERROR ? '点击右上角刷新重试' : '暂无设备')
            .fontSize(AppTheme.FONT_BASE)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.devices, (device: DlnaDevice) => {
            ListItem() {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(device.friendlyName)
                    .fontSize(AppTheme.FONT_MD)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(AppTheme.TEXT_PRIMARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(device.manufacturer ? `${device.manufacturer} · ${device.host}` : device.host)
                    .fontSize(AppTheme.FONT_XS)
                    .fontColor(AppTheme.TEXT_MUTED)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                if (this.connectedUsn === device.usn) {
                  Text('已连接')
                    .fontSize(AppTheme.FONT_SM)
                    .fontColor(AppTheme.ACCENT)
                } else {
                  Text('投屏')
                    .fontSize(AppTheme.FONT_SM)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .backgroundColor(AppTheme.ACCENT)
                    .borderRadius(8)
                    .opacity(this.casting ? 0.5 : 1)
                }
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.connectedUsn === device.usn ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
              .borderRadius(10)
              .onClick(() => {
                this.castTo(device);
              })
            }
          }, (device: DlnaDevice) => device.usn)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 14, bottom: 24 })
    .backgroundColor(AppTheme.BG_ELEVATED)
  }
}

/** 投屏设备选择弹窗（统一使用原生 bindSheet，与节目单弹窗一致） */
@Component
export struct PlayerCastSheet {
  @Prop @Watch('onOpenChange') openSeq: number = 0;
  @Prop mediaUrl: string = '';
  @Prop mediaTitle: string = '';
  @Prop startPosition: number = 0;
  @Prop startDuration: number = 0;
  @Prop connectedUsn: string = '';
  @Prop seedDevice: DlnaDevice | null = null;
  getStartPosition: () => number = () => 0;
  onCasted: (device: DlnaDevice) => void = (_device: DlnaDevice) => {};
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
      this.closeSheet();
      return;
    }
    if (this.showSheet) {
      return;
    }
    // 旧弹层退场动画尚未结束时排队重开，避免旧 onDisappear 误关新弹层
    if (!this.closedNotified) {
      this.pendingReopen = true;
      return;
    }
    this.closedNotified = false;
    this.showSheet = true;
  }

  private closeSheet(): void {
    this.pendingReopen = false;
    this.showSheet = false;
  }

  @Builder
  castSheetContent() {
    PlayerCastPicker({
      mediaUrl: this.mediaUrl,
      mediaTitle: this.mediaTitle,
      startPosition: this.startPosition,
      startDuration: this.startDuration,
      connectedUsn: this.connectedUsn,
      seedDevice: this.seedDevice,
      getStartPosition: () => this.getStartPosition ? this.getStartPosition() : this.startPosition,
      onCasted: (device: DlnaDevice) => {
        this.onCasted(device);
      },
      onClose: () => {
        this.closeSheet();
      }
    })
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .hitTestBehavior(HitTestMode.None)
      .bindSheet($$this.showSheet, this.castSheetContent(), {
        height: '58%',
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
