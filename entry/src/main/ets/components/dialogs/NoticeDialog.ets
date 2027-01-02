import { curves } from '@kit.ArkUI';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';
import { MarkdownView } from '../common/MarkdownView';
import { WindowBar } from '../../common/utils/WindowBar';

@Component
export struct NoticeDialog {
  @Prop title: string = '站点公告';
  @Prop content: string = '';
  onClose: () => void = () => {};

  @State private maskOpacity: number = 0;
  @State private cardScale: number = 0.72;
  @State private cardOpacity: number = 0;
  @State private contentActualHeight: number = 0;
  @State private dragOffsetY: number = 0;
  private contentScroller: Scroller = new Scroller();
  private canDragDismiss: boolean = false;
  private isClosing: boolean = false;

  @StorageLink('SAFE_INSET_TOP') private topInset: number = 0;
  @StorageLink('SAFE_INSET_BOTTOM') private bottomInset: number = 16;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;
  @StorageLink('WINDOW_HEIGHT') private windowHeight: number = 640;

  private isLandscape(): boolean {
    return this.windowWidth > this.windowHeight && this.windowHeight > 0;
  }

  // 正文随内容收紧；仅在超出安全高度时滚动，避免短公告被撑高，同时充分利用大屏安全可用空间
  private contentMaxHeight(): number {
    const pad = this.isLandscape() ? 14 : AppTheme.SPACE_LG;
    const headerGap = this.isLandscape() ? 8 : AppTheme.SPACE_MD;
    const btnGap = this.isLandscape() ? 10 : AppTheme.SPACE_LG;
    const btnH = this.isLandscape() ? 36 : 42;
    const chrome = pad * 2 + 32 + headerGap + btnGap + btnH;
    const available = this.windowHeight - this.topInset - this.bottomInset - 40 - chrome;
    return Math.max(60, Math.min(this.isLandscape() ? 180 : 540, available));
  }

  aboutToAppear(): void {
    WindowBar.setImmersiveOverlay(true);
    setTimeout(() => {
      this.maskOpacity = 1;
      this.cardScale = 1;
      this.cardOpacity = 1;
    }, 16);
  }

  aboutToDisappear(): void {
    WindowBar.setImmersiveOverlay(false);
  }

  private handleConfirm(slideDown: boolean = false): void {
    if (this.isClosing) {
      return;
    }
    this.isClosing = true;
    this.maskOpacity = 0;
    this.cardScale = slideDown ? 0.96 : 0.85;
    if (slideDown) {
      this.dragOffsetY = Math.max(this.dragOffsetY + 120, 180);
    }
    this.cardOpacity = 0;
    setTimeout(() => {
      this.onClose();
    }, 200);
  }

  private isContentAtTop(): boolean {
    try {
      const offset = this.contentScroller.currentOffset();
      return !offset || offset.yOffset <= 1;
    } catch (_e) {
      return true;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0, 0, 0, 0.72)')
        .opacity(this.maskOpacity)
        .animation({ duration: 200, curve: Curve.EaseOut })
        .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT],
          [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
        .onClick(() => {
          this.handleConfirm();
        })

      Column() {
        Column() {
          // 顶部下拉关闭指示把手
          Column()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor('rgba(255, 255, 255, 0.22)')
            .margin({ bottom: this.isLandscape() ? 8 : 10 })
            .alignSelf(ItemAlign.Center)

          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.Center }) {
              Column()
                .width(28)
                .height(28)
                .borderRadius(14)
                .backgroundColor(AppTheme.ACCENT_SOFT)
              AppIcon({
                src: $r('sys.symbol.bell_fill'),
                iconSize: 14,
                color: AppTheme.ACCENT
              })
            }

            Text(this.title || '站点公告')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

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
            .backgroundColor('rgba(255, 255, 255, 0.06)')
            .onClick(() => {
              this.handleConfirm();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ bottom: this.isLandscape() ? 10 : 14 })

          Scroll(this.contentScroller) {
            Column() {
              MarkdownView({
                content: this.content,
                fontSize: 13.5,
                fontColor: AppTheme.TEXT_SECONDARY
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const h = Number(newArea.height);
              if (h > 0 && Math.abs(this.contentActualHeight - h) > 1) {
                this.contentActualHeight = h;
              }
            })
          }
          .scrollable(ScrollDirection.Vertical)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.None)
          .constraintSize({ maxHeight: this.contentMaxHeight() })
          .height(this.contentActualHeight > 0
            ? Math.min(this.contentActualHeight + 4, this.contentMaxHeight())
            : undefined)
          .width('100%')
          .padding({ left: 2, right: 2 })
          .margin({ bottom: this.isLandscape() ? 12 : 18 })

          Button('我知道了')
            .width('100%')
            .height(this.isLandscape() ? 36 : 40)
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor(AppTheme.ACCENT)
            .borderRadius(12)
            .onClick(() => {
              this.handleConfirm();
            })
        }
        .width('86%')
        .constraintSize({ maxWidth: 360, maxHeight: '100%' })
        .padding(this.isLandscape() ? 16 : 20)
        .backgroundColor('#1A1C23')
        .borderRadius(20)
        .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.10)' })
        .shadow({ radius: 24, color: 'rgba(0, 0, 0, 0.5)', offsetY: 8 })
        .scale({ x: this.cardScale, y: this.cardScale })
        .translate({ y: this.dragOffsetY })
        .opacity(this.cardOpacity)
        .animation({
          curve: curves.springMotion(0.38, 0.65, 0)
        })
        .parallelGesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 6 })
            .onActionStart(() => {
              this.canDragDismiss = this.isContentAtTop();
            })
            .onActionUpdate((event: GestureEvent) => {
              if (!this.canDragDismiss || this.isClosing) {
                return;
              }
              this.dragOffsetY = event.offsetY > 0 ? event.offsetY : 0;
            })
            .onActionEnd((event: GestureEvent) => {
              if (!this.canDragDismiss || this.isClosing) {
                return;
              }
              if (event.offsetY > 72 || (event.offsetY > 24 && event.velocityY > 600)) {
                this.handleConfirm(true);
              } else {
                this.dragOffsetY = 0;
              }
              this.canDragDismiss = false;
            })
            .onActionCancel(() => {
              this.canDragDismiss = false;
              if (!this.isClosing) {
                this.dragOffsetY = 0;
              }
            })
        )
        .onClick(() => {})
      }
      .width('100%')
      .height('100%')
      .padding({
        top: Math.max(16, this.topInset + 16),
        bottom: Math.max(16, this.bottomInset + 16),
        left: Math.max(16, this.leftInset),
        right: Math.max(16, this.rightInset)
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT],
      [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    .zIndex(999)
  }
}
