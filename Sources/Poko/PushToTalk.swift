import Foundation

/// キーの押し離しから「録り始める・捨てる・認識する」を決める。副作用はないのでテストできる。
///
/// - 押したら録り始める。離しても録り続ける
/// - 最初に押している間に別のキーが来たら、それはショートカット（右⌘+C など）なので捨てる
/// - もう一度押して離すか、録れる長さの上限に達したら認識する
/// - 録っている間のショートカット（もう一度押している間に別のキーが来たもの）では止めない
/// - 認識している間の押下は無視する
struct PushToTalk {
    enum State: Equatable {
        case idle
        /// 最初に押している間。ショートカットかもしれない。
        case starting
        case recording
        /// 止めるために押している間。`clean` は、その間に別のキーが来ていないこと。
        case stopping(clean: Bool)
        case transcribing
    }

    enum Event: Equatable {
        case keyDown
        case keyUp
        case otherInput
        case timeLimit
        case finished
    }

    enum Action: Equatable {
        case start
        /// ショートカットではなかったと決まった（離しても録り続ける）。
        case confirm
        case cancel
        case finish
    }

    private(set) var state: State = .idle

    mutating func handle(_ event: Event) -> Action? {
        switch (state, event) {
        case (.idle, .keyDown):
            state = .starting
            return .start
        case (.starting, .otherInput):
            state = .idle
            return .cancel
        case (.starting, .keyUp):
            state = .recording
            return .confirm
        case (.recording, .keyDown):
            state = .stopping(clean: true)
            return nil
        case (.stopping, .otherInput):
            state = .stopping(clean: false)
            return nil
        case (.stopping(let clean), .keyUp):
            if clean {
                state = .transcribing
                return .finish
            }
            state = .recording
            return nil
        case (.starting, .timeLimit), (.recording, .timeLimit), (.stopping, .timeLimit):
            state = .transcribing
            return .finish
        case (.transcribing, .finished):
            state = .idle
            return nil
        default:
            return nil
        }
    }

    /// 録り始められなかったときなどに、待っている状態へ戻す。
    mutating func reset() {
        state = .idle
    }
}
