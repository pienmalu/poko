import AppKit
import ApplicationServices

/// 文字を入れようとしている場所（前にあるアプリで選ばれている入力欄）を、アクセシビリティで調べる。
/// 許可はアクセシビリティだけで足りる（貼り付けのために、もう持っている）。
enum Focus {
    /// この高さまでの入力欄は、欄の枠に合わせる。もっと高い欄（文書の本文など）では、カーソルの行に合わせる。
    static let fieldHeight: CGFloat = 140

    /// 入力欄（またはカーソルの行）の枠を、画面の座標（左下が原点）で返す。わからなければ nil。
    /// 応答の遅いアプリで止まらないよう、主スレッドの外で呼ぶ。
    static func locate() -> NSRect? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // Electron のアプリ（Slack、VS Code など）は、こう頼むまで入力欄の情報を出さない。初回は出るまで 1 秒ほどかかる。
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        guard let focused = value(of: app, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let field = focused as! AXUIElement
        let frame = rect(position: axValue(of: field, kAXPositionAttribute), size: axValue(of: field, kAXSizeAttribute))
        if let frame, frame.height <= fieldHeight { return flipped(frame) }
        if let caret = caret(in: field) { return flipped(caret) }
        return nil
    }

    /// カーソルのある行の枠。大きさが 0 の答えを返すアプリが多いので、そのときは nil。
    private static func caret(in field: AXUIElement) -> CGRect? {
        guard let range = axValue(of: field, kAXSelectedTextRangeAttribute) else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            field, kAXBoundsForRangeParameterizedAttribute as CFString, range, &bounds) == .success,
            let bounds, CFGetTypeID(bounds) == AXValueGetTypeID()
        else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(bounds as! AXValue, .cgRect, &rect)
        guard rect.height > 4, rect.height < 80, rect.origin != .zero else { return nil }
        return rect
    }

    private static func value(of element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func axValue(of element: AXUIElement, _ attribute: String) -> AXValue? {
        guard let result = value(of: element, attribute), CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        return (result as! AXValue)
    }

    private static func rect(position: AXValue?, size: AXValue?) -> CGRect? {
        guard let position, let size else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &origin)
        AXValueGetValue(size, .cgSize, &extent)
        guard extent.width > 0, extent.height > 0 else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// アクセシビリティの座標（主画面の左上が原点、下向き）を、画面の座標（左下が原点、上向き）に直す。
    /// どの画面にも重ならなければ nil（隠れた欄や、画面の外の欄）。
    private static func flipped(_ rect: CGRect) -> NSRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        let flipped = NSRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        guard NSScreen.screens.contains(where: { $0.frame.intersects(flipped) }) else { return nil }
        return flipped
    }
}
