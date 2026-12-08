import { MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { AppIcon } from '../common/AppIcon';
import { FilmCard } from './FilmCard';

@Component
export struct HomeDailyStrip {
  @Prop films: MovieBasicInfo[] = [];
  @Prop allCount: number = 0;
  @Prop batchIndex: number = 0;
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;
  onNextBatch?: () => void;
  onMore?: () => void;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';

  build() {
    if (this.films.length > 0) {
      Column() {
        Row() {
          Row({ space: 6 }) {
            AppIcon({ src: $r('sys.symbol.clock_fill'), iconSize: 15, color: AppTheme.ACCENT })
            Text('今日更新')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)

            if (this.allCount > 8 && this.onNextBatch) {
              Row({ space: 4 }) {
                AppIcon({ src: $r('sys.symbol.arrow_counterclockwise'), iconSize: 12, color: AppTheme.TEXT_SECONDARY })
                Text('换一批').fontSize(12).fontColor(AppTheme.TEXT_SECONDARY)
              }
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .margin({ left: 6 })
              .borderRadius(999)
              .backgroundColor('rgba(255, 255, 255, 0.06)')
              .onClick(() => {
                if (this.onNextBatch) {
                  this.onNextBatch();
                }
              })
            }
          }
          .layoutWeight(1)

          if (this.onMore) {
            Row({ space: 2 }) {
              Text('全部').fontSize(12).fontColor(AppTheme.TEXT_MUTED)
              AppIcon({ src: $r('sys.symbol.chevron_right'), iconSize: 11, color: AppTheme.TEXT_MUTED })
            }
            .height(28)
            .onClick(() => {
              if (this.onMore) {
                this.onMore();
              }
            })
          }
        }
        .width('100%')
        .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
        .margin({ bottom: AppTheme.SPACE_SM })

        Scroll() {
          Row({ space: AppTheme.SPACE_SM }) {
            ForEach(this.films, (film: MovieBasicInfo) => {
              FilmCard({ film: film, cardWidth: Breakpoint.cardWidth(this.widthBp) })
            }, (film: MovieBasicInfo) => `rec_daily_${film.id}_${this.batchIndex}`)
          }
          .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Start)
        .width('100%')
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      }
      .width('100%')
      .margin({ bottom: AppTheme.SPACE_MD })
    }
  }
}
