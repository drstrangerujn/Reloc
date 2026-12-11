import Foundation

/// Isolated observable log buffer so high-frequency protocol/keep-alive events invalidate ONLY
/// `ProtocolLogsView` without forcing SwiftUI redraws across `MapPickerView`, `ConfigurationView`,
/// or `PlacesSheet`.
@MainActor
public final class ProtocolLogStore: ObservableObject {
    @Published public private(set) var events: [ProtocolEvent] = []

    private let maxEvents = 500
    private let trimThreshold = 620

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    public init() {}

    public func append(_ event: ProtocolEvent) {
        events.append(event)
        if events.count >= trimThreshold {
            events = Array(events.suffix(maxEvents))
        }
    }

    public func appendDiagnostic(event: String, details: [String: Any], isError: Bool = false) {
        let detailText = Self.serializeFlatJSON(event: event, details: details)
        append(ProtocolEvent(name: event, detail: detailText, isError: isError))
    }

    public func clear() {
        events.removeAll()
    }

    public func recentEvents(limit: Int) -> ArraySlice<ProtocolEvent> {
        events.suffix(limit)
    }

    public func exportedText() -> String {
        events.map { "[\(Self.isoFormatter.string(from: $0.timestamp))] \($0.detail)" }.joined(separator: "\n")
    }

    public static func escapeJSON(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "\\": out.append("\\\\")
            case "\"": out.append("\\\"")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default: out.append(ch)
            }
        }
        return out
    }

    /// Zero-ObjC-bridge fast serializer for flat JSON telemetry dictionaries; falls back to
    /// `JSONSerialization` only if nested collections appear.
    private static func serializeFlatJSON(event: String, details: [String: Any]) -> String {
        var combined = details
        combined["event"] = event
        let sortedKeys = combined.keys.sorted()

        var out = "{"
        out.reserveCapacity(64 + sortedKeys.count * 24)
        for (idx, key) in sortedKeys.enumerated() {
            if idx > 0 { out.append(",") }
            out.append("\"")
            out.append(escapeJSON(key))
            out.append("\":")
            let value = combined[key]
            switch value {
            case let s as String:
                out.append("\"")
                out.append(escapeJSON(s))
                out.append("\"")
            case let b as Bool:
                out.append(b ? "true" : "false")
            case let i as Int:
                out.append(String(i))
            case let i64 as Int64:
                out.append(String(i64))
            case let u as UInt:
                out.append(String(u))
            case let d as Double where d.isFinite:
                out.append(String(d))
            case is NSNull:
                out.append("null")
            default:
                if let data = try? JSONSerialization.data(withJSONObject: combined, options: [.sortedKeys]),
                   let str = String(data: data, encoding: .utf8) {
                    return str
                }
                return "{\"event\":\"\(escapeJSON(event))\"}"
            }
        }
        out.append("}")
        return out
    }
}
