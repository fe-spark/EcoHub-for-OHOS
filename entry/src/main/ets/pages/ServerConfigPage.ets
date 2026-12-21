import { ServerConfigManager } from '../services/ServerConfigManager';
import { HttpClient } from '../common/network/HttpClient';
import { FilmApi } from '../api/FilmApi';
import { AppTheme } from '../common/constants/AppTheme';
import { WindowBar } from '../common/utils/WindowBar';
import { NavUtil } from '../common/utils/NavUtil';
import { SourceGuard } from '../services/SourceGuard';
import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { BackIcon } from '../components/common/BackIcon';
import { ServerHistoryDialog } from '../components/dialogs/ServerHistoryDialog';
import { ServerConfigFormCard } from '../components/server/ServerConfigFormCard';
import { ServerQuickHistory } from '../components/server/ServerQuickHistory';
import { ServerMigrationTip } from '../components/server/ServerMigrationTip';
import { SiteHeartbeat } from '../services/SiteHeartbeat';
import { FavoriteManager } from '../services/FavoriteManager';
import { HistoryManager } from '../services/HistoryManager';
import { AppToast } from '../common/utils/AppToast';

@Entry
@Component
struct ServerConfigPage {
  @State serverUrl: string = '';
  @State isLoading: boolean = false;
  @State private errorTip: string = '';
  @State private reconnect: boolean = false;
  @State private topInset: number = 0;
  @State private bottomInset: number = 16;
  @State private leftInset: number = 0;
  @State private rightInset: number = 0;
  @State private serverHistory: string[] = [];
  @State private showHistoryDialog: boolean = false;
  @StorageLink('KEYBOARD_HEIGHT') private keyboardHeight: number = 0;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;
  private scroller: Scroller = new Scroller();
  private inputController: TextInputController = new TextInputController();
  private lastBackPressTime: number = 0;

  private isLandscape(): boolean {
    return this.windowWidth > this.windowHeight;
  }

  private applyWindowBar(): void {
    WindowBar.apply(
      this.getUIContext().getHostContext() as common.UIAbilityContext,
      (top: number, bottom: number, left: number, right: number) => {
        this.topInset = top;
        this.bottomInset = bottom;
        this.leftInset = left;
        this.rightInset = right;
      }
    );
  }

  async aboutToAppear() {
    this.applyWindowBar();
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_e) {
    }
    const params = this.getUIContext().getRouter().getParams() as Object;
    const mode = NavUtil.param(params, 'mode');
    this.reconnect = mode === 'reconnect';
    const rawUrl = await ServerConfigManager.getInstance().getServerUrl();
    this.serverUrl = rawUrl;
    await this.loadHistory();
  }

  onPageShow(): void {
    this.applyWindowBar();
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_e) {
    }
  }

  aboutToDisappear(): void {
    SourceGuard.markClosed();
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    } catch (_e) {
    }
  }

  onBackPress(): boolean {
    if (this.showHistoryDialog) {
      this.showHistoryDialog = false;
      return true;
    }
    if (this.reconnect) {
      const now = Date.now();
      if (now - this.lastBackPressTime < 2000) {
        try {
          const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
          ctx.terminateSelf();
        } catch (_e) {
        }
        return false;
      }
      this.lastBackPressTime = now;
      try {
        AppToast.show('再按一次退出应用');
      } catch (_e) {
      }
      return true;
    }
    return false;
  }

  private async loadHistory(): Promise<void> {
    this.serverHistory = await ServerConfigManager.getInstance().getServerHistory();
  }

  private confirmClearHistory(): void {
    this.getUIContext().showAlertDialog({
      title: '清空历史软件源',
      message: '确定要清空全部历史软件源记录吗？',
      primaryButton: {
        value: '清空',
        fontColor: AppTheme.DANGER,
        action: () => {
          ServerConfigManager.getInstance().clearServerHistory().then(() => {
            this.serverHistory = [];
            try {
              AppToast.show('已清空历史软件源');
            } catch (_e) {
            }
          });
        }
      },
      secondaryButton: { value: '取消', action: () => {} }
    });
  }

  private currentOrigin(raw: string): string {
    const trimmed = raw ? raw.trim() : '';
    if (!trimmed) {
      return '';
    }
    return ServerConfigManager.stripApiSuffix(ServerConfigManager.getInstance().normalizeRaw(trimmed));
  }

  private async finishConnect(origin: string, toastText?: string): Promise<void> {
    await ServerConfigManager.getInstance().setServerUrl(origin);
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
    await this.loadHistory();
    FilmApi.clearSiteConfig();
    SiteHeartbeat.getInstance().resetFailures();
    AppStorage.delete('NOTICE_DISMISSED_SESSION');
    AppStorage.delete('DISMISSED_NOTICE_KEY');
    AppStorage.setOrCreate<number>('SOURCE_EPOCH', Date.now());
    SourceGuard.markReconnectedCooldown();

    try {
      AppToast.show(toastText || (this.reconnect ? '已重新接入' : '源已接入'));
    } catch (_e) {
    }

    SourceGuard.notifyReconnected();
    const r = this.getUIContext().getRouter();
    try {
      await r.replaceUrl({ url: 'pages/Index' });
      try {
        r.clear();
      } catch (_c) {}
    } catch (routeErr) {
      console.error('[ServerConfigPage] replaceUrl to Index failed:', JSON.stringify(routeErr));
      try {
        r.back();
      } catch (_backErr) {
        try {
          await r.pushUrl({ url: 'pages/Index' });
        } catch (_pushErr) {}
      }
    }
  }

  private async saveAndConnect() {
    this.showHistoryDialog = false;
    this.errorTip = '';
    try {
      this.inputController.stopEditing();
    } catch (_e) {
    }
    const finalUrl = this.serverUrl.trim();
    if (!finalUrl) {
      this.errorTip = '请输入软件源地址';
      try {
        AppToast.show(this.errorTip);
      } catch (_e) {
      }
      return;
    }
    const origin = this.currentOrigin(finalUrl);
    this.isLoading = true;
    const res = await HttpClient.getInstance().testConnection(finalUrl);
    this.isLoading = false;
    if (res.needLogin) {
      try {
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/LoginPage',
          params: {
            origin,
            siteName: res.siteName || '',
            siteLogo: res.siteLogo || '',
            hint: res.message || '该站点已开启前台需登录访问，请登录账号',
            required: 'true',
            fromSourceConfig: 'true'
          }
        });
      } catch (_e) {
      }
      return;
    }
    if (!res.ok) {
      this.errorTip = res.message || '无法连接该源，请检查地址';
      try {
        AppToast.show(this.errorTip);
      } catch (_e) {
      }
      return;
    }
    await this.finishConnect(origin);
  }

  @Builder
  private brandHeader(landscape: boolean) {
    Column() {
      // 外层微边框容器收束橙色图标视觉体量
      Row() {
        Image($r('app.media.startIcon'))
          .width(landscape ? 56 : 64)
          .height(landscape ? 56 : 64)
          .borderRadius(landscape ? 14 : 16)
          .clip(true)
      }
      .width(landscape ? 68 : 76)
      .height(landscape ? 68 : 76)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(AppTheme.BG_ELEVATED)
      .borderRadius(landscape ? 18 : 20)
      .border({ width: 0.5, color: AppTheme.BORDER })
      .shadow({ radius: 18, color: 'rgba(0, 0, 0, 0.45)', offsetY: 6 })

      Text('EcoHub')
        .fontSize(landscape ? 22 : 24)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .margin({ top: landscape ? 10 : 14 })

      Text(this.reconnect
        ? (landscape ? '软件源连接失败\n请重新接入' : '软件源连接失败，请检查后重新接入')
        : '连接你的私有影音服务')
        .fontSize(landscape ? 11.5 : 12.5)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .textAlign(TextAlign.Center)
        .margin({ top: 5 })
    }
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private formAndHistory(landscape: boolean) {
    ServerConfigFormCard({
      landscape,
      serverUrl: this.serverUrl,
      errorTip: this.errorTip,
      isLoading: this.isLoading,
      reconnect: this.reconnect,
      inputController: this.inputController,
      onUrlChange: (val: string): void => {
        this.serverUrl = val;
        this.errorTip = '';
      },
      onClear: (): void => {
        this.serverUrl = '';
        this.errorTip = '';
      },
      onSubmit: (): void => {
        this.saveAndConnect();
      }
    })

    ServerQuickHistory({
      history: this.serverHistory,
      currentUrl: this.serverUrl.trim(),
      onSelect: (item: string): void => {
        this.serverUrl = item;
        this.errorTip = '';
      },
      onManageAll: (): void => {
        try {
          this.inputController.stopEditing();
        } catch (_e) {
        }
        this.showHistoryDialog = true;
      }
    })

    ServerMigrationTip()
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        Row() {
          if (!this.reconnect) {
            BackIcon({ color: AppTheme.TEXT_PRIMARY })
              .onClick(() => {
                try {
                  this.getUIContext().getRouter().back();
                } catch (_e) {
                }
              })
          }
          Blank()
        }
        .width('100%')
        .height(this.isLandscape() ? 36 : 48)
        .padding({ left: 12, right: 16 })
        .alignItems(VerticalAlign.Center)

        Scroll(this.scroller) {
          if (this.isLandscape()) {
            Row({ space: 28 }) {
              Column() {
                this.brandHeader(true)
              }
              .width(172)
              .justifyContent(FlexAlign.Center)

              Column() {
                this.formAndHistory(true)
              }
              .layoutWeight(1)
              .constraintSize({ maxWidth: 440 })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ top: 8, bottom: 20, left: 20, right: 20 })
          } else {
            Column() {
              Column() {
                this.brandHeader(false)
              }
              .margin({ top: 20, bottom: 24 })

              Column() {
                this.formAndHistory(false)
              }
              .width('100%')
              .constraintSize({ maxWidth: 460 })
              .padding({ left: 20, right: 20 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ bottom: 28 })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .align(this.isLandscape() ? Alignment.Center : Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .onClick(() => {
          try {
            this.inputController.stopEditing();
          } catch (_e) {
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.BG)
      .padding({
        top: this.topInset,
        bottom: this.keyboardHeight > 0 ? 0 : this.bottomInset,
        left: this.leftInset,
        right: this.rightInset
      })
      .onClick(() => {
        try {
          this.inputController.stopEditing();
        } catch (_e) {
        }
      })

      if (this.showHistoryDialog) {
        ServerHistoryDialog({
          history: this.serverHistory,
          currentUrl: this.serverUrl.trim(),
          onClose: (): void => {
            this.showHistoryDialog = false;
          },
          onSelect: (item: string): void => {
            this.serverUrl = item;
            this.errorTip = '';
            this.showHistoryDialog = false;
          },
          onDelete: (item: string): void => {
            ServerConfigManager.getInstance().removeServerHistory(item).then(async () => {
              await this.loadHistory();
            });
          },
          onClearAll: (): void => {
            this.confirmClearHistory();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
