import SwiftUI

struct CarPictureAccess {
    let reader: CarPaperReader
    let vehicles: String

    func image(_ ref: CarPaperRef, archive: Bool) async throws -> CGImage {
        let foreign = try CarPaperIndex.otherIDs(directory: .applicationSupportDirectory,
                                                  profile: reader.profile, registered: vehicles)
        for attempt in 0...2 {
            do {
                let bytes = try await reader.picture(ref, archive: archive, foreign: foreign)
                try Task.checkCancellation()
                guard let image = CarReceiptPreview.decode(bytes) else { throw CarPaperError.image }
                return image
            } catch {
                guard attempt < 2, CarPriceStep.retry(error) else { throw error }
                try await Task.sleep(nanoseconds: 750_000_000)
            }
        }
        throw CarPaperError.image
    }
}

struct CarReceiptPicture: View {
    let access: CarPictureAccess
    let source: CarPaperRef
    let archive: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.carPaperLocked) private var locked
    @State private var image: CGImage?
    @State private var turn = 0
    @State private var zoom = 1.0
    @State private var request: UUID?
    @State private var message: String?

    init(access: CarPictureAccess, source: CarPaperRef, archive: Bool, immediately: Bool = false) {
        self.access = access
        self.source = source
        self.archive = archive
        _request = State(initialValue: immediately ? UUID() : nil)
    }

    private func clear() {
        request = nil
        message = nil
        image = nil
        zoom = 1
        turn = 0
    }

    var body: some View {
        Section {
            if let image {
                let sideways = turn % 2 == 1
                let ratio = CGFloat(sideways ? image.height : image.width) / CGFloat(sideways ? image.width : image.height)
                let rotations: [Image.Orientation] = [.up, .right, .down, .left]
                GeometryReader { frame in
                    ScrollView([.horizontal, .vertical]) {
                        Image(decorative: image, scale: 1, orientation: rotations[turn])
                            .resizable().aspectRatio(ratio, contentMode: .fit)
                            .frame(width: frame.size.width * CGFloat(zoom))
                            .onTapGesture { zoom = zoom == 1 ? 2 : 1 }
                            .onLongPressGesture { turn = (turn + 1) % 4 }
                    }
                }
                .frame(height: 285)
                HStack {
                    Button { turn = (turn + 1) % 4 } label: { Label("Drehen", systemImage: "rotate.right") }
                    Slider(value: $zoom, in: 1...4).accessibilityLabel("Vergrößerung")
                    Button { clear() } label: { Image(systemName: "eye.slash") }
                        .accessibilityLabel("Vorschau schließen")
                }.buttonStyle(.borderless)
            } else if request != nil {
                HStack {
                    ProgressView("Erste Seite wird geladen …")
                    Spacer()
                    Button("Abbrechen") { clear() }
                }
            } else {
                if let message { Text(message).foregroundStyle(CarStyle.amber) }
                Button(message == nil ? "Bonfoto öffnen" : "Erneut laden") {
                    message = nil
                    request = UUID()
                }.disabled(locked || phase != .active)
            }
        } footer: {
            if image != nil { Text("Tippen zum Vergrößern. Gedrückt halten zum Drehen. Nur die erste Seite ist sichtbar.") }
        }
        .task(id: request) {
            guard let id = request else { return }
            defer { if request == id { request = nil } }
            guard !locked, phase == .active else { return }
            do {
                let result = try await access.image(source, archive: archive)
                guard !Task.isCancelled, request == id, !locked, phase == .active else { return }
                image = result
            } catch {
                guard !Task.isCancelled, request == id else { return }
                message = (error as? CarPaperError)?.rawValue ?? "Die Vorschau konnte nicht geladen werden."
            }
        }
        .onChange(of: phase) { _, value in if value != .active { clear() } }
        .onChange(of: locked) { _, value in if value { clear() } }
        .onDisappear { clear() }
    }
}
