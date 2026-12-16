import Foundation
import Network

/// Yerel ağdan bildirim kabul eden minik HTTP sunucusu.
///   POST /  JSON: {"title": "...", "body": "...", "app": "...", "icon": "sf.symbol"}
///   POST /  düz metin de olur: curl -d "Merhaba" http://mac.local:7777
///   GET  /  -> "ada ok"
/// Ayarlardan token koyulursa istekte "X-Ada-Token: <token>" başlığı zorunlu olur.
final class NotificationServer {
    var onMessage: (@MainActor (IslandMessage) -> Void)?
    private var listener: NWListener?
    private let port: UInt16
    private var stopped = false
    private var retries = 0

    init(port: UInt16) {
        self.port = port
    }

    func start() {
        guard !stopped, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: nwPort)
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    NSLog("Ada: bildirim sunucusu \(nwPort) portunda dinliyor")
                    self?.retries = 0
                case .failed(let error):
                    NSLog("Ada: sunucu başlatılamadı: \(error) — tekrar denenecek")
                    self?.retry()
                default:
                    break
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("Ada: sunucu hatası: \(error)")
        }
    }

    func stop() {
        stopped = true
        listener?.cancel()
        listener = nil
    }

    /// Port kısa süre meşgulse (ör. eski dinleyici yeni kapanıyorsa) birkaç kez yeniden dene
    private func retry() {
        listener?.cancel()
        listener = nil
        guard !stopped, retries < 10 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.start()
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        read(connection, buffer: Data())
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }

            switch HTTPRequest.parse(buffer) {
            case .complete(let request):
                self.handle(request, on: connection)
            case .incomplete where !isComplete && error == nil && buffer.count < 256 * 1024:
                self.read(connection, buffer: buffer)
            default:
                self.respond(connection, status: "400 Bad Request", body: "bad request\n")
            }
        }
    }

    private func handle(_ request: HTTPRequest, on connection: NWConnection) {
        if let token = UserDefaults.standard.string(forKey: "token"), !token.isEmpty,
           request.headers["x-ada-token"] != token {
            respond(connection, status: "401 Unauthorized", body: "token\n")
            return
        }

        if request.method == "GET" {
            respond(connection, status: "200 OK", body: "ada ok\n")
            return
        }
        guard request.method == "POST" else {
            respond(connection, status: "405 Method Not Allowed", body: "POST kullan\n")
            return
        }

        let message: IslandMessage
        if let decoded = try? JSONDecoder().decode(IslandMessage.self, from: request.body) {
            message = decoded
        } else if let text = String(data: request.body, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            message = IslandMessage(title: text)
        } else {
            respond(connection, status: "400 Bad Request", body: "boş mesaj\n")
            return
        }

        respond(connection, status: "200 OK", body: "ok\n")
        let callback = onMessage
        MainActor.assumeIsolated {
            callback?(message)
        }
    }

    private func respond(_ connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        var response = Data("HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n".utf8)
        response.append(bodyData)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    enum ParseResult {
        case complete(HTTPRequest)
        case incomplete
        case invalid
    }

    static func parse(_ data: Data) -> ParseResult {
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<separator.lowerBound], encoding: .utf8) else {
            return .invalid
        }

        var lines = head.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return .invalid }
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = separator.upperBound
        guard data.endIndex - bodyStart >= length else { return .incomplete }

        return .complete(HTTPRequest(method: String(requestLine[0]),
                                     path: String(requestLine[1]),
                                     headers: headers,
                                     body: data.subdata(in: bodyStart..<(bodyStart + length))))
    }
}
