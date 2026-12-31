import Foundation

/// A validated Mode 09 identifier. Only the masked representation belongs in the UI.
struct CarVIN: Hashable, Codable {
    private let value: String
    var masked: String { "•••• •••• ••••• " + value.suffix(4) }
    var suggestedModel: String? { VehicleModel.suggestion(for: value) }

    init?(_ text: String) {
        let bytes = text.utf8
        guard bytes.count == 17, Set(bytes).count > 1,
              bytes.allSatisfy({ (48...57).contains($0) || ((65...90).contains($0) && ![73,79,81].contains($0)) })
        else { return nil }
        value = text
    }

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        guard let valid = CarVIN(try field.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: field, debugDescription: "Ungültige FIN")
        }
        self = valid
    }
    func encode(to encoder: Encoder) throws {
        var field = encoder.singleValueContainer()
        try field.encode(value)
    }

    static func decode(_ reply: String) -> Self? {
        // ELM headers are disabled. Accept one complete response, either as
        // a single line, consecutive ISO-TP rows, or five older padded frames.
        let lines = reply.prefix { $0 != ">" }.split(whereSeparator: \.isNewline)
        var frame = "", expected = 0
        for line in lines {
            var row = String(line.filter { !$0.isWhitespace }).uppercased()
            if row.hasPrefix("SEARCHING") { row = String(row.dropFirst(9).drop(while: { $0 == "." })) }
            if row.isEmpty || row == "0902" { continue }
            if row == "014", frame.isEmpty { continue }
            if let colon = row.firstIndex(of: ":") {
                let index = row[..<colon]
                guard index.count == 1, Int(index, radix: 16) == expected,
                      expected > 0 || frame.isEmpty else { return nil }
                expected += 1
                row = String(row[row.index(after: colon)...])
            } else if expected > 0 { return nil }
            guard !row.isEmpty, row.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            frame += row
        }
        guard frame.hasPrefix("490201") else { return nil }
        var body = frame.dropFirst(6)
        if body.hasPrefix("000000") {
            guard body.count == 64 else { return nil }
            var legacy = String(body.dropFirst(6).prefix(2))
            body = body.dropFirst(8)
            for i in 2...5 {
                guard body.hasPrefix("49020\(i)") else { return nil }
                legacy += body.dropFirst(6).prefix(8)
                body = body.dropFirst(14)
            }
            body = legacy[...]
        }
        guard body.count == 34 else { return nil }
        var bytes = [UInt8]()
        while !body.isEmpty {
            guard let byte = UInt8(body.prefix(2), radix: 16) else { return nil }
            bytes.append(byte)
            body = body.dropFirst(2)
        }
        return CarVIN(String(decoding: bytes, as: UTF8.self))
    }
}

/// The adapter serializes commands. Re-arming consumes no old reply because
/// the new request cannot leave until the preceding prompt has arrived.
struct CarVINQuery {
    enum Reply: Equatable { case stale, invalid, valid(CarVIN) }
    static let request = "0902"
    private(set) var adapter: UUID?
    private var attempts = 0
    private var due: TimeInterval = 0
    private var inFlight = false

    mutating func arm(_ device: UUID?) {
        self = CarVINQuery()
        adapter = device
    }

    func ready(at time: TimeInterval) -> Bool {
        adapter != nil && !inFlight && attempts < 2 && time >= due
    }

    mutating func next(at time: TimeInterval) -> String? {
        guard ready(at: time) else { return nil }
        attempts += 1
        due = time + 60
        inFlight = true
        return Self.request
    }

    mutating func receive(_ buffer: String, from device: UUID) -> Reply {
        guard device == adapter, inFlight else { return .stale }
        inFlight = false
        guard let vin = CarVIN.decode(buffer) else { return .invalid }
        attempts = 2
        return .valid(vin)
    }
}

/// Stored as a single device-local Keychain item. No identifier or lookup
/// hash needs to be written to the journal or user defaults.
struct CarVINRegistry: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let vin: CarVIN
        let lastSeen: Date
    }

    enum Decision: Equatable {
        case assign, confirm, select(String), blocked, otherProfile, differentVIN, wrongAdapter
    }

    private(set) var entries = [String: Entry]()

    func decision(for vin: CarVIN, current: String, adapter: UUID, pairs: [String: UUID],
                  automatic: Bool, maySwitch: Bool, confirmed: Bool = false) -> Decision {
        guard pairs[current] == adapter else { return .wrongAdapter }
        let owners = entries.filter { $0.value.vin == vin }.keys
        guard owners.count <= 1 else { return .otherProfile }
        if let owner = owners.first {
            if owner == current { return .assign }
            guard !confirmed, automatic, pairs[owner] == adapter else { return .otherProfile }
            return maySwitch ? .select(owner) : .blocked
        }
        guard entries[current] == nil else { return .differentVIN }
        return confirmed || pairs.values.filter({ $0 == adapter }).count == 1 ? .assign : .confirm
    }

    @discardableResult
    mutating func link(_ vin: CarVIN, profile: String, now: Date) -> Bool {
        if let existing = entries[profile], existing.vin != vin { return false }
        guard !entries.contains(where: { $0.key != profile && $0.value.vin == vin }) else { return false }
        entries[profile] = Entry(vin: vin, lastSeen: now)
        return true
    }

    mutating func forget(_ profile: String) { entries[profile] = nil }
}
