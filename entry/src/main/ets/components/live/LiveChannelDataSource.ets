import { LiveChannelItem } from '../../types/LiveModels';

/** 直播频道列表懒加载数据源，避免大分组切换时一次性挂载全部卡片与台标 */
export class LiveChannelDataSource implements IDataSource {
  private items: LiveChannelItem[] = [];
  private listeners: DataChangeListener[] = [];

  public totalCount(): number {
    return this.items.length;
  }

  public getData(index: number): LiveChannelItem {
    return this.items[index];
  }

  public replaceAll(next: LiveChannelItem[]): void {
    this.items = next;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  public registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  public unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }
}
