import SwiftUI
import MapKit

extension Logbook {
    func savePlace(_ point: CarPlace, name: String, replacing previous: CarPlace? = nil) -> Journal.PlaceResult {
        guard loaded, !unsaved else { return .changed }
        var copy = data
        let result = copy.storePlace(point, name: name, replacing: previous)
        if result == .saved { save { $0.places = copy.places } }
        return result
    }
}

struct CarPlaceDraft: Identifiable {
    let id = UUID()
    let point: CarPlace
    let map: Bool
    var overview = false
}

struct CarPlacePicker: View {
    let draft: CarPlaceDraft
    @ObservedObject var book: Logbook
    @ObservedObject var speed: Speed
    @ObservedObject var adapter: CarAdapter
    var choose: (CarPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("handsFree") private var lock = false
    @State private var center: CLLocationCoordinate2D?
    @State private var name = ""
    @State private var previous: CarPlace?
    @State private var error: String?

    private var locked: Bool { adapter.controlsLocked(lock, gps: speed.position) }

    private var target: CarPlace {
        guard draft.map, let center else { return draft.point }
        return CarDestination.place(center.latitude, center.longitude)
    }

    private func save(replacing old: CarPlace? = nil) {
        guard !locked, book.loaded, !book.unsaved else { return }
        error = nil
        switch book.savePlace(target, name: name, replacing: old) {
        case .confirm(let place): previous = place
        case .saved:
            if book.unsaved { error = "Der Ort ist nur im Arbeitsspeicher. Bitte das Fahrtenbuch erneut sichern." }
            else { dismiss() }
        case .reservedName: error = "Der Name ist für eine Schnellaktion reserviert. Bitte einen anderen Namen wählen."
        case .changed: error = "Die gespeicherten Orte haben sich geändert. Bitte die Auswahl erneut öffnen."
        case .missingName: error = "Bitte einen Namen eingeben."
        case .invalidPoint: error = "Die Position ist ungültig."
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if draft.map {
                    let distance = draft.overview ? 650_000.0 : 1_500.0
                    Map(initialPosition: .camera(MapCamera(centerCoordinate: draft.point.location, distance: distance)),
                        interactionModes: [.zoom, .pan])
                        .onMapCameraChange(frequency: .continuous) { center = $0.camera.centerCoordinate }
                        .overlay {
                            Image(systemName: "plus").font(.title.bold()).foregroundStyle(.white)
                                .shadow(color: .black, radius: 2)
                                .padding(6).background(.black.opacity(0.45), in: Circle())
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        .accessibilityLabel("Karte verschieben und mit zwei Fingern zoomen")
                        .frame(maxHeight: 350)
                }
                Form {
                    Section {
                        Text(target.title).monospacedDigit().textSelection(.enabled)
                        if draft.map {
                            Button("Ziel wählen") { choose(target); dismiss() }
                                .disabled(locked || center == nil).accessibilityIdentifier("nav-choose-center")
                        }
                    } footer: {
                        if draft.map { Text("Karte unter dem Fadenkreuz verschieben und mit zwei Fingern zoomen.") }
                    }
                    Section {
                        TextField("z. B. Werkstatt", text: $name)
                            .accessibilityIdentifier("nav-place-name")
                        Button("Ort speichern") { save() }
                            .accessibilityIdentifier("nav-save-place")
                            .disabled(locked || !book.loaded || book.unsaved || (draft.map && center == nil))
                        if locked { Text("Bedienung nur im Stand") }
                        if let error { Text(error).foregroundStyle(CarStyle.amber) }
                    } footer: {
                        Text("Der Ort wird im aktuellen Fahrzeugprofil gespeichert. Zuhause und Arbeit sind auch als Schnellaktionen verfügbar.")
                    }
                }
            }
            .navigationTitle(draft.map ? "Ziel im Fadenkreuz" : "Ort speichern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zurück") { dismiss() } } }
            .alert("Ort ersetzen?", isPresented: Binding(get: { previous != nil }, set: {
                if !$0 { previous = nil }
            }), presenting: previous) { place in
                Button("Ersetzen", role: .destructive) { save(replacing: place) }
                Button("Abbrechen", role: .cancel) {}
            } message: { place in Text(place.title) }
        }
    }
}
