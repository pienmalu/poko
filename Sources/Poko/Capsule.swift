import AppKit
import QuartzCore

/// 録っている間だけ、入力欄のすぐ上に出す帯。
///
/// - 押して離すと、点から膨らんで出る。左の 5 本の波が声に合わせて伸び、縁がかすかに光る
/// - 一息つくごとに、その区間の文が浮かび上がる（推敲の前なので少し薄い）。長くなれば古いほうが左へ流れる
/// - 止めると波が左から右へ渡り、文の上を光が通る（推敲している）
/// - 推敲が終わると、消えた字が縮んで消え、文が白くなり、入力欄へ沈んで消える（同時に貼る）
///
/// 窓は 1 つを使い回し、クリックを受けず、前にも出ない（貼り先を奪わない）。
/// 動きは Core Animation に任せ、毎コマの描き直しはしない。録っていない間は何も動かない。
@MainActor
final class Capsule {
    // 形（pt）
    static let height: CGFloat = 40
    static let maxText: CGFloat = 440
    private static let barsLeft: CGFloat = 15
    private static let barWidth: CGFloat = 3
    private static let barPitch: CGFloat = 6
    private static let textLeft: CGFloat = 53
    private static let textRight: CGFloat = 18
    private static let fade: CGFloat = 28
    private static let margin: CGFloat = 28  // 光の広がりのぶん
    private static let sink: CGFloat = 14  // 入力欄へ沈むぶん
    private static let gap: CGFloat = 8  // 入力欄との間
    private static let emptyWidth = barsLeft * 2 + barPitch * 4 + barWidth
    static let maxWidth = textLeft + maxText + textRight
    private static let dot: CGFloat = 3
    private static let tallest: CGFloat = 20
    private static let weights: [CGFloat] = [0.42, 0.74, 1, 0.74, 0.42]
    /// 貼り終えたときの波形（メニューバーのアイコンと同じ形）。
    private static let rest: [CGFloat] = [5, 9, 13, 9, 5]

    // 色（墨色の地に、Poko の青）
    private static let ink = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.135, alpha: 0.94)
    private static let blue = NSColor(srgbRed: 0.50, green: 0.71, blue: 1.0, alpha: 1)
    private static let draft = NSColor(white: 1, alpha: 0.62)
    private static let final = NSColor(white: 1, alpha: 0.96)
    private static let alarm = NSColor(srgbRed: 1, green: 0.58, blue: 0.54, alpha: 1)
    private static let font = NSFont.systemFont(ofSize: 15)
    private static let lineHeight = ceil(font.ascender - font.descender) + 2

    private let panel: NSPanel
    private let body = CALayer()
    private let sheen = CAGradientLayer()
    private var bars: [CALayer] = []
    private let window = CALayer()  // 文が見える範囲
    private let fadeMask = CAGradientLayer()
    private let host = CALayer()  // 推敲中の光を当てる
    private let shimmer = CAGradientLayer()
    private let strip = CALayer()  // 文の切れはしを並べる。長くなれば左へずらす

    private var runs: [CATextLayer] = []
    private var lines: [String] = []
    private var shown = ""
    private var total: CGFloat = 0
    private var take = 0
    private var target: NSRect?
    private var centered = false
    private var below = false
    private var lastHeard: CFTimeInterval = 0
    private var level: CGFloat = 0
    private(set) var isVisible = false
    /// 出すと決まり、入力欄の位置の答えを待っている。
    private var waiting = false
    /// 声の大きさを波に映す間（出してから、止めるまで）。
    private var listening = false

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.canHide = false  // Poko は前に出るとすぐ隠れる。そのときに帯まで隠さない
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let view = NSView()
        view.wantsLayer = true
        panel.contentView = view
        let root = view.layer!

        body.backgroundColor = Self.ink.cgColor
        body.cornerRadius = Self.height / 2
        body.borderWidth = 1
        body.borderColor = Self.blue.withAlphaComponent(0.3).cgColor
        body.shadowColor = Self.blue.cgColor
        body.shadowRadius = 14
        body.shadowOffset = .zero
        body.shadowOpacity = 0.2
        root.addSublayer(body)

        // 左上からの光（アプリのアイコンの飴と同じ向き）。
        sheen.colors = [NSColor(white: 1, alpha: 0.10).cgColor, NSColor(white: 1, alpha: 0).cgColor]
        sheen.startPoint = CGPoint(x: 0.2, y: 1)
        sheen.endPoint = CGPoint(x: 0.35, y: 0.45)
        sheen.cornerRadius = Self.height / 2
        body.addSublayer(sheen)

        for i in 0..<5 {
            let bar = CALayer()
            bar.backgroundColor = Self.blue.cgColor
            bar.cornerRadius = Self.barWidth / 2
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.dot)
            bar.position = CGPoint(x: Self.barsLeft + CGFloat(i) * Self.barPitch + Self.barWidth / 2, y: Self.height / 2)
            body.addSublayer(bar)
            bars.append(bar)
        }

        window.masksToBounds = true
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        fadeMask.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
        window.mask = fadeMask
        body.addSublayer(window)
        window.addSublayer(host)
        host.addSublayer(strip)
        strip.anchorPoint = .zero

        shimmer.startPoint = CGPoint(x: 0, y: 0.5)
        shimmer.endPoint = CGPoint(x: 1, y: 0.5)
        let dim = NSColor(white: 0, alpha: 0.38).cgColor
        shimmer.colors = [dim, dim, NSColor.black.cgColor, dim, dim]

        layout(animated: false)
    }

    // MARK: 流れ

    /// 押した瞬間。前の中身を片づける（ショートカットかもしれないので、まだ出さない）。
    func prepare() {
        if isVisible || waiting { hide() } else { reset() }
        take += 1
        target = nil
    }

    /// ショートカットでないと決まった。入力欄の位置を調べてから出す。
    /// ショートカットのたびにほかのアプリへ尋ねないよう、調べるのはここで初めて。
    func show() {
        guard !isVisible, !waiting else { return }
        waiting = true
        listening = true
        let current = take
        locate(take: current, retry: true)
        // 答えが遅いアプリでは待たずに、画面の下の真ん中に出しておく（わかったら動かす）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.take == current else { return }
                self.reveal()
            }
        }
    }

    /// まだ出ていなければ、いまわかっている場所にすぐ出す。
    private func reveal() {
        guard !isVisible else { return }
        waiting = false
        isVisible = true
        place(animated: false)
        panel.orderFrontRegardless()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.opacity = 1
        body.transform = CATransform3DIdentity
        CATransaction.commit()
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.duration = 0.16
        body.add(appear, forKey: "appear")
        if !calm {
            let pop = CASpringAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.45
            pop.toValue = 1
            pop.damping = 16
            pop.stiffness = 280
            pop.duration = pop.settlingDuration
            body.add(pop, forKey: "pop")
        }
    }

    /// 声の大きさ（0〜1）。録音のたびに届く。
    func hear(_ input: Float) {
        guard listening else { return }  // 止めた後も 0.2 秒は録り続けるので、その間の声で波を戻さない
        let now = CACurrentMediaTime()
        level = max(CGFloat(input), level * 0.6)  // 上がるのは速く、下がるのはゆっくり
        guard now - lastHeard >= 0.08 else { return }  // 描き直しは 1 秒に 12 回まで
        lastHeard = now
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        for (i, bar) in bars.enumerated() {
            let sway = 0.6 + 0.4 * CGFloat.random(in: 0...1)  // 揃って伸びないように揺らし、生きた声に見せる
            bar.bounds.size.height = Self.dot + (Self.tallest - Self.dot) * level * Self.weights[i] * sway
        }
        body.shadowOpacity = Float(0.15 + 0.6 * level)
        body.borderColor = Self.blue.withAlphaComponent(0.25 + 0.45 * level).cgColor
        CATransaction.commit()
    }

    /// 区間を 1 つ認識した。その文を足す。
    func add(_ line: String) {
        lines.append(line)
        let joined = Transcript.join(lines)
        guard joined.count > shown.count, joined.hasPrefix(shown) else { return }
        let piece = String(joined.dropFirst(shown.count))
        shown = joined
        let run = text(piece, color: Self.draft, at: total)
        total += measure(piece)
        strip.addSublayer(run)
        runs.append(run)
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.duration = 0.4
        run.add(appear, forKey: "appear")
        if !calm {
            let rise = CABasicAnimation(keyPath: "position.x")
            rise.fromValue = run.position.x + 10
            rise.duration = 0.4
            rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
            run.add(rise, forKey: "rise")
        }
        layout(animated: true)
    }

    /// 止めた。推敲が終わるまで、波を渡らせ、文に光を通す。
    func think() {
        reveal()
        listening = false
        level = 0
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        body.shadowOpacity = 0.25
        body.borderColor = Self.blue.withAlphaComponent(0.35).cgColor
        for bar in bars { bar.bounds.size.height = Self.dot }
        CATransaction.commit()

        let start = CACurrentMediaTime()
        for (i, bar) in bars.enumerated() {
            let wave = CAKeyframeAnimation(keyPath: "bounds.size.height")
            wave.values = [Self.dot, Self.dot + 7, Self.dot, Self.dot]
            wave.keyTimes = [0, 0.22, 0.45, 1]
            wave.duration = 0.9
            wave.repeatCount = .infinity
            wave.beginTime = start + Double(i) * 0.09
            wave.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
            bar.add(wave, forKey: "wave")
        }

        host.mask = shimmer
        layoutShimmer()
        if calm {
            shimmer.locations = [0, 0.5, 0.5, 0.5, 1]
        } else {
            let sweep = CABasicAnimation(keyPath: "locations")
            sweep.fromValue = [-0.6, -0.45, -0.3, -0.15, 0]
            sweep.toValue = [1, 1.15, 1.3, 1.45, 1.6]
            sweep.duration = 1.3
            sweep.repeatCount = .infinity
            shimmer.add(sweep, forKey: "sweep")
        }
    }

    /// 推敲が終わった。消えた字を縮めて消し、足された字を浮かばせ、文を白くする。終わるまで待つ。
    func settle(to text: String) async {
        stopThinking()
        let duration = 0.4
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        for (bar, height) in zip(bars, Self.rest) { bar.bounds.size.height = height }
        CATransaction.commit()

        if text != shown {
            morph(to: text, duration: duration)
        } else {
            CATransaction.begin()
            CATransaction.setAnimationDuration(duration)
            for run in runs { run.foregroundColor = Self.final.cgColor }
            CATransaction.commit()
        }
        try? await Task.sleep(for: .seconds(duration))
    }

    /// 入力欄へ沈んで消える（呼んだ側は同時に貼る）。
    func leave() {
        guard isVisible else { return }
        let current = take
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.22)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeIn))
        body.opacity = 0
        if !calm {
            body.transform = CATransform3DMakeTranslation(0, below ? Self.sink : -Self.sink, 0)
        }
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, take == current else { return }
            hide()
        }
    }

    /// 文の代わりに一言を出し、少し見せてから消す（聞き取れなかったとき、失敗したとき）。
    func say(_ message: String, failed: Bool) {
        reveal()
        listening = false
        stopThinking()
        clearRuns()
        let run = text(message, color: failed ? Self.alarm : Self.draft, at: 0)
        strip.addSublayer(run)
        runs.append(run)
        total = measure(message)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        for bar in bars { bar.bounds.size.height = Self.dot }
        if failed {
            for bar in bars { bar.backgroundColor = Self.alarm.cgColor }
            body.borderColor = Self.alarm.withAlphaComponent(0.6).cgColor
            body.shadowColor = Self.alarm.cgColor
            body.shadowOpacity = 0.35
        }
        CATransaction.commit()
        layout(animated: true)
        let current = take
        DispatchQueue.main.asyncAfter(deadline: .now() + (failed ? 3 : 1.6)) { [weak self] in
            guard let self, take == current else { return }
            leave()
        }
    }

    /// すぐ消す（ショートカットだったとき）。
    func hide() {
        take += 1
        isVisible = false
        waiting = false
        listening = false
        panel.orderOut(nil)
        reset()
    }

    // MARK: 中身

    private func reset() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stopThinking()
        clearRuns()
        level = 0
        for bar in bars {
            bar.bounds.size.height = Self.dot
            bar.backgroundColor = Self.blue.cgColor
        }
        body.removeAllAnimations()
        body.opacity = 1
        body.transform = CATransform3DIdentity
        body.borderColor = Self.blue.withAlphaComponent(0.3).cgColor
        body.shadowColor = Self.blue.cgColor
        body.shadowOpacity = 0.2
        layout(animated: false)
        CATransaction.commit()
    }

    private func clearRuns() {
        for run in runs { run.removeFromSuperlayer() }
        runs = []
        lines = []
        shown = ""
        total = 0
    }

    private func stopThinking() {
        for bar in bars { bar.removeAnimation(forKey: "wave") }
        shimmer.removeAllAnimations()
        host.mask = nil
    }

    /// 推敲の前の文から後の文へ。残る字は新しい位置へ動き、消える字は縮んで消え、足される字は浮かぶ。
    private func morph(to polished: String, duration: Double) {
        let pieces = TextDiff.pieces(from: shown, to: polished)
        var before: CGFloat = 0
        var after: CGFloat = 0
        var moves: [(layer: CATextLayer, to: CGFloat)] = []
        var drops: [CATextLayer] = []
        var adds: [CATextLayer] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for run in runs { run.removeFromSuperlayer() }
        runs = []
        for piece in pieces {
            let width = measure(piece.text)
            switch piece.kind {
            case .keep:
                let layer = text(piece.text, color: Self.draft, at: before)
                moves.append((layer, after))
                before += width
                after += width
            case .drop:
                drops.append(text(piece.text, color: Self.draft, at: before))
                before += width
            case .add:
                let layer = text(piece.text, color: Self.final, at: after)
                layer.opacity = 0
                adds.append(layer)
                after += width
            }
        }
        for layer in moves.map(\.layer) + drops + adds { strip.addSublayer(layer) }
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        for (layer, x) in moves {
            layer.position.x = x
            layer.foregroundColor = Self.final.cgColor
        }
        for layer in drops {
            layer.opacity = 0
            if !calm { layer.transform = CATransform3DMakeScale(0.6, 0.6, 1) }
        }
        for layer in adds { layer.opacity = 1 }
        runs = moves.map(\.layer) + adds
        shown = polished
        total = after
        layout(animated: true)
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            for layer in drops { layer.removeFromSuperlayer() }
        }
    }

    private func text(_ string: String, color: NSColor, at x: CGFloat) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = string
        layer.font = Self.font
        layer.fontSize = Self.font.pointSize
        layer.foregroundColor = color.cgColor
        layer.contentsScale = panel.backingScaleFactor
        layer.anchorPoint = .zero
        layer.bounds = CGRect(x: 0, y: 0, width: ceil(measure(string)) + 2, height: Self.lineHeight)
        layer.position = CGPoint(x: x, y: (Self.height - Self.lineHeight) / 2)
        return layer
    }

    private func measure(_ string: String) -> CGFloat {
        NSAttributedString(string: string, attributes: [.font: Self.font]).size().width
    }

    // MARK: 形と置き場所

    private var bodyWidth: CGFloat {
        total == 0 ? Self.emptyWidth : Self.textLeft + min(total, Self.maxText) + Self.textRight
    }

    private func layout(animated: Bool) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.35)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        let width = bodyWidth
        let shift = centered ? (Self.maxWidth - width) / 2 : 0
        body.frame = CGRect(x: Self.margin + shift, y: Self.margin + Self.sink, width: width, height: Self.height)
        body.shadowPath = CGPath(roundedRect: body.bounds, cornerWidth: Self.height / 2, cornerHeight: Self.height / 2, transform: nil)
        sheen.frame = body.bounds
        let visible = min(total, Self.maxText)
        window.frame = CGRect(x: Self.textLeft, y: 0, width: visible, height: Self.height)
        fadeMask.frame = window.bounds
        let overflow = total > Self.maxText
        fadeMask.locations = [0, overflow ? NSNumber(value: Double(Self.fade / Self.maxText)) : 0, 1]
        host.frame = window.bounds
        strip.position = CGPoint(x: visible - total, y: 0)
        layoutShimmer()
        CATransaction.commit()
    }

    private func layoutShimmer() {
        shimmer.frame = host.bounds
    }

    /// 帯の左下（真ん中に置くときは下の真ん中）を置く点を決め、窓をそこへ動かす。
    private func place(animated: Bool) {
        let width = Self.maxWidth + Self.margin * 2
        let height = Self.height + Self.margin * 2 + Self.sink
        var anchor: NSPoint
        if let field = target, let screen = NSScreen.screens.first(where: { $0.frame.intersects(field) }) {
            let area = screen.visibleFrame
            var y = field.maxY + Self.gap
            below = y + Self.height > area.maxY - 4  // 上に場所がなければ、欄の下に出す
            if below { y = field.minY - Self.gap - Self.height }
            y = min(max(y, area.minY + 4), area.maxY - Self.height - 4)
            let x = min(max(field.minX, area.minX + 8), area.maxX - Self.maxWidth - 8)
            anchor = NSPoint(x: x, y: y)
            centered = false
        } else {
            // 入力欄がわからなければ、マウスのある画面の下の真ん中に出す。
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
            let area = screen?.visibleFrame ?? .zero
            anchor = NSPoint(x: area.midX - Self.maxWidth / 2, y: area.minY + 96)
            centered = true
            below = false
        }
        let frame = NSRect(x: anchor.x - Self.margin, y: anchor.y - Self.margin - Self.sink, width: width, height: height)
        if animated && isVisible && !calm {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: false)
        }
        let scale = panel.backingScaleFactor
        for run in runs { run.contentsScale = scale }
        layout(animated: animated && isVisible)
    }

    /// 前にあるアプリの入力欄を、主スレッドの外で調べる。Electron のアプリは初回に答えが遅れるので、一度だけ待って聞き直す。
    private func locate(take current: Int, retry: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            let field = Focus.locate()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.located(field, take: current, retry: retry) }
            }
        }
    }

    private func located(_ field: NSRect?, take current: Int, retry: Bool) {
        guard take == current else { return }
        if let field {
            target = field
            if isVisible { place(animated: true) } else { reveal() }
        } else if retry {
            reveal()  // Electron のアプリの初回など。いったん画面の下に出し、聞き直してわかれば動かす
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.take == current else { return }
                    self.locate(take: current, retry: false)
                }
            }
        }
    }
}
