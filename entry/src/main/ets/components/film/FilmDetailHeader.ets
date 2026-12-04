import { FavoriteItem, MovieDescriptor } from '../../types/FilmModels';
import { AppTheme } from '../../common/constants/AppTheme';
import { AppIcon } from '../common/AppIcon';
import { FilmDetailDialog } from '../dialogs/FilmDetailDialog';
import { FavoriteManager } from '../../services/FavoriteManager';
import { FormatUtil } from '../../common/utils/FormatUtil';
import { AppToast } from '../../common/utils/AppToast';

@Component
struct DetailActionBtn {
  @Prop icon: Resource = $r('sys.symbol.film');
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop canTap: boolean = true;
  onTap?: () => void;

  build() {
    Column({ space: 6 }) {
      AppIcon({
        src: this.icon,
        iconSize: 20,
        color: this.active ? AppTheme.ACCENT : AppTheme.TEXT_PRIMARY
      })
      Text(this.label)
        .fontSize(AppTheme.FONT_SM)
        .fontWeight(this.active ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.active ? AppTheme.ACCENT : AppTheme.TEXT_SECONDARY)
        .maxLines(1)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .padding({ top: 8, bottom: 8, left: 4, right: 4 })
    .margin({ left: 3, right: 3 })
    .backgroundColor(this.active ? AppTheme.ACCENT_SOFT : Color.Transparent)
    .borderRadius(AppTheme.RADIUS_MD)
    .border({
      width: this.active ? 0.5 : 0,
      color: 'rgba(250, 140, 22, 0.35)'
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
  @Prop canCast: boolean = false;
  @Prop isCasting: boolean = false;
  onToggleDanmaku?: () => void;
  onCast?: () => void;
  @State private isFav: boolean = false;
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

  private summaryPreview(): string {
    if (this.cleanPlot !== '') {
      return this.cleanPlot.replace(/\s+/g, ' ').trim();
    }
    const actor = this.actorText();
    if (actor !== '') {
      return `主演：${actor}`;
    }
    const director = this.directorText();
    if (director !== '') {
      return `导演：${director}`;
    }
    return '';
  }

  private async syncFavState(): Promise<void> {
    const targetId = this.filmId;
    if (!targetId) {
      this.isFav = false;
      return;
    }
    const fav = await FavoriteManager.isFavorite(targetId);
    if (this.filmId === targetId) {
      this.isFav = fav;
    }
  }

  private async handleToggleFavorite(): Promise<void> {
    if (!this.filmId || !this.name) return;
    const item: FavoriteItem = {
      id: this.filmId, name: this.name, picture: this.picture,
      cName: this.descriptor?.cName || '', remarks: this.descriptor?.remarks || '',
      year: this.descriptor?.year || '', area: this.descriptor?.area || '',
      subTitle: this.subTitle, actor: this.actor, director: this.descriptor?.director || '',
      createdAt: Date.now()
    };
    const next: boolean = await FavoriteManager.toggleFavorite(item);
    this.isFav = next;
    try {
      AppToast.show(next ? '已加入收藏' : '已取消收藏');
    } catch (_e) {}
  }

  build() {
    Column() {
      // 1. 片名与详情入口行（左侧片名最多2行；右侧评分微标 + 详情入口打开详细信息弹窗）
      Row() {
        Text(this.name)
          .fontSize(AppTheme.FONT_XL)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.TEXT_PRIMARY)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .lineHeight(24)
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
              .fontSize(AppTheme.FONT_MD)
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
        .margin({ left: 10 })
        .padding({ left: 4, right: 2, top: 3, bottom: 3 })
        .onClick(() => {
          this.openDetailDialog();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 10, bottom: 6 })

      // 2. 元数据标签胶囊行
      if (this.metaTagsList().length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.metaTagsList(), (tag: string) => {
            Text(tag)
              .fontSize(AppTheme.FONT_SM)
              .fontColor(AppTheme.TEXT_SECONDARY)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(AppTheme.BG_CARD)
              .borderRadius(AppTheme.RADIUS_SM)
              .border({ width: 0.5, color: AppTheme.BORDER })
              .margin({ right: 6, bottom: 6 })
          }, (tag: string) => tag)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 2, bottom: 4 })
      }

      // 3. 剧情简介预览（最多3行，点击查看完整简介）
      if (this.summaryPreview() !== '') {
        Text(this.summaryPreview())
          .fontSize(AppTheme.FONT_BASE)
          .fontColor(AppTheme.TEXT_SECONDARY)
          .lineHeight(20)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 12, right: 12, top: 2, bottom: 10 })
          .onClick(() => {
            this.openDetailDialog();
          })
      }

      // 4. 快捷操作卡片（弹幕、收藏、投屏）
      Column() {
        Row() {
          if (this.canDanmaku) {
            DetailActionBtn({
              icon: $r('sys.symbol.ellipsis_message_1'),
              label: '弹幕',
              active: this.danmakuEnabled,
              canTap: true,
              onTap: () => {
                if (this.onToggleDanmaku) {
                  this.onToggleDanmaku();
                }
              }
            })
          }

          DetailActionBtn({
            icon: this.isFav ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'),
            label: this.isFav ? '已收藏' : '收藏',
            active: this.isFav,
            canTap: true,
            onTap: () => {
              this.handleToggleFavorite();
            }
          })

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
        .padding({ top: 6, bottom: 6, left: 5, right: 5 })
        .backgroundColor(AppTheme.BG_CARD)
        .borderRadius(AppTheme.RADIUS_LG)
        .border({ width: 0.5, color: AppTheme.BORDER })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 2, bottom: 12 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
