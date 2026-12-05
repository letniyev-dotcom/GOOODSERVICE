import SwiftUI
import UIKit
import Security
import UserNotifications
import UniformTypeIdentifiers

// MARK: - Настройки

enum Config {
    static let feedbackRepo = "letniyev-dotcom/GOOODSERVICE"
    static let version = "1.1"
}

// MARK: - Тема и цвета

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

struct AccentOption: Identifiable {
    let id: Int
    let name: String
    let color: Color
}

enum Palette {
    static let accents: [AccentOption] = [
        AccentOption(id: 0, name: "Синий", color: Color(hex: 0x3B82F6)),
        AccentOption(id: 1, name: "Фиолетовый", color: Color(hex: 0x8B5CF6)),
        AccentOption(id: 2, name: "Розовый", color: Color(hex: 0xEC4899)),
        AccentOption(id: 3, name: "Красный", color: Color(hex: 0xEF4444)),
        AccentOption(id: 4, name: "Оранжевый", color: Color(hex: 0xF97316)),
        AccentOption(id: 5, name: "Жёлтый", color: Color(hex: 0xEAB308)),
        AccentOption(id: 6, name: "Зелёный", color: Color(hex: 0x22C55E)),
        AccentOption(id: 7, name: "Бирюзовый", color: Color(hex: 0x14B8A6)),
        AccentOption(id: 8, name: "Графит", color: Color(hex: 0x64748B))
    ]
}

final class ThemeStore: ObservableObject {
    @Published var accentIndex: Int {
        didSet { UserDefaults.standard.set(accentIndex, forKey: "accentIndex") }
    }
    @Published var mode: Int {
        didSet { UserDefaults.standard.set(mode, forKey: "themeMode") }
    }
    init() {
        accentIndex = UserDefaults.standard.object(forKey: "accentIndex") as? Int ?? 0
        mode = UserDefaults.standard.object(forKey: "themeMode") as? Int ?? 0
    }
    var accent: Color {
        Palette.accents[min(max(accentIndex, 0), Palette.accents.count - 1)].color
    }
    var scheme: ColorScheme? {
        switch mode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }
}

final class TabState: ObservableObject {
    @Published var selected = 0
}

private struct AccentKey: EnvironmentKey {
    static let defaultValue = Color.blue
}

extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

// MARK: - Модели GitHub

struct GHUser: Codable {
    let login: String
    let name: String?
    let avatarUrl: String?
    let bio: String?
    let publicRepos: Int?
    let followers: Int?
    let following: Int?
    let htmlUrl: String?
}

struct Repo: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let fullName: String
    let isPrivate: Bool
    let description: String?
    let language: String?
    let stargazersCount: Int
    let forksCount: Int?
    let size: Int?
    let defaultBranch: String
    let updatedAt: Date?
    let htmlUrl: String
    let owner: Owner

    struct Owner: Codable, Hashable { let login: String }

    enum CodingKeys: String, CodingKey {
        case id, name, fullName
        case isPrivate = "private"
        case description, language, stargazersCount, forksCount, size
        case defaultBranch, updatedAt, htmlUrl, owner
    }
}

struct ContentItem: Codable, Identifiable, Hashable {
    let name: String
    let path: String
    let sha: String
    let type: String
    let size: Int?
    let htmlUrl: String?
    var id: String { path }
    var isDir: Bool { type == "dir" }
}

struct WorkflowRun: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let displayTitle: String?
    let headBranch: String?
    let headSha: String
    let event: String
    let status: String
    let conclusion: String?
    let runNumber: Int
    let createdAt: Date
    let updatedAt: Date?
    let runStartedAt: Date?
    let htmlUrl: String
    var title: String { displayTitle ?? name ?? "Запуск" }
    var isRunning: Bool { status != "completed" }
}

struct Step: Codable, Identifiable, Hashable {
    let number: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    var id: Int { number }
}

struct Job: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    let steps: [Step]?
}

struct Artifact: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let sizeInBytes: Int
    let expired: Bool
    let createdAt: Date?
}

struct Workflow: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let path: String
    let state: String
}

struct Branch: Codable, Hashable { let name: String }

struct Issue: Codable, Identifiable, Hashable {
    let number: Int
    let title: String
    let state: String
    let htmlUrl: String
    let createdAt: Date?
    var id: Int { number }
}

struct RunsResponse: Codable { let workflowRuns: [WorkflowRun] }
struct JobsResponse: Codable { let jobs: [Job] }
struct ArtifactsResponse: Codable { let artifacts: [Artifact] }
struct WorkflowsResponse: Codable { let workflows: [Workflow] }

// MARK: - Помощники

private let relativeFormatter: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "ru_RU")
    f.unitsStyle = .short
    return f
}()

func fmtDate(_ d: Date?) -> String {
    guard let d else { return "" }
    return relativeFormatter.localizedString(for: d, relativeTo: Date())
}

func fmtSize(_ n: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
}

func fmtDuration(_ a: Date?, _ b: Date?) -> String? {
    guard let a, let b else { return nil }
    let s = max(0, Int(b.timeIntervalSince(a)))
    if s < 60 { return "\(s) с" }
    return "\(s / 60) мин \(s % 60) с"
}

func joinParts(_ p: [String?]) -> String {
    p.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
}

func msg(_ e: Error) -> String? {
    if (e as? URLError)?.code == .cancelled || e is CancellationError { return nil }
    return e.localizedDescription
}

func statusInfo(_ status: String, _ conclusion: String?) -> (icon: String, color: Color, text: String) {
    if status != "completed" {
        if status == "queued" || status == "waiting" || status == "pending" {
            return ("clock.fill", Color.orange, "В очереди")
        }
        return ("arrow.triangle.2.circlepath.circle.fill", Color.blue, "Идёт")
    }
    switch conclusion {
    case "success": return ("checkmark.circle.fill", Color.green, "Успешно")
    case "failure": return ("xmark.circle.fill", Color.red, "Ошибка")
    case "cancelled": return ("slash.circle.fill", Color.gray, "Отменено")
    case "skipped": return ("forward.circle.fill", Color.gray, "Пропущено")
    case "timed_out": return ("exclamationmark.circle.fill", Color.orange, "Тайм-аут")
    default: return ("exclamationmark.triangle.fill", Color.orange, "Завершено")
    }
}

// MARK: - Keychain

enum Keychain {
    static let service = "com.letniyev.pushik"

    static func baseQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "github-token"]
    }

    static func save(_ token: String) {
        delete()
        var q = baseQuery()
        q[kSecValueData as String] = Data(token.utf8)
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(token, forKey: "fallbackToken")
        }
    }

    static func read() -> String? {
        var q = baseQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: "fallbackToken")
    }

    static func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "fallbackToken")
    }
}

// MARK: - Сеть

struct APIError: LocalizedError {
    let status: Int
    let text: String
    var errorDescription: String? { text }
}

final class RedirectStripper: NSObject, URLSessionTaskDelegate {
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
    let token: String
    private let session: URLSession
    private let decoder: JSONDecoder

    init(token: String) {
        self.token = token
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg, delegate: RedirectStripper(), delegateQueue: nil)
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
    }

    deinit { session.finishTasksAndInvalidate() }

    static func enc(_ p: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        return p.split(separator: "/").map {
            String($0).addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0)
        }.joined(separator: "/")
    }

    static func explain(_ code: Int, _ data: Data) -> String {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let m = obj?["message"] as? String
        let errs = obj?["errors"] as? [[String: Any]]
        let detail = errs?.first?["message"] as? String
        let full = [m, detail].compactMap { $0 }.joined(separator: ": ")
        switch code {
        case 401: return "Токен не подошёл. Проверьте его и права."
        case 403: return full.isEmpty ? "Нет доступа. Проверьте права токена." : full
        case 404: return "Не найдено или нет доступа."
        case 422: return full.isEmpty ? "GitHub отклонил запрос." : full
        default: return full.isEmpty ? "Ошибка GitHub (\(code))." : full
        }
    }

    private func makeRequest(_ method: String, _ path: String,
                             query: [String: String] = [:],
                             accept: String = "application/vnd.github+json") -> URLRequest {
        var c = URLComponents()
        c.scheme = "https"
        c.host = "api.github.com"
        c.percentEncodedPath = path
        if !query.isEmpty {
            c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: c.url ?? URL(string: "https://api.github.com")!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Pushik", forHTTPHeaderField: "User-Agent")
        return req
    }

    @discardableResult
    func raw(_ method: String, _ path: String,
             query: [String: String] = [:],
             body: [String: Any]? = nil,
             accept: String = "application/vnd.github+json") async throws -> Data {
        var req = makeRequest(method, path, query: query, accept: accept)
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw APIError(status: 0, text: "Нет ответа от GitHub")
        }
        if http.statusCode >= 400 {
            throw APIError(status: http.statusCode, text: Self.explain(http.statusCode, data))
        }
        return data
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        let d = try await raw("GET", path, query: query)
        do {
            return try decoder.decode(T.self, from: d)
        } catch {
            throw APIError(status: 0, text: "Не удалось прочитать ответ GitHub")
        }
    }

    // Пользователь и репозитории
    func user() async throws -> GHUser { try await get("/user") }

    func repos() async throws -> [Repo] {
        var all: [Repo] = []
        for page in 1...5 {
            let r: [Repo] = try await get("/user/repos", query: [
                "per_page": "100", "page": "\(page)", "sort": "updated",
                "affiliation": "owner,collaborator,organization_member"
            ])
            all += r
            if r.count < 100 { break }
        }
        return all
    }

    func createRepo(name: String, description: String, isPrivate: Bool, readme: Bool) async throws -> Repo {
        let d = try await raw("POST", "/user/repos", body: [
            "name": name, "description": description,
            "private": isPrivate, "auto_init": readme
        ])
        return try decoder.decode(Repo.self, from: d)
    }

    func deleteRepo(_ r: Repo) async throws {
        try await raw("DELETE", "/repos/\(r.fullName)")
    }

    // Файлы
    func contents(_ r: Repo, path: String) async throws -> [ContentItem] {
        let p = "/repos/\(r.fullName)/contents" + (path.isEmpty ? "" : "/" + Self.enc(path))
        return try await get(p, query: ["ref": r.defaultBranch])
    }

    func fileData(_ r: Repo, path: String) async throws -> Data {
        try await raw("GET", "/repos/\(r.fullName)/contents/" + Self.enc(path),
                      query: ["ref": r.defaultBranch],
                      accept: "application/vnd.github.raw+json")
    }

    func putFile(_ r: Repo, path: String, data: Data, message: String) async throws {
        let p = "/repos/\(r.fullName)/contents/" + Self.enc(path)
        var body: [String: Any] = [
            "message": message,
            "content": data.base64EncodedString(),
            "branch": r.defaultBranch
        ]
        if let sha = await existingSha(p, ref: r.defaultBranch) { body["sha"] = sha }
        try await raw("PUT", p, body: body)
    }

    private func existingSha(_ p: String, ref: String) async -> String? {
        guard let d = try? await raw("GET", p, query: ["ref": ref]) else { return nil }
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        return obj?["sha"] as? String
    }

    func deleteFile(_ r: Repo, path: String, sha: String) async throws {
        try await raw("DELETE", "/repos/\(r.fullName)/contents/" + Self.enc(path), body: [
            "message": "Удалён файл через Пушик",
            "sha": sha,
            "branch": r.defaultBranch
        ])
    }

    // Actions
    func runs(full: String, status: String?, perPage: Int = 40) async throws -> [WorkflowRun] {
        var q = ["per_page": String(perPage)]
        if let status { q["status"] = status }
        let r: RunsResponse = try await get("/repos/\(full)/actions/runs", query: q)
        return r.workflowRuns
    }

    func run(_ r: Repo, id: Int) async throws -> WorkflowRun {
        try await get("/repos/\(r.fullName)/actions/runs/\(id)")
    }

    func jobs(_ r: Repo, runId: Int) async throws -> [Job] {
        let j: JobsResponse = try await get("/repos/\(r.fullName)/actions/runs/\(runId)/jobs",
                                            query: ["per_page": "100"])
        return j.jobs
    }

    func artifacts(_ r: Repo, runId: Int) async throws -> [Artifact] {
        let a: ArtifactsResponse = try await get("/repos/\(r.fullName)/actions/runs/\(runId)/artifacts")
        return a.artifacts
    }

    func rerun(_ r: Repo, runId: Int) async throws {
        try await raw("POST", "/repos/\(r.fullName)/actions/runs/\(runId)/rerun")
    }

    func cancel(_ r: Repo, runId: Int) async throws {
        try await raw("POST", "/repos/\(r.fullName)/actions/runs/\(runId)/cancel")
    }

    func deleteRun(_ r: Repo, runId: Int) async throws {
        try await raw("DELETE", "/repos/\(r.fullName)/actions/runs/\(runId)")
    }

    func workflows(_ r: Repo) async throws -> [Workflow] {
        let w: WorkflowsResponse = try await get("/repos/\(r.fullName)/actions/workflows")
        return w.workflows
    }

    func dispatch(_ r: Repo, workflowId: Int, ref: String) async throws {
        try await raw("POST", "/repos/\(r.fullName)/actions/workflows/\(workflowId)/dispatches",
                      body: ["ref": ref])
    }

    func branches(_ r: Repo) async throws -> [Branch] {
        try await get("/repos/\(r.fullName)/branches", query: ["per_page": "30"])
    }

    func jobLog(_ r: Repo, jobId: Int) async throws -> String {
        let d = try await raw("GET", "/repos/\(r.fullName)/actions/jobs/\(jobId)/logs")
        return String(decoding: d, as: UTF8.self)
    }

    func downloadArtifact(_ r: Repo, _ a: Artifact) async throws -> URL {
        let req = makeRequest("GET", "/repos/\(r.fullName)/actions/artifacts/\(a.id)/zip")
        let (tmp, resp) = try await session.download(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            throw APIError(status: h.statusCode, text: "Не удалось скачать (код \(h.statusCode))")
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(a.name).zip")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    // Баги и предложения
    func createIssue(title: String, body: String, label: String) async throws -> Issue {
        let d = try await raw("POST", "/repos/\(Config.feedbackRepo)/issues", body: [
            "title": title, "body": body, "labels": [label]
        ])
        return try decoder.decode(Issue.self, from: d)
    }

    func myIssues(login: String) async throws -> [Issue] {
        try await get("/repos/\(Config.feedbackRepo)/issues",
                      query: ["creator": login, "state": "all", "per_page": "20"])
    }
}

// MARK: - Уведомления

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    static func requestAccess() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func send(title: String, body: String) {
        let enabled = UserDefaults.standard.object(forKey: "notify") as? Bool ?? true
        guard enabled else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

@MainActor
final class RunWatcher {
    static let shared = RunWatcher()
    var api: GitHubAPI?
    private var repos: Set<String> = []
    private var known: [Int: String] = [:]
    private var task: Task<Void, Never>?

    func watch(_ full: String) {
        repos.insert(full)
        start()
    }

    private func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        known = [:]
        repos = []
        api = nil
    }

    private func tick() async {
        guard let api else { return }
        for full in repos {
            guard let runs = try? await api.runs(full: full, status: nil, perPage: 10) else { continue }
            for r in runs {
                if let old = known[r.id], old != "completed", r.status == "completed" {
                    let s = statusInfo(r.status, r.conclusion)
                    NotificationDelegate.send(title: "Сборка #\(r.runNumber): \(s.text)",
                                              body: "\(full) — \(r.title)")
                }
                known[r.id] = r.status
            }
        }
    }
}

// MARK: - Состояние приложения

@MainActor
final class AppState: ObservableObject {
    @Published var api: GitHubAPI?
    @Published var user: GHUser?
    @Published var repos: [Repo] = []
    @Published var loading = true

    var isLoggedIn: Bool { api != nil }
    var client: GitHubAPI { api ?? GitHubAPI(token: "") }

    func restore() async {
        guard api == nil, loading else { return }
        if let t = Keychain.read() { _ = await login(token: t) }
        loading = false
    }

    func login(token: String) async -> String? {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = GitHubAPI(token: t)
        do {
            let u = try await a.user()
            Keychain.save(t)
            api = a
            user = u
            RunWatcher.shared.api = a
            NotificationDelegate.requestAccess()
            await reloadRepos()
            return nil
        } catch {
            return msg(error) ?? "Не удалось войти"
        }
    }

    func reloadRepos() async {
        guard let a = api else { return }
        if let r = try? await a.repos() { repos = r }
    }

    func logout() {
        Keychain.delete()
        RunWatcher.shared.stop()
        api = nil
        user = nil
        repos = []
    }
}

// MARK: - Приложение

@main
struct PushikApp: App {
    @StateObject var app = AppState()
    @StateObject var theme = ThemeStore()
    @StateObject var tabs = TabState()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(theme)
                .environmentObject(tabs)
                .environment(\.accent, theme.accent)
                .tint(theme.accent)
                .preferredColorScheme(theme.scheme)
                .task { await app.restore() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ZStack {
            if app.loading {
                ZStack {
                    AppBackground()
                    ProgressView()
                }
            } else if !app.isLoggedIn {
                LoginView().transition(.opacity)
            } else {
                MainTabs().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: app.loading)
        .animation(.easeInOut(duration: 0.25), value: app.isLoggedIn)
    }
}

// Возвращаем свайп «назад» при скрытой системной шапке
extension UINavigationController: UIGestureRecognizerDelegate {
    open override func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

// MARK: - Навигация

enum Route: Hashable {
    case repo(Repo)
    case files(Repo, String)
    case file(Repo, ContentItem)
    case runs(Repo)
    case run(Repo, WorkflowRun)
    case log(Repo, Job)
    case workflows(Repo)
    case feedback
}

struct RootStack<Content: View>: View {
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        NavigationStack {
            content.navigationDestination(for: Route.self) { route in
                switch route {
                case .repo(let r): RepoDetailView(repo: r)
                case .files(let r, let p): FilesView(repo: r, path: p)
                case .file(let r, let i): FileView(repo: r, item: i)
                case .runs(let r): RunsListView(repo: r)
                case .run(let r, let w): RunDetailView(repo: r, run: w)
                case .log(let r, let j): LogView(repo: r, job: j)
                case .workflows(let r): WorkflowsView(repo: r)
                case .feedback: FeedbackView()
                }
            }
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject var tabs: TabState

    var body: some View {
        ZStack {
            RootStack { ReposView() }
                .opacity(tabs.selected == 0 ? 1 : 0)
                .allowsHitTesting(tabs.selected == 0)
            RootStack { ActionsView() }
                .opacity(tabs.selected == 1 ? 1 : 0)
                .allowsHitTesting(tabs.selected == 1)
            RootStack { ProfileView() }
                .opacity(tabs.selected == 2 ? 1 : 0)
                .allowsHitTesting(tabs.selected == 2)
        }
    }
}

// MARK: - Дизайн-компоненты

struct AppBackground: View {
    @Environment(\.accent) var accent

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            RadialGradient(colors: [accent.opacity(0.22), Color.clear],
                           center: .topLeading, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [accent.opacity(0.10), Color.clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

struct FadeBlur: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0.6),
                                    Color(.systemGroupedBackground).opacity(0)],
                           startPoint: .top, endPoint: .bottom)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.5),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        )
        .padding(.bottom, -22)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05)))
    }

    func errorAlert(_ error: Binding<String?>) -> some View {
        alert("Ошибка", isPresented: Binding(
            get: { error.wrappedValue != nil },
            set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error.wrappedValue ?? "")
        }
    }
}

struct Screen<Content: View, Trailing: View>: View {
    @Environment(\.dismiss) var dismiss
    let title: String
    var subtitle: String?
    var back: Bool
    var showTabBar = false
    var onRefresh: (() async -> Void)?
    let trailing: Trailing
    let content: Content

    init(_ title: String, subtitle: String? = nil, back: Bool = false,
         @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.back = back
        self.trailing = trailing()
        self.content = content()
    }

    func withTabBar() -> Screen {
        var c = self
        c.showTabBar = true
        return c
    }

    func withRefresh(_ f: @escaping () async -> Void) -> Screen {
        var c = self
        c.onRefresh = f
        return c
    }

    var body: some View {
        scroll
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .background(AppBackground())
            .overlay(alignment: .bottom) {
                if showTabBar { FloatingTabBar() }
            }
            .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    var scroll: some View {
        if let onRefresh {
            base.refreshable { await onRefresh() }
        } else {
            base
        }
    }

    var base: some View {
        ScrollView {
            LazyVStack(spacing: 12) { content }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, showTabBar ? 120 : 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    var header: some View {
        HStack(spacing: 12) {
            if back {
                Button { dismiss() } label: { GlassIcon("chevron.left") }
                    .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: back ? 20 : 32, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .background { FadeBlur() }
    }
}

extension Screen where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, back: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, back: back, trailing: { EmptyView() }, content: content)
    }
}

struct FloatingTabBar: View {
    @EnvironmentObject var tabs: TabState
    @Environment(\.accent) var accent
    let items: [(String, String)] = [
        ("Репозитории", "shippingbox.fill"),
        ("Actions", "bolt.fill"),
        ("Профиль", "person.fill")
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0),
                                    Color(.systemGroupedBackground).opacity(0.95)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            HStack(spacing: 4) {
                ForEach(items.indices, id: \.self) { i in
                    let on = tabs.selected == i
                    Button {
                        withAnimation(.snappy(duration: 0.28)) { tabs.selected = i }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: items[i].1)
                                .font(.system(size: 16, weight: .semibold))
                            if on {
                                Text(items[i].0)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(on ? Color.white : Color.secondary)
                        .padding(.horizontal, on ? 16 : 14)
                        .padding(.vertical, 11)
                        .background {
                            if on { Capsule().fill(accent) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
            .padding(.bottom, 6)
        }
    }
}

struct GlassIcon: View {
    let name: String
    init(_ name: String) { self.name = name }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color.primary)
            .frame(width: 38, height: 38)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct IconBadge: View {
    @Environment(\.accent) var accent
    let name: String
    var color: Color?

    var body: some View {
        let c = color ?? accent
        Image(systemName: name)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(c)
            .frame(width: 40, height: 40)
            .background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

struct BigButton: ButtonStyle {
    @Environment(\.accent) var accent
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(LinearGradient(colors: [accent, accent.opacity(0.78)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

struct SoftButton: ButtonStyle {
    @Environment(\.accent) var accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(accent.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

struct Chip: View {
    @Environment(\.accent) var accent
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? accent : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct Segmented: View {
    @Environment(\.accent) var accent
    let options: [String]
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    withAnimation(.snappy) { selection = i }
                } label: {
                    Text(options[i])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(selection == i ? Color.white : Color.primary)
                        .background {
                            if selection == i { Capsule().fill(accent) }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
    }
}

struct FieldCard: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secure = false
    var lines = 1
    var code = true

    var body: some View {
        HStack(alignment: lines > 1 ? .top : .center, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .padding(.top, lines > 1 ? 2 : 0)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else if lines > 1 {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(lines...(lines + 4))
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .textInputAutocapitalization(code ? TextInputAutocapitalization.never : TextInputAutocapitalization.sentences)
            .autocorrectionDisabled(code)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.05)))
    }
}

struct ToggleCard: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(name: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden()
        }
        .card()
    }
}

struct MenuRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var color: Color?

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(name: icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card()
    }
}

struct Tile: View {
    let icon: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            IconBadge(name: icon)
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.primary)
        }
        .card()
    }
}

struct EmptyState: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(.secondary)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct LoadingCard: View {
    var body: some View {
        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}

struct StatusBadge: View {
    let status: String
    let conclusion: String?

    var body: some View {
        let s = statusInfo(status, conclusion)
        HStack(spacing: 5) {
            Image(systemName: s.icon)
            Text(s.text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(s.color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(s.color.opacity(0.14), in: Capsule())
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Вход

struct LoginView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.accent) var accent
    @State var token = ""
    @State var busy = false
    @State var error: String?

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .fill(LinearGradient(colors: [accent, accent.opacity(0.6)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 46, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                    .frame(width: 110, height: 110)
                    .shadow(color: accent.opacity(0.4), radius: 24, y: 12)
                    .padding(.top, 70)

                    Text("Пушик")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("Ваш GitHub в кармане: репозитории, файлы и сборки")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)

                    FieldCard(icon: "key.fill", placeholder: "Токен GitHub", text: $token, secure: true)
                        .padding(.top, 14)

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Color.red)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        Task { await go() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) }
                            Text("Войти")
                        }
                    }
                    .buttonStyle(BigButton())
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || busy)

                    if let url = URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=Pushik") {
                        Link(destination: url) {
                            Label("Создать токен на GitHub", systemImage: "arrow.up.right")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    Text("Нужны права: repo, workflow, delete_repo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    func go() async {
        busy = true
        error = nil
        let r = await app.login(token: token)
        error = r
        busy = false
    }
}

// MARK: - Репозитории

struct ReposView: View {
    @EnvironmentObject var app: AppState
    @State var query = ""
    @State var filter = 0
    @State var showCreate = false
    @State var showDelete = false
    @State var toDelete: Repo?
    @State var error: String?

    var filtered: [Repo] {
        app.repos.filter { r in
            let okType = filter == 0 || (filter == 1 && !r.isPrivate) || (filter == 2 && r.isPrivate)
            let okText = query.isEmpty || r.name.localizedCaseInsensitiveContains(query)
            return okType && okText
        }
    }

    var body: some View {
        Screen("Репозитории", subtitle: "\(app.repos.count) шт.", trailing: {
            Button { showCreate = true } label: { GlassIcon("plus") }
                .buttonStyle(.plain)
        }) {
            FieldCard(icon: "magnifyingglass", placeholder: "Поиск", text: $query)
            HStack(spacing: 8) {
                Chip(text: "Все", selected: filter == 0) { filter = 0 }
                Chip(text: "Публичные", selected: filter == 1) { filter = 1 }
                Chip(text: "Приватные", selected: filter == 2) { filter = 2 }
                Spacer(minLength: 0)
            }
            if filtered.isEmpty {
                EmptyState(icon: "shippingbox", text: app.repos.isEmpty ? "Репозиториев пока нет" : "Ничего не найдено")
            } else {
                ForEach(filtered) { r in
                    NavigationLink(value: Route.repo(r)) {
                        RepoRow(repo: r)
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        if let u = URL(string: r.htmlUrl) {
                            Link(destination: u) { Label("Открыть на GitHub", systemImage: "safari") }
                        }
                        Button(role: .destructive) {
                            toDelete = r
                            showDelete = true
                        } label: { Label("Удалить", systemImage: "trash") }
                    }
                }
            }
        }
        .withTabBar()
        .withRefresh { await app.reloadRepos() }
        .sheet(isPresented: $showCreate) { CreateRepoView() }
        .confirmationDialog("Удалить репозиторий?", isPresented: $showDelete,
                            titleVisibility: .visible, presenting: toDelete) { r in
            Button("Удалить \(r.name) навсегда", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteRepo(r)
                        await app.reloadRepos()
                    } catch {
                        if let m = msg(error) { self.error = m }
                    }
                }
            }
        } message: { _ in
            Text("Это нельзя отменить.")
        }
        .errorAlert($error)
    }
}

struct RepoRow: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(name: repo.isPrivate ? "lock.fill" : "shippingbox.fill",
                      color: repo.isPrivate ? Color.orange : nil)
            VStack(alignment: .leading, spacing: 4) {
                Text(repo.name)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                if let d = repo.description, !d.isEmpty {
                    Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    if let l = repo.language {
                        Label(l, systemImage: "circle.fill").labelStyle(.titleAndIcon)
                    }
                    if repo.stargazersCount > 0 {
                        Label("\(repo.stargazersCount)", systemImage: "star.fill")
                    }
                    Text(fmtDate(repo.updatedAt))
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card()
    }
}

struct CreateRepoView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var desc = ""
    @State var isPrivate = true
    @State var readme = true
    @State var busy = false
    @State var error: String?

    var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text("Новый репозиторий")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Spacer()
                        Button { dismiss() } label: { GlassIcon("xmark") }
                            .buttonStyle(.plain)
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 6)

                    FieldCard(icon: "textformat", placeholder: "Название", text: $name)
                    FieldCard(icon: "text.alignleft", placeholder: "Описание (необязательно)",
                              text: $desc, lines: 2, code: false)
                    ToggleCard(icon: "lock.fill", title: "Приватный",
                               subtitle: "Виден только вам", isOn: $isPrivate)
                    ToggleCard(icon: "doc.text.fill", title: "Добавить README",
                               subtitle: "Сразу появится первый файл", isOn: $readme)

                    Button {
                        Task { await create() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) }
                            Text("Создать")
                        }
                    }
                    .buttonStyle(BigButton())
                    .disabled(!valid || busy)
                    .padding(.top, 6)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .errorAlert($error)
    }

    func create() async {
        busy = true
        do {
            _ = try await app.client.createRepo(
                name: name.trimmingCharacters(in: .whitespaces),
                description: desc, isPrivate: isPrivate, readme: readme)
            await app.reloadRepos()
            busy = false
            dismiss()
        } catch {
            busy = false
            if let m = msg(error) { self.error = m }
        }
    }
}

// MARK: - Репозиторий

struct RepoDetailView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let repo: Repo
    @State var pick = false
    @State var newText = false
    @State var showDelete = false
    @State var error: String?

    var body: some View {
        Screen(repo.name, subtitle: repo.isPrivate ? "Приватный" : "Публичный", back: true, trailing: {
            Menu {
                if let u = URL(string: repo.htmlUrl) {
                    Link(destination: u) { Label("Открыть на GitHub", systemImage: "safari") }
                }
                Button(role: .destructive) { showDelete = true } label: {
                    Label("Удалить репозиторий", systemImage: "trash")
                }
            } label: { GlassIcon("ellipsis") }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(repo.description ?? "Без описания")
                    .font(.subheadline)
                    .foregroundStyle(repo.description == nil ? Color.secondary : Color.primary)
                HStack(spacing: 14) {
                    Label(repo.defaultBranch, systemImage: "arrow.triangle.branch")
                    Label("\(repo.stargazersCount)", systemImage: "star.fill")
                    Label(fmtSize((repo.size ?? 0) * 1024), systemImage: "internaldrive")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .card()

            Button { pick = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.doc.fill")
                    Text("Залить файлы")
                }
            }
            .buttonStyle(BigButton())

            Button { newText = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "square.and.pencil")
                    Text("Новый текстовый файл")
                }
            }
            .buttonStyle(SoftButton())

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                NavigationLink(value: Route.files(repo, "")) { Tile(icon: "folder.fill", title: "Файлы") }
                    .buttonStyle(PressStyle())
                NavigationLink(value: Route.runs(repo)) { Tile(icon: "bolt.fill", title: "Сборки") }
                    .buttonStyle(PressStyle())
                NavigationLink(value: Route.workflows(repo)) { Tile(icon: "play.fill", title: "Запуск workflow") }
                    .buttonStyle(PressStyle())
                if let u = URL(string: repo.htmlUrl) {
                    Link(destination: u) { Tile(icon: "safari.fill", title: "На GitHub") }
                        .buttonStyle(PressStyle())
                }
            }
        }
        .uploadSheets(repo: repo, dir: "", pick: $pick, text: $newText) {}
        .onAppear { RunWatcher.shared.watch(repo.fullName) }
        .confirmationDialog("Удалить \(repo.name)?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Удалить навсегда", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteRepo(repo)
                        await app.reloadRepos()
                        dismiss()
                    } catch {
                        if let m = msg(error) { self.error = m }
                    }
                }
            }
        } message: {
            Text("Это нельзя отменить.")
        }
        .errorAlert($error)
    }
}

// MARK: - Файлы

struct FilesView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    let path: String
    @State var items: [ContentItem] = []
    @State var loading = true
    @State var error: String?
    @State var pick = false
    @State var newText = false
    @State var showDelete = false
    @State var toDelete: ContentItem?

    var title: String {
        path.isEmpty ? "Файлы" : (path.split(separator: "/").last.map(String.init) ?? "Файлы")
    }

    var body: some View {
        Screen(title, subtitle: path.isEmpty ? repo.name : path, back: true, trailing: {
            Menu {
                Button { pick = true } label: { Label("Загрузить файлы", systemImage: "arrow.up.doc") }
                Button { newText = true } label: { Label("Новый текстовый файл", systemImage: "square.and.pencil") }
            } label: { GlassIcon("plus") }
        }) {
            Button { pick = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.doc.fill")
                    Text("Залить файлы сюда")
                }
            }
            .buttonStyle(BigButton())

            if loading {
                LoadingCard()
            } else if items.isEmpty {
                EmptyState(icon: "folder", text: "Здесь пока пусто")
            } else {
                ForEach(items) { item in
                    if item.isDir {
                        NavigationLink(value: Route.files(repo, item.path)) {
                            FileRow(item: item)
                        }
                        .buttonStyle(PressStyle())
                    } else {
                        NavigationLink(value: Route.file(repo, item)) {
                            FileRow(item: item)
                        }
                        .buttonStyle(PressStyle())
                        .contextMenu {
                            Button(role: .destructive) {
                                toDelete = item
                                showDelete = true
                            } label: { Label("Удалить файл", systemImage: "trash") }
                        }
                    }
                }
            }
        }
        .withRefresh { await load() }
        .task { await load() }
        .uploadSheets(repo: repo, dir: path, pick: $pick, text: $newText) {
            Task { await load() }
        }
        .confirmationDialog("Удалить файл?", isPresented: $showDelete,
                            titleVisibility: .visible, presenting: toDelete) { f in
            Button("Удалить \(f.name)", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteFile(repo, path: f.path, sha: f.sha)
                        await load()
                    } catch {
                        if let m = msg(error) { self.error = m }
                    }
                }
            }
        }
        .errorAlert($error)
    }

    func load() async {
        do {
            let list = try await app.client.contents(repo, path: path)
            items = list.sorted {
                ($0.isDir ? 0 : 1, $0.name.lowercased()) < ($1.isDir ? 0 : 1, $1.name.lowercased())
            }
        } catch let e as APIError where e.status == 404 {
            items = []
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loading = false
    }
}

struct FileRow: View {
    let item: ContentItem

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(name: item.isDir ? "folder.fill" : "doc.text.fill",
                      color: item.isDir ? nil : Color.gray)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                if !item.isDir, let s = item.size {
                    Text(fmtSize(s)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card(padding: 12)
    }
}

struct FileView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let repo: Repo
    let item: ContentItem
    @State var data: Data?
    @State var text: String?
    @State var loading = true
    @State var error: String?
    @State var showDelete = false

    var isImage: Bool {
        ["png", "jpg", "jpeg", "gif", "heic"].contains((item.name as NSString).pathExtension.lowercased())
    }

    var body: some View {
        Screen(item.name, subtitle: item.path, back: true, trailing: {
            Menu {
                if let t = text {
                    Button { UIPasteboard.general.string = t } label: {
                        Label("Скопировать текст", systemImage: "doc.on.doc")
                    }
                }
                if let h = item.htmlUrl, let u = URL(string: h) {
                    Link(destination: u) { Label("Открыть на GitHub", systemImage: "safari") }
                }
                Button(role: .destructive) { showDelete = true } label: {
                    Label("Удалить файл", systemImage: "trash")
                }
            } label: { GlassIcon("ellipsis") }
        }) {
            if loading {
                LoadingCard()
            } else if isImage, let d = data, let img = UIImage(data: d) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else if let t = text {
                Text(String(t.prefix(60_000)))
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .card()
                if t.count > 60_000 {
                    Text("Показано начало файла")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                EmptyState(icon: "doc", text: "Этот файл нельзя показать здесь\n\(fmtSize(item.size ?? 0))")
            }
        }
        .task { await load() }
        .confirmationDialog("Удалить файл?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Удалить \(item.name)", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteFile(repo, path: item.path, sha: item.sha)
                        dismiss()
                    } catch {
                        if let m = msg(error) { self.error = m }
                    }
                }
            }
        }
        .errorAlert($error)
    }

    func load() async {
        do {
            let d = try await app.client.fileData(repo, path: item.path)
            data = d
            if !isImage, d.count < 1_500_000 {
                text = String(data: d, encoding: .utf8)
            }
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loading = false
    }
}

// MARK: - Заливка файлов

struct PickedFile: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
}

struct UploadSheets: ViewModifier {
    let repo: Repo
    let dir: String
    @Binding var pick: Bool
    @Binding var text: Bool
    let onDone: () -> Void
    @State var picked: [PickedFile] = []
    @State var confirm = false
    @State var readError: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $pick, allowedContentTypes: [.item],
                          allowsMultipleSelection: true) { result in
                handle(result)
            }
            .sheet(isPresented: $confirm) {
                UploadSheet(repo: repo, dir: dir, files: picked, onDone: onDone)
            }
            .sheet(isPresented: $text) {
                NewTextFileSheet(repo: repo, dir: dir, onDone: onDone)
            }
            .errorAlert($readError)
    }

    func handle(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let e):
            readError = e.localizedDescription
        case .success(let urls):
            var files: [PickedFile] = []
            for u in urls {
                let ok = u.startAccessingSecurityScopedResource()
                defer { if ok { u.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: u) {
                    files.append(PickedFile(name: u.lastPathComponent, data: d))
                }
            }
            guard !files.isEmpty else {
                readError = "Не удалось прочитать файлы"
                return
            }
            picked = files
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { confirm = true }
        }
    }
}

extension View {
    func uploadSheets(repo: Repo, dir: String, pick: Binding<Bool>, text: Binding<Bool>,
                      onDone: @escaping () -> Void) -> some View {
        modifier(UploadSheets(repo: repo, dir: dir, pick: pick, text: text, onDone: onDone))
    }
}

struct UploadSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let repo: Repo
    let files: [PickedFile]
    let onDone: () -> Void
    @State var folder: String
    @State var message = "Добавлены файлы через Пушик"
    @State var busy = false
    @State var done = 0
    @State var errors: [String] = []

    init(repo: Repo, dir: String, files: [PickedFile], onDone: @escaping () -> Void) {
        self.repo = repo
        self.files = files
        self.onDone = onDone
        _folder = State(initialValue: dir)
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Залить файлы")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                            Text("\(repo.name) · \(repo.defaultBranch)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { dismiss() } label: { GlassIcon("xmark") }
                            .buttonStyle(.plain)
                    }
                    .padding(.top, 24)

                    FieldCard(icon: "folder", placeholder: "Папка (пусто — корень)", text: $folder)
                    FieldCard(icon: "text.bubble", placeholder: "Текст коммита", text: $message, code: false)

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(files) { f in
                            HStack(spacing: 10) {
                                Image(systemName: "doc.fill").foregroundStyle(.secondary)
                                Text(f.name).font(.subheadline).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(fmtSize(f.data.count)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .card()

                    if busy {
                        ProgressView(value: Double(done), total: Double(files.count))
                    }
                    ForEach(errors, id: \.self) { e in
                        Text(e).font(.footnote).foregroundStyle(Color.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task { await start() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Заливаю \(done)/\(files.count)" : "Залить \(files.count) шт.")
                        }
                    }
                    .buttonStyle(BigButton())
                    .disabled(busy)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    func start() async {
        busy = true
        errors = []
        done = 0
        let dir = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        for f in files {
            let p = dir.isEmpty ? f.name : dir + "/" + f.name
            do {
                try await app.client.putFile(repo, path: p, data: f.data, message: message)
                done += 1
            } catch {
                errors.append("\(f.name): \(error.localizedDescription)")
            }
        }
        busy = false
        onDone()
        if errors.isEmpty { dismiss() }
    }
}

struct NewTextFileSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let repo: Repo
    let dir: String
    let onDone: () -> Void
    @State var name = ""
    @State var content = ""
    @State var message = "Добавлен файл через Пушик"
    @State var busy = false
    @State var error: String?

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text("Новый файл")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Spacer()
                        Button { dismiss() } label: { GlassIcon("xmark") }
                            .buttonStyle(.plain)
                    }
                    .padding(.top, 24)

                    FieldCard(icon: "doc", placeholder: dir.isEmpty ? "Имя файла, например notes.txt" : "Имя файла в папке \(dir)", text: $name)
                    FieldCard(icon: "text.alignleft", placeholder: "Текст файла", text: $content, lines: 8)
                    FieldCard(icon: "text.bubble", placeholder: "Текст коммита", text: $message, code: false)

                    Button {
                        Task { await create() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) }
                            Text("Создать файл")
                        }
                    }
                    .buttonStyle(BigButton())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .errorAlert($error)
    }

    func create() async {
        busy = true
        let clean = name.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let p = dir.isEmpty ? clean : dir + "/" + clean
        do {
            try await app.client.putFile(repo, path: p, data: Data(content.utf8), message: message)
            busy = false
            onDone()
            dismiss()
        } catch {
            busy = false
            if let m = msg(error) { self.error = m }
        }
    }
}

// MARK: - Actions

@MainActor
final class RunsModel: ObservableObject {
    static let filters: [(String, String)] = [
        ("all", "Все"), ("success", "Успешно"), ("failure", "Ошибка"),
        ("in_progress", "Идёт"), ("cancelled", "Отмена")
    ]
    @Published var runs: [WorkflowRun] = []
    @Published var filter = "all"
    @Published var loading = true
    @Published var error: String?
    private var loadedFor = ""

    func load(_ api: GitHubAPI, _ repo: Repo) async {
        let key = repo.fullName + filter
        if key != loadedFor {
            runs = []
            loading = true
        }
        do {
            let r = try await api.runs(full: repo.fullName, status: filter == "all" ? nil : filter)
            runs = r
            loadedFor = key
            error = nil
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loading = false
    }

    func poll(_ api: GitHubAPI, _ repo: Repo) async {
        await load(api, repo)
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if Task.isCancelled { break }
            if runs.contains(where: { $0.isRunning }) {
                await load(api, repo)
            }
        }
    }
}

struct RunsBody: View {
    @ObservedObject var model: RunsModel
    let repo: Repo

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RunsModel.filters, id: \.0) { f in
                        Chip(text: f.1, selected: model.filter == f.0) { model.filter = f.0 }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)

            if let e = model.error, model.runs.isEmpty {
                Text(e).font(.footnote).foregroundStyle(Color.red).card()
            }
            if model.loading && model.runs.isEmpty {
                LoadingCard()
            } else if model.runs.isEmpty && model.error == nil {
                EmptyState(icon: "bolt.slash", text: "Запусков не найдено")
            } else {
                ForEach(model.runs) { run in
                    NavigationLink(value: Route.run(repo, run)) {
                        RunRow(run: run)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
}

struct RunRow: View {
    let run: WorkflowRun

    var body: some View {
        let s = statusInfo(run.status, run.conclusion)
        HStack(spacing: 12) {
            Image(systemName: s.icon)
                .font(.system(size: 24))
                .foregroundStyle(s.color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(run.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                Text(joinParts(["#\(run.runNumber)", run.headBranch, run.event]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(joinParts([s.text, fmtDate(run.createdAt)]))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card()
    }
}

struct ActionsView: View {
    @EnvironmentObject var app: AppState
    @AppStorage("actionsRepo") var repoName = ""
    @StateObject var model = RunsModel()

    var repo: Repo? {
        app.repos.first { $0.fullName == repoName } ?? app.repos.first
    }

    var body: some View {
        Screen("Actions", trailing: {
            if let repo {
                NavigationLink(value: Route.workflows(repo)) { GlassIcon("play.fill") }
                    .buttonStyle(.plain)
            }
        }) {
            if let repo {
                Menu {
                    ForEach(app.repos) { r in
                        Button(r.name) { repoName = r.fullName }
                    }
                } label: {
                    HStack(spacing: 12) {
                        IconBadge(name: "shippingbox.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Репозиторий").font(.caption).foregroundStyle(.secondary)
                            Text(repo.name)
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.primary)
                        }
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .card()
                }
                RunsBody(model: model, repo: repo)
            } else {
                EmptyState(icon: "shippingbox", text: "Сначала появится список репозиториев")
            }
        }
        .withTabBar()
        .withRefresh {
            if let repo { await model.load(app.client, repo) }
        }
        .task(id: (repo?.fullName ?? "") + model.filter) {
            guard let repo else { return }
            RunWatcher.shared.watch(repo.fullName)
            await model.poll(app.client, repo)
        }
    }
}

struct RunsListView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    @StateObject var model = RunsModel()

    var body: some View {
        Screen("Сборки", subtitle: repo.name, back: true, trailing: {
            NavigationLink(value: Route.workflows(repo)) { GlassIcon("play.fill") }
                .buttonStyle(.plain)
        }) {
            RunsBody(model: model, repo: repo)
        }
        .withRefresh { await model.load(app.client, repo) }
        .task(id: model.filter) {
            RunWatcher.shared.watch(repo.fullName)
            await model.poll(app.client, repo)
        }
    }
}

struct RunDetailView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let repo: Repo
    @State var run: WorkflowRun
    @State var jobs: [Job] = []
    @State var artifacts: [Artifact] = []
    @State var loaded = false
    @State var error: String?
    @State var shared: SharedFile?
    @State var downloading: Int?
    @State var showDelete = false

    init(repo: Repo, run: WorkflowRun) {
        self.repo = repo
        _run = State(initialValue: run)
    }

    var body: some View {
        Screen("Запуск #\(run.runNumber)", subtitle: run.title, back: true, trailing: {
            Menu {
                if run.isRunning {
                    Button { Task { await act { try await app.client.cancel(repo, runId: run.id) } } } label: {
                        Label("Отменить", systemImage: "stop.circle")
                    }
                } else {
                    Button { Task { await act { try await app.client.rerun(repo, runId: run.id) } } } label: {
                        Label("Перезапустить", systemImage: "arrow.clockwise")
                    }
                }
                if let u = URL(string: run.htmlUrl) {
                    Link(destination: u) { Label("Открыть на GitHub", systemImage: "safari") }
                }
                Button(role: .destructive) { showDelete = true } label: {
                    Label("Удалить запуск", systemImage: "trash")
                }
            } label: { GlassIcon("ellipsis") }
        }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StatusBadge(status: run.status, conclusion: run.conclusion)
                    Spacer()
                    if let d = fmtDuration(run.runStartedAt ?? run.createdAt, run.updatedAt), !run.isRunning {
                        Label(d, systemImage: "timer").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(run.title).font(.subheadline.weight(.semibold))
                HStack(spacing: 14) {
                    Label(run.headBranch ?? "—", systemImage: "arrow.triangle.branch")
                    Label(String(run.headSha.prefix(7)), systemImage: "number")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(joinParts([run.event, fmtDate(run.createdAt)]))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .card()

            if !loaded {
                LoadingCard()
            }
            ForEach(jobs) { job in
                JobCard(repo: repo, job: job)
            }
            if !artifacts.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Артефакты").font(.headline)
                    ForEach(artifacts) { a in
                        HStack(spacing: 12) {
                            IconBadge(name: "shippingbox.fill")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(a.expired ? "Срок хранения истёк" : fmtSize(a.sizeInBytes))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                            if downloading == a.id {
                                ProgressView()
                            } else if !a.expired {
                                Button { Task { await download(a) } } label: {
                                    GlassIcon("arrow.down")
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .card()
            }
        }
        .withRefresh { await load() }
        .task {
            await load()
            while !Task.isCancelled && run.isRunning {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled { break }
                await load()
            }
        }
        .sheet(item: $shared) { f in ShareSheet(items: [f.url]) }
        .confirmationDialog("Удалить запуск?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteRun(repo, runId: run.id)
                        dismiss()
                    } catch {
                        if let m = msg(error) { self.error = m }
                    }
                }
            }
        }
        .errorAlert($error)
    }

    func load() async {
        let api = app.client
        do {
            let r = try await api.run(repo, id: run.id)
            let j = try await api.jobs(repo, runId: run.id)
            let a = try await api.artifacts(repo, runId: run.id)
            run = r
            jobs = j
            artifacts = a
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loaded = true
    }

    func act(_ f: () async throws -> Void) async {
        do {
            try await f()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await load()
        } catch {
            if let m = msg(error) { self.error = m }
        }
    }

    func download(_ a: Artifact) async {
        downloading = a.id
        do {
            let url = try await app.client.downloadArtifact(repo, a)
            shared = SharedFile(url: url)
        } catch {
            if let m = msg(error) { self.error = m }
        }
        downloading = nil
    }
}

struct JobCard: View {
    let repo: Repo
    let job: Job

    var body: some View {
        let s = statusInfo(job.status, job.conclusion)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: s.icon)
                    .font(.system(size: 22))
                    .foregroundStyle(s.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.name).font(.subheadline.weight(.semibold))
                    Text(joinParts([s.text, fmtDuration(job.startedAt, job.completedAt)]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if let steps = job.steps, !steps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(steps) { st in
                        let ss = statusInfo(st.status, st.conclusion)
                        HStack(spacing: 8) {
                            Image(systemName: ss.icon)
                                .font(.system(size: 13))
                                .foregroundStyle(ss.color)
                                .frame(width: 18)
                            Text(st.name).font(.footnote).lineLimit(2)
                            Spacer(minLength: 6)
                            if let d = fmtDuration(st.startedAt, st.completedAt) {
                                Text(d).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            NavigationLink(value: Route.log(repo, job)) {
                HStack {
                    Image(systemName: "text.alignleft")
                    Text("Смотреть лог")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.footnote.weight(.semibold))
            }
            .buttonStyle(SoftButton())
        }
        .card()
    }
}

// MARK: - Логи

func cleanLog(_ s: String) -> [String] {
    let lines = s.replacingOccurrences(of: "\r", with: "")
        .split(separator: "\n", omittingEmptySubsequences: false)
    var out: [String] = []
    out.reserveCapacity(lines.count)
    for sub in lines {
        var l = String(sub)
        if l.count > 20, l.prefix(4).allSatisfy({ $0.isNumber }),
           l.dropFirst(10).first == "T", let sp = l.firstIndex(of: " ") {
            l = String(l[l.index(after: sp)...])
        }
        if l.hasPrefix("##[endgroup]") { continue }
        if l.hasPrefix("##[group]") { l = "▸ " + l.dropFirst(9) }
        out.append(l)
    }
    return out
}

struct LogView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.accent) var accent
    let repo: Repo
    let job: Job
    @State var lines: [String] = []
    @State var loading = true
    @State var onlyErrors = false
    @State var showAll = false
    @State var error: String?

    func isError(_ l: String) -> Bool {
        l.hasPrefix("##[error]") || l.localizedCaseInsensitiveContains("error")
    }

    var shown: [String] {
        var l = lines
        if onlyErrors { l = l.filter { isError($0) } }
        if !showAll && l.count > 600 { return Array(l.suffix(600)) }
        return l
    }

    func color(_ l: String) -> Color {
        if l.hasPrefix("##[error]") { return Color.red }
        if l.hasPrefix("##[warning]") { return Color.orange }
        if l.hasPrefix("▸") { return accent }
        return Color.primary.opacity(0.85)
    }

    var body: some View {
        Screen("Лог", subtitle: job.name, back: true, trailing: {
            HStack(spacing: 8) {
                Button { UIPasteboard.general.string = lines.joined(separator: "\n") } label: {
                    GlassIcon("doc.on.doc")
                }
                .buttonStyle(.plain)
                Button { Task { await load() } } label: { GlassIcon("arrow.clockwise") }
                    .buttonStyle(.plain)
            }
        }) {
            HStack(spacing: 8) {
                Chip(text: "Только ошибки", selected: onlyErrors) { onlyErrors.toggle() }
                if lines.count > 600 {
                    Chip(text: showAll ? "Только конец" : "Показать всё (\(lines.count))", selected: showAll) {
                        showAll.toggle()
                    }
                }
                Spacer(minLength: 0)
            }
            if loading {
                LoadingCard()
            } else if shown.isEmpty {
                EmptyState(icon: "text.alignleft", text: onlyErrors ? "Ошибок в логе нет" : "Лог пока пуст")
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, l in
                        Text(l)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(color(l))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .card(padding: 12)
            }
        }
        .task { await load() }
        .errorAlert($error)
    }

    func load() async {
        do {
            let t = try await app.client.jobLog(repo, jobId: job.id)
            lines = cleanLog(t)
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loading = false
    }
}

// MARK: - Запуск workflow

struct WorkflowsView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    @State var workflows: [Workflow] = []
    @State var branches: [Branch] = []
    @State var loading = true
    @State var pending: Workflow?
    @State var showPick = false
    @State var showDone = false
    @State var error: String?

    var body: some View {
        Screen("Запуск", subtitle: repo.name, back: true) {
            if loading {
                LoadingCard()
            } else if workflows.isEmpty {
                EmptyState(icon: "play.slash", text: "В репозитории нет workflow")
            } else {
                ForEach(workflows) { w in
                    HStack(spacing: 12) {
                        IconBadge(name: "gearshape.2.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(w.path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if w.state == "active" {
                            Button {
                                pending = w
                                showPick = true
                            } label: {
                                Text("Запустить")
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text("Выключен").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .card()
                }
            }
        }
        .withRefresh { await load() }
        .task { await load() }
        .confirmationDialog("Выберите ветку", isPresented: $showPick,
                            titleVisibility: .visible, presenting: pending) { w in
            let names = branches.isEmpty ? [repo.defaultBranch] : branches.prefix(12).map { $0.name }
            ForEach(names, id: \.self) { b in
                Button(b) { Task { await run(w, b) } }
            }
        }
        .alert("Готово", isPresented: $showDone) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Запуск отправлен. Через пару секунд он появится в списке сборок.")
        }
        .errorAlert($error)
    }

    func load() async {
        let api = app.client
        do {
            workflows = try await api.workflows(repo)
            branches = (try? await api.branches(repo)) ?? []
        } catch {
            if let m = msg(error) { self.error = m }
        }
        loading = false
    }

    func run(_ w: Workflow, _ branch: String) async {
        do {
            try await app.client.dispatch(repo, workflowId: w.id, ref: branch)
            showDone = true
        } catch {
            if let m = msg(error) {
                self.error = m.contains("workflow_dispatch")
                    ? "В этом workflow нет триггера workflow_dispatch"
                    : m
            }
        }
    }
}

// MARK: - Профиль

struct ProfileView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var theme: ThemeStore
    @AppStorage("notify") var notify = true

    var body: some View {
        Screen("Профиль") {
            HStack(spacing: 14) {
                AsyncImage(url: URL(string: app.user?.avatarUrl ?? "")) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color.gray.opacity(0.2)
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.user?.name ?? app.user?.login ?? "—")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("@\(app.user?.login ?? "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(app.repos.count) репозиториев")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .card()

            VStack(alignment: .leading, spacing: 14) {
                Text("Цвет приложения").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 12)], spacing: 12) {
                    ForEach(Palette.accents) { o in
                        let on = theme.accentIndex == o.id
                        Button {
                            withAnimation(.snappy) { theme.accentIndex = o.id }
                        } label: {
                            Circle()
                                .fill(o.color)
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if on {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(Color.white)
                                    }
                                }
                                .padding(4)
                                .overlay(Circle().stroke(o.color, lineWidth: 2.5).opacity(on ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Тема").font(.headline).padding(.top, 4)
                Segmented(options: ["Система", "Светлая", "Тёмная"], selection: $theme.mode)
            }
            .card()

            ToggleCard(icon: "bell.fill", title: "Уведомления о сборках",
                       subtitle: "Когда запуск завершился (пока приложение открыто)", isOn: $notify)
                .onChange(of: notify) { _, new in
                    if new { NotificationDelegate.requestAccess() }
                }

            NavigationLink(value: Route.feedback) {
                MenuRow(icon: "ladybug.fill", title: "Баги и предложения",
                        subtitle: "Написать разработчику")
            }
            .buttonStyle(PressStyle())

            if let u = URL(string: app.user?.htmlUrl ?? "https://github.com") {
                Link(destination: u) {
                    MenuRow(icon: "safari.fill", title: "Профиль на GitHub", subtitle: "Открыть в браузере")
                }
                .buttonStyle(PressStyle())
            }

            Button(role: .destructive) { app.logout() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                    Text("Выйти")
                }
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.red.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressStyle())

            Text("Пушик \(Config.version)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
        .withTabBar()
    }
}

// MARK: - Баги и предложения

struct FeedbackView: View {
    @EnvironmentObject var app: AppState
    @State var kind = 0
    @State var title = ""
    @State var text = ""
    @State var withInfo = true
    @State var busy = false
    @State var error: String?
    @State var created: Issue?
    @State var mine: [Issue] = []

    var valid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        Screen("Баги и идеи", subtitle: "Придёт разработчику", back: true) {
            Segmented(options: ["Баг", "Идея"], selection: $kind)
            FieldCard(icon: "textformat",
                      placeholder: kind == 0 ? "Коротко: что сломалось" : "Коротко: что добавить",
                      text: $title, code: false)
            FieldCard(icon: "text.alignleft",
                      placeholder: kind == 0 ? "Что делали и что пошло не так" : "Опишите идею подробнее",
                      text: $text, lines: 5, code: false)
            ToggleCard(icon: "iphone", title: "Приложить данные устройства",
                       subtitle: "Версия iOS и приложения", isOn: $withInfo)

            Button {
                Task { await send() }
            } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().tint(.white) }
                    Text("Отправить")
                }
            }
            .buttonStyle(BigButton())
            .disabled(!valid || busy)

            if !mine.isEmpty {
                Text("Ваши обращения")
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                ForEach(mine) { i in
                    if let u = URL(string: i.htmlUrl) {
                        Link(destination: u) {
                            HStack(spacing: 12) {
                                IconBadge(name: i.state == "open" ? "circle.dotted" : "checkmark.circle.fill",
                                          color: i.state == "open" ? Color.orange : Color.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(i.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(2)
                                    Text(joinParts(["#\(i.number)", i.state == "open" ? "Открыто" : "Закрыто", fmtDate(i.createdAt)]))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .card()
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
        .task { await loadMine() }
        .alert("Спасибо!", isPresented: Binding(
            get: { created != nil },
            set: { if !$0 { created = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Обращение #\(created?.number ?? 0) отправлено разработчику.")
        }
        .errorAlert($error)
    }

    func send() async {
        busy = true
        let prefix = kind == 0 ? "[Баг] " : "[Идея] "
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if withInfo {
            body += "\n\n---\nПушик \(Config.version) · iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)"
        }
        do {
            let i = try await app.client.createIssue(
                title: prefix + title.trimmingCharacters(in: .whitespaces),
                body: body, label: kind == 0 ? "bug" : "enhancement")
            created = i
            title = ""
            text = ""
            await loadMine()
        } catch {
            if let m = msg(error) { self.error = m }
        }
        busy = false
    }

    func loadMine() async {
        guard let login = app.user?.login else { return }
        if let list = try? await app.client.myIssues(login: login) { mine = list }
    }
}
