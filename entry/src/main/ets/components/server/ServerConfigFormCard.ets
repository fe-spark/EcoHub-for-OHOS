import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

/** 软件源地址输入表单卡片（内嵌清空按钮）。 */
@Component
export struct ServerConfigFormCard {
  @Prop landscape: boolean = false;
  @Prop serverUrl: string = '';
  @Prop errorTip: string = '';
  @Prop isLoading: boolean = false;
  @Prop reconnect: boolean = false;
  inputController: TextInputController = new TextInputController();
  onUrlChange: (val: string) => void = (_val: string) => {};
  onClear: () => void = () => {};
  onSubmit: () => void = () => {};

  build() {
    Column() {
      Row() {
        Text('软件源地址')
          .fontSize(this.landscape ? 12 : 12.5)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .width('100%')
      .margin({ bottom: 8 })

      Row() {
        Row() {
          AppIcon({
            src: $r('sys.symbol.link'),
            iconSize: 15,
            color: AppTheme.TEXT_MUTED
          })
        }
        .width(this.landscape ? 34 : 38)
        .height(this.landscape ? 42 : 48)
        .justifyContent(FlexAlign.Center)

        TextInput({
          text: this.serverUrl,
          placeholder: '输入地址，如 https://example.com',
          controller: this.inputController
        })
          .layoutWeight(1)
          .height(this.landscape ? 42 : 48)
          .fontSize(this.landscape ? 13 : 14)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .placeholderColor(AppTheme.TEXT_MUTED)
          .caretColor(AppTheme.ACCENT)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 10 })
          .enterKeyType(EnterKeyType.Done)
          .onChange((val: string) => {
            this.onUrlChange(val);
          })
          .onSubmit(() => {
            this.onSubmit();
          })

        if (this.serverUrl.length > 0) {
          Row() {
            AppIcon({
              src: $r('sys.symbol.xmark_circle_fill'),
              iconSize: 15,
              color: AppTheme.TEXT_MUTED
            })
          }
          .width(34)
          .height(this.landscape ? 42 : 48)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.onClear();
          })
        }
      }
      .width('100%')
      .height(this.landscape ? 42 : 48)
      .backgroundColor(AppTheme.BG_CARD)
      .borderRadius(AppTheme.RADIUS_MD)
      .border({ width: 0.5, color: AppTheme.BORDER })
      .alignItems(VerticalAlign.Center)

      if (this.errorTip) {
        Text(this.errorTip)
          .width('100%')
          .fontSize(12)
          .fontColor(AppTheme.DANGER)
          .margin({ top: 8 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Button(this.isLoading ? '正在连接...' : (this.reconnect ? '重新接入' : '开始观影'))
        .width('100%')
        .height(this.landscape ? 42 : 46)
        .fontSize(this.landscape ? 15 : 15.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .backgroundColor(AppTheme.ACCENT)
        .borderRadius(AppTheme.RADIUS_MD)
        .margin({ top: this.landscape ? 12 : 14 })
        .enabled(!this.isLoading)
        .onClick(() => {
          this.onSubmit();
        })
        .alignSelf(ItemAlign.Stretch)
    }
    .width('100%')
    .padding(this.landscape ? 14 : 16)
    .backgroundColor(AppTheme.BG_ELEVATED)
    .borderRadius(AppTheme.RADIUS_LG)
    .border({ width: 0.5, color: AppTheme.BORDER })
  }
}
