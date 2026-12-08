import { MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { NavUtil } from '../../common/utils/NavUtil';
import { AppIcon } from '../common/AppIcon';
import { ChartCompactRankRow, ChartHeroTopCard, ChartPodiumCard } from './ChartRankCards';

interface RankedEntry {
  film: MovieBasicInfo;
  rank: number;
}

const GOLD_COLOR: string = '#FAAD14';

function resolveRank(film: MovieBasicInfo, index: number): number {
  return (film.rank && film.rank > 0) ? film.rank : (index + 1);
}

@Component
export struct ChartLeaderboard {
  @Prop title: string = '';
  @Prop badgeText: string = '站内热播';
  @Prop isHotStyle: boolean = true;
  @Prop pid: number = 0;
  @Prop films: MovieBasicInfo[] = [];
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;
  @Prop reloadToken: number = 0;
  onOpenLibrary?: (pid: number) => void;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @StorageLink('WINDOW_WIDTH') private windowWidth: number = 360;

  private isWide(): boolean {
    return Breakpoint.isWide(this.widthBp);
  }

  private accentColor(): string {
    return this.isHotStyle ? AppTheme.DANGER : GOLD_COLOR;
  }

  private accentSoft(): string {
    return this.isHotStyle ? AppTheme.DANGER_SOFT : 'rgba(250, 173, 20, 0.14)';
  }

  private accentBorder(): string {
    return this.isHotStyle ? 'rgba(255, 77, 79, 0.32)' : 'rgba(250, 173, 20, 0.34)';
  }

  private allEntries(): RankedEntry[] {
    const out: RankedEntry[] = [];
    for (let i = 0; i < this.films.length; i++) {
      const film = this.films[i];
      out.push({ film: film, rank: resolveRank(film, i) });
    }
    return out;
  }

  private topEntries(): RankedEntry[] {
    return this.allEntries().slice(0, 3);
  }

  private restEntries(): RankedEntry[] {
    return this.allEntries().slice(3);
  }

  private restCols(): number {
    if (this.windowWidth >= 1000) {
      return 3;
    }
    return this.isWide() ? 2 : 1;
  }

  private restRows(): RankedEntry[][] {
    const entries = this.restEntries();
    const cols = this.restCols();
    const rows: RankedEntry[][] = [];
    for (let i = 0; i < entries.length; i += cols) {
      rows.push(entries.slice(i, i + cols));
    }
    return rows;
  }

  build() {
    if (this.films.length > 0) {
      Column({ space: 12 }) {
        // 1. 当前榜单摘要横幅
        Row({ space: 10 }) {
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              AppIcon({
                src: $r('sys.symbol.flame_fill'),
                iconSize: 17,
                color: this.accentColor()
              })
              Text(this.title)
                .fontSize(17.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.TEXT_PRIMARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '62%' })

              Text(this.badgeText)
                .fontSize(10.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.accentColor())
                .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
                .borderRadius(999)
                .backgroundColor(this.accentSoft())
                .border({ width: 0.6, color: this.accentBorder() })
            }
            .alignItems(VerticalAlign.Center)

            Text(`共 ${this.films.length} 部作品上榜`)
              .fontSize(11.5)
              .fontColor(AppTheme.TEXT_MUTED)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.pid > 0) {
            Row({ space: 2 }) {
              Text('进片库')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(AppTheme.TEXT_SECONDARY)
              AppIcon({ src: $r('sys.symbol.chevron_right'), iconSize: 12, color: AppTheme.TEXT_MUTED })
            }
            .height(32)
            .padding({ left: 8, right: 2 })
            .onClick(() => {
              if (this.onOpenLibrary) {
                this.onOpenLibrary(this.pid);
              } else {
                NavUtil.openFilter(this.pid);
              }
            })
          }
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .borderRadius(14)
        .linearGradient({
          angle: 145,
          colors: [
            [this.isHotStyle ? 'rgba(255, 77, 79, 0.10)' : 'rgba(250, 173, 20, 0.10)', 0],
            ['rgba(255, 255, 255, 0.03)', 1]
          ]
        })
        .border({ width: 0.7, color: 'rgba(255, 255, 255, 0.09)' })

        // 2. Top 3 视觉突出区
        if (this.isWide()) {
          Row({ space: 12 }) {
            ForEach(this.topEntries(), (entry: RankedEntry) => {
              Row() {
                ChartPodiumCard({
                  film: entry.film,
                  rank: entry.rank,
                  fallbackMeta: this.isHotStyle ? '站内热映' : '口碑佳作',
                  compact: false
                })
              }
              .layoutWeight(1)
            }, (entry: RankedEntry) => `wide_top_${this.pid}_${FormatUtil.filmId(entry.film)}_${entry.rank}_${this.reloadToken}`)

            if (this.topEntries().length < 3) {
              ForEach(Breakpoint.colIds(3 - this.topEntries().length), (_n: number, padIdx: number) => {
                Blank().layoutWeight(1)
              }, (_n: number, padIdx: number) => `wide_top_pad_${padIdx}`)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          if (this.topEntries().length > 0) {
            ChartHeroTopCard({
              film: this.topEntries()[0].film,
              rank: this.topEntries()[0].rank,
              fallbackMeta: this.isHotStyle ? '站内热映' : '口碑佳作'
            })
          }
          if (this.topEntries().length > 1) {
            Row({ space: 10 }) {
              ForEach(this.topEntries().slice(1), (entry: RankedEntry) => {
                Row() {
                  ChartPodiumCard({
                    film: entry.film,
                    rank: entry.rank,
                    fallbackMeta: this.isHotStyle ? '站内热映' : '口碑佳作',
                    compact: true
                  })
                }
                .layoutWeight(1)
              }, (entry: RankedEntry) => `mob_top_${this.pid}_${FormatUtil.filmId(entry.film)}_${entry.rank}_${this.reloadToken}`)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }
        }

        // 3. No.4 及以后紧凑统一排版
        if (this.restEntries().length > 0) {
          Column({ space: 8 }) {
            Text('其余上榜')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppTheme.TEXT_MUTED)
              .padding({ left: 2, top: 2 })

            ForEach(this.restRows(), (row: RankedEntry[], rowIdx: number) => {
              Row({ space: 10 }) {
                ForEach(row, (entry: RankedEntry, colIdx: number) => {
                  Row() {
                    ChartCompactRankRow({
                      film: entry.film,
                      rank: entry.rank,
                      fallbackMeta: this.isHotStyle ? '站内热映' : '口碑佳作'
                    })
                  }
                  .layoutWeight(1)
                }, (entry: RankedEntry, colIdx: number) => `rest_${this.pid}_${FormatUtil.filmId(entry.film)}_${entry.rank}_${colIdx}_${this.reloadToken}`)

                if (row.length < this.restCols()) {
                  ForEach(Breakpoint.colIds(this.restCols() - row.length), (_n: number, padIdx: number) => {
                    Blank().layoutWeight(1)
                  }, (_n: number, padIdx: number) => `rest_pad_${rowIdx}_${padIdx}`)
                }
              }
              .width('100%')
            }, (_row: RankedEntry[], rowIdx: number) => `rest_row_${this.pid}_${this.restCols()}_${rowIdx}_${this.reloadToken}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .padding({
        left: AppTheme.SPACE_LG + this.leftInset,
        right: AppTheme.SPACE_LG + this.rightInset,
        top: AppTheme.SPACE_XS,
        bottom: AppTheme.SPACE_LG
      })
      .alignItems(HorizontalAlign.Start)
    }
  }
}
