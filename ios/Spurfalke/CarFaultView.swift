import SwiftUI

struct CarFaultButton: View {
    let title: String
    @EnvironmentObject private var adapter: CarAdapter
    @EnvironmentObject private var speed: Speed
    @AppStorage("handsFree") private var lock = false
    @State private var visible = false

    private var locked: Bool {
        lock && (adapter.history.snapshot(at: Date(), live: true)[0x0D] ?? speed.value ?? 0) >= 3
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Button(title) {
                guard !locked else { return }
                adapter.readFaults()
                visible = true
            }
            .disabled(locked)
            .onChange(of: locked) { _, moving in
                if moving { visible = false }
            }
        }
        .sheet(isPresented: $visible, onDismiss: { adapter.closeFaults() }) {
            CarFaultView(adapter: adapter)
        }
    }
}

private struct CarFaultView: View {
    @ObservedObject var adapter: CarAdapter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch adapter.faultScan {
                    case .closed, .unavailable:
                        Label("Keine aktuellen OBD-Daten", systemImage: "antenna.radiowaves.left.and.right.slash")
                            .foregroundStyle(.orange).font(.headline)
                        Text("Verbinde in „Adapter und Live-Sensoren“ einen BLE-Adapter. Sobald Messwerte eintreffen, öffne den Fahrzeugstatus erneut.")
                    case .queued, .reading:
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("OBD verbunden · Abfrage läuft").font(.headline)
                        }
                    case .timeout:
                        Label("Keine Antwort", systemImage: "clock.badge.exclamationmark")
                            .foregroundStyle(.orange).font(.headline)
                        Text("Prüfe die Verbindung zum Adapter und öffne den Fahrzeugstatus erneut.")
                    case .ambiguous:
                        motor
                        Label("Keine eindeutige Antwort", systemImage: "questionmark.circle")
                            .foregroundStyle(.orange)
                    case let .result(codes):
                        motor
                        if codes.isEmpty {
                            Label("Keine gespeicherten Codes gemeldet", systemImage: "checkmark.circle")
                                .foregroundStyle(.green)
                        }
                        ForEach(codes, id: \.self) { code in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(code).font(.system(.headline, design: .monospaced)).foregroundStyle(.red)
                                Text(CarFaults.meaning(code))
                            }
                            .accessibilityElement(children: .combine)
                            .textSelection(.enabled)
                        }
                    }
                } footer: {
                    Text("Gespeicherte abgasrelevante Fehlercodes · Nur lesen. Dieser Auszug ersetzt keine Fahrzeugdiagnose.")
                }
            }
            .navigationTitle("Fahrzeugstatus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var motor: some View {
        Label("OBD · Motorsteuerung", systemImage: "engine.combustion").font(.headline)
    }
}
