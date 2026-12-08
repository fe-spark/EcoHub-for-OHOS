import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';
import { MovieBasicInfo } from '../../types/FilmModels';
import { AppIcon } from '../common/AppIcon';
import { BackIcon } from '../common/BackIcon';
import { EmptyState } from '../common/EmptyState';
import { FilmCard } from './FilmCard';

export interface FilterSelectedTag {
  key: string;
  label: string;
}

@Component
export struct FilterNavHeader {
  @Prop total: number = 0;
  @Prop tags: FilterSelectedTag[] = [];
  @Prop topInset: number = 0;
  @Prop showBack: boolean = true;
  @Prop showTotal: boolean = true;
  @Prop showReset: boolean = false;
  onBack: () => void = () => {};
  onReset: () => void = () => {};
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  build() {
    Row() {
      if (this.showBack) {
        Row() {
          BackIcon({ color: AppTheme.TEXT_PRIMARY, iconSize: 24 })
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.onBack();
        })
      }

      List({ space: AppTheme.SPACE_SM }) {
        ForEach(this.tags, (tag: FilterSelectedTag) => {
          ListItem() {
            Text(tag.label)
              .fontSize(12)
              .fontColor(AppTheme.ACCENT)
              .height(28)
              .padding({ left: AppTheme.SPACE_MD, right: AppTheme.SPACE_MD })
              .backgroundColor(Color.Transparent)
              .border({ width: 1, color: AppTheme.ACCENT })
              .borderRadius(AppTheme.RADIUS_PILL)
          }
        }, (tag: FilterSelectedTag) => `nav_tag_${tag.key}_${tag.label}`)
      }
      .listDirection(Axis.Horizontal)
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .height(28)
      .contentEndOffset(AppTheme.SPACE_SM)
      .scrollBar(BarState.Off)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
      .alignListItem(ListItemAlign.Center)
      .margin({ left: this.showBack ? AppTheme.SPACE_XS : 0 })

      if (this.showReset) {
        Row({ space: 4 }) {
          AppIcon({ src: $r('sys.symbol.arrow_counterclockwise'), iconSize: 13, color: AppTheme.TEXT_MUTED })
          Text('重置')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.TEXT_SECONDARY)
        }
        .height(32)
        .padding({ left: 10, right: 2 })
        .margin({ left: AppTheme.SPACE_SM })
        .onClick(() => {
          this.onReset();
        })
      }

      if (this.showTotal && this.total > 0) {
        Text(`共 ${this.total} 部`)
          .fontSize(12)
          .fontColor(AppTheme.TEXT_MUTED)
          .margin({ left: AppTheme.SPACE_SM })
      }
    }
    .width('100%')
    .height((this.showBack ? 48 : 46) + this.topInset)
    .padding({
      top: this.topInset,
      left: (this.showBack ? AppTheme.SPACE_SM : AppTheme.SPACE_LG) + this.leftInset,
      right: AppTheme.SPACE_LG + this.rightInset
    })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(AppTheme.BG)
  }
}

@Component
export struct FilterErrorStateView {
  @Prop errorText: string = '';
  onSwitchSource: () => void = () => {};
  onRetry: () => void = () => {};

  @Builder
  actionPill(icon: Resource, label: string, bg: string, action: () => void) {
    Button() {
      Row() {
        AppIcon({ src: icon, iconSize: 15, color: AppTheme.TEXT_PRIMARY })
        Text(label).fontSize(13).fontWeight(FontWeight.Medium).fontColor(AppTheme.TEXT_PRIMARY).margin({ left: 6 })
      }
    }
    .width(148)
    .height(38)
    .backgroundColor(bg)
    .borderRadius(AppTheme.RADIUS_PILL)
    .onClick(action)
  }

  build() {
    EmptyState({ title: '加载失败', subtitle: this.errorText, icon: $r('sys.symbol.info_circle') }) {
      Column({ space: 12 }) {
        this.actionPill($r('sys.symbol.link'), '更换软件源', AppTheme.ACCENT, () => {
          this.onSwitchSource();
        })
        this.actionPill($r('sys.symbol.arrow_counterclockwise'), '刷新', AppTheme.BG_CARD, () => {
          this.onRetry();
        })
      }
      .margin({ top: 16 })
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }
}

@Component
export struct FilterFilmRow {
  @Prop rowFilms: MovieBasicInfo[] = [];
  @Prop cols: number = 3;
  @Prop rowIndex: number = 0;
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;

  build() {
    Row({ space: AppTheme.SPACE_SM }) {
      ForEach(Breakpoint.colIds(this.cols), (col: number) => {
        if (col < this.rowFilms.length) {
          FilmCard({ film: this.rowFilms[col] })
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
        } else {
          Column().layoutWeight(1).constraintSize({ minWidth: 0 })
        }
      }, (col: number) => `film_col_${this.cols}_${this.rowIndex}_${col}_${col < this.rowFilms.length ? this.rowFilms[col].id : 0}`)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({
      left: AppTheme.SPACE_MD + this.leftInset,
      right: AppTheme.SPACE_MD + this.rightInset,
      bottom: AppTheme.SPACE_MD
    })
  }
}
