import AppKit

/// Poko: キーを押して話し、もう一度押すと、カーソル位置へ文字が入る。
/// 音声は Mac の外に出さない。文字を外に送るのは、推敲に Claude か ChatGPT を選んだときだけ。
@main
enum PokoMain {
    static func main() {
        signal(SIGPIPE, SIG_IGN)  // speech が先に終わっても、書き込み側のこのアプリは落ちないように
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)  // Dock にも出す
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var poko: Poko?

    func applicationDidFinishLaunching(_ notification: Notification) {
        poko = Poko()
        poko?.launch()
    }

    /// Poko には窓がないので、前に出たら（起動したとき、Dock のアイコンを押したとき、⌘Tab で選んだとき）すぐ隠して、
    /// 前のアプリに戻す。前に残ると、話した文の貼り先がなくなる。
    func applicationDidBecomeActive(_ notification: Notification) {
        DispatchQueue.main.async { NSApp.hide(nil) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        poko?.shutDown()  // 推敲の llama-server を残さない
    }
}

/// 部品をつなぐ。キー → 録音 → 認識 → 貼り付け。
@MainActor
final class Poko {
    /// 1回に録れる長さ。達したら、もう一度押すのを待たずに認識する。
    static let longest: TimeInterval = 180
    /// 止めてから録り続ける長さ。
    static let tail: TimeInterval = 0.2

    private let files = EngineFiles.locate()
    private let recorder = Recorder()
    private var flow = PushToTalk()
    private var session: Transcription?
    /// 何回目の録音か。前の録音の行が遅れて届いても、今の帯に混ぜないため。
    private var takes = 0
    private lazy var capsule = Capsule()
    private var limit: Timer?
    private var permissionWatch: Timer?
    private lazy var polisher = Polisher(files: files)
    private var menuBar: MenuBar!
    private var hotKey: HotKey!

    private static let keySetting = "triggerKey"

    func launch() {
        let key = UserDefaults.standard.string(forKey: Self.keySetting).flatMap(TriggerKey.init) ?? .rightCommand
        menuBar = MenuBar(actions: .init(
            chooseKey: { [weak self] in self?.choose($0) },
            copyLast: { [weak self] in self?.copyLast() },
            copyRaw: { [weak self] in self?.copyRaw() },
            choosePolish: { [weak self] in self?.choose($0) },
            allowAccessibility: { Permissions.askForAccessibility(); Permissions.openAccessibilitySettings() },
            allowMicrophone: { Permissions.openMicrophoneSettings() }
        ))
        menuBar.key = key
        menuBar.polish = PolishMode.current
        hotKey = HotKey(key: key) { [weak self] in self?.handle($0) }
        hotKey.start()

        recorder.onLevel = { [weak self] level in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.capsule.hear(level) } }
        }

        if !Permissions.accessibility { Permissions.askForAccessibility() }
        Task {
            _ = await Permissions.askForMicrophone()
            refreshReadiness()
        }
        refreshReadiness()
        warmUp()
        // サブスクの CLI の場所を、使う前に裏で調べておく（ログインシェルに尋ねるので 0.5 秒ほどかかる）。
        let provider = PolishMode.current.provider
        if provider.sendsOut {
            DispatchQueue.global().async { _ = SubscriptionLLM.locate(provider) }
        }
    }

    // MARK: 押す・離す

    private func handle(_ event: PushToTalk.Event) {
        switch flow.handle(event) {
        case .start: start()
        // ショートカット（右⌘+C など）でなかったと決まったら、推敲の Gemma を読み込み始める。
        // ショートカットのたびに 5 GB を読まないように。読み込みは話している間に済む。
        case .confirm:
            polisher.prepare()
            capsule.show()
        case .cancel: cancel()
        case .finish: finish()
        case nil: break
        }
    }

    private func start() {
        capsule.prepare()
        if let problem = readinessProblem() {
            flow.reset()
            fail(problem, showing: true)
            return
        }
        takes += 1
        let take = takes
        do {
            let session = try Transcription(files: files) { [weak self] line in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.takes == take else { return }
                        self.capsule.add(line)
                    }
                }
            }
            recorder.onAudio = { pcm in session.feed(pcm) }
            do {
                try recorder.start()
            } catch {
                session.cancel()
                throw error
            }
            self.session = session
        } catch {
            flow.reset()
            fail(error.localizedDescription, showing: true)
            return
        }
        menuBar.status = "聴いています…"
        menuBar.show(.busy)
        limit = Timer.scheduledTimer(withTimeInterval: Self.longest, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.handle(.timeLimit) }
        }
    }

    private func cancel() {
        stopRecording()
        session?.cancel()
        session = nil
        capsule.hide()
        menuBar.status = ""
        menuBar.settle()
    }

    private func finish() {
        limit?.invalidate()
        limit = nil
        guard let session else {
            stopRecording()
            flow.reset()
            return
        }
        self.session = nil
        menuBar.status = "文字にしています…"
        capsule.think()
        Task {
            // 止めてからも少しだけ録り続ける（言い終わりと同時に押しても語尾が切れないように）。
            try? await Task.sleep(for: .seconds(Self.tail))
            stopRecording()
            do {
                let raw = try await session.finish()
                // 推敲が終わって貼るまでは次を録らない（貼る順番が入れ替わらないように）。
                var text = raw
                var note: String?
                if !raw.isEmpty {
                    menuBar.status = "整えています…"
                    (text, note) = await polisher.polish(raw)
                }
                if text.isEmpty {
                    _ = flow.handle(.finished)
                    menuBar.status = "聞き取れませんでした"
                    capsule.say("聞き取れませんでした", failed: false)
                    menuBar.settle()
                } else {
                    await capsule.settle(to: text)
                    _ = flow.handle(.finished)
                    capsule.leave()
                    Paster.paste(text)
                    menuBar.lastText = text
                    menuBar.lastRaw = raw
                    menuBar.status = note ?? ""
                    menuBar.settle(pop: true)
                }
            } catch {
                _ = flow.handle(.finished)
                fail(error.localizedDescription, showing: true)
            }
        }
    }

    private func stopRecording() {
        limit?.invalidate()
        limit = nil
        recorder.stop()
        recorder.onAudio = nil
    }

    /// `showing` なら、入力欄の近くの帯にも出す（押したことへの答えのとき）。
    private func fail(_ message: String, showing: Bool = false) {
        menuBar.status = message
        menuBar.show(.error)
        if showing { capsule.say(message, failed: true) }
        NSSound.beep()
    }

    // MARK: 準備

    /// 押したときに足りないものがあれば、その説明を返す。
    private func readinessProblem() -> String? {
        if let missing = files.missing() { return missing }
        if !Permissions.accessibility { return "アクセシビリティの許可が必要です" }
        if Permissions.microphone != .authorized { return "マイクの許可が必要です" }
        return nil
    }

    /// 許可の状態をメニューとアイコンに映す。足りない間は1秒ごとに見直す。
    private func refreshReadiness() {
        let hadAccessibility = !menuBar.needsAccessibility
        menuBar.needsAccessibility = !Permissions.accessibility
        menuBar.needsMicrophone = Permissions.microphone != .authorized
        if !hadAccessibility && Permissions.accessibility {
            hotKey.start()  // 許可される前に付けた監視には何も届かないので、付け直す
        }
        let problem = readinessProblem()
        menuBar.resting = problem == nil ? .idle : .unready
        if let problem, menuBar.mode != .error, flow.state == .idle {
            menuBar.status = problem
        } else if problem == nil, menuBar.status.hasSuffix("が必要です") {
            menuBar.status = ""
        }

        permissionWatch?.invalidate()
        permissionWatch = nil
        if menuBar.needsAccessibility || menuBar.needsMicrophone {
            permissionWatch = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshReadiness() }
            }
        }
    }

    /// 起動時に一度 speech.cpp を動かし、Metal の準備（初回だけ十数秒）を最初に話す前に済ませる。
    private func warmUp() {
        guard files.missing() == nil else { return }  // 足りないことは refreshReadiness が伝える
        Task {
            do {
                try await Transcription.warmUp(files: files)
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    // MARK: メニュー

    private func choose(_ key: TriggerKey) {
        UserDefaults.standard.set(key.rawValue, forKey: Self.keySetting)
        hotKey.key = key
        menuBar.key = key
    }

    private func choose(_ mode: PolishMode) {
        PolishMode.current = mode
        menuBar.polish = mode
        if mode != .local { polisher.stop() }
        if let problem = polisher.problem() {
            fail(problem)
        } else if menuBar.status.hasPrefix("推敲") {
            menuBar.status = ""
        }
    }

    func shutDown() {
        polisher.stop()
    }

    private func copyLast() {
        copy(menuBar.lastText)
    }

    private func copyRaw() {
        copy(menuBar.lastRaw)
    }

    private func copy(_ text: String?) {
        guard let text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
