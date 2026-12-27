import { image } from '@kit.ImageKit';
import { AppTheme } from '../../common/constants/AppTheme';
import { LiveLogoLoader } from '../../services/LiveLogoLoader';

let nextLogoToken = 1;

/** 频道台标组件（沿用 PR 圆角底色样式，底层补齐同源反代 URL、Cookie 鉴权、取消与引用计数释放） */
@Component
export struct LiveChannelLogo {
  @Prop name: string = '';
  @Prop @Watch('onLogoUrlChange') logoUrl: string = '';
  @Prop logoSize: number = 38;
  @State private failed: boolean = false;
  @State private pixelMap: image.PixelMap | null = null;
  @State private resolvedUrl: string = '';
  @State private useAuthFetch: boolean = false;
  private loadSeq: number = 0;
  private retainedKey: string = '';
  private pendingKey: string = '';
  private pendingToken: number = 0;

  aboutToAppear(): void {
    this.prepareLogo();
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
    this.cleanupPending();
    this.releaseRetained();
  }

  private onLogoUrlChange(): void {
    this.prepareLogo();
  }

  private cleanupPending(): void {
    if (this.pendingKey && this.pendingToken > 0) {
      LiveLogoLoader.cancel(this.pendingKey, this.pendingToken);
      this.pendingKey = '';
      this.pendingToken = 0;
    }
  }

  private releaseRetained(): void {
    if (this.retainedKey) {
      LiveLogoLoader.release(this.retainedKey, this.pixelMap);
      this.retainedKey = '';
    }
  }

  private prepareLogo(): void {
    const seq = ++this.loadSeq;
    this.cleanupPending();
    this.releaseRetained();
    this.failed = false;
    this.pixelMap = null;
    const resolved = LiveLogoLoader.resolve(this.logoUrl);
    this.resolvedUrl = resolved;
    if (!resolved) {
      this.useAuthFetch = false;
      return;
    }
    const needAuth = LiveLogoLoader.needsAuthFetch(resolved);
    this.useAuthFetch = needAuth;
    if (!needAuth) {
      return;
    }
    const cacheKey = LiveLogoLoader.cacheKeyOf(resolved);
    const cached = LiveLogoLoader.retainCached(cacheKey);
    if (cached) {
      this.retainedKey = cacheKey;
      this.pixelMap = cached;
      return;
    }
    const token = nextLogoToken++;
    this.pendingKey = cacheKey;
    this.pendingToken = token;
    LiveLogoLoader.load(resolved, token).then((pm: image.PixelMap | null) => {
      if (this.pendingToken === token) {
        this.pendingKey = '';
        this.pendingToken = 0;
      }
      if (seq !== this.loadSeq) {
        if (pm) {
          LiveLogoLoader.release(cacheKey, pm);
        }
        return;
      }
      if (pm) {
        this.retainedKey = cacheKey;
        this.pixelMap = pm;
      } else {
        this.failed = true;
      }
    });
  }

  private initial(): string {
    const t = this.name.trim();
    return t.length > 0 ? t.substring(0, 1).toUpperCase() : 'T';
  }

  build() {
    if (!this.resolvedUrl || this.failed || (this.useAuthFetch && !this.pixelMap)) {
      Column() {
        Text(this.initial())
          .fontSize(Math.round(this.logoSize * 0.42))
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.ACCENT)
      }
      .width(this.logoSize)
      .height(this.logoSize)
      .borderRadius(10)
      .backgroundColor(AppTheme.ACCENT_SOFT)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        if (this.useAuthFetch && this.pixelMap) {
          Image(this.pixelMap)
            .width(this.logoSize - 6)
            .height(this.logoSize - 6)
            .objectFit(ImageFit.Contain)
        } else {
          Image(this.resolvedUrl)
            .width(this.logoSize - 6)
            .height(this.logoSize - 6)
            .objectFit(ImageFit.Contain)
            .onError(() => {
              this.failed = true;
            })
        }
      }
      .width(this.logoSize)
      .height(this.logoSize)
      .borderRadius(10)
      .backgroundColor(AppTheme.BG_CHIP)
      .border({ width: 0.5, color: AppTheme.BORDER })
    }
  }
}
