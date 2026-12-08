import { authentication } from '@kit.AccountKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AgentPreferenceService } from './AgentPreferenceService';

const DOMAIN = 0x0000;
const TAG = 'AuthService';

/** 账号资料独立存储（不改动 AgentPreferenceService 的既有键空间） */
const STORE_PROFILE: string = 'auth_profile';
const KEY_NICK: string = 'nick_name';
const KEY_AVATAR: string = 'avatar_uri';

/** 登录/静默登录结果（ArkTS 严格模式：显式接口，不用匿名对象） */
export interface AuthResult {
  ok: boolean;
  unionId: string;
  message: string;
}

/** 账号资料（昵称/头像），来自 profile scope 授权，缺失时为空串 */
export interface AuthProfile {
  nickName: string;
  avatarUri: string;
}

/**
 * R20 缺口一：华为账号（AccountKit）真实接入。
 *
 * 全部走官方接口：
 *   - 显式登录：`LoginWithHuaweiIDButton` + `LoginWithHuaweiIDButtonController`（调用点在 ProfilePage）
 *   - 静默登录：`authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest()` + `forceLogin = false`
 *   - 昵称/头像：`createAuthorizationWithHuaweiIDRequest()` + `scopes = ['profile']`
 *
 * 诚实边界：真实登录成功依赖 module.json5 中 client_id（AGC 应用 ID）与签名证书指纹；
 * 本工程使用测试占位值 123456789，端到端授权 **NOT VERIFIED**（见交付报告）。
 */
export class AuthService {
  private static instance: AuthService | null = null;
  private pref: preferences.Preferences | null = null;
  private nickName: string = '';
  private avatarUri: string = '';
  /** 用户主动退出后抑制静默登录，避免「刚退出又被自动登回去」 */
  private loggedOutByUser: boolean = false;
  private agentPref: AgentPreferenceService = AgentPreferenceService.getInstance();

  private constructor() {}

  static getInstance(): AuthService {
    if (!AuthService.instance) {
      AuthService.instance = new AuthService();
    }
    return AuthService.instance;
  }

  async init(context: common.Context): Promise<void> {
    try {
      await this.agentPref.init(context);
      if (!this.pref) {
        this.pref = await preferences.getPreferences(context, STORE_PROFILE);
        this.nickName = await this.pref.get(KEY_NICK, '') as string;
        this.avatarUri = await this.pref.get(KEY_AVATAR, '') as string;
      }
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'init failed: %{public}s', String(error));
    }
  }

  isLoggedIn(): boolean {
    return this.agentPref.isLoggedInSync();
  }

  getUnionId(): string {
    return this.agentPref.getUnionIdSync();
  }

  getNickName(): string {
    return this.nickName;
  }

  getAvatarUri(): string {
    return this.avatarUri;
  }

  /** UnionID 脱敏展示：前 4 + **** + 后 4 */
  maskId(id: string): string {
    if (id.length === 0) {
      return '未获取';
    }
    if (id.length <= 8) {
      return id;
    }
    return id.substring(0, 4) + '****' + id.substring(id.length - 4);
  }

  /**
   * R25：华为账号错误码 → 可执行的中文说明。
   *
   * 只对**已实证**的码做具名解释，其余一律走通用兜底：
   * 编造错误码含义会让排障走向错误方向，比不解释更糟。
   *
   * 1001500001 = Failed to check the fingerprint of the app bundle
   *   → 应用签名证书 SHA256 与 AGC 登记的不一致，或 client_id 仍是占位值。
   */
  static describeAuthError(code: number): string {
    if (code === 1001500001) {
      return '应用指纹校验失败（1001500001）：请到 AGC「项目设置 → 常规 → SHA256 证书指纹」核对签名证书，并确认 module.json5 的 client_id 为真实 App ID';
    }
    return '错误码 ' + code;
  }

  /**
   * 静默登录：forceLogin=false 时，若本机已登录华为账号且此前授权过，则不弹任何页面直接返回凭据；
   * 未登录账号 / 未授权时抛出错误码（不弹出登录页），由调用方降级为"未登录"。
   */
  async silentLogin(context: common.Context): Promise<AuthResult> {
    if (this.loggedOutByUser) {
      return { ok: false, unionId: '', message: '用户已主动退出，跳过静默登录' };
    }
    try {
      const provider: authentication.HuaweiIDProvider = new authentication.HuaweiIDProvider();
      const request: authentication.LoginWithHuaweiIDRequest = provider.createLoginWithHuaweiIDRequest();
      request.forceLogin = false;
      request.state = 'ni_r20_' + Date.now().toString();
      const controller: authentication.AuthenticationController =
        new authentication.AuthenticationController(context);
      const response: authentication.AuthenticationResponse = await controller.executeRequest(request);
      const loginResponse: authentication.LoginWithHuaweiIDResponse =
        response as authentication.LoginWithHuaweiIDResponse;
      const credential: authentication.LoginWithHuaweiIDCredential | undefined = loginResponse.data;
      if (!credential || credential.unionID.length === 0) {
        hilog.warn(DOMAIN, TAG, 'Silent login returned empty credential');
        return { ok: false, unionId: '', message: '静默登录未返回 UnionID' };
      }
      await this.persistLogin(credential.unionID);
      hilog.info(DOMAIN, TAG, 'Silent login success, unionID=%{public}s', this.maskId(credential.unionID));
      return { ok: true, unionId: credential.unionID, message: '静默登录成功' };
    } catch (error) {
      const err = error as BusinessError;
      // R25：1001500001（指纹校验失败）必须显式打出可执行提示，而不是只留一个码
      if (err.code === 1001500001) {
        hilog.error(DOMAIN, TAG, 'Silent login fingerprint check FAILED: code=%{public}d — %{public}s',
          err.code, AuthService.describeAuthError(err.code));
      } else {
        hilog.warn(DOMAIN, TAG, 'Silent login unavailable: code=%{public}d msg=%{public}s',
          err.code, String(err.message));
      }
      return { ok: false, unionId: '', message: AuthService.describeAuthError(err.code) };
    }
  }

  /** 官方按钮回调成功后统一落盘（UnionID 存 Preferences，供应用锁/资料页读取） */
  async persistLogin(unionId: string): Promise<void> {
    this.loggedOutByUser = false;
    await this.agentPref.setLoginState(true, unionId);
  }

  /**
   * 拉取昵称/头像（profile scope）。需 AGC 配置的真实 client_id 才会成功；
   * 失败仅记录日志并返回空资料，不阻塞登录主流程。
   */
  async fetchProfile(context: common.Context): Promise<AuthProfile> {
    const empty: AuthProfile = { nickName: '', avatarUri: '' };
    try {
      const provider: authentication.HuaweiIDProvider = new authentication.HuaweiIDProvider();
      const request: authentication.AuthorizationWithHuaweiIDRequest =
        provider.createAuthorizationWithHuaweiIDRequest();
      request.scopes = ['profile'];
      request.forceAuthorization = false;
      request.state = 'ni_r20_profile_' + Date.now().toString();
      const controller: authentication.AuthenticationController =
        new authentication.AuthenticationController(context);
      const response: authentication.AuthenticationResponse = await controller.executeRequest(request);
      const authResponse: authentication.AuthorizationWithHuaweiIDResponse =
        response as authentication.AuthorizationWithHuaweiIDResponse;
      const credential: authentication.AuthorizationWithHuaweiIDCredential | undefined = authResponse.data;
      if (!credential) {
        return empty;
      }
      this.nickName = credential.nickName ?? '';
      this.avatarUri = credential.avatarUri ?? '';
      if (this.pref) {
        await this.pref.put(KEY_NICK, this.nickName);
        await this.pref.put(KEY_AVATAR, this.avatarUri);
        await this.pref.flush();
      }
      const profile: AuthProfile = { nickName: this.nickName, avatarUri: this.avatarUri };
      return profile;
    } catch (error) {
      const err = error as BusinessError;
      if (err.code === 1001500001) {
        hilog.error(DOMAIN, TAG, 'Profile scope fingerprint check FAILED: code=%{public}d — %{public}s',
          err.code, AuthService.describeAuthError(err.code));
      } else {
        hilog.warn(DOMAIN, TAG, 'Profile scope unavailable: code=%{public}d msg=%{public}s',
          err.code, String(err.message));
      }
      return empty;
    }
  }

  /** 退出登录：清空登录态、UnionID 与本地资料缓存 */
  async logout(): Promise<void> {
    this.loggedOutByUser = true;
    await this.agentPref.setLoginState(false, '');
    this.nickName = '';
    this.avatarUri = '';
    if (this.pref) {
      try {
        await this.pref.put(KEY_NICK, '');
        await this.pref.put(KEY_AVATAR, '');
        await this.pref.flush();
      } catch (error) {
        hilog.error(DOMAIN, TAG, 'logout persist failed: %{public}s', String(error));
      }
    }
  }
}
