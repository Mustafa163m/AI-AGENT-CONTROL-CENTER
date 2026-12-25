import SwiftUI

struct RootView: View {
    @StateObject private var api = APIClient()
    var body: some View {
        TabView {
            DashboardView().environmentObject(api)
                .tabItem { Label("الرئيسية", systemImage: "gauge.with.dots.needle.50") }
            TasksView().environmentObject(api)
                .tabItem { Label("المهام", systemImage: "list.bullet.rectangle") }
            AgentsView().environmentObject(api)
                .tabItem { Label("الوكلاء", systemImage: "person.3") }
            SettingsView().environmentObject(api)
                .tabItem { Label("الإعدادات", systemImage: "gear") }
        }
        .tint(.cyan)
    }
}

struct DashboardView: View {
    @EnvironmentObject var api: APIClient
    @State private var health: HealthInfo?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section("حالة النظام") {
                    LabeledContent("الاتصال", value: health?.ok == true ? "متصل" : "غير متصل")
                    LabeledContent("حجم مجموعة الوكلاء", value: health?.pool_size.map(String.init) ?? "—")
                    LabeledContent("التزامن الأقصى", value: health?.max_concurrency.map(String.init) ?? "—")
                    LabeledContent("النموذج", value: health?.model ?? "—")
                }
                if let error { Text(error).foregroundStyle(.red) }
                Button("تحديث الحالة") { Task { await refresh() } }
            }
            .navigationTitle("Agent Center")
            .task { await refresh() }
        }
    }
    private func refresh() async {
        do { health = try await api.health(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct TasksView: View {
    @EnvironmentObject var api: APIClient
    @State private var tasks: [TaskItem] = []
    @State private var prompt = ""
    @State private var error: String?
    @State private var sending = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("مهمة جديدة").font(.headline)
                    TextEditor(text: $prompt).frame(minHeight: 105)
                        .scrollContentBackground(.hidden)
                        .padding(8).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack { if sending { ProgressView() }; Text("إرسال المهمة") }
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                }.padding()
                List(tasks) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title ?? item.prompt ?? "مهمة").font(.headline)
                        Text("الحالة: \(item.status ?? "غير معروفة")").font(.caption).foregroundStyle(.secondary)
                        Text(item.id).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .refreshable { await load() }
            }
            .navigationTitle("المهام")
            .toolbar { Button("تحديث") { Task { await load() } } }
            .task { await load() }
        }
    }
    private func load() async {
        do { tasks = try await api.tasks(); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func submit() async {
        sending = true
        defer { sending = false }
        do {
            _ = try await api.submit(prompt)
            prompt = ""
            await load()
        } catch { error = error.localizedDescription }
    }
}

struct AgentsView: View {
    @EnvironmentObject var api: APIClient
    @State private var page: AgentPage?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if let page {
                    Section("إجمالي الهويات المنطقية: \(page.total)") {
                        ForEach(page.agents) { agent in
                            VStack(alignment: .leading) {
                                Text(agent.name ?? agent.role ?? "Specialist")
                                Text(agent.status ?? "جاهز").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("الوكلاء")
            .refreshable { await load() }
            .task { await load() }
        }
    }
    private func load() async {
        do { page = try await api.agents(); error = nil }
        catch { error = error.localizedDescription }
    }
}

struct SettingsView: View {
    @EnvironmentObject var api: APIClient
    var body: some View {
        NavigationStack {
            Form {
                Section("الخادم") {
                    TextField("عنوان الخادم، مثال https://your-host", text: $api.baseURL)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    SecureField("مفتاح API (اختياري)", text: $api.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section {
                    Text("يجب تشغيل خادم Agent Control Center وإتاحته عبر عنوان يمكن للآيفون الوصول إليه. لا تضع مفتاح OpenRouter هنا؛ هذا الحقل مخصص فقط لـ AGENT_API_KEY.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("الإعدادات")
        }
    }
}
