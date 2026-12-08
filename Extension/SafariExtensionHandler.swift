import AppKit
import Network
import SafariServices
import SwiftUI

final class SafariExtensionHandler: SFSafariExtensionHandler {
    @MainActor private static let tabs = SafariTabs()
    @MainActor private static let popover = TabPopover(tabs: tabs)
    @MainActor private static var sessions: [UUID: BrowserSession] = [:]

    override func messageReceivedFromContainingApp(withName messageName: String, userInfo: [String: Any]? = nil) {
        if messageName == Bridge.observe {
            Task { @MainActor in await Self.tabs.observe() }
            return
        }
        guard messageName == Bridge.open, let ticket = userInfo?["ticket"] as? String,
              let id = UUID(uuidString: ticket), let port = userInfo?["port"] as? Int,
              let rawPort = UInt16(exactly: port), rawPort > 0,
              let endpointPort = NWEndpoint.Port(rawValue: rawPort) else { return }
        Task { @MainActor in
            let session = BrowserSession(id: id, port: endpointPort, tabs: Self.tabs)
            Self.sessions[id]?.close()
            Self.sessions[id] = session
            session.start { Self.sessions[id] = nil }
        }
    }

    override func validateToolbarItem(in window: SFSafariWindow, validationHandler: @escaping (Bool, String) -> Void) {
        validationHandler(true, "")
        Task { @MainActor in
            // Defer capture until the newly visible page has had a chance to render.
            try? await Task.sleep(for: .milliseconds(300))
            guard let front = await SFSafariApplication.activeWindow(), front == window else { return }
            await Self.tabs.observe(window)
        }
    }

    override func popoverWillShow(in window: SFSafariWindow) {
        MainActor.assumeIsolated { Self.popover.load(window) }
    }

    override func popoverDidClose(in window: SFSafariWindow) {
        MainActor.assumeIsolated { Self.popover.stopLoading() }
    }

    override func popoverViewController() -> SFSafariExtensionViewController {
        MainActor.assumeIsolated { Self.popover }
    }
}

@MainActor
private final class BrowserSession {
    private let id: UUID
    private let tabs: SafariTabs
    private let peer: FramedConnection<SwitcherMessage, BrowserMessage>
    private var snapshot: SafariTabs.Snapshot?
    private var authenticated = false
    private var listing: Task<Void, Never>?
    private var previewTasks: [UUID: Task<Void, Never>] = [:]
    private var activation: Task<Void, Never>?

    init(id: UUID, port: NWEndpoint.Port, tabs: SafariTabs) {
        self.id = id
        self.tabs = tabs
        peer = FramedConnection(NWConnection(host: Bridge.host, port: port, using: Bridge.parameters()))
    }

    func start(onClose: @escaping () -> Void) {
        peer.onClose = { [weak self] in
            self?.listing?.cancel()
            self?.previewTasks.values.forEach { $0.cancel() }
            self?.activation?.cancel()
            onClose()
        }
        peer.onMessage = { [weak self] in self?.receive($0) }
        peer.start()
        peer.send(.identify(Bridge.proof(.safari, ticket: id)))
    }

    func close() { peer.close() }

    private func listTabs() {
        listing = Task {
            let snapshot = await tabs.snapshot()
            guard !Task.isCancelled else { return }
            self.snapshot = snapshot
            let entries = snapshot?.entries ?? []
            peer.send(.tabs(entries.map(\.info)))
            for start in stride(from: 0, to: entries.count, by: 6) {
                guard !Task.isCancelled else { return }
                await withTaskGroup(of: TabInfo.self) { group in
                    for entry in entries[start..<min(start + 6, entries.count)] {
                        group.addTask { await self.tabs.info(for: entry) }
                    }
                    for await info in group where !Task.isCancelled { peer.send(.details(info)) }
                }
            }
        }
    }

    private func receive(_ message: SwitcherMessage) {
        if case .welcome(let proof) = message {
            guard !authenticated, Bridge.authenticates(proof, .app, ticket: id) else {
                close()
                return
            }
            authenticated = true
            listTabs()
            return
        }
        guard let snapshot, activation == nil else { return }
        switch message {
        case .welcome:
            break
        case .activate(let id):
            listing?.cancel()
            previewTasks.values.forEach { $0.cancel() }
            activation = Task {
                await tabs.activate(id, in: snapshot)
                if !Task.isCancelled { peer.send(.done) }
            }
        case .previews(let ids):
            let allowed = Set(ids.prefix(5))
            for (id, task) in previewTasks where !allowed.contains(id) {
                task.cancel()
                previewTasks[id] = nil
            }
            for id in ids.prefix(5) where previewTasks[id] == nil {
                guard let entry = snapshot.entries.first(where: { $0.info.id == id }) else { continue }
                previewTasks[id] = Task {
                    let data = await tabs.preview(for: entry)
                    guard !Task.isCancelled else { return }
                    peer.send(.preview(id, data))
                    previewTasks[id] = nil
                }
            }
        }
    }
}
