import Foundation

/// Raises the device's own refresh rate limit while streaming, then puts it back.
///
/// Android ignores an app's request for a rate above the user's limit and may fall back to 60 Hz.
/// A watcher on the device restores the original value as soon as the stream's connection is gone,
/// so it also works when the cable is pulled or this app crashes.
enum PanelRate {
    private static let file = "/data/local/tmp/lldx-peak" // Holds the original value while it is raised

    static func raise(serial: String, fps: Int) {
        // Port 28183 is 6E17 in /proc/net/tcp; "01" means connected.
        let port = String(format: "%04X", Server.port)
        let watcher = """
        echo $$ > \(file).pid; sleep 5; \
        while grep -qi \\"0100007F:\(port) 01\\" /proc/net/tcp /proc/net/tcp6; do sleep 2; done; \
        settings put system peak_refresh_rate \\$(cat \(file)); rm -f \(file) \(file).pid
        """
        run(serial, """
        [ -f \(file).pid ] && kill $(cat \(file).pid) 2>/dev/null
        if [ -f \(file) ]; then O=$(cat \(file)); else O=$(settings get system peak_refresh_rate); fi
        case "$O" in ''|*[!0-9.]*) exit 0;; esac
        if [ ${O%.*} -ge \(fps) ]; then settings put system peak_refresh_rate $O; rm -f \(file) \(file).pid; exit 0; fi
        echo $O > \(file)
        settings put system peak_refresh_rate \(fps).0
        setsid nohup sh -c "\(watcher.replacingOccurrences(of: "$$", with: "\\$\\$"))" </dev/null >/dev/null 2>&1 &
        """)
    }

    static func restore(serial: String) {
        run(serial, """
        [ -f \(file) ] || exit 0
        [ -f \(file).pid ] && kill $(cat \(file).pid) 2>/dev/null
        settings put system peak_refresh_rate $(cat \(file)); rm -f \(file) \(file).pid
        """)
    }

    private static func run(_ serial: String, _ script: String) { Adb.run(["-s", serial, "shell", script]) }
}
