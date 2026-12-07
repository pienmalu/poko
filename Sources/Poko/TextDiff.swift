import Foundation

/// 推敲の前と後の文を比べ、残った字・消えた字・足された字の切れはしに分ける。
/// 帯の中で、消えた字（「えーと」など）を縮めて消し、足された字を浮かび上がらせるのに使う。
enum TextDiff {
    enum Kind: Equatable { case keep, drop, add }

    struct Piece: Equatable {
        let kind: Kind
        let text: String
    }

    /// 字の数の積がこれを超えたら比べず、全部を入れ替える（長い文で重くしないため）。
    static let limit = 250_000

    static func pieces(from old: String, to new: String) -> [Piece] {
        let a = Array(old)
        let b = Array(new)
        guard a.count * b.count <= limit else {
            return [Piece(kind: .drop, text: old), Piece(kind: .add, text: new)].filter { !$0.text.isEmpty }
        }
        // 後ろから数える最長共通部分列の表。
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var pieces: [Piece] = []
        func push(_ kind: Kind, _ character: Character) {
            if let last = pieces.last, last.kind == kind {
                pieces[pieces.count - 1] = Piece(kind: kind, text: last.text + String(character))
            } else {
                pieces.append(Piece(kind: kind, text: String(character)))
            }
        }
        var i = 0
        var j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                push(.keep, a[i]); i += 1; j += 1
            } else if j == b.count || (i < a.count && table[i + 1][j] >= table[i][j + 1]) {
                push(.drop, a[i]); i += 1
            } else {
                push(.add, b[j]); j += 1
            }
        }
        return pieces
    }
}
