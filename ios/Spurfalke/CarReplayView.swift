import SwiftUI

/// The route and the two traces are built once. Playback only moves their
/// cursors, without requesting map tiles or starting the GPS receiver.
private struct ReplayArt {
    let model: CarPlayback
    let centre: Fix?
    let scaleX: Double
    let span: CGSize
    let start, finish: CGPoint?
    var line = Path()
    var speed = Path(), volts = Path()

    init(_ samples: [CarSample]) {
        model = CarPlayback(samples)
        let fixes = samples.compactMap(\.fix)
        var west = Double.infinity, east = -Double.infinity, south = west, north = east
        for fix in fixes {
            west = min(west, fix.longitude)
            east = max(east, fix.longitude)
            south = min(south, fix.latitude)
            north = max(north, fix.latitude)
        }
        let midpoint: Fix? = fixes.first.map {
            Fix(time: $0.time, latitude: (south+north)/2, longitude: (west+east)/2, kmh: 0, accuracy: 1)
        }
        centre = midpoint
        let factor = 111195 * cos((midpoint?.latitude ?? 0) * .pi / 180)
        scaleX = factor
        span = CGSize(width: max(180, (east-west) * factor), height: max(180, (north-south) * 111195))
        func xy(_ p: Fix) -> CGPoint {
            CGPoint(x: (p.longitude - (midpoint?.longitude ?? 0)) * factor,
                    y: ((midpoint?.latitude ?? 0) - p.latitude) * 111195)
        }
        start = fixes.first.map(xy)
        finish = fixes.last.map(xy)
        for leg in CarSample.routeSegments(samples) {
            line.move(to: xy(leg[0]))
            for point in leg.dropFirst() { line.addLine(to: xy(point)) }
        }
        var previous: CarSample?
        for (i, sample) in samples.enumerated() {
            let x = Double(i) / Double(max(1, samples.count - 1))
            let dt = sample.time.timeIntervalSince(previous?.time ?? .distantPast)
            let connected = previous != nil && dt > 0 && dt <= 5 && sample.newLeg != true
            let p = CGPoint(x: x, y: 1 - max(0, min(1, sample.kmh / 160)))
            if connected { speed.addLine(to: p) } else { speed.move(to: p) }
            if let v = sample.readings?[0x42] {
                let point = CGPoint(x: x, y: 1 - max(0, min(1, (v - 9) / 8)))
                if connected && previous?.readings?[0x42] != nil { volts.addLine(to: point) }
                else { volts.move(to: point) }
            }
            previous = sample
        }
    }

    func xy(_ p: Fix) -> CGPoint {
        guard let centre else { return .zero }
        return CGPoint(x: (p.longitude - centre.longitude) * scaleX,
                       y: (centre.latitude - p.latitude) * 111195)
    }
}

// Limit the moving street overlay to the visible area, independent of trip
// length. Moving within a cell never causes another index read.
private struct ReplayArea: Equatable {
    let latitude, longitude: Double
    init(_ fix: Fix) {
        latitude = (fix.latitude * 500).rounded() / 500
        longitude = (fix.longitude * 500).rounded() / 500
    }
}

private struct ReplayRoads {
    let area: ReplayArea
    var minor = Path(), major = Path()
    var available: Bool { !minor.isEmpty || !major.isEmpty }

    init(_ area: ReplayArea, projection: ReplayArt) {
        self.area = area
        guard let url = Bundle.main.url(forResource: "austria", withExtension: "limits"),
              let index = CarLimits(url: url) else { return }
        let centre = Fix(time: Date(), latitude: area.latitude, longitude: area.longitude, kmh: 0, accuracy: 1)
        let offset = projection.xy(centre)
        let factor = projection.scaleX / max(1, 111195 * cos(area.latitude * .pi / 180))
        for road in index.roads(around: centre) {
            let a = CGPoint(x: offset.x + road.x * factor, y: offset.y + road.y)
            let b = CGPoint(x: offset.x + road.endX * factor, y: offset.y + road.endY)
            if road.major { major.move(to: a); major.addLine(to: b) }
            else { minor.move(to: a); minor.addLine(to: b) }
        }
    }
}

private struct RecordedRoute: View {
    let art: ReplayArt
    let point: Fix?
    @State private var follow = false
    @State private var roads: ReplayRoads?
    private var area: ReplayArea? {
        if follow { return point.map(ReplayArea.init) }
        return max(art.span.width, art.span.height) <= 1500 ? art.centre.map(ReplayArea.init) : nil
    }
    var body: some View {
        let shown = area
        let layer = roads?.area == shown ? roads : nil
        return Canvas { context, size in
            let focus = follow ? point.map(art.xy) : nil
            let overview = max(0.00001, min((size.width - 54) / art.span.width, (size.height - 70) / art.span.height))
            let scale = focus == nil ? overview : max(size.width, size.height) / 550
            context.translateBy(x: size.width / 2, y: (size.height - 12) / 2)
            context.scaleBy(x: scale, y: scale)
            if let focus { context.translateBy(x: -focus.x, y: -focus.y) }
            func stroke(_ path: Path, _ color: Color, _ width: CGFloat) {
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width / scale, lineCap: .round, lineJoin: .round))
            }
            func marker(_ p: CGPoint?, _ color: Color, _ radius: CGFloat) {
                guard let p else { return }
                let rect = CGRect(x: p.x - radius / scale, y: p.y - radius / scale,
                                  width: 2 * radius / scale, height: 2 * radius / scale)
                let circle = Path(ellipseIn: rect)
                context.fill(circle, with: .color(color))
                stroke(circle, .white, 1.5)
            }
            if let layer {
                stroke(layer.minor, Color(red: 0.21, green: 0.31, blue: 0.43), 2)
                stroke(layer.major, Color(red: 0.34, green: 0.45, blue: 0.56), 4)
            }
            stroke(art.line, CarStyle.night, 8)
            stroke(art.line, CarStyle.violet, 4)
            marker(art.start, .green, 6)
            marker(art.finish, .red, 6)
            marker(point.map(art.xy), CarStyle.blue, 9)
        }
        .background(CarStyle.surface)
        .accessibilityLabel("Gespeicherte Strecke")
        .task(id: shown) {
            guard let shown else { roads = nil; return }
            let projection = art
            let value = await Task.detached(priority: .userInitiated) { ReplayRoads(shown, projection: projection) }.value
            if !Task.isCancelled { roads = value }
        }
        .overlay(alignment: .topTrailing) {
            Button { follow.toggle() } label: {
                Label(follow ? "Übersicht" : "Position folgen", systemImage: follow ? "arrow.up.left.and.arrow.down.right" : "location.fill")
                    .font(.caption.bold()).lineLimit(1)
            }.accessibilityIdentifier("replay-follow").disabled(!follow && point == nil)
                .buttonStyle(.borderedProminent).tint(CarStyle.night).foregroundStyle(CarStyle.blue).padding(7)
        }
        .overlay(alignment: .bottom) {
            Text(layer?.available == true ? "Offline · © OpenStreetMap-Mitwirkende" : "GPS-Spur · ohne Hintergrundkarte")
                .font(.caption2).padding(4).background(CarStyle.night.opacity(0.9), in: Capsule()).padding(5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

private struct RecordedPlot: View {
    let art: ReplayArt
    let index: Int
    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text("Tempo · km/h").foregroundStyle(CarStyle.blue)
                Spacer()
                Text("Spannung · V").foregroundStyle(CarStyle.amber)
            }.font(.caption.bold())
            Canvas { graphics, size in
                for level in [0.0, 0.5, 1.0] {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: level * size.height))
                    path.addLine(to: CGPoint(x: size.width, y: level * size.height))
                    graphics.stroke(path, with: .color(CarStyle.border), lineWidth: 1)
                }
                let scale = CGAffineTransform(scaleX: size.width, y: size.height)
                graphics.stroke(art.speed.applying(scale), with: .color(CarStyle.blue), lineWidth: 2)
                graphics.stroke(art.volts.applying(scale), with: .color(CarStyle.amber), lineWidth: 2)
                let x = size.width * Double(index) / Double(max(1, art.model.samples.count - 1))
                graphics.fill(Path(CGRect(x: x-1, y: 0, width: 2, height: size.height)), with: .color(CarStyle.green))
            }.frame(height: 52).accessibilityHidden(true)
        }
    }
}

struct CarReplayView: View {
    let trip: Trip
    let split: (CarPlayback.Cut) async throws -> Void
    @Environment(\.scenePhase) private var phase
    @State private var art: ReplayArt?
    @State private var index = 0
    @State private var playing = false
    @State private var selection: CarPlayback.Cut?
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            if let art, art.model.samples.indices.contains(index) {
                player(art)
            } else {
                ProgressView("Fahrt wird geladen …").padding()
            }
        }
        .background(CarStyle.night.ignoresSafeArea())
        .navigationTitle("Fahrtwiedergabe").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .disabled(busy)
        .task {
            guard art == nil else { return }
            let rows = trip.samples ?? []
            art = await Task.detached(priority: .userInitiated) { ReplayArt(rows) }.value
        }
        .task(id: playing) {
            guard playing, let model = art?.model else { return }
            while playing, let delay = model.delay(after: index) {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard playing, !Task.isCancelled else { return }
                index += 1
            }
            if !Task.isCancelled { playing = false }
        }
        .onChange(of: phase) { _, value in if value != .active { playing = false } }
        .onDisappear { playing = false }
        .alert("Fahrt an diesem Punkt teilen?", isPresented: Binding(
            get: { selection != nil }, set: { if !$0 { selection = nil } }), presenting: selection) { cut in
            Button("Teilen", role: .destructive) {
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    do { try await split(cut) } catch { failed = true }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { cut in
            Text("\(cut.date.formatted()) · \(distanceLabel(cut.firstMetres)) und \(distanceLabel(cut.secondMetres)). Die Gesamtdistanz bleibt erhalten. Beide Teile übernehmen den Zweck. Notiz und Tankbelege bleiben beim ersten Teil.")
        }
        .alert("Teilen fehlgeschlagen", isPresented: $failed) {
            Button("Schließen", role: .cancel) {}
        } message: { Text("Die Fahrt bleibt unverändert. Bitte den Speicher und die Messdatei prüfen.") }
    }

    private func player(_ art: ReplayArt) -> some View {
        let model = art.model
        let row = model.samples[index]
        let end = model.samples.count - 1
        let cut = model.cut(trip, at: index)
        return VStack(spacing: 12) {
            if art.centre != nil {
                RecordedRoute(art: art, point: row.fix).frame(height: 236)
            } else {
                Label("Ohne gespeicherte GPS-Spur", systemImage: "location.slash").foregroundStyle(CarStyle.muted)
            }
            HStack {
                Text(row.time, format: .dateTime.hour().minute().second()).font(.title3.bold())
                Spacer()
                Text("\(index+1) / \(end+1)").foregroundStyle(CarStyle.muted).accessibilityIdentifier("replay-index")
                Text("5×").font(.caption.bold()).foregroundStyle(CarStyle.green)
                    .padding(6).background(CarStyle.green.opacity(0.16), in: Capsule())
            }.monospacedDigit()
            VStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    metric("Tempo", quantity(row.kmh, 0, " km/h"), CarStyle.blue)
                    metric("Drehzahl", quantity(row.readings?[0x0C], 0, " U/min"))
                    metric("Kühlmittel", quantity(row.readings?[0x05], 0, " °C"))
                    metric("Spannung", quantity(row.readings?[0x42], 1, " V"), CarStyle.amber)
                    metric("Durchfluss", quantity(row.readings?[0x5E], 1, " l/h"))
                    metric("Tank", quantity(row.readings?[0x2F], 0, " %"))
                }
                RecordedPlot(art: art, index: index)
            }.padding(14).background(CarStyle.surface, in: RoundedRectangle(cornerRadius: 18))
            Slider(value: Binding(get: { Double(index) }, set: {
                playing = false
                index = max(0, min(end, Int($0.rounded())))
            }), in: 0...Double(max(1, end)), step: 1, onEditingChanged: { editing in if editing { playing = false } })
            .disabled(end == 0).accessibilityLabel("Messpunkt").accessibilityIdentifier("replay-seek")
            HStack(spacing: 12) {
                Button {
                    if !playing && index == end { index = 0 }
                    playing.toggle()
                } label: {
                    Label(playing ? "Pause" : "Abspielen", systemImage: playing ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }.tint(CarStyle.green).disabled(end == 0).accessibilityIdentifier("replay-play")
                Button {
                    playing = false
                    selection = cut
                } label: {
                    Label("Hier teilen", systemImage: "scissors").frame(maxWidth: .infinity, minHeight: 34)
                }.tint(CarStyle.amber).disabled(cut == nil).accessibilityIdentifier("replay-split")
            }.buttonStyle(.borderedProminent).foregroundStyle(CarStyle.night)
            if busy { ProgressView("Fahrt wird geteilt …") }
            else if !model.hasCompleteGPS || end < 2 || (trip.measurement?.points ?? end+1) != end+1 {
                Text("Zum Teilen ist eine durchgängige GPS-Aufzeichnung mit mindestens drei Punkten erforderlich.")
                    .font(.footnote).foregroundStyle(CarStyle.muted)
            } else if cut == nil {
                Text("Zum Teilen einen Punkt innerhalb der Fahrt wählen.").font(.footnote).foregroundStyle(CarStyle.muted)
            }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func metric(_ title: String, _ reading: String, _ color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(CarStyle.muted)
            Text(reading).font(.headline.monospacedDigit()).foregroundStyle(color).minimumScaleFactor(0.68).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
