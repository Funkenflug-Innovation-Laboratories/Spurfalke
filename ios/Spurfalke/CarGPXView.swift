import SwiftUI
import MapKit
import UniformTypeIdentifiers

private struct GPXFile: Identifiable {
    let id = UUID()
    let stages: [CarGPX]

    static func open(_ url: URL) throws -> GPXFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try GPXFile(stages: CarGPX.read(url))
    }
}

struct CarGPXButton: View {
    @ObservedObject var nav: CarNavigation
    @ObservedObject var speed: Speed
    @ObservedObject var adapter: CarAdapter
    var started: () -> Void
    @AppStorage("handsFree") private var lock = false
    @State private var picking = false
    @State private var loading = false
    @State private var file: GPXFile?
    @State private var problem: String?
    @State private var closePicker = false

    private var locked: Bool { adapter.controlsLocked(lock, gps: speed.position) }

    var body: some View {
        Section {
            Button {
                problem = nil
                picking = true
            } label: {
                Label("GPX-Tour importieren", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            }.accessibilityIdentifier("nav-import-gpx")
                .disabled(loading || nav.busy || locked)
            if loading { ProgressView("Lese GPX …") }
            if locked { Text("Bedienung nur im Stand") }
            if let problem { Text(problem).foregroundStyle(CarStyle.amber) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard !locked, !nav.busy else { return }
            guard let url = try? result.get() else { problem = "Datei konnte nicht geöffnet werden."; return }
            loading = true
            Task { @MainActor in
                defer { loading = false }
                let loaded = await Task.detached(priority: .userInitiated) { try GPXFile.open(url) }.result
                guard !locked, !nav.busy else { return }
                switch loaded {
                case .success(let document): file = document
                case .failure:
                    problem = "GPX mit Route oder Track wählen · max. 12 MB, 100 Etappen und 100.000 Punkte."
                }
            }
        }
        .sheet(item: $file, onDismiss: {
            if closePicker { closePicker = false; started() }
        }) { document in
            GPXSelection(file: document, nav: nav, speed: speed, adapter: adapter) {
                closePicker = true
                file = nil
            }
        }
    }
}

private struct GPXSelection: View {
    let file: GPXFile
    @ObservedObject var nav: CarNavigation
    @ObservedObject var speed: Speed
    @ObservedObject var adapter: CarAdapter
    let finish: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("handsFree") private var lock = false
    @State private var selected: CarGPX?
    @State private var preview: Preview?
    @State private var problem: String?
    @State private var request: MKDirections?
    @State private var status = ""

    private struct Preview {
        let journey: CarTour<CarNavigation.Leg>
        let original: MKPolyline
        let reversed: Bool
        let start: CarGPX.Point
        var distance: Double { journey.legs.reduce(0) { $0 + $1.route.distance } }
        var minutes: Double { journey.legs.reduce(0) { $0 + $1.route.expectedTravelTime } / 60 }
    }

    private var locked: Bool { adapter.controlsLocked(lock, gps: speed.position) }
    private var here: CarGPX.Point? {
        let now = Date()
        guard speed.active, speed.value != nil, let fix = speed.position, fix.usable(at: now),
              now.timeIntervalSince(fix.time) < 3 else { return nil }
        return .init(latitude: fix.latitude, longitude: fix.longitude)
    }

    private func cancel() {
        request?.cancel()
        request = nil
        status = ""
    }

    private func begin(_ stage: CarGPX, reversed: Bool) {
        guard request == nil, !locked, !nav.busy else { return }
        guard let start = here else { problem = "Für den Start bitte GPS abwarten."; return }
        let targets = stage.targets(from: start, reversed: reversed)
        problem = nil
        preview = nil
        status = "Straßenroute wird berechnet …"
        Task { @MainActor in
            var legs = [CarNavigation.Leg]()
            var from = start
            for (index, target) in targets.enumerated() {
                guard !status.isEmpty, !locked, speed.active else { cancel(); return }
                status = "Abschnitt \(index + 1) von \(targets.count)"
                let plan = MKDirections.Request()
                plan.transportType = .automobile
                plan.source = MKMapItem(placemark: MKPlacemark(coordinate: from.location))
                plan.destination = MKMapItem(placemark: MKPlacemark(coordinate: target.location))
                let query = MKDirections(request: plan)
                request = query
                let response = try? await query.calculate()
                guard request === query else { return }
                request = nil
                guard !locked, speed.active else { cancel(); return }
                guard let route = response?.routes.first, let leg = nav.leg(route) else {
                    problem = "Für Abschnitt \(index + 1) ist keine Straßenroute verfügbar. Verbindung und Etappe prüfen."
                    status = ""
                    return
                }
                legs.append(leg)
                from = target
            }
            status = ""
            guard let journey = CarTour(targets: targets, legs: legs, lengths: legs.map({ $0.route.distance })) else {
                problem = "Die Route ist unvollständig."
                return
            }
            let coordinates = stage.points.map(\.location)
            let original = MKPolyline(coordinates: coordinates, count: coordinates.count)
            preview = Preview(journey: journey, original: original, reversed: reversed, start: start)
        }
    }

    private func start(_ result: Preview) {
        guard !locked, !nav.busy else { return }
        guard let here else { problem = "Für den Start bitte GPS abwarten."; return }
        guard here.metres(to: result.start) <= 35 else {
            problem = "Dein Standort hat sich geändert. Bitte die Richtung erneut wählen."
            preview = nil
            return
        }
        nav.startTour(result.journey, original: result.original)
        speed.enableMap()
        finish()
    }

    var body: some View {
        NavigationStack {
            List {
                if let stage = selected {
                    stageView(stage)
                } else {
                    ForEach(file.stages.indices, id: \.self) { i in
                        Button("\(i + 1). \(file.stages[i].label)") { selected = file.stages[i] }
                            .disabled(locked || nav.busy)
                    }
                }
                if locked { Text("Bedienung nur im Stand").foregroundStyle(CarStyle.amber) }
                if let problem { Text(problem).foregroundStyle(CarStyle.amber) }
            }
            .navigationTitle(selected == nil ? "GPX · Etappe wählen" : "GPX-Tour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zurück") {
                        cancel()
                        if selected == nil { dismiss() }
                        else { selected = nil; preview = nil; problem = nil }
                    }
                }
            }
        }
        .onChange(of: locked) { _, value in if value { cancel() } }
        .onChange(of: speed.active) { _, value in if !value { cancel(); preview = nil } }
        .onDisappear { cancel() }
    }

    @ViewBuilder private func stageView(_ stage: CarGPX) -> some View {
        Section(stage.label) {
            if let preview {
                comparison(preview)
                Text("\(preview.reversed ? "Umgekehrt" : "Vorwärts") · \(distanceLabel(preview.distance)) · \(quantity(preview.minutes, 0, " min"))")
                Text("Violett zeigt die GPX-Spur, Blau die Straßenroute. Vor der Abfahrt vergleichen.")
                if nav.active || !nav.routes.isEmpty {
                    Text("Der Start ersetzt die bisherige Planung.").foregroundStyle(CarStyle.amber)
                }
                Button("Tour starten") { start(preview) }
                    .disabled(locked || nav.busy || here == nil)
                Button("Richtung ändern") { self.preview = nil; problem = nil }
            } else if !status.isEmpty {
                ProgressView(status)
                Button("Berechnung abbrechen") { cancel() }
            } else {
                Text("Mit der Richtungswahl berechnet Apple Karten online eine Straßenroute vom aktuellen Standort über bis zu \(stage.anchors.count - 1) Zwischenziele. Sie kann von der GPX-Spur abweichen.")
                Button("Vorwärts") { begin(stage, reversed: false) }.disabled(locked || nav.busy || here == nil)
                Button("Umgekehrt") { begin(stage, reversed: true) }.disabled(locked || nav.busy || here == nil)
            }
            if here == nil { Text("Im Cockpit GPS starten und auf eine aktuelle Position warten.") }
        }
    }

    private func comparison(_ result: Preview) -> some View {
        Map {
            MapPolyline(result.original).stroke(CarStyle.violet, lineWidth: 9)
            ForEach(result.journey.legs.indices, id: \.self) { i in
                MapPolyline(result.journey.legs[i].route).stroke(.blue, lineWidth: 4)
                Marker(i == result.journey.legs.count - 1 ? "Ziel" : "\(i + 1)",
                       coordinate: result.journey.targets[i].location)
            }
        }.frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
