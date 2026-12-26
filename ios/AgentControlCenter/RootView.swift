import SwiftUI

private enum CenterStyle {
    static let background = Color(hex: 0x080D18)
    static let panel = Color(hex: 0x121B2B)
    static let panelLight = Color(hex: 0x19263A)
    static var cyan: Color { Color(hex: UserDefaults.standard.integer(forKey: "appearance.accent") == 1 ? 0xA78BFA : UserDefaults.standard.integer(forKey: "appearance.accent") == 2 ? 0x55D6A6 : UserDefaults.standard.integer(forKey: "appearance.accent") == 3 ? 0xF5B86A : 0x56D8E8) }
    static let blue = Color(hex: 0x668BFF)
    static let purple = Color(hex: 0xA78BFA)
    static let green = Color(hex: 0x55D6A6)
    static let orange = Color(hex: 0xF5B86A)
    static let muted = Color(hex: 0x8795AB)
}

private extension Color {
    init(hex: UInt) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

private enum AppTab: String, CaseIterable {
    case chat = "المساعد"
    case overview = "الرئيسية"
    case tasks = "المهام"
    case agents = "الوكلاء"
    case settings = "الإعدادات"

    var icon: String {
        switch self {
        case .chat: return "sparkles"
        case .overview: return "square.grid.2x2.fill"
        case .tasks: return "checklist"
        case .agents: return "point.3.connected.trianglepath.dotted"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct RootView: View {
    @StateObject private var api = APIClient()
    @State private var selectedTab: AppTab = .chat
    @AppStorage("appearance.mode") private var appearanceMode = "dark"
    @AppStorage("appearance.accent") private var accentChoice = 0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x101B30), CenterStyle.background, Color(hex: 0x080B13)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Group {
                switch selectedTab {
                case .chat:
                    ChatView()
                case .overview:
                    DashboardView(onShowTasks: { selectedTab = .tasks })
                case .tasks:
                    TasksView()
                case .agents:
                    AgentsView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomNavigationBar(selection: $selectedTab)
        }
        .environmentObject(api)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(appearanceMode == "system" ? nil : (appearanceMode == "light" ? .light : .dark))
        .tint(CenterStyle.cyan)
        .task { await api.restoreSession() }
    }
}

private struct BottomNavigationBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 7) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 22)
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(selection == tab ? CenterStyle.cyan : CenterStyle.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background {
                        if selection == tab {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(CenterStyle.cyan.opacity(0.10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(CenterStyle.cyan.opacity(0.18), lineWidth: 1)
                                }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .padding(.top, 10)
        .padding(.bottom, 5)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }
}

private struct ScreenHeader: View {
    let eyebrow: String
    let title: String
    var trailing: (() -> Void)? = nil
    var trailingIcon = "arrow.clockwise"

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(2.2)
                    .foregroundStyle(CenterStyle.cyan)
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            Spacer()
            if let trailing {
                Button(action: trailing) {
                    Image(systemName: trailingIcon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 17)
    }
}

private struct Panel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private var panelPadding: CGFloat {
        UserDefaults.standard.string(forKey: "appearance.density") == "compact" ? 12 : 16
    }

    private var panelRadius: CGFloat {
        UserDefaults.standard.string(forKey: "appearance.density") == "compact" ? 18 : 22
    }

    var body: some View {
        content
            .padding(panelPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: panelRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [CenterStyle.panelLight.opacity(0.82), CenterStyle.panel.opacity(0.92)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                             .stroke(Color.white.opacity(0.075), lineWidth: 1)
                    }
            }
    }
}

private struct SectionHeading: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            Text(title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CenterStyle.muted)
            }
        }
        .padding(.horizontal, 2)
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
                .shadow(color: color.opacity(0.8), radius: 5)
            Text(text)
                .font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color.opacity(0.11), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 1))
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let icon: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                Spacer()
                Circle().fill(accent.opacity(0.5)).frame(width: 5, height: 5)
            }
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CenterStyle.muted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }
}

private func statusColor(_ status: String?) -> Color {
    switch (status ?? "").lowercased() {
    case "completed": return CenterStyle.green
    case "running": return CenterStyle.cyan
    case "queued", "planned": return CenterStyle.orange
    case "completed_with_warning", "interrupted": return CenterStyle.orange
    case "failed", "cancelled": return Color(hex: 0xFF788A)
    default: return CenterStyle.muted
    }
}

private func statusLabel(_ status: String?) -> String {
    switch (status ?? "").lowercased() {
    case "completed": return "مكتملة"
    case "running": return "قيد التنفيذ"
    case "queued", "planned": return "بالانتظار"
    case "completed_with_warning": return "مكتملة بتحذير"
    case "interrupted": return "توقفت بسبب إعادة التشغيل"
    case "failed": return "فشلت"
    case "cancelled": return "ملغاة"
    default: return "غير معروفة"
    }
}

private struct TaskRow: View {
    let item: TaskItem

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(statusColor(item.status).opacity(0.13))
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: item.status == "completed" ? "checkmark" : "text.alignright")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(statusColor(item.status))
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title ?? item.prompt ?? "مهمة جديدة")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(item.id.prefix(8).uppercased())
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(CenterStyle.muted)
            }
            Spacer(minLength: 5)
            StatusPill(text: statusLabel(item.status), color: statusColor(item.status))
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

private struct DashboardView: View {
    @EnvironmentObject private var api: APIClient
    let onShowTasks: () -> Void
    @State private var health: HealthInfo?
    @State private var runtime: RuntimeMetrics?
    @State private var tasks: [TaskItem] = []
    @State private var error: String?
    @State private var loading = false

    private var completedCount: Int { tasks.filter { $0.status == "completed" }.count }
    private var activeCount: Int { tasks.filter { $0.status == "running" || $0.status == "queued" }.count }
    private var capacityLabel: String {
        guard let runtime, let available = runtime.available_task_slots,
              let maximum = runtime.max_inflight_tasks else { return "—" }
        return "\(available)/\(maximum)"
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 21) {
                    ScreenHeader(
                        eyebrow: "AGENT CONTROL CENTER",
                        title: "مركز القيادة",
                        trailing: { Task { await refresh() } }
                    )

                    heroPanel

                    HStack(spacing: 10) {
                        MetricTile(title: "عمال التنفيذ الفعليون", value: runtime?.worker_coroutines.formatted() ?? "—", icon: "person.3.fill", accent: CenterStyle.purple)
                        MetricTile(title: "حد التزامن", value: runtime?.max_concurrency.formatted() ?? "—", icon: "waveform.path", accent: CenterStyle.cyan)
                        MetricTile(title: "المهام المكتملة", value: completedCount.formatted(), icon: "checkmark.circle.fill", accent: CenterStyle.green)
                    }
                    .padding(.horizontal, 20)

                    HStack(spacing: 10) {
                        MetricTile(title: "مهام نشطة", value: runtime?.active_tasks.formatted() ?? activeCount.formatted(), icon: "bolt.fill", accent: CenterStyle.orange)
                        MetricTile(title: "في قائمة الانتظار", value: runtime?.queued_tasks.formatted() ?? "—", icon: "hourglass", accent: CenterStyle.blue)
                    }
                    .padding(.horizontal, 20)

                    HStack(spacing: 10) {
                        MetricTile(title: "إجمالي المهام المحمّلة", value: runtime?.inflight_tasks?.formatted() ?? "—", icon: "square.stack.3d.up", accent: CenterStyle.cyan)
                        MetricTile(title: "السعة المتاحة / القصوى", value: capacityLabel, icon: "gauge", accent: runtime?.saturated == true ? CenterStyle.orange : CenterStyle.green)
                    }
                    .padding(.horizontal, 20)

                    HStack {
                        SectionHeading(title: "أحدث المهام", detail: "آخر 100 مهمة")
                        Button("عرض الكل") { onShowTasks() }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(CenterStyle.cyan)
                    }
                    .padding(.horizontal, 20)

                    if tasks.isEmpty && !loading {
                        Panel {
                            VStack(spacing: 10) {
                                Image(systemName: "tray")
                                    .font(.system(size: 28))
                                    .foregroundStyle(CenterStyle.muted)
                                Text("ماكو مهام لحد الآن")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("أنشئ أول مهمة من تبويب المهام.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(CenterStyle.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .padding(.horizontal, 20)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(tasks.prefix(5))) { item in
                                TaskRow(item: item)
                                if item.id != tasks.prefix(5).last?.id {
                                    Divider().overlay(Color.white.opacity(0.06))
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    if let error {
                        Text(error).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795))
                            .padding(.horizontal, 20)
                    }
                    Text("آخر تحديث: \(api.lastChecked.map { $0.formatted(date: .omitted, time: .shortened) } ?? "—")")
                        .font(.system(size: 10))
                        .foregroundStyle(CenterStyle.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, 18)
                }
            }
            .refreshable { await refresh() }
            .task {
                await refresh()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    if !Task.isCancelled { await refresh() }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var heroPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("حالة المنظومة")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.70))
                        Text(health?.ok == true ? "كل الأنظمة جاهزة" : "بانتظار الاتصال")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    ZStack {
                        Circle().fill((health?.ok == true ? CenterStyle.green : CenterStyle.orange).opacity(0.12)).frame(width: 52, height: 52)
                        Circle().stroke((health?.ok == true ? CenterStyle.green : CenterStyle.orange).opacity(0.35), lineWidth: 1).frame(width: 52, height: 52)
                        Image(systemName: health?.ok == true ? "checkmark.shield.fill" : "bolt.horizontal.circle")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(health?.ok == true ? CenterStyle.green : CenterStyle.orange)
                    }
                }
                HStack {
                    StatusPill(text: health?.ok == true ? "متصل بالخادم" : "غير متصل", color: health?.ok == true ? CenterStyle.green : CenterStyle.orange)
                    Spacer()
                    Text(health?.model ?? "لم يتم تحديد النموذج")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                }
                Button(action: onShowTasks) {
                    HStack(spacing: 9) {
                        Image(systemName: "plus")
                        Text("إنشاء مهمة جديدة")
                        Spacer()
                        Image(systemName: "arrow.left")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(hex: 0x08121D))
                    .padding(.horizontal, 16)
                    .frame(height: 47)
                    .background(LinearGradient(colors: [CenterStyle.cyan, Color(hex: 0x7DE5DB)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        async let healthRequest = api.health()
        async let tasksRequest = api.tasks()
        async let runtimeRequest = api.runtime()
        do {
            let (newHealth, newTasks, newRuntime) = try await (healthRequest, tasksRequest, runtimeRequest)
            health = newHealth
            tasks = newTasks
            runtime = newRuntime.runtime
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct TasksView: View {
    @EnvironmentObject private var api: APIClient
    @State private var tasks: [TaskItem] = []
    @State private var search = ""
    @State private var filter = "الكل"
    @State private var showComposer = false
    @State private var selectedTask: TaskItem?
    @State private var error: String?
    @State private var loading = false

    private let filters = ["الكل", "بالانتظار", "قيد التنفيذ", "مكتملة", "فشلت"]

    private var filteredTasks: [TaskItem] {
        tasks.filter { item in
            let matchesSearch = search.isEmpty ||
                (item.title ?? "").localizedCaseInsensitiveContains(search) ||
                (item.prompt ?? "").localizedCaseInsensitiveContains(search) ||
                item.id.localizedCaseInsensitiveContains(search)
            let matchesFilter: Bool
            switch filter {
            case "بالانتظار": matchesFilter = item.status == "queued"
            case "قيد التنفيذ": matchesFilter = item.status == "running"
            case "مكتملة": matchesFilter = item.status == "completed"
            case "فشلت": matchesFilter = item.status == "failed" || item.status == "cancelled"
            default: matchesFilter = true
            }
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(eyebrow: "WORKFLOW MONITOR", title: "إدارة المهام", trailing: { Task { await load() } })

                    Button { showComposer = true } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 22))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("أطلق مهمة جديدة").font(.system(size: 14, weight: .bold))
                                Text("اكتب المطلوب ودع المنسّق يوزّع الخطوات").font(.system(size: 10, weight: .medium)).opacity(0.75)
                            }
                            Spacer()
                            Image(systemName: "arrow.left").font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(Color(hex: 0x07131D))
                        .padding(15)
                        .background(LinearGradient(colors: [CenterStyle.cyan, Color(hex: 0x82E4CF)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)

                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(CenterStyle.muted)
                        TextField("ابحث بالعنوان أو رقم المهمة", text: $search)
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                    }
                    .padding(13)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.07), lineWidth: 1))
                    .padding(.horizontal, 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filters, id: \.self) { value in
                                Button { withAnimation(.easeInOut(duration: 0.18)) { filter = value } } label: {
                                    Text(value)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(filter == value ? Color(hex: 0x07131D) : CenterStyle.muted)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(filter == value ? CenterStyle.cyan : Color.white.opacity(0.055), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    HStack {
                        SectionHeading(title: "سجل التنفيذ", detail: "\(filteredTasks.count) مهمة")
                        Spacer()
                        if loading { ProgressView().tint(CenterStyle.cyan).scaleEffect(0.8) }
                    }
                    .padding(.horizontal, 20)

                    if filteredTasks.isEmpty {
                        Panel {
                            VStack(spacing: 10) {
                                Image(systemName: search.isEmpty ? "tray" : "magnifyingglass")
                                    .font(.system(size: 28)).foregroundStyle(CenterStyle.muted)
                                Text(search.isEmpty ? "ماكو مهام بهذا التصنيف" : "ما لقينا نتائج")
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                Text("اسحب للأسفل حتى تحدّث القائمة.")
                                    .font(.system(size: 11)).foregroundStyle(CenterStyle.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                        }
                        .padding(.horizontal, 20)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(filteredTasks) { item in
                                Button { selectedTask = item } label: {
                                    TaskRow(item: item)
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 16)
                                if item.id != filteredTasks.last?.id {
                                    Divider().overlay(Color.white.opacity(0.06)).padding(.horizontal, 15)
                                }
                            }
                        }
                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.06), lineWidth: 1))
                        .padding(.horizontal, 20)
                    }

                    if let error {
                        Text(error).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795))
                            .padding(.horizontal, 20)
                    }
                    Text("اضغط على أي مهمة لعرض النتيجة وسجل الأحداث.")
                        .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                        .frame(maxWidth: .infinity).padding(.bottom, 18)
                }
            }
            .refreshable { await load() }
            .task {
                await load()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                    if !Task.isCancelled { await load() }
                }
            }
            .sheet(isPresented: $showComposer) {
                CreateTaskSheet {
                    Task { await load() }
                }
                .environmentObject(api)
            }
            .sheet(item: $selectedTask) { item in
                TaskDetailSheet(item: item)
                    .environmentObject(api)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do { tasks = try await api.tasks(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct CreateTaskSheet: View {
    @EnvironmentObject private var api: APIClient
    @Environment(\.dismiss) private var dismiss
    @State private var prompt = ""
    @State private var title = ""
    @State private var maxSteps = 8.0
    @State private var sending = false
    @State private var error: String?
    let onCreated: () -> Void

    private var cleanPrompt: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ZStack {
                CenterStyle.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("عنوان المهمة")
                                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                TextField("مثال: تحليل المشروع وبناء خطة", text: $title)
                                    .font(.system(size: 13))
                                    .padding(13)
                                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                Text("التعليمات")
                                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                TextEditor(text: $prompt)
                                    .font(.system(size: 13))
                                    .scrollContentBackground(.hidden)
                                    .frame(minHeight: 180)
                                    .padding(8)
                                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                Text("اكتب المهمة بوضوح، وسيتولى المنسّق تقسيمها إلى خطوات متخصصة.")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                            }
                        }
                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("الحد الأقصى للخطوات")
                                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                    Spacer()
                                    Text("\(Int(maxSteps))")
                                        .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CenterStyle.cyan)
                                }
                                Slider(value: $maxSteps, in: 1...20, step: 1).tint(CenterStyle.cyan)
                                Text("قيمة المهمة لا تتجاوز الحد الأعلى الذي يسمح به الخادم.")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                            }
                        }
                        if let error {
                            Text(error).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795))
                        }
                        Button { Task { await submit() } } label: {
                            HStack(spacing: 9) {
                                if sending { ProgressView().tint(Color(hex: 0x07131D)) }
                                else { Image(systemName: "paperplane.fill") }
                                Text(sending ? "جارٍ إرسال المهمة..." : "إرسال إلى المنسّق")
                            }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(hex: 0x07131D))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(cleanPrompt.isEmpty ? CenterStyle.muted : CenterStyle.cyan, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .disabled(cleanPrompt.isEmpty || sending)
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("مهمة جديدة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(CenterStyle.cyan)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func submit() async {
        guard !cleanPrompt.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try await api.submit(cleanPrompt, title: finalTitle.isEmpty ? String(cleanPrompt.prefix(80)) : finalTitle, maxSteps: Int(maxSteps))
            onCreated()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct TaskDetailSheet: View {
    @EnvironmentObject private var api: APIClient
    @Environment(\.dismiss) private var dismiss
    @State private var item: TaskItem
    @State private var loading = false
    @State private var actionError: String?

    init(item: TaskItem) {
        _item = State(initialValue: item)
    }

    private var isActive: Bool { item.status == "running" || item.status == "queued" }

    var body: some View {
        NavigationStack {
            ZStack {
                CenterStyle.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    StatusPill(text: statusLabel(item.status), color: statusColor(item.status))
                                    Spacer()
                                    Text(item.id.prefix(8).uppercased())
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(CenterStyle.muted)
                                }
                                Text(item.title ?? "مهمة بدون عنوان")
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text(item.prompt ?? "")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.white.opacity(0.72))
                                    .fixedSize(horizontal: false, vertical: true)
                                if let error = item.error, !error.isEmpty {
                                    Text(error).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795))
                                }
                            }
                        }

                        if let steps = item.steps, !steps.isEmpty {
                            Panel {
                                VStack(alignment: .leading, spacing: 12) {
                                    SectionHeading(title: "خطوات التنفيذ", detail: "\(steps.count) خطوة محفوظة")
                                    ForEach(steps) { step in
                                        VStack(alignment: .leading, spacing: 7) {
                                            HStack {
                                                Text("#\(step.ordinal) · \(step.agent_id)")
                                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                                    .foregroundStyle(CenterStyle.cyan)
                                                if let attempt = step.attempt, attempt > 0 {
                                                    Text("محاولة \(attempt + 1)")
                                                        .font(.system(size: 9, weight: .medium))
                                                        .foregroundStyle(CenterStyle.muted)
                                                }
                                                Spacer()
                                                StatusPill(text: statusLabel(step.status), color: statusColor(step.status))
                                            }
                                            Text(step.instruction)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(.white)
                                                .fixedSize(horizontal: false, vertical: true)
                                            if let toolOutput = step.tool_result, !toolOutput.isEmpty {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text("مخرجات الأداة · \(step.tool)")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundStyle(CenterStyle.purple)
                                                    Text(toolOutput)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(Color.white.opacity(0.70))
                                                        .textSelection(.enabled)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                }
                                            }
                                            if let result = step.result, !result.isEmpty {
                                                Text(result)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(Color.white.opacity(0.72))
                                                    .textSelection(.enabled)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            if let error = step.error, !error.isEmpty {
                                                Text(error).font(.system(size: 10)).foregroundStyle(Color(hex: 0xFF8795))
                                            }
                                        }
                                        .padding(11)
                                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 13))
                                    }
                                }
                            }
                        }

                        if let result = item.result, !result.isEmpty {
                            Panel {
                                VStack(alignment: .leading, spacing: 10) {
                                    SectionHeading(title: "النتيجة النهائية")
                                    Text(result)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.white.opacity(0.86))
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    SectionHeading(title: "سجل الأحداث", detail: "\(item.events?.count ?? 0) حدث")
                                    Spacer()
                                    if loading { ProgressView().tint(CenterStyle.cyan).scaleEffect(0.8) }
                                    Button { Task { await reload() } } label: {
                                        Image(systemName: "arrow.clockwise").foregroundStyle(CenterStyle.cyan)
                                    }
                                }
                                if let events = item.events, !events.isEmpty {
                                    ForEach(events) { event in
                                        HStack(alignment: .top, spacing: 10) {
                                            Circle().fill(CenterStyle.cyan.opacity(0.85)).frame(width: 7, height: 7).padding(.top, 5)
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(event.kind.replacingOccurrences(of: "_", with: " ").uppercased())
                                                    .font(.system(size: 9, weight: .bold)).foregroundStyle(CenterStyle.cyan)
                                                Text(event.detail)
                                                    .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78))
                                                if let at = event.at {
                                                    Text(at).font(.system(size: 9, design: .monospaced)).foregroundStyle(CenterStyle.muted)
                                                }
                                            }
                                            Spacer()
                                        }
                                    }
                                } else {
                                    Text("لا توجد أحداث مسجلة بعد.")
                                        .font(.system(size: 11)).foregroundStyle(CenterStyle.muted)
                                }
                            }
                        }

                        if let actionError {
                            Text(actionError).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795))
                        }

                        if item.status == "failed" || item.status == "cancelled" {
                            Button { Task { await retryTask() } } label: {
                                HStack {
                                    Image(systemName: "arrow.clockwise.circle.fill")
                                    Text("إعادة تنفيذ المهمة")
                                }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color(hex: 0x07131D))
                                .frame(maxWidth: .infinity).frame(height: 48)
                                .background(CenterStyle.cyan, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .disabled(loading)
                        }

                        if isActive {
                            Button(role: .destructive) { Task { await cancelTask() } } label: {
                                HStack {
                                    Image(systemName: "stop.circle.fill")
                                    Text("إلغاء المهمة")
                                }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color(hex: 0xFF8795))
                                .frame(maxWidth: .infinity).frame(height: 48)
                                .background(Color(hex: 0xFF8795).opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xFF8795).opacity(0.2), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("تفاصيل المهمة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(CenterStyle.cyan)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            await reload()
            while !Task.isCancelled && isActive {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { await reload() }
            }
        }
    }

    private func reload() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do { item = try await api.task(item.id); actionError = nil }
        catch { actionError = error.localizedDescription }
    }

    private func retryTask() async {
        do {
            item = try await api.retry(item.id)
            actionError = nil
            await reload()
        } catch { actionError = error.localizedDescription }
    }

    private func cancelTask() async {
        do {
            try await api.cancel(item.id)
            await reload()
        } catch { actionError = error.localizedDescription }
    }
}

private struct AgentsView: View {
    @EnvironmentObject private var api: APIClient
    @State private var page: AgentPage?
    @State private var agents: [AgentItem] = []
    @State private var search = ""
    @State private var loading = false
    @State private var error: String?

    private var filtered: [AgentItem] {
        guard !search.isEmpty else { return agents }
        return agents.filter {
            $0.id.localizedCaseInsensitiveContains(search) ||
            $0.role.localizedCaseInsensitiveContains(search) ||
            $0.state.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(eyebrow: "SPECIALIST NETWORK", title: "أسطول الوكلاء", trailing: { Task { await refresh(reset: true) } })
                    Panel {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("الهويات المنطقية")
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.67))
                                    Text(page?.total.formatted() ?? "—")
                                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                Spacer()
                                Image(systemName: "point.3.connected.trianglepath.dotted")
                                    .font(.system(size: 28))
                                    .foregroundStyle(CenterStyle.purple)
                                    .frame(width: 58, height: 58)
                                    .background(CenterStyle.purple.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                            }
                            Text("هذه هويات وأدوار افتراضية ضمن مجموعة الوكلاء؛ عدد المهام المتزامنة الفعلي يحدده إعداد MAX_CONCURRENCY في الخادم.")
                                .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                StatusPill(text: "متاح افتراضياً", color: CenterStyle.green)
                                StatusPill(text: "المعروض \(agents.count)", color: CenterStyle.cyan)
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(CenterStyle.muted)
                        TextField("ابحث عن وكيل أو تخصص", text: $search)
                            .font(.system(size: 12)).foregroundStyle(.white)
                    }
                    .padding(13)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.07), lineWidth: 1))
                    .padding(.horizontal, 20)

                    SectionHeading(title: "الهويات والتخصصات", detail: "صفحة \(agents.isEmpty ? 0 : (agents.count + 99) / 100)")
                        .padding(.horizontal, 20)

                    VStack(spacing: 9) {
                        ForEach(filtered) { agent in
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 13)
                                    .fill(CenterStyle.purple.opacity(0.13))
                                    .frame(width: 42, height: 42)
                                    .overlay {
                                        Image(systemName: iconForRole(agent.role))
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(CenterStyle.purple)
                                    }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(agent.id.uppercased())
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                    Text(roleLabel(agent.role))
                                        .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                }
                                Spacer()
                                StatusPill(text: agent.state.contains("available") ? "متاح" : agent.state, color: CenterStyle.green)
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.05), lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 20)

                    if let error {
                        Text(error).font(.system(size: 11)).foregroundStyle(Color(hex: 0xFF8795)).padding(.horizontal, 20)
                    }

                    if let page, agents.count < page.total {
                        Button { Task { await loadNextPage() } } label: {
                            HStack {
                                if loading { ProgressView().tint(CenterStyle.cyan) }
                                Text("تحميل المزيد")
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(CenterStyle.cyan)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(CenterStyle.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                        .disabled(loading)
                    }
                    Text("يتم جلب الوكلاء على دفعات حتى تبقى الواجهة سريعة.")
                        .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                        .frame(maxWidth: .infinity).padding(.bottom, 18)
                }
            }
            .refreshable { await refresh(reset: true) }
            .task { if agents.isEmpty { await refresh(reset: true) } }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func refresh(reset: Bool) async {
        if reset { agents = [] }
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard !loading else { return }
        let offset = agents.count
        loading = true
        defer { loading = false }
        do {
            let next = try await api.agents(offset: offset, limit: 100)
            page = next
            agents.append(contentsOf: next.agents)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func roleLabel(_ role: String) -> String {
        switch role {
        case "planner": return "التخطيط"
        case "researcher": return "البحث"
        case "analyst": return "التحليل"
        case "writer": return "الكتابة"
        case "coder": return "البرمجة"
        case "reviewer": return "المراجعة"
        default: return "مساعد عام"
        }
    }

    private func iconForRole(_ role: String) -> String {
        switch role {
        case "planner": return "map"
        case "researcher": return "magnifyingglass"
        case "analyst": return "chart.xyaxis.line"
        case "writer": return "text.alignleft"
        case "coder": return "chevron.left.forwardslash.chevron.right"
        case "reviewer": return "checkmark.seal"
        default: return "sparkles"
        }
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var api: APIClient
    @State private var testing = false
    @State private var message: String?
    @State private var success = false
    @State private var health: HealthInfo?
    @State private var showKey = false
    @State private var accountEmailInput = ""
    @State private var accountPasswordInput = ""
    @State private var accountBusy = false
    @State private var accountMessage: String?
    @State private var accountSuccess = false
    @AppStorage("appearance.mode") private var appearanceMode = "dark"
    @AppStorage("appearance.accent") private var accentChoice = 0
    @AppStorage("appearance.density") private var density = "comfortable"
    @AppStorage("appearance.textScale") private var textScale = 1.0

    private var isLocalhost: Bool {
        let value = api.baseURL.lowercased()
        return value.contains("127.0.0.1") || value.contains("localhost")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(eyebrow: "CONNECTION & SECURITY", title: "إعدادات الاتصال")

                    Panel {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "paintpalette.fill").foregroundStyle(CenterStyle.cyan)
                                Text("تخصيص الواجهة").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            }
                            Text("المظهر").font(.system(size: 11, weight: .semibold)).foregroundStyle(CenterStyle.muted)
                            Picker("المظهر", selection: $appearanceMode) {
                                Text("داكن").tag("dark")
                                Text("فاتح").tag("light")
                                Text("حسب الجهاز").tag("system")
                            }.pickerStyle(.segmented)
                            Text("اللون الرئيسي").font(.system(size: 11, weight: .semibold)).foregroundStyle(CenterStyle.muted)
                            HStack(spacing: 12) {
                                ForEach(0..<4, id: \.self) { choice in
                                    let colors: [Color] = [Color(hex: 0x56D8E8), Color(hex: 0xA78BFA), Color(hex: 0x55D6A6), Color(hex: 0xF5B86A)]
                                    Button { accentChoice = choice } label: {
                                        Circle().fill(colors[choice]).frame(width: 34, height: 34)
                                            .overlay(Circle().stroke(Color.white, lineWidth: accentChoice == choice ? 2 : 0).padding(3))
                                    }.buttonStyle(.plain)
                                }
                                Spacer()
                            }
                            Text("كثافة البطاقات").font(.system(size: 11, weight: .semibold)).foregroundStyle(CenterStyle.muted)
                            Picker("كثافة البطاقات", selection: $density) {
                                Text("مريحة").tag("comfortable")
                                Text("مضغوطة").tag("compact")
                            }.pickerStyle(.segmented)
                            HStack {
                                Text("حجم نص المحادثة").font(.system(size: 11, weight: .semibold)).foregroundStyle(CenterStyle.muted)
                                Spacer()
                                Text("\(Int(textScale * 100))٪").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(CenterStyle.cyan)
                            }
                            Slider(value: $textScale, in: 0.9...1.25, step: 0.05).tint(CenterStyle.cyan)
                            HStack {
                                Text("إعادة ضبط التخصيص").font(.system(size: 11, weight: .semibold)).foregroundStyle(CenterStyle.muted)
                                Spacer()
                                Button("افتراضي") {
                                    appearanceMode = "dark"
                                    accentChoice = 0
                                    density = "comfortable"
                                    textScale = 1.0
                                }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CenterStyle.cyan)
                            }
                            Text("تُحفظ هذه الخيارات تلقائياً على هذا الجهاز.").font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                        }
                    }
                    .padding(.horizontal, 20)

                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 9) {
                                Image(systemName: "person.crop.circle.fill").foregroundStyle(CenterStyle.cyan)
                                Text("حساب المستخدم").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                Spacer()
                                if api.accountEmail != nil {
                                    StatusPill(text: "مسجل الدخول", color: CenterStyle.green)
                                }
                            }
                            if let signedInEmail = api.accountEmail {
                                Text(signedInEmail).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                Button {
                                    Task {
                                        accountBusy = true
                                        defer { accountBusy = false }
                                        do {
                                            try await api.logoutAccount()
                                            accountMessage = "تم تسجيل الخروج."
                                            accountSuccess = true
                                        } catch {
                                            accountMessage = error.localizedDescription
                                            accountSuccess = false
                                        }
                                    }
                                } label: {
                                    Label(accountBusy ? "جارٍ تسجيل الخروج..." : "تسجيل الخروج", systemImage: "rectangle.portrait.and.arrow.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Color(hex: 0xFF8795))
                                        .frame(maxWidth: .infinity).frame(height: 42)
                                        .background(Color(hex: 0xFF8795).opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                                }
                                .disabled(accountBusy)
                            } else {
                                TextField("البريد الإلكتروني", text: $accountEmailInput)
                                    .font(.system(size: 12))
                                    .textInputAutocapitalization(.never)
                                    .keyboardType(.emailAddress)
                                    .autocorrectionDisabled()
                                    .padding(13)
                                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                SecureField("كلمة المرور (10 أحرف على الأقل)", text: $accountPasswordInput)
                                    .font(.system(size: 12))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(13)
                                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                HStack(spacing: 9) {
                                    Button {
                                        Task { await accountAction(create: false) }
                                    } label: {
                                        Text(accountBusy ? "يرجى الانتظار..." : "تسجيل الدخول")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Color(hex: 0x07131D))
                                            .frame(maxWidth: .infinity).frame(height: 43)
                                            .background(CenterStyle.cyan, in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .disabled(accountBusy || accountEmailInput.isEmpty || accountPasswordInput.isEmpty)
                                    Button {
                                        Task { await accountAction(create: true) }
                                    } label: {
                                        Text("إنشاء حساب")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(CenterStyle.cyan)
                                            .frame(maxWidth: .infinity).frame(height: 43)
                                            .background(CenterStyle.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .disabled(accountBusy || accountEmailInput.isEmpty || accountPasswordInput.count < 10)
                                }
                                Text("إنشاء الحساب لأول مرة يتطلب مفتاح إدارة الخادم في حقل مفتاح الوصول أدناه. بعد الإنشاء، تقدر تسجل الدخول برقمك السري، وتبقى الجلسة محفوظة بأمان في Keychain.")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let accountMessage {
                                Text(accountMessage)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(accountSuccess ? CenterStyle.green : Color(hex: 0xFF8795))
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Panel {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 9) {
                                Image(systemName: "server.rack").foregroundStyle(CenterStyle.cyan)
                                Text("عنوان الخادم").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            }
                            TextField("https://your-server.example", text: $api.baseURL)
                                .font(.system(size: 12, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                                .padding(13)
                                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                            if api.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Label("التطبيق يعمل بدون خادم حالياً. بعد تجهيز الخادم، نضيف رابطه هنا لتفعيل المحادثة الذكية وتنفيذ المهام.", systemImage: "info.circle.fill")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if isLocalhost {
                                Label("هذا العنوان يشير إلى الآيفون نفسه، وليس إلى جهاز الكمبيوتر أو الخادم السحابي.", systemImage: "info.circle.fill")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Divider().overlay(Color.white.opacity(0.07))
                            HStack(spacing: 9) {
                                Image(systemName: "key.fill").foregroundStyle(CenterStyle.purple)
                                Text("مفتاح وصول الخادم").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            }
                            HStack {
                                Group {
                                    if showKey {
                                        TextField("AGENT_API_KEY", text: $api.apiKey)
                                    } else {
                                        SecureField("AGENT_API_KEY", text: $api.apiKey)
                                    }
                                }
                                .font(.system(size: 12, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                Button { showKey.toggle() } label: {
                                    Image(systemName: showKey ? "eye.slash" : "eye")
                                        .foregroundStyle(CenterStyle.muted)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(13)
                            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                            Text("هذا المفتاح مطلوب عند تشغيل الخادم عبر الشبكة أو عند تفعيل GitHub. انسخ قيمة AGENT_API_KEY من إعدادات الخادم؛ لا تضع مفتاح OpenRouter هنا.")
                                .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 20)

                    Panel {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "server.rack").foregroundStyle(CenterStyle.cyan)
                                Text("ما عندك خادم؟").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            }
                            Text("خادم النسخة الرابعة يعمل على Cloudflare، ويحتاج إعداد حساب Cloudflare ومفاتيح الخدمة مرة واحدة. افتح دليل v4 لمعرفة خطوات الإعداد الآمنة.")
                                .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Link(destination: URL(string: "https://github.com/Mustafa163m/AI-AGENT-CONTROL-CENTER/blob/v4-development/cloudflare/README.md")!) {
                                HStack(spacing: 8) {
                                    Image(systemName: "book.closed.fill")
                                    Text("فتح دليل إعداد خادم v4")
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CenterStyle.cyan)
                                .padding(12)
                                .background(CenterStyle.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                SectionHeading(title: "فحص الاتصال")
                                Spacer()
                                StatusPill(text: api.isConnected ? "متصل" : "غير مفحوص", color: api.isConnected ? CenterStyle.green : CenterStyle.orange)
                            }
                            Button { Task { await testConnection() } } label: {
                                HStack(spacing: 9) {
                                    if testing { ProgressView().tint(Color(hex: 0x07131D)) }
                                    else { Image(systemName: "antenna.radiowaves.left.and.right") }
                                    Text(testing ? "جارٍ الفحص..." : "اختبار الاتصال بالخادم")
                                }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color(hex: 0x07131D))
                                .frame(maxWidth: .infinity).frame(height: 47)
                                .background(CenterStyle.cyan, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .disabled(testing || api.baseURL.isEmpty)
                            if let message {
                                Text(message).font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(success ? CenterStyle.green : Color(hex: 0xFF8795))
                            }
                            if let last = api.lastChecked {
                                Text("آخر فحص: \(last.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                            }
                        }
                    }
                    .padding(.horizontal, 20)


                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeading(title: "الخدمات المتاحة")
                            if let features = health?.features {
                                integrationRow("المحادثة الذكية", detail: "نموذج الذكاء الاصطناعي على الخادم", enabled: features.chat ?? false)
                                integrationRow("تنفيذ المهام", detail: "توزيع المهام ومتابعة نتائجها", enabled: features.task_orchestration ?? false)
                                integrationRow("بحث الويب", detail: "يتطلب إعداد Tavily على الخادم", enabled: features.web_search ?? false)
                                integrationRow("GitHub", detail: "يتطلب GITHUB_TOKEN على الخادم", enabled: features.github ?? false)
                                integrationRow("إنشاء الفيديو", detail: "لا يوجد مزود فيديو متصل حالياً", enabled: features.video_generation ?? false)
                            } else {
                                Text("اختبر الاتصال بالخادم حتى تظهر الخدمات المفعّلة فعلياً.")
                                    .font(.system(size: 11)).foregroundStyle(CenterStyle.muted)
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Panel {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill").foregroundStyle(CenterStyle.green)
                                Text("الخصوصية والأمان").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            }
                            Text("مفتاح الخادم يُحفظ في iOS Keychain على هذا الجهاز، مع حماية خاصة بالبيانات المحلية. استخدم عنوان HTTPS عند إتاحة الخادم عبر الإنترنت، ولا تشارك مفتاح الوصول.")
                                .font(.system(size: 10)).foregroundStyle(CenterStyle.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 20)

                    Text("AGENT CONTROL CENTER  •  v4.0.0  •  iOS 16+")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.3)
                        .foregroundStyle(CenterStyle.muted.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 20)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }


    private func accountAction(create: Bool) async {
        accountBusy = true
        defer { accountBusy = false }
        do {
            if create {
                try await api.registerAccount(email: accountEmailInput, password: accountPasswordInput)
            }
            try await api.loginAccount(email: accountEmailInput, password: accountPasswordInput)
            accountPasswordInput = ""
            accountMessage = create ? "تم إنشاء الحساب وتسجيل الدخول بنجاح." : "تم تسجيل الدخول بنجاح."
            accountSuccess = true
        } catch {
            accountMessage = error.localizedDescription
            accountSuccess = false
        }
    }

    private func integrationRow(_ title: String, detail: String, enabled: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: enabled ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(enabled ? CenterStyle.green : CenterStyle.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 9)).foregroundStyle(CenterStyle.muted)
            }
            Spacer()
            Text(enabled ? "مفعّل" : "غير متاح")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(enabled ? CenterStyle.green : CenterStyle.orange)
        }
        .padding(.vertical, 3)
    }

    private func testConnection() async {
        testing = true
        defer { testing = false }
        do {
            let currentHealth = try await api.health()
            health = currentHealth
            success = currentHealth.ok
            message = currentHealth.ok ? "تم الاتصال بنجاح • \(currentHealth.model ?? "الخادم جاهز")" : "الخادم لم يؤكد جاهزيته."
        } catch {
            success = false
            message = error.localizedDescription
        }
    }
}


// MARK: - AI conversation and live task tracking

private struct ChatMessage: Identifiable, Codable {
    let id: String
    let role: String
    var content: String
    var taskID: String?

    init(id: String = UUID().uuidString, role: String, content: String, taskID: String? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.taskID = taskID
    }
}

private struct ChatBubble: View {
    let message: ChatMessage
    let task: TaskItem?
    @AppStorage("appearance.textScale") private var textScale = 1.0

    private var isUser: Bool { message.role == "user" }

    var body: some View {
        HStack(alignment: .bottom, spacing: 9) {
            if !isUser {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(CenterStyle.cyan)
                    .frame(width: 29, height: 29)
                    .background(CenterStyle.cyan.opacity(0.12), in: Circle())
            } else {
                Spacer(minLength: 38)
            }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                Text((try? AttributedString(markdown: message.content)) ?? AttributedString(message.content))
                    .font(.system(size: CGFloat(textScale) * 14, weight: .regular))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(isUser ? .trailing : .leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if let task {
                    TaskProgressCard(task: task)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: 310, alignment: isUser ? .trailing : .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isUser ? Color(hex: 0x214B63).opacity(0.92) : CenterStyle.panel)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(isUser ? CenterStyle.cyan.opacity(0.20) : Color.white.opacity(0.07), lineWidth: 1)
                    }
            }

            if !isUser {
                Spacer(minLength: 24)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TaskProgressCard: View {
    let task: TaskItem

    private var tint: Color { statusColor(task.status) }
    private var label: String { statusLabel(task.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: task.status == "completed" ? "checkmark.circle.fill" : "bolt.circle.fill")
                    .foregroundStyle(tint)
                Text("تنفيذ الوكيل")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                StatusPill(text: label, color: tint)
            }
            if let title = task.title {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .lineLimit(2)
            }
            if task.status == "queued" || task.status == "running" {
                ProgressView()
                    .tint(CenterStyle.cyan)
                    .scaleEffect(x: 1, y: 0.8, anchor: .center)
            }
            if let error = task.error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: 0xFF8795))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct ChatView: View {
    @EnvironmentObject private var api: APIClient
    @State private var messages: [ChatMessage] = {
        guard let data = UserDefaults.standard.data(forKey: "agentCenter.chat.v1"),
              let saved = try? JSONDecoder().decode([ChatMessage].self, from: data) else {
            return []
        }
        return saved
    }()
    @State private var taskSnapshots: [String: TaskItem] = [:]
    @State private var draft = ""
    @State private var sending = false
    @State private var connectionMessage = "جارٍ التحقق من الاتصال"
    @FocusState private var composerFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 17) {
                        if messages.isEmpty {
                            welcomePanel
                                .padding(.top, 25)
                        }

                        ForEach(messages) { message in
                            ChatBubble(
                                message: message,
                                task: message.taskID.flatMap { taskSnapshots[$0] }
                            )
                            .id(message.id)
                            .transition(.asymmetric(
                                insertion: .move(edge: message.role == "user" ? .trailing : .leading).combined(with: .opacity),
                                removal: .opacity
                            ))
                        }

                        if sending {
                            typingIndicator.id("agent-typing")
                        }
                    }
                    .padding(.horizontal, 17)
                    .padding(.top, 18)
                    .padding(.bottom, 22)
                }
                .onChange(of: messages.count) { _ in
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                        else { proxy.scrollTo("agent-typing", anchor: .bottom) }
                    }
                }
                .onChange(of: sending) { value in
                    if value {
                        withAnimation(.easeOut(duration: 0.20)) {
                            proxy.scrollTo("agent-typing", anchor: .bottom)
                        }
                    }
                }
            }

            composer
        }
        .background {
            LinearGradient(
                colors: [Color(hex: 0x101B30), CenterStyle.background, Color(hex: 0x080B13)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task {
            await refreshConnection()
            await resumePendingTasks()
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(CenterStyle.cyan.opacity(0.13)).frame(width: 44, height: 44)
                Circle().stroke(CenterStyle.cyan.opacity(0.28), lineWidth: 1).frame(width: 44, height: 44)
                Image(systemName: "sparkles")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(CenterStyle.cyan)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("المساعد الذكي")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 5) {
                    Circle().fill(api.isConnected ? CenterStyle.green : CenterStyle.orange).frame(width: 6, height: 6)
                    Text(api.isConnected
                         ? (api.healthInfo?.features?.chat == true ? "محادثة الذكاء الاصطناعي جاهزة" : "الخادم متصل • الذكاء الاصطناعي غير مهيّأ")
                         : connectionMessage)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(CenterStyle.muted)
                }
            }

            Spacer()

            Button {
                Task { await refreshConnection() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    messages = []
                    taskSnapshots = [:]
                    persist()
                }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CenterStyle.cyan)
                    .frame(width: 38, height: 38)
                    .background(CenterStyle.cyan.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 13)
        .background(Color(hex: 0x0D1523).opacity(0.84))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    private var welcomePanel: some View {
        VStack(alignment: .leading, spacing: 17) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [CenterStyle.cyan.opacity(0.25), CenterStyle.blue.opacity(0.06), .clear], center: .center, startRadius: 8, endRadius: 80))
                    .frame(width: 160, height: 160)
                Circle().stroke(CenterStyle.cyan.opacity(0.20), lineWidth: 1).frame(width: 104, height: 104)
                Circle().fill(LinearGradient(colors: [CenterStyle.cyan, CenterStyle.blue, CenterStyle.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 70, height: 70)
                    .shadow(color: CenterStyle.cyan.opacity(0.24), radius: 22)
                Image(systemName: "sparkles")
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(Color(hex: 0x071521))
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 8) {
                Text("أهلاً بيك، شنو ننجز اليوم؟")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text("احچي وياي بشكل طبيعي، أو اكتب مهمة متعددة الخطوات. أتابع تنفيذ الوكيل وأعرض النتيجة والتقرير هنا.")
                    .font(.system(size: 12))
                    .foregroundStyle(CenterStyle.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }

            HStack(spacing: 8) {
                featureChip("محادثة مباشرة", icon: "message.fill", tint: CenterStyle.cyan)
                featureChip("تنفيذ مهام", icon: "cpu.fill", tint: CenterStyle.purple)
                featureChip("تقارير", icon: "doc.text.fill", tint: CenterStyle.green)
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("ابدأ برسالة")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.72))
                suggestion("هلا، عرّفني بنفسك")
                suggestion("شنو حالة الوكيل والمهام؟")
                suggestion("راجع إمكانيات المنظومة الحالية")
            }
        }
        .padding(19)
        .background {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x192C42), Color(hex: 0x111B2B)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 27).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        .overlay(alignment: .topTrailing) {
            Circle().fill(CenterStyle.cyan.opacity(0.10)).frame(width: 100, height: 100).blur(radius: 35).offset(x: 20, y: -15)
        }
    }

    private func featureChip(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(title).font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(tint.opacity(0.10), in: Capsule())
        .frame(maxWidth: .infinity)
    }

    private func suggestion(_ title: String) -> some View {
        Button {
            send(title)
        } label: {
            HStack {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Image(systemName: "arrow.up.left").font(.system(size: 10, weight: .bold)).foregroundStyle(CenterStyle.cyan)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    private var typingIndicator: some View {
        HStack {
            HStack(spacing: 9) {
                ProgressView().tint(CenterStyle.cyan).scaleEffect(0.75)
                Text("المساعد يفكر...")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CenterStyle.muted)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(CenterStyle.panel, in: Capsule())
            Spacer()
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("اكتب رسالتك أو المهمة...", text: $draft, axis: .vertical)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .lineLimit(1...4)
                .focused($composerFocused)
                .submitLabel(.send)
                .onSubmit { send(nil) }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(hex: 0x172336), in: RoundedRectangle(cornerRadius: 19, style: .continuous))

            Button { send(nil) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending ? Color.white.opacity(0.08) : CenterStyle.cyan)
                        .frame(width: 48, height: 48)
                    if sending {
                        ProgressView().tint(CenterStyle.cyan)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color(hex: 0x071521))
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
        }
        .padding(.horizontal, 15)
        .padding(.top, 11)
        .padding(.bottom, 10)
        .background(Color(hex: 0x0D1523).opacity(0.96))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    private func send(_ override: String?) {
        let text = (override ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        draft = ""
        composerFocused = false
        Task { await submitMessage(text) }
    }

    private func submitMessage(_ text: String) async {
        let history = messages.suffix(12).map { ChatTurn(role: $0.role, content: $0.content) }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            messages.append(ChatMessage(role: "user", content: text))
        }
        persist()
        sending = true
        defer { sending = false }

        do {
            let response = try await api.chat(text, history: history)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                messages.append(ChatMessage(role: "assistant", content: response.reply, taskID: response.task?.id))
            }
            if let task = response.task {
                taskSnapshots[task.id] = task
                persist()
                Task { await monitorTask(task.id) }
            } else {
                persist()
            }
        } catch {
            withAnimation(.easeOut(duration: 0.2)) {
                messages.append(ChatMessage(role: "assistant", content: "تعذّر الاتصال بالمساعد: \(error.localizedDescription)\n\nتأكد من عنوان الخادم ومفتاح الوصول، وأن خدمة الوكيل تعمل."))
            }
            persist()
        }
    }

    private func refreshConnection() async {
        do {
            _ = try await api.health()
            connectionMessage = "الخادم جاهز"
        } catch {
            connectionMessage = "الخادم غير متاح"
        }
    }

    private func resumePendingTasks() async {
        let ids = Array(Set(messages.compactMap { $0.taskID }))
        for id in ids {
            Task { await monitorTask(id) }
        }
    }

    private func monitorTask(_ taskID: String) async {
        for _ in 0..<180 {
            do {
                let current = try await api.task(taskID)
                taskSnapshots[taskID] = current
                if current.status == "completed" {
                    if !messages.contains(where: { $0.taskID == taskID && $0.content.hasPrefix("تقرير المهمة") }) {
                        let report = current.result ?? "اكتملت المهمة، لكن الخادم لم يرجع نص نتيجة."
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            messages.append(ChatMessage(role: "assistant", content: "تقرير المهمة — \(current.title ?? "مهمة الوكيل")\n\n\(report)", taskID: taskID))
                        }
                        persist()
                    }
                    return
                }
                if current.status == "failed" || current.status == "cancelled" {
                    if !messages.contains(where: { $0.taskID == taskID && $0.content.hasPrefix("تحديث المهمة") }) {
                        let detail = current.error ?? (current.status == "cancelled" ? "تم إلغاء المهمة." : "تعذر إكمال المهمة.")
                        messages.append(ChatMessage(role: "assistant", content: "تحديث المهمة: \(detail)", taskID: taskID))
                        persist()
                    }
                    return
                }
            } catch {
                // Transient network errors do not discard the running task.
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        UserDefaults.standard.set(data, forKey: "agentCenter.chat.v1")
    }
}
