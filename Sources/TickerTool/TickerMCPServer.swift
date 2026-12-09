import Foundation
import Network
import Observation

public enum TickerServerStatus: Equatable, Sendable {
    case stopped
    case starting
    case running(port: Int, external: Bool)
    case failed(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var summaryText: String {
        switch self {
        case .stopped:
            return "MCP server stopped"
        case .starting:
            return "Starting MCP server…"
        case .running(let port, let external):
            return external
                ? "Listening on 0.0.0.0:\(port) (External + Local)"
                : "Listening on 127.0.0.1:\(port) (Localhost)"
        case .failed(let reason):
            return "Server error: \(reason)"
        }
    }
}

/// Embedded lightweight HTTP/1.1 + Streamable HTTP MCP server powered by Apple's `Network.framework`.
/// Runs inside MiniBox with zero external runtime dependencies so Claude Code, Codex, T3 Code,
/// Cursor, webhooks, or remote agents can push live news directly onto the Ticker HUD.
@MainActor
@Observable
public final class TickerMCPServer {
    public private(set) var status: TickerServerStatus = .stopped
    public private(set) var requestCount: Int = 0
    public private(set) var lastRequestAt: Date?

    private let handler: TickerMCPHandler
    private let queue = DispatchQueue(label: "com.tiago.minibox.ticker.mcp-server", qos: .userInitiated)
    private var listener: NWListener?

    public init(handler: TickerMCPHandler) {
        self.handler = handler
    }

    public func start(port: Int, allowExternalBind: Bool) {
        stop()

        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            status = .failed("Invalid port \(port)")
            return
        }

        status = .starting

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            if !allowExternalBind {
                params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
            }
            let newListener = allowExternalBind
                ? try NWListener(using: params, on: nwPort)
                : try NWListener(using: params)

            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.status = .running(port: port, external: allowExternalBind)
                    case .failed(let error):
                        self.status = .failed(error.localizedDescription)
                    case .cancelled:
                        if case .failed = self.status { return }
                        self.status = .stopped
                    default:
                        break
                    }
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }

            self.listener = newListener
            newListener.start(queue: queue)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        status = .stopped
    }

    // MARK: - Connection Lifecycle (Runs on `queue`)

    private nonisolated func accept(_ connection: NWConnection) {
        let bufferBox = ConnectionBuffer()
        connection.start(queue: queue)
        receiveChunk(on: connection, bufferBox: bufferBox)
    }

    private nonisolated func receiveChunk(on connection: NWConnection, bufferBox: ConnectionBuffer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if let data, !data.isEmpty {
                bufferBox.append(data)
            }

            if let parsed = Self.tryParseHTTPRequest(from: bufferBox.data) {
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    self.requestCount += 1
                    self.lastRequestAt = Date()
                    let response = await self.handler.handleAsync(parsed)
                    let raw = response.serializedHTTP()
                    connection.send(content: raw, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
                return
            }

            // Guard against unbounded bodies (> 2 MB)
            if bufferBox.data.count > 2_097_152 || error != nil || isComplete {
                let badReq = TickerHTTPResponse.json(
                    ["error": "Malformed or oversized HTTP request"],
                    statusCode: 400,
                    statusText: "Bad Request"
                ).serializedHTTP()
                connection.send(content: badReq, completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            self.receiveChunk(on: connection, bufferBox: bufferBox)
        }
    }

    // MARK: - Pure HTTP/1.1 Parser

    public nonisolated static func tryParseHTTPRequest(from data: Data) -> TickerHTTPRequest? {
        let delimiter = Data("\r\n\r\n".utf8)
        guard let headerEndRange = data.range(of: delimiter) else {
            return nil
        }

        let headerData = data[data.startIndex..<headerEndRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0])
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let bodyStart = headerEndRange.upperBound
        let availableBody = data[bodyStart...]
        let expectedLength = headers["content-length"].flatMap { Int($0) } ?? 0

        guard availableBody.count >= expectedLength else {
            return nil
        }

        let bodySlice = availableBody.prefix(expectedLength)
        return TickerHTTPRequest(
            method: method,
            path: path,
            headers: headers,
            body: Data(bodySlice)
        )
    }
}

private final class ConnectionBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    var data: Data {
        lock.lock()
        let copy = storage
        lock.unlock()
        return copy
    }

    func append(_ chunk: Data) {
        lock.lock()
        storage.append(chunk)
        lock.unlock()
    }
}
