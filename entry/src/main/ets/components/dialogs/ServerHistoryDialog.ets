import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

/** 历史软件源管理弹窗（支持选择填入、单条删除与清空全部）。 */
@Component
export struct ServerHistoryDialog {
  @Prop history: string[] = [];
  @Prop currentUrl: string = '';
  onClose: () => void = () => {};
  onSelect: (item: string) => void = (_item: string) => {};
  onDelete: (item: string) => void = (_item: string) => {};
  onClearAll: () => void = () => {};

  @State private dragOffsetY: number = 0;
  private listScroller: Scroller = new Scroller();
  private canDragDismiss: boolean = false;

  private isListAtTop(): boolean {
    if (this.history.length === 0) {
      return true;
    }
    try {
      const offset = this.listScroller.currentOffset();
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
        .onClick(() => {
          this.onClose();
        })

      Column() {
        // 顶部下拉关闭指示把手
        Column()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor('rgba(255, 255, 255, 0.22)')
          .margin({ top: 10, bottom: 2 })
          .alignSelf(ItemAlign.Center)

        Row() {
          Row() {
            AppIcon({ src: $r('sys.symbol.clock_fill'), iconSize: 16, color: AppTheme.ACCENT })
            Text('历史软件源')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .margin({ left: 6 })
          }

          Row() {
            if (this.history.length > 0) {
              Row() {
                AppIcon({ src: $r('sys.symbol.trash'), iconSize: 12, color: AppTheme.DANGER })
                Text('清空')
                  .fontSize(12)
                  .fontColor(AppTheme.DANGER)
                  .margin({ left: 3 })
              }
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(AppTheme.DANGER_SOFT)
              .borderRadius(AppTheme.RADIUS_SM)
              .margin({ right: 12 })
              .onClick(() => {
                this.onClearAll();
              })
            }

            Row() {
              AppIcon({ src: $r('sys.symbol.xmark'), iconSize: 14, color: AppTheme.TEXT_MUTED })
            }
            .width(28)
            .height(28)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.onClose();
            })
          }
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 12, top: 8, bottom: 12 })

        if (this.history.length === 0) {
          Column() {
            Text('暂无历史记录')
              .fontSize(13)
              .fontColor(AppTheme.TEXT_MUTED)
          }
          .width('100%')
          .height(140)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 8, scroller: this.listScroller }) {
            ForEach(this.history, (item: string) => {
              ListItem() {
                Row() {
                  Row() {
                    AppIcon({
                      src: $r('sys.symbol.link'),
                      iconSize: 15,
                      color: (item === this.currentUrl) ? AppTheme.ACCENT : AppTheme.TEXT_MUTED
                    })

                    Text(item)
                      .fontSize(13)
                      .fontColor((item === this.currentUrl) ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY)
                      .fontWeight((item === this.currentUrl) ? FontWeight.Bold : FontWeight.Normal)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .margin({ left: 8 })
                      .layoutWeight(1)

                    if (item === this.currentUrl) {
                      Row() {
                        Text('当前')
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(AppTheme.ACCENT)
                      }
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor(AppTheme.ACCENT_SOFT)
                      .borderRadius(AppTheme.RADIUS_SM)
                      .margin({ left: 6, right: 4 })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onSelect(item);
                  })

                  Row() {
                    AppIcon({
                      src: $r('sys.symbol.trash'),
                      iconSize: 13,
                      color: AppTheme.TEXT_MUTED
                    })
                  }
                  .width(32)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => {
                    this.onDelete(item);
                  })
                }
                .width('100%')
                .padding({ left: 12, right: 8, top: 10, bottom: 10 })
                .backgroundColor(AppTheme.BG_CARD)
                .borderRadius(AppTheme.RADIUS_MD)
              }
            }, (item: string) => item)
          }
          .width('100%')
          .constraintSize({ maxHeight: 220 })
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.None)
          .padding({ left: 16, right: 16, bottom: 12 })
        }

        Row() {
          Text('点击任意软件源即可直接选择填入')
            .fontSize(11)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: 14 })
      }
      .width('88%')
      .constraintSize({ maxWidth: 400, maxHeight: '85%' })
      .backgroundColor(AppTheme.BG_ELEVATED)
      .borderRadius(AppTheme.RADIUS_LG)
      .border({ width: 0.5, color: AppTheme.BORDER })
      .shadow({ radius: 28, color: 'rgba(0, 0, 0, 0.8)', offsetY: 12 })
      .clip(true)
      .translate({ y: this.dragOffsetY })
      .animation({ duration: 200, curve: Curve.EaseOut })
      .parallelGesture(
        PanGesture({ direction: PanDirection.Vertical, distance: 6 })
          .onActionStart(() => {
            this.canDragDismiss = this.isListAtTop();
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.canDragDismiss) {
              return;
            }
            this.dragOffsetY = event.offsetY > 0 ? event.offsetY : 0;
          })
          .onActionEnd((event: GestureEvent) => {
            if (!this.canDragDismiss) {
              return;
            }
            if (event.offsetY > 72 || (event.offsetY > 24 && event.velocityY > 600)) {
              this.onClose();
            } else {
              this.dragOffsetY = 0;
            }
            this.canDragDismiss = false;
          })
          .onActionCancel(() => {
            this.canDragDismiss = false;
            this.dragOffsetY = 0;
          })
      )
    }
    .width('100%')
    .height('100%')
    .position({ x: 0, y: 0 })
  }
}
