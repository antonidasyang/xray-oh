import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import display from '@ohos.display';
import commonEventManager from '@ohos.commonEventManager';
import { EV_BG_TERMINATE } from '../service/CommonEvents';
import { ProfileStore } from '../service/ProfileStore';
import { TrayService } from '../service/TrayService';
import { VpnController } from '../service/VpnController';
import { subscribeLocal } from '../util/Events';
import { logger } from '../util/Logger';

const log = logger('EntryAbility');
// Main window size on a PC, in vp.
const WIN_W_VP = 360;
const WIN_H_VP = 520;

// On a PC (with the tray icon):
//  - closing the window hides it (hideAbility): the UI process, the tray and
//    the VPN stay; the tray brings the window back (showAbility);
//  - the system's 退出 on the tray icon ends BackGroundAbility, which stops
//    everything, and this ability's onDestroy does the same.
// Without a tray (phone, tablet) closing ends only the UI; the tunnel keeps running.
export default class EntryAbility extends UIAbility {
  private isForeground: boolean = false;
  private bgSub?: commonEventManager.CommonEventSubscriber;

  async onCreate(_want: Want, _param: AbilityConstant.LaunchParam): Promise<void> {
    await ProfileStore.init(this.context);
    await VpnController.init(this.context);
    try {
      this.bgSub = await subscribeLocal(this.context.abilityInfo.bundleName, [EV_BG_TERMINATE], (): void => {
        this.context.terminateSelf().catch((e: Object): void => log.warn('terminateSelf failed', e));
      });
    } catch (e) {
      log.warn('subscribe failed', e as Object);
    }
  }

  onForeground(): void {
    this.isForeground = true;
  }

  onBackground(): void {
    this.isForeground = false;
  }

  // In the foreground this is the window's close button: hide to the tray.
  // In the background it is the tray / Dock 退出: let the app end.
  onPrepareToTerminate(): boolean {
    if (!TrayService.isInstalled() || !this.isForeground) return false;
    this.isForeground = false;
    this.context.hideAbility().catch((e: Object): void => log.warn('hideAbility failed', e));
    return true;
  }

  async onDestroy(): Promise<void> {
    if (this.bgSub) {
      commonEventManager.unsubscribe(this.bgSub, (): void => {});
      this.bgSub = undefined;
    }
    if (TrayService.isInstalled()) {
      // hideAbility never destroys us, so with a tray this is a real exit.
      try {
        await VpnController.disconnect();
      } catch (e) {
        // the extension may be gone already
      }
      TrayService.remove();
      await VpnController.dispose();
      this.context.getApplicationContext().killAllProcesses().catch((): void => {});
      return;
    }
    await VpnController.dispose();
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    // Size the window before loading the page, or it lays out at the default size.
    this.sizeWindow(stage).finally((): void => {
      stage.loadContent('pages/Index', (err): void => {
        if (err && err.code) log.error('loadContent failed', err);
        // addToStatusBar is what makes hideAbility / showAbility valid for this ability.
        TrayService.init(this.context).catch((e: Object): void => log.error('tray init failed', e));
      });
    });
  }

  private async sizeWindow(stage: window.WindowStage): Promise<void> {
    if (deviceInfo.deviceType !== '2in1') return;
    try {
      const win = await stage.getMainWindow();
      const d = display.getDefaultDisplaySync();
      const w = Math.round(WIN_W_VP * d.densityPixels);
      const h = Math.round(WIN_H_VP * d.densityPixels);
      await win.resize(w, h);
      // Bottom right, next to the tray.
      const margin = Math.round(16 * d.densityPixels);
      const taskbar = Math.round(56 * d.densityPixels);
      await win.moveWindowTo(Math.max(0, d.width - w - margin), Math.max(0, d.height - h - margin - taskbar));
    } catch (e) {
      log.warn('window sizing failed', e as Object);
    }
  }
}
