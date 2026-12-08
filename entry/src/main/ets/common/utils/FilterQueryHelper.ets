import { FilterSearchMeta } from '../../types/FilmModels';
import { AppTheme } from '../constants/AppTheme';
import { FilterParams } from './FilterParams';
import { QueryParams } from './QueryParams';
import { FilterSelectedTag } from '../../components/film/FilterNavHeader';

export interface FilterSelection {
  keys: string[];
  values: string[];
}

export class FilterQueryHelper {
  static selectedOf(keys: string[], values: string[], key: string): string {
    const index = keys.indexOf(key);
    return index >= 0 ? values[index] : '';
  }

  static selectedFor(keys: string[], values: string[], key: string): string {
    const value = FilterQueryHelper.selectedOf(keys, values, key);
    return (key === 'Sort' && !value) ? 'update_stamp' : value;
  }

  static isChipOn(keys: string[], values: string[], key: string, value: string): boolean {
    return FilterQueryHelper.selectedFor(keys, values, key) === value;
  }

  static buildQuery(pid: string, page: number, keys: string[], values: string[]): QueryParams {
    const query = new QueryParams().set('Pid', pid).set('current', page).set('pageSize', 21);
    const folded = FilterParams.fold(keys, values);
    for (let i = 0; i < folded.keys.length; i++) {
      query.set(folded.keys[i], folded.values[i]);
    }
    return query;
  }

  static titleOf(search: FilterSearchMeta | null, key: string): string {
    if (!search) {
      return key;
    }
    const idx = search.titleKeys.indexOf(key);
    return idx >= 0 ? search.titles[idx] : key;
  }

  static namesOf(search: FilterSearchMeta | null, key: string): string[] {
    if (!search) {
      return [];
    }
    const idx = search.tagKeys.indexOf(key);
    return idx >= 0 ? search.tagNames[idx] : [];
  }

  static valuesOf(search: FilterSearchMeta | null, key: string): string[] {
    if (!search) {
      return [];
    }
    const idx = search.tagKeys.indexOf(key);
    return idx >= 0 ? search.tagValues[idx] : [];
  }

  static labelOf(search: FilterSearchMeta | null, key: string, value: string): string {
    if (!value) {
      return '';
    }
    const values = FilterQueryHelper.valuesOf(search, key);
    const names = FilterQueryHelper.namesOf(search, key);
    for (let i = 0; i < values.length; i++) {
      if (values[i] === value) {
        return names[i] || value;
      }
    }
    return value;
  }

  static filterKeys(search: FilterSearchMeta | null): string[] {
    if (!search) {
      return [];
    }
    const avail: string[] = [];
    const all = search.tagKeys.concat(search.sortList);
    for (let i = 0; i < all.length; i++) {
      const k = all[i];
      if (FilterQueryHelper.namesOf(search, k).length > 0 && avail.indexOf(k) < 0) {
        avail.push(k);
      }
    }
    const keys: string[] = [];
    const add = (k: string) => {
      if (avail.indexOf(k) >= 0 && keys.indexOf(k) < 0) {
        keys.push(k);
      }
    };
    const order = search.sortList.concat(['Category', 'Plot', 'Area', 'Language', 'Year', 'Sort']);
    for (let i = 0; i < order.length; i++) {
      add(order[i]);
    }
    for (let i = 0; i < avail.length; i++) {
      add(avail[i]);
    }
    return keys;
  }

  static filterBarHeight(search: FilterSearchMeta | null): number {
    const len = FilterQueryHelper.filterKeys(search).length;
    return len > 0 ? len * 44 + AppTheme.SPACE_SM * 2 : 0;
  }

  static selectedTags(search: FilterSearchMeta | null, keys: string[], values: string[]): FilterSelectedTag[] {
    const out: FilterSelectedTag[] = [];
    const rows = FilterQueryHelper.filterKeys(search);
    for (let i = 0; i < rows.length; i++) {
      const key = rows[i];
      const label = FilterQueryHelper.labelOf(search, key, FilterQueryHelper.selectedFor(keys, values, key));
      if (label && label !== '全部') {
        out.push({ key: key, label: label });
      }
    }
    return out;
  }

  static updateSelected(keys: string[], values: string[], key: string, value: string): FilterSelection {
    const canon = FilterParams.canonical(key);
    const nextKeys: string[] = [];
    const nextValues: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      if (FilterParams.canonical(keys[i]) === canon) {
        continue;
      }
      nextKeys.push(keys[i]);
      nextValues.push(values[i]);
    }
    const text = (value || '').trim();
    if (text) {
      nextKeys.push(canon);
      nextValues.push(text);
    }
    return { keys: nextKeys, values: nextValues };
  }

  static nextTabsCollapsed(y: number, delta: number, current: boolean, elapsedMs: number, closeThreshold: number): boolean {
    const threshold = closeThreshold > 0 ? closeThreshold : 24;
    if (y <= threshold) {
      return false;
    }
    if (elapsedMs < 260) {
      return current;
    }
    if (!current && delta > 0 && y >= threshold + 8) {
      return true;
    }
    if (current && delta < -12) {
      return false;
    }
    return current;
  }
}
