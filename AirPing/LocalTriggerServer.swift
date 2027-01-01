import Foundation
import Network

/// Tiny loopback-only HTTP server (127.0.0.1:8765) so a Shortcut's
/// "Get Contents of URL" action can trigger AirPing while it is alive in the
/// background — no app launch needed, which matters on a locked phone.
/// It is only reachable from the phone itself.
final class LocalTriggerServer {
    let port: UInt16
    var onRequest: ((String) -> String)?
    var onStateChange: ((Bool, String?) -> Void)?

    private let queue = DispatchQueue(label: "airping.localtrigger")
    private var listener: NWListener?

    init(port: UInt16 = 8765) {
        self.port = port
    }

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                onStateChange?(false, "bad port")
                return
            }
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.onStateChange?(true, nil)
                    case .failed(let error):
                        self?.listener = nil
                        self?.onStateChange?(false, error.localizedDescription)
                    case .cancelled:
                        self?.listener = nil
                        self?.onStateChange?(false, nil)
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            onStateChange?(false, error.localizedDescription)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = buffer.subdata(in: buffer.startIndex..<headerEnd.lowerBound)
                let header = String(decoding: headerData, as: UTF8.self)
                let requestLine = header.components(separatedBy: "\r\n").first ?? ""
                let parts = requestLine.split(separator: " ")
                let path = parts.count >= 2 ? String(parts[1]) : "/"
                DispatchQueue.main.async {
                    let reply = self.onRequest?(path) ?? "OK\n"
                    self.queue.async {
                        let body = Data(reply.utf8)
                        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                        var response = Data(head.utf8)
                        response.append(body)
                        connection.send(content: response, completion: .contentProcessed { _ in
                            connection.cancel()
                        })
                    }
                }
                return
            }
            if isComplete || error != nil || buffer.count > 8192 {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: buffer)
        }
    }
}
