import SwiftUI

enum Kind: String, Codable { case mirror, extend }

struct Choice: Codable, Equatable {
    var kind: Kind = .extend
    var size: Size
    var fps: Int
    var retina: Bool

    static func standard(for d: Hello) -> Choice {
        let s = Modes.sizes(for: d)[0]
        return Choice(size: s, fps: min(60, Modes.rates(for: s, device: d).max() ?? 60), retina: s.w >= 1920)
    }
    /// A saved choice is only reused if this device still offers it.
    func valid(for d: Hello) -> Bool {
        Modes.sizes(for: d).contains(size) && Modes.rates(for: size, device: d).contains(fps)
    }
}

/// Holds the form's values. (SwiftUI's @State needs full Xcode with current SDKs; this does not.)
final class ChooserModel: ObservableObject {
    @Published var choice: Choice
    /// The device as it will be with the aspect ratio picked here.
    @Published private(set) var device: Hello
    private let actual: Hello
    init(_ c: Choice, _ d: Hello) { choice = c; device = d; actual = d }

    var aspect: String {
        get { device.aspect ?? "" }
        set {
            let next = Modes.reshape(actual, to: newValue)
            choice = Modes.carry(choice, from: device, to: next)
            device = next
        }
    }
    /// Custom can only be drawn on the device, so it is listed just while it is in use there.
    var aspects: [String] { Modes.aspects + (actual.aspect == "Custom" ? ["Custom"] : []) }
    var canPickAspect: Bool { actual.aspect != nil && actual.panelW != nil }
}

/// "Mirror or extend?" window with resolution and refresh rate.
struct Chooser: View {
    @ObservedObject var model: ChooserModel
    let go: (Choice, Hello) -> Void
    private var device: Hello { model.device }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 2) {
                Text(device.model).font(.title3.bold())
                Text("\(String(device.w)) × \(String(device.h)), up to \(device.rates.max() ?? 60) Hz").foregroundStyle(.secondary)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.bottom, 10)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                if model.canPickAspect {
                    row("Aspect ratio", "aspectratio", model.aspects, $model.aspect) { $0 == "Custom" ? "Custom (set on device)" : $0 }
                }
                row("Resolution", "arrow.up.left.and.arrow.down.right", Modes.sizes(for: device), $model.choice.size) { s in
                    "\(String(s.w)) × \(String(s.h))" + (s.w == device.w & ~1 && s.h == device.h & ~1 ? (device.aspect ?? "Native" == "Native" ? " (native)" : " (full)") : "")
                }
                row("Refresh rate", "speedometer", Modes.rates(for: model.choice.size, device: device), $model.choice.fps) { r in
                    "\(r) Hz" + (Modes.mayStutter(model.choice.size, fps: r) ? " (may stutter)" : "")
                }
            }
            .onChange(of: model.choice.size) { s in
                let r = Modes.rates(for: s, device: device)
                if !r.contains(model.choice.fps) { model.choice.fps = r.last { !Modes.mayStutter(s, fps: $0) } ?? 60 }
            }
            Toggle("Larger text when extending (Retina)", isOn: $model.choice.retina).frame(maxWidth: .infinity)
            HStack {
                Button { pick(.mirror) } label: { Label("Mirror", systemImage: "rectangle.on.rectangle").frame(maxWidth: .infinity) }
                Button { pick(.extend) } label: { Label("Extend", systemImage: "rectangle.split.2x1").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .padding(20).frame(width: 390)
    }
    private func row<T: Hashable>(_ name: String, _ symbol: String, _ values: [T], _ value: Binding<T>, title: (T) -> String) -> some View {
        GridRow {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20)
                Text(name).fixedSize()
            }.accessibilityHidden(true)
            PopUp(name: name, titles: values.map(title), index: Binding(get: { values.firstIndex(of: value.wrappedValue) ?? -1 },
                                                                        set: { if values.indices.contains($0) { value.wrappedValue = values[$0] } }))
                .frame(maxWidth: .infinity)
        }
    }
    private func pick(_ k: Kind) { model.choice.kind = k; go(model.choice, model.device) }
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
