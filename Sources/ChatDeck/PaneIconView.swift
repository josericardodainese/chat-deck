import SwiftUI
import AppKit

@MainActor
struct PaneIconView: View {
    @ObservedObject var pane: WebPane
    let size: Double
    var cornerRadius: Double? = nil

    private var radius: Double { cornerRadius ?? size * 0.3 }
    private var usesSiteIcon: Bool {
        pane.favicon != nil && pane.panel.icon == defaultPaneIcon
    }

    private var tileColor: Color {
        let hash = pane.panel.id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return accountTileColors[hash % accountTileColors.count]
    }

    var body: some View {
        ZStack {
            if pane.customIconImage != nil || usesSiteIcon {
                Circle()
                    .fill(Color.white.opacity(0.94))
            } else {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [tileColor.opacity(0.92), tileColor.opacity(0.68)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            if let custom = pane.customIconImage {
                Image(nsImage: custom)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipped()
            } else if usesSiteIcon, let favicon = pane.favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.16)
            } else {
                Image(systemName: pane.panel.icon)
                    .font(.system(size: size * 0.43, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
    }
}
