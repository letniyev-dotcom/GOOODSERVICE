import SwiftUI
import Security
import UserNotifications
import UniformTypeIdentifiers

// MARK: - App

@main
struct PushikApp: App {
    @State private var app = AppState()
    @AppStorage("theme") private var theme = 0

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    private var scheme: ColorScheme? {
        switch theme {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(scheme)
        }
    }
}

@MainActor @Observable
final class AppState {
    var user: GHUser?
    var isChecking = true

    func restore() async {
        if GitHubAPI.shared.token != nil {
            user = try? await GitHubAPI.shared.get("/user", GHUser.self)
        }
        isChecking = false
    }

    func login(token: String) async throws {
        let api = GitHubAPI.shared
        api.token = token
        do {
            user = try await api.get("/user", GHUser.self)
            Keychain.save(token)
        } catch {
            api.token = nil
            throw error
        }
    }

    func logout() {
        Keychain.delete()
        GitHubAPI.shared.token = nil
        user = nil
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ZStack {
            if app.isChecking {
                ProgressView()
            } else if app.user == nil {
                LoginView()
            } else {
                MainTabs()
            }
        }
        .task { await app.restore() }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            ReposView()
                .tabItem { Label("Репозитории", systemImage: "folder") }
            ActionsView()
                .tabItem { Label("Actions", systemImage: "bolt.circle") }
            SettingsView()
                .tabItem { Label("Профиль", systemImage: "person.crop.circle") }
        }
    }
}

// MARK: - Models

struct GHUser: Decodable {
    let login: String
    let name: String?
    let avatarUrl: String?
    let bio: String?
    let publicRepos: Int?
    let followers: Int?
}

struct Owner: Decodable {
    let login: String
}

struct Repo: Decodable, Identifiable {
    let id: Int
    let name: String
    let fullName: String
    let owner: Owner
    let `private`: Bool
    let description: String?
    let language: String?
    let stargazersCount: Int?
    let forksCount: Int?
    let defaultBranch: String?
    let updatedAt: Date?
    let htmlUrl: String
}

struct ContentItem: Decodable, Identifiable {
    let name: String
    let path: String
    let type: String
    let size: Int?
    let sha: String
    var id: String { path }
}

struct FileBlob: Decodable {
    let content: String?
    let sha: String
}

struct RunRepo: Decodable {
    let name: String
    let fullName: String
}

struct WorkflowRun: Decodable, Identifiable {
    let id: Int
    let name: String?
    let displayTitle: String?
    let status: String?
    let conclusion: String?
    let headBranch: String?
    let event: String?
    let runNumber: Int?
    let createdAt: Date?
    let updatedAt: Date?
    let runStartedAt: Date?
    let htmlUrl: String?
    let repository: RunRepo?
}

struct RunsResponse: Decodable { let workflowRuns: [WorkflowRun] }

struct Step: Decodable, Identifiable {
    let number: Int
    let name: String
    let status: String?
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    var id: Int { number }
}

struct Job: Decodable, Identifiable {
    let id: Int
    let name: String
    let status: String?
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    let steps: [Step]?
}

struct JobsResponse: Decodable { let jobs: [Job] }

struct Artifact: Decodable, Identifiable {
    let id: Int
    let name: String
    let sizeInBytes: Int
    let expired: Bool
}

struct ArtifactsResponse: Decodable { let artifacts: [Artifact] }

struct Workflow: Decodable, Identifiable {
    let id: Int
    let name: String
    let path: String
    let state: String?
}

struct WorkflowsResponse: Decodable { let workflows: [Workflow] }

// MARK: - API

enum APIError: LocalizedError {
    case http(Int, String)
    case noToken

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "Нужно войти заново"
        case .http(let code, let msg):
            switch code {
            case 401: return "Токен недействителен или истёк"
            case 403: return "У токена не хватает прав. \(msg)"
            case 404: return "Не найдено или нет доступа"
            case 422: return "GitHub отклонил запрос. \(msg)"
            default: return "Ошибка \(code). \(msg)"
            }
        }
    }
}

final class RedirectStripper: NSObject, URLSessionTaskDelegate {
    static let shared = RedirectStripper()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var r = request
        if r.url?.host != "api.github.com" {
            r.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(r)
    }
}

final class GitHubAPI {
    static let shared = GitHubAPI()
    var token: String? = Keychain.read()

    private static let plainISO = ISO8601DateFormatter()
    private static let fractionalISO: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            return GitHubAPI.plainISO.date(from: s) ?? GitHubAPI.fractionalISO.date(from: s) ?? .distantPast
        }
        return d
    }()

    private func makeRequest(_ path: String, method: String, json: [String: Any]?) throws -> URLRequest {
        guard let token else { throw APIError.noToken }
        guard let url = URL(string: "https://api.github.com" + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func check(_ response: URLResponse, _ data: Data) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw APIError.http(code, obj?["message"] as? String ?? "")
        }
    }

    @discardableResult
    func send(_ path: String, method: String = "GET", json: [String: Any]? = nil) async throws -> Data {
        let req = try makeRequest(path, method: method, json: json)
        let (data, response) = try await URLSession.shared.data(for: req, delegate: RedirectStripper.shared)
        try check(response, data)
        return data
    }

    func get<T: Decodable>(_ path: String, _ type: T.Type) async throws -> T {
        let data = try await send(path)
        return try decoder.decode(T.self, from: data)
    }

    func getAll<T: Decodable>(_ path: String, _ type: T.Type, maxPages: Int = 10) async throws -> [T] {
        var all: [T] = []
        let sep = path.contains("?") ? "&" : "?"
        for page in 1...maxPages {
            let items = try await get("\(path)\(sep)per_page=100&page=\(page)", [T].self)
            all += items
            if items.count < 100 { break }
        }
        return all
    }

    func download(_ path: String, fileName: String) async throws -> URL {
        let req = try makeRequest(path, method: "GET", json: nil)
        let (tmp, response) = try await URLSession.shared.download(for: req, delegate: RedirectStripper.shared)
        try check(response, Data())
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    static func recentRuns() async throws -> [WorkflowRun] {
        let repos = try await shared.get("/user/repos?per_page=10&sort=pushed", [Repo].self)
        let names = repos.map { $0.fullName }
        let all = await withTaskGroup(of: [WorkflowRun].self) { group -> [WorkflowRun] in
            for name in names {
                group.addTask {
                    (try? await GitHubAPI.shared.get("/repos/\(name)/actions/runs?per_page=10", RunsResponse.self).workflowRuns) ?? []
                }
            }
            var out: [WorkflowRun] = []
            for await part in group { out += part }
            return out
        }
        return all.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }
}

enum Keychain {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "pushik.github.token"
    ]

    static func save(_ value: String) {
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete(base as CFDictionary)
    }
}

// MARK: - Notifications

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

final class RunWatcher {
    static let shared = RunWatcher()
    private var last: [Int: String] = [:]

    func observe(_ runs: [WorkflowRun]) {
        let enabled = UserDefaults.standard.bool(forKey: "notify")
        for run in runs {
            let status = run.status ?? ""
            if enabled, let prev = last[run.id], prev != "completed", status == "completed" {
                send(run)
            }
            last[run.id] = status
        }
    }

    private func send(_ run: WorkflowRun) {
        let content = UNMutableNotificationContent()
        let info = statusInfo(run.status, run.conclusion)
        content.title = run.conclusion == "success" ? "Сборка прошла" : "Сборка: \(info.text.lowercased())"
        content.body = [run.repository?.name, run.displayTitle ?? run.name].compactMap { $0 }.joined(separator: " · ")
        content.sound = .default
        let request = UNNotificationRequest(identifier: "run-\(run.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Helpers

struct AlertInfo: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    static func error(_ e: Error) -> AlertInfo {
        AlertInfo(title: "Ошибка", message: e.localizedDescription)
    }
}

extension View {
    func infoAlert(_ item: Binding<AlertInfo?>) -> some View {
        alert(item.wrappedValue?.title ?? "",
              isPresented: Binding(get: { item.wrappedValue != nil },
                                   set: { if !$0 { item.wrappedValue = nil } }),
              presenting: item.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { info in
            Text(info.message)
        }
    }
}

extension String {
    var urlPath: String { addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? self }
}

extension Date {
    var relative: String { formatted(.relative(presentation: .named)) }
}

func bytes(_ n: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
}

func durationText(_ start: Date?, _ end: Date?) -> String? {
    guard let start, start > Date.distantPast else { return nil }
    let sec = max(0, Int((end ?? Date()).timeIntervalSince(start)))
    return sec < 60 ? "\(sec) с" : "\(sec / 60) мин \(sec % 60) с"
}

func statusInfo(_ status: String?, _ conclusion: String?) -> (icon: String, color: Color, text: String) {
    if status != "completed" {
        switch status {
        case "queued", "waiting", "pending", "requested":
            return ("clock.fill", .orange, "В очереди")
        default:
            return ("arrow.triangle.2.circlepath", .orange, "Выполняется")
        }
    }
    switch conclusion {
    case "success": return ("checkmark.circle.fill", .green, "Успешно")
    case "failure": return ("xmark.circle.fill", .red, "Ошибка")
    case "cancelled": return ("stop.circle.fill", .gray, "Отменено")
    case "skipped": return ("minus.circle.fill", .gray, "Пропущено")
    case "timed_out": return ("clock.badge.exclamationmark", .red, "Превышено время")
    default: return ("questionmark.circle.fill", .gray, conclusion ?? "—")
    }
}

func fileIcon(_ name: String) -> String {
    switch (name as NSString).pathExtension.lowercased() {
    case "swift", "kt", "dart", "js", "ts", "py", "java", "c", "cpp", "h", "sh", "go", "rs":
        return "chevron.left.forwardslash.chevron.right"
    case "json", "yml", "yaml", "xml", "plist", "toml":
        return "curlybraces"
    case "md", "txt":
        return "doc.text"
    case "png", "jpg", "jpeg", "gif", "webp", "svg", "heic":
        return "photo"
    case "zip", "ipa", "apk", "gz", "tar":
        return "doc.zipper"
    default:
        return "doc"
    }
}

struct StatusIcon: View {
    let status: String?
    let conclusion: String?

    var body: some View {
        let info = statusInfo(status, conclusion)
        Image(systemName: info.icon)
            .foregroundStyle(info.color)
            .symbolEffect(.pulse, isActive: status != nil && status != "completed")
            .accessibilityLabel(info.text)
    }
}

// MARK: - Login

struct LoginView: View {
    @Environment(AppState.self) private var app
    @State private var token = ""
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.tint)
                    Text("Пушик")
                        .font(.largeTitle.bold())
                    Text("Репозитории и сборки GitHub в кармане")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            }

            Section {
                SecureField("ghp_… или github_pat_…", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Токен доступа GitHub")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Нужны права repo, workflow и delete_repo. Токен хранится в связке ключей iPhone.")
                    if let url = URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=Pushik") {
                        Link("Создать токен на GitHub", destination: url)
                    }
                }
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await signIn() }
                } label: {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Войти").bold().frame(maxWidth: .infinity)
                    }
                }
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loading)
            }
        }
    }

    private func signIn() async {
        loading = true
        defer { loading = false }
        do {
            try await app.login(token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Repositories

struct ReposView: View {
    @State private var repos: [Repo] = []
    @State private var loading = true
    @State private var query = ""
    @State private var showCreate = false
    @State private var toDelete: Repo?
    @State private var alert: AlertInfo?

    private var filtered: [Repo] {
        guard !query.isEmpty else { return repos }
        return repos.filter {
            $0.fullName.localizedCaseInsensitiveContains(query) ||
            ($0.description ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { repo in
                NavigationLink {
                    RepoDetailView(repo: repo)
                } label: {
                    RepoRow(repo: repo)
                }
                .swipeActions(edge: .trailing) {
                    Button("Удалить", systemImage: "trash") { toDelete = repo }
                        .tint(.red)
                }
            }
            .overlay {
                if repos.isEmpty {
                    if loading {
                        ProgressView()
                    } else {
                        ContentUnavailableView("Нет репозиториев", systemImage: "folder",
                                               description: Text("Создай первый кнопкой «+»"))
                    }
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Репозитории")
            .searchable(text: $query, prompt: "Поиск")
            .refreshable { await load() }
            .task { if repos.isEmpty { await load() } }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Новый репозиторий", systemImage: "plus") { showCreate = true }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateRepoView { await load() }
            }
            .confirmationDialog("Удалить репозиторий?",
                                isPresented: Binding(get: { toDelete != nil },
                                                     set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible,
                                presenting: toDelete) { repo in
                Button("Удалить «\(repo.name)»", role: .destructive) {
                    Task { await delete(repo) }
                }
            } message: { repo in
                Text("\(repo.fullName) будет удалён навсегда. Это нельзя отменить.")
            }
            .infoAlert($alert)
        }
    }

    private func load() async {
        do {
            repos = try await GitHubAPI.shared.getAll("/user/repos?sort=updated", Repo.self)
        } catch {
            alert = .error(error)
        }
        loading = false
    }

    private func delete(_ repo: Repo) async {
        do {
            try await GitHubAPI.shared.send("/repos/\(repo.fullName)", method: "DELETE")
            withAnimation { repos.removeAll { $0.id == repo.id } }
        } catch {
            alert = .error(error)
        }
    }
}

struct RepoRow: View {
    let repo: Repo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(repo.name).font(.headline)
                if repo.private {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Приватный")
                }
            }
            if let d = repo.description, !d.isEmpty {
                Text(d)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 12) {
                if let lang = repo.language {
                    Label(lang, systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Label("\(repo.stargazersCount ?? 0)", systemImage: "star")
                if let u = repo.updatedAt {
                    Text(u.relative)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct CreateRepoView: View {
    var onCreated: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""
    @State private var isPrivate = false
    @State private var readme = true
    @State private var saving = false
    @State private var alert: AlertInfo?

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Описание (необязательно)", text: $about, axis: .vertical)
                }
                Section {
                    Toggle("Приватный", isOn: $isPrivate)
                    Toggle("Создать README", isOn: $readme)
                } footer: {
                    Text("Приватный репозиторий видишь только ты.")
                }
            }
            .navigationTitle("Новый репозиторий")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Создать") { Task { await create() } }
                            .disabled(cleanName.isEmpty)
                    }
                }
            }
            .infoAlert($alert)
        }
        .presentationDetents([.medium, .large])
    }

    private func create() async {
        saving = true
        defer { saving = false }
        do {
            try await GitHubAPI.shared.send("/user/repos", method: "POST", json: [
                "name": cleanName,
                "description": about,
                "private": isPrivate,
                "auto_init": readme
            ])
            await onCreated()
            dismiss()
        } catch {
            alert = .error(error)
        }
    }
}

struct RepoDetailView: View {
    let repo: Repo

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(repo.fullName).font(.headline)
                    if let d = repo.description, !d.isEmpty {
                        Text(d).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 16) {
                        Label("\(repo.stargazersCount ?? 0)", systemImage: "star")
                        Label("\(repo.forksCount ?? 0)", systemImage: "arrow.triangle.branch")
                        Label(repo.private ? "Приватный" : "Публичный",
                              systemImage: repo.private ? "lock" : "globe")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                NavigationLink {
                    FilesView(repo: repo, path: "")
                } label: {
                    Label("Файлы", systemImage: "folder")
                }
                NavigationLink {
                    RunsListView(title: "Сборки", showRepo: false, footer: "") {
                        try await GitHubAPI.shared.get("/repos/\(repo.fullName)/actions/runs?per_page=50",
                                                       RunsResponse.self).workflowRuns
                    }
                } label: {
                    Label("Сборки (Actions)", systemImage: "bolt.circle")
                }
                NavigationLink {
                    WorkflowsView(repo: repo)
                } label: {
                    Label("Запустить workflow", systemImage: "play.circle")
                }
            }

            Section {
                if let url = URL(string: repo.htmlUrl) {
                    Link(destination: url) {
                        Label("Открыть на GitHub", systemImage: "safari")
                    }
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Files

struct FilesView: View {
    let repo: Repo
    let path: String
    @State private var items: [ContentItem] = []
    @State private var loading = true
    @State private var busy = false
    @State private var showImporter = false
    @State private var toDelete: ContentItem?
    @State private var alert: AlertInfo?

    private var sorted: [ContentItem] {
        items.sorted {
            ($0.type == "dir" ? 0 : 1, $0.name.lowercased()) < ($1.type == "dir" ? 0 : 1, $1.name.lowercased())
        }
    }

    private var contentsPath: String {
        "/repos/\(repo.fullName)/contents" + (path.isEmpty ? "" : "/" + path.urlPath)
    }

    var body: some View {
        List(sorted) { item in
            if item.type == "dir" {
                NavigationLink {
                    FilesView(repo: repo, path: item.path)
                } label: {
                    Label(item.name, systemImage: "folder.fill")
                }
            } else {
                NavigationLink {
                    FileView(repo: repo, item: item)
                } label: {
                    HStack {
                        Label(item.name, systemImage: fileIcon(item.name))
                        Spacer()
                        if let s = item.size {
                            Text(bytes(s))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("Удалить", systemImage: "trash") { toDelete = item }
                        .tint(.red)
                }
            }
        }
        .overlay {
            if busy {
                ProgressView("Загрузка…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            } else if items.isEmpty {
                if loading {
                    ProgressView()
                } else {
                    ContentUnavailableView("Пусто", systemImage: "folder",
                                           description: Text("Загрузи файлы кнопкой вверху"))
                }
            }
        }
        .navigationTitle(path.isEmpty ? repo.name : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Загрузить файлы", systemImage: "square.and.arrow.up") { showImporter = true }
                    .disabled(busy)
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await upload(urls) }
            }
        }
        .confirmationDialog("Удалить файл?",
                            isPresented: Binding(get: { toDelete != nil },
                                                 set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible,
                            presenting: toDelete) { item in
            Button("Удалить «\(item.name)»", role: .destructive) {
                Task { await delete(item) }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .infoAlert($alert)
    }

    private func load() async {
        do {
            items = try await GitHubAPI.shared.get(contentsPath, [ContentItem].self)
        } catch APIError.http(404, _) {
            items = []
        } catch {
            alert = .error(error)
        }
        loading = false
    }

    private func upload(_ urls: [URL]) async {
        busy = true
        var done = 0
        var failed: [String] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            do {
                let data = try Data(contentsOf: url)
                let target = path.isEmpty ? name : "\(path)/\(name)"
                var body: [String: Any] = [
                    "message": "Upload \(name)",
                    "content": data.base64EncodedString()
                ]
                if let existing = items.first(where: { $0.name == name }) {
                    body["sha"] = existing.sha
                }
                try await GitHubAPI.shared.send("/repos/\(repo.fullName)/contents/\(target.urlPath)",
                                                method: "PUT", json: body)
                done += 1
            } catch {
                failed.append("\(name): \(error.localizedDescription)")
            }
        }
        busy = false
        if failed.isEmpty {
            alert = AlertInfo(title: "Готово", message: "Загружено файлов: \(done)")
        } else {
            alert = AlertInfo(title: "Загружено \(done) из \(urls.count)", message: failed.joined(separator: "\n"))
        }
        await load()
    }

    private func delete(_ item: ContentItem) async {
        do {
            try await GitHubAPI.shared.send("/repos/\(repo.fullName)/contents/\(item.path.urlPath)",
                                            method: "DELETE",
                                            json: ["message": "Delete \(item.name)", "sha": item.sha])
            withAnimation { items.removeAll { $0.path == item.path } }
        } catch {
            alert = .error(error)
        }
    }
}

struct FileView: View {
    let repo: Repo
    let item: ContentItem
    @State private var text: String?
    @State private var note: String?

    var body: some View {
        Group {
            if let text {
                ScrollView {
                    Text(text)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            } else if let note {
                ContentUnavailableView(item.name, systemImage: fileIcon(item.name), description: Text(note))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let text {
                    ShareLink(item: text)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            let blob = try await GitHubAPI.shared.get("/repos/\(repo.fullName)/contents/\(item.path.urlPath)", FileBlob.self)
            guard let content = blob.content, !content.isEmpty,
                  let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters) else {
                note = "Файл слишком большой для просмотра"
                return
            }
            if let s = String(data: data, encoding: .utf8) {
                text = s
            } else {
                note = "Бинарный файл · \(bytes(data.count))"
            }
        } catch {
            note = error.localizedDescription
        }
    }
}

// MARK: - Actions

enum RunFilter: String, CaseIterable, Identifiable {
    case all = "Все"
    case active = "Идут"
    case success = "Успех"
    case failed = "Ошибка"

    var id: String { rawValue }

    func matches(_ r: WorkflowRun) -> Bool {
        switch self {
        case .all: return true
        case .active: return r.status != "completed"
        case .success: return r.conclusion == "success"
        case .failed: return r.conclusion == "failure" || r.conclusion == "timed_out"
        }
    }
}

struct ActionsView: View {
    var body: some View {
        NavigationStack {
            RunsListView(title: "Actions",
                         showRepo: true,
                         footer: "Последние запуски в 10 недавних репозиториях. Обновляется само.") {
                try await GitHubAPI.recentRuns()
            }
        }
    }
}

struct RunsListView: View {
    let title: String
    let showRepo: Bool
    let footer: String
    let loader: () async throws -> [WorkflowRun]

    @State private var runs: [WorkflowRun] = []
    @State private var selection: RunFilter = .all
    @State private var loading = true
    @State private var error: String?

    private var shown: [WorkflowRun] { runs.filter { selection.matches($0) } }

    var body: some View {
        List {
            Section {
                Picker("Фильтр", selection: $selection) {
                    ForEach(RunFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                ForEach(shown) { run in
                    NavigationLink {
                        RunDetailView(run: run)
                    } label: {
                        RunRow(run: run, showRepo: showRepo)
                    }
                }
            } footer: {
                if !footer.isEmpty, !runs.isEmpty {
                    Text(footer)
                }
            }
        }
        .overlay {
            if runs.isEmpty {
                if loading {
                    ProgressView()
                } else if let error {
                    ContentUnavailableView("Не удалось загрузить", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                } else {
                    ContentUnavailableView("Запусков нет", systemImage: "bolt.slash",
                                           description: Text("Здесь появятся сборки GitHub Actions"))
                }
            } else if shown.isEmpty {
                ContentUnavailableView("Ничего нет", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("Попробуй другой фильтр"))
            }
        }
        .navigationTitle(title)
        .refreshable { await load() }
        .task {
            while !Task.isCancelled {
                await load()
                let active = runs.contains { $0.status != "completed" }
                try? await Task.sleep(for: .seconds(active ? 5 : 30))
            }
        }
    }

    private func load() async {
        do {
            let result = try await loader()
            runs = result
            RunWatcher.shared.observe(result)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct RunRow: View {
    let run: WorkflowRun
    var showRepo = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusIcon(status: run.status, conclusion: run.conclusion)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(run.displayTitle ?? run.name ?? "Запуск")
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                if showRepo, let repo = run.repository {
                    Text(repo.name)
                        .font(.subheadline)
                        .foregroundStyle(.tint)
                }
                HStack(spacing: 6) {
                    if let name = run.name { Text(name) }
                    if let branch = run.headBranch {
                        Label(branch, systemImage: "arrow.triangle.branch")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                HStack(spacing: 6) {
                    if let n = run.runNumber { Text("#\(n)") }
                    if let c = run.createdAt { Text(c.relative) }
                    if let d = durationText(run.runStartedAt ?? run.createdAt,
                                            run.status == "completed" ? run.updatedAt : nil) {
                        Text("· \(d)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }
}

struct RunDetailView: View {
    @State private var run: WorkflowRun
    @State private var jobs: [Job] = []
    @State private var artifacts: [Artifact] = []
    @State private var downloaded: [Int: URL] = [:]
    @State private var downloading: Set<Int> = []
    @State private var alert: AlertInfo?

    init(run: WorkflowRun) {
        _run = State(initialValue: run)
    }

    private var repoName: String { run.repository?.fullName ?? "" }
    private var isActive: Bool { run.status != "completed" }

    var body: some View {
        List {
            Section {
                let info = statusInfo(run.status, run.conclusion)
                HStack(spacing: 14) {
                    StatusIcon(status: run.status, conclusion: run.conclusion)
                        .font(.largeTitle)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(run.displayTitle ?? run.name ?? "Запуск")
                            .font(.headline)
                        Text(info.text)
                            .font(.subheadline)
                            .foregroundStyle(info.color)
                    }
                }
                .padding(.vertical, 4)
                LabeledContent("Репозиторий", value: run.repository?.name ?? "—")
                LabeledContent("Workflow", value: run.name ?? "—")
                LabeledContent("Ветка", value: run.headBranch ?? "—")
                LabeledContent("Событие", value: run.event ?? "—")
                if let d = durationText(run.runStartedAt ?? run.createdAt, isActive ? nil : run.updatedAt) {
                    LabeledContent("Длительность", value: d)
                }
            }

            ForEach(jobs) { job in
                Section {
                    ForEach(job.steps ?? []) { step in
                        HStack(spacing: 10) {
                            StatusIcon(status: step.status, conclusion: step.conclusion)
                            Text(step.name)
                            Spacer()
                            if step.status != "queued",
                               let d = durationText(step.startedAt, step.completedAt) {
                                Text(d)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                    NavigationLink {
                        LogView(repoName: repoName, job: job)
                    } label: {
                        Label("Открыть лог", systemImage: "text.alignleft")
                    }
                } header: {
                    HStack(spacing: 6) {
                        StatusIcon(status: job.status, conclusion: job.conclusion)
                        Text(job.name)
                    }
                }
            }

            if !artifacts.isEmpty {
                Section("Артефакты") {
                    ForEach(artifacts) { a in
                        artifactRow(a)
                    }
                }
            }
        }
        .navigationTitle(run.runNumber.map { "Запуск #\($0)" } ?? "Запуск")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if isActive {
                        Button("Отменить", systemImage: "stop.circle", role: .destructive) {
                            Task { await action("cancel") }
                        }
                    } else {
                        Button("Перезапустить", systemImage: "arrow.clockwise") {
                            Task { await action("rerun") }
                        }
                        if run.conclusion == "failure" {
                            Button("Перезапустить упавшие", systemImage: "arrow.uturn.forward") {
                                Task { await action("rerun-failed-jobs") }
                            }
                        }
                    }
                    if let s = run.htmlUrl, let url = URL(string: s) {
                        Link(destination: url) {
                            Label("Открыть на GitHub", systemImage: "safari")
                        }
                    }
                } label: {
                    Label("Действия", systemImage: "ellipsis.circle")
                }
            }
        }
        .refreshable { await refresh() }
        .task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(isActive ? 4 : 30))
            }
        }
        .infoAlert($alert)
    }

    @ViewBuilder
    private func artifactRow(_ a: Artifact) -> some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name)
                    Text(bytes(a.sizeInBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "shippingbox")
            }
            Spacer()
            if a.expired {
                Text("Срок истёк")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let url = downloaded[a.id] {
                ShareLink(item: url) {
                    Label("Сохранить", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else if downloading.contains(a.id) {
                ProgressView()
            } else {
                Button {
                    Task { await download(a) }
                } label: {
                    Label("Скачать", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func refresh() async {
        guard !repoName.isEmpty else { return }
        let base = "/repos/\(repoName)/actions/runs/\(run.id)"
        do {
            async let r = GitHubAPI.shared.get(base, WorkflowRun.self)
            async let j = GitHubAPI.shared.get(base + "/jobs?per_page=100", JobsResponse.self)
            async let a = GitHubAPI.shared.get(base + "/artifacts", ArtifactsResponse.self)
            let (newRun, newJobs, newArtifacts) = try await (r, j, a)
            run = newRun
            jobs = newJobs.jobs
            artifacts = newArtifacts.artifacts
            RunWatcher.shared.observe([newRun])
        } catch {
            if jobs.isEmpty { alert = .error(error) }
        }
    }

    private func action(_ name: String) async {
        do {
            try await GitHubAPI.shared.send("/repos/\(repoName)/actions/runs/\(run.id)/\(name)", method: "POST")
            alert = AlertInfo(title: "Готово",
                              message: name == "cancel" ? "Запуск отменяется" : "Запуск перезапущен")
            try? await Task.sleep(for: .seconds(2))
            await refresh()
        } catch {
            alert = .error(error)
        }
    }

    private func download(_ a: Artifact) async {
        downloading.insert(a.id)
        defer { downloading.remove(a.id) }
        do {
            downloaded[a.id] = try await GitHubAPI.shared.download(
                "/repos/\(repoName)/actions/artifacts/\(a.id)/zip",
                fileName: "\(a.name).zip")
        } catch {
            alert = .error(error)
        }
    }
}

struct LogView: View {
    let repoName: String
    let job: Job
    @State private var lines: [String] = []
    @State private var raw = ""
    @State private var note: String?
    @State private var query = ""

    private var shown: [String] {
        query.isEmpty ? lines : lines.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, line in
                        logLine(line).id(index)
                    }
                }
                .padding()
            }
            .overlay {
                if lines.isEmpty {
                    if let note {
                        ContentUnavailableView("Лог недоступен", systemImage: "doc.text.magnifyingglass",
                                               description: Text(note))
                    } else {
                        ProgressView()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("В конец", systemImage: "arrow.down.to.line") {
                        withAnimation { proxy.scrollTo(shown.count - 1, anchor: .bottom) }
                    }
                    .disabled(shown.isEmpty)
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: raw)
                        .disabled(raw.isEmpty)
                }
            }
        }
        .navigationTitle(job.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Поиск в логе")
        .task { await load() }
    }

    private func logLine(_ line: String) -> some View {
        var text = line
        var color: Color = .primary
        var bold = false
        if text.hasPrefix("##[error]") {
            text.removeFirst(9); color = .red
        } else if text.hasPrefix("##[warning]") {
            text.removeFirst(11); color = .orange
        } else if text.hasPrefix("##[group]") {
            text.removeFirst(9); bold = true
        } else if text.hasPrefix("##[endgroup]") {
            text = ""
        } else if text.hasPrefix("[command]") {
            text.removeFirst(9); color = .blue
        }
        return Text(text)
            .font(.system(.caption, design: .monospaced))
            .fontWeight(bold ? .semibold : .regular)
            .foregroundStyle(color)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        do {
            let data = try await GitHubAPI.shared.send("/repos/\(repoName)/actions/jobs/\(job.id)/logs")
            raw = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{FEFF}", with: "")
            lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map { part -> String in
                let s = String(part).trimmingCharacters(in: .newlines)
                if s.count > 29, s.hasPrefix("20"), s.dropFirst(10).hasPrefix("T") {
                    return String(s.dropFirst(29))
                }
                return s
            }
        } catch APIError.http(404, _) {
            note = "Лог появится, когда задача завершится"
        } catch {
            note = error.localizedDescription
        }
    }
}

struct WorkflowsView: View {
    let repo: Repo
    @State private var workflows: [Workflow] = []
    @State private var loading = true
    @State private var running: Int?
    @State private var alert: AlertInfo?

    var body: some View {
        List {
            Section {
                ForEach(workflows) { wf in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wf.name)
                            Text(wf.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if running == wf.id {
                            ProgressView()
                        } else {
                            Button {
                                Task { await dispatch(wf) }
                            } label: {
                                Label("Запустить", systemImage: "play.fill")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.circle)
                        }
                    }
                }
            } footer: {
                if !workflows.isEmpty {
                    Text("Запускается только workflow с триггером workflow_dispatch. Ветка: \(repo.defaultBranch ?? "main").")
                }
            }
        }
        .overlay {
            if workflows.isEmpty {
                if loading {
                    ProgressView()
                } else {
                    ContentUnavailableView("Нет workflow", systemImage: "gearshape.2",
                                           description: Text("Добавь файл в .github/workflows"))
                }
            }
        }
        .navigationTitle("Workflow")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .infoAlert($alert)
    }

    private func load() async {
        do {
            workflows = try await GitHubAPI.shared.get("/repos/\(repo.fullName)/actions/workflows?per_page=100",
                                                       WorkflowsResponse.self).workflows
        } catch {
            alert = .error(error)
        }
        loading = false
    }

    private func dispatch(_ wf: Workflow) async {
        running = wf.id
        defer { running = nil }
        do {
            try await GitHubAPI.shared.send("/repos/\(repo.fullName)/actions/workflows/\(wf.id)/dispatches",
                                            method: "POST",
                                            json: ["ref": repo.defaultBranch ?? "main"])
            alert = AlertInfo(title: "Запущено",
                              message: "«\(wf.name)» поставлен в очередь. Следи во вкладке Actions.")
        } catch {
            alert = .error(error)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @AppStorage("theme") private var theme = 0
    @AppStorage("notify") private var notify = false
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            List {
                if let user = app.user {
                    Section {
                        HStack(spacing: 14) {
                            AsyncImage(url: URL(string: user.avatarUrl ?? "")) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Image(systemName: "person.crop.circle.fill")
                                    .resizable()
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 60, height: 60)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.name ?? user.login).font(.title3.bold())
                                Text("@\(user.login)").foregroundStyle(.secondary)
                                if let bio = user.bio, !bio.isEmpty {
                                    Text(bio)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        LabeledContent("Публичные репозитории", value: "\(user.publicRepos ?? 0)")
                        LabeledContent("Подписчики", value: "\(user.followers ?? 0)")
                    }
                }

                Section("Оформление") {
                    Picker("Тема", selection: $theme) {
                        Text("Как в системе").tag(0)
                        Text("Светлая").tag(1)
                        Text("Тёмная").tag(2)
                    }
                }

                Section {
                    Toggle("Уведомлять о сборках", isOn: $notify)
                } footer: {
                    Text("Сообщит, когда сборка завершится, пока приложение открыто.")
                }

                Section {
                    Button("Выйти", role: .destructive) { confirmLogout = true }
                }
            }
            .navigationTitle("Профиль")
            .onChange(of: notify) { _, on in
                if on {
                    Task {
                        _ = try? await UNUserNotificationCenter.current()
                            .requestAuthorization(options: [.alert, .sound, .badge])
                    }
                }
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { app.logout() }
            }
        }
    }
}
