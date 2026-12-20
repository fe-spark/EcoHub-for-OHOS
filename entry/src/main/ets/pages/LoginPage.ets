import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { ServerConfigManager } from '../services/ServerConfigManager';
import { HttpClient } from '../common/network/HttpClient';
import { FilmApi } from '../api/FilmApi';
import { AppTheme } from '../common/constants/AppTheme';
import { WindowBar } from '../common/utils/WindowBar';
import { NavUtil } from '../common/utils/NavUtil';
import { SourceGuard } from '../services/SourceGuard';
import { FavoriteManager } from '../services/FavoriteManager';
import { HistoryManager } from '../services/HistoryManager';
import { SiteHeartbeat } from '../services/SiteHeartbeat';
import { AppIcon } from '../components/common/AppIcon';
import { BackIcon } from '../components/common/BackIcon';
import { AppToast } from '../common/utils/AppToast';

/** 独立账号登录页：采用顶栏内页 + 左对齐圆角表单卡片，与居中品牌引导的 ServerConfigPage 明确区分。 */
@Entry
@Component
struct LoginPage {
  @State private origin: string = '';
  @State private siteName: string = '';
  @State private siteLogo: string = '';
  @State private logoLoadFailed: boolean = false;
  @State private hint: string = '';
  @State private requiredLogin: boolean = false;
  @State private fromSourceConfig: boolean = false;
  @State private userName: string = '';
  @State private password: string = '';
  @State private obscurePassword: boolean = true;
  @State private isLoading: boolean = false;
  @State private errorTip: string = '';
  @State private topInset: number = 0;
  @State private bottomInset: number = 16;
  @State private leftInset: number = 0;
  @State private rightInset: number = 0;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;
  private scroller: Scroller = new Scroller();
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
    this.origin = NavUtil.param(params, 'origin').trim();
    this.siteName = NavUtil.param(params, 'siteName').trim();
    this.siteLogo = NavUtil.param(params, 'siteLogo').trim();
    this.hint = NavUtil.param(params, 'hint').trim();
    this.requiredLogin = NavUtil.param(params, 'required') === 'true' || NavUtil.param(params, 'required') === '1';
    this.fromSourceConfig = NavUtil.param(params, 'fromSourceConfig') === 'true' || NavUtil.param(params, 'fromSourceConfig') === '1';

    if (!this.origin) {
      const rawUrl = await ServerConfigManager.getInstance().getServerUrl();
      this.origin = rawUrl ? ServerConfigManager.stripApiSuffix(ServerConfigManager.getInstance().normalizeRaw(rawUrl)) : '';
    }
    const savedUser = ServerConfigManager.getInstance().readSessionForOrigin(this.origin).user;
    if (savedUser && savedUser.userName) {
      this.userName = savedUser.userName;
    }
    if (this.origin && (!this.siteName || !this.siteLogo)) {
      HttpClient.getInstance().testConnection(this.origin).then((probe) => {
        if (!this.siteName && probe.siteName) {
          this.siteName = probe.siteName;
        }
        if (!this.siteLogo && probe.siteLogo) {
          this.siteLogo = probe.siteLogo;
          this.logoLoadFailed = false;
        }
      }).catch(() => {});
    }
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
    if (!this.requiredLogin || this.fromSourceConfig) {
      return false;
    }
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

  private hostLabel(): string {
    let host = this.origin.trim();
    if (host.indexOf('https://') === 0) host = host.substring(8);
    if (host.indexOf('http://') === 0) host = host.substring(7);
    return host || '当前站点';
  }

  private switchSource(): void {
    const r = this.getUIContext().getRouter();
    try {
      if (this.fromSourceConfig) {
        r.back();
        return;
      }
      r.pushUrl({ url: 'pages/ServerConfigPage' });
    } catch (_e) {
    }
  }

  private async submit(): Promise<void> {
    this.errorTip = '';
    const account = this.userName.trim();
    if (!this.origin) {
      this.errorTip = '未找到软件源地址，请先配置软件源';
      return;
    }
    if (!account || !this.password) {
      this.errorTip = '请输入账号和密码';
      return;
    }
    const isTablet = Math.min(this.windowWidth, this.windowHeight) >= 600;
    this.isLoading = true;
    const loginRes = await HttpClient.getInstance().login(this.origin, account, this.password, isTablet);
    this.isLoading = false;
    if (!loginRes.ok || !loginRes.authToken) {
      this.errorTip = loginRes.message || '登录失败，请检查账号或密码';
      try {
        AppToast.show(this.errorTip);
      } catch (_e) {
      }
      return;
    }

    await ServerConfigManager.getInstance().setAuthSessionForOrigin(
      this.origin,
      loginRes.authToken,
      loginRes.deviceCookie,
      loginRes.user
    );
    await ServerConfigManager.getInstance().setServerUrl(this.origin);
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
    FilmApi.clearSiteConfig();
    SiteHeartbeat.getInstance().resetFailures();
    AppStorage.delete('NOTICE_DISMISSED_SESSION');
    AppStorage.delete('DISMISSED_NOTICE_KEY');
    AppStorage.setOrCreate<number>('SOURCE_EPOCH', Date.now());
    SourceGuard.markReconnectedCooldown();
    SourceGuard.notifyReconnected();

    const r = this.getUIContext().getRouter();
    if (!this.requiredLogin) {
      try {
        AppToast.show('登录成功');
        r.back();
        return;
      } catch (_e) {
      }
    }
    try {
      AppToast.show('登录成功，已接入');
      await r.replaceUrl({ url: 'pages/Index' });
      try {
        r.clear();
      } catch (_c) {}
    } catch (_e) {
    }
  }

  @Builder
  private siteBar() {
    Row() {
      Row() {
        if (this.siteLogo && !this.logoLoadFailed) {
          Image(this.siteLogo)
            .width(36)
            .height(36)
            .objectFit(ImageFit.Cover)
            .borderRadius(10)
            .clip(true)
            .onError(() => {
              this.logoLoadFailed = true;
            })
        } else if (this.siteName) {
          Text(this.siteName.substring(0, 1).toUpperCase())
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.ACCENT)
        } else {
          AppIcon({
            src: $r('sys.symbol.lock_fill'),
            iconSize: 15,
            color: AppTheme.ACCENT
          })
        }
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .clip(true)

      Column() {
        Text(this.siteName || '目标站点')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.hostLabel())
          .fontSize(11.5)
          .fontColor(AppTheme.TEXT_MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 1 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10, right: 8 })

      if (this.requiredLogin && !this.fromSourceConfig) {
        Text('切换源')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.ACCENT)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(AppTheme.RADIUS_PILL)
          .backgroundColor(AppTheme.ACCENT_SOFT)
          .onClick(() => {
            if (!this.isLoading) {
              this.switchSource();
            }
          })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(AppTheme.RADIUS_MD)
    .backgroundColor(AppTheme.BG_ELEVATED)
    .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.08)' })
  }

  @Builder
  private formCard(landscape: boolean) {
    Column() {
      Text('账号或邮箱')
        .fontSize(12.5)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .margin({ bottom: 8 })

      Row() {
        TextInput({ text: this.userName, placeholder: '请输入账号或邮箱' })
          .layoutWeight(1)
          .height(landscape ? 42 : 46)
          .fontSize(14)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_MUTED)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(Color.Transparent)
          .padding({ left: 12, right: 8 })
          .enterKeyType(EnterKeyType.Next)
          .onChange((val: string) => {
            this.userName = val;
            this.errorTip = '';
          })
      }
      .width('100%')
      .height(landscape ? 42 : 46)
      .backgroundColor(AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)

      Text('密码')
        .fontSize(12.5)
        .fontColor(AppTheme.TEXT_SECONDARY)
        .margin({ top: 14, bottom: 8 })

      Row() {
        TextInput({ text: this.password, placeholder: '请输入密码' })
          .type(this.obscurePassword ? InputType.Password : InputType.Normal)
          .showPasswordIcon(false)
          .layoutWeight(1)
          .height(landscape ? 42 : 46)
          .fontSize(14)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_MUTED)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(Color.Transparent)
          .padding({ left: 12, right: 4 })
          .enterKeyType(EnterKeyType.Done)
          .onChange((val: string) => {
            this.password = val;
            this.errorTip = '';
          })
          .onSubmit(() => {
            this.submit();
          })

        Row() {
          AppIcon({
            src: this.obscurePassword ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'),
            iconSize: 18,
            color: AppTheme.TEXT_MUTED
          })
        }
        .width(40)
        .height(landscape ? 42 : 46)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.obscurePassword = !this.obscurePassword;
        })
      }
      .width('100%')
      .height(landscape ? 42 : 46)
      .backgroundColor(AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)

      if (this.errorTip) {
        Text(this.errorTip)
          .fontSize(12)
          .fontColor(AppTheme.DANGER)
          .margin({ top: 10 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Button(this.isLoading ? '正在登录...' : '登录')
        .width('100%')
        .height(landscape ? 42 : 46)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .backgroundColor(AppTheme.ACCENT)
        .borderRadius(AppTheme.RADIUS_MD)
        .margin({ top: 18 })
        .enabled(!this.isLoading)
        .onClick(() => this.submit())
    }
    .width('100%')
    .padding(landscape ? 16 : 20)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(AppTheme.BG_ELEVATED)
    .borderRadius(AppTheme.RADIUS_LG)
    .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.08)' })
  }

  build() {
    Column() {
      Row() {
        if (!this.requiredLogin || this.fromSourceConfig) {
          BackIcon({ color: AppTheme.TEXT_PRIMARY })
            .onClick(() => {
              try {
                this.getUIContext().getRouter().back();
              } catch (_e) {
              }
            })
        }
        Text('账号登录')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .margin({ left: (!this.requiredLogin || this.fromSourceConfig) ? 8 : 6 })
        Blank()
      }
      .width('100%')
      .height(this.isLandscape() ? 42 : 52)
      .padding({ left: 12, right: 16 })
      .alignItems(VerticalAlign.Center)

      Scroll(this.scroller) {
        Column() {
          Column() {
            Text(this.siteName ? `登录 ${this.siteName}` : '欢迎登录')
              .fontSize(this.isLandscape() ? 22 : 26)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(this.hint || (this.requiredLogin ? '该站点已开启前台需登录访问，请验证账号后继续' : '登录账号后可访问受限内容'))
              .fontSize(13)
              .fontColor(AppTheme.TEXT_SECONDARY)
              .lineHeight(19)
              .margin({ top: 6 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: this.isLandscape() ? 8 : 20, bottom: this.isLandscape() ? 12 : 18 })

          this.siteBar()

          Column() {
            this.formCard(this.isLandscape())
          }
          .width('100%')
          .margin({ top: 14 })
        }
        .width('100%')
        .constraintSize({ maxWidth: 460 })
        .padding({ left: 20, right: 20, bottom: 28 })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
    .padding({ top: this.topInset, bottom: this.bottomInset, left: this.leftInset, right: this.rightInset })
  }
}
