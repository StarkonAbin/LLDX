import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case display = "Display", connect = "How to Connect", android = "Android App", version = "App Version", about = "About"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .display: return "display"
        case .connect: return "cable.connector"
        case .android: return "apps.iphone"
        case .version: return "arrow.triangle.2.circlepath"
        case .about: return "info"
        }
    }
    var color: Color {
        switch self {
        case .display: return .blue
        case .connect: return .purple
        case .android: return .green
        case .version: return .orange
        case .about: return .gray
        }
    }
}

/// What the Settings window shows, shared by its two sides.
final class SettingsModel: ObservableObject {
    @Published var page = Page.display
    let display: DisplaySettings, installer: Installer, updater: Updater
    /// Mirror or Extend was pressed for the connected device.
    var start: ((Choice, Hello) -> Void)?
    init(display: DisplaySettings, installer: Installer, updater: Updater) { self.display = display; self.installer = installer; self.updater = updater }
}

enum SettingsWindow {
    /// Laid out like System Settings: pages on the left, the chosen one on the right.
    static func make(_ m: SettingsModel) -> NSWindow {
        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: Sidebar(model: m)))
        side.canCollapse = false
        side.minimumThickness = 225; side.maximumThickness = 225
        let detail = NSSplitViewItem(viewController: NSHostingController(rootView: Detail(model: m)))
        detail.minimumThickness = 480
        detail.titlebarSeparatorStyle = .none
        split.addSplitViewItem(side); split.addSplitViewItem(detail)
        let w = NSWindow(contentViewController: split)
        w.title = "LLDX Settings"
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.toolbar = NSToolbar() // Rounds the window like System Settings
        w.toolbarStyle = .unified
        w.titlebarAppearsTransparent = true // The page starts right below the title, see Detail
        w.isReleasedWhenClosed = false
        w.setContentSize(NSSize(width: 765, height: 575))
        w.contentMinSize = NSSize(width: 725, height: 420)
        w.center()
        return w
    }
}

struct PageIcon: View {
    let page: Page, size: CGFloat
    var body: some View {
        Image(systemName: page.symbol).font(.system(size: size * 0.56, weight: .medium)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .iconShadow(size)
    }
}

struct Sidebar: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        List(selection: Binding<Page?>(get: { model.page }, set: { if let p = $0 { model.page = p } })) {
            ForEach(Page.allCases) { p in
                HStack(spacing: 8) { PageIcon(page: p, size: 22); Text(p.rawValue) }.padding(.vertical, 2).tag(p)
            }
        }.listStyle(.sidebar).safeAreaInset(edge: .top, spacing: 0) { DeviceCard(settings: model.display) }
    }
}

struct Detail: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            switch model.page {
            case .display: DisplayPage(settings: model.display) { model.start?($0, $1) }
            case .connect: ConnectPage()
            case .android: AndroidPage(installer: model.installer)
            case .version: VersionPage(updater: model.updater)
            case .about: AboutPage()
            }
        }.formStyle(.grouped)
            .padding(.top, 34).ignoresSafeArea(.container, edges: .top) // The title bar would leave a wide gap below the title
    }
}

/// The card at the top of a page.
struct Header: View {
    let page: Page, text: String
    var body: some View {
        Section {
            VStack(spacing: 6) {
                PageIcon(page: page, size: 52)
                Text(page.rawValue).font(.title2.bold())
                Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }
}
