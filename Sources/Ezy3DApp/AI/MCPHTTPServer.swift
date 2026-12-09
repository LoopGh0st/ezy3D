import Ezy3DCore
import Foundation
import Network

// MARK: - Localhost-Only Streamable HTTP MCP Server (127.0.0.1)

@MainActor
public final class MCPHTTPServer {
    private var listener: NWListener?
    private let networkQueue = DispatchQueue(label: "com.ezy3d.mcp.server", qos: .userInitiated)
    private weak var host: (any MCPCADHost)?
    private let sessionID = UUID().uuidString

    public private(set) var isRunning: Bool = false
    public private(set) var activePort: UInt16 = 41932
    public private(set) var lastError: String? = nil

    public var onStateChanged: ((Bool, UInt16, String?) -> Void)?

    public init(host: any MCPCADHost) {
        self.host = host
    }

    public func start(port: UInt16) {
        stop()
        lastError = nil

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            lastError = "Invalid port number: \(port)"
            onStateChanged?(false, port, lastError)
            return
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Strictly bind to IPv4 loopback (127.0.0.1) so the MCP server is NEVER exposed on LAN/Wi-Fi!
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.activePort = port
                        self.lastError = nil
                        self.onStateChanged?(true, port, nil)
                    case .failed(let err):
                        self.isRunning = false
                        self.lastError = "Port \(port) failed: \(err.localizedDescription)"
                        self.onStateChanged?(false, port, self.lastError)
                    case .cancelled:
                        self.isRunning = false
                        self.onStateChanged?(false, port, self.lastError)
                    default:
                        break
                    }
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                self.handleConnection(connection)
            }

            self.listener = newListener
            newListener.start(queue: networkQueue)
        } catch {
            self.isRunning = false
            self.lastError = "Could not start MCP server on 127.0.0.1:\(port): \(error.localizedDescription)"
            onStateChanged?(false, port, self.lastError)
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        if isRunning {
            isRunning = false
            onStateChanged?(false, activePort, nil)
        }
    }

    private nonisolated func handleConnection(_ connection: NWConnection) {
        connection.start(queue: networkQueue)
        receiveHTTPRequest(connection: connection, buffer: Data())
    }

    private nonisolated func receiveHTTPRequest(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var acc = buffer
            if let chunk, !chunk.isEmpty {
                acc.append(chunk)
            }

            if let parsed = Self.tryParseHTTPRequest(from: acc) {
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    let httpReply = self.buildHTTPResponse(for: parsed)
                    connection.send(content: httpReply, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
                return
            }

            if isComplete || error != nil || acc.count > 16 * 1024 * 1024 {
                connection.cancel()
                return
            }
            self.receiveHTTPRequest(connection: connection, buffer: acc)
        }
    }

    private struct ParsedHTTPRequest: Sendable {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    private nonisolated static func tryParseHTTPRequest(from data: Data) -> ParsedHTTPRequest? {
        let separator = Data([13, 10, 13, 10]) // \r\n\r\n
        guard let headerEndRange = data.range(of: separator) else { return nil }
        let headerData = data[..<headerEndRange.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let fullPath = String(parts[1])
        let path = fullPath.split(separator: "?").first.map(String.init) ?? fullPath

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        let bodySlice = data[headerEndRange.upperBound...]
        if let te = headers["transfer-encoding"]?.lowercased(), te.contains("chunked") {
            guard let decoded = decodeChunkedBody(Data(bodySlice)) else { return nil }
            return ParsedHTTPRequest(method: method, path: path, headers: headers, body: decoded)
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        guard bodySlice.count >= contentLength else { return nil }
        let body = Data(bodySlice.prefix(contentLength))
        return ParsedHTTPRequest(method: method, path: path, headers: headers, body: body)
    }

    private nonisolated static func decodeChunkedBody(_ raw: Data) -> Data? {
        var out = Data()
        var cursor = raw.startIndex
        let crlf = Data([13, 10])
        while true {
            guard let lineEnd = raw[cursor...].range(of: crlf) else { return nil }
            guard let sizeLine = String(data: raw[cursor..<lineEnd.lowerBound], encoding: .utf8) else { return nil }
            let hexPart = sizeLine.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkLen = Int(hexPart, radix: 16) else { return nil }
            cursor = lineEnd.upperBound
            if chunkLen == 0 {
                return out
            }
            guard raw.distance(from: cursor, to: raw.endIndex) >= chunkLen + 2 else { return nil }
            let chunkEnd = raw.index(cursor, offsetBy: chunkLen)
            out.append(raw[cursor..<chunkEnd])
            cursor = raw.index(chunkEnd, offsetBy: 2)
        }
    }

    private func buildHTTPResponse(for req: ParsedHTTPRequest) -> Data {
        if req.method == "OPTIONS" {
            return formatHTTP(status: 204, reason: "No Content", contentType: nil, body: Data())
        }

        if req.method == "GET" && (req.path == "/health" || req.path == "/") {
            let info: [String: Any] = [
                "status": "ok",
                "app": "ezy3D",
                "version": MCPProtocolRouter.serverVersion,
                "protocol": MCPProtocolRouter.latestProtocolVersion,
                "mcpEndpoint": "http://127.0.0.1:\(activePort)/mcp"
            ]
            let body = (try? JSONSerialization.data(withJSONObject: info)) ?? Data()
            return formatHTTP(status: 200, reason: "OK", contentType: "application/json", body: body)
        }

        if req.path == "/mcp" || req.path == "/" {
            switch req.method {
            case "POST":
                guard let host else {
                    let err = Data("{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32000,\"message\":\"ezy3D window unavailable\"}}".utf8)
                    return formatHTTP(status: 503, reason: "Service Unavailable", contentType: "application/json", body: err)
                }
                let clientSessionID = req.headers["mcp-session-id"]
                let result = MCPProtocolRouter.handleJSONRPC(body: req.body, host: host)
                if let payload = result.responseData {
                    return formatHTTP(
                        status: result.statusCode,
                        reason: result.statusCode == 200 ? "OK" : "Bad Request",
                        contentType: "application/json",
                        body: payload,
                        responseSessionID: clientSessionID ?? sessionID
                    )
                } else {
                    return formatHTTP(status: 202, reason: "Accepted", contentType: nil, body: Data(), responseSessionID: clientSessionID ?? sessionID)
                }

            case "DELETE":
                return formatHTTP(status: 200, reason: "OK", contentType: "application/json", body: Data("{\"closed\":true}".utf8))

            case "GET":
                // Per MCP 2025-03-26 Streamable HTTP spec: 405 tells clients this server handles POST JSON-RPC directly without unsolicited SSE.
                return formatHTTP(status: 405, reason: "Method Not Allowed", contentType: "application/json", body: Data("{\"error\":\"Use POST /mcp for Streamable HTTP JSON-RPC requests\"}".utf8))

            default:
                return formatHTTP(status: 405, reason: "Method Not Allowed", contentType: nil, body: Data())
            }
        }

        return formatHTTP(status: 404, reason: "Not Found", contentType: "application/json", body: Data("{\"error\":\"Not found. Use POST /mcp or GET /health\"}".utf8))
    }

    private func formatHTTP(status: Int, reason: String, contentType: String?, body: Data, responseSessionID: String? = nil) -> Data {
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        if let contentType {
            header += "Content-Type: \(contentType); charset=utf-8\r\n"
        }
        header += "Content-Length: \(body.count)\r\n"
        header += "MCP-Session-Id: \(responseSessionID ?? sessionID)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Access-Control-Allow-Methods: POST, GET, DELETE, OPTIONS\r\n"
        header += "Access-Control-Allow-Headers: Content-Type, Accept, MCP-Session-Id, MCP-Protocol-Version\r\n"
        header += "Connection: close\r\n\r\n"
        var data = Data(header.utf8)
        data.append(body)
        return data
    }
}

// MARK: - Zero-Dependency Stdio Bridge (`ezy3D --mcp-stdio`) for Claude Desktop & Stdio MCP Clients

public enum MCPStdioBridge {
    /// Reads newline-delimited JSON-RPC 2.0 lines from `stdin`, forwards them to the live running
    /// ezy3D Streamable HTTP server at `http://127.0.0.1:<port>/mcp`, and writes responses to `stdout`.
    public static func run(port: Int) -> Never {
        let endpoint = URL(string: "http://127.0.0.1:\(port)/mcp")!
        let session = URLSession(configuration: .ephemeral)

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let body = trimmed.data(using: .utf8) else { continue }

            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.timeoutInterval = 60
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = body

            let sem = DispatchSemaphore(value: 0)
            var outData: Data?
            var outStatus = 0
            var outErr: Error?

            let task = session.dataTask(with: req) { data, resp, err in
                outData = data
                outStatus = (resp as? HTTPURLResponse)?.statusCode ?? 0
                outErr = err
                sem.signal()
            }
            task.resume()
            sem.wait()

            if let outErr {
                // If input had a JSON-RPC `id`, emit a clean error telling the user to launch ezy3D!
                if let reqObj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let reqID = reqObj["id"], !(reqID is NSNull) {
                    let errResp: [String: Any] = [
                        "jsonrpc": "2.0",
                        "id": reqID,
                        "error": [
                            "code": -32001,
                            "message": "Could not connect to ezy3D on 127.0.0.1:\(port) (\(outErr.localizedDescription)). Open ezy3D.app and make sure the MCP Server is enabled in Settings (⌘,)."
                        ]
                    ]
                    if let d = try? JSONSerialization.data(withJSONObject: errResp),
                       let s = String(data: d, encoding: .utf8) {
                        print(s)
                        fflush(stdout)
                    }
                }
                continue
            }

            if outStatus == 202 {
                // Notification — no stdout response per JSON-RPC 2.0
                continue
            }
            if let data = outData, !data.isEmpty, let s = String(data: data, encoding: .utf8) {
                let singleLine = s.replacingOccurrences(of: "\n", with: "")
                print(singleLine)
                fflush(stdout)
            }
        }
        exit(0)
    }
}

// MARK: - Copy-Paste MCP Client Config Generator

public enum MCPClientPreset: String, CaseIterable, Identifiable, Sendable {
    case antigravity
    case cursor
    case claudeDesktop

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .antigravity:   return "Antigravity"
        case .cursor:        return "Cursor"
        case .claudeDesktop: return "Claude Desktop"
        }
    }

    public var configPathHint: String {
        switch self {
        case .antigravity:   return "~/.gemini/config/mcp_config.json"
        case .cursor:        return "~/.cursor/mcp.json"
        case .claudeDesktop: return "~/Library/Application Support/Claude/claude_desktop_config.json"
        }
    }

    public var transportNote: String {
        switch self {
        case .antigravity, .cursor:
            return "Streamable HTTP (direct live connection — zero extra processes)"
        case .claudeDesktop:
            return "Stdio Bridge (uses built-in ezy3D --mcp-stdio binary)"
        }
    }

    public func jsonSnippet(port: Int, executablePath: String) -> String {
        switch self {
        case .antigravity, .cursor:
            return """
            {
              "mcpServers": {
                "ezy3d": {
                  "url": "http://127.0.0.1:\(port)/mcp"
                }
              }
            }
            """
        case .claudeDesktop:
            return """
            {
              "mcpServers": {
                "ezy3d": {
                  "command": "\(executablePath)",
                  "args": ["--mcp-stdio", "--port", "\(port)"]
                }
              }
            }
            """
        }
    }
}
