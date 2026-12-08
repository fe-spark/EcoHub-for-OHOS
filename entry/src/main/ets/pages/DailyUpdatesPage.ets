import { common } from '@kit.AbilityKit';
import { AppTheme } from '../common/constants/AppTheme';
import { WindowBar } from '../common/utils/WindowBar';
import { DailyUpdatesTab } from './DailyUpdatesTab';

@Entry
@Component
struct DailyUpdatesPage {
  private applyWindowBar(): void {
    WindowBar.apply(this.getUIContext().getHostContext() as common.UIAbilityContext, () => {});
  }

  aboutToAppear(): void {
    this.applyWindowBar();
  }

  onPageShow(): void {
    this.applyWindowBar();
  }

  build() {
    Column() {
      DailyUpdatesTab({ showBack: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.BG)
  }
}
