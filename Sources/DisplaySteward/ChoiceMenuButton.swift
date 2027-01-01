import AppKit
import SwiftUI

// MARK: - Capsule popup menu button

/// A compact capsule button that opens a first-level `NSMenu` with selectable
/// items (used for resolution and refresh-rate choices).
struct ChoiceMenuButton: View {
    struct Item {
        let title: String
        let isSelected: Bool
        let action: () -> Void
    }

    let title: String
    var systemImage: String? = nil
    var isEnabled = true
    let items: () -> [Item]

    @State private var hovering = false
    @State private var anchorBox = ViewAnchorBox()
    @State private var handler = ChoiceMenuHandler()

    var body: some View {
        Button {
            showMenu()
        } label: {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .opacity(0.55)
            }
            .foregroundStyle(Color.primary.opacity(isEnabled ? (hovering ? 0.95 : 0.8) : 0.4))
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(hovering && isEnabled ? 0.10 : 0.065))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .background(ViewAnchor { view in anchorBox.view = view })
    }

    private func showMenu() {
        guard let view = anchorBox.view else { return }
        let choices = items()
        guard !choices.isEmpty else { return }

        let menu = NSMenu()
        menu.autoenablesItems = false
        handler.actions = choices.map(\.action)
        for (index, choice) in choices.enumerated() {
            let item = NSMenuItem(
                title: choice.title,
                action: #selector(ChoiceMenuHandler.select(_:)),
                keyEquivalent: ""
            )
            item.target = handler
            item.tag = index
            item.state = choice.isSelected ? .on : .off
            menu.addItem(item)
        }
        // Top-left of the menu is placed at the bottom-left of the button.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: view)
    }
}

private final class ChoiceMenuHandler: NSObject {
    var actions: [() -> Void] = []

    @objc func select(_ sender: NSMenuItem) {
        guard sender.tag >= 0, sender.tag < actions.count else { return }
        actions[sender.tag]()
    }
}

/// Holds a weak reference to the AppKit view that anchors the popup menu.
private final class ViewAnchorBox {
    weak var view: NSView?
}

private struct ViewAnchor: NSViewRepresentable {
    let onMake: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        onMake(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        onMake(nsView)
    }
}
