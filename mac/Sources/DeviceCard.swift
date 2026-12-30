import SwiftUI

/// The device at the top of the sidebar: the connected one, or else the one chosen on the Display page.
struct DeviceCard: View {
    @ObservedObject var settings: DisplaySettings
    private var hello: Hello? { (settings.connected.flatMap { settings.settings(for: $0) } ?? settings.editor)?.actual }

    var body: some View {
        HStack(spacing: 12) {
            DevicePicture(width: hello.map { $0.panelW ?? $0.w } ?? 16, height: hello.map { $0.panelH ?? $0.h } ?? 10)
                .opacity(settings.connected == nil ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(hello?.model ?? "No Device").font(.headline).lineLimit(2)
                Group {
                    if let h = hello {
                        Text("\(String(h.panelW ?? h.w)) × \(String(h.panelH ?? h.h))")
                        Text("Up to \(h.rates.max() ?? 60) Hz")
                    }
                    HStack(spacing: 4) {
                        if settings.connected != nil { Circle().fill(.green).frame(width: 7, height: 7) }
                        Text(settings.connected != nil ? "Connected" : hello == nil ? "Connect one by USB" : "Not connected")
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity) // Centres the picture and text together
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 24)
        .accessibilityElement(children: .combine)
    }
}

/// A phone or tablet standing up, in the proportions of the real screen.
struct DevicePicture: View {
    let width: Int, height: Int
    private var ratio: CGFloat { CGFloat(max(width, height)) / CGFloat(max(1, min(width, height))) }
    @Environment(\.colorScheme) private var scheme
    /// Dark gray, a little lighter in dark mode so that it stands out from the sidebar.
    private var gray: Color { Color(white: scheme == .dark ? 0.42 : 0.27) }

    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(gray, lineWidth: 3))
            .overlay(alignment: .top) { Circle().fill(gray).frame(width: 3.5, height: 3.5).padding(6) }
            .frame(width: 74 / ratio, height: 74)
            .compositingGroup().shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.22), radius: 5, y: 3)
            .accessibilityHidden(true)
    }
}
