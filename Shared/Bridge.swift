import CryptoKit
import Foundation
import Network

enum Bridge {
    static let extensionID = "it.giroschede.mac.extension"
    static let open = "open-switcher"
    static let observe = "observe-active-tab"
    static let host = NWEndpoint.Host.ipv4(.loopback)

    static func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        return parameters
    }

    enum Participant: String {
        case app, safari
    }

    static func proof(_ participant: Participant, ticket: UUID) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(participant.rawValue.utf8), using: key(ticket)))
    }

    static func authenticates(_ proof: Data, _ participant: Participant, ticket: UUID) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data(participant.rawValue.utf8), using: key(ticket))
    }

    private static func key(_ ticket: UUID) -> SymmetricKey {
        var bytes = ticket.uuid
        return withUnsafeBytes(of: &bytes) { SymmetricKey(data: Data($0)) }
    }
}

struct TabInfo: Codable, Identifiable {
    let id: UUID
    let position: Int
    var title: String?
    var host: String?

    var name: String { title ?? host ?? "Scheda \(position)" }
}

enum BrowserMessage: Codable {
    case identify(Data)
    case tabs([TabInfo])
    case details(TabInfo)
    case preview(UUID, Data?)
    case done
}

enum SwitcherMessage: Codable {
    case welcome(Data)
    case previews([UUID])
    case activate(UUID)
}

@MainActor
final class FramedConnection<Incoming: Decodable, Outgoing: Encodable> {
    private let connection: NWConnection
    private let maxBytes = 2 * 1024 * 1024
    private var closed = false
    var onMessage: ((Incoming) -> Void)?
    var onClose: (() -> Void)?

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .failed, .cancelled: self?.close()
                default: break
                }
            }
        }
        connection.start(queue: .main)
        readHeader()
    }

    func send(_ message: Outgoing) {
        guard !closed, let payload = try? JSONEncoder().encode(message),
              payload.count <= maxBytes else { return }
        var length = UInt32(payload.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        frame.append(payload)
        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            if error != nil { Task { @MainActor in self?.close() } }
        })
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        let callback = onClose
        onClose = nil
        onMessage = nil
        callback?()
    }

    private func readHeader() {
        read(count: 4) { [weak self] header in
            guard let self else { return }
            let length = header.reduce(0) { ($0 << 8) | Int($1) }
            guard (1...self.maxBytes).contains(length) else {
                self.close()
                return
            }
            self.read(count: length) { [weak self] payload in
                guard let self else { return }
                guard let message = try? JSONDecoder().decode(Incoming.self, from: payload) else {
                    self.close()
                    return
                }
                self.onMessage?(message)
                if !self.closed { self.readHeader() }
            }
        }
    }

    private func read(count: Int, then handle: @escaping (Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                guard error == nil, let data, data.count == count else {
                    self.close()
                    return
                }
                handle(data)
            }
        }
    }
}
