import AppKit
import SwiftUI

// Put the blur at the window container so no default opaque window fill covers it.
struct GlassWindowContainer: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.containerBackground(
                Material.ultraThin.materialActiveAppearance(.active), for: .window)
        } else if #available(macOS 15.0, *) {
            content.containerBackground(.ultraThinMaterial, for: .window)
        } else {
            content
        }
    }
}

struct WindowGlassBackground: View {
    var material: NSVisualEffectView.Material

    @ViewBuilder
    var body: some View {
        if #available(macOS 15.0, *) {
            // A single window-wide material avoids stacking gray/tinted blur layers.
            Color.clear
        } else {
            LegacyGlassBackground(material: material)
        }
    }
}

private struct LegacyGlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> GlassEffectView {
        let view = GlassEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ view: GlassEffectView, context: Context) { configure(view) }

    private func configure(_ view: GlassEffectView) {
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
    }
}

final class GlassEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
    }
}
