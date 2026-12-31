import Foundation

/// Standard Mode 01 scalar catalogue from CAR v1.0.3-pre.25.
struct OBDCodec {
    static let signals: [Int: (name: String, unit: String, bytes: Int, digits: Int)] = [
        0x0C: ("Motordrehzahl", "U/min", 2, 0),
        0x0D: ("ECU-Geschwindigkeit", "km/h", 1, 0),
        0x05: ("Kühlwasser", "°C", 1, 0),
        0x04: ("Motorlast", "%", 1, 0),
        0x0F: ("Ansaugluft", "°C", 1, 0),
        0x11: ("Drosselklappe", "%", 1, 0),
        0x2F: ("Tankfüllstand", "%", 1, 0),
        0x42: ("ECU-Spannung", "V", 2, 2),
        0x5E: ("Verbrauch · Stunde", "l/h", 2, 2),
        0x06: ("Kurzzeit-Gemischkorrektur B1", "%", 1, 1),
        0x07: ("Langzeit-Gemischkorrektur B1", "%", 1, 1),
        0x08: ("Kurzzeit-Gemischkorrektur B2", "%", 1, 1),
        0x09: ("Langzeit-Gemischkorrektur B2", "%", 1, 1),
        0x0A: ("Kraftstoffdruck", "kPa", 1, 0),
        0x0B: ("Saugrohrdruck absolut", "kPa", 1, 0),
        0x0E: ("Zündzeitpunkt", "°", 1, 1),
        0x10: ("Luftmasse", "g/s", 2, 2),
        0x1F: ("Motorlaufzeit", "s", 2, 0),
        0x21: ("Strecke mit MIL", "km", 2, 0),
        0x23: ("Raildruck relativ", "kPa", 2, 0),
        0x2C: ("AGR Sollwert", "%", 1, 1),
        0x2D: ("AGR Abweichung", "%", 1, 1),
        0x30: ("Warmläufe seit Löschen", "", 1, 0),
        0x31: ("Strecke seit Fehlerlöschen", "km", 2, 0),
        0x33: ("Umgebungsluftdruck", "kPa", 1, 0),
        0x3C: ("Kat-Temperatur B1S1", "°C", 2, 1),
        0x3D: ("Kat-Temperatur B2S1", "°C", 2, 1),
        0x3E: ("Kat-Temperatur B1S2", "°C", 2, 1),
        0x3F: ("Kat-Temperatur B2S2", "°C", 2, 1),
        0x43: ("Absolute Motorlast", "%", 2, 1),
        0x44: ("Lambda Sollwert", "", 2, 3),
        0x45: ("Relative Drosselklappe", "%", 1, 1),
        0x46: ("Außentemperatur", "°C", 1, 0),
        0x47: ("Drosselklappe B", "%", 1, 1),
        0x48: ("Drosselklappe C", "%", 1, 1),
        0x49: ("Fahrpedal D", "%", 1, 1),
        0x4A: ("Fahrpedal E", "%", 1, 1),
        0x4B: ("Fahrpedal F", "%", 1, 1),
        0x4C: ("Drosselklappe Sollwert", "%", 1, 1),
        0x52: ("Ethanolanteil", "%", 1, 1),
        0x59: ("Raildruck absolut", "kPa", 2, 0),
        0x5A: ("Fahrpedal relativ", "%", 1, 1),
        0x5B: ("Hybridbatterie Restlebensdauer", "%", 1, 1),
        0x5C: ("Motoröltemperatur", "°C", 1, 0),
        0x61: ("Drehmoment Fahrerwunsch", "%", 1, 0),
        0x62: ("Motordrehmoment Ist", "%", 1, 0),
        0x63: ("Referenzdrehmoment", "Nm", 2, 0),
        0xA6: ("ECU-Kilometerstand", "km", 4, 1),
        0x01: ("Fehlercodes · Anzahl", "", 4, 0),
        0x1C: ("OBD-Standard", "Code", 1, 0),
        0x22: ("Raildruck zum Saugrohr", "kPa", 2, 1),
        0x2E: ("Tankentlüftung Soll", "%", 1, 1),
        0x32: ("Tankdampfdruck", "Pa", 2, 2),
        0x4D: ("Laufzeit mit MIL", "min", 2, 0),
        0x4E: ("Zeit seit Fehlerlöschen", "min", 2, 0),
        0x51: ("Kraftstoffart", "Code", 1, 0),
        0x53: ("Tankdampfdruck abs.", "kPa", 2, 3),
        0x54: ("Tankdampfdruck relativ", "Pa", 2, 0),
        0x5D: ("Einspritzzeitpunkt", "°", 2, 2),
        0x5F: ("Abgasnorm", "Code", 1, 0),
        0x8E: ("Reibmoment", "%", 1, 0),
        0x9D: ("Kraftstoffmasse Motor", "g/s", 4, 2),
        0x9E: ("Abgasmassenstrom", "kg/h", 2, 1),
        0xA2: ("Einspritzmenge", "mg/Hub", 2, 2),
        0x14: ("Lambdasonde 1 · Spannung", "V", 2, 3),
        0x15: ("Lambdasonde 2 · Spannung", "V", 2, 3),
        0x16: ("Lambdasonde 3 · Spannung", "V", 2, 3),
        0x17: ("Lambdasonde 4 · Spannung", "V", 2, 3),
        0x18: ("Lambdasonde 5 · Spannung", "V", 2, 3),
        0x19: ("Lambdasonde 6 · Spannung", "V", 2, 3),
        0x1A: ("Lambdasonde 7 · Spannung", "V", 2, 3),
        0x1B: ("Lambdasonde 8 · Spannung", "V", 2, 3),
        0x24: ("Lambdasonde 1", "λ", 4, 3),
        0x25: ("Lambdasonde 2", "λ", 4, 3),
        0x26: ("Lambdasonde 3", "λ", 4, 3),
        0x27: ("Lambdasonde 4", "λ", 4, 3),
        0x28: ("Lambdasonde 5", "λ", 4, 3),
        0x29: ("Lambdasonde 6", "λ", 4, 3),
        0x2A: ("Lambdasonde 7", "λ", 4, 3),
        0x2B: ("Lambdasonde 8", "λ", 4, 3),
        0x34: ("Lambdasonde 1 · Breitband", "λ", 4, 3),
        0x35: ("Lambdasonde 2 · Breitband", "λ", 4, 3),
        0x36: ("Lambdasonde 3 · Breitband", "λ", 4, 3),
        0x37: ("Lambdasonde 4 · Breitband", "λ", 4, 3),
        0x38: ("Lambdasonde 5 · Breitband", "λ", 4, 3),
        0x39: ("Lambdasonde 6 · Breitband", "λ", 4, 3),
        0x3A: ("Lambdasonde 7 · Breitband", "λ", 4, 3),
        0x3B: ("Lambdasonde 8 · Breitband", "λ", 4, 3),
    ]
    static func label(_ pid: Int) -> String {
        guard let entry = signals[pid] else { return String(format: "01 %02X", pid) }
        return entry.name + (entry.unit.isEmpty ? "" : " (" + entry.unit + ")")
    }

    static func payloads(_ response: String, pid: Int) -> [[UInt8]] {
        var result = [[UInt8]]()
        let prefix = String(format: "41%02X", pid)
        var numbered = "", index = 0
        func parse(_ line: String) {
            var text = line
            if text.hasPrefix("7E"), text.count >= 3, "89ABCDEF".contains(text.dropFirst(2).first!) { text.removeFirst(3) }
            else if text.hasPrefix("18DAF1"), text.count >= 8 { text.removeFirst(8) }
            if text.count == 17 && text.hasPrefix("8") { text.removeFirst() }
            if text.count == 18 && text.hasPrefix("08") { text.removeFirst(2) }
            guard text.count.isMultiple(of: 2), text.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return }
            if text.hasPrefix("0"), let length = Int(text.prefix(2), radix: 16),
               (3...7).contains(length), text.count == length * 2 + 2 || text.count == 16 {
                text = String(text.dropFirst(2).prefix(length * 2))
            }
            guard text.hasPrefix(prefix), text.count > 4 else { return }
            var bytes = [UInt8]()
            text.removeFirst(4)
            while !text.isEmpty {
                guard let byte = UInt8(text.prefix(2), radix: 16) else { return }
                bytes.append(byte)
                text.removeFirst(2)
            }
            result.append(bytes)
        }
        for line in response.uppercased().split(whereSeparator: { $0.isNewline || $0 == ">" }) {
            var hex = String(line.filter { !$0.isWhitespace })
            if hex.hasPrefix("SEARCHING") { hex = String(hex.dropFirst(9).drop(while: { $0 == "." })) }
            if hex.dropFirst().first == ":" {
                if Int(hex.prefix(1), radix: 16) == index {
                    numbered += hex.dropFirst(2)
                    index += 1
                } else { numbered = ""; index = -1 }
            } else { parse(hex) }
        }
        if !numbered.isEmpty { parse(numbered) }
        return result
    }

    static func supported(_ response: String, base: Int) -> Set<Int> {
        var ids = Set<Int>()
        for bytes in payloads(response, pid: base) where bytes.count == 4 {
            for i in 0..<32 where bytes[i / 8] & (128 >> (i % 8)) != 0 { ids.insert(base + i + 1) }
        }
        return ids
    }

    var oxygen: Int? = 0, pressure: Int? = 0, air: Int? = 0
    mutating func expect(_ supported: Set<Int>) {
        if supported.contains(0x4F) { oxygen = nil; pressure = nil }
        if supported.contains(0x50) { air = nil }
    }

    mutating func decode(_ response: String, pid: Int) -> Double? {
        let data = Self.payloads(response, pid: pid)
        if pid == 0x4F || pid == 0x50 {
            guard let first = data.first, first.count == 4, data.allSatisfy({ $0 == first }) else { return nil }
            if pid == 0x4F { oxygen = Int(first[0]); pressure = Int(first[3]) }
            else { air = Int(first[0]) }
            return nil
        }
        guard let signal = Self.signals[pid], let bytes = data.first(where: { $0.count == signal.bytes }) else { return nil }
        let raw = bytes.reduce(0) { $0 * 256 + Int($1) }
        let v = Double(raw)
        switch pid {
        case 0x01: return Double(bytes[0] & 127)
        case 0x0C: return v / 4
        case 0x05, 0x0F, 0x46, 0x5C: return v - 40
        case 0x06...0x09, 0x2D: return (v - 128) * 100 / 128
        case 0x0A: return v * 3
        case 0x0B: return pressure.map { $0 == 0 ? v : v * Double($0) * 10 / 255 }
        case 0x0E: return v / 2 - 64
        case 0x10: return air.map { $0 == 0 ? v / 100 : v * Double($0) * 10 / 65535 }
        case 0x14...0x1B: return Double(bytes[0]) / 200
        case 0x22: return v * 0.079
        case 0x23, 0x59: return v * 10
        case 0x24...0x2B, 0x34...0x3B, 0x44:
            let value = pid == 0x44 ? v : Double(raw >> 16)
            return oxygen.map { $0 == 0 ? value / 32768 : value * Double($0) / 65535 }
        case 0x32, 0x54: return Double(Int16(truncatingIfNeeded: raw)) / (pid == 0x32 ? 4 : 1)
        case 0x3C...0x3F: return v / 10 - 40
        case 0x42: return v / 1000
        case 0x53: return v / 200
        case 0x5D: return v / 128 - 210
        case 0x5E: return v / 20
        case 0x61, 0x62, 0x8E: return v - 125
        case 0x9D: return Double(raw >> 16) / 50
        case 0x9E: return v / 5
        case 0xA2: return v / 32
        case 0xA6: return v / 10
        case 0x04, 0x11, 0x2F, 0x2C, 0x2E, 0x43, 0x45, 0x47...0x4C, 0x52, 0x5A, 0x5B: return v * 100 / 255
        default: return v
        }
    }
}

struct SensorHistory {
    struct Reading {
        let time: Date
        let value: Double
    }
    private var values: [Int: [Reading]] = [:]
    mutating func add(_ value: Double, pid: Int, time: Date) {
        guard value.isFinite, time > (values[pid]?.last?.time ?? .distantPast) else { return }
        values[pid, default: []].append(Reading(time: time, value: value))
        values[pid]?.removeAll { time.timeIntervalSince($0.time) > 60 }
    }
    func snapshot(at time: Date, live: Bool = false) -> [Int: Double] {
        var result = [Int: Double]()
        for (pid, rows) in values {
            let age: TimeInterval = live ? (pid == 0x0D ? 3 : 15) : 5
            if let row = rows.last(where: { $0.time <= time }), time.timeIntervalSince(row.time) <= age {
                result[pid] = row.value
            }
        }
        return result
    }
    func recent(_ pid: Int, at now: Date) -> [Reading] {
        (values[pid] ?? []).filter { (0...60).contains(now.timeIntervalSince($0.time)) }
    }
}
