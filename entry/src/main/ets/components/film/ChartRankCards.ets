import { MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { NavUtil } from '../../common/utils/NavUtil';

const GOLD_TEXT: string = '#FFD666';
const SILVER_COLOR: string = '#CBD5E1';
const BRONZE_TEXT: string = '#FDBA74';

function podiumPrimaryColor(rank: number): string {
  if (rank === 1) {
    return GOLD_TEXT;
  }
  if (rank === 2) {
    return SILVER_COLOR;
  }
  return BRONZE_TEXT;
}

function podiumBorderColor(rank: number): string {
  if (rank === 1) {
    return 'rgba(250, 173, 20, 0.42)';
  }
  if (rank === 2) {
    return 'rgba(203, 213, 225, 0.28)';
  }
  return 'rgba(217, 119, 69, 0.30)';
}

function podiumTintColor(rank: number): string {
  if (rank === 1) {
    return 'rgba(250, 173, 20, 0.14)';
  }
  if (rank === 2) {
    return 'rgba(203, 213, 225, 0.10)';
  }
  return 'rgba(217, 119, 69, 0.12)';
}

function initialChar(name: string): string {
  const raw = (name || '').trim();
  return raw ? raw.charAt(0).toUpperCase() : '影';
}

function metaLabel(film: MovieBasicInfo, fallback: string): string {
  const text = FormatUtil.joinMeta([film.year, film.area, film.cName]);
  return text || fallback;
}

function openFilmPlay(film: MovieBasicInfo): void {
  NavUtil.openPlay(
    FormatUtil.filmId(film),
    film.sourceId,
    undefined,
    undefined,
    film.sourceMid > 0 ? `${film.sourceMid}` : '',
    undefined,
    film.name
  );
}

@Component
struct ChartPosterBox {
  @Prop film: MovieBasicInfo;
  @Prop boxWidth: number = 44;
  @Prop boxHeight: number = 60;
  @Prop radius: number = 8;
  @Prop fallbackFontSize: number = 15;
  @State private broken: boolean = false;

  private posterUrl(): string {
    return FormatUtil.poster(this.film);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.broken || !this.posterUrl()) {
        Text(initialChar(this.film.name))
          .fontSize(this.fallbackFontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor('rgba(255, 255, 255, 0.80)')
      } else {
        Image(this.posterUrl())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .syncLoad(false)
          .onError(() => {
            this.broken = true;
          })
      }
    }
    .width(this.boxWidth)
    .height(this.boxHeight)
    .clip(true)
    .borderRadius(this.radius)
    .backgroundColor('rgba(255, 255, 255, 0.06)')
    .border({ width: 0.6, color: 'rgba(255, 255, 255, 0.10)' })
  }
}

@Component
export struct ChartHeroTopCard {
  @Prop film: MovieBasicInfo;
  @Prop rank: number = 1;
  @Prop fallbackMeta: string = '热播精选';

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Text(`${this.rank}`)
        .fontSize(72)
        .fontWeight(FontWeight.Bolder)
        .fontStyle(FontStyle.Italic)
        .lineHeight(64)
        .fontColor('rgba(250, 173, 20, 0.10)')
        .margin({ right: 10, bottom: -6 })
        .hitTestBehavior(HitTestMode.Transparent)

      Row({ space: 12 }) {
        ChartPosterBox({
          film: this.film,
          boxWidth: 80,
          boxHeight: 110,
          radius: 10,
          fallbackFontSize: 22
        })

        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(`TOP ${this.rank}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bolder)
              .fontColor('#1A1200')
              .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
              .borderRadius(999)
              .backgroundColor(GOLD_TEXT)

            if (this.film.doubanScore) {
              Text(`★ ${this.film.doubanScore}`)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFC53D')
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor('rgba(250, 173, 20, 0.14)')
                .border({ width: 0.6, color: 'rgba(250, 173, 20, 0.36)' })
            }
          }

          Text(this.film.name)
            .width('100%')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.TEXT_PRIMARY)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text(metaLabel(this.film, this.fallbackMeta))
            .width('100%')
            .fontSize(12)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (FormatUtil.remarks(this.film.remarks)) {
            Text(FormatUtil.remarks(this.film.remarks))
              .fontSize(11)
              .fontColor('rgba(255, 255, 255, 0.78)')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
              .borderRadius(6)
              .backgroundColor('rgba(255, 255, 255, 0.08)')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding(12)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .clip(true)
    .borderRadius(14)
    .linearGradient({
      angle: 135,
      colors: [['rgba(250, 173, 20, 0.16)', 0], ['rgba(22, 24, 34, 0.96)', 0.68], ['rgba(18, 19, 27, 0.98)', 1]]
    })
    .border({ width: 0.8, color: podiumBorderColor(this.rank) })
    .onClick(() => {
      openFilmPlay(this.film);
    })
  }
}

@Component
export struct ChartPodiumCard {
  @Prop film: MovieBasicInfo;
  @Prop rank: number = 2;
  @Prop fallbackMeta: string = '热播精选';
  @Prop compact: boolean = false;

  build() {
    Row({ space: this.compact ? 9 : 11 }) {
      ChartPosterBox({
        film: this.film,
        boxWidth: this.compact ? 52 : 66,
        boxHeight: this.compact ? 72 : 92,
        radius: 8,
        fallbackFontSize: this.compact ? 16 : 19
      })

      Column({ space: 4 }) {
        Row({ space: 5 }) {
          Text(`TOP ${this.rank}`)
            .fontSize(10)
            .fontWeight(FontWeight.Bolder)
            .fontColor(this.rank === 1 ? '#1A1200' : podiumPrimaryColor(this.rank))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(999)
            .backgroundColor(this.rank === 1 ? GOLD_TEXT : podiumTintColor(this.rank))
            .border({
              width: this.rank === 1 ? 0 : 0.6,
              color: this.rank === 1 ? 'transparent' : podiumBorderColor(this.rank)
            })

          if (this.film.doubanScore) {
            Text(`★ ${this.film.doubanScore}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFC53D')
              .maxLines(1)
          }
        }

        Text(this.film.name)
          .width('100%')
          .fontSize(this.compact ? 13 : 14)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(metaLabel(this.film, this.fallbackMeta))
          .width('100%')
          .fontSize(11)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (!this.compact && FormatUtil.remarks(this.film.remarks)) {
          Text(FormatUtil.remarks(this.film.remarks))
            .width('100%')
            .fontSize(10.5)
            .fontColor(AppTheme.TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(this.compact ? 9 : 11)
    .borderRadius(12)
    .backgroundColor(this.rank === 1 ? 'rgba(250, 173, 20, 0.08)' : 'rgba(255, 255, 255, 0.045)')
    .border({ width: 0.7, color: podiumBorderColor(this.rank) })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      openFilmPlay(this.film);
    })
  }
}

@Component
export struct ChartCompactRankRow {
  @Prop film: MovieBasicInfo;
  @Prop rank: number = 4;
  @Prop fallbackMeta: string = '热播精选';

  build() {
    Row({ space: 10 }) {
      Text(`${this.rank}`)
        .width(26)
        .textAlign(TextAlign.Center)
        .fontSize(14.5)
        .fontWeight(FontWeight.Bold)
        .fontColor('#94A3B8')
        .maxLines(1)

      ChartPosterBox({
        film: this.film,
        boxWidth: 44,
        boxHeight: 60,
        radius: 7,
        fallbackFontSize: 15
      })

      Column({ space: 3 }) {
        Text(this.film.name)
          .width('100%')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 6 }) {
          if (this.film.doubanScore) {
            Text(`★ ${this.film.doubanScore}`)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFC53D')
              .flexShrink(0)
          }
          Text(metaLabel(this.film, this.fallbackMeta))
            .layoutWeight(1)
            .fontSize(11.5)
            .fontColor(AppTheme.TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (FormatUtil.remarks(this.film.remarks)) {
          Text(FormatUtil.remarks(this.film.remarks))
            .width('100%')
            .fontSize(10.5)
            .fontColor(AppTheme.TEXT_MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 8, right: 12, top: 7, bottom: 7 })
    .borderRadius(11)
    .backgroundColor('rgba(255, 255, 255, 0.035)')
    .border({ width: 0.6, color: 'rgba(255, 255, 255, 0.08)' })
    .onClick(() => {
      openFilmPlay(this.film);
    })
  }
}
