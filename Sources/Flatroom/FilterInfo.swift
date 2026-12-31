import Foundation

/// What a filter's folder says about it: its kind, the headroom it takes and its sample rates.
struct FilterInfo: Equatable, Identifiable {
    let name: String
    /// "Linear phase", "Minimum phase", "Imported"; nil if the folder doesn't say.
    var kind: String?
    var gainDB: Double = 0
    var rates: [Int] = []

    var id: String { name }

    /// "Linear phase · −6.5 dB of headroom · 44.1 to 192 kHz"
    var line: String {
        var parts = [kind].compactMap { $0 }
        if gainDB < 0 { parts.append("\(Self.decibels(gainDB)) of headroom") }
        if let low = rates.min(), let high = rates.max() {
            parts.append(low == high ? "\(Self.kilohertz(low)) kHz" : "\(Self.kilohertz(low)) to \(Self.kilohertz(high)) kHz")
        }
        return parts.joined(separator: " · ")
    }

    static func read(_ name: String, in folder: URL) -> FilterInfo {
        var info = FilterInfo(name: name)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(name)/meta.json")),
              let meta = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return info }
        info.kind = (meta["type"] as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() }
        info.gainDB = (meta["gain_db"] as? NSNumber)?.doubleValue ?? 0
        info.rates = (meta["files"] as? [String: Any] ?? [:]).keys.compactMap { Int($0) }.sorted()
        return info
    }

    /// "44.1", "48"
    static func kilohertz(_ rate: Int) -> String {
        (Double(rate) / 1000).formatted(.number.precision(.fractionLength(0...1)))
    }

    /// "−6.5 dB", with a real minus sign.
    static func decibels(_ value: Double, digits: Int = 1, unit: Bool = true) -> String {
        let number = abs(value).formatted(.number.precision(.fractionLength(digits)))
        let sign = value < 0 && (abs(value) * pow(10, Double(digits))).rounded() > 0 ? "−" : ""
        return sign + number + (unit ? " dB" : "")
    }
}
