import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

/** 首页「推荐」右下角悬浮直播胶囊按钮（暗色磨砂玻璃 + Live 图标与呼吸红点） */
@Component
export struct HomeLiveFab {
  onOpen: () => void = () => {};
  @State private pulseOn: boolean = false;

  aboutToAppear(): void {
    this.pulseOn = true;
  }

  build() {
    Row({ space: 8 }) {
      // 左侧 Live 图标 + 右上角呼吸红点
      Stack({ alignContent: Alignment.TopEnd }) {
        Column() {
          AppIcon({
            src: $r('sys.symbol.play_circle_fill'),
            iconSize: 15,
            color: AppTheme.ACCENT
          })
        }
        .width(26)
        .height(26)
        .borderRadius(13)
        .backgroundColor(AppTheme.ACCENT_SOFT)
        .border({ width: 0.6, color: 'rgba(250, 140, 22, 0.42)' })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Column()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(AppTheme.DANGER)
          .border({ width: 1.2, color: '#1E1A18' })
          .shadow({ radius: 5, color: 'rgba(255, 77, 79, 0.65)', offsetX: 0, offsetY: 0 })
          .margin({ top: -1, right: -1 })
          .scale({ x: this.pulseOn ? 1.08 : 0.88, y: this.pulseOn ? 1.08 : 0.88 })
          .animation({ duration: 1500, curve: Curve.EaseInOut, iterations: -1, playMode: PlayMode.Alternate })
      }
      .width(26)
      .height(26)

      Text('LIVE')
        .fontSize(12.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .letterSpacing(0.8)
    }
    .height(40)
    .padding({ left: 7, right: 14 })
    .borderRadius(20)
    .linearGradient({
      angle: 180,
      colors: [['rgba(38, 33, 27, 0.88)', 0], ['rgba(20, 22, 31, 0.80)', 1]]
    })
    .backdropBlur(18)
    .border({ width: 0.8, color: 'rgba(250, 140, 22, 0.45)' })
    .shadow({ radius: 18, color: 'rgba(0, 0, 0, 0.50)', offsetX: 0, offsetY: 6 })
    .alignItems(VerticalAlign.Center)
    .stateStyles({
      pressed: {
        .scale({ x: 0.96, y: 0.96 })
        .opacity(0.9)
      },
      normal: {
        .scale({ x: 1, y: 1 })
        .opacity(1)
      }
    })
    .onClick(() => this.onOpen())
  }
}
