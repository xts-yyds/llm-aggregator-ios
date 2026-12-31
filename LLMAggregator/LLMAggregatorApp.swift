import SwiftUI
import CoreText

@main
struct LLMAggregatorApp: App {
    @StateObject private var store = ChatStore()

    init() {
        Self.registerBundledFont()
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
