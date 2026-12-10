import { AppTheme } from '../../common/constants/AppTheme';
import { AppSettingsManager } from '../../services/AppSettingsManager';

interface ModeOption {
  label: string;
  mode: number;
}

interface AreaOption {
  label: string;
  ratio: number;
}

interface SpeedOption {
  label: string;
  sec: number;
}

const MODE_OPTIONS: ModeOption[] = [
  { label: '滚动', mode: 0 },
  { label: '顶部', mode: 1 },
  { label: '底部', mode: 2 }
];

const AREA_OPTIONS: AreaOption[] = [
  { label: '1/4', ratio: 0.25 },
  { label: '半屏', ratio: 0.55 },
  { label: '3/4', ratio: 0.75 },
  { label: '满屏', ratio: 0.95 }
];

const SPEED_OPTIONS: SpeedOption[] = [
  { label: '极慢', sec: 10.0 },
  { label: '较慢', sec: 8.5 },
  { label: '适中', sec: 7.0 },
  { label: '较快', sec: 5.5 },
  { label: '极快', sec: 4.0 }
];

/**
 * 弹幕显示配置面板（按类型屏蔽、显示区域、滚动速度、不透明度、弹幕字号）
 */
@Component
export struct DanmakuConfigPane {
  @Prop bottomInset: number = 16;

  @StorageLink('SETTING_DANMAKU_OPACITY') private opacityVal: number = AppSettingsManager.DEFAULT_DANMAKU_OPACITY;
  @StorageLink('SETTING_DANMAKU_FONT_SIZE') private fontSizeVal: number = AppSettingsManager.DEFAULT_DANMAKU_FONT_SIZE;
  @StorageLink('SETTING_DANMAKU_SPEED') private speedVal: number = AppSettingsManager.DEFAULT_DANMAKU_SPEED;
  @StorageLink('SETTING_DANMAKU_AREA') private areaVal: number = AppSettingsManager.DEFAULT_DANMAKU_AREA;
  @StorageLink('SETTING_DANMAKU_MODES') private modesMask: number = AppSettingsManager.DEFAULT_DANMAKU_MODES;

  private isModeEnabled(mode: number): boolean {
    return (this.modesMask & (1 << mode)) !== 0;
  }

  private toggleMode(mode: number): void {
    const bit = 1 << mode;
    const next = (this.modesMask & bit) !== 0 ? (this.modesMask & ~bit) : (this.modesMask | bit);
    AppSettingsManager.getInstance().setDanmakuModes(next);
  }

  private isNear(a: number, b: number): boolean {
    return Math.abs(a - b) < 0.05;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        // 1. 弹幕类型
        Column({ space: 8 }) {
          Row() {
            Text('弹幕类型')
              .fontSize(12.5)
              .fontColor(AppTheme.TEXT_SECONDARY)
            Blank()
            Text('恢复默认')
              .fontSize(12)
              .fontColor(AppTheme.ACCENT)
              .padding({ left: 6, top: 2, bottom: 2 })
              .onClick(() => {
                AppSettingsManager.getInstance().resetDanmakuConfig();
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            ForEach(MODE_OPTIONS, (opt: ModeOption) => {
              Text(opt.label)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isModeEnabled(opt.mode) ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(34)
                .backgroundColor(this.isModeEnabled(opt.mode) ? AppTheme.ACCENT : AppTheme.BG_CARD)
                .borderRadius(AppTheme.RADIUS_MD)
                .border({
                  width: 0.5,
                  color: this.isModeEnabled(opt.mode) ? AppTheme.ACCENT : AppTheme.BORDER
                })
                .onClick(() => this.toggleMode(opt.mode))
            }, (opt: ModeOption) => `${opt.mode}`)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 2. 显示区域
        Column({ space: 8 }) {
          Text('显示区域')
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_SECONDARY)

          Row({ space: 8 }) {
            ForEach(AREA_OPTIONS, (opt: AreaOption) => {
              Text(opt.label)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isNear(this.areaVal, opt.ratio) ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(34)
                .backgroundColor(this.isNear(this.areaVal, opt.ratio) ? AppTheme.ACCENT : AppTheme.BG_CARD)
                .borderRadius(AppTheme.RADIUS_MD)
                .border({
                  width: 0.5,
                  color: this.isNear(this.areaVal, opt.ratio) ? AppTheme.ACCENT : AppTheme.BORDER
                })
                .onClick(() => AppSettingsManager.getInstance().setDanmakuArea(opt.ratio))
            }, (opt: AreaOption) => opt.label)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 3. 滚动速度
        Column({ space: 8 }) {
          Text('滚动速度')
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_SECONDARY)

          Row({ space: 6 }) {
            ForEach(SPEED_OPTIONS, (opt: SpeedOption) => {
              Text(opt.label)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isNear(this.speedVal, opt.sec) ? '#FFFFFF' : AppTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(34)
                .backgroundColor(this.isNear(this.speedVal, opt.sec) ? AppTheme.ACCENT : AppTheme.BG_CARD)
                .borderRadius(AppTheme.RADIUS_MD)
                .border({
                  width: 0.5,
                  color: this.isNear(this.speedVal, opt.sec) ? AppTheme.ACCENT : AppTheme.BORDER
                })
                .onClick(() => AppSettingsManager.getInstance().setDanmakuSpeed(opt.sec))
            }, (opt: SpeedOption) => opt.label)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 4. 不透明度
        Row({ space: 10 }) {
          Text('不透明度')
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .width(56)

          Slider({
            value: Math.round(this.opacityVal * 100),
            min: 20,
            max: 100,
            step: 5
          })
            .selectedColor(AppTheme.ACCENT)
            .trackColor('rgba(255,255,255,0.16)')
            .blockColor('#FFFFFF')
            .layoutWeight(1)
            .onChange((val: number) => {
              AppSettingsManager.getInstance().setDanmakuOpacity(val / 100);
            })

          Text(`${Math.round(this.opacityVal * 100)}%`)
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .width(38)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 5. 弹幕字号
        Row({ space: 10 }) {
          Text('弹幕字号')
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .width(56)

          Slider({
            value: this.fontSizeVal,
            min: 11,
            max: 20,
            step: 1
          })
            .selectedColor(AppTheme.ACCENT)
            .trackColor('rgba(255,255,255,0.16)')
            .blockColor('#FFFFFF')
            .layoutWeight(1)
            .onChange((val: number) => {
              AppSettingsManager.getInstance().setDanmakuFontSize(val);
            })

          Text(`${Math.round(this.fontSizeVal)}`)
            .fontSize(12.5)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .width(38)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: Math.max(16, this.bottomInset + 8) })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
  }
}
