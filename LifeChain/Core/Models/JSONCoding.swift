import Foundation

/// JSON settings shared by the live client, the mock server and the tests.
/// Dates go out as JavaScript `toISOString()` format and are accepted with or without fractional seconds.
enum JSONCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(formatDate(date))
        }
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not an ISO 8601 date: \(s)")
            }
            return date
        }
        return d
    }

    /// `2026-11-27T16:13:59.412Z`. Rounds to the nearest millisecond: the system formatter truncates,
    /// which turns a parsed `.412` back into `.411`.
    static func formatDate(_ date: Date) -> String {
        let ms = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let wholeSeconds = Date(timeIntervalSince1970: TimeInterval(ms.floorDiv(1000)))
        let base = wholeSeconds.formatted(Date.ISO8601FormatStyle()) // "2026-11-27T16:13:59Z"
        return String(base.dropLast()) + String(format: ".%03dZ", ms.floorMod(1000))
    }

    static func parseDate(_ s: String) -> Date? {
        if let d = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s) { return d }
        return try? Date.ISO8601FormatStyle().parse(s)
    }

    /// Today's date in UTC as `YYYY-MM-DD`, for comparing against `Vial.expiresOn`.
    static func utcDay(_ date: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

private extension Int64 {
    func floorDiv(_ d: Int64) -> Int64 { (self - floorMod(d)) / d }
    func floorMod(_ d: Int64) -> Int64 { ((self % d) + d) % d }
}
