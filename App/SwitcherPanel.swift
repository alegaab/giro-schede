import AppKit
import SwiftUI

@MainActor
final class SwitcherPanel {
    private let panel: NSPanel

    var containsPointer: Bool { panel.isVisible && panel.frame.contains(NSEvent.mouseLocation) }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.title = "Giro Schede"
    }

    func show(_ model: SwitcherModel, choose: @escaping (UUID) -> Void) {
        guard let screen = safariScreen() ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width = min(730, visible.width - 36)
        let height = min(542, visible.height - 44)
        let root = SwitcherView(model: model, width: width, height: height, choose: choose)
        panel.contentView = PanelHostingView(rootView: root)
        panel.setFrame(NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                              width: width, height: height).integral, display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func safariScreen() -> NSScreen? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        let frame = windows.lazy.compactMap { window -> CGRect? in
            guard window[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width >= 200, rect.height >= 160
            else { return nil }
            return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }.first
        guard let frame else { return nil }
        return NSScreen.screens.max { lhs, rhs in overlap(lhs.frame, frame) < overlap(rhs.frame, frame) }
    }

    private func overlap(_ frame: CGRect, _ other: CGRect) -> CGFloat {
        let intersection = frame.intersection(other)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}

private final class PanelHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    let width: CGFloat
    let height: CGFloat
    let choose: (UUID) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var outline: Color { Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.12) }
    private var panelShape: RoundedRectangle { RoundedRectangle(cornerRadius: 28, style: .continuous) }

    var body: some View {
        VStack(spacing: 14) {
            header
            if let selected = model.selected {
                canvas(selected)
                strip
            } else {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Caricamento delle schede")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
            }
            footer
        }
        .padding(19)
        .frame(width: width, height: height)
        .background(.regularMaterial, in: panelShape)
        .overlay { panelShape.strokeBorder(outline, lineWidth: 1).allowsHitTesting(false) }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.selected?.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Giro Schede")
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.on.square")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 38, height: 38)
                .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.selected?.name ?? "Giro Schede")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if let host = model.selected?.host {
                    Text(host).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 10)
            if let selected = model.selected {
                if selected.id == model.tabs.first?.id {
                    Text("Scheda attiva").font(.caption).foregroundStyle(.secondary)
                }
                Text("\(model.cycle.index(count: model.tabs.count) + 1) / \(model.tabs.count)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .accessibilityLabel("Scheda \(model.cycle.index(count: model.tabs.count) + 1) di \(model.tabs.count)")
            }
        }
        .frame(height: 40)
    }

    private func canvas(_ tab: TabInfo) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return GeometryReader { geometry in
            ZStack {
                Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.055)
                if let image = model.images[tab.id] {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityLabel("Anteprima di \(tab.name)")
                } else if model.resolvedPreviews.contains(tab.id) {
                    VStack(spacing: 9) {
                        Image(systemName: tab.host == nil ? "macwindow" : "globe")
                            .font(.system(size: 35, weight: .light))
                        Text("Anteprima non disponibile").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Caricamento dell’anteprima")
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(outline, lineWidth: 1).allowsHitTesting(false) }
    }

    private var strip: some View {
        HStack(spacing: 8) {
            ForEach(model.visibleTabs) { tab in
                let selected = tab.id == model.selected?.id
                Button { choose(tab.id) } label: {
                    TabTile(tab: tab, image: model.images[tab.id], selected: selected)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .frame(height: 94)
    }

    private var footer: some View {
        HStack(spacing: 15) {
            shortcut("⌃ Tab", "Scorri")
            shortcut("⌃ ⇧ Tab", "Indietro")
            Spacer(minLength: 0)
            shortcut("⌃", "Rilascia per aprire")
            shortcut("esc", "Annulla")
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
        .frame(height: 22)
    }

    private func shortcut(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            Text(label).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TabTile: View {
    let tab: TabInfo
    let image: NSImage?
    let selected: Bool
    @State private var hovering = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 11, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geometry in
                ZStack {
                    Color.primary.opacity(0.07)
                    if let image {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else {
                        Image(systemName: tab.host == nil ? "macwindow" : "globe")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Text(tab.name)
                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
        }
        .padding(5)
        .frame(maxWidth: 142, maxHeight: .infinity)
        .background(background, in: shape)
        .overlay {
            shape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.10),
                               lineWidth: selected ? 2 : 1)
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if selected { return Color.accentColor.opacity(0.13) }
        return Color.primary.opacity(hovering ? 0.11 : 0.035)
    }
}
