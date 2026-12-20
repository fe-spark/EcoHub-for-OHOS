export class PlayNavigation {
  static isLocalFilmId(id: string | number): boolean {
    const text = `${id}`.trim();
    if (!text || text.indexOf(':') >= 0) {
      return false;
    }
    const value = Number(text);
    return isFinite(value) && value > 0;
  }
}
