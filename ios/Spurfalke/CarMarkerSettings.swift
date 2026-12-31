import SwiftUI
import MapKit

extension CarMark {
    var color: Color {
        switch self {
        case .radar: return CarStyle.amber
        case .hazard: return CarStyle.red
        case .parking: return CarStyle.blue
        }
    }

    var symbol: String {
        switch self {
        case .radar: return "dot.radiowaves.left.and.right"
        case .hazard: return "exclamationmark.triangle.fill"
        case .parking: return "parkingsign.circle.fill"
        }
    }
}

struct CarMarkerSettings: View {
    @ObservedObject var book: Logbook
    @ObservedObject var speed: Speed
    @ObservedObject var adapter: CarAdapter
    @AppStorage("handsFree") private var lock = false
    @State private var removing: CarPlace?
    private var locked: Bool { adapter.controlsLocked(lock, gps: speed.position) }

    var body: some View {
        List {
            Section {
                ForEach(CarMark.allCases, id: \.self) { kind in
                    NavigationLink {
                        points(kind)
                    } label: {
                        HStack {
                            Label(kind.rawValue, systemImage: kind.symbol).foregroundStyle(kind.color)
                            Spacer()
                            Text("\(book.data.marks(kind).count)").monospacedDigit()
                        }
                    }
                    .disabled(locked).accessibilityIdentifier("marks-" + kind.rawValue)
                }
            } header: {
                Text("Gespeicherte Punkte")
            } footer: {
                Text("Radar und Gefahr erscheinen sieben Tage auf der Karte. Parkpositionen bleiben erhalten. Die Karte zeigt die 1.000 neuesten Markierungen. Alle Einträge bleiben bis zum Löschen in dieser Liste.")
                if locked { Text("Bedienung nur im Stand") }
            }
        }
        .navigationTitle("Markierungen")
    }

    private func points(_ kind: CarMark) -> some View {
        let saved = book.data.marks(kind)
        return List {
            if saved.isEmpty { Text("Keine gespeicherten Punkte.") }
            ForEach(saved) { place in
                Section {
                    Text(CarDestination.place(place.latitude, place.longitude).title)
                        .monospacedDigit().textSelection(.enabled)
                    NavigationLink("Auf der Karte öffnen") { CarMarkerMap(place: place, kind: kind) }
                        .disabled(locked || !place.validLocation)
                    Button("Markierung löschen", role: .destructive) { removing = place }
                        .disabled(locked || !book.loaded || book.unsaved)
                } header: {
                    Text(place.date.formatted(date: .numeric, time: .shortened)).foregroundStyle(kind.color)
                }
            }
        }
        .navigationTitle(kind.rawValue)
        .alert("Markierung löschen?", isPresented: Binding(get: { removing != nil }, set: {
            if !$0 { removing = nil }
        }), presenting: removing) { place in
            Button("Löschen", role: .destructive) {
                guard !locked, book.loaded, !book.unsaved else { return }
                book.save { _ = $0.removeMark(place) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { place in Text("\(place.title) · \(place.date.formatted())") }
    }
}

private struct CarMarkerMap: View {
    let place: CarPlace
    let kind: CarMark
    @State private var roads: [CarLimits.Road]?
    @State private var extent = 600.0
    @State private var online = false

    var body: some View {
        VStack {
            Text(CarDestination.place(place.latitude, place.longitude).title)
                .monospacedDigit().textSelection(.enabled)
            if online {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: place.location, distance: 750))) {
                    Marker(kind.rawValue, systemImage: kind.symbol, coordinate: place.location).tint(kind.color)
                }
            } else if let roads {
                if roads.isEmpty {
                    ContentUnavailableView("Keine lokalen Straßen", systemImage: "map",
                                           description: Text("Die Offline-Übersicht deckt Österreich ab."))
                } else {
                    CarRoadCanvas(origin: place.fix, focus: place.fix, roads: roads, places: [place],
                                  extent: extent, bearing: 0)
                        .background(CarStyle.surface)
                        .overlay {
                            Image(systemName: kind.symbol).font(.title2.bold()).foregroundStyle(kind.color)
                                .padding(9).background(CarStyle.night, in: Circle()).offset(y: -31)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    HStack {
                        Button { extent = min(1050, extent * 2) } label: { Image(systemName: "minus") }
                            .accessibilityLabel("Herauszoomen").disabled(extent >= 1050)
                        Spacer()
                        Text("Nord oben · © OpenStreetMap-Mitwirkende").font(.caption2)
                        Spacer()
                        Button { extent = max(120, extent / 2) } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Hineinzoomen").disabled(extent <= 120)
                    }.buttonStyle(.bordered)
                }
            } else {
                ProgressView("Lokale Straßen werden geladen …").frame(maxHeight: .infinity)
            }
            Button(online ? "Zur Offline-Übersicht" : "Apple Karten · online") { online.toggle() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .navigationTitle(kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: place.id) {
            guard let url = Bundle.main.url(forResource: "austria", withExtension: "limits") else {
                roads = []
                return
            }
            let point = place.fix
            let lines = await Task.detached(priority: .userInitiated) {
                CarLimits(url: url)?.roads(around: point) ?? []
            }.value
            if !Task.isCancelled { roads = lines }
        }
    }
}

struct CarRoadCanvas: View {
    let origin: Fix
    let focus: Fix
    let roads: [CarLimits.Road]
    let places: [CarPlace]
    let extent, bearing: Double
    var trailPoints = [LiveTrace.Point]()

    var body: some View {
        Canvas { graphics, size in
            let scale = max(size.width, size.height) / extent
            let lon = 111195 * cos(origin.latitude * .pi / 180)
            func point(_ latitude: Double, _ longitude: Double) -> CGPoint {
                CGPoint(x: (longitude - origin.longitude) * lon, y: (origin.latitude - latitude) * 111195)
            }
            let here = point(focus.latitude, focus.longitude)
            graphics.translateBy(x: size.width / 2, y: size.height / 2)
            graphics.rotate(by: .degrees(-bearing))
            graphics.scaleBy(x: scale, y: scale)
            graphics.translateBy(x: -here.x, y: -here.y)
            var major = Path(), minor = Path()
            for road in roads {
                let a = CGPoint(x: road.x, y: road.y), b = CGPoint(x: road.endX, y: road.endY)
                if road.major { major.move(to: a); major.addLine(to: b) }
                else { minor.move(to: a); minor.addLine(to: b) }
            }
            func draw(_ path: Path, _ color: Color, _ width: Double) {
                graphics.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width / scale, lineCap: .round, lineJoin: .round))
            }
            draw(minor, Color(red: 0.24, green: 0.33, blue: 0.42), 3)
            draw(major, Color(red: 0.44, green: 0.55, blue: 0.65), 5)
            if !trailPoints.isEmpty {
                var trail = Path()
                var segment: Int?
                for row in trailPoints {
                    let p = point(row.fix.latitude, row.fix.longitude)
                    if row.segment == segment { trail.addLine(to: p) } else { trail.move(to: p) }
                    segment = row.segment
                }
                draw(trail, Color.purple, 6)
                draw(trail, CarStyle.violet, 2)
            }
            for place in places {
                let p = point(place.latitude, place.longitude)
                let radius = 6 / scale
                let marker = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                graphics.fill(marker, with: .color(place.mark?.color ?? CarStyle.amber))
                draw(marker, .white, 1)
            }
        }
    }
}
