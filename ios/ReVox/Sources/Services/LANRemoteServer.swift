import CryptoKit
import Darwin
import Foundation
import Network
import UIKit

@MainActor
public final class LANRemoteServer: ObservableObject {
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var lanAddress: String = "127.0.0.1"
    @Published public private(set) var port: UInt16 = 8421
    @Published public private(set) var connectedWebSocketCount: Int = 0
    @Published public private(set) var pairedRemoteCount: Int = 0
    @Published public var requirePasskeyApproval: Bool = true
    @Published public var requirePin: Bool = false
    @Published public var pairingPin: String = String(format: "%04d", Int.random(in: 1000...9999))
    @Published public private(set) var lastEvent: String = "Server idle"

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "revox.lan.server", qos: .utility)
    private var wsClients: [ObjectIdentifier: NWConnection] = [:]
    private var authorizedSessionTokens: Set<String> = []

    public var snapshotProvider: (() -> RecorderStateSnapshot)?
    public var sessionsProvider: (() -> [RecordingSession])?
    public var peopleProvider: (() -> [VoicePerson])?
    public var placesProvider: (() -> [PlaceCluster])?
    public var searchProvider: ((String) -> [[String: Any]])?
    public var onAuthorizePasskeyPairing: ((String) async -> Bool)?
    public var onRenamePerson: ((String, String) -> Void)?
    public var onStartRecording: ((String?, String?, Bool?) async -> Void)?
    public var onStopRecording: (() -> RecordingSession?)?
    public var onPauseRecording: (() -> Void)?
    public var onResumeRecording: (() -> Void)?
    public var onSetStealth: ((Bool) -> Void)?
    public var onSeek: ((String?, Double) -> Void)?
    public var onAddBookmark: ((String?, Double, String) -> BookmarkMarker?)?
    public var onSetPasskeyProtection: ((String, Bool) -> Void)?
    public var isSessionLockedProvider: ((RecordingSession) -> Bool)?

    public var endpointURLString: String {
        "http://\(lanAddress):\(port)"
    }

    public func start(port: UInt16 = 8421) {
        stop()
        self.port = port
        self.lanAddress = Self.discoverWiFiIPAddress() ?? "127.0.0.1"

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let nwPort = NWEndpoint.Port(rawValue: port) ?? 8421
            let listener = try NWListener(using: params, on: nwPort)
            listener.service = NWListener.Service(name: UIDevice.current.name, type: "_revox._tcp")

            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastEvent = "Advertising _revox._tcp on \(self.endpointURLString)"
                    case .failed(let error):
                        self.isRunning = false
                        self.lastEvent = "Listener failed: \(error.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor [weak self] in
                    self?.handleIncomingConnection(connection)
                }
            }

            listener.start(queue: queue)
            self.listener = listener
        } catch {
            isRunning = false
            lastEvent = "Failed to bind port \(port): \(error.localizedDescription)"
        }
    }

    public func revokePairedRemotes() {
        authorizedSessionTokens.removeAll()
        pairedRemoteCount = 0
        for (_, conn) in wsClients {
            conn.cancel()
        }
        wsClients.removeAll()
        connectedWebSocketCount = 0
        lastEvent = "Revoked all paired remotes"
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        for (_, conn) in wsClients {
            conn.cancel()
        }
        wsClients.removeAll()
        authorizedSessionTokens.removeAll()
        pairedRemoteCount = 0
        connectedWebSocketCount = 0
        isRunning = false
        lastEvent = "LAN server stopped"
    }

    public func broadcastSnapshot() {
        guard !wsClients.isEmpty, let snapshot = snapshotProvider?(),
              let jsonData = try? JSONEncoder.revox.encode(snapshot) else { return }
        let frame = Self.encodeWebSocketTextFrame(jsonData)
        for (id, conn) in wsClients {
            conn.send(content: frame, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    Task { @MainActor [weak self] in
                        self?.wsClients.removeValue(forKey: id)
                        self?.connectedWebSocketCount = self?.wsClients.count ?? 0
                    }
                }
            })
        }
    }

    // MARK: - Connection Handling

    private func handleIncomingConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self, let data, !data.isEmpty, error == nil else {
                connection.cancel()
                return
            }
            Task { @MainActor in
                await self.routeHTTPRequest(rawData: data, connection: connection)
            }
        }
    }

    private func routeHTTPRequest(rawData: Data, connection: NWConnection) async {
        guard let rawText = String(data: rawData, encoding: .utf8) else {
            sendHTTP(connection: connection, status: "400 Bad Request", body: Data("{\"error\":\"invalid encoding\"}".utf8))
            return
        }

        let parts = rawText.components(separatedBy: "\r\n\r\n")
        let headerBlock = parts.first ?? ""
        let bodyString = parts.dropFirst().joined(separator: "\r\n\r\n")
        let headerLines = headerBlock.components(separatedBy: "\r\n")
        guard let requestLine = headerLines.first else {
            connection.cancel()
            return
        }

        let tokens = requestLine.split(separator: " ")
        guard tokens.count >= 2 else {
            connection.cancel()
            return
        }
        let method = String(tokens[0])
        let fullTarget = String(tokens[1])
        let targetComponents = fullTarget.split(separator: "?", maxSplits: 1)
        let path = String(targetComponents[0])
        let query = targetComponents.count > 1 ? String(targetComponents[1]) : ""

        var headers: [String: String] = [:]
        for line in headerLines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        // Handle CORS preflight
        if method == "OPTIONS" {
            sendHTTP(connection: connection, status: "204 No Content", body: Data())
            return
        }

        let jsonBody = (try? JSONSerialization.jsonObject(with: Data(bodyString.utf8))) as? [String: Any] ?? [:]

        // Discovery & Passkey pairing endpoints do not require an existing session token
        if method == "GET", path == "/api/pair/info" {
            let info: [String: Any] = [
                "deviceName": UIDevice.current.name,
                "requiresPasskey": requirePasskeyApproval,
                "requiresPin": requirePin
            ]
            let data = (try? JSONSerialization.data(withJSONObject: info)) ?? Data("{}".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)
            return
        }

        if method == "POST", path == "/api/pair/passkey" {
            let clientLabel = (jsonBody["clientLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = (clientLabel?.isEmpty == false) ? clientLabel! : "ReVox Webapp Remote"

            // Security fix: if Passkey approval is disabled while PIN-only mode is active,
            // never mint an unauthenticated session token!
            if !requirePasskeyApproval && requirePin {
                sendHTTP(
                    connection: connection,
                    status: "403 Forbidden",
                    body: Data("{\"ok\":false,\"error\":\"Passkey pairing is disabled on iOS while PIN-only mode is active.\"}".utf8)
                )
                return
            }

            if requirePasskeyApproval {
                let approved = await onAuthorizePasskeyPairing?(label) ?? false
                guard approved else {
                    lastEvent = "Denied Passkey pairing for \(label)"
                    sendHTTP(
                        connection: connection,
                        status: "403 Forbidden",
                        body: Data("{\"ok\":false,\"error\":\"Passkey authorization was declined on iOS device.\"}".utf8)
                    )
                    return
                }
            }

            let sessionToken = Self.generateSessionToken()
            authorizedSessionTokens.insert(sessionToken)
            pairedRemoteCount = authorizedSessionTokens.count
            lastEvent = "Authorized \(label) via Passkey"
            let payload: [String: Any] = [
                "ok": true,
                "token": sessionToken,
                "authMethod": "passkey",
                "deviceName": UIDevice.current.name
            ]
            let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{\"ok\":true}".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)
            return
        }

        // Extract presented token from header or query string (?token=...)
        let providedToken = Self.extractAuthToken(headers: headers, query: query)
        let isAuthorized: Bool
        if !requirePasskeyApproval && !requirePin {
            isAuthorized = true
        } else if !providedToken.isEmpty && authorizedSessionTokens.contains(providedToken) {
            isAuthorized = true
        } else if requirePin && !providedToken.isEmpty && providedToken == pairingPin {
            isAuthorized = true
        } else {
            isAuthorized = false
        }

        // WebSocket upgrade at /ws (enforces the same Passkey / optional PIN check)
        if path == "/ws",
           headers["upgrade"]?.lowercased() == "websocket",
           let wsKey = headers["sec-websocket-key"] {
            if !isAuthorized {
                sendHTTP(connection: connection, status: "401 Unauthorized", body: Data("{\"error\":\"Passkey authorization required\",\"requiresPasskey\":true}".utf8))
                return
            }
            upgradeToWebSocket(connection: connection, key: wsKey)
            return
        }

        if !isAuthorized {
            let errPayload: [String: Any] = [
                "error": requirePasskeyApproval
                    ? "Passkey authorization required. Pair via /api/pair/passkey without needing a PIN."
                    : "Invalid X-ReVox-Token PIN",
                "requiresPasskey": requirePasskeyApproval,
                "requiresPin": requirePin
            ]
            let data = (try? JSONSerialization.data(withJSONObject: errPayload)) ?? Data("{\"error\":\"Unauthorized\"}".utf8)
            sendHTTP(connection: connection, status: "401 Unauthorized", body: data)
            return
        }

        switch (method, path) {
        case ("GET", "/api/status"):
            if let snapshot = snapshotProvider?(), let data = try? JSONEncoder.revox.encode(snapshot) {
                sendHTTP(connection: connection, status: "200 OK", body: data)
            } else {
                sendHTTP(connection: connection, status: "500 Internal Server Error", body: Data("{\"error\":\"no status\"}".utf8))
            }

        case ("GET", "/api/recordings"):
            let list = (sessionsProvider?() ?? []).map { session -> RecordingSession in
                if isSessionLockedProvider?(session) == true {
                    var redacted = session
                    redacted.transcript = []
                    return redacted
                }
                return session
            }
            let data = (try? JSONEncoder.revox.encode(list)) ?? Data("[]".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)

        case ("GET", _) where path.hasPrefix("/api/recordings/"):
            let id = String(path.dropFirst("/api/recordings/".count))
            if let found = sessionsProvider?().first(where: { $0.id == id }) {
                if isSessionLockedProvider?(found) == true {
                    sendHTTP(connection: connection, status: "423 Locked", body: Data("{\"locked\":true,\"requiresPasskey\":true,\"error\":\"Passkey authorization required to access this recording.\"}".utf8))
                } else if let data = try? JSONEncoder.revox.encode(found) {
                    sendHTTP(connection: connection, status: "200 OK", body: data)
                }
            } else {
                sendHTTP(connection: connection, status: "404 Not Found", body: Data("{\"error\":\"Session not found\"}".utf8))
            }

        case ("POST", "/api/passkey"):
            let sid = (jsonBody["sessionId"] as? String) ?? ""
            let enabled = (jsonBody["enabled"] as? Bool) ?? true
            if !sid.isEmpty {
                onSetPasskeyProtection?(sid, enabled)
                lastEvent = enabled ? "Enabled Passkey lock for session" : "Updated Passkey lock"
            }
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"sessionId\":\"\(sid)\",\"isPasskeyProtected\":\(enabled)}".utf8))

        case ("GET", "/api/people"):
            let list = peopleProvider?() ?? []
            let data = (try? JSONEncoder.revox.encode(list)) ?? Data("[]".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)

        case ("GET", "/api/places"):
            let list = placesProvider?() ?? []
            let data = (try? JSONEncoder.revox.encode(list)) ?? Data("[]".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)

        case ("POST", "/api/people/rename"):
            let pid = (jsonBody["personId"] as? String) ?? ""
            let name = (jsonBody["name"] as? String) ?? ""
            if !pid.isEmpty && !name.isEmpty {
                onRenamePerson?(pid, name)
                lastEvent = "Renamed \(pid) to \(name)"
            }
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true}".utf8))

        case ("GET", "/api/search"):
            let q = Self.queryValue(named: "q", from: query) ?? ""
            let matches = searchProvider?(q) ?? []
            let payload: [String: Any] = ["query": q, "count": matches.count, "matches": matches]
            let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
            sendHTTP(connection: connection, status: "200 OK", body: data)

        case ("POST", "/api/record/start"):
            let title = jsonBody["title"] as? String
            let locale = jsonBody["locale"] as? String
            let stealth = jsonBody["stealth"] as? Bool
            await onStartRecording?(title, locale, stealth)
            lastEvent = "Remote started recording"
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"action\":\"start\"}".utf8))

        case ("POST", "/api/record/stop"):
            let saved = onStopRecording?()
            lastEvent = "Remote stopped recording"
            if let saved, let data = try? JSONEncoder.revox.encode(saved) {
                sendHTTP(connection: connection, status: "200 OK", body: data)
            } else {
                sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"action\":\"stop\"}".utf8))
            }

        case ("POST", "/api/record/pause"):
            onPauseRecording?()
            lastEvent = "Remote paused recording"
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"action\":\"pause\"}".utf8))

        case ("POST", "/api/record/resume"):
            onResumeRecording?()
            lastEvent = "Remote resumed recording"
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"action\":\"resume\"}".utf8))

        case ("POST", "/api/stealth"):
            let enabled = (jsonBody["enabled"] as? Bool) ?? true
            onSetStealth?(enabled)
            lastEvent = enabled ? "Remote enabled dark-screen stealth" : "Remote disabled dark-screen stealth"
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"stealth\":\(enabled)}".utf8))

        case ("POST", "/api/seek"):
            let sid = jsonBody["sessionId"] as? String
            let time = (jsonBody["time"] as? Double) ?? 0
            onSeek?(sid, time)
            sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true,\"time\":\(time)}".utf8))

        case ("POST", "/api/bookmark"):
            let sid = jsonBody["sessionId"] as? String
            let time = (jsonBody["time"] as? Double) ?? 0
            let note = (jsonBody["note"] as? String) ?? "Remote bookmark"
            if let marker = onAddBookmark?(sid, time, note),
               let data = try? JSONEncoder.revox.encode(marker) {
                sendHTTP(connection: connection, status: "200 OK", body: data)
            } else {
                sendHTTP(connection: connection, status: "200 OK", body: Data("{\"ok\":true}".utf8))
            }

        default:
            sendHTTP(connection: connection, status: "404 Not Found", body: Data("{\"error\":\"Unknown route\"}".utf8))
        }
    }

    private func upgradeToWebSocket(connection: NWConnection, key: String) {
        let magic = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(magic.utf8))
        let accept = Data(digest).base64EncodedString()

        let response = [
            "HTTP/1.1 101 Switching Protocols",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Accept: \(accept)",
            "",
            ""
        ].joined(separator: "\r\n")

        let id = ObjectIdentifier(connection)
        wsClients[id] = connection
        connectedWebSocketCount = wsClients.count
        lastEvent = "Webapp Remote connected (\(connectedWebSocketCount) live)"

        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.broadcastSnapshot()
                self?.keepWebSocketAlive(connection: connection, id: id)
            }
        })
    }

    private func keepWebSocketAlive(connection: NWConnection, id: ObjectIdentifier) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            if isComplete || error != nil || (data?.first == 0x88) {
                connection.cancel()
                Task { @MainActor [weak self] in
                    self?.wsClients.removeValue(forKey: id)
                    self?.connectedWebSocketCount = self?.wsClients.count ?? 0
                }
                return
            }
            Task { @MainActor [weak self] in
                self?.keepWebSocketAlive(connection: connection, id: id)
            }
        }
    }

    private func sendHTTP(connection: NWConnection, status: String, body: Data) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        header += "Access-Control-Allow-Headers: Content-Type, X-ReVox-Token, Authorization\r\n"
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func encodeWebSocketTextFrame(_ payload: Data) -> Data {
        var frame = Data([0x81])
        let len = payload.count
        if len < 126 {
            frame.append(UInt8(len))
        } else if len <= Int(UInt16.max) {
            frame.append(126)
            var be = UInt16(len).bigEndian
            frame.append(Data(bytes: &be, count: 2))
        } else {
            frame.append(127)
            var be = UInt64(len).bigEndian
            frame.append(Data(bytes: &be, count: 8))
        }
        frame.append(payload)
        return frame
    }

    private static func generateSessionToken() -> String {
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func extractAuthToken(headers: [String: String], query: String) -> String {
        if let token = headers["x-revox-token"], !token.isEmpty {
            return token
        }
        if let auth = headers["authorization"], auth.lowercased().hasPrefix("bearer ") {
            return String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        if let qToken = queryValue(named: "token", from: query), !qToken.isEmpty {
            return qToken
        }
        return ""
    }

    private static func queryValue(named name: String, from query: String) -> String? {
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 && String(kv[0]) == name {
                return String(kv[1]).removingPercentEncoding
            }
        }
        return nil
    }

    private static func discoverWiFiIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                        address = ip
                        if name == "en0" { break }
                    }
                }
            }
        }
        return address
    }
}
