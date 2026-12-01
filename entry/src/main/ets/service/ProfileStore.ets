import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { logger } from '../util/Logger';

const log = logger('ProfileStore');
const FILE_NAME = 'profiles.json';

export interface Profile {
  id: string;
  name: string;
  config: string;
  createdAt: number;
}

interface StoreFile {
  version: number;
  selectedId: string;
  profiles: Profile[];
}

// Named Xray configs, kept in <filesDir>/profiles.json in the UI process. The VPN
// extension never reads this file: the chosen config travels in the start Want.
// Changes are mirrored into AppStorage (KEY_PROFILES / KEY_SELECTED) for the UI
// and announced to subscribers (the tray menu).
export const KEY_PROFILES = 'profiles';
export const KEY_SELECTED = 'selectedProfileId';

class ProfileStoreImpl {
  private path: string = '';
  private data: StoreFile = { version: 1, selectedId: '', profiles: [] };
  private listeners: Array<() => void> = [];

  async init(context: common.Context): Promise<void> {
    this.path = `${context.filesDir}/${FILE_NAME}`;
    try {
      if (fs.accessSync(this.path)) {
        const parsed = JSON.parse(fs.readTextSync(this.path)) as StoreFile;
        if (parsed && Array.isArray(parsed.profiles)) this.data = parsed;
      } else {
        await this.migrateSingleConfig(context);
      }
    } catch (e) {
      log.error('load failed; starting empty', e as Object);
    }
    if (!this.get(this.data.selectedId)) {
      this.data.selectedId = this.data.profiles.length > 0 ? this.data.profiles[0].id : '';
    }
    this.publish();
  }

  list(): Profile[] {
    return this.data.profiles.slice();
  }

  get(id: string): Profile | undefined {
    return this.data.profiles.find((p: Profile): boolean => p.id === id);
  }

  selected(): Profile | undefined {
    return this.get(this.data.selectedId);
  }

  select(id: string): void {
    if (!this.get(id) || this.data.selectedId === id) return;
    this.data.selectedId = id;
    this.save();
  }

  add(name: string, config: string): Profile {
    const p: Profile = { id: util.generateRandomUUID(false), name: this.uniqueName(name), config, createdAt: Date.now() };
    this.data.profiles.push(p);
    this.data.selectedId = p.id;
    this.save();
    return p;
  }

  update(id: string, name: string, config: string): void {
    const p = this.get(id);
    if (!p) return;
    p.name = name.trim() || p.name;
    p.config = config;
    this.save();
  }

  remove(id: string): void {
    this.data.profiles = this.data.profiles.filter((p: Profile): boolean => p.id !== id);
    if (this.data.selectedId === id) {
      this.data.selectedId = this.data.profiles.length > 0 ? this.data.profiles[0].id : '';
    }
    this.save();
  }

  subscribe(fn: () => void): void {
    this.listeners.push(fn);
  }

  private uniqueName(name: string): string {
    const base = name.trim() || '未命名';
    const taken = (n: string): boolean => this.data.profiles.some((p: Profile): boolean => p.name === n);
    if (!taken(base)) return base;
    for (let i = 2; ; i++) {
      if (!taken(`${base} (${i})`)) return `${base} (${i})`;
    }
  }

  // Written to a temporary file and renamed, so a crash never leaves half a file.
  private save(): void {
    try {
      const tmp = `${this.path}.tmp`;
      const f = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(f.fd, JSON.stringify(this.data));
      } finally {
        fs.closeSync(f);
      }
      fs.renameSync(tmp, this.path);
    } catch (e) {
      log.error('save failed', e as Object);
    }
    this.publish();
  }

  private publish(): void {
    AppStorage.setOrCreate<Profile[]>(KEY_PROFILES, this.list());
    AppStorage.setOrCreate<string>(KEY_SELECTED, this.data.selectedId);
    for (const fn of this.listeners) {
      try {
        fn();
      } catch (e) {
        log.warn('listener failed', e as Object);
      }
    }
  }

  // Version 0.1 kept one config in preferences 'xray'; bring it over once.
  private async migrateSingleConfig(context: common.Context): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, 'xray');
      const old = prefs.getSync('config', '') as string;
      if (old.trim()) {
        const p: Profile = { id: util.generateRandomUUID(false), name: '默认', config: old, createdAt: Date.now() };
        this.data.profiles.push(p);
        this.data.selectedId = p.id;
        this.save();
        log.info('migrated the single config of 0.1 into a profile');
      }
    } catch (e) {
      log.warn('migration skipped', e as Object);
    }
  }
}

export const ProfileStore = new ProfileStoreImpl();
