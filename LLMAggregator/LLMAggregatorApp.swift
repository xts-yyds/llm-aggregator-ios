import SwiftUI
import UIKit
import QuartzCore
import CoreText

/// 高刷锁最高：CADisplayLink 以 preferredFrameRateRange
/// （minimum 80 / preferred 120 / maximum 120）常驻主 RunLoop，
/// 把 ProMotion 屏幕钉在系统允许的最高档，不让系统在流式输出/
/// 滚动时自行降到低帧率。配合 Info.plist 的
/// CADisableMinimumFrameDurationOnPhone=true（解除 iPhone 上
/// 动画最小帧时长限制）。App 进后台暂停、回前台恢复，不空转。
/// 设置页不显示任何高刷小字，功能保留、界面不提。
final class HighRefreshLock {
    static let shared = HighRefreshLock()
    private var displayLink: CADisplayLink?

    private init() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification, object: nil)
    }

    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, preferred: 120, maximum: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick() {
        // 空回调：display link 本身以最高帧率范围运行即锁住刷新率，
        // SwiftUI 动画/滚动/WKWebView 都不被人为限帧
    }

    @objc private func appDidBecomeActive() { start() }

    @objc private func appWillResignActive() {
        displayLink?.invalidate()
        displayLink = nil
    }
}

@main
struct LLMAggregatorApp: App {
    @StateObject private var store = ChatStore()

    init() {
        Self.registerBundledFont()
        HighRefreshLock.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .font(.app(.body))
        }
    }

    /// 班马楷体已在 Info.plist 的 UIAppFonts 注册，这里再运行时注册一遍兜底
    private static func registerBundledFont() {
        guard let url = Bundle.main.url(forResource: "W5", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}
