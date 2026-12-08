import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const DOMAIN = 0x0006;
const TAG = 'CrashLogger';
const MAX_LOGS = 50;

export interface CrashLog {
  timestamp: number;
  type: string;
  message: string;
  stack: string;
}

export class CrashLogger {
  private static instance: CrashLogger | null = null;
  private pref: preferences.Preferences | null = null;

  private constructor() {}

  static getInstance(): CrashLogger {
    if (!CrashLogger.instance) {
      CrashLogger.instance = new CrashLogger();
    }
    return CrashLogger.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    this.pref = await preferences.getPreferences(context, 'crash_logs');
  }

  async logCrash(type: string, message: string, stack: string): Promise<void> {
    try {
      hilog.error(DOMAIN, TAG, 'Crash logged: %{public}s - %{public}s', type, message);

      const log: CrashLog = {
        timestamp: Date.now(),
        type: type,
        message: message,
        stack: stack
      };

      if (!this.pref) {
        return;
      }

      // 读取现有日志
      const rawLogs = await this.pref.get('logs', '[]') as string;
      let logs: CrashLog[] = JSON.parse(rawLogs);

      // 添加新日志
      logs.unshift(log);

      // 只保留最新的MAX_LOGS条
      if (logs.length > MAX_LOGS) {
        logs = logs.slice(0, MAX_LOGS);
      }

      // 保存
      await this.pref.put('logs', JSON.stringify(logs));
      await this.pref.flush();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Failed to save crash log: %{public}s', JSON.stringify(e));
    }
  }

  async getRecentLogs(): Promise<CrashLog[]> {
    if (!this.pref) {
      return [];
    }
    const rawLogs = await this.pref.get('logs', '[]') as string;
    try {
      const parsed: CrashLog[] = JSON.parse(rawLogs) as CrashLog[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'Parse crash logs failed, return empty: %{public}s', String(error));
      return [];
    }
  }

  async clearLogs(): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put('logs', '[]');
      await this.pref.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'Clear crash logs failed: %{public}s', String(error));
    }
  }
}
