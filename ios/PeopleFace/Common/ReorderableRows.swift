import SwiftUI

/// Rows of a list that can be dragged into another order. With VoiceOver, actions move them up and down.
struct ReorderableRows<Item: Identifiable, Row: View>: View where Item.ID: Sendable {
    let items: [Item]
    /// Saves the new order, and returns whether that worked. `items` must then change to it.
    let save: @MainActor ([Item.ID]) async -> Bool
    @ViewBuilder let row: (Item) -> Row

    /// The order on screen, from the end of a drag until the database has it.
    @State private var order: [Item.ID]?

    var body: some View {
        let shown = self.shown
        let onMove: ((IndexSet, Int) -> Void)? = shown.count > 1 ? { move($0, to: $1) } : nil
        ForEach(shown) { item in
            let position = shown.firstIndex { $0.id == item.id } ?? 0
            row(item)
                .accessibilityActions {
                    if position > 0 {
                        Button("Move up") { move([position], to: position - 1) }
                    }
                    if position < shown.count - 1 {
                        Button("Move down") { move([position], to: position + 2) }
                    }
                }
        }
        .onMove(perform: onMove)
        .onChange(of: items.map(\.id)) { order = nil }
    }

    private var shown: [Item] {
        guard let order else { return items }
        let byId = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return order.compactMap { byId[$0] } + items.filter { !order.contains($0.id) }
    }

    private func move(_ rows: IndexSet, to target: Int) {
        let old = shown.map(\.id)
        var new = old
        new.move(fromOffsets: rows, toOffset: target)
        if new == old { return }
        order = new
        Task {
            if await !save(new) { order = nil }
        }
    }
}
