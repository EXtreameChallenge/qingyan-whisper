import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const STORE: string = 'agent_pref';
const KEY_EXTRACT_PREF: string = 'extract_pref';
const KEY_APP_LOCK: string = 'app_lock';
const KEY_LOGGED_IN: string = 'logged_in';
const KEY_UNION_ID: string = 'union_id';

/**
 * R19 阶段三：Agent 偏好记忆（轻量级 RAG 的"用户自定义规则"）与应用锁开关。
 * 独立 preferences 文件，不改动既有 SettingsService。
 * 提供同步缓存读取，供请求构造（系统提示词拼接）在同步路径中使用。
 */
export class AgentPreferenceService {
  private static instance: AgentPreferenceService | null = null;
  private pref: preferences.Preferences | null = null;
  /** 同步缓存：保存/加载后立即更新，供 buildSystemPrompt 同步读取 */
  private cachedPref: string = '';
  private cachedLock: boolean = false;
  private cachedLoggedIn: boolean = false;
  private cachedUnionId: string = '';

  private constructor() {}

  static getInstance(): AgentPreferenceService {
    if (!AgentPreferenceService.instance) {
      AgentPreferenceService.instance = new AgentPreferenceService();
    }
    return AgentPreferenceService.instance;
  }

  async init(context: common.Context): Promise<void> {
    if (!this.pref) {
      this.pref = await preferences.getPreferences(context, STORE);
      this.cachedPref = await this.pref.get(KEY_EXTRACT_PREF, '') as string;
      this.cachedLock = await this.pref.get(KEY_APP_LOCK, false) as boolean;
      this.cachedLoggedIn = await this.pref.get(KEY_LOGGED_IN, false) as boolean;
      this.cachedUnionId = await this.pref.get(KEY_UNION_ID, '') as string;
    }
  }

  /** 同步读取（请求构造路径用） */
  getExtractPrefSync(): string {
    return this.cachedPref;
  }

  isAppLockSync(): boolean {
    return this.cachedLock;
  }

  async getExtractPref(): Promise<string> {
    return this.cachedPref;
  }

  async setExtractPref(value: string): Promise<void> {
    this.cachedPref = value;
    if (this.pref) {
      await this.pref.put(KEY_EXTRACT_PREF, value);
      await this.pref.flush();
    }
  }

  isLoggedInSync(): boolean {
    return this.cachedLoggedIn;
  }

  getUnionIdSync(): string {
    return this.cachedUnionId;
  }

  /** 登录成功后落盘 UnionID（本地唯一标识），退出时清除 */
  async setLoginState(loggedIn: boolean, unionId: string): Promise<void> {
    this.cachedLoggedIn = loggedIn;
    this.cachedUnionId = loggedIn ? unionId : '';
    if (this.pref) {
      await this.pref.put(KEY_LOGGED_IN, loggedIn);
      await this.pref.put(KEY_UNION_ID, this.cachedUnionId);
      await this.pref.flush();
    }
  }

  async isAppLockEnabled(): Promise<boolean> {
    return this.cachedLock;
  }

  async setAppLock(enabled: boolean): Promise<void> {
    this.cachedLock = enabled;
    if (this.pref) {
      await this.pref.put(KEY_APP_LOCK, enabled);
      await this.pref.flush();
    }
  }
}
