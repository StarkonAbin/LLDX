import Foundation
import Network

enum Msg: UInt8 { case config = 1, csd = 2, video = 3, status = 4, aspect = 5, ack = 10, panel = 11 }

/// One connected Android device.
final class Client {
    let conn: NWConnection
    private(set) var hello: Hello?
    var onAck: ((UInt64) -> Void)?
    /// The device's screen is really refreshing at this rate.
    var onPanelRate: ((Int) -> Void)?
    var onClose: (() -> Void)?
    private var closed = false
    private let queue: DispatchQueue

    init(_ c: NWConnection, queue: DispatchQueue) { conn = c; self.queue = queue }

    func start(token: String, onHello: @escaping (Client) -> Void) {
        conn.stateUpdateHandler = { [weak self] s in
            switch s {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        conn.start(queue: queue)
        // Drop anything that does not introduce itself promptly.
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in if self?.hello == nil { self?.close() } }
        readHello(Data(), token: token, onHello: onHello)
    }

    private func readHello(_ got: Data, token: String, onHello: @escaping (Client) -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] d, _, done, err in
            guard let self else { return }
            let all = got + (d ?? Data())
            if let nl = all.firstIndex(of: 10) {
                // The token stops other programs on this Mac from connecting and watching the screen.
                guard let h = try? JSONDecoder().decode(Hello.self, from: all[..<nl]), h.token == token,
                      (320...8192).contains(h.w), (240...8192).contains(h.h) else { return self.close() }
                self.hello = h
                onHello(self)
                self.readAcks()
            } else if done || err != nil || all.count > 4096 { self.close() }
            else { self.readHello(all, token: token, onHello: onHello) }
        }
    }

    private func readAcks() {
        conn.receive(minimumIncompleteLength: 13, maximumLength: 13) { [weak self] d, _, done, err in
            guard let self else { return }
            guard let d, d.count == 13, err == nil, let type = Msg(rawValue: d[d.startIndex]) else { return self.close() }
            let value = d.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            switch type {
            case .ack: self.onAck?(value)
            case .panel: self.onPanelRate?(Int(clamping: value))
            default: return self.close()
            }
            done ? self.close() : self.readAcks()
        }
    }

    func send(_ t: Msg, _ payload: Data) {
        var m = Data(capacity: payload.count + 5)
        m.append(t.rawValue)
        withUnsafeBytes(of: UInt32(payload.count).bigEndian) { m.append(contentsOf: $0) }
        m.append(payload)
        conn.send(content: m, completion: .contentProcessed { [weak self] e in if e != nil { self?.close() } })
    }

    /// Ask the device to switch; it reconnects with its new shape.
    func setAspect(_ s: String) { send(.aspect, Data(s.utf8)) }

    func status(_ s: String) { send(.status, Data(s.utf8)) }

    func close() {
        queue.async { [self] in
            if closed { return }
            closed = true
            conn.cancel()
            onClose?()
            onAck = nil
            onPanelRate = nil
            onClose = nil
        }
    }
}

/// Listens on this Mac only. adb forwards the tablet's port here over the cable.
final class Server {
    static let port: UInt16 = 28183
    let queue = DispatchQueue(label: "cabledisplay.net", qos: .userInteractive)
    private var listener: NWListener?
    private var stopped = false
    private var pending: [ObjectIdentifier: Client] = [:]

    func start(port: UInt16 = Server.port, token: String, onHello: @escaping (Client) -> Void,
               onError: @escaping (Error) -> Void) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let p = NWParameters(tls: nil, tcp: tcp)
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!)
        p.allowLocalEndpointReuse = true
        // The port can be briefly taken, for instance right after a restart, so keep trying.
        let again: (Error) -> Void = { [weak self] e in
            onError(e)
            self?.queue.asyncAfter(deadline: .now() + 1) {
                guard let self, !self.stopped else { return }
                self.start(port: port, token: token, onHello: onHello, onError: onError)
            }
        }
        do {
            let l = try NWListener(using: p)
            l.stateUpdateHandler = { [weak l] in if case .failed(let e) = $0 { l?.cancel(); again(e) } }
            l.newConnectionHandler = { [weak self] c in
                guard let self else { return }
                let client = Client(c, queue: self.queue)
                self.pending[ObjectIdentifier(client)] = client
                self.queue.asyncAfter(deadline: .now() + 6) { self.pending[ObjectIdentifier(client)] = nil }
                client.start(token: token, onHello: onHello)
            }
            l.start(queue: queue)
            listener = l
        } catch { again(error) }
    }

    func stop() { stopped = true; listener?.cancel(); listener = nil }
}
