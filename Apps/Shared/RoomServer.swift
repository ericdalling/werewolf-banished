import Foundation
import Network

// Serve the bundled controller and its same-origin API on the local network.
final class RoomServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "banished.http")
    private let route: (String, String, Data) -> (Int, String, Data)

    init(port: UInt16, route: @escaping (String, String, Data) -> (Int, String, Data)) throws {
        listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        self.route = route
    }

    func start(report: @escaping (String) -> Void) {
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state { DispatchQueue.main.async { report(error.localizedDescription) } }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 5) { connection.cancel() }
            self.receive(connection, bytes: Data())
        }
        listener.start(queue: queue)
    }

    deinit { listener.cancel() }

    private func receive(_ connection: NWConnection, bytes: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, done, error in
            guard let self, error == nil else { connection.cancel(); return }
            let request = bytes + (data ?? Data())
            guard request.count <= 16_384 else { self.send(connection, (413, "text/plain", Data())); return }
            if let boundary = request.range(of: Data([13, 10, 13, 10])),
               let header = String(data: request[..<boundary.lowerBound], encoding: .utf8) {
                let lines = header.components(separatedBy: "\r\n")
                let words = lines[0].split(separator: " ")
                let lengths = lines.dropFirst().filter { $0.lowercased().hasPrefix("content-length:") }
                let length = lengths.first.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) }
                guard words.count == 3, lengths.count <= 1, lengths.isEmpty || length != nil,
                      !lines.contains(where: { $0.lowercased().hasPrefix("transfer-encoding:") }),
                      (0...4096).contains(length ?? 0) else {
                    self.send(connection, (400, "text/plain", Data())); return
                }
                let size = length ?? 0
                if request.count - boundary.upperBound >= size {
                    let method = String(words[0])
                    let path = String(words[1])
                    let body = request.subdata(in: boundary.upperBound..<(boundary.upperBound + size))
                    DispatchQueue.main.async {
                        let response = self.route(method, path, body)
                        self.queue.async { self.send(connection, response) }
                    }
                    return
                }
            }
            if done { connection.cancel() } else { self.receive(connection, bytes: request) }
        }
    }

    private func send(_ connection: NWConnection, _ response: (Int, String, Data)) {
        let (code, type, body) = response
        let reason = code == 200 ? "OK" : code == 404 ? "Not Found" : "Request Rejected"
        let header = "HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }
}
