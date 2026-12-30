import SwiftUI

/// The device at the top of the sidebar: the connected one, or else the one chosen on the Display page.
struct DeviceCard: View {
    @ObservedObject var settings: DisplaySettings
    private var hello: Hello? { (settings.connected.flatMap { settings.settings(for: $0) } ?? settings.editor)?.actual }

    var body: some View {
        HStack(spacing: 12) {
            DevicePicture(width: hello.map { $0.panelW ?? $0.w } ?? 16, height: hello.map { $0.panelH ?? $0.h } ?? 10)
                .frame(width: 70, height: 74).opacity(settings.connected == nil ? 0.55 : 1)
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
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }
}

/// A phone standing up or a tablet lying down, in the proportions of the real screen.
struct DevicePicture: View {
    let width: Int, height: Int
    private var ratio: CGFloat { CGFloat(max(width, height)) / CGFloat(max(1, min(width, height))) }
    var isPhone: Bool { ratio > 1.9 } // Tablets and open foldables are squarer

    var body: some View {
        let bezel: CGFloat = isPhone ? 2.5 : 4, corner: CGFloat = isPhone ? 7 : 6
        RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(white: 0.13))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color(white: 0.45), lineWidth: 0.75))
            .overlay(
                LinearGradient(colors: [Color(red: 0.36, green: 0.62, blue: 1), Color(red: 0.15, green: 0.31, blue: 0.86), Color(red: 1, green: 0.45, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: corner - bezel * 0.7, style: .continuous)).padding(bezel))
            .overlay(alignment: isPhone ? .top : .trailing) {
                Circle().fill(.black).frame(width: isPhone ? 3.5 : 2, height: isPhone ? 3.5 : 2).padding(isPhone ? 5 : 1)
            }
            .aspectRatio(isPhone ? 1 / ratio : ratio, contentMode: .fit)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}
