import SwiftUI

struct DisplayPage: View {
    @ObservedObject var settings: DisplaySettings
    let start: (Choice, Hello) -> Void

    var body: some View {
        Header(page: .display, text: "Choose how each device shows your Mac's screen. You can change this even when the device isn't connected.")
        Section {
            MenuRow("Device", "ipad.landscape", settings.known + [DisplaySettings.newDevices], $settings.selected) {
                $0 == DisplaySettings.newDevices ? "New Devices" : $0 + ($0 == settings.connected ? " (connected)" : "")
            }
        } footer: {
            if settings.editor == nil {
                Text("A device starts with these the first time you connect it, as far as it supports them. After that, it has its own settings.")
                    .foregroundStyle(.secondary)
            }
        }
        if let e = settings.editor { DeviceRows(settings: settings, device: e, start: start) } else { StartingRows(settings: settings) }
    }
}

private struct DeviceRows: View {
    @ObservedObject var settings: DisplaySettings
    @ObservedObject var device: DeviceSettings
    let start: (Choice, Hello) -> Void
    private var hello: Hello { device.device }
    private var isConnected: Bool { settings.connected == hello.model }
    private var changed: Bool {
        guard isConnected, var now = settings.running else { return false }
        now.kind = device.choice.kind
        return now != device.choice || device.aspect != device.actual.aspect ?? ""
    }

    var body: some View {
        Section {
            if device.canPickAspect {
                MenuRow("Aspect Ratio", "aspectratio", device.aspects, $device.aspect) { $0 == "Custom" ? "Custom (set on device)" : $0 }
            }
            MenuRow("Resolution", "arrow.up.left.and.arrow.down.right", Modes.sizes(for: hello), $device.size) { s in
                "\(String(s.w)) × \(String(s.h))" + (s.w == hello.w & ~1 && s.h == hello.h & ~1 ? (hello.aspect ?? "Native" == "Native" ? " (native)" : " (full)") : "")
            }
            MenuRow("Refresh Rate", "speedometer", Modes.rates(for: device.size, device: hello), $device.fps) { r in
                "\(r) Hz" + (Modes.mayStutter(device.size, fps: r) ? " (may stutter)" : "")
            }
            RetinaRow(on: $device.retina)
        }
        Section {
            HStack {
                button("Mirror", "rectangle.on.rectangle", .mirror)
                button("Extend", "rectangle.split.2x1", .extend).keyboardShortcut(.defaultAction)
            }.controlSize(.large).disabled(!isConnected)
        } footer: {
            Text(!isConnected ? "Your changes are saved. Connect this device to use it."
                 : changed ? "Press Mirror or Extend to use your changes." : settings.running == nil ? "Choose how to use this device." : "")
                .foregroundStyle(.secondary)
        }
    }

    private func button(_ name: String, _ symbol: String, _ kind: Kind) -> some View {
        Button { device.kind = kind; start(device.choice, hello) } label: { Label { Text(name) } icon: { Image(systemName: symbol).iconShadow(16) }.frame(maxWidth: .infinity) }
    }
}

private struct StartingRows: View {
    @ObservedObject var settings: DisplaySettings
    var body: some View {
        Section {
            MenuRow("Aspect Ratio", "aspectratio", Modes.aspects, $settings.starting.aspect) { $0 }
            MenuRow("Resolution", "arrow.up.left.and.arrow.down.right", Starting.allLines, $settings.starting.lines) { $0 == 0 ? "Native" : "Up to \($0)p" }
            MenuRow("Refresh Rate", "speedometer", Starting.allRates, $settings.starting.fps) { $0 <= 60 ? "\($0) Hz" : "Up to \($0) Hz" }
            RetinaRow(on: $settings.starting.retina)
        }
    }
}

private struct RowLabel: View {
    let name: String, symbol: String
    var body: some View {
        HStack(spacing: 8) { Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20).iconShadow(16); Text(name) }
    }
}

private struct RetinaRow: View {
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) { RowLabel(name: "Larger text when extending (Retina)", symbol: "textformat.size") }
    }
}

struct MenuRow<T: Hashable>: View {
    let name: String, symbol: String, values: [T], title: (T) -> String
    @Binding var value: T
    init(_ name: String, _ symbol: String, _ values: [T], _ value: Binding<T>, title: @escaping (T) -> String) {
        self.name = name; self.symbol = symbol; self.values = values; _value = value; self.title = title
    }
    var body: some View {
        HStack {
            RowLabel(name: name, symbol: symbol).accessibilityHidden(true)
            Spacer()
            PopUp(name: name, titles: values.map(title), index: Binding(get: { values.firstIndex(of: value) ?? -1 },
                                                                        set: { if values.indices.contains($0) { value = values[$0] } }))
                .frame(width: 260)
        }
    }
}

/// A menu as wide as the space it is given. SwiftUI's own Picker is only as wide as its text.
struct PopUp: NSViewRepresentable {
    let name: String, titles: [String]
    @Binding var index: Int

    final class Target: NSObject {
        var picked: (Int) -> Void = { _ in }
        @objc func changed(_ b: NSPopUpButton) { picked(b.indexOfSelectedItem) }
    }
    func makeCoordinator() -> Target { Target() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let b = NSPopUpButton(frame: .zero, pullsDown: false)
        b.target = context.coordinator
        b.action = #selector(Target.changed(_:))
        b.setAccessibilityLabel(name)
        b.setContentHuggingPriority(.defaultLow, for: .horizontal)
        b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return b
    }
    func updateNSView(_ b: NSPopUpButton, context: Context) {
        context.coordinator.picked = { index = $0 }
        if b.itemTitles != titles { b.removeAllItems(); b.addItems(withTitles: titles) }
        if b.indexOfSelectedItem != index { b.selectItem(at: index) }
    }
}
