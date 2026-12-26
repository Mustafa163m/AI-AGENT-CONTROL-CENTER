import Foundation
import Combine
import Security

private enum KeychainSecret {
    private static let service = Bundle.main.bundleIdentifier ?? "com.mustafa163m.agentcontrolcenter"
    private static let account = "agent-control-center-server-key"

    static func load(account: String = "agent-control-center-server-key") -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String, account: String = "agent-control-center-server-key") {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if value.isEmpty {
            SecItemDelete(query as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insertion = query
            attributes.forEach { insertion[$0.key] = $0.value }
            SecItemAdd(insertion as CFDictionary, nil)
        }
    }
}

struct AccountInfo: Decodable {
    let id: String
    let email: String
    let role: String?
}

private struct AccountSessionResponse: Decodable {
    let access_token: String
    let user: AccountInfo
}

private struct AccountRegisterResponse: Decodable {
    let created: Bool
    let user: AccountInfo
}

struct ChatTurn: Codable {
    let role: String
    let content: String
}

struct ChatResponse: Decodable {
    let kind: String
    let reply: String
    let task: TaskItem?
}

struct TaskItem: Codable, Identifiable {
    let id: String
    let title: String?
    let prompt: String?
    let status: String?
    let created_at: String?
    let updated_at: String?
    let result: String?
    let error: String?
    let max_steps: Int?
    let events: [TaskEvent]?
    let steps: [TaskStep]?
}

struct TaskStep: Codable, Identifiable {
    let id: String
    let attempt: Int?
    let ordinal: Int
    let agent_id: String
    let role: String
    let instruction: String
    let tool: String
    let tool_result: String?
    let status: String
    let result: String?
    let error: String?
    let started_at: String?
    let completed_at: String?
}

struct TaskEvent: Codable, Identifiable {
    let id: Int
    let task_id: String?
    let at: String?
    let kind: String
    let detail: String
}

struct HealthFeatures: Codable {
    let chat: Bool?
    let task_orchestration: Bool?
    let web_search: Bool?
    let github: Bool?
    let video_generation: Bool?
}

struct HealthInfo: Codable {
    let ok: Bool
    let pool_size: Int?
    let max_concurrency: Int?
    let model: String?
    let authentication_required: Bool?
    let features: HealthFeatures?
}

struct RuntimeMetrics: Codable {
    let worker_coroutines: Int
    let max_concurrency: Int
    let active_tasks: Int
    let queued_tasks: Int
    let logical_agent_identities: Int
    let worker_kind: String
    let inflight_tasks: Int?
    let max_inflight_tasks: Int?
    let available_task_slots: Int?
    let saturated: Bool?
}

struct RuntimeResponse: Codable {
    let api_version: String
    let runtime: RuntimeMetrics
}

struct AgentPage: Codable {
    let total: Int
    let offset: Int
    let agents: [AgentItem]
}

struct AgentItem: Codable, Identifiable {
    let id: String
    let role: String
    let state: String
}

private struct CancelResponse: Decodable {
    let cancelled: Bool
}

private struct ServerErrorResponse: Decodable {
    let detail: String?
    let message: String?
}

enum APIError: LocalizedError {
    case invalidURL
    case server(String)
    case unauthorized
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "لم تتم إضافة الخادم بعد. بعد تجهيز الخادم، أضف رابطه من الإعدادات لتفعيل المحادثة الذكية والمهام."
        case .server(let message): return message
        case .unauthorized: return "جلسة الدخول منتهية أو مفتاح الوصول غير صحيح. سجّل الدخول مجدداً أو راجع إعدادات الخادم."
        case .decoding: return "وصل رد غير متوقع من الخادم. تأكد من أن إصدار الخادم محدث."
        }
    }
}

@MainActor
final class APIClient: ObservableObject {
    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "serverURL") }
    }
    @Published var apiKey: String {
        didSet { KeychainSecret.save(apiKey) }
    }
    @Published var sessionToken: String {
        didSet { KeychainSecret.save(sessionToken, account: "agent-control-center-account-session") }
    }
    @Published private(set) var accountEmail: String?

    @Published private(set) var isConnected = false
    @Published private(set) var lastChecked: Date?
    @Published private(set) var healthInfo: HealthInfo?

    init() {
        baseURL = UserDefaults.standard.string(forKey: "serverURL") ?? ""
        let legacyKey = UserDefaults.standard.string(forKey: "serverKey") ?? ""
        apiKey = KeychainSecret.load() ?? legacyKey
        sessionToken = KeychainSecret.load(account: "agent-control-center-account-session") ?? ""
        accountEmail = UserDefaults.standard.string(forKey: "accountEmail")
        if !legacyKey.isEmpty {
            KeychainSecret.save(apiKey)
            UserDefaults.standard.removeObject(forKey: "serverKey")
        }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        let rootString = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root = URL(string: rootString),
              var components = URLComponents(url: root, resolvingAgainstBaseURL: false),
              let endpoint = URLComponents(string: path) else {
            throw APIError.invalidURL
        }

        let prefix = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = prefix + endpoint.path
        components.queryItems = endpoint.queryItems
        guard let url = components.url else { throw APIError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = method
        // The chat route performs an upstream model request that may take up to
        // 90 seconds; keep the client alive long enough to receive its response.
        req.timeoutInterval = path == "/api/chat" ? 120 : 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let activeKey = sessionToken.isEmpty ? apiKey : sessionToken
        if !activeKey.isEmpty { req.setValue(activeKey, forHTTPHeaderField: "X-Agent-Key") }
        req.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(code) else {
            let decoded = try? JSONDecoder().decode(ServerErrorResponse.self, from: data)
            let message = decoded?.detail ?? decoded?.message
                ?? String(data: data, encoding: .utf8)
                ?? "HTTP \(code)"
            throw APIError.server(message)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw APIError.decoding }
    }

    func restoreSession() async {
        guard !sessionToken.isEmpty else { return }
        do {
            let account: AccountInfo = try await request("/api/auth/me")
            accountEmail = account.email
            UserDefaults.standard.set(account.email, forKey: "accountEmail")
        } catch APIError.unauthorized {
            clearLocalSession()
        } catch {
            // A temporary network failure must not erase a valid saved session.
        }
    }

    private func clearLocalSession() {
        sessionToken = ""
        accountEmail = nil
        UserDefaults.standard.removeObject(forKey: "accountEmail")
    }
    func registerAccount(email: String, password: String) async throws {
        let payload = ["email": email, "password": password]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let _: AccountRegisterResponse = try await request("/api/auth/register", method: "POST", body: data)
    }

    func loginAccount(email: String, password: String) async throws {
        let payload = ["email": email, "password": password]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let response: AccountSessionResponse = try await request("/api/auth/login", method: "POST", body: data)
        sessionToken = response.access_token
        accountEmail = response.user.email
        UserDefaults.standard.set(response.user.email, forKey: "accountEmail")
    }

    func logoutAccount() async throws {
        do {
            let _: [String: Bool] = try await request("/api/auth/logout", method: "POST")
        } catch APIError.unauthorized {
            clearLocalSession()
            return
        }
        clearLocalSession()
    }

    func health() async throws -> HealthInfo {
        let value: HealthInfo = try await request("/api/health")
        isConnected = value.ok
        healthInfo = value
        lastChecked = Date()
        return value
    }

    func runtime() async throws -> RuntimeResponse {
        try await request("/api/runtime")
    }

    func tasks() async throws -> [TaskItem] {
        try await request("/api/tasks?limit=100")
    }

    func task(_ id: String) async throws -> TaskItem {
        let safeID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request("/api/tasks/\(safeID)")
    }

    func agents(offset: Int = 0, limit: Int = 100) async throws -> AgentPage {
        try await request("/api/agents?offset=\(max(0, offset))&limit=\(min(100, max(1, limit)))")
    }

    func chat(_ message: String, history: [ChatTurn]) async throws -> ChatResponse {
        let payload: [String: Any] = [
            "message": message,
            "history": history.map { ["role": $0.role, "content": String($0.content.prefix(6000))] },
            "max_steps": 8
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try await request("/api/chat", method: "POST", body: data)
    }

    func submit(_ prompt: String, title: String, maxSteps: Int) async throws -> TaskItem {
        let payload: [String: Any] = [
            "prompt": prompt,
            "title": title,
            "max_steps": max(1, min(20, maxSteps))
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try await request("/api/tasks", method: "POST", body: data)
    }

    func retry(_ id: String) async throws -> TaskItem {
        let safeID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request("/api/tasks/\(safeID)/retry", method: "POST")
    }

    func cancel(_ id: String) async throws {
        let safeID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let _: CancelResponse = try await request("/api/tasks/\(safeID)/cancel", method: "POST")
    }
}
