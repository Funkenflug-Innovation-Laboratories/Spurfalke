import Foundation

/// A pending inbox is valid only for the current connection and vehicle tag.
struct CarPaperInbox {
    let fuel: [CarPaperDocument]
    let maintenance: [CarPaperDocument]?

    func open(_ service: Bool, server: String, booked: Set<CarPaperRef>) -> [CarPaperDocument] {
        let items = service ? (maintenance ?? []) : fuel
        return items.filter { !booked.contains(CarPaperRef(server: server, document: $0.id)) }
    }
}

extension CarPaperReader {
    func inbox(filter: String, maintenance: Bool, booked: Set<CarPaperRef>) async throws -> CarPaperInbox {
        let fuel = try await receipts(filter: filter, booked: booked)
        guard maintenance else { return CarPaperInbox(fuel: fuel, maintenance: nil) }
        try Task.checkCancellation()
        let service = try await receipts(filter: "tag:Wartung", booked: booked)
        try Task.checkCancellation()
        return CarPaperInbox(fuel: fuel, maintenance: service)
    }
}

/// Transient input. Neither the title nor the original document is copied to disk.
struct CarServiceDraft: Identifiable {
    let source: CarPaperRef
    let profile: String
    let tag: Int
    let tags: [Int]
    let title: String
    var day: Date?
    var euros = ""
    var note = ""
    var id: CarPaperRef { source }

    func expense(now: Date, calendar: Calendar) -> CarExpense? {
        let value = euros.trimmingCharacters(in: .whitespacesAndNewlines)
        // No implicit rounding of a fraction of a cent on an imported invoice.
        guard source.document > 0, !source.server.isEmpty, let day,
              day.timeIntervalSince1970 > 0, calendar.startOfDay(for: day) <= now,
              value.range(of: #"^[0-9]{1,8}(?:[.,][0-9]{1,2}0*)?$"#, options: .regularExpression) != nil,
              var expense = CarExpense(kind: "Wartung", day: calendar.startOfDay(for: day), euros: value, note: note)
        else { return nil }
        expense.source = source
        return expense
    }
}

extension Journal {
    @discardableResult
    mutating func recordService(_ draft: CarServiceDraft, profile: String, assignments: CarPaperTags,
                                foreign: Set<CarPaperRef>, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard draft.profile == profile, draft.tag > 0,
              assignments.selected(server: draft.source.server, profile: profile) == draft.tag,
              assignments.accepts(draft.tags, server: draft.source.server, profile: profile),
              !foreign.contains(draft.source), !paperIDs.contains(draft.source),
              let row = draft.expense(now: now, calendar: calendar) else { return false }
        if expenses == nil { expenses = [] }
        expenses?.insert(row, at: 0)
        return true
    }
}
