import Foundation

struct TaskItem: Codable, Identifiable {
    let id: String
    let title: String?
    let prompt: String?
    let status: String?
    let created_at: String?
    let updated_at: String?
}

struct HealthInfo: Codable {
    let ok: Bool
    let pool_size: Int?
    let max_concurrency: Int?
    let model: String?
}

struct AgentPage: Codable {
    let total: Int
    let offset: Int
    let agents: [AgentItem]
}

struct AgentItem: Codable, Identifiable {
    var id: String { name ?? role ?? UUID().uuidString }
    let name: String?
    let role: String?
    let status: String?
}

enum APIError: LocalizedError {
    case invalidURL, server(String), unauthorized
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "رابط الخادم غير صحيح."
        case .server(let message): return message
        case .unauthorized: return "مفتاح الوصول غير صحيح."
        }
    }
}

@MainActor
final class APIClient: ObservableObject {
    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "serverURL") }
    }
    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: "serverKey") }
    }

    init() {
        baseURL = UserDefaults.standard.string(forKey: "serverURL") ?? "http://127.0.0.1:8787"
        apiKey = UserDefaults.standard.string(forKey: "serverKey") ?? ""
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        guard let root = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))),
              let url = URL(string: path, relativeTo: root.appendingPathComponent("")) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty { req.setValue(apiKey, forHTTPHeaderField: "X-Agent-Key") }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(code) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
            throw APIError.server(message)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func health() async throws -> HealthInfo { try await request("/api/health") }
    func tasks() async throws -> [TaskItem] { try await request("/api/tasks?limit=100") }
    func agents() async throws -> AgentPage { try await request("/api/agents?offset=0&limit=100") }

    func submit(_ prompt: String) async throws -> TaskItem {
        let data = try JSONSerialization.data(withJSONObject: ["prompt": prompt])
        return try await request("/api/tasks", method: "POST", body: data)
    }
}
