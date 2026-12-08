import { common } from '@kit.AbilityKit';
import { AppTheme } from '../common/constants/AppTheme';
import { NavUtil } from '../common/utils/NavUtil';
import { WindowBar } from '../common/utils/WindowBar';
import { FavoriteManager } from '../services/FavoriteManager';
import { CategoryFilterPane } from '../components/film/CategoryFilterPane';

@Entry
@Component
struct FilterPage {
  @State private pid: string = '';
  @State private category: string = '';
  @State private sort: string = '';
  @State private topInset: number = 0;
  @State private bottomInset: number = 16;
  @State private leftInset: number = 0;
  @State private rightInset: number = 0;

  private applyWindowBar(): void {
    WindowBar.apply(this.getUIContext().getHostContext() as common.UIAbilityContext, (top: number, bottom: number, left: number, right: number) => {
      this.topInset = top;
      this.bottomInset = bottom;
      this.leftInset = left;
      this.rightInset = right;
    });
  }

  aboutToAppear(): void {
    this.applyWindowBar();
    FavoriteManager.preload();
    const params = this.getUIContext().getRouter().getParams() as Object;
    this.pid = NavUtil.param(params, 'Pid');
    this.category = NavUtil.param(params, 'Category');
    this.sort = NavUtil.param(params, 'Sort');
  }

  onPageShow(): void {
    this.applyWindowBar();
    FavoriteManager.preload();
  }

  build() {
    Column() {
      CategoryFilterPane({
        pid: this.pid,
        initialCategory: this.category,
        initialSort: this.sort,
        embedded: false,
        onBack: () => {
          try {
            this.getUIContext().getRouter().back();
          } catch (_e) {}
        }
      })
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.topInset,
      bottom: this.bottomInset,
      left: this.leftInset,
      right: this.rightInset
    })
    .backgroundColor(AppTheme.BG)
  }
}
