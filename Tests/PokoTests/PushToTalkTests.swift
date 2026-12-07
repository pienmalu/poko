import XCTest

final class PushToTalkTests: XCTestCase {
    func testPressStartsAndPressAgainTranscribes() {
        var flow = PushToTalk()
        XCTAssertEqual(flow.handle(.keyDown), .start)
        XCTAssertEqual(flow.handle(.keyUp), .confirm, "離しても録り続ける")
        XCTAssertEqual(flow.state, .recording)
        XCTAssertNil(flow.handle(.keyDown))
        XCTAssertEqual(flow.handle(.keyUp), .finish)
        XCTAssertEqual(flow.state, .transcribing)
        XCTAssertNil(flow.handle(.finished))
        XCTAssertEqual(flow.state, .idle)
    }

    func testShortcutOnFirstPressIsDiscarded() {
        var flow = PushToTalk()
        _ = flow.handle(.keyDown)
        XCTAssertEqual(flow.handle(.otherInput), .cancel)
        XCTAssertNil(flow.handle(.keyUp), "離したときには、もう何もしない")
        XCTAssertEqual(flow.state, .idle)
    }

    /// 録っている間に右⌘+C などを使っても止めない。
    func testShortcutWhileRecordingKeepsRecording() {
        var flow = PushToTalk()
        _ = flow.handle(.keyDown)
        _ = flow.handle(.keyUp)
        _ = flow.handle(.keyDown)
        XCTAssertNil(flow.handle(.otherInput))
        XCTAssertNil(flow.handle(.keyUp))
        XCTAssertEqual(flow.state, .recording)
        _ = flow.handle(.keyDown)
        XCTAssertEqual(flow.handle(.keyUp), .finish)
    }

    func testTimeLimitTranscribesWithoutWaitingForPress() {
        var flow = PushToTalk()
        _ = flow.handle(.keyDown)
        _ = flow.handle(.keyUp)
        XCTAssertEqual(flow.handle(.timeLimit), .finish)
        XCTAssertNil(flow.handle(.keyDown), "上限で認識を始めた後に押しても、二度は認識しない")
        XCTAssertNil(flow.handle(.keyUp))
        XCTAssertEqual(flow.state, .transcribing)
    }

    func testPressWhileTranscribingIsIgnored() {
        var flow = PushToTalk()
        _ = flow.handle(.keyDown)
        _ = flow.handle(.keyUp)
        _ = flow.handle(.keyDown)
        _ = flow.handle(.keyUp)
        XCTAssertNil(flow.handle(.keyDown))
        XCTAssertNil(flow.handle(.otherInput))
        XCTAssertNil(flow.handle(.keyUp))
        XCTAssertEqual(flow.state, .transcribing)
    }

    func testOtherInputWhileIdleDoesNothing() {
        var flow = PushToTalk()
        XCTAssertNil(flow.handle(.otherInput))
        XCTAssertNil(flow.handle(.keyUp))
        XCTAssertNil(flow.handle(.timeLimit))
        XCTAssertEqual(flow.state, .idle)
    }
}

final class TranscriptTests: XCTestCase {
    func testJoinsRegionsAsTheyCome() {
        XCTAssertEqual(Transcript.join(["今日は晴れです。", "明日は雨です。"]), "今日は晴れです。明日は雨です。")
    }

    func testRegionWithoutPunctuationGetsAComma() {
        XCTAssertEqual(Transcript.join(["えーと", "会議は3時からです"]), "えーと、会議は3時からです")
    }

    func testDropsEmptyLinesAndTrailingNewline() {
        XCTAssertEqual(Transcript.join(output: "\n明日の会議は午後3時からです。\n\n"), "明日の会議は午後3時からです。")
        XCTAssertEqual(Transcript.join(output: ""), "")
    }

    func testKeepsTheTextOfOneRegionAsItIs() {
        XCTAssertEqual(Transcript.join(["Hello world"]), "Hello world")
    }
}

final class IconMotionTests: XCTestCase {
    /// 待っている形に戻ったら、描き直しを止められる（電池を使い続けない）。
    func testSettlesAfterPasting() {
        var motion = IconMotion()
        motion.set(.busy, at: 0)
        var time = 0.0
        for _ in 0..<30 { _ = motion.advance(by: 1.0 / 60, at: time); time += 1.0 / 60 }
        motion.set(.idle, at: time, pop: true)
        XCTAssertLessThan(Self.framesUntilStill(&motion, from: time), 120, "2 秒以内に止まる")
        for (height, rest) in zip(motion.heights, IconMotion.rest) {
            XCTAssertEqual(height, rest, accuracy: 0.05)
        }
    }

    /// 録っている間、メニューバーのアイコンは点に縮んだら止まる（声の動きは帯だけが見せる）。
    func testBusyStopsMoving() {
        var motion = IconMotion()
        motion.set(.busy, at: 0)
        XCTAssertLessThan(Self.framesUntilStill(&motion, from: 0), 120)
        XCTAssertEqual(motion.heights.max()!, IconMotion.dot, accuracy: 0.05)
    }

    private static func framesUntilStill(_ motion: inout IconMotion, from start: Double) -> Int {
        var time = start
        var frames = 0
        while motion.advance(by: 1.0 / 60, at: time) && frames < 600 {
            time += 1.0 / 60
            frames += 1
        }
        return frames
    }
}
