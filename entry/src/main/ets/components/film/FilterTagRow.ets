import { AppTheme } from '../../common/constants/AppTheme';
import { FilterQueryHelper } from '../../common/utils/FilterQueryHelper';
import { FilterResult } from '../../types/FilmModels';

@Component
export struct FilterTagRow {
  @Prop filterKey: string = '';
  @Prop title: string = '';
  @Prop names: string[] = [];
  @Prop @Watch('onSelectChange') values: string[] = [];
  @Prop @Watch('onSelectChange') selected: string = '';
  onPick?: (key: string, value: string) => void;
  @StorageLink('SAFE_INSET_LEFT') private leftInset: number = 0;
  @StorageLink('SAFE_INSET_RIGHT') private rightInset: number = 0;
  private scroller: Scroller = new Scroller();
  private destroyed: boolean = false;

  aboutToAppear() {
    this.destroyed = false;
    this.jumpSelected(false);
  }

  aboutToDisappear() {
    this.destroyed = true;
  }

  onSelectChange(): void {
    setTimeout(() => {
      if (!this.destroyed) {
        this.jumpSelected(true);
      }
    }, 0);
  }

  private jumpSelected(smooth: boolean): void {
    let idx = -1;
    for (let i = 0; i < this.values.length; i++) {
      if (this.values[i] === this.selected) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      return;
    }
    try {
      this.scroller.scrollToIndex(idx, smooth, ScrollAlign.START);
    } catch (_err) {
    }
  }

  build() {
    if (this.names.length > 0) {
      Row() {
        Text(this.title)
          .width(40)
          .fontSize(13)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .textAlign(TextAlign.Start)
        List({ space: 8, scroller: this.scroller }) {
          ForEach(this.names, (name: string, index: number) => {
            ListItem() {
              Text(name)
                .fontSize(13)
                .fontColor(this.values[index] === this.selected ? AppTheme.TEXT_PRIMARY : AppTheme.TEXT_SECONDARY)
                .height(32)
                .padding({ left: 12, right: 12 })
                .backgroundColor(this.values[index] === this.selected ? AppTheme.ACCENT : AppTheme.BG_CARD)
                .borderRadius(AppTheme.RADIUS_PILL)
                .onClick(() => {
                  if (this.onPick) {
                    this.onPick(this.filterKey, this.values[index] || '');
                  }
                })
            }
          }, (name: string, index: number) => `${this.filterKey}_${index}_${name}_${this.values[index] || ''}_${this.values[index] === this.selected ? '1' : '0'}`)
        }
        .listDirection(Axis.Horizontal)
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .height(32)
        .contentEndOffset(AppTheme.SPACE_LG + this.rightInset)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .scrollBar(BarState.Off)
        .alignListItem(ListItemAlign.Center)
        .onAppear(() => {
          this.jumpSelected(false);
        })
      }
      .width('100%')
      .height(44)
      .justifyContent(FlexAlign.Start)
      .alignItems(VerticalAlign.Center)
      .padding({ left: AppTheme.SPACE_LG + this.leftInset })
    }
  }
}

@Component
export struct FilterBarPanel {
  @Prop pid: string = '';
  @Prop filterResult: FilterResult | null = null;
  @Prop selectedKeys: string[] = [];
  @Prop selectedValues: string[] = [];
  onPick: (key: string, value: string) => void = () => {};

  build() {
    Column() {
      ForEach(FilterQueryHelper.filterKeys(this.filterResult), (key: string) => {
        FilterTagRow({
          filterKey: key,
          title: FilterQueryHelper.titleOf(this.filterResult, key),
          names: FilterQueryHelper.namesOf(this.filterResult, key),
          values: FilterQueryHelper.valuesOf(this.filterResult, key),
          selected: FilterQueryHelper.selectedFor(this.selectedKeys, this.selectedValues, key),
          onPick: (k: string, v: string) => this.onPick(k, v)
        })
      }, (key: string) => `row_${this.pid}_${key}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: AppTheme.SPACE_SM, bottom: AppTheme.SPACE_SM })
    .backgroundColor(AppTheme.BG_ELEVATED)
  }
}
