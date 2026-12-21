import { MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { AppIcon } from '../common/AppIcon';
import { FilmCard } from './FilmCard';

/**
 * 播放页相关推荐网格区块（对齐 Android `PlayRelatedSection`）
 */
@Component
export struct PlayRelatedSection {
  @Prop filmId: string = '';
  @Prop related: MovieBasicInfo[] = [];
  @Prop relateLoading: boolean = false;
  @Prop relatedTitle: string = '相关推荐';
  @Prop isSplit: boolean = false;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  onOpenRelated?: (film: MovieBasicInfo) => void;
  onViewAllRelated?: () => void;

  private relatedCols(): number {
    return this.isSplit ? 3 : Breakpoint.gridCols(this.widthBp);
  }

  private relatedRowIds(cols: number): number[] {
    return Array.from({ length: Math.ceil(this.related.length / cols) }, (_v: Object, i: number) => i);
  }

  private relatedColIds(cols: number): number[] {
    return Array.from({ length: cols }, (_v: Object, i: number) => i);
  }

  @Builder
  relatedCell(idx: number) {
    if (idx < this.related.length) {
      Column() {
        FilmCard({
          film: this.related[idx],
          onClickCard: (clicked: MovieBasicInfo) => {
            if (this.onOpenRelated) {
              this.onOpenRelated(clicked);
            }
          }
        }).width('100%')
      }.layoutWeight(1)
    } else {
      Column().layoutWeight(1)
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.relatedTitle)
          .fontSize(AppTheme.FONT_MD)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .layoutWeight(1)

        if (this.isSplit && this.onViewAllRelated && this.related.length > 0) {
          Row({ space: 2 }) {
            Text('全部')
              .fontSize(AppTheme.FONT_SM)
              .fontColor(AppTheme.TEXT_MUTED)
            AppIcon({
              src: $r('sys.symbol.chevron_right'),
              iconSize: 11,
              color: AppTheme.TEXT_MUTED
            })
          }
          .padding({ left: 8, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onViewAllRelated) {
              this.onViewAllRelated();
            }
          })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 10 })

      if (this.relateLoading && this.related.length === 0) {
        Row() {
          LoadingProgress().width(18).height(18).color(AppTheme.ACCENT)
          Text('加载中...')
            .fontSize(AppTheme.FONT_SM)
            .fontColor(AppTheme.TEXT_MUTED)
            .margin({ left: 8 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 12, bottom: 18 })
      } else {
        Column({ space: 12 }) {
          ForEach(this.relatedRowIds(this.relatedCols()), (row: number) => {
            Row({ space: 8 }) {
              ForEach(this.relatedColIds(this.relatedCols()), (col: number) => {
                this.relatedCell(row * this.relatedCols() + col)
              }, (col: number) => `rel_cell_${this.filmId}_${this.relatedCols()}_${row}_${col}`)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (row: number) => `rel_row_${this.filmId}_${this.relatedCols()}_${row}`)
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 16 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 4 })
  }
}
