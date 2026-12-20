import { promptAction } from '@kit.ArkUI';
import { AppTheme } from '../constants/AppTheme';

export class AppToast {
  static show(message: string): void {
    if (!message) {
      return;
    }
    const bottomInset = AppStorage.get<number>('SAFE_INSET_BOTTOM') ?? 0;
    try {
      promptAction.showToast({
        message: message,
        duration: 2500,
        bottom: bottomInset + AppTheme.TAB_HEIGHT + 16
      });
    } catch (_err) {
    }
    const seq = (AppStorage.get<number>('APP_TOAST_SEQ') ?? 0) + 1;
    AppStorage.setOrCreate<string>('APP_TOAST', message);
    AppStorage.setOrCreate<number>('APP_TOAST_SEQ', seq);
  }
}
