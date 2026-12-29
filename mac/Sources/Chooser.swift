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
            VStack(alignment: .leading, spacing: 2) {
                Text(device.model).font(.title3.bold())
                Text("\(String(device.w)) × \(String(device.h)), up to \(device.rates.max() ?? 60) Hz").foregroundStyle(.secondary)
            }
            Form {
                if model.canPickAspect {
                    Picker("Aspect ratio", selection: $model.aspect) {
                        ForEach(model.aspects, id: \.self) { Text($0 == "Custom" ? "Custom (set on device)" : $0).tag($0) }
                    }
                }
                Picker("Resolution", selection: $model.choice.size) {
                    ForEach(Modes.sizes(for: device), id: \.self) { s in
                        Text("\(String(s.w)) × \(String(s.h))" + (s.w == device.w & ~1 && s.h == device.h & ~1 ? (device.aspect ?? "Native" == "Native" ? " (native)" : " (full)") : "")).tag(s)
                    }
                }
                Picker("Refresh rate", selection: $model.choice.fps) {
                    ForEach(Modes.rates(for: model.choice.size, device: device), id: \.self) { r in
                        Text("\(r) Hz" + (Modes.mayStutter(model.choice.size, fps: r) ? " (may stutter)" : "")).tag(r)
                    }
                }
                Toggle("Larger text when extending (Retina)", isOn: $model.choice.retina)
            }
            .onChange(of: model.choice.size) { s in
                let r = Modes.rates(for: s, device: device)
                if !r.contains(model.choice.fps) { model.choice.fps = r.last { !Modes.mayStutter(s, fps: $0) } ?? 60 }
            }
            HStack {
                Button { pick(.mirror) } label: { Label("Mirror", systemImage: "rectangle.on.rectangle").frame(maxWidth: .infinity) }
                Button { pick(.extend) } label: { Label("Extend", systemImage: "rectangle.split.2x1").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .padding(20).frame(width: 360)
    }
    private func pick(_ k: Kind) { model.choice.kind = k; go(model.choice, model.device) }
}
