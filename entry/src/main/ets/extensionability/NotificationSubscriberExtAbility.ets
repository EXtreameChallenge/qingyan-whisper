import { NotificationSubscriberExtensionAbility, notificationExtensionSubscription } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NotificationItem } from '../models/NotificationItem';
import { NotificationListenerService } from '../services/NotificationListenerService';
import { SettingsService } from '../utils/SettingsService';

const DOMAIN: number = 0x0002;
const TAG: string = 'NotificationSubscriberExtAbility';

/**
 * 通知订阅扩展能力：系统把其他应用发布的通知转发到这里。
 * 需要 ohos.permission.SUBSCRIBE_NOTIFICATION (system_basic, API 22+)。
 * 本类只做「格式转换 + 交给统一处理链」，业务逻辑全在 NotificationListenerService。
 *
 * P0-01（TASK-P0-01-APP-SELECTION-IMPLEMENT-001）：在去重/入库/AI 提炼之前
 * 按 AppSelectPage 持久化的 enabled_apps 过滤系统通知，采用 fail-closed：
 * 设置未初始化成功或读取失败时，不放行未知应用，并记录可诊断日志。
 */
export default class NotificationSubscriberExtAbility extends NotificationSubscriberExtensionAbility {
  private listener: NotificationListenerService = new NotificationListenerService();
  private ready: Promise<void> | null = null;
  // P0-01：设置服务在本扩展进程内的初始化结果；false 时过滤 fail-closed
  private settingsReady: boolean = false;

  /** ExtensionAbility 可被系统独立拉起，此时 EntryAbility 尚未初始化数据库 */
  private ensureReady(): Promise<void> {
    if (!this.ready) {
      // 数据库与设置服务同批初始化；设置初始化失败不阻塞数据库链路，
      // 由 settingsReady 标记驱动后续 fail-closed 过滤（不静默放行）。
      this.ready = (async (): Promise<void> => {
        await this.listener.ensureReady(this.context);
        try {
          await SettingsService.getInstance().init(this.context);
          this.settingsReady = true;
          hilog.info(DOMAIN, TAG, 'SettingsService initialized for app-selection filter');
        } catch (error) {
          this.settingsReady = false;
          hilog.error(DOMAIN, TAG, 'SettingsService init failed: %{public}s; app-selection filter fails closed',
            JSON.stringify(error));
        }
      })();
    }
    return this.ready;
  }

  onReceiveMessage(notificationInfo: notificationExtensionSubscription.NotificationInfo): void {
    try {
      hilog.info(DOMAIN, TAG, 'onReceiveMessage raw: %{public}s', JSON.stringify(notificationInfo));

      const item: NotificationItem = new NotificationItem();
      item.notificationId = notificationInfo.hashCode;
      item.appBundle = notificationInfo.bundleName;
      item.appName = notificationInfo.appName ?? notificationInfo.bundleName;
      item.title = notificationInfo.content.title;
      item.content = notificationInfo.content.text;
      item.rawText = JSON.stringify(notificationInfo);
      item.timestamp = notificationInfo.deliveryTime ?? Date.now();
      item.groupName = notificationInfo.groupName ?? '';
      item.isProcessed = false;

      // 回调是同步签名，用 Promise 链避免阻塞系统通知分发
      this.ensureReady()
        .then((): Promise<void> => this.applyAppSelectionFilter(item))
        .catch((error: Error): void => {
          hilog.error(DOMAIN, TAG, 'Ingest failed: %{public}s', error.message);
        });
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'onReceiveMessage failed: %{public}s', JSON.stringify(error));
    }
  }

  /**
   * P0-01 应用选择过滤（fail-closed）：
   * 1) settingsReady=false（init 失败）→ 丢弃该条系统通知并记 error 日志；
   * 2) enabled_apps 读取抛出异常 → 丢弃并记 error 日志（fail-closed）；
   * 3) 未启用应用 → 在去重/入库/AI 提炼之前丢弃，不进入后续任何链路；
   * 4) 启用应用 → 保持原有 parseSenderAndGroup → onNotificationReceived 链路不变；
   * 5) 手动注入与分享入口不经过本方法，不受影响；
   * 6) 存量脏 JSON 由 SettingsService.parseStringArray 按既有契约回退默认双应用并记
   *    HiLog（非「全部放行」），本方法不修改任何设置默认值。
   */
  private async applyAppSelectionFilter(item: NotificationItem): Promise<void> {
    if (!this.settingsReady) {
      hilog.error(DOMAIN, TAG,
        'App-selection filter fail-closed (settings not ready), dropped bundle: %{public}s', item.appBundle);
      return;
    }
    let enabledApps: string[];
    try {
      enabledApps = await SettingsService.getInstance().getEnabledApps();
    } catch (error) {
      hilog.error(DOMAIN, TAG,
        'Read enabled_apps failed: %{public}s; fail-closed drop bundle: %{public}s',
        JSON.stringify(error), item.appBundle);
      return;
    }
    if (!enabledApps.includes(item.appBundle)) {
      hilog.info(DOMAIN, TAG, 'App not enabled by user selection, dropped bundle: %{public}s', item.appBundle);
      return;
    }
    const parsed = this.listener.parseSenderAndGroup(item.title + ' ' + item.content);
    item.sender = parsed.sender;
    if (!item.groupName) {
      item.groupName = parsed.groupName;
    }
    await this.listener.onNotificationReceived(item);
  }

  onCancelMessages(hashCodes: string[]): void {
    hilog.info(DOMAIN, TAG, 'onCancelMessages count: %{public}d', hashCodes.length);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onDestroy');
  }
}
