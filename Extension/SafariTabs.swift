import AppKit
import SafariServices

@MainActor
final class SafariTabs {
    struct Entry {
        let tab: SFSafariTab
        let info: TabInfo
    }

    struct Snapshot {
        let window: SFSafariWindow
        let entries: [Entry]
    }

    private struct CachedPreview {
        let url: URL
        let image: Data
        let date: Date
    }

    private struct TabDetails {
        let info: TabInfo
        let page: SFSafariPage?
        let url: URL?
    }

    private var ids: [SFSafariTab: UUID] = [:]
    private var history: [UUID: UInt64] = [:]
    private var clock: UInt64 = 0
    private var previews: [UUID: CachedPreview] = [:]
    private var observing = false
    private var lastObservation = Date.distantPast

    func observe(_ window: SFSafariWindow? = nil) async {
        guard !observing, Date().timeIntervalSince(lastObservation) >= 0.3 else { return }
        observing = true
        lastObservation = .now
        defer { observing = false }
        let target: SFSafariWindow?
        if let window { target = window } else { target = await SFSafariApplication.activeWindow() }
        guard let target, let active = await target.activeTab() else { return }
        let id = recordUse(active)
        _ = await preview(for: Entry(tab: active, info: TabInfo(id: id, position: 1)), refresh: true)
    }

    func snapshot(in window: SFSafariWindow? = nil) async -> Snapshot? {
        let target: SFSafariWindow?
        if let window { target = window } else { target = await SFSafariApplication.activeWindow() }
        guard let target, let active = await target.activeTab() else { return nil }

        let tabs = await target.allTabs()
        let activeID = recordUse(active)
        let entries = tabs.enumerated().map { index, tab in
            Entry(tab: tab, info: TabInfo(id: identifier(for: tab), position: index + 1))
        }
        let ordered = entries.sorted { lhs, rhs in
            (history[lhs.info.id, default: 0], -lhs.info.position) >
                (history[rhs.info.id, default: 0], -rhs.info.position)
        }
        guard ordered.first?.info.id == activeID else { return nil }
        return Snapshot(window: target, entries: ordered)
    }

    func info(for entry: Entry) async -> TabInfo {
        await details(for: entry).info
    }

    func preview(for entry: Entry, refresh: Bool = false) async -> Data? {
        let details = await details(for: entry)
        guard !Task.isCancelled, let page = details.page, let url = details.url else { return nil }

        let cached = previews[entry.info.id].flatMap { $0.url == url ? $0 : nil }
        if let cached, !refresh || Date().timeIntervalSince(cached.date) < 15 { return cached.image }
        let image = await page.screenshotOfVisibleArea()
        guard !Task.isCancelled, let current = await entry.tab.activePage(), current == page,
              let properties = await current.properties(),
              !properties.usesPrivateBrowsing, properties.url == url else { return nil }
        guard let image, let data = Self.thumbnail(image) else { return cached?.image }

        previews[entry.info.id] = CachedPreview(url: url, image: data, date: .now)
        if previews.count > 32,
           let oldest = previews.min(by: { $0.value.date < $1.value.date })?.key {
            previews.removeValue(forKey: oldest)
        }
        return data
    }

    @discardableResult
    func activate(_ id: UUID, in snapshot: Snapshot) async -> Bool {
        guard let entry = snapshot.entries.first(where: { $0.info.id == id }),
              let window = await SFSafariApplication.activeWindow(), window == snapshot.window,
              await window.allTabs().contains(entry.tab), !Task.isCancelled else { return false }
        await entry.tab.activate()
        recordUse(entry.tab)
        return true
    }

    private func identifier(for tab: SFSafariTab) -> UUID {
        if let id = ids[tab] { return id }
        let id = UUID()
        ids[tab] = id
        return id
    }

    @discardableResult
    private func recordUse(_ tab: SFSafariTab) -> UUID {
        let id = identifier(for: tab)
        clock += 1
        history[id] = clock
        if ids.count > 1024 {
            let recent = Set(history.sorted { $0.value > $1.value }.prefix(512).map(\.key))
            ids = ids.filter { recent.contains($0.value) }
            history = history.filter { recent.contains($0.key) }
        }
        return id
    }

    private func details(for entry: Entry) async -> TabDetails {
        var info = entry.info
        guard let page = await entry.tab.activePage(), let properties = await page.properties() else {
            return TabDetails(info: info, page: nil, url: nil)
        }
        guard !properties.usesPrivateBrowsing else {
            return TabDetails(info: info, page: nil, url: nil)
        }
        info.title = properties.title?.isEmpty == false ? properties.title : nil
        info.host = properties.url?.host
        guard let url = properties.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return TabDetails(info: info, page: nil, url: nil)
        }
        return TabDetails(info: info, page: page, url: url)
    }

    private static func thumbnail(_ image: NSImage) -> Data? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              source.width > 0, source.height > 0 else { return nil }
        let scale = min(1, 960 / Double(max(source.width, source.height)))
        let width = max(1, Int((Double(source.width) * scale).rounded()))
        let height = max(1, Int((Double(source.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(rect)
        context.draw(source, in: rect)
        guard let resized = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: resized).representation(using: .jpeg, properties: [.compressionFactor: 0.74])
    }
}
