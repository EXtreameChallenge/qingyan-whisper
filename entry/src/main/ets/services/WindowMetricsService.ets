import { window, UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Layout } from '../constants/DesignTokens';

const DOMAIN = 0x0009;
const TAG = 'WindowMetrics';

/** 一次测量得到的窗口几何信息（全部为 vp） */
export interface WindowMetrics {
  widthVp: number;
  heightVp: number;
  /** 系统底部避让高度：手势条 / 三键导航条占据的高度 */
  avoidBottomVp: number;
  /** 系统顶部避让高度：状态栏 */
  avoidTopVp: number;
  /** 是否平板宽屏（>= Layout.BREAKPOINT_TABLET） */
  wide: boolean;
}

/**
 * 窗口几何与安全区测量。
 *
 * 为什么需要它：`expandSafeArea([SYSTEM],[BOTTOM])` 让内容画到物理底边之后，
 * 自绘 Dock 的固定 24vp 底距会把胶囊压进系统导航条区域——表现就是
 * 「底部一条色带露馅 + Dock 被小白条顶住」。固定常量无法覆盖不同设备的
 * 手势条/三键导航高度，必须运行时向窗口要真实避让区。
 *
 * 双通道取值：
 *   1) 静态值（measure 结果）：供**被路由打开**的页面在 build 时同步读取
 *      （此时测量早已完成，读到的就是真值）。
 *   2) @Provider/@Consumer：供 Index 子树在测量完成后响应式刷新。
 */
export class WindowMetricsService {
  private static bottomAvoidVp: number = 0;
  private static widthVp: number = 360;
  private static heightVp: number = 780;
  private static measured: boolean = false;

  /** 测量窗口几何。失败时保留上一次结果，绝不抛给调用方。 */
  static async measure(ctx: UIContext): Promise<WindowMetrics> {
    let width: number = WindowMetricsService.widthVp;
    let height: number = WindowMetricsService.heightVp;
    let avoidBottom: number = WindowMetricsService.bottomAvoidVp;
    let avoidTop: number = 0;
    try {
      const host: common.Context | undefined = ctx.getHostContext();
      if (host !== undefined && host !== null) {
        const win: window.Window = await window.getLastWindow(host);
        const props: window.WindowProperties = win.getWindowProperties();
        width = ctx.px2vp(props.windowRect.width);
        height = ctx.px2vp(props.windowRect.height);
        // 系统避让区：手势条 / 导航栏 / 状态栏
        // 注：本机 SDK（API 22 / HarmonyOS 6.0.2）枚举为 window.AvoidAreaType.TYPE_SYSTEM；
        // 新文档里的 WindowAvoidAreaType.SYSTEM 在此版本不存在（编译期 10505001）。
        const sysArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        avoidBottom = Math.max(0, ctx.px2vp(sysArea.bottomRect.height));
        avoidTop = Math.max(0, ctx.px2vp(sysArea.topRect.height));
        hilog.info(DOMAIN, TAG,
          'window %{public}d x %{public}d vp, avoid bottom=%{public}d top=%{public}d',
          Math.round(width), Math.round(height), Math.round(avoidBottom), Math.round(avoidTop));
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'measure failed, keep last known metrics: %{public}s', String(error));
    }
    WindowMetricsService.widthVp = width;
    WindowMetricsService.heightVp = height;
    WindowMetricsService.bottomAvoidVp = avoidBottom;
    WindowMetricsService.measured = true;
    const result: WindowMetrics = {
      widthVp: width,
      heightVp: height,
      avoidBottomVp: avoidBottom,
      avoidTopVp: avoidTop,
      wide: WindowMetricsService.isWide(width)
    };
    return result;
  }

  /**
   * R37：持续监听窗口尺寸变化（旋转 / 折叠展开 / 分屏拖动时都会触发）。
   * onForeground 兜底重测只能覆盖「离开过前台」的场景，窗口在运行中变宽
   * （如分屏拖过 840vp 阈值）必须靠事件驱动，否则 isWide 停在旧值。
   * 返回注销函数；页面在 aboutToAppear 注册、aboutToDisappear 注销。
   */
  static listen(ctx: UIContext, onChange: (m: WindowMetrics) => void): () => void {
    const cb = (): void => {
      WindowMetricsService.measure(ctx).then(onChange).catch(() => {
        // 测量失败时保留上次结果，静默
      });
    };
    const host: common.Context | undefined = ctx.getHostContext();
    if (host === undefined || host === null) {
      return () => {};
    }
    let registered: window.Window | undefined;
    window.getLastWindow(host).then((w: window.Window) => {
      registered = w;
      w.on('windowSizeChange', cb);
    }).catch(() => {
      // 取不到窗口就退化为无监听，仍有时机测量兜底
    });
    return () => {
      try {
        if (registered !== undefined) {
          registered.off('windowSizeChange', cb);
        }
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'unlisten windowSizeChange failed: %{public}s', String(error));
      }
    };
  }

  static isWide(widthVp?: number): boolean {
    const w: number = widthVp === undefined ? WindowMetricsService.widthVp : widthVp;
    return w >= Layout.BREAKPOINT_TABLET;
  }

  /**
   * R26：统一断点判定（红线：断点状态不得在各页面散落硬编码）。
   *
   * 入参是 `@Env(SystemProperties.BREAK_POINT)` 的 widthBreakpoint 实测形态：
   * 本机实测为**数值枚举**：xs/sm/md/lg/xl = 0/1/2/3/4，
   * 部分版本以字符串给出。lg 与 xl 均满足 >= 840vp；
   * md（600-839vp）不拆双栏，与 Layout.BREAKPOINT_TABLET 口径一致。
   */
  static isWideBp(bp: string): boolean {
    return bp === 'lg' || bp === 'xl' || bp === '3' || bp === '4';
  }

  static getWidthVp(): number {
    return WindowMetricsService.widthVp;
  }

  static getBottomAvoidVp(): number {
    return WindowMetricsService.bottomAvoidVp;
  }

  static hasMeasured(): boolean {
    return WindowMetricsService.measured;
  }

  /**
   * 自绘 Dock 的底部内边距。
   * 手势条区域不可放可点元素，故 Dock 必须整体落在避让区之上；
   * 取「避让高度 + 12vp 呼吸位」，且不小于设计基线 24vp（无避让设备上不被压扁）。
   */
  static dockBottomInset(): number {
    return Math.max(Layout.TAB_BAR_BOTTOM_MARGIN, WindowMetricsService.bottomAvoidVp + 12);
  }

  /** 底部渐隐遮罩高度：要盖住 Dock 底距 + 胶囊 + 一段渐变过渡 */
  static fadeHeight(): number {
    return WindowMetricsService.dockBottomInset() + Layout.TAB_BAR_HEIGHT + 44;
  }

  /**
   * List 的底部避让（contentEndOffset 用）。
   * 基线 120vp 已含 Dock，此处只追加系统避让高度——
   * 视口延伸到底边后，可滚动区比视觉区多出正好一个避让高度。
   */
  static listClearance(base: number = Layout.LIST_BOTTOM_CLEARANCE): number {
    return base + Math.round(WindowMetricsService.bottomAvoidVp);
  }
}
