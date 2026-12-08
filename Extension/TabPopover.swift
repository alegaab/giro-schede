import SafariServices
import SwiftUI

@MainActor
final class TabPopover: SFSafariExtensionViewController {
    private let tabs: SafariTabs
    private let model = PopoverModel()
    private var task: Task<Void, Never>?

    init(tabs: SafariTabs) {
        self.tabs = tabs
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSHostingView(rootView: PopoverContent(model: model) { [weak self] id in self?.select(id) })
        preferredContentSize = NSSize(width: 336, height: 310)
    }

    func load(_ window: SFSafariWindow) {
        stopLoading()
        model.entries = []
        model.loading = true
        task = Task {
            let snapshot = await tabs.snapshot(in: window)
            guard !Task.isCancelled else { return }
            model.snapshot = snapshot
            model.entries = snapshot?.entries.map(\.info) ?? []
            model.loading = false
            for entry in snapshot?.entries ?? [] {
                guard !Task.isCancelled else { break }
                let info = await tabs.info(for: entry)
                guard !Task.isCancelled else { break }
                if let index = model.entries.firstIndex(where: { $0.id == info.id }) {
                    model.entries[index] = info
                }
            }
        }
    }

    func stopLoading() {
        task?.cancel()
        task = nil
        model.snapshot = nil
        model.entries = []
    }

    private func select(_ id: UUID) {
        guard let snapshot = model.snapshot else { return }
        dismissPopover()
        Task { await tabs.activate(id, in: snapshot) }
    }
}

@MainActor
private final class PopoverModel: ObservableObject {
    @Published var entries: [TabInfo] = []
    @Published var loading = false
    var snapshot: SafariTabs.Snapshot?
}

private struct PopoverContent: View {
    @ObservedObject var model: PopoverModel
    let select: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Giro Schede", systemImage: "square.on.square")
                .font(.headline)
            if model.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Caricamento delle schede")
            } else if model.entries.isEmpty {
                Text("Nessuna scheda disponibile").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(model.entries) { tab in
                            Button { select(tab.id) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: tab.host == nil ? "macwindow" : "globe")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tab.name).lineLimit(1)
                                        if let host = tab.host {
                                            Text(host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if tab.id == model.entries.first?.id {
                                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                            .accessibilityLabel("Scheda attiva")
                                    }
                                }
                                .padding(7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Text("Tieni premuto ⌃ e premi Tab per vedere le anteprime.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 336, height: 310)
    }
}
