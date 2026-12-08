import AppKit
import Network
import SafariServices

@MainActor
final class SwitcherSession {
    private typealias Peer = FramedConnection<BrowserMessage, SwitcherMessage>
    private let ticket = UUID()
    private let model: SwitcherModel
    private let overlay: SwitcherPanel
    private let onFinish: (SwitcherSession) -> Void
    private var listener: NWListener?
    private var candidates: [UUID: Peer] = [:]
    private var peer: Peer?
    private var showTask: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var loaded = false
    private var finished = false
    private var showing = false
    private(set) var committed: Bool

    init(steps: Int, committed: Bool, overlay: SwitcherPanel, onFinish: @escaping (SwitcherSession) -> Void) {
        model = SwitcherModel(steps: steps)
        self.committed = committed
        self.overlay = overlay
        self.onFinish = onFinish
    }

    func start() {
        do {
            let parameters = Bridge.parameters()
            parameters.requiredLocalEndpoint = .hostPort(host: Bridge.host, port: .any)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, !self.finished else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, !self.finished else { return }
                    switch state {
                    case .ready: self.inviteExtension()
                    case .failed: self.finish()
                    default: break
                    }
                }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            finish()
            return
        }

        if !committed {
            showTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(130))
                guard !Task.isCancelled else { return }
                self?.show()
            }
        }
        armTimeout()
    }

    func move(_ step: Int) {
        guard !committed else { return }
        model.step(step)
        requestPreviews()
    }

    func commit() {
        guard !committed else { return }
        committed = true
        hide()
        if loaded { activateSelection() }
    }

    func finish() {
        guard !finished else { return }
        finished = true
        hide()
        timeout?.cancel()
        listener?.cancel()
        listener = nil
        peer?.close()
        peer = nil
        let unverified = Array(candidates.values)
        candidates.removeAll()
        unverified.forEach { $0.close() }
        onFinish(self)
    }

    private func inviteExtension() {
        guard let port = listener?.port, port.rawValue > 0 else { finish(); return }
        SFSafariApplication.dispatchMessage(
            withName: Bridge.open,
            toExtensionWithIdentifier: Bridge.extensionID,
            userInfo: ["ticket": ticket.uuidString, "port": Int(port.rawValue)]
        ) { [weak self] error in
            if error != nil { Task { @MainActor in self?.finish() } }
        }
    }

    private func accept(_ connection: NWConnection) {
        guard peer == nil, candidates.count < 6 else { connection.cancel(); return }
        let id = UUID()
        let candidate = Peer(connection)
        candidates[id] = candidate
        candidate.onClose = { [weak self] in self?.candidates[id] = nil }
        candidate.onMessage = { [weak self, weak candidate] message in
            guard let self, let candidate else { return }
            guard self.peer == nil, case .identify(let proof) = message,
                  Bridge.authenticates(proof, .safari, ticket: self.ticket) else {
                candidate.close()
                return
            }
            self.peer = candidate
            self.candidates[id] = nil
            let unverified = Array(self.candidates.values)
            self.candidates.removeAll()
            unverified.forEach { $0.close() }
            self.listener?.cancel()
            self.listener = nil
            candidate.onMessage = { [weak self] in self?.receive($0) }
            candidate.onClose = { [weak self] in self?.finish() }
            candidate.send(.welcome(Bridge.proof(.app, ticket: self.ticket)))
        }
        candidate.start()
    }

    private func receive(_ message: BrowserMessage) {
        switch message {
        case .tabs(let tabs):
            guard !loaded else { return }
            loaded = true
            timeout?.cancel()
            guard tabs.count > 1 else { finish(); return }
            model.setTabs(tabs)
            if committed {
                activateSelection()
            } else {
                requestPreviews()
            }
        case .details(let info):
            model.update(info)
        case .preview(let id, let data):
            model.updatePreview(for: id, data: data)
        case .done:
            finish()
        case .identify:
            finish()
        }
    }

    private func show() {
        guard !finished, !committed else { return }
        showing = true
        overlay.show(model) { [weak self] id in
            self?.model.select(id)
            self?.commit()
        }
        requestPreviews()
    }

    private func hide() {
        showTask?.cancel()
        if showing { overlay.hide(); showing = false }
    }

    private func requestPreviews() {
        guard showing, !committed, let selected = model.selected else { return }
        let ids = [selected.id] + model.visibleTabs.map(\.id).filter { $0 != selected.id }
        peer?.send(.previews(ids.filter { !model.resolvedPreviews.contains($0) }))
    }

    private func activateSelection() {
        guard let selected = model.selected, selected.id != model.tabs.first?.id else { finish(); return }
        peer?.send(.activate(selected.id))
        armTimeout()
    }

    private func armTimeout() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.finish() }
        }
    }
}
