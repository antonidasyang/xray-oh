import commonEventManager from '@ohos.commonEventManager';
import { BusinessError } from '@ohos.base';
import { logger } from './Logger';

const log = logger('Events');

// CommonEvents restricted to this app in both directions: published only to
// bundleName, accepted only from bundleName.
export function publishLocal(bundleName: string, event: string, data: string = ''): void {
  const opts: commonEventManager.CommonEventPublishData = { data, bundleName };
  commonEventManager.publish(event, opts, (err: BusinessError): void => {
    if (err) log.warn(`publish ${event} failed`, err);
  });
}

export async function subscribeLocal(bundleName: string, events: string[],
  onEvent: (data: commonEventManager.CommonEventData) => void): Promise<commonEventManager.CommonEventSubscriber> {
  const info: commonEventManager.CommonEventSubscribeInfo = { events, publisherBundleName: bundleName };
  const sub = await commonEventManager.createSubscriber(info);
  commonEventManager.subscribe(sub, (err: BusinessError, data: commonEventManager.CommonEventData): void => {
    if (err) {
      log.error('subscribe failed', err);
      return;
    }
    onEvent(data);
  });
  return sub;
}
