import AppKit
import SwiftUI

struct TabCycle {
    var steps = 0

    func index(count: Int) -> Int {
        guard count > 0 else { return 0 }
        let remainder = steps % count
        return remainder >= 0 ? remainder : remainder + count
    }

    func visible(count: Int, limit: Int) -> Range<Int> {
        let start = max(0, min(index(count: count) - limit / 2, count - limit))
        return start..<min(start + limit, count)
    }
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published private(set) var tabs: [TabInfo] = []
    @Published private(set) var cycle = TabCycle()
    @Published private(set) var images: [UUID: NSImage] = [:]
    @Published private(set) var resolvedPreviews: Set<UUID> = []

    var selected: TabInfo? { tabs.isEmpty ? nil : tabs[cycle.index(count: tabs.count)] }
    var visibleTabs: ArraySlice<TabInfo> { tabs[cycle.visible(count: tabs.count, limit: 5)] }

    init(steps: Int) { cycle.steps = steps }

    func setTabs(_ tabs: [TabInfo]) { self.tabs = tabs }
    func step(_ delta: Int) { cycle.steps += delta }

    func select(_ id: UUID) {
        if let index = tabs.firstIndex(where: { $0.id == id }) { cycle.steps = index }
    }

    func update(_ info: TabInfo) {
        if let index = tabs.firstIndex(where: { $0.id == info.id }) { tabs[index] = info }
    }

    func updatePreview(for id: UUID, data: Data?) {
        if let data, let image = NSImage(data: data) { images[id] = image }
        resolvedPreviews.insert(id)
    }
}
