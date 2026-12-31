import Foundation

public enum DotMatrixFont {
    public static let rows = 7
    public static let columns = 5

    public static func glyph(for character: Character) -> [[Bool]] {
        let pattern = patterns[character] ?? patterns[" "]!
        return pattern.map { row in
            row.map { $0 == "1" }
        }
    }

    public static func litColumns(value: Double, columns: Int) -> Int {
        guard columns > 0 else { return 0 }
        let clamped = min(max(value, 0), 1)
        if clamped <= 0 { return 0 }
        return min(columns, max(1, Int((clamped * Double(columns)).rounded())))
    }

    public static func leadingIndex(value: Double, columns: Int) -> Int? {
        let lit = litColumns(value: value, columns: columns)
        return lit == 0 ? nil : lit - 1
    }

    public static func balanceOffset(balance: Double, columns: Int) -> Int {
        guard columns > 1 else { return 0 }
        let clamped = min(max(balance, -1), 1)
        let center = columns / 2
        let span = max(center, 1)
        return Int((clamped * Double(span)).rounded())
    }

    private static let patterns: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
        "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
        "%": ["11001", "11010", "00010", "00100", "01000", "01011", "10011"],
        "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
        " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"]
    ]
}
