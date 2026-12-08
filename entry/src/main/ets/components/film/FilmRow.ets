import { CategoryItem, MovieBasicInfo } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { NavUtil } from '../../common/utils/NavUtil';
import { FilmCard } from './FilmCard';
import { AppIcon } from '../common/AppIcon';

interface HotRankEntry {
  film: MovieBasicInfo;
  rank: number;
}

@Component
export struct FilmRow {
  @Prop title: string = '';
  @Prop films: MovieBasicInfo[] = [];
  @Prop hotFilms: MovieBasicInfo[] = [];
  @Prop subCategories: CategoryItem[] = [];
  @Prop moreText: string = '查看全部';
  @Prop pid: number = 0;
  onMore?: () => void;
  onSelectSubCategory?: (cat: CategoryItem) => void;
  @Prop cardWidth: number = 0;
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';
  @State private activeTab: number = 0;

  private visibleSubCategories(): CategoryItem[] {
    return this.subCategories.filter((c: CategoryItem) => c.show !== false);
  }

  private isWide(): boolean {
    return Breakpoint.isWide(this.widthBp);
  }

  private hasMoreAction(): boolean {
    return this.onMore !== undefined || this.pid > 0;
  }

  private openMore(): void {
    if (this.onMore) {
      this.onMore();
    } else if (this.pid > 0) {
      NavUtil.openFilter(this.pid);
    }
  }

  private openSubCategory(cat: CategoryItem): void {
    if (this.onSelectSubCategory) {
      this.onSelectSubCategory(cat);
    } else if (this.pid > 0) {
      NavUtil.openFilter(this.pid, `${cat.id}`);
    }
  }

  private hotEntries(): HotRankEntry[] {
    const cap = Math.min(12, this.hotFilms.length);
    const list: HotRankEntry[] = [];
    for (let i = 0; i < cap; i++) {
      list.push({ film: this.hotFilms[i], rank: i + 1 });
    }
    return list;
  }

  private hotGridCols(): number {
    return (this.widthBp === 'lg' || this.widthBp === 'xl') ? 3 : 2;
  }

  private hotRows(): HotRankEntry[][] {
    const entries = this.hotEntries();
    const cols = this.hotGridCols();
    const rows: HotRankEntry[][] = [];
    for (let i = 0; i < entries.length; i += cols) {
      rows.push(entries.slice(i, i + cols));
    }
    return rows;
  }

  private openFilm(film: MovieBasicInfo): void {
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

  @Builder
  modeSwitchPill() {
    Row({ space: 2 }) {
      Text('推荐')
        .fontSize(11)
        .fontWeight(this.activeTab === 0 ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.activeTab === 0 ? AppTheme.ACCENT : AppTheme.TEXT_MUTED)
        .padding({ left: 9, right: 9, top: 4, bottom: 4 })
        .borderRadius(999)
        .backgroundColor(this.activeTab === 0 ? AppTheme.ACCENT_SOFT : 'transparent')
        .onClick(() => {
          this.activeTab = 0;
        })

      Row({ space: 3 }) {
        AppIcon({
          src: $r('sys.symbol.flame_fill'),
          iconSize: 10,
          color: this.activeTab === 1 ? AppTheme.DANGER : AppTheme.TEXT_MUTED
        })
        Text('热播')
          .fontSize(11)
          .fontWeight(this.activeTab === 1 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.activeTab === 1 ? AppTheme.DANGER : AppTheme.TEXT_MUTED)
      }
      .padding({ left: 8, right: 9, top: 4, bottom: 4 })
      .borderRadius(999)
      .backgroundColor(this.activeTab === 1 ? AppTheme.DANGER_SOFT : 'transparent')
      .onClick(() => {
        this.activeTab = 1;
      })
    }
    .padding(2)
    .backgroundColor('rgba(255, 255, 255, 0.05)')
    .borderRadius(999)
    .border({ width: 0.6, color: 'rgba(255, 255, 255, 0.10)' })
    .margin({ right: this.hasMoreAction() ? 8 : 0 })
  }

  @Builder
  hotRankItem(entry: HotRankEntry) {
    Row({ space: 8 }) {
      Text(`${entry.rank}`)
        .width(20)
        .height(20)
        .textAlign(TextAlign.Center)
        .fontSize(10.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(entry.rank <= 3 ? AppTheme.DANGER : AppTheme.TEXT_SECONDARY)
        .backgroundColor(entry.rank <= 3 ? AppTheme.DANGER_SOFT : 'rgba(255, 255, 255, 0.06)')
        .borderRadius(5)

      Text(entry.film.name)
        .layoutWeight(1)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (entry.film.remarks || entry.film.year) {
        Text(entry.film.remarks || entry.film.year)
          .fontSize(11)
          .fontColor(AppTheme.TEXT_MUTED)
          .maxLines(1)
          .flexShrink(0)
          .constraintSize({ maxWidth: 84 })
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .height(36)
    .padding({ left: 8, right: 8 })
    .borderRadius(8)
    .backgroundColor('rgba(255, 255, 255, 0.03)')
    .onClick(() => this.openFilm(entry.film))
  }

  build() {
    if (this.films.length > 0) {
      Column() {
        // 标题栏：琥珀色指示条 + 标题 + 推荐/热播切换 + 查看全部
        Row() {
          Row({ space: 8 }) {
            Row()
              .width(3.5)
              .height(15)
              .backgroundColor(AppTheme.ACCENT)
              .borderRadius(2)

            Text(this.title)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .onClick(() => {
            if (this.hasMoreAction()) {
              this.openMore();
            }
          })

          if (!this.isWide() && this.hotFilms.length > 0) {
            this.modeSwitchPill()
          }

          if (this.hasMoreAction()) {
            Row({ space: 3 }) {
              Text(this.moreText)
                .fontSize(12)
                .fontColor(AppTheme.TEXT_MUTED)
              AppIcon({
                src: $r('sys.symbol.chevron_right'),
                iconSize: 11,
                color: AppTheme.TEXT_MUTED
              })
            }
            .height(28)
            .padding({ left: AppTheme.SPACE_SM })
            .onClick(() => this.openMore())
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
        .margin({ bottom: this.visibleSubCategories().length > 1 ? 10 : AppTheme.SPACE_MD })

        // 子分类快捷标签行（仅当有效子分类超过 1 个时显示，避免单分类冗余展示）
        if (this.visibleSubCategories().length > 1) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.visibleSubCategories().slice(0, 10), (child: CategoryItem) => {
                Text(child.name)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppTheme.TEXT_SECONDARY)
                  .maxLines(1)
                  .height(26)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(13)
                  .backgroundColor('rgba(255, 255, 255, 0.05)')
                  .border({ width: 0.6, color: 'rgba(255, 255, 255, 0.09)' })
                  .onClick(() => this.openSubCategory(child))
              }, (child: CategoryItem) => `sub_${this.pid}_${child.id}`)
            }
            .justifyContent(FlexAlign.Start)
            .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.Start)
          .width('100%')
          .margin({ bottom: AppTheme.SPACE_MD })
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
        }

        if (!this.isWide() && this.activeTab === 1 && this.hotFilms.length > 0) {
          Column({ space: 6 }) {
            ForEach(this.hotEntries(), (entry: HotRankEntry) => {
              this.hotRankItem(entry)
            }, (entry: HotRankEntry) => `cat_hot_m_${this.pid}_${FormatUtil.filmId(entry.film)}_${entry.rank}`)
          }
          .width('100%')
          .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
        } else {
          Scroll() {
            Row({ space: AppTheme.SPACE_SM }) {
              ForEach(this.films, (film: MovieBasicInfo) => {
                FilmCard({ film: film, cardWidth: this.cardWidth })
              }, (film: MovieBasicInfo) => `${film.id}`)
            }
            .justifyContent(FlexAlign.Start)
            .padding({ left: AppTheme.SPACE_LG + this.leftInset, right: AppTheme.SPACE_LG + this.rightInset })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.Start)
          .width('100%')
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })

          // 宽屏在海报流下方并列展示站内热播榜（双列/三列紧凑排布）
          if (this.isWide() && this.hotFilms.length > 0) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                AppIcon({
                  src: $r('sys.symbol.flame_fill'),
                  iconSize: 13,
                  color: AppTheme.DANGER
                })
                Text(`热播${this.title}`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(AppTheme.TEXT_PRIMARY)
                Row()
                  .layoutWeight(1)
                  .height(0.6)
                  .backgroundColor('rgba(255, 255, 255, 0.08)')
                  .margin({ left: 6 })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column({ space: 6 }) {
                ForEach(this.hotRows(), (row: HotRankEntry[], rowIdx: number) => {
                  Row({ space: 10 }) {
                    ForEach(row, (entry: HotRankEntry) => {
                      Row() {
                        this.hotRankItem(entry)
                      }
                      .layoutWeight(1)
                    }, (entry: HotRankEntry) => `cat_hot_w_${this.pid}_${FormatUtil.filmId(entry.film)}_${entry.rank}`)
                    if (row.length < this.hotGridCols()) {
                      ForEach(Breakpoint.colIds(this.hotGridCols() - row.length), (_n: number, idx: number) => {
                        Blank().layoutWeight(1)
                      }, (_n: number, idx: number) => `hot_pad_${rowIdx}_${idx}`)
                    }
                  }
                  .width('100%')
                }, (_row: HotRankEntry[], rowIdx: number) => `hot_row_${this.pid}_${this.hotGridCols()}_${rowIdx}`)
              }
              .width('100%')
            }
            .width('100%')
            .padding({
              left: AppTheme.SPACE_LG + this.leftInset,
              right: AppTheme.SPACE_LG + this.rightInset,
              top: AppTheme.SPACE_MD
            })
          }
        }
      }
      .width('100%')
      .padding({ top: AppTheme.SPACE_MD, bottom: AppTheme.SPACE_MD })
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(AppTheme.BG_CARD)
      .border({
        width: { top: 0.5, bottom: 0.5 },
        color: 'rgba(255, 255, 255, 0.06)'
      })
      .margin({ bottom: AppTheme.SPACE_SM })
    }
  }
}
