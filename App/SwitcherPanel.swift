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
        let width = min(500, visible.width - 24)
        let height = min(350, visible.height - 32)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let panelShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    private let previewShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        VStack(spacing: 9) {
            header
            if let selected = model.selected {
                canvas(selected)
                strip
            } else {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Caricamento delle schede")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.055), in: previewShape)
            }
        }
        .padding(12)
        .frame(width: width, height: height)
        .background(.regularMaterial, in: panelShape)
        .overlay {
            panelShape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.selected?.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Giro Schede")
        .accessibilityHint("Rilascia Control per aprire la scheda. Premi Esc per annullare.")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.on.square")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(model.selected?.name ?? "Giro Schede")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            if let host = model.selected?.host {
                Text(host)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if model.selected != nil {
                let position = model.cycle.index(count: model.tabs.count) + 1
                Text("\(position) / \(model.tabs.count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .accessibilityLabel("Scheda \(position) di \(model.tabs.count)")
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 2)
    }

    private func canvas(_ tab: TabInfo) -> some View {
        GeometryReader { geometry in
            ZStack {
                Color.primary.opacity(0.065)
                if let image = model.images[tab.id] {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityLabel("Anteprima di \(tab.name)")
                } else if model.resolvedPreviews.contains(tab.id) {
                    Label("Anteprima non disponibile", systemImage: tab.host == nil ? "macwindow" : "globe")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Caricamento dell’anteprima")
                }
            }
        }
        .clipShape(previewShape)
        .overlay {
            previewShape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var strip: some View {
        HStack(spacing: 6) {
            ForEach(model.visibleTabs) { tab in
                let selected = tab.id == model.selected?.id
                Button { choose(tab.id) } label: {
                    TabTile(tab: tab, image: model.images[tab.id], selected: selected)
                }
                .buttonStyle(.plain)
                .help(tab.name)
                .accessibilityLabel(tab.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 62)
    }
}

private struct TabTile: View {
    let tab: TabInfo
    let image: NSImage?
    let selected: Bool
    @State private var hovering = false

    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            GeometryReader { geometry in
                ZStack {
                    Color.primary.opacity(0.065)
                    if let image {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else {
                        Image(systemName: tab.host == nil ? "macwindow" : "globe")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Text(tab.name)
                .font(.system(size: 9, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
        }
        .padding(4)
        .frame(maxWidth: 91, maxHeight: .infinity)
        .background(selected ? Color.accentColor.opacity(0.12) :
                    Color.primary.opacity(hovering ? 0.10 : 0.035), in: shape)
        .overlay {
            shape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.09),
                               lineWidth: selected ? 1.5 : 1)
                .allowsHitTesting(false)
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
    }
}
