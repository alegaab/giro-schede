import AppKit
import SwiftUI

@MainActor
final class SetupModel: ObservableObject {
    private static let statusItemVisibilityKey = "showsStatusItem"

    @Published var extensionEnabled = false
    @Published var accessibilityGranted = false
    @Published var shortcutReady = false
    @Published var extensionError: String?
    @Published var showsStatusItem = UserDefaults.standard.object(forKey: statusItemVisibilityKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsStatusItem, forKey: Self.statusItemVisibilityKey) }
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel
    let openSafari: () -> Void
    let requestAccess: () -> Void
    let setStatusItemVisibility: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Giro Schede").font(.title2.weight(.semibold))
                    Text("Passa tra le schede recenti di Safari con ⌃Tab.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                setupRow("Estensione Safari", icon: "safari", completed: model.extensionEnabled,
                         detail: model.extensionError ?? "Attivala in Safari e consenti i siti di cui vuoi vedere le anteprime.",
                         button: "Apri Safari…", action: openSafari)
                Divider().padding(.leading, 44)
                setupRow("Accessibilità", icon: "keyboard", completed: model.shortcutReady,
                         detail: model.accessibilityGranted && !model.shortcutReady
                            ? "Per attivare la scorciatoia, verifica anche Monitoraggio input."
                            : "Consenti a Giro Schede di gestire ⌃Tab quando Safari è in primo piano.",
                         button: model.accessibilityGranted ? "Monitoraggio input…" : "Consenti…", action: requestAccess)
            }
            .padding(.horizontal, 12)
            .background(.quaternary.opacity(0.48), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Mostra l’icona nella barra dei menu", isOn: Binding(
                    get: { model.showsStatusItem }, set: setStatusItemVisibility
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                if !model.showsStatusItem {
                    Text("Per ritrovare questa finestra, riapri Giro Schede da Applicazioni.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Esci da Giro Schede") { NSApp.terminate(nil) }
                        .buttonStyle(.link)
                }
            }

            Text("Tieni premuto Control per vedere le anteprime. Rilascialo per aprire la scheda evidenziata.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 26)
        .padding(.top, 37)
        .padding(.bottom, 25)
        .frame(width: 510)
        .fixedSize()
    }

    private func setupRow(_ title: String, icon: String, completed: Bool, detail: String,
                          button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: completed ? "checkmark.circle.fill" : icon)
                .font(.system(size: 17))
                .foregroundStyle(completed ? Color.green : Color.secondary)
                .frame(width: 22)
                .accessibilityLabel(completed ? "Configurato" : "Da configurare")
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if !completed { Button(button, action: action).controlSize(.small) }
        }
        .padding(.vertical, 12)
    }
}
