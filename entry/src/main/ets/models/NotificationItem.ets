/**
 * 通知数据模型
 */
@ObservedV2
export class NotificationItem {
  @Trace id: number = 0;
  @Trace notificationId: string = '';
  @Trace appName: string = '';
  @Trace appBundle: string = '';
  @Trace sender: string = '';
  @Trace groupName: string = '';
  @Trace title: string = '';
  @Trace content: string = '';
  @Trace timestamp: number = 0;
  @Trace rawText: string = '';
  @Trace isProcessed: boolean = false;
}
