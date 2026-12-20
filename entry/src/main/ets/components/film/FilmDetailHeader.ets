import { FavoriteItem, MovieDescriptor } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';
import { FilmDetailDialog } from '../dialogs/FilmDetailDialog';
import { FavoriteManager } from '../../services/FavoriteManager';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { AppToast } from '../../common/utils/AppToast';
import { DanmakuStatusDot, DanmakuStatusTone } from '../../modules/player/DanmakuStatus';

@Component
struct DetailActionBtn {
  @Prop icon: Resource = $r('sys.symbol.film');
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop canTap: boolean = true;
  @Prop statusTone: string = DanmakuStatusTone.NONE;
  @Prop statusSuffix: string = '';
  onTap?: () => void;

  private superscriptColor(): string {
    if (this.statusTone === DanmakuStatusTone.ERROR) {
      return '#FF7875';
    }
    if (this.statusTone === DanmakuStatusTone.WARN) {
      return '#FFD666';
    }
    return this.active ? 'rgba(250, 140, 22, 0.80)' : AppTheme.TEXT_MUTED;
  }

  build() {
    Row() {
      if (this.statusTone !== DanmakuStatusTone.NONE) {
        DanmakuStatusDot({ tone: this.statusTone })
          .margin({ right: 5 })
          .flexShrink(0)
      }
      AppIcon({
        src: this.icon,
        iconSize: 16,
        color: this.active ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY
      })
      Text(this.label)
        .fontSize(12.5)
        .fontWeight(this.active ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.active ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
        .margin({ left: 4 })
      if (this.statusSuffix !== '') {
        Text(this.statusSuffix)
          .fontSize(AppTheme.FONT_2XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.superscriptColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
          .margin({ left: 2, bottom: 7 })
      }
    }
    .layoutWeight(1)
    .height(36)
    .padding({ left: 6, right: 6 })
    .margin({ left: 3, right: 3 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.active ? AppTheme.ACCENT_SOFT : AppTheme.BG_CARD)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: 0.5,
      color: this.active ? 'rgba(250, 140, 22, 0.35)' : AppTheme.BORDER
    })
    .opacity(this.canTap ? 1 : 0.4)
    .onClick(() => {
      if (this.canTap && this.onTap) {
        this.onTap();
      }
    })
  }
}

@Component
export struct FilmDetailHeader {
  @Prop @Watch('syncFavState') filmId: string = '';
  @Prop picture: string = '';
  @Prop name: string = '';
  @Prop subTitle: string = '';
  @Prop actor: string = '';
  @Prop sourceName: string = '';
  @Prop @Watch('onDataChange') plot: string = '';
  @Prop @Watch('onDataChange') descriptor: MovieDescriptor | null = null;
  @Prop canDanmaku: boolean = false;
  @Prop danmakuEnabled: boolean = true;
  @Prop danmakuStatusTone: string = DanmakuStatusTone.NONE;
  @Prop danmakuShortLabel: string = '';
  @Prop canCast: boolean = false;
  @Prop isCasting: boolean = false;
  onToggleDanmaku?: () => void;
  onCast?: () => void;
  @State private isFav: boolean = false;
  @State private canFavorite: boolean = false;
  @State private cleanPlot: string = '';
  @State private scoreText: string = '';
  private detailDialog: CustomDialogController | null = null;
  private favChangeCb: () => void = () => {};

  aboutToAppear(): void {
    this.syncDerivedState();
    this.syncFavState();
    this.favChangeCb = () => { this.syncFavState(); };
    FavoriteManager.onFavoriteChange(this.favChangeCb);
  }

  aboutToDisappear(): void {
    if (this.detailDialog) {
      this.detailDialog.close();
      this.detailDialog = null;
    }
    FavoriteManager.offFavoriteChange(this.favChangeCb);
  }

  private openDetailDialog(): void {
    if (this.detailDialog) {
      this.detailDialog.close();
      this.detailDialog = null;
    }
    this.detailDialog = new CustomDialogController({
      builder: FilmDetailDialog({
        name: this.name,
        scoreText: this.scoreText,
        sourceName: this.sourceName,
        tags: this.metaTagsList(),
        director: this.directorText(),
        actor: this.actorText(),
        plot: this.cleanPlot
      }),
      autoCancel: true,
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      backgroundColor: Color.Transparent,
      maskColor: 'rgba(0, 0, 0, 0.65)',
      cancel: () => {
        this.detailDialog = null;
      }
    });
    this.detailDialog.open();
  }

  onDataChange(): void {
    this.syncDerivedState();
  }

  private syncDerivedState(): void {
    const raw = this.plot || this.descriptor?.content || this.descriptor?.blurb || '';
    this.cleanPlot = FormatUtil.cleanPlot(raw);

    const s = this.descriptor?.dbScore ? this.descriptor.dbScore.trim() : '';
    this.scoreText = (!s || s === '0' || s === '0.0') ? '' : s;
  }

  private metaTagsList(): string[] {
    const tags: string[] = [];
    if (this.descriptor?.year && this.descriptor.year.trim()) {
      tags.push(this.descriptor.year.trim());
    }
    if (this.descriptor?.area && this.descriptor.area.trim()) {
      const area = this.descriptor.area.trim();
      if (tags.indexOf(area) < 0) {
        tags.push(area);
      }
    }
    const cat = this.descriptor?.classTag || this.descriptor?.cName;
    if (cat && cat.trim()) {
      const parts = cat.trim().split(/[,/，\s]+/);
      for (let i = 0; i < parts.length && tags.length < 5; i++) {
        const p = parts[i].trim();
        if (p && tags.indexOf(p) < 0) {
          tags.push(p);
        }
      }
    }
    if (this.descriptor?.language && this.descriptor.language.trim() && tags.length < 5) {
      const lang = this.descriptor.language.trim();
      if (tags.indexOf(lang) < 0) {
        tags.push(lang);
      }
    }
    return tags;
  }

  private directorText(): string {
    const raw = this.descriptor?.director ? this.descriptor.director.trim() : '';
    if (!raw) {
      return '';
    }
    return raw.replace(/\s*[，,、]\s*/g, ' / ');
  }

  private actorText(): string {
    const raw = (this.descriptor?.actor || this.actor) ? (this.descriptor?.actor || this.actor).trim() : '';
    if (!raw) {
      return '';
    }
    return raw.replace(/\s*[，,、]\s*/g, ' / ');
  }

  private compactMetaSummary(): string {
    const tags = this.metaTagsList();
    return tags.length > 0 ? tags.join(' · ') : '';
  }

  private async syncFavState(): Promise<void> {
    this.canFavorite = FavoriteManager.isCloud();
    const targetId = this.filmId;
    if (!this.canFavorite || !targetId) {
      this.isFav = false;
      return;
    }
    const fav = await FavoriteManager.isFavorite(targetId);
    if (this.filmId === targetId) {
      this.isFav = fav;
    }
  }

  private async handleToggleFavorite(): Promise<void> {
    const targetId = this.filmId;
    if (!FavoriteManager.isCloud() || !targetId || !this.name) return;
    const item: FavoriteItem = {
      id: targetId, name: this.name, picture: this.picture,
      cName: this.descriptor?.cName || '', remarks: this.descriptor?.remarks || '',
      year: this.descriptor?.year || '', area: this.descriptor?.area || '',
      subTitle: this.subTitle, actor: this.actor, director: this.descriptor?.director || '',
      createdAt: Date.now()
    };
    try {
      const next: boolean = await FavoriteManager.toggleFavorite(item);
      if (this.filmId !== targetId) {
        return;
      }
      this.isFav = next;
      try {
        AppToast.show(next ? '已加入收藏' : '已取消收藏');
      } catch (_e) {}
    } catch (_e) {
      try {
        AppToast.show('收藏更新失败，请稍后重试');
      } catch (_t) {}
    }
  }

  build() {
    Column() {
      // 1. 片名与详情入口行（单行紧凑排版；右侧评分微标 + 详情入口打开详细信息弹窗）
      Row() {
        Text(this.name)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .lineHeight(22)
          .layoutWeight(1)

        Row({ space: 6 }) {
          if (this.scoreText !== '') {
            Row({ space: 2 }) {
              Text('★')
                .fontSize(AppTheme.FONT_XS)
                .fontColor(AppTheme.ACCENT)
              Text(`${this.scoreText}分`)
                .fontSize(AppTheme.FONT_SM)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.ACCENT)
            }
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(AppTheme.ACCENT_SOFT)
            .borderRadius(AppTheme.RADIUS_SM)
          }

          Row({ space: 2 }) {
            Text('详情')
              .fontSize(13)
              .fontColor(AppTheme.TEXT_SECONDARY)
            AppIcon({
              src: $r('sys.symbol.chevron_right'),
              iconSize: 12,
              color: AppTheme.TEXT_MUTED
            })
          }
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(VerticalAlign.Center)
        .margin({ left: 8 })
        .padding({ left: 4, right: 2, top: 2, bottom: 2 })
        .onClick(() => {
          this.openDetailDialog();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 4 })

      // 2. 单行元数据 + 简介摘要（点击弹出完整详情）
      if (this.compactMetaSummary() !== '') {
        Text(this.compactMetaSummary())
          .fontSize(12.5)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .lineHeight(18)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 12, right: 12, top: 0, bottom: 8 })
          .onClick(() => {
            this.openDetailDialog();
          })
      }

      // 3. 轻量横向操作条（弹幕、收藏、投屏）
      Row() {
        if (this.canDanmaku) {
          DetailActionBtn({
            icon: $r('sys.symbol.ellipsis_message_1'),
            label: '弹幕',
            active: this.danmakuEnabled,
            canTap: true,
            statusTone: this.danmakuEnabled ? this.danmakuStatusTone : DanmakuStatusTone.NONE,
            statusSuffix: !this.danmakuEnabled ? '已关' : this.danmakuShortLabel,
            onTap: () => {
              if (this.onToggleDanmaku) {
                this.onToggleDanmaku();
              }
            }
          })
        }

        if (this.canFavorite) {
          DetailActionBtn({
            icon: this.isFav ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'),
            label: this.isFav ? '已收藏' : '收藏',
            active: this.isFav,
            canTap: true,
            onTap: () => {
              this.handleToggleFavorite();
            }
          })
        }

        DetailActionBtn({
          icon: $r('sys.symbol.wireless_projection'),
          label: this.isCasting ? '投屏中' : '投屏',
          active: this.isCasting,
          canTap: this.canCast,
          onTap: () => {
            if (this.onCast) {
              this.onCast();
            }
          }
        })
      }
      .width('100%')
      .padding({ left: 9, right: 9, top: 0, bottom: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
