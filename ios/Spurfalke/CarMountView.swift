import CoreMotion
import SwiftUI

/// Only the two map views observe the high-frequency display value.
@MainActor final class CarMountBearing: ObservableObject {
    @Published fileprivate(set) var heading: Double?
}

@MainActor final class CarMountDriver: ObservableObject {
    let bearing = CarMountBearing()
    private let settings: UserDefaults
    private static let key = "carMountCalibration"
    private let motion = CMMotionManager()
    private var owner: UUID?
    @Published private(set) var mode: CarMount.Mode

    init(profile: UUID?) {
        let defaults = profile.flatMap { UserDefaults(suiteName: "at.mlautner.spurfalke.ios." + $0.uuidString) } ?? .standard
        settings = defaults
        mode = CarMount.Mode.restore(defaults.data(forKey: Self.key))
        motion.deviceMotionUpdateInterval = 0.05
        motion.showsDeviceMovementDisplay = false
    }

    var available: Bool {
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        return motion.isDeviceMotionAvailable && frames.contains(.xMagneticNorthZVertical) && frames.contains(.xTrueNorthZVertical)
    }

    var status: String {
        switch mode {
        case .gps: return "GPS aktiv"
        case .learning: return "Warte auf gerade Fahrt"
        case .zero(_, nil): return "0° gespeichert · GPS-Abgleich beim Losfahren"
        case .zero: return "0° gespeichert · GPS abgeglichen"
        case .calibrated: return "Halterung kalibriert"
        }
    }

    func parked(speed: Speed, adapter: CarAdapter) -> Bool {
        let now = Date()
        let gps = speed.position.flatMap { $0.usable(at: now) ? $0.kmh : nil }
        return CarMount.parked(driving: speed.current != nil || speed.detecting, gps: gps,
                               obd: adapter.history.snapshot(at: now, live: true)[13])
    }

    func select(_ value: CarMount.Mode) {
        guard mode != value else { return }
        if value == .gps { settings.removeObject(forKey: Self.key) }
        else { settings.set(try? JSONEncoder().encode(value), forKey: Self.key) }
        bearing.heading = nil
        mode = value
    }

    private func start(_ frame: CMAttitudeReferenceFrame) -> UUID {
        let id = UUID()
        motion.stopDeviceMotionUpdates()
        owner = id
        bearing.heading = nil
        motion.startDeviceMotionUpdates(using: frame)
        return id
    }

    private func stop(_ id: UUID) {
        guard owner == id else { return }
        owner = nil
        motion.stopDeviceMotionUpdates()
        bearing.heading = nil
    }

    private func orientation(_ reading: CMDeviceMotion) -> CarMount.Frame? {
        guard reading.magneticField.accuracy != .uncalibrated else { return nil }
        let m = reading.attitude.rotationMatrix
        return CarMount.Frame(north: .init(m.m11, m.m21, m.m31), west: .init(m.m12, m.m22, m.m32),
                              up: .init(m.m13, m.m23, m.m33))
    }

    /// The standing reference is relative. True north is needed only with active GPS.
    func capture(speed: Speed, adapter: CarAdapter) async -> String {
        guard available else { return "Kein Rotationssensor verfügbar." }
        guard parked(speed: speed, adapter: adapter) else { return "Bitte erst nach Fahrtende im Stand nullsetzen." }
        let id = start(.xMagneticNorthZVertical)
        defer { stop(id) }
        var stable = CarMount.Capture()
        let began = ProcessInfo.processInfo.systemUptime
        var last = began
        while !Task.isCancelled && owner == id {
            let time = ProcessInfo.processInfo.systemUptime
            guard time - began < 8 else {
                return "Kein stabiler Sensorwert. iPhone ruhig halten und Magnetquellen prüfen. Die bisherige Einstellung bleibt erhalten."
            }
            guard parked(speed: speed, adapter: adapter) else {
                return "Fahrzeug bewegt sich. Die bisherige Einstellung bleibt erhalten."
            }
            if let reading = motion.deviceMotion, reading.timestamp > last {
                last = reading.timestamp
                if let result = stable.sample(orientation(reading), at: last, now: time) {
                    select(result)
                    return "Geradeaus gespeichert. Nach dem Umsetzen erneut nullsetzen."
                }
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
        return "Messung abgebrochen."
    }

    /// Called only with an open map, active GPS and the cockpit in the foreground.
    func track(speed: Speed, nav: CarNavigation) async {
        guard available, mode != .gps, !Task.isCancelled else { return }
        let id = start(.xTrueNorthZVertical)
        defer { stop(id) }
        var filter = CarMount(mode: mode)
        var last = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled && owner == id && mode != .gps && speed.active {
            if mode != filter.mode { filter = CarMount(mode: mode) }
            let time = ProcessInfo.processInfo.systemUptime
            if let reading = motion.deviceMotion, reading.timestamp > last {
                last = reading.timestamp
                if (0...0.25).contains(time - last), let frame = orientation(reading) {
                    let course = speed.value == nil || nav.signalLost ? nil : speed.mapMotion.heading
                    filter.update(frame: frame, time: last, now: Date(), fix: speed.position,
                                  gps: course, measured: speed.trace.measuredCourse, route: nav.estimate?.heading)
                    if filter.mode != mode { select(filter.mode) }
                } else { filter.interrupt() }
            }
            let direction = filter.heading(at: time)
            if direction != bearing.heading { bearing.heading = direction }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
    }
}

struct CarMountSettings: View {
    @EnvironmentObject private var mount: CarMountDriver
    @EnvironmentObject private var speed: Speed
    @EnvironmentObject private var adapter: CarAdapter
    @Environment(\.scenePhase) private var phase
    @State private var capturing = false
    @State private var message: String?

    var body: some View {
        List {
            if !mount.available {
                Label("Kein Rotationssensor verfügbar. GPS bleibt aktiv.", systemImage: "location")
                    .accessibilityIdentifier("mount-unavailable")
            } else {
                Section {
                    Label(mount.status, systemImage: "location.north.circle")
                        .accessibilityIdentifier("mount-status")
                    Text("Das iPhone im Stand fest montieren und geradeaus ausrichten. Nach dem Umsetzen erneut nullsetzen.")
                    if capturing {
                        ProgressView("iPhone in der Halterung ruhig lassen …")
                        Button("Abbrechen", role: .cancel) { capturing = false }
                    } else {
                        Button("Jetzt geradeaus · 0°") {
                            message = nil
                            capturing = true
                        }.tint(CarStyle.green).accessibilityIdentifier("mount-zero")
                    }
                    if let message { Text(message).foregroundStyle(.secondary) }
                }
                Section {
                    Text("Alternativ im Stand starten und danach mit offener Karte mindestens vier Sekunden geradeaus fahren, ab 15 km/h.")
                    Button("Über Geradeausfahrt kalibrieren") {
                        guard mount.parked(speed: speed, adapter: adapter) else {
                            message = "Bitte erst nach Fahrtende kalibrieren."
                            return
                        }
                        mount.select(.learning)
                        message = "Bereit für die nächste gerade Fahrt."
                    }.accessibilityIdentifier("mount-learn")
                }.disabled(capturing)
            }
            if mount.mode != .gps {
                Button("Nur GPS verwenden") {
                    mount.select(.gps)
                    message = nil
                }.disabled(capturing).accessibilityIdentifier("mount-gps")
            }
            Text("Kompass und Gyroskop beeinflussen nur die Kartenanzeige. Bei unzuverlässigem Signal verwendet die App die Fahrtrichtung aus GPS.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .navigationTitle("Kompass & Gyroskop").navigationBarTitleDisplayMode(.inline)
        .onChange(of: phase) { _, value in if value != .active { capturing = false } }
        .onDisappear { capturing = false }
        .task(id: capturing) {
            guard capturing, phase == .active else { return }
            let text = await mount.capture(speed: speed, adapter: adapter)
            guard !Task.isCancelled, capturing else { return }
            message = text
            capturing = false
        }
    }
}
