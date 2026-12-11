import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Breakpoint } from '../common/utils/Breakpoint';
import { HistoryManager } from '../services/HistoryManager';
import { ServerConfigManager } from '../services/ServerConfigManager';
import { AppSettingsManager } from '../services/AppSettingsManager';
import { ClipboardSniffer } from '../common/utils/ClipboardSniffer';
import { SiteHeartbeat } from '../services/SiteHeartbeat';
import { AppOrientation } from '../common/utils/AppOrientation';
import { WindowBar } from '../common/utils/WindowBar';
import { TelemetryReporter } from '../services/TelemetryReporter';
import { FilmApi } from '../api/FilmApi';
import { BasicConfig } from '../types/FilmModels';


const CUSTOM_FONT_FAMILY: string = 'CalligraphyFont';
const CUSTOM_FONT_RAWFILE: string = 'fonts/CalligraphyFont.ttf';

export default class EntryAbility extends UIAbility {
  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (_e) {
    }
  }

  onForeground(): void {
    if (ServerConfigManager.getInstance().getCachedServerUrl()) {
      SiteHeartbeat.getInstance().start();
    }
    AppOrientation.onForeground(this.context);
    AppStorage.setOrCreate<number>('APP_FOREGROUND_TICK', Date.now());
  }

  onBackground(): void {
    SiteHeartbeat.getInstance().stop();
    AppOrientation.onBackground();
  }

  onDestroy(): void {
    SiteHeartbeat.getInstance().stop();
    AppOrientation.onDestroy();
    TelemetryReporter.getInstance().destroy();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then((win: window.Window) => {
      try {
        win.setWindowLayoutFullScreen(true);
        win.setWindowBackgroundColor('#FF0A0B10');
      } catch (_e) {
      }
    }).catch((_e: Error) => {
    });
    Promise.all([
      ServerConfigManager.getInstance().init(this.context),
      AppSettingsManager.getInstance().init(this.context),
      TelemetryReporter.getInstance().init(this.context),
    ]).then(() => {
      FilmApi.onConfigChange((config: BasicConfig) => {
        TelemetryReporter.getInstance().syncConfig(config.telemetry);
      });
      return HistoryManager.migrateLegacy();
    }).then(() => {
      windowStage.loadContent('pages/SplashPage', (err) => {
        if (err.code) {
          console.error('Failed to load content:', JSON.stringify(err));
          return;
        }
        windowStage.getMainWindow().then((win: window.Window) => {
          AppStorage.setOrCreate('UI_CONTEXT', win.getUIContext());
          try {
            win.getUIContext().getFont().registerFont({
              familyName: CUSTOM_FONT_FAMILY,
              familySrc: $rawfile(CUSTOM_FONT_RAWFILE)
            });
          } catch (_e) {
          }
          try {
            const rect = win.getWindowProperties().windowRect;
            const ui = win.getUIContext();
            Breakpoint.publish(ui.px2vp(rect.width), ui.px2vp(rect.height));
            AppOrientation.init(this.context);
          } catch (_e) {
          }
          WindowBar.apply(this.context);
        });
      });
    }).catch((err: Error) => {
      console.error('Failed to init server config:', JSON.stringify(err));
      windowStage.loadContent('pages/ServerConfigPage', (loadErr) => {
        if (loadErr.code) {
          console.error('Failed to load content:', JSON.stringify(loadErr));
          return;
        }
        AppOrientation.init(this.context);
        WindowBar.apply(this.context);
      });
    });
  }
}
