import { FilmApi } from '../api/FilmApi';
import { BasicConfig } from '../types/FilmModels';
import { AppTheme } from '../common/constants/AppTheme';
import { ServerConfigManager } from '../services/ServerConfigManager';
import { HttpClient } from '../common/network/HttpClient';
import { AuthUser, authUserDisplayName } from '../common/utils/AuthCookieUtil';
import { NavUtil } from '../common/utils/NavUtil';
import { AppIcon } from '../components/common/AppIcon';
import { SourceGuard } from '../services/SourceGuard';
import { FavoriteManager } from '../services/FavoriteManager';
import { HistoryManager } from '../services/HistoryManager';
import { AppVersionUtil, AppUpdateInfo } from '../common/utils/AppVersionUtil';
import { AppToast } from '../common/utils/AppToast';

@Component
export struct ProfileTab {
  @Prop bottomClearance: number = 0;
  @State private config: BasicConfig = {
    siteName: 'EcoHub', siteUrl: '', logo: '', keyword: '', describe: '', state: true, hint: '',
    tipEnabled: false, tipTitle: '赞赏支持', tipMessage: '', tipChannels: [],
    noticeEnabled: false, noticeTitle: '站点公告', noticeContent: '', noticeVersion: '1'
  };
  @State private sourceUrl: string = '';
  @State private authUser: AuthUser | null = null;
  @State private isLoggedIn: boolean = false;
  @State private appVersion: string = '1.0.0';
  @State private isCheckingVersion: boolean = false;
  @StorageLink('SHOW_APP_UPDATE_DIALOG') private showUpdateDialog: boolean = false;
  @State private isConfigLoading: boolean = true;
  @State private isLogoLoading: boolean = false;
  @State private logoLoadFailed: boolean = false;
  private currentLogoUrl: string = '';
  @StorageLink('HAS_APP_UPDATE') private hasAppUpdate: boolean = false;
  @StorageLink('APP_UPDATE_INFO') private updateInfo: AppUpdateInfo = {
    currentVersion: '', latestVersion: '', hasUpdate: false,
    releaseName: '', releaseNotes: '', releaseUrl: '', downloadUrl: ''
  };
  private configCb: (config: BasicConfig) => void = () => {};
  private reconnectCb: () => void = () => {};

  aboutToAppear() {
    AppVersionUtil.getVersionName().then((v: string) => {
      this.appVersion = v;
    }).catch(() => {});
    this.configCb = (config: BasicConfig) => {
      this.applySiteConfig(config);
    };
    FilmApi.onConfigChange(this.configCb);
    this.loadSiteConfig();
    this.reconnectCb = () => {
      this.loadSiteConfig();
    };
    SourceGuard.onReconnect(this.reconnectCb);

    // 进入「我的」页面时静默检查是否有更新，用于红点提示
    AppVersionUtil.checkUpdate(false).then((info) => {
      this.updateInfo = info;
      this.hasAppUpdate = info.hasUpdate;
    }).catch(() => {});
  }

  aboutToDisappear() {
    FilmApi.offConfigChange(this.configCb);
    SourceGuard.offReconnect(this.reconnectCb);
  }

  private applySiteConfig(config: BasicConfig): void {
    const nextLogoUrl = (config.logo && config.logo.trim())
      ? ServerConfigManager.getInstance().resolveMediaUrl(config.logo.trim())
      : '';
    // 仅在 Logo 地址变化时重置加载态，避免同一 URL 重复下发导致 onComplete 不再触发
    if (nextLogoUrl !== this.currentLogoUrl) {
      this.currentLogoUrl = nextLogoUrl;
      this.logoLoadFailed = false;
      this.isLogoLoading = nextLogoUrl.length > 0;
    }
    this.sourceUrl = ServerConfigManager.getInstance().getCachedServerUrl();
    this.config = config;
    this.isConfigLoading = false;
  }

  private async loadSiteConfig(): Promise<void> {
    this.sourceUrl = ServerConfigManager.getInstance().getCachedServerUrl();
    this.isLoggedIn = ServerConfigManager.getInstance().hasAuthToken();
    this.authUser = ServerConfigManager.getInstance().getCurrentUser();
    if (!this.currentLogoUrl) {
      this.isConfigLoading = true;
    }
    try {
      const cfg = await FilmApi.getSiteConfig(false);
      this.applySiteConfig(cfg);
      if (this.isLoggedIn) {
        try {
          const fresh = await HttpClient.getInstance().fetchAccountInfo();
          if (fresh) {
            this.authUser = fresh;
            await ServerConfigManager.getInstance().setCurrentUserForOrigin(this.sourceUrl, fresh);
          }
        } catch (_e) {
        }
      }
    } catch (err) {
      console.error('load site config failed');
      this.isLogoLoading = false;
    } finally {
      this.isConfigLoading = false;
    }
  }

  private accountLabel(): string {
    if (!this.isLoggedIn) {
      return '未登录';
    }
    const name = authUserDisplayName(this.authUser);
    return name || '已登录';
  }

  private accountSubLabel(): string {
    if (!this.isLoggedIn) {
      return '同步当前源收藏与历史';
    }
    const label = this.accountLabel();
    if (this.authUser && this.authUser.email && this.authUser.email !== label) {
      return this.authUser.email;
    }
    if (this.authUser && this.authUser.userName && this.authUser.userName !== label) {
      return this.authUser.userName;
    }
    return '';
  }

  private handleAccountAction(): void {
    if (!this.isLoggedIn) {
      try {
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/LoginPage',
          params: {
            siteName: this.config.siteName || '',
            siteLogo: ServerConfigManager.getInstance().resolveMediaUrl(this.config.logo || ''),
            required: 'false'
          }
        });
      } catch (_e) {
      }
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '退出登录',
      message: '确定退出当前站点的账号登录吗？',
      primaryButton: {
        value: '退出',
        fontColor: AppTheme.DANGER,
        action: () => {
          HttpClient.getInstance().logout().then(() => {
            FavoriteManager.resetCache();
            HistoryManager.resetCache();
            FilmApi.clearSiteConfig();
            this.isLoggedIn = false;
            this.authUser = null;
            if (this.config.privateAccess) {
              try {
                const r = this.getUIContext().getRouter();
                r.replaceUrl({
                  url: 'pages/LoginPage',
                  params: { required: 'true', hint: '已退出登录，请重新登录' }
                });
                r.clear();
              } catch (_e) {
              }
              return;
            }
            try {
              AppToast.show('已退出登录');
            } catch (_e) {
            }
          });
        }
      },
      secondaryButton: { value: '取消', action: () => {} }
    });
  }

  private async handleCheckVersion(force: boolean = false): Promise<void> {
    if (this.isCheckingVersion) {
      return;
    }
    // 如果已经获取到有新版本且不是强制刷新，直接弹出升级弹窗
    if (!force && this.hasAppUpdate) {
      this.showUpdateDialog = true;
      return;
    }
    this.isCheckingVersion = true;
    try {
      AppToast.show('正在检查版本更新...');
    } catch (_e) {
    }
    try {
      const info = await AppVersionUtil.checkUpdate(true);
      this.updateInfo = info;
      this.hasAppUpdate = info.hasUpdate;
      if (info.hasUpdate) {
        this.showUpdateDialog = true;
      } else {
        try {
          AppToast.show(`当前已是最新版本 (v${this.appVersion})`);
        } catch (_e) {
        }
      }
    } catch (err) {
      try {
        AppToast.show('检查版本失败，请稍后重试');
      } catch (_e) {
      }
    } finally {
      this.isCheckingVersion = false;
    }
  }

  private sourceHost(): string {
    if (!this.sourceUrl) return '未配置';
    let host = ServerConfigManager.stripApiSuffix(ServerConfigManager.getInstance().normalizeRaw(this.sourceUrl));
    if (host.indexOf('https://') === 0) host = host.substring(8);
    else if (host.indexOf('http://') === 0) host = host.substring(7);
    return host || '未配置';
  }

  private logoLetter(): string {
    const name = this.config.siteName ? this.config.siteName : 'E';
    return name.substring(0, 1);
  }

  @Builder
  sourceActionChip(icon: Resource, title: string, onClickChip: () => void) {
    Row() {
      Row() {
        AppIcon({ src: icon, iconSize: 15, color: AppTheme.ACCENT })
      }
      .width(28)
      .height(28)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .borderRadius(14)

      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .margin({ left: 8 })
    }
    .layoutWeight(1)
    .height(44)
    .padding({ left: 12, right: 12 })
    .backgroundColor(AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.06)' })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onClickChip();
    })
  }

  @Builder
  menuRow(
    icon: Resource,
    title: string,
    extra: string = '',
    hasBadge: boolean = false,
    badgeText: string = '',
    extraHighlight: boolean = false
  ) {
    Row() {
      Row() {
        AppIcon({ src: icon, iconSize: 18, color: AppTheme.ACCENT })
      }
      .width(36)
      .height(36)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .borderRadius(18)

      Row() {
        Text(title)
          .fontSize(15)
          .fontColor(AppTheme.TEXT_PRIMARY)

        if (hasBadge) {
          Row() {
            Text(badgeText || 'NEW')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(AppTheme.DANGER)
          .borderRadius(AppTheme.RADIUS_PILL)
          .margin({ left: AppTheme.SPACE_SM })
          .justifyContent(FlexAlign.Center)
        }
      }
      .layoutWeight(1)
      .margin({ left: AppTheme.SPACE_MD })
      .alignItems(VerticalAlign.Center)

      if (extra) {
        Text(extra)
          .fontSize(13)
          .fontColor(extraHighlight ? AppTheme.ACCENT : AppTheme.TEXT_MUTED)
          .fontWeight(extraHighlight ? FontWeight.Medium : FontWeight.Normal)
          .margin({ right: AppTheme.SPACE_SM })
      }

      AppIcon({
        src: $r('sys.symbol.chevron_right'),
        iconSize: 14,
        color: AppTheme.TEXT_MUTED
      })
    }
    .width('100%')
    .height(56)
    .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  menuLine() {
    Row() {
      Blank().width(64)
      Column()
        .layoutWeight(1)
        .height(0.5)
        .backgroundColor(AppTheme.BORDER)
    }
    .width('100%')
  }

  build() {
    Scroll() {
        Column() {
          Row() {
            AppIcon({ src: $r('sys.symbol.person_fill'), iconSize: 20, color: AppTheme.ACCENT })
            Text('我的')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .margin({ left: AppTheme.SPACE_SM })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_LG })

        Column() {
          Row() {
            Stack({ alignContent: Alignment.Center }) {
              if (this.isConfigLoading) {
                LoadingProgress()
                  .width(22)
                  .height(22)
                  .color(AppTheme.ACCENT)
              } else if (this.config.logo && this.config.logo.trim() && !this.logoLoadFailed) {
                Image(ServerConfigManager.getInstance().resolveMediaUrl(this.config.logo.trim()))
                  .width(56)
                  .height(56)
                  .objectFit(ImageFit.Cover)
                  .borderRadius(AppTheme.RADIUS_LG)
                  .clip(true)
                  .backgroundColor(AppTheme.BG_CARD)
                  .onComplete(() => {
                    this.isLogoLoading = false;
                  })
                  .onError(() => {
                    this.isLogoLoading = false;
                    this.logoLoadFailed = true;
                  })

                if (this.isLogoLoading) {
                  LoadingProgress()
                    .width(22)
                    .height(22)
                    .color(AppTheme.ACCENT)
                }
              } else {
                Image($r('app.media.startIcon'))
                  .width(56)
                  .height(56)
                  .objectFit(ImageFit.Cover)
                  .borderRadius(AppTheme.RADIUS_LG)
                  .clip(true)
                  .backgroundColor(AppTheme.BG_CARD)
              }
            }
            .width(56)
            .height(56)
            .borderRadius(AppTheme.RADIUS_LG)
            .clip(true)
            .backgroundColor(AppTheme.BG_CARD)
            .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.1)' })

            Column() {
              Text(this.config.siteName || 'EcoHub')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              Row() {
                Text('软件源')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppTheme.ACCENT)
                Text(this.sourceHost())
                  .fontSize(12)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .margin({ left: 6 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .padding({ left: 8, right: 10, top: 4, bottom: 4 })
              .backgroundColor('rgba(255, 255, 255, 0.05)')
              .borderRadius(AppTheme.RADIUS_SM)
              .margin({ top: 6 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .margin({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_SM })

            Row() {
              AppIcon({
                src: $r('sys.symbol.chevron_right'),
                iconSize: 14,
                color: AppTheme.TEXT_MUTED
              })
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor('rgba(255, 255, 255, 0.04)')
            .justifyContent(FlexAlign.Center)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            try {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/ServerConfigPage' });
            } catch (_e) {
            }
          })

          Divider()
            .color('rgba(255, 255, 255, 0.08)')
            .margin({ top: 12, bottom: 12 })

          Row({ space: AppTheme.SPACE_SM }) {
            this.sourceActionChip($r('sys.symbol.star_fill'), '我的收藏', () => {
              NavUtil.openFavorite(this.getUIContext());
            })

            this.sourceActionChip($r('sys.symbol.clock_fill'), '观看历史', () => {
              NavUtil.openHistory(this.getUIContext());
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding(AppTheme.SPACE_LG)
        .clip(true)
        .backgroundColor(AppTheme.BG_ELEVATED)
        .borderRadius(AppTheme.RADIUS_LG)
        .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.08)' })
        .margin({ bottom: AppTheme.SPACE_LG })

        Column() {
          Column() {
            this.menuRow($r('sys.symbol.play_circle'), '电视直播')
          }
          .onClick(() => {
            NavUtil.openLive(this.getUIContext());
          })
          this.menuLine()
          Column() {
            this.menuRow($r('sys.symbol.play_circle_fill'), '自定义播放')
          }
          .onClick(() => {
            NavUtil.openCustomPlayer('', this.getUIContext());
          })
          if (this.config.tipEnabled) {
            this.menuLine()
            Column() {
              this.menuRow($r('sys.symbol.gift'), this.config.tipTitle || '赞赏支持')
            }
            .onClick(() => {
              NavUtil.openTip(this.getUIContext());
            })
          }
          this.menuLine()
          Column() {
            this.menuRow($r('sys.symbol.gearshape'), '设置')
          }
          .onClick(() => {
            NavUtil.openSettings(this.getUIContext());
          })
          this.menuLine()
          Column() {
            this.menuRow(
              $r('sys.symbol.info_circle'),
              '关于',
              this.hasAppUpdate ? `发现新版本 v${this.updateInfo.latestVersion}` : '',
              this.hasAppUpdate,
              'NEW',
              this.hasAppUpdate
            )
          }
          .onClick(() => {
            NavUtil.openAbout(this.getUIContext());
          })
        }
        .width('100%')
        .backgroundColor(AppTheme.BG_ELEVATED)
        .borderRadius(AppTheme.RADIUS_LG)
        .clip(true)
        .margin({ bottom: AppTheme.SPACE_LG })

        Row() {
          Row() {
            if (this.isLoggedIn) {
              Text(this.accountLabel().substring(0, 1).toUpperCase())
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.ACCENT)
            } else {
              AppIcon({
                src: $r('sys.symbol.person'),
                iconSize: 18,
                color: AppTheme.TEXT_MUTED
              })
            }
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.isLoggedIn ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)

          Column() {
            Text(this.accountLabel())
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.accountSubLabel()) {
              Text(this.accountSubLabel())
                .fontSize(12)
                .fontColor(AppTheme.TEXT_MUTED)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 2 })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .margin({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_SM })

          Text(this.isLoggedIn ? '退出登录' : '登录账号')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isLoggedIn ? AppTheme.DANGER : AppTheme.ACCENT)
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(AppTheme.RADIUS_PILL)
            .backgroundColor(this.isLoggedIn ? 'rgba(255, 77, 79, 0.12)' : AppTheme.ACCENT_SOFT)
            .onClick(() => {
              this.handleAccountAction();
            })
        }
        .width('100%')
        .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, top: 12, bottom: 12 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(AppTheme.BG_ELEVATED)
        .borderRadius(AppTheme.RADIUS_LG)
        .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.08)' })
      }
      .width('100%')
      .constraintSize({ maxWidth: AppTheme.CONTENT_MAX_WIDTH })
      .padding({ left: AppTheme.SPACE_LG, right: AppTheme.SPACE_LG, bottom: AppTheme.SPACE_LG + this.bottomClearance })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .align(Alignment.Top)
    .backgroundColor(AppTheme.BG)
  }
}
