import statusBarManager from '@hms.pcService.statusBarManager';
import image from '@ohos.multimedia.image';
import { common, Want, StartOptions, contextConstant } from '@kit.AbilityKit';
import { emitter } from '@kit.BasicServicesKit';

import { EV_TRAY_REINSTALL, EV_NOTICE, NoticePayload, Phase } from './CommonEvents';
import { Profile, ProfileStore } from './ProfileStore';
import { VpnController, isLive } from './VpnController';
import { publishLocal } from '../util/Events';
import { logger } from '../util/Logger';

const log = logger('TrayService');
const CAP = 'SystemCapability.PCService.StatusBarManager';
const TITLE = 'Xray';

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, ms); });
}

// The PC status-bar (tray) icon, after the openvpn-oh design:
//  - right-click menu: one entry per profile (click = connect / switch to it),
//    断开 while connected, 打开主窗口; the system adds its own 退出;
//  - left click shows the main window again (EntryAbility hides it on close);
//  - BackGroundAbility, started attached to the icon, keeps the app alive while
//    the window is hidden.
// Firmware quirk: a menu click always opens the ability its action names, even
// with notifyOnly. Profile actions therefore name NoticeAbility, a small window
// that shows progress and closes itself; the work itself is done here, in the
// rightMenuClick listener of the (hidden, still running) UI process.
class TrayServiceImpl {
  private ctx?: common.UIAbilityContext;
  private bundleName: string = '';
  private installed: boolean = false;
  private lastSig: string = '';
  private pendingName: string = '';

  isInstalled(): boolean {
    return this.installed;
  }

  async init(ctx: common.UIAbilityContext): Promise<void> {
    if (this.installed || !canIUse(CAP)) return;
    this.ctx = ctx;
    this.bundleName = ctx.abilityInfo.bundleName;
    // Each launch re-adds the icon. Removing the old one can end the keepalive
    // process attached to it: warn it first so it does not tear the app down.
    publishLocal(this.bundleName, EV_TRAY_REINSTALL);
    await sleep(200);
    try {
      statusBarManager.removeFromStatusBar(ctx);   // a stale icon would stack a second one
    } catch (e) {
      // none was there
    }
    try {
      const icons: statusBarManager.StatusBarIcon = {
        white: await this.pixmap(ctx, 'tray_white.png'),
        black: await this.pixmap(ctx, 'tray_black.png'),
      };
      const item: statusBarManager.StatusBarItem = {
        icons,
        // No abilityName: a left click opens no popup; statusBarIconClick handles it.
        quickOperation: { title: TITLE, height: 30, abilityName: '', moduleName: 'entry' },
        statusBarGroupMenu: this.buildMenu(),
        hoverTips: TITLE,
      };
      statusBarManager.addToStatusBar(ctx, item);
      this.installed = true;
      this.lastSig = this.menuSig();
    } catch (e) {
      log.error('addToStatusBar failed', e as Object);
      return;
    }
    this.registerEvents();
    ProfileStore.subscribe((): void => this.refresh());
    VpnController.subscribe((): void => this.onVpnChange());
    this.holdStatusBar();
  }

  remove(): void {
    if (!this.ctx || !this.installed) return;
    try {
      statusBarManager.removeFromStatusBar(this.ctx);
    } catch (e) {
      // already gone
    }
    this.installed = false;
  }

  showWindow(): void {
    this.ctx?.showAbility().catch((e: Object): void => log.warn('showAbility failed', e));
  }

  // Hidden UIAbility in a new process bound to the icon: what keeps the app alive on a PC.
  private holdStatusBar(): void {
    const ctx = this.ctx;
    if (!ctx) return;
    const want: Want = { bundleName: this.bundleName, abilityName: 'BackGroundAbility', moduleName: 'entry' };
    const options: StartOptions = {
      processMode: contextConstant.ProcessMode.NEW_PROCESS_ATTACH_TO_STATUS_BAR_ITEM,
      startupVisibility: contextConstant.StartupVisibility.STARTUP_HIDE,
    };
    ctx.startAbility(want, options).catch((e: Object): void => log.error('keepalive start failed', e));
  }

  private async pixmap(ctx: common.UIAbilityContext, name: string): Promise<image.PixelMap> {
    const raw: Uint8Array = ctx.resourceManager.getRawFileContentSync(name);
    const src = image.createImageSource(raw.buffer.slice(0) as ArrayBuffer);
    return await src.createPixelMap();
  }

  private action(code: string, ability: string): statusBarManager.StatusBarMenuAction {
    // menuCode lives on the action: StatusBarMenuItem.menuCode needs API 24.
    return { abilityName: ability, moduleName: 'entry', notifyOnly: true, menuCode: code };
  }

  private buildMenu(): statusBarManager.StatusBarGroupMenu[] {
    const active = VpnController.activeId();
    const profiles: statusBarManager.StatusBarMenuItem[] = ProfileStore.list().map(
      (p: Profile): statusBarManager.StatusBarMenuItem => {
        const item: statusBarManager.StatusBarMenuItem = {
          title: p.id === active ? `✓ ${p.name}` : p.name,
          menuAction: this.action(`con|${p.id}`, 'NoticeAbility'),
        };
        return item;
      });
    const app: statusBarManager.StatusBarMenuItem[] = [];
    if (isLive(VpnController.phase())) {
      app.push({ title: '断开', menuAction: this.action('dis', 'NoticeAbility') });
    }
    app.push({ title: '打开主窗口', menuAction: this.action('open', 'EntryAbility') });
    const groups: statusBarManager.StatusBarGroupMenu[] = [];
    if (profiles.length > 0) groups.push(profiles);
    groups.push(app);
    return groups;
  }

  // updateStatusBarMenu is rate-limited (1010710003): only call it on real changes.
  private menuSig(): string {
    const names = ProfileStore.list().map((p: Profile): string => `${p.id}:${p.name}`).join('|');
    return `${names}#${VpnController.activeId()}#${isLive(VpnController.phase())}`;
  }

  private refresh(): void {
    if (!this.ctx || !this.installed) return;
    const sig = this.menuSig();
    if (sig === this.lastSig) return;
    this.lastSig = sig;
    try {
      statusBarManager.updateStatusBarMenu(this.ctx, this.buildMenu());
    } catch (e) {
      this.lastSig = '';   // retry on the next change
      log.warn('updateStatusBarMenu failed', e as Object);
    }
  }

  private registerEvents(): void {
    try {
      statusBarManager.on('rightMenuClick', (ev: emitter.EventData): void => {
        const code = this.codeOf(ev);
        if (code) this.dispatch(code);
      });
      statusBarManager.on('statusBarIconClick', (ev: emitter.EventData): void => {
        const d = ev.data as Record<string, Object> | undefined;
        if (d && d['iconClickType'] === 'leftClick') this.showWindow();
      });
    } catch (e) {
      log.warn('status bar listeners failed', e as Object);
    }
  }

  // The code arrives under different keys on different firmware.
  private codeOf(ev: emitter.EventData): string {
    const d = ev.data as Record<string, Object> | undefined;
    if (!d) return '';
    for (const k of ['menuCode', 'code', 'menuId', 'id']) {
      const c = d[k];
      if (typeof c === 'string' && (c as string).length > 0) return c as string;
    }
    return '';
  }

  private dispatch(code: string): void {
    if (code === 'open') {
      this.showWindow();
      return;
    }
    if (code === 'dis') {
      this.pendingName = '';
      VpnController.disconnect();
      this.notice('已断开', true);
      return;
    }
    if (code.startsWith('con|')) {
      const p = ProfileStore.get(code.substring(4));
      if (!p) return;
      ProfileStore.select(p.id);
      if (VpnController.activeId() === p.id && VpnController.phase() === 'CONNECTED') {
        this.notice(`已连接 ${p.name}`, true);
        return;
      }
      this.pendingName = p.name;
      this.notice(`正在连接 ${p.name}…`, false);
      VpnController.connect(p);
    }
  }

  private onVpnChange(): void {
    this.refresh();
    if (!this.pendingName) return;
    const phase: Phase = VpnController.phase();
    if (phase === 'CONNECTED') {
      this.notice(`已连接 ${this.pendingName}`, true);
      this.pendingName = '';
    } else if (phase === 'ERROR') {
      const info = AppStorage.get<string>('vpnInfo') ?? '';
      this.notice(`连接失败${info ? '：' + info : ''}`, true);
      this.pendingName = '';
    }
  }

  // Delayed a little so a NoticeAbility the click just started has subscribed.
  private notice(text: string, done: boolean): void {
    const payload: NoticePayload = { text, done };
    setTimeout((): void => publishLocal(this.bundleName, EV_NOTICE, JSON.stringify(payload)), 250);
  }
}

export const TrayService = new TrayServiceImpl();
