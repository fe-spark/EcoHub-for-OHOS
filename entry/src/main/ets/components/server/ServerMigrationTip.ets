import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';

const MIGRATION_TIP_ITEMS: string[] = [
  '填写服务主域名，不再使用/api/provide/app订阅地址',
  '各源账号独立，私有站点需单独登录',
  '切源会清缓存，登录后同步收藏与历史'
];

/** 软件源配置页升级迁移说明卡片。 */
@Component
export struct ServerMigrationTip {
  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        AppIcon({
          src: $r('sys.symbol.info_circle'),
          iconSize: 14,
          color: AppTheme.TEXT_MUTED
        })
        Text('升级说明')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.TEXT_SECONDARY)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ bottom: 2 })

      ForEach(MIGRATION_TIP_ITEMS, (item: string) => {
        Row() {
          Text('• ')
            .fontSize(11.5)
            .lineHeight(17)
            .fontColor(AppTheme.TEXT_MUTED)
          Text(item)
            .layoutWeight(1)
            .fontSize(11.5)
            .lineHeight(17)
            .fontColor(AppTheme.TEXT_MUTED)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (item: string) => item)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .margin({ top: 16 })
    .backgroundColor(AppTheme.BG_ELEVATED)
    .borderRadius(AppTheme.RADIUS_LG)
    .border({ width: 0.5, color: AppTheme.BORDER })
  }
}
