import { HomeSection } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { Breakpoint } from '../../common/utils/Breakpoint';

const CAT_FONT: string = 'CalligraphyFont';
const CAT_ICON_BG: string = 'rgba(250, 140, 22, 0.12)';
const CAT_ICON_BORDER: string = 'rgba(250, 140, 22, 0.28)';
const CAT_CHIP_BORDER: string = 'rgba(255, 255, 255, 0.10)';

@Component
export struct HomeCategoryCapsules {
  @Prop sections: HomeSection[] = [];
  @Prop reloadToken: number = 0;
  @Prop leftInset: number = 0;
  @Prop rightInset: number = 0;
  onSelect?: (pid: number) => void;
  @StorageLink('WIDTH_BP') private widthBp: string = 'sm';

  private isWide(): boolean {
    return Breakpoint.isWide(this.widthBp);
  }

  private categoryGlyph(name: string): string {
    const text = (name || '').trim();
    if (!text) {
      return '';
    }
    const chars = Array.from(text);
    return chars.length > 0 ? chars[0] : '';
  }

  @Builder
  capsuleItem(section: HomeSection) {
    Row({ space: this.isWide() ? 6 : (AppTheme.SPACE_SM - 2) }) {
      if (this.categoryGlyph(section.nav.name)) {
        Row() {
          Text(this.categoryGlyph(section.nav.name))
            .fontFamily(CAT_FONT)
            .fontSize(this.isWide() ? 11 : 10)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.ACCENT)
        }
        .width(this.isWide() ? 19 : 17).height(this.isWide() ? 19 : 17)
        .justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
        .borderRadius(this.isWide() ? 9.5 : 8.5)
        .backgroundColor(this.isWide() ? 'rgba(250, 140, 22, 0.14)' : CAT_ICON_BG)
        .border({ width: this.isWide() ? 0.7 : 0.6, color: this.isWide() ? 'rgba(250, 140, 22, 0.32)' : CAT_ICON_BORDER })
        .clip(true)
      }
      Text(section.nav.name)
        .fontSize(this.isWide() ? 13.5 : 13)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.TEXT_PRIMARY)
        .maxLines(1)
    }
    .height(this.isWide() ? 35 : 32)
    .padding({ left: this.isWide() ? 8 : (AppTheme.SPACE_SM - 2), right: this.isWide() ? 13 : (AppTheme.SPACE_MD - 1) })
    .justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
    .backgroundColor(this.isWide() ? 'rgba(255, 255, 255, 0.08)' : 'rgba(255, 255, 255, 0.05)')
    .borderRadius(AppTheme.RADIUS_PILL)
    .border({ width: 0.8, color: this.isWide() ? 'rgba(255, 255, 255, 0.12)' : CAT_CHIP_BORDER })
    .onClick(() => {
      if (this.onSelect) {
        this.onSelect(section.nav.id);
      }
    })
  }

  build() {
    if (this.sections.length > 0) {
      Column() {
        Scroll() {
          Row({ space: this.isWide() ? 8 : AppTheme.SPACE_SM }) {
            ForEach(this.sections, (section: HomeSection) => {
              this.capsuleItem(section)
            }, (section: HomeSection) => `cat_${section.nav.id}_${this.reloadToken}`)
          }
          .padding({
            left: AppTheme.SPACE_LG + this.leftInset,
            right: AppTheme.SPACE_LG + this.rightInset
          })
          .justifyContent(FlexAlign.Start)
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
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ bottom: this.isWide() ? 14 : AppTheme.SPACE_LG })
    }
  }
}
