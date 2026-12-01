import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import display from '@ohos.display';
import commonEventManager from '@ohos.commonEventManager';
import { EV_NOTICE, NoticePayload } from '../service/CommonEvents';
import { subscribeLocal } from '../util/Events';
import { logger } from '../util/Logger';

const log = logger('NoticeAbility');
const W_VP = 260;
const H_VP = 72;
const MARGIN_VP = 16;
const TASKBAR_VP = 56;

// The small window a tray menu click opens (the firmware opens the named
// ability even with notifyOnly). It sits above the tray, shows what TrayService
// publishes on EV_NOTICE and closes itself.
export default class NoticeAbility extends UIAbility {
  private sub?: commonEventManager.CommonEventSubscriber;
  private closeTimer: number = -1;
  private guardTimer: number = -1;

  async onCreate(_want: Want, _param: AbilityConstant.LaunchParam): Promise<void> {
    AppStorage.setOrCreate<string>('noticeText', '请稍候…');
    try {
      this.sub = await subscribeLocal(this.context.abilityInfo.bundleName, [EV_NOTICE],
        (data: commonEventManager.CommonEventData): void => this.onNotice(data.data ?? '{}'));
    } catch (e) {
      log.warn('subscribe failed', e as Object);
    }
    this.armGuard();
  }

  onNewWant(_want: Want, _param: AbilityConstant.LaunchParam): void {
    this.armGuard();
  }

  private onNotice(json: string): void {
    try {
      const p = JSON.parse(json) as NoticePayload;
      AppStorage.setOrCreate<string>('noticeText', p.text);
      if (this.closeTimer >= 0) clearTimeout(this.closeTimer);
      if (p.done) this.closeTimer = setTimeout((): void => this.close(), 1500);
    } catch (e) {
      // ignore a bad payload
    }
  }

  // Never linger, even if no final notice comes.
  private armGuard(): void {
    if (this.guardTimer >= 0) clearTimeout(this.guardTimer);
    this.guardTimer = setTimeout((): void => this.close(), 15000);
  }

  private close(): void {
    this.context.terminateSelf().catch((e: Object): void => log.warn('terminateSelf failed', e));
  }

  // Resize before loadContent, or the page keeps the initial height.
  onWindowStageCreate(stage: window.WindowStage): void {
    stage.getMainWindow().then(async (win: window.Window): Promise<void> => {
      try {
        win.setWindowDecorVisible(false);
        const d = display.getDefaultDisplaySync();
        const px = (vp: number): number => Math.round(vp * d.densityPixels);
        await win.resize(px(W_VP), px(H_VP));
        await win.moveWindowTo(Math.max(0, d.width - px(W_VP + MARGIN_VP)),
          Math.max(0, d.height - px(H_VP + MARGIN_VP + TASKBAR_VP)));
      } catch (e) {
        log.warn('window setup failed', e as Object);
      }
      this.load(stage);
    }).catch((): void => this.load(stage));
  }

  private load(stage: window.WindowStage): void {
    stage.loadContent('pages/Notice', (err): void => {
      if (err && err.code) log.error('loadContent failed', err);
    });
  }

  onDestroy(): void {
    if (this.sub) {
      commonEventManager.unsubscribe(this.sub, (): void => {});
      this.sub = undefined;
    }
    if (this.closeTimer >= 0) clearTimeout(this.closeTimer);
    if (this.guardTimer >= 0) clearTimeout(this.guardTimer);
  }
}
