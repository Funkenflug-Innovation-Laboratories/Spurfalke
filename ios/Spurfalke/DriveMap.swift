import MapKit
import SwiftUI

struct DriveMap: View {
    @ObservedObject var speed: Speed
    @Binding var tab: Int
    @State private var camera: MapCameraPosition = .automatic
    @State private var following = true
    @State private var courseUp = false
    @State private var zoom: Double = 950
    @State private var cameraHeading: Double = 0

    private var hasFix: Bool { speed.value != nil && speed.position != nil }

    private func centre() {
        guard hasFix, let point = speed.position else { return }
        following = true
        camera = .camera(MapCamera(centerCoordinate: point.coordinate, distance: zoom,
                                   heading: courseUp ? speed.trace.heading ?? 0 : 0, pitch: 0))
    }

    private var lines: [[CLLocationCoordinate2D]] {
        var segments = [[CLLocationCoordinate2D]]()
        var id: Int?
        for point in speed.trace.points {
            if id != point.segment {
                id = point.segment
                segments.append([])
            }
            segments[segments.count - 1].append(point.fix.coordinate)
        }
        return segments.filter { $0.count > 1 }
    }

    var body: some View {
        Group {
            if !speed.active || !speed.mapEnabled {
                ContentUnavailableView {
                    Label("Live-Karte", systemImage: "map")
                } description: {
                    Text("Apple Karten lädt den Kartenausschnitt online. Die Spur bleibt bis zu 15 Minuten im Arbeitsspeicher. Zum Verwerfen die Karte mit × schließen oder GPS stoppen.")
                } actions: {
                    if speed.active {
                        Button("Karte öffnen") { speed.enableMap() }
                            .buttonStyle(.borderedProminent).accessibilityIdentifier("open-map")
                    } else {
                        Button("GPS im Cockpit starten") { tab = 0 }.buttonStyle(.borderedProminent)
                    }
                }
            } else if speed.position == nil {
                ContentUnavailableView {
                    Label("Warte auf GPS", systemImage: "location.slash")
                } description: {
                    Text("Die Karte erscheint bei einem gültigen Messpunkt.")
                } actions: {
                    Button("Karte schließen") { speed.disableMap() }
                        .accessibilityIdentifier("close-map")
                }
            } else {
                live
            }
        }
        .onChange(of: speed.position?.time) { _, time in
            if time == nil {
                camera = .automatic
                cameraHeading = 0
                following = true
            } else if following && !camera.positionedByUser { centre() }
        }
        .onChange(of: speed.mapEnabled) { _, enabled in
            if !enabled {
                camera = .automatic
                zoom = 950
                cameraHeading = 0
                following = true
                courseUp = false
            }
        }
    }

    private var live: some View {
        let segments = lines
        return Map(position: $camera, interactionModes: [.pan, .zoom, .rotate]) {
            ForEach(segments.indices, id: \.self) { i in
                MapPolyline(coordinates: segments[i]).stroke(Edition.color, lineWidth: 5)
            }
            if let point = speed.position, speed.value != nil {
                Annotation("Position", coordinate: point.coordinate) {
                    Image(systemName: speed.trace.heading == nil ? "circle.fill" : "location.north.fill")
                        .font(.title2).foregroundStyle(.black)
                        .rotationEffect(.degrees((speed.trace.heading ?? 0) - cameraHeading))
                        .padding(9).background(Edition.color, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 3)
                        .accessibilityLabel(speed.trace.heading == nil ? "GPS-Position" : "GPS-Fahrtrichtung")
                }.annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .mapControls { MapScaleView() }
        .onAppear { if following { centre() } }
        .onChange(of: camera.positionedByUser) { _, manual in
            if manual { following = false }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            cameraHeading = context.camera.heading
            zoom = context.camera.distance
        }
        .safeAreaInset(edge: .top) {
            HStack {
                if let speed = speed.value {
                    Text("\(Int(speed.rounded())) km/h").font(.title2.bold()).monospacedDigit()
                        .accessibilityIdentifier("map-speed")
                } else {
                    Label("GPS fehlt", systemImage: "location.slash").foregroundStyle(.orange)
                        .accessibilityIdentifier("map-no-gps")
                }
                Spacer()
                Button { speed.disableMap() } label: {
                    Label("Karte schließen", systemImage: "xmark.circle.fill").labelStyle(.iconOnly).font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }.accessibilityIdentifier("close-map")
            }.padding().background(.ultraThinMaterial)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                mapButton(courseUp ? "Nord oben" : "Fahrtrichtung",
                          symbol: courseUp ? "safari" : "location.north") {
                    guard hasFix else { return }
                    courseUp.toggle()
                    centre()
                }
                .accessibilityIdentifier("map-orientation")
                Spacer(minLength: 0)
                mapButton("Zentrieren", symbol: following ? "location.fill" : "location") { centre() }
                    .background(!following && hasFix ? Edition.color.opacity(0.25) : .clear, in: Capsule())
                    .accessibilityIdentifier("recenter")
                    .accessibilityValue(!hasFix ? "GPS fehlt" : following ? "Folgt der Position" : "Pausiert")
            }
            .disabled(!hasFix)
            .buttonStyle(.bordered)
            .padding(10).background(.ultraThinMaterial)
        }
    }

    private func mapButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: symbol).fixedSize()
                Image(systemName: symbol)
            }
            .frame(minWidth: 44, minHeight: 32)
        }
        .accessibilityLabel(title)
    }
}

private extension Fix {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
