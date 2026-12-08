import Foundation

/// Scores one query against many paths, reusing its buffers. Internal to
/// `LeoPathFuzzyMatcher`; all positions are UTF-16 offsets.
struct LeoPathScorer {
    private enum Weight {
        static let consecutive = 1_000
        static let slash = 900
        static let word = 800
        static let capital = 700
        static let dot = 600
        static let gapLeading = -5
        static let gapInner = -10
        static let gapTrailing = -5
        static let exactCase = 20
        /// Orders (nameMatches, score) lexicographically in one Int: every name match
        /// outranks every path-only match. Path-only scores stay far below this (about
        /// 1,000 per query character), and the recency boost (at most 600) is too small
        /// to cross it.
        static let nameTier = 1_000_000_000
        static let exactStem = 2_000
        static let namePrefix = 600
        static let negativeInfinity = Int.min / 4
    }

    private static let slashUnit: UInt16 = 47
    private static let dotUnit: UInt16 = 46

    private let query: [UInt16]
    private let folded: [UInt16]
    private let isUpper: [Bool]
    /// The folded query as bytes, when it is all ASCII: lets rejected paths be filtered
    /// on their UTF-8 bytes without building a UTF-16 copy.
    private let foldedBytes: [UInt8]?
    private var units: [UInt16] = []
    private var hay: [UInt16] = []
    private var bonus: [Int] = []
    private var previousD: [Int] = []
    private var previousM: [Int] = []
    private var currentD: [Int] = []
    private var currentM: [Int] = []

    /// Nil when the query is empty once whitespace is removed.
    init?(query: String) {
        let units = query.utf16.filter { !Self.isWhitespace($0) }
        guard !units.isEmpty else { return nil }
        self.query = units
        folded = units.map(Self.fold)
        isUpper = zip(units, folded).map { $0 != $1 }
        foldedBytes = folded.allSatisfy { $0 < 0x80 } ? folded.map { UInt8($0) } : nil
    }

    /// The score alone: cheap, no alignment recovered.
    mutating func score(_ path: String) -> Int? {
        evaluate(path, wantsPositions: false)?.score
    }

    mutating func match(_ path: String) -> LeoPathFuzzyMatcher.Match? {
        guard let result = evaluate(path, wantsPositions: true) else { return nil }
        let nameStart = result.nameStart
        let folderEnd = max(nameStart - 1, 0)
        return LeoPathFuzzyMatcher.Match(
            score: result.score,
            nameIndices: result.positions.filter { $0 >= nameStart }.map { $0 - nameStart },
            folderIndices: result.positions.filter { $0 < folderEnd })
    }

    // MARK: - Evaluation

    private struct Evaluation {
        let score: Int
        let positions: [Int]
        let nameStart: Int
    }

    private mutating func evaluate(_ path: String, wantsPositions: Bool) -> Evaluation? {
        guard passesBytePrefilter(path) else { return nil }
        units.removeAll(keepingCapacity: true)
        units.append(contentsOf: path.utf16)
        let count = units.count
        guard count >= folded.count, isSubsequence(of: 0..<count) else { return nil }

        let nameStart = (units.lastIndex(of: Self.slashUnit) ?? -1) + 1
        let nameMatches = isSubsequence(of: nameStart..<count)
        let window = nameMatches ? nameStart..<count : 0..<count
        loadHaystack(window)
        guard let aligned = align(window, wantsPositions: wantsPositions) else { return nil }

        var total = aligned.score - count
        if nameMatches { total += Weight.nameTier + nameCredit(nameStart: nameStart) }
        return Evaluation(score: total, positions: aligned.positions, nameStart: nameStart)
    }

    /// Exact stem (`tabs` for `tabs.swift`) and name prefix credit.
    private func nameCredit(nameStart: Int) -> Int {
        let end = units.count
        guard end - nameStart >= folded.count, hay[nameStart..<nameStart + folded.count].elementsEqual(folded) else {
            return 0
        }
        let lastDot = units[nameStart..<end].lastIndex(of: Self.dotUnit)
        let stemEnd = lastDot.flatMap { $0 > nameStart ? $0 : nil } ?? end
        let isExact = stemEnd - nameStart == folded.count || end - nameStart == folded.count
        return Weight.namePrefix + (isExact ? Weight.exactStem : 0)
    }

    private func isSubsequence(of range: Range<Int>) -> Bool {
        var next = 0
        for index in range where Self.fold(units[index]) == folded[next] {
            next += 1
            if next == folded.count { return true }
        }
        return false
    }

    /// A cheap reject for an ASCII query: is it a subsequence of the path's UTF-8 bytes?
    /// A non-ASCII byte never folds to ASCII (see `foldNonASCII`), so this agrees with
    /// the UTF-16 check. Always true when the query isn't ASCII or the string isn't
    /// natively contiguous.
    private func passesBytePrefilter(_ path: String) -> Bool {
        guard let needle = foldedBytes else { return true }
        let verdict = path.utf8.withContiguousStorageIfAvailable { bytes -> Bool in
            var next = 0
            for byte in bytes where (byte >= 65 && byte <= 90 ? byte + 32 : byte) == needle[next] {
                next += 1
                if next == needle.count { return true }
            }
            return false
        }
        return verdict ?? true
    }

    /// Folded characters and boundary bonuses, for the window being scored only.
    private mutating func loadHaystack(_ window: Range<Int>) {
        if hay.count < units.count {
            hay = Array(repeating: 0, count: units.count)
            bonus = Array(repeating: 0, count: units.count)
        }
        for index in window {
            let previous = index == 0 ? Self.slashUnit : units[index - 1]
            hay[index] = Self.fold(units[index])
            bonus[index] = Self.boundaryBonus(previous: previous, current: units[index])
        }
    }

    // MARK: - Alignment

    private func caseBonus(_ queryIndex: Int, _ position: Int) -> Int {
        isUpper[queryIndex] && units[position] == query[queryIndex] ? Weight.exactCase : 0
    }

    private mutating func align(_ window: Range<Int>, wantsPositions: Bool) -> (score: Int, positions: [Int])? {
        let length = window.count
        let rows = query.count
        let floor = Weight.negativeInfinity / 2
        if previousD.count < length {
            previousD = Array(repeating: 0, count: length)
            previousM = previousD
            currentD = previousD
            currentM = previousD
        }
        var fullD: [Int] = []
        var fullM: [Int] = []
        if wantsPositions {
            fullD = Array(repeating: Weight.negativeInfinity, count: rows * length)
            fullM = fullD
        }

        for row in 0..<rows {
            var running = Weight.negativeInfinity
            let gap = row == rows - 1 ? Weight.gapTrailing : Weight.gapInner
            for column in 0..<length {
                let position = window.lowerBound + column
                var cell = Weight.negativeInfinity
                if hay[position] == folded[row] {
                    if row == 0 {
                        cell = column * Weight.gapLeading + bonus[position] + caseBonus(row, position)
                    } else if column > 0 {
                        let viaGap = previousM[column - 1] + bonus[position]
                        let viaRun = previousD[column - 1] + Weight.consecutive
                        let best = max(viaGap, viaRun)
                        if best > floor { cell = best + caseBonus(row, position) }
                    }
                }
                running = max(cell, running + gap)
                currentD[column] = cell
                currentM[column] = running
                if wantsPositions {
                    fullD[row * length + column] = cell
                    fullM[row * length + column] = running
                }
            }
            swap(&previousD, &currentD)
            swap(&previousM, &currentM)
        }

        let total = previousM[length - 1]
        guard total > floor else { return nil }
        guard wantsPositions else { return (total, []) }
        return (total, traceBack(fullD, fullM, window: window))
    }

    /// Recovers the matched positions from the full score tables.
    private func traceBack(_ fullD: [Int], _ fullM: [Int], window: Range<Int>) -> [Int] {
        let length = window.count
        var positions = Array(repeating: 0, count: query.count)
        var column = length - 1
        var runRequired = false
        for row in stride(from: query.count - 1, through: 0, by: -1) {
            while column >= 0 {
                let cell = fullD[row * length + column]
                if cell > Weight.negativeInfinity / 2, runRequired || cell == fullM[row * length + column] {
                    let position = window.lowerBound + column
                    runRequired =
                        row > 0 && column > 0
                        && fullM[row * length + column]
                            == fullD[(row - 1) * length + column - 1] + Weight.consecutive
                            + caseBonus(row, position)
                    positions[row] = position
                    column -= 1
                    break
                }
                column -= 1
            }
        }
        return positions
    }

    // MARK: - Characters

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        unit == 32 || (unit >= 9 && unit <= 13)
    }

    @inline(__always)
    static func fold(_ unit: UInt16) -> UInt16 {
        if unit < 0x80 { return unit >= 65 && unit <= 90 ? unit + 32 : unit }
        return foldNonASCII(unit)
    }

    private static func foldNonASCII(_ unit: UInt16) -> UInt16 {
        guard let scalar = Unicode.Scalar(unit) else { return unit }  // a lone surrogate
        let mapped = scalar.properties.lowercaseMapping.unicodeScalars
        // Never fold to ASCII (Kelvin sign, dotted İ): keeps the byte prefilter exact.
        guard mapped.count == 1, let first = mapped.first, (0x80...0xFFFF).contains(first.value) else { return unit }
        return UInt16(first.value)
    }

    private static func isLower(_ unit: UInt16) -> Bool {
        if unit < 0x80 { return unit >= 97 && unit <= 122 }
        return Unicode.Scalar(unit)?.properties.isLowercase ?? false
    }

    private static func isUpperCase(_ unit: UInt16) -> Bool {
        if unit < 0x80 { return unit >= 65 && unit <= 90 }
        return Unicode.Scalar(unit)?.properties.isUppercase ?? false
    }

    private static func isAlphanumeric(_ unit: UInt16) -> Bool {
        if unit < 0x80 {
            return (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) || (unit >= 97 && unit <= 122)
        }
        return true
    }

    /// How good a place to start a match is, from the character before it.
    private static func boundaryBonus(previous: UInt16, current: UInt16) -> Int {
        switch previous {
        case slashUnit: Weight.slash
        case dotUnit: Weight.dot
        case 45, 95, 32: Weight.word
        default:
            isLower(previous) && isUpperCase(current) ? Weight.capital : (isAlphanumeric(previous) ? 0 : Weight.word)
        }
    }
}
