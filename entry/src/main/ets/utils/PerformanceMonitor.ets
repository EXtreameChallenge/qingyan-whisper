import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0008;
const TAG = 'PerformanceMonitor';

export class PerformanceMonitor {
  private static startTime: number = 0;

  static start(): void {
    PerformanceMonitor.startTime = Date.now();
  }

  static end(tag: string): number {
    const duration = Date.now() - PerformanceMonitor.startTime;
    hilog.info(DOMAIN, TAG, '%{public}s took %{public}dms', tag, duration);
    return duration;
  }

  static async measure<T>(tag: string, task: () => Promise<T>): Promise<T> {
    PerformanceMonitor.start();
    const result = await task();
    PerformanceMonitor.end(tag);
    return result;
  }
}
