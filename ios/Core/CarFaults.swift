import Foundation

/// Stored emission-related DTCs from headerless ELM327 Mode 03 replies.
enum CarFaults {
    static let request = "03"

    /// nil means the reply could not establish a result. An empty array requires
    /// a positive, complete response, including the zero-code or padding bytes.
    static func decode(_ reply: String) -> [String]? {
        let lines = reply.prefix { $0 != ">" }.split(whereSeparator: \.isNewline).compactMap { row -> String? in
            let line = row.filter { $0 != " " && $0 != "\t" }.uppercased()
            return line.isEmpty ? nil : line
        }
        var codes = [String](), seen = Set<UInt16>()
        var valid = false, malformed = false
        var i = 0
        while i < lines.count {
            var line = lines[i]
            i += 1
            if line.hasPrefix("0:") {
                let header = i > 1 ? lines[i - 2] : ""
                let length = header.count == 3 && header.allSatisfy(\.isHexDigit) ? Int(header, radix: 16) : nil
                line.removeFirst(2)
                var expected = 1, contiguous = true
                while i < lines.count {
                    let part = lines[i]
                    guard part.dropFirst().first == ":", let digit = part.first?.hexDigitValue, digit != 0 else { break }
                    if digit != expected { contiguous = false }
                    line += part.dropFirst(2)
                    expected += 1
                    i += 1
                }
                guard contiguous, length.map({ $0 * 2 == line.count }) ?? true else {
                    malformed = true
                    continue
                }
            }
            guard line.hasPrefix("43") else { continue }
            var body = line.dropFirst(2)
            guard !body.isEmpty, body.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else {
                malformed = true
                continue
            }
            // Some ECUs include a count byte, others send pairs padded with 0000.
            if body.count % 4 == 2, let count = UInt8(body.prefix(2), radix: 16) {
                body = body.dropFirst(2)
                guard body.count == 4 * Int(count) else { malformed = true; continue }
            }
            guard body.count % 4 == 0 else { malformed = true; continue }
            valid = true
            while !body.isEmpty {
                guard let raw = UInt16(body.prefix(4), radix: 16) else { return nil }
                body = body.dropFirst(4)
                guard raw != 0, seen.insert(raw).inserted else { continue }
                let family = ["P", "C", "B", "U"][Int(raw >> 14)]
                codes.append(family + String(format: "%04X", Int(raw & 0x3FFF)))
            }
        }
        guard valid, !codes.isEmpty || !malformed else { return nil }
        return codes
    }

    static func meaning(_ code: String) -> String {
        if code.count == 5, code.hasPrefix("P030"), let cylinder = code.last, ("1"..."9").contains(cylinder) {
            return "Verbrennungsaussetzer an Zylinder \(cylinder)"
        }
        switch code {
        case "P0300": return "Verbrennungsaussetzer an mehreren oder wechselnden Zylindern"
        case "P0171": return "Gemisch zu mager, Bank 1"
        case "P0172": return "Gemisch zu fett, Bank 1"
        case "P0420": return "Katalysatorwirkung unter Schwelle, Bank 1"
        case "P0401": return "Durchfluss der Abgasrückführung zu gering"
        case "P0101": return "Luftmassenmessung außerhalb des erwarteten Bereichs"
        case "P0299": return "Ladedruck zu niedrig"
        case "P0562": return "Bordspannung zu niedrig"
        case "P0118": return "Kühlmitteltemperatursensor meldet hohes Eingangssignal"
        default:
            let family: String
            switch code.first {
            case "P": family = "Antrieb"
            case "U": family = "Kommunikation"
            case "B": family = "Karosserie"
            default: family = "Fahrwerk"
            }
            return family + " · Herstellerunterlagen prüfen"
        }
    }
}

/// All times use system uptime. The adapter serializes commands, so an old
/// reply arriving after close/reopen belongs to the previous request until
/// the new request has actually left the queue.
enum CarFaultScan: Equatable {
    case closed, unavailable, queued(TimeInterval), reading(TimeInterval), timeout, ambiguous, result([String])

    static func start(lastSample: TimeInterval?, now: TimeInterval) -> Self {
        guard let lastSample, (0..<15).contains(now - lastSample) else { return .unavailable }
        return .queued(now)
    }

    mutating func nextRequest(at now: TimeInterval) -> String? {
        guard case let .queued(start) = self else { return nil }
        guard (0..<8).contains(now - start) else { self = .timeout; return nil }
        self = .reading(start)
        return CarFaults.request
    }

    mutating func receive(_ buffer: String, at now: TimeInterval) {
        guard case let .reading(start) = self else { return }
        guard (0..<16).contains(now - start) else { self = .timeout; return }
        self = CarFaults.decode(buffer).map(Self.result) ?? .ambiguous
    }

    mutating func disconnected() {
        switch self {
        case .closed, .unavailable, .timeout: break
        case .queued, .reading: self = .timeout
        case .ambiguous, .result: self = .unavailable
        }
    }
}
