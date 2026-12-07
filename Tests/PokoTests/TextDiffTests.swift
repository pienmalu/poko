import XCTest

final class TextDiffTests: XCTestCase {
    func testFillerIsDroppedAndPunctuationAdded() {
        let pieces = TextDiff.pieces(from: "えーと、明日の会議です", to: "明日の会議です。")
        XCTAssertEqual(pieces, [
            .init(kind: .drop, text: "えーと、"),
            .init(kind: .keep, text: "明日の会議です"),
            .init(kind: .add, text: "。"),
        ])
    }

    /// 残る字と消える字をつなぐと元の文に、残る字と足される字をつなぐと新しい文になる。
    func testPiecesRebuildBothTexts() {
        let old = "あのー資料はですね前日までに送ってください"
        let new = "資料は前日までに送ってください。"
        let pieces = TextDiff.pieces(from: old, to: new)
        XCTAssertEqual(pieces.filter { $0.kind != .add }.map(\.text).joined(), old)
        XCTAssertEqual(pieces.filter { $0.kind != .drop }.map(\.text).joined(), new)
    }

    func testSameTextIsKeptWhole() {
        XCTAssertEqual(TextDiff.pieces(from: "同じです。", to: "同じです。"), [.init(kind: .keep, text: "同じです。")])
    }

    func testLongTextIsReplacedWithoutComparing() {
        let old = String(repeating: "あ", count: 600)
        let new = String(repeating: "い", count: 600)
        XCTAssertEqual(TextDiff.pieces(from: old, to: new), [.init(kind: .drop, text: old), .init(kind: .add, text: new)])
    }
}
