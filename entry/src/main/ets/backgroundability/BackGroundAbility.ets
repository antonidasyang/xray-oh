import { UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { vpnExtension } from '@kit.NetworkKit';
import statusBarManager from '@hms.pcService.statusBarManager';
import commonEventManager from '@ohos.commonEventManager';
import { EV_BG_TERMINATE, EV_COMMAND_STOP, EV_TRAY_REINSTALL } from '../service/CommonEvents';
import { publishLocal, subscribeLocal } from '../util/Events';
import { logger } from '../util/Logger';

const log = logger('BackGroundAbility');

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, ms); });
}

// Hidden keepalive process attached to the tray icon (started by TrayService with
// NEW_PROCESS_ATTACH_TO_STATUS_BAR_ITEM + STARTUP_HIDE). The system's 退出 on the
// tray icon ends this ability; it then shuts the whole app down itself, VPN
// included, since the main window may be hidden.
export default class BackGroundAbility extends UIAbility {
  private cleanedUp: boolean = false;
  // EntryAbility re-adds the tray icon on every launch, which may end this
  // process: during that window an ending is not a user exit.
  private reinstallUntil: number = 0;
  private sub?: commonEventManager.CommonEventSubscriber;

  async onCreate(): Promise<void> {
    try {
      this.sub = await subscribeLocal(this.context.abilityInfo.bundleName, [EV_TRAY_REINSTALL], (): void => {
        this.reinstallUntil = Date.now() + 5000;
      });
    } catch (e) {
      log.warn('subscribe failed', e as Object);
    }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Blank', (err): void => {
      if (err && err.code) log.error('loadContent failed', err);
    });
  }

  onPrepareToTerminate(): boolean {
    if (Date.now() < this.reinstallUntil) return false;
    log.info('tray 退出 -> full exit');
    publishLocal(this.context.abilityInfo.bundleName, EV_BG_TERMINATE);
    this.fullCleanup();
    return false;
  }

  onDestroy(): void {
    if (this.sub) {
      commonEventManager.unsubscribe(this.sub, (): void => {});
      this.sub = undefined;
    }
    if (Date.now() >= this.reinstallUntil) this.fullCleanup();
  }

  private async fullCleanup(): Promise<void> {
    if (this.cleanedUp) return;
    this.cleanedUp = true;
    const bundleName = this.context.abilityInfo.bundleName;
    publishLocal(bundleName, EV_COMMAND_STOP);
    const want: Want = { bundleName, abilityName: 'XrayVpnExtensionAbility' };
    try {
      await vpnExtension.stopVpnExtensionAbility(want);
    } catch (e) {
      // not running
    }
    try {
      if (canIUse('SystemCapability.PCService.StatusBarManager')) statusBarManager.removeFromStatusBar(this.context);
    } catch (e) {
      // already gone
    }
    await sleep(800);   // let a still-open main window finish its own exit
    try {
      await this.context.getApplicationContext().killAllProcesses();
    } catch (e) {
      log.warn('killAllProcesses failed', e as Object);
    }
  }
}
