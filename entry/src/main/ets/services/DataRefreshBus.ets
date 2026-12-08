import { emitter } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0006;
const TAG = 'DataRefreshBus';

/**
 * R23：跨页数据变更广播。
 *
 * 为什么需要：详情页「+ 加入待办」、AI 助理「设为待办」、日历「新建日程」都会往
 * intelligence_item 写新行，但列表页（TodoPage / 首页统计）此时已挂载且不会重查，
 * 实拍后果是「点了已加入，返回列表还是原来的条数，切一次 Tab 才出现」。
 *
 * 与 APP_LOCK_EVENT_ID=4201 / CLIPBOARD_PROBE_EVENT_ID=4202 / COLOR_MODE_EVENT_ID=4203 同族，
 * 本事件号 4204。
 */
export const DATA_CHANGED_EVENT_ID: number = 4204;

/** 广播「待办/日程数据已变化」，订阅方自行重新查询（事件不带负载）。 */
export function notifyDataChanged(): void {
  try {
    emitter.emit({ eventId: DATA_CHANGED_EVENT_ID });
    hilog.info(DOMAIN, TAG, 'data changed event emitted');
  } catch (error) {
    // 广播失败不影响写入结果本身
    hilog.warn(DOMAIN, TAG, 'emit failed: %{public}s', String(error));
  }
}

/**
 * 订阅数据变更。回调必须是同一函数引用，取消订阅时才能正确解绑。
 * 形参类型写成 emitter.EventData（与 Index 现有 on 调用同口径）：
 * 若声明成零参 `() => void`，ArkTS 会解析到 (eventId: number, cb) 重载并报 10505001。
 */
export function subscribeDataChanged(callback: (data: emitter.EventData) => void): void {
  try {
    emitter.on({ eventId: DATA_CHANGED_EVENT_ID }, callback);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'subscribe failed: %{public}s', String(error));
  }
}

export function unsubscribeDataChanged(callback: (data: emitter.EventData) => void): void {
  try {
    // off 只有 (eventId, callback) 形态，不接受 { eventId } 对象（本 SDK 实测）
    emitter.off(DATA_CHANGED_EVENT_ID, callback);
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'unsubscribe failed: %{public}s', String(error));
  }
}
