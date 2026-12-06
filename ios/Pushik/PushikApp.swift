// Пушик 1.4 — клиент GitHub для iOS (SwiftUI)
import SwiftUI
import UIKit
import Combine
import Security
import Compression
import UserNotifications
import UniformTypeIdentifiers

// MARK: - Утилиты

enum Config { static let version = "1.4" }

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func ok() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func fail() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

enum Fmt {
    static let rel: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.unitsStyle = .short
        return f
    }()
    static func ago(_ d: Date?) -> String {
        guard let d else { return "" }
        return rel.localizedString(for: d, relativeTo: Date())
    }
    static func size(_ b: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file)
    }
}

func joinPath(_ dir: String, _ name: String) -> String {
    var n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    while n.hasPrefix("/") { n.removeFirst() }
    return dir.isEmpty ? n : dir + "/" + n
}

func errText(_ e: Error) -> String {
    if let u = e as? URLError {
        switch u.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut:
            return "Нет соединения с интернетом"
        default:
            break
        }
    }
    return (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
}

func isCancel(_ e: Error) -> Bool {
    e is CancellationError || (e as? URLError)?.code == .cancelled
}

func copyToClipboard(_ s: String) { UIPasteboard.general.string = s }

// MARK: - Тема

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum Palette {
    static let accents: [(name: String, hex: UInt32)] = [
        ("Синий", 0x007AFF), ("Фиолетовый", 0xAF52DE), ("Розовый", 0xFF2D55),
        ("Красный", 0xFF3B30), ("Оранжевый", 0xFF9500), ("Жёлтый", 0xFFCC00),
        ("Зелёный", 0x34C759), ("Бирюзовый", 0x30B0C7), ("Графит", 0x636366)
    ]

    // Кружки для меню рисуются один раз — меню открывается без лагов
    static let dots: [UIImage] = accents.map { a in
        let s: CGFloat = 22
        let img = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { _ in
            UIColor(red: CGFloat((a.hex >> 16) & 0xFF) / 255,
                    green: CGFloat((a.hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(a.hex & 0xFF) / 255, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: s, height: s)).fill()
        }
        return img.withRenderingMode(.alwaysOriginal)
    }

    static let modes = ["Как в системе", "Светлая", "Тёмная"]
    static let modeIcons = ["circle.lefthalf.filled", "sun.max", "moon"]
}

enum Theme {
    static let bg = Color(UIColor.systemGroupedBackground)
    static let card = Color(UIColor.secondarySystemGroupedBackground)
    static let faint = Color(UIColor.tertiaryLabel)
    // Крупное скругление как в новых iOS
    static let radius: CGFloat = 24
}

final class ThemeStore: ObservableObject {
    @Published var accentIndex: Int { didSet { UserDefaults.standard.set(accentIndex, forKey: "accent") } }
    @Published var mode: Int { didSet { UserDefaults.standard.set(mode, forKey: "mode") } }

    init() {
        let d = UserDefaults.standard
        accentIndex = min(max(d.integer(forKey: "accent"), 0), Palette.accents.count - 1)
        mode = min(max(d.integer(forKey: "mode"), 0), 2)
    }

    var accent: Color { Color(hex: Palette.accents[accentIndex].hex) }
    var scheme: ColorScheme? {
        switch mode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }
}

// MARK: - Модели

struct User: Codable {
    let login: String
    let name: String?
    let avatar_url: String?
}

struct Repo: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let full_name: String
    let description: String?
    let isPrivate: Bool
    let language: String?
    let stargazers_count: Int
    let updated_at: Date?
    let default_branch: String

    enum CodingKeys: String, CodingKey {
        case id, name, full_name, description, language, stargazers_count, updated_at, default_branch
        case isPrivate = "private"
    }
}

struct Item: Codable, Identifiable, Hashable {
    let name: String
    let path: String
    let sha: String
    let size: Int
    let type: String
    var id: String { path }
}

struct FileBlob: Codable {
    let sha: String
    let content: String?
    let encoding: String?
}

struct PutResp: Codable {
    struct C: Codable { let sha: String }
    let content: C
}

struct RunsResp: Codable { let workflow_runs: [Run] }

struct Run: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let display_title: String?
    let status: String?
    let conclusion: String?
    let run_number: Int
    let head_branch: String?
    let event: String?
    let created_at: Date?
    var title: String { display_title ?? name ?? "Сборка" }
}

struct JobsResp: Codable { let jobs: [Job] }

struct Job: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let status: String?
    let conclusion: String?
    let steps: [Step]?
}

struct Step: Codable, Hashable {
    let name: String
    let status: String?
    let conclusion: String?
    let number: Int
}

struct ArtsResp: Codable { let artifacts: [Artifact] }

struct Artifact: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let size_in_bytes: Int
    let expired: Bool
}

struct WfResp: Codable { let workflows: [Workflow] }

struct Workflow: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let path: String
    let state: String
}

struct RunItem: Identifiable, Hashable {
    let repo: Repo
    let run: Run
    var id: Int { run.id }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct Pending: Identifiable {
    let id = UUID()
    var name: String
    var data: Data
}

// MARK: - GitHub API

struct APIError: LocalizedError {
    var msg: String
    var code = 0
    var errorDescription: String? { msg }
}

final class GitHubAPI {
    let token: String
    init(token: String) { self.token = token }

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 40
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static func enc(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true)
            .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
    }

    func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
        let full = path.hasPrefix("http") ? path : "https://api.github.com" + path
        guard let url = URL(string: full) else { throw APIError(msg: "Неверный адрес") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body {
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await GitHubAPI.session.data(for: r)
        guard let h = resp as? HTTPURLResponse else { throw APIError(msg: "Нет ответа от сервера") }
        guard (200..<300).contains(h.statusCode) else {
            var m = ""
            if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let s = o["message"] as? String { m = s }
            switch h.statusCode {
            case 401: throw APIError(msg: "Токен не подходит или истёк", code: 401)
            case 403: throw APIError(msg: "Нет прав или лимит запросов. \(m)", code: 403)
            case 404: throw APIError(msg: "Не найдено. Проверьте права токена", code: 404)
            default: throw APIError(msg: "Ошибка \(h.statusCode): \(m)", code: h.statusCode)
            }
        }
        return data
    }

    func get<T: Decodable>(_ path: String, _ t: T.Type) async throws -> T {
        let d = try await request("GET", path)
        return try GitHubAPI.decoder.decode(T.self, from: d)
    }

    @discardableResult
    func putFile(_ repo: Repo, path: String, data: Data, message: String, sha knownSha: String? = nil) async throws -> String? {
        let ep = "/repos/\(repo.full_name)/contents/\(GitHubAPI.enc(path))"
        var sha = knownSha
        if sha == nil,
           let d = try? await request("GET", ep + "?ref=\(GitHubAPI.enc(repo.default_branch))"),
           let b = try? GitHubAPI.decoder.decode(FileBlob.self, from: d) {
            sha = b.sha
        }
        var body: [String: Any] = [
            "message": message,
            "content": data.base64EncodedString(),
            "branch": repo.default_branch
        ]
        if let sha { body["sha"] = sha }
        let out = try await request("PUT", ep, body: body)
        return (try? GitHubAPI.decoder.decode(PutResp.self, from: out))?.content.sha
    }

    func deleteFile(_ repo: Repo, item: Item) async throws {
        let ep = "/repos/\(repo.full_name)/contents/\(GitHubAPI.enc(item.path))"
        _ = try await request("DELETE", ep, body: [
            "message": "Удалить \(item.name)",
            "sha": item.sha,
            "branch": repo.default_branch
        ])
    }

    func deleteRepo(_ repo: Repo) async throws {
        _ = try await request("DELETE", "/repos/\(repo.full_name)")
    }
}

// MARK: - Keychain

enum Keychain {
    static let service = "com.letniyev.pushik"

    static func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "token"]
    }

    static func save(_ s: String) {
        SecItemDelete(base() as CFDictionary)
        var q = base()
        q[kSecValueData as String] = Data(s.utf8)
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(s, forKey: "token_fallback")
        }
    }

    static func load() -> String? {
        var q = base()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: "token_fallback")
    }

    static func clear() {
        SecItemDelete(base() as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "token_fallback")
    }
}

// MARK: - Уведомления

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@MainActor
final class RunWatcher {
    static let shared = RunWatcher()
    private var watched: [Int: (repo: String, title: String)] = [:]
    private var loop: Task<Void, Never>?

    var enabled: Bool { UserDefaults.standard.object(forKey: "notify") as? Bool ?? true }

    func watch(api: GitHubAPI, repo: String, run: Run) {
        guard enabled, run.status != "completed" else { return }
        watched[run.id] = (repo, run.title)
        guard loop == nil else { return }
        loop = Task {
            while !Task.isCancelled && !watched.isEmpty {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                for (id, w) in watched {
                    if let r = try? await api.get("/repos/\(w.repo)/actions/runs/\(id)", Run.self),
                       r.status == "completed" {
                        watched[id] = nil
                        notify(title: w.title, conclusion: r.conclusion)
                    }
                }
            }
            loop = nil
        }
    }

    private func notify(title: String, conclusion: String?) {
        let c = UNMutableNotificationContent()
        c.title = "Сборка завершена"
        c.body = "\(title) — \(runStyle("completed", conclusion).text)"
        c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

// MARK: - Состояние приложения

@MainActor
final class AppState: ObservableObject {
    @Published var api: GitHubAPI?
    @Published var user: User?
    @Published var repos: [Repo] = []
    @Published var loadingRepos = false
    @Published var loaded = false

    init() {
        if let t = Keychain.load(), !t.isEmpty {
            api = GitHubAPI(token: t)
            Task { await bootstrap() }
        }
    }

    func bootstrap() async {
        guard let api else { return }
        do {
            user = try await api.get("/user", User.self)
        } catch {
            if (error as? APIError)?.code == 401 { logout(); return }
        }
        await loadRepos()
    }

    func login(_ token: String) async throws {
        let a = GitHubAPI(token: token)
        let u = try await a.get("/user", User.self)
        Keychain.save(token)
        user = u
        api = a
        await loadRepos()
    }

    func logout() {
        Keychain.clear()
        api = nil
        user = nil
        repos = []
        loaded = false
    }

    func loadRepos() async {
        guard let api else { return }
        loadingRepos = true
        defer { loadingRepos = false; loaded = true }
        var all: [Repo] = []
        do {
            for page in 1...5 {
                let part = try await api.get("/user/repos?per_page=100&sort=updated&page=\(page)", [Repo].self)
                all += part
                if part.count < 100 { break }
            }
            repos = all
        } catch {
            if !isCancel(error), !all.isEmpty { repos = all }
        }
    }

    func deleteRepo(_ r: Repo) async throws {
        guard let api else { return }
        try await api.deleteRepo(r)
        withAnimation { repos.removeAll { $0.id == r.id } }
    }
}

// MARK: - Zip

enum ZipReader {
    static func u16(_ d: Data, _ o: Int) -> Int {
        Int(d[o]) | Int(d[o + 1]) << 8
    }
    static func u32(_ d: Data, _ o: Int) -> Int {
        Int(d[o]) | Int(d[o + 1]) << 8 | Int(d[o + 2]) << 16 | Int(d[o + 3]) << 24
    }

    static func extract(_ input: Data) throws -> [(String, Data)] {
        let d = Data(input)
        guard d.count > 22 else { throw APIError(msg: "Архив повреждён") }
        var e = d.count - 22
        while e >= 0 && u32(d, e) != 0x06054b50 { e -= 1 }
        guard e >= 0 else { throw APIError(msg: "Архив повреждён") }
        let count = u16(d, e + 10)
        var p = u32(d, e + 16)
        var out: [(String, Data)] = []
        for _ in 0..<count {
            guard p + 46 <= d.count, u32(d, p) == 0x02014b50 else { break }
            let method = u16(d, p + 10)
            let csize = u32(d, p + 20)
            let usize = u32(d, p + 24)
            let nlen = u16(d, p + 28)
            let elen = u16(d, p + 30)
            let clen = u16(d, p + 32)
            let lho = u32(d, p + 42)
            guard p + 46 + nlen <= d.count else { break }
            let name = String(decoding: d.subdata(in: (p + 46)..<(p + 46 + nlen)), as: UTF8.self)
            p += 46 + nlen + elen + clen
            if name.hasSuffix("/") { continue }
            guard lho + 30 <= d.count else { continue }
            let start = lho + 30 + u16(d, lho + 26) + u16(d, lho + 28)
            guard start + csize <= d.count else { continue }
            let raw = d.subdata(in: start..<(start + csize))
            if method == 0 {
                out.append((name, raw))
            } else if method == 8, csize > 0, usize > 0 {
                var dst = [UInt8](repeating: 0, count: usize)
                let n = raw.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                    dst.withUnsafeMutableBytes { (dp: UnsafeMutableRawBufferPointer) -> Int in
                        compression_decode_buffer(
                            dp.bindMemory(to: UInt8.self).baseAddress!, usize,
                            src.bindMemory(to: UInt8.self).baseAddress!, csize,
                            nil, COMPRESSION_ZLIB)
                    }
                }
                if n > 0 { out.append((name, Data(dst.prefix(n)))) }
            }
        }
        return out
    }
}

enum ArtifactFiles {
    static func prepare(_ zip: Data, fallback: String) throws -> [URL] {
        let files = try ZipReader.extract(zip)
        guard !files.isEmpty else { throw APIError(msg: "Архив пустой") }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pushik-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (name, data) in files {
            let n = (name as NSString).lastPathComponent
            let u = dir.appendingPathComponent(n.isEmpty ? fallback : n)
            try data.write(to: u)
            urls.append(u)
        }
        return urls
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Стили сборок и файлов

struct RunStyle {
    let symbol: String
    let color: Color
    let text: String
}

func runStyle(_ status: String?, _ conclusion: String?) -> RunStyle {
    if status != "completed" {
        if status == "in_progress" {
            return RunStyle(symbol: "arrow.triangle.2.circlepath", color: .orange, text: "Идёт")
        }
        return RunStyle(symbol: "clock.fill", color: Color(UIColor.systemGray), text: "В очереди")
    }
    switch conclusion {
    case "success": return RunStyle(symbol: "checkmark", color: .green, text: "Успешно")
    case "failure": return RunStyle(symbol: "xmark", color: .red, text: "Ошибка")
    case "cancelled": return RunStyle(symbol: "minus", color: Color(UIColor.systemGray), text: "Отменено")
    case "skipped": return RunStyle(symbol: "forward.fill", color: Color(UIColor.systemGray), text: "Пропущено")
    default: return RunStyle(symbol: "questionmark", color: Color(UIColor.systemGray), text: conclusion ?? "—")
    }
}

func fileStyle(_ name: String) -> (String, Color) {
    let ext = (name as NSString).pathExtension.lowercased()
    switch ext {
    case "swift", "dart", "kt", "java": return ("chevron.left.forwardslash.chevron.right", .orange)
    case "yml", "yaml", "json", "toml": return ("gearshape.fill", .purple)
    case "md", "txt": return ("doc.text.fill", Color(UIColor.systemGray))
    case "png", "jpg", "jpeg", "gif", "svg": return ("photo.fill", .pink)
    case "ipa", "zip", "apk": return ("shippingbox.fill", .brown)
    default: return ("doc.fill", .blue)
    }
}

// MARK: - Общие компоненты

// Размывающий фейд-шапка: закрывает всю шапку и плавно уходит вниз
struct TopBlur: View {
    var fade: CGFloat = 70
    var body: some View {
        GeometryReader { g in
            let top = max(g.frame(in: .global).minY, 0)
            let h = top + fade
            Rectangle()
                .fill(.ultraThinMaterial)
                .frame(height: h)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: top / max(h, 1)),
                            .init(color: .black.opacity(0), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom)
                )
                .offset(y: -top)
        }
        .allowsHitTesting(false)
    }
}

struct NoEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

extension View {
    // Общий вид экрана: заголовок по центру, скруглённый; вместо шторки — размытие
    func screen(_ title: String) -> some View {
        self
            .overlay(alignment: .top) { TopBlur() }
            .modifier(NoEdgeEffect())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
            }
    }

    func toast(_ t: Binding<String?>) -> some View {
        modifier(ToastModifier(text: t))
    }
}

struct ToastModifier: ViewModifier {
    @Binding var text: String?
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let t = text {
                    Text(t)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task(id: t) {
                            try? await Task.sleep(nanoseconds: 2_400_000_000)
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { text = nil }
                        }
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: text)
    }
}

// Крупные скругления у блоков списка
enum CellPos {
    case only, first, middle, last
    static func at(_ i: Int, _ n: Int) -> CellPos {
        if n <= 1 { return .only }
        if i == 0 { return .first }
        if i == n - 1 { return .last }
        return .middle
    }
}

struct CellBG: View {
    let pos: CellPos
    var body: some View {
        let top: CGFloat = (pos == .only || pos == .first) ? Theme.radius : 0
        let bottom: CGFloat = (pos == .only || pos == .last) ? Theme.radius : 0
        UnevenRoundedRectangle(topLeadingRadius: top,
                               bottomLeadingRadius: bottom,
                               bottomTrailingRadius: bottom,
                               topTrailingRadius: top,
                               style: .continuous)
            .fill(Theme.card)
    }
}

extension View {
    func cell(_ pos: CellPos) -> some View {
        listRowBackground(CellBG(pos: pos))
    }
}

// Цветной значок как в «Настройках» iOS
struct Badge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

struct IconRow: View {
    let symbol: String
    let color: Color
    let title: String
    var sub: String?
    var titleColor: Color = .primary
    var body: some View {
        HStack(spacing: 12) {
            Badge(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(titleColor).lineLimit(1)
                if let sub {
                    Text(sub).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// Плашки сортировки — крупные, уходят за край экрана
struct ChipBar: View {
    let items: [String]
    @Binding var selection: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items.indices, id: \.self) { i in
                    Button {
                        Haptic.tap()
                        withAnimation(.easeOut(duration: 0.2)) { selection = i }
                    } label: {
                        Text(items[i])
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(selection == i ? Color.white : Color.primary)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(selection == i ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.card),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 2)
        }
    }
}

// Своя строка поиска — закреплена, не прыгает при обновлении
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Theme.card, in: Capsule())
    }
}

extension View {
    // Строка списка без фона и отступов — для плашек
    func bareRow() -> some View {
        self.listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

struct EmptyRow: View {
    let symbol: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 36, weight: .semibold)).foregroundStyle(Theme.faint)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct LoadingRow: View {
    var body: some View {
        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}

struct EditorBox: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 14, design: .monospaced))
            .scrollContentBackground(.hidden)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

// MARK: - Навигация

enum Route: Hashable {
    case repo(Repo)
    case files(Repo, String)
    case file(Repo, Item)
    case runs(Repo)
    case run(Repo, Run)
    case workflows(Repo)
    case log(Repo, Job)
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .repo(let r): RepoDetailView(repo: r)
        case .files(let r, let p): FilesView(repo: r, dir: p)
        case .file(let r, let i): FileView(repo: r, item: i)
        case .runs(let r): RunsListView(repo: r)
        case .run(let r, let run): RunDetailView(repo: r, run: run)
        case .workflows(let r): WorkflowsView(repo: r)
        case .log(let r, let j): LogView(repo: r, job: j)
        }
    }
}

// MARK: - Приложение

@main
struct PushikApp: App {
    @StateObject private var app = AppState()
    @StateObject private var theme = ThemeStore()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(theme)
                .tint(theme.accent)
                .preferredColorScheme(theme.scheme)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Group {
            if app.api == nil { LoginView() } else { MainTabs() }
        }
        .animation(.easeInOut(duration: 0.3), value: app.api == nil)
    }
}

// Нижний бар-островок как в новых iOS
struct IslandBar: View {
    @Binding var tab: Int
    @Namespace private var ns
    let items: [(title: String, icon: String)] = [
        ("Репозитории", "shippingbox.fill"),
        ("Сборки", "hammer.fill"),
        ("Профиль", "person.crop.circle.fill")
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    if tab != i {
                        Haptic.tap()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { tab = i }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: items[i].icon).font(.system(size: 19, weight: .semibold))
                        Text(items[i].title).font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(tab == i ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background {
                        if tab == i {
                            Capsule()
                                .fill(Color.primary.opacity(0.08))
                                .matchedGeometryEffect(id: "sel", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.15), radius: 18, x: 0, y: 6)
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }
}

extension View {
    func tabLayer(_ on: Bool) -> some View {
        self.opacity(on ? 1 : 0)
            .allowsHitTesting(on)
            .accessibilityHidden(!on)
            .zIndex(on ? 1 : 0)
    }
}

struct MainTabs: View {
    @State private var tab = 0
    @State private var keyboard = false

    var body: some View {
        ZStack {
            NavigationStack {
                ReposView().navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .tabLayer(tab == 0)

            NavigationStack {
                RunsListView(repo: nil).navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .tabLayer(tab == 1)

            NavigationStack {
                ProfileView().navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .tabLayer(tab == 2)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !keyboard {
                IslandBar(tab: $tab)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboard = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboard = false }
        }
        .task {
            if RunWatcher.shared.enabled {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
        }
    }
}

// MARK: - Вход

struct LoginView: View {
    @EnvironmentObject var app: AppState
    @State private var token = ""
    @State private var busy = false
    @State private var err: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 40)
                Image(systemName: "arrow.up")
                    .font(.system(size: 46, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 104, height: 104)
                    .background(
                        LinearGradient(colors: [Color(hex: 0x5AA9FF), Color(hex: 0x0A5BFF)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                Text("Пушик").font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Клиент GitHub: репозитории, файлы и сборки")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        SecureField("Токен GitHub", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            if let s = UIPasteboard.general.string {
                                token = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard").font(.system(size: 18, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 52)
                    .background(Theme.card, in: Capsule())
                    if let err {
                        Text(err).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Button { login() } label: {
                        Group {
                            if busy { ProgressView().tint(.white) } else { Text("Войти").fontWeight(.semibold) }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                    Link("Как получить токен",
                         destination: URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=Pushik")!)
                        .font(.subheadline)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg.ignoresSafeArea())
    }

    func login() {
        busy = true
        err = nil
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do { try await app.login(t); Haptic.ok() }
            catch { err = errText(error); Haptic.fail() }
            busy = false
        }
    }
}

// MARK: - Репозитории

struct ReposView: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var sort = 0
    @State private var showCreate = false
    @State private var pendingDelete: Repo?
    @State private var toast: String?
    let sorts = ["Недавние", "А–Я", "Звёзды", "Приватные", "Публичные"]

    var list: [Repo] {
        var r = app.repos
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { r = r.filter { $0.name.lowercased().contains(q) } }
        switch sort {
        case 1: r.sort { $0.name.lowercased() < $1.name.lowercased() }
        case 2: r.sort { $0.stargazers_count > $1.stargazers_count }
        case 3: r = r.filter { $0.isPrivate }
        case 4: r = r.filter { !$0.isPrivate }
        default: break
        }
        return r
    }

    var body: some View {
        let rows = list
        List {
            Section {
                if app.loadingRepos && app.repos.isEmpty {
                    LoadingRow().cell(.only)
                } else if rows.isEmpty {
                    EmptyRow(symbol: "shippingbox", text: "Репозиториев нет").cell(.only)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    NavigationLink(value: Route.repo(r)) { RepoRow(repo: r) }
                        .cell(CellPos.at(i, rows.count))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { pendingDelete = r } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button { copyToClipboard("https://github.com/\(r.full_name)") } label: {
                                Label("Копировать ссылку", systemImage: "link")
                            }
                            Button(role: .destructive) { pendingDelete = r } label: {
                                Label("Удалить репозиторий", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await app.loadRepos() }
        .screen("Репозитории")
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 10) {
                SearchField(text: $query, prompt: "Поиск репозитория")
                    .padding(.horizontal, 20)
                ChipBar(items: sorts, selection: $sort)
            }
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .toast($toast)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCreate = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showCreate) { CreateRepoView() }
        .confirmationDialog("Удалить репозиторий «\(pendingDelete?.name ?? "")»? Это навсегда.",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let r = pendingDelete { delete(r) }
            }
        }
    }

    func delete(_ r: Repo) {
        Task {
            do {
                try await app.deleteRepo(r)
                Haptic.ok()
                toast = "Репозиторий удалён"
            } catch {
                Haptic.fail()
                toast = errText(error)
            }
        }
    }
}

struct RepoRow: View {
    let repo: Repo
    var body: some View {
        HStack(spacing: 12) {
            Badge(symbol: repo.isPrivate ? "lock.fill" : "book.closed.fill",
                  color: repo.isPrivate ? .orange : .blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(repo.name).fontWeight(.semibold).lineLimit(1)
                if let d = repo.description, !d.isEmpty {
                    Text(d).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    if let l = repo.language { Text(l) }
                    if repo.stargazers_count > 0 { Text("★ \(repo.stargazers_count)") }
                    Text(Fmt.ago(repo.updated_at))
                }
                .font(.caption).foregroundStyle(Theme.faint)
            }
        }
        .padding(.vertical, 3)
    }
}

struct CreateRepoView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var isPrivate = false
    @State private var busy = false
    @State private var err: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .cell(.first)
                    TextField("Описание", text: $desc)
                        .cell(.last)
                }
                Section { Toggle("Приватный", isOn: $isPrivate).cell(.only) }
                if let err { Section { Text(err).foregroundStyle(.red).cell(.only) } }
            }
            .navigationTitle("Новый репозиторий")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Создать") { create() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    func create() {
        guard let api = app.api else { return }
        busy = true
        err = nil
        Task {
            do {
                _ = try await api.request("POST", "/user/repos", body: [
                    "name": name.trimmingCharacters(in: .whitespaces),
                    "description": desc,
                    "private": isPrivate,
                    "auto_init": true
                ])
                await app.loadRepos()
                Haptic.ok()
                dismiss()
            } catch {
                err = errText(error)
                Haptic.fail()
            }
            busy = false
        }
    }
}

struct RepoDetailView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let repo: Repo
    @State private var showUpload = false
    @State private var showNew = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var toast: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(repo.full_name).font(.headline)
                    if let d = repo.description, !d.isEmpty {
                        Text(d).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text("Ветка: \(repo.default_branch) · \(repo.isPrivate ? "приватный" : "публичный")")
                        .font(.caption).foregroundStyle(Theme.faint)
                }
                .padding(.vertical, 4)
                .cell(.only)
            }
            Section {
                NavigationLink(value: Route.files(repo, "")) {
                    IconRow(symbol: "folder.fill", color: .blue, title: "Файлы")
                }
                .cell(.first)
                NavigationLink(value: Route.runs(repo)) {
                    IconRow(symbol: "hammer.fill", color: .orange, title: "Сборки")
                }
                .cell(.middle)
                NavigationLink(value: Route.workflows(repo)) {
                    IconRow(symbol: "bolt.fill", color: .purple, title: "Workflow")
                }
                .cell(.last)
            }
            Section {
                Button { showUpload = true } label: {
                    IconRow(symbol: "square.and.arrow.up.fill", color: .green, title: "Залить файлы")
                }
                .cell(.first)
                Button { showNew = true } label: {
                    IconRow(symbol: "square.and.pencil", color: .teal, title: "Новый текстовый файл")
                }
                .cell(.last)
            }
            Section {
                Button { confirmDelete = true } label: {
                    IconRow(symbol: "trash.fill", color: .red, title: "Удалить репозиторий", titleColor: .red)
                }
                .disabled(deleting)
                .cell(.only)
            }
        }
        .listStyle(.insetGrouped)
        .screen(repo.name)
        .toast($toast)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { copyToClipboard("https://github.com/\(repo.full_name)"); toast = "Ссылка скопирована" } label: {
                        Label("Копировать ссылку", systemImage: "link")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Удалить репозиторий", systemImage: "trash")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showUpload) { UploadSheet(repo: repo, dir: "", onDone: { toast = "Файлы залиты" }) }
        .sheet(isPresented: $showNew) { NewFileSheet(repo: repo, dir: "", onDone: { toast = "Файл создан" }) }
        .confirmationDialog("Удалить репозиторий «\(repo.name)»? Это навсегда.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { delete() }
        }
    }

    func delete() {
        deleting = true
        Task {
            do {
                try await app.deleteRepo(repo)
                Haptic.ok()
                dismiss()
            } catch {
                toast = errText(error)
                Haptic.fail()
            }
            deleting = false
        }
    }
}

// MARK: - Файлы

struct FilesView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    let dir: String
    @State private var items: [Item] = []
    @State private var loading = true
    @State private var showUpload = false
    @State private var showNew = false
    @State private var pendingDelete: Item?
    @State private var toast: String?

    var body: some View {
        List {
            Section {
                if loading && items.isEmpty {
                    LoadingRow().cell(.only)
                } else if items.isEmpty {
                    EmptyRow(symbol: "folder", text: "Здесь пусто").cell(.only)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                    NavigationLink(value: it.type == "dir" ? Route.files(repo, it.path) : Route.file(repo, it)) {
                        row(it)
                    }
                    .cell(CellPos.at(i, items.count))
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if it.type != "dir" {
                            Button(role: .destructive) { pendingDelete = it } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                    .contextMenu {
                        if it.type != "dir" {
                            Button(role: .destructive) { pendingDelete = it } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
        .screen(dir.isEmpty ? "Файлы" : (dir as NSString).lastPathComponent)
        .toast($toast)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showNew = true } label: { Label("Новый текстовый файл", systemImage: "square.and.pencil") }
                    Button { showUpload = true } label: { Label("Залить файлы", systemImage: "square.and.arrow.up") }
                } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showUpload) {
            UploadSheet(repo: repo, dir: dir, onDone: { toast = "Файлы залиты"; Task { await load() } })
        }
        .sheet(isPresented: $showNew) {
            NewFileSheet(repo: repo, dir: dir, onDone: { toast = "Файл создан"; Task { await load() } })
        }
        .confirmationDialog("Удалить файл «\(pendingDelete?.name ?? "")»?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let it = pendingDelete { Task { await delete(it) } }
            }
        }
        .task { await load() }
    }

    func row(_ it: Item) -> IconRow {
        if it.type == "dir" {
            return IconRow(symbol: "folder.fill", color: .blue, title: it.name)
        }
        let st = fileStyle(it.name)
        return IconRow(symbol: st.0, color: st.1, title: it.name, sub: Fmt.size(it.size))
    }

    func load() async {
        guard let api = app.api else { return }
        do {
            let ep = "/repos/\(repo.full_name)/contents/\(GitHubAPI.enc(dir))?ref=\(GitHubAPI.enc(repo.default_branch))"
            let list = try await api.get(ep, [Item].self)
            items = list.sorted {
                if ($0.type == "dir") != ($1.type == "dir") { return $0.type == "dir" }
                return $0.name.lowercased() < $1.name.lowercased()
            }
        } catch {
            if !isCancel(error) {
                if (error as? APIError)?.code == 404 { items = [] } else { toast = errText(error) }
            }
        }
        loading = false
    }

    func delete(_ it: Item) async {
        guard let api = app.api else { return }
        do {
            try await api.deleteFile(repo, item: it)
            withAnimation { items.removeAll { $0.id == it.id } }
            Haptic.ok()
            toast = "Файл удалён"
        } catch {
            toast = errText(error)
            Haptic.fail()
        }
    }
}

struct FileView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let repo: Repo
    let item: Item
    @State private var text = ""
    @State private var original = ""
    @State private var sha = ""
    @State private var loading = true
    @State private var unsupported = false
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var toast: String?
    @FocusState private var focus: Bool

    var dirty: Bool { text != original }

    var body: some View {
        VStack(spacing: 0) {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if unsupported {
                EmptyRow(symbol: "doc.questionmark", text: "Этот файл нельзя редактировать:\nон не текстовый или больше 1 МБ")
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                EditorBox(text: $text)
                    .focused($focus)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .screen(dirty ? item.name + " •" : item.name)
        .toast($toast)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if saving {
                    ProgressView()
                } else {
                    Button("Сохранить") { save() }
                        .fontWeight(.semibold)
                        .disabled(!dirty || unsupported)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { pasteAll() } label: { Label("Вставить всё", systemImage: "doc.on.clipboard") }
                    Button { copyAll() } label: { Label("Копировать всё", systemImage: "doc.on.doc") }
                    Button { text = "" } label: { Label("Очистить", systemImage: "eraser") }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Удалить файл", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .disabled(unsupported || loading)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Button("Вставить всё") { pasteAll() }
                Button("Копировать") { copyAll() }
                Spacer()
                Button("Готово") { focus = false }.fontWeight(.semibold)
            }
        }
        .confirmationDialog("Удалить файл «\(item.name)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { delete() }
        }
        .task { await load() }
    }

    func pasteAll() {
        if let s = UIPasteboard.general.string { text = s; Haptic.tap() }
    }

    func copyAll() {
        copyToClipboard(text)
        Haptic.ok()
        toast = "Скопировано"
    }

    func load() async {
        guard let api = app.api else { return }
        do {
            let ep = "/repos/\(repo.full_name)/contents/\(GitHubAPI.enc(item.path))?ref=\(GitHubAPI.enc(repo.default_branch))"
            let b = try await api.get(ep, FileBlob.self)
            sha = b.sha
            if b.encoding == "base64", let c = b.content,
               let raw = Data(base64Encoded: c.replacingOccurrences(of: "\n", with: "")),
               let s = String(data: raw, encoding: .utf8) {
                text = s
                original = s
            } else {
                unsupported = true
            }
        } catch {
            if !isCancel(error) { toast = errText(error); unsupported = true }
        }
        loading = false
    }

    func save() {
        guard let api = app.api else { return }
        focus = false
        saving = true
        Task {
            do {
                let newSha = try await api.putFile(repo, path: item.path, data: Data(text.utf8),
                                                   message: "Обновить \(item.name)", sha: sha)
                if let newSha { sha = newSha }
                original = text
                Haptic.ok()
                toast = "Сохранено"
            } catch {
                Haptic.fail()
                toast = errText(error)
            }
            saving = false
        }
    }

    func delete() {
        guard let api = app.api else { return }
        Task {
            do {
                try await api.deleteFile(repo, item: Item(name: item.name, path: item.path, sha: sha, size: item.size, type: "file"))
                Haptic.ok()
                dismiss()
            } catch {
                toast = errText(error)
                Haptic.fail()
            }
        }
    }
}

struct UploadSheet: View {
    let repo: Repo
    let dir: String
    var onDone: () -> Void
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Pending] = []
    @State private var picking = false
    @State private var msg = "Загрузка файлов через Пушик"
    @State private var busy = false
    @State private var err: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { Label("Выбрать из «Файлов»", systemImage: "folder") }
                        .cell(.first)
                    Button { pasteText() } label: { Label("Вставить текст из буфера", systemImage: "doc.on.clipboard") }
                        .cell(.last)
                }
                if !items.isEmpty {
                    Section("Имена файлов (можно менять)") {
                        ForEach($items) { $p in
                            HStack {
                                TextField("Имя", text: $p.name)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                                Text(Fmt.size(p.data.count)).font(.caption).foregroundStyle(.secondary)
                            }
                            .cell(CellPos.at(items.firstIndex { $0.id == p.id } ?? 0, items.count))
                        }
                        .onDelete { items.remove(atOffsets: $0) }
                    }
                }
                Section("Сообщение коммита") { TextField("Сообщение", text: $msg).cell(.only) }
                if let err { Section { Text(err).foregroundStyle(.red).cell(.only) } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(dir.isEmpty ? "Залить файлы" : "Залить в \(dir)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Залить") { upload() }
                            .disabled(items.isEmpty || items.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { res in
                if case .success(let urls) = res {
                    for u in urls {
                        let ok = u.startAccessingSecurityScopedResource()
                        defer { if ok { u.stopAccessingSecurityScopedResource() } }
                        if let d = try? Data(contentsOf: u) {
                            items.append(Pending(name: u.lastPathComponent, data: d))
                        }
                    }
                }
            }
        }
    }

    func pasteText() {
        if let s = UIPasteboard.general.string, !s.isEmpty {
            items.append(Pending(name: "file.txt", data: Data(s.utf8)))
        }
    }

    func upload() {
        guard let api = app.api else { return }
        busy = true
        err = nil
        let list = items
        Task {
            do {
                for p in list {
                    try await api.putFile(repo, path: joinPath(dir, p.name), data: p.data, message: msg)
                }
                Haptic.ok()
                onDone()
                dismiss()
            } catch {
                err = errText(error)
                Haptic.fail()
            }
            busy = false
        }
    }
}

struct NewFileSheet: View {
    let repo: Repo
    let dir: String
    var onDone: () -> Void
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""
    @State private var busy = false
    @State private var err: String?
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                TextField("Имя файла, например notes.txt", text: $name)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .background(Theme.card, in: Capsule())
                EditorBox(text: $text).focused($focus)
                if let err { Text(err).font(.footnote).foregroundStyle(.red) }
            }
            .padding(16)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Новый файл")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Создать") { create() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Button("Вставить всё") { if let s = UIPasteboard.general.string { text = s } }
                    Spacer()
                    Button("Готово") { focus = false }.fontWeight(.semibold)
                }
            }
        }
    }

    func create() {
        guard let api = app.api else { return }
        busy = true
        err = nil
        Task {
            do {
                try await api.putFile(repo, path: joinPath(dir, name), data: Data(text.utf8),
                                      message: "Создать \(name)")
                Haptic.ok()
                onDone()
                dismiss()
            } catch {
                err = errText(error)
                Haptic.fail()
            }
            busy = false
        }
    }
}

// MARK: - Сборки

struct RunsListView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo?
    @State private var items: [RunItem] = []
    @State private var loading = true
    @State private var filter = 0
    let filters = ["Все", "Идут", "Успешные", "Ошибки"]

    var shown: [RunItem] {
        items.filter {
            switch filter {
            case 1: return $0.run.status != "completed"
            case 2: return $0.run.conclusion == "success"
            case 3: return $0.run.conclusion == "failure"
            default: return true
            }
        }
    }

    var body: some View {
        let rows = shown
        List {
            Section {
                if loading && items.isEmpty {
                    LoadingRow().cell(.only)
                } else if rows.isEmpty {
                    EmptyRow(symbol: "hammer", text: "Сборок нет").cell(.only)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, it in
                    NavigationLink(value: Route.run(it.repo, it.run)) { RunRow(item: it, showRepo: repo == nil) }
                        .cell(CellPos.at(i, rows.count))
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
        .screen(repo == nil ? "Сборки" : "Сборки · \(repo?.name ?? "")")
        .safeAreaInset(edge: .top, spacing: 0) {
            ChipBar(items: filters, selection: $filter)
                .padding(.top, 4)
                .padding(.bottom, 10)
        }
        .task(id: repo == nil ? app.repos.count : -1) {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if items.contains(where: { $0.run.status != "completed" }) { await load() }
            }
        }
    }

    func load() async {
        guard let api = app.api else { return }
        // Пока список репозиториев не загрузился — показываем загрузку
        if repo == nil && app.repos.isEmpty && !app.loaded { return }
        let targets: [Repo] = repo.map { [$0] } ?? Array(app.repos.prefix(8))
        let per = repo == nil ? 6 : 30
        var all: [RunItem] = []
        await withTaskGroup(of: [RunItem].self) { g in
            for r in targets {
                g.addTask {
                    let resp = try? await api.get("/repos/\(r.full_name)/actions/runs?per_page=\(per)", RunsResp.self)
                    return (resp?.workflow_runs ?? []).map { RunItem(repo: r, run: $0) }
                }
            }
            for await part in g { all += part }
        }
        all.sort { ($0.run.created_at ?? .distantPast) > ($1.run.created_at ?? .distantPast) }
        items = all
        loading = false
        for i in all where i.run.status != "completed" {
            RunWatcher.shared.watch(api: api, repo: i.repo.full_name, run: i.run)
        }
    }
}

struct RunRow: View {
    let item: RunItem
    var showRepo: Bool
    var body: some View {
        let st = runStyle(item.run.status, item.run.conclusion)
        HStack(spacing: 12) {
            Badge(symbol: st.symbol, color: st.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.run.title).fontWeight(.semibold).lineLimit(2)
                Text(([showRepo ? item.repo.name : nil, "#\(item.run.run_number)", item.run.head_branch]
                        .compactMap { $0 }).joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(st.text).foregroundStyle(st.color).fontWeight(.semibold)
                    Text(Fmt.ago(item.run.created_at)).foregroundStyle(Theme.faint)
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 3)
    }
}

struct RunDetailView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let repo: Repo
    let run: Run
    @State private var cur: Run
    @State private var jobs: [Job] = []
    @State private var arts: [Artifact] = []
    @State private var loaded = false
    @State private var busy = false
    @State private var downloading: Int?
    @State private var share: ShareItem?
    @State private var toast: String?
    @State private var confirmDelete = false

    init(repo: Repo, run: Run) {
        self.repo = repo
        self.run = run
        _cur = State(initialValue: run)
    }

    var active: Bool { cur.status != "completed" }

    var body: some View {
        List {
            Section {
                let st = runStyle(cur.status, cur.conclusion)
                HStack(spacing: 14) {
                    Badge(symbol: st.symbol, color: st.color, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cur.title).font(.headline).lineLimit(3)
                        Text(([repo.name, cur.head_branch, cur.event].compactMap { $0 }).joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(st.text).font(.subheadline.weight(.semibold)).foregroundStyle(st.color)
                    }
                }
                .padding(.vertical, 4)
                .cell(.only)
            }
            Section {
                if active {
                    Button(role: .destructive) { Task { await post("cancel", "Отмена отправлена") } } label: {
                        Label("Отменить сборку", systemImage: "xmark.circle")
                    }
                    .disabled(busy)
                    .cell(.only)
                } else {
                    Button { Task { await post("rerun", "Сборка перезапущена") } } label: {
                        Label("Перезапустить", systemImage: "arrow.clockwise")
                    }
                    .disabled(busy)
                    .cell(.first)
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Удалить сборку", systemImage: "trash")
                    }
                    .disabled(busy)
                    .cell(.last)
                }
            }
            if !loaded {
                Section { LoadingRow().cell(.only) }
            }
            ForEach(jobs) { j in
                Section {
                    let st = runStyle(j.status, j.conclusion)
                    HStack {
                        Text("Статус")
                        Spacer()
                        Text(st.text).foregroundStyle(st.color).fontWeight(.semibold)
                    }
                    .cell(.first)
                    ForEach(j.steps ?? [], id: \.number) { s in
                        let ss = runStyle(s.status, s.conclusion)
                        HStack(spacing: 10) {
                            Circle().fill(ss.color).frame(width: 8, height: 8)
                            Text(s.name).font(.subheadline).lineLimit(2)
                        }
                        .cell(.middle)
                    }
                    NavigationLink(value: Route.log(repo, j)) {
                        Label("Открыть лог", systemImage: "text.alignleft")
                    }
                    .cell(.last)
                } header: {
                    Text(j.name)
                }
            }
            if !arts.isEmpty {
                Section("Артефакты") {
                    ForEach(Array(arts.enumerated()), id: \.element.id) { i, a in
                        HStack(spacing: 12) {
                            Badge(symbol: "shippingbox.fill", color: .brown)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a.name).lineLimit(1)
                                Text(a.expired ? "Срок хранения истёк" : Fmt.size(a.size_in_bytes))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if downloading == a.id {
                                ProgressView()
                            } else if !a.expired {
                                Button { Task { await download(a) } } label: {
                                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 28))
                                }
                                .buttonStyle(.borderless)
                                .disabled(downloading != nil)
                            }
                        }
                        .padding(.vertical, 2)
                        .cell(CellPos.at(i, arts.count))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen("Сборка #\(cur.run_number)")
        .toast($toast)
        .sheet(item: $share) { s in
            ShareSheet(urls: s.urls).ignoresSafeArea().presentationDetents([.medium, .large])
        }
        .confirmationDialog("Удалить эту сборку?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { deleteRun() }
        }
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if active { await load() }
            }
        }
    }

    func load() async {
        guard let api = app.api else { return }
        let base = "/repos/\(repo.full_name)/actions/runs/\(run.id)"
        do {
            cur = try await api.get(base, Run.self)
            jobs = try await api.get(base + "/jobs", JobsResp.self).jobs
            if let a = try? await api.get(base + "/artifacts", ArtsResp.self) { arts = a.artifacts }
        } catch {
            if !isCancel(error) { toast = errText(error) }
        }
        loaded = true
    }

    func post(_ what: String, _ ok: String) async {
        guard let api = app.api else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.request("POST", "/repos/\(repo.full_name)/actions/runs/\(run.id)/\(what)")
            Haptic.ok()
            toast = ok
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await load()
        } catch {
            Haptic.fail()
            toast = errText(error)
        }
    }

    func deleteRun() {
        guard let api = app.api else { return }
        Task {
            do {
                _ = try await api.request("DELETE", "/repos/\(repo.full_name)/actions/runs/\(run.id)")
                Haptic.ok()
                dismiss()
            } catch {
                toast = errText(error)
                Haptic.fail()
            }
        }
    }

    func download(_ a: Artifact) async {
        guard let api = app.api else { return }
        downloading = a.id
        defer { downloading = nil }
        do {
            let data = try await api.request("GET", "/repos/\(repo.full_name)/actions/artifacts/\(a.id)/zip")
            let urls = try ArtifactFiles.prepare(data, fallback: a.name)
            Haptic.ok()
            share = ShareItem(urls: urls)
        } catch {
            Haptic.fail()
            toast = errText(error)
        }
    }
}

struct LogView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    let job: Job
    @State private var lines: [String] = []
    @State private var loading = true
    @State private var onlyErrors = 0
    @State private var toast: String?

    static func isErr(_ l: String) -> Bool {
        l.contains("##[error]") || l.lowercased().contains("error:") ||
        l.contains("BUILD FAILED") || l.lowercased().contains("fatal:")
    }

    var shown: [String] {
        let s = onlyErrors == 0 ? lines.filter { LogView.isErr($0) } : lines
        return Array(s.suffix(1500))
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("Показ", selection: $onlyErrors) {
                Text("Ошибки").tag(0)
                Text("Весь лог").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 6)

            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                VStack(spacing: 6) {
                    EmptyRow(symbol: "checkmark.circle", text: "Ошибок в логе нет")
                    Button("Показать весь лог") { onlyErrors = 1 }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, l in
                            Text(l)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(LogView.isErr(l) ? Color.red : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .screen(job.name)
        .toast($toast)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copyToClipboard(shown.joined(separator: "\n"))
                    Haptic.ok()
                    toast = "Скопировано"
                } label: { Image(systemName: "doc.on.doc") }
                .disabled(shown.isEmpty)
            }
        }
        .task { await load() }
    }

    func load() async {
        guard let api = app.api else { return }
        do {
            let d = try await api.request("GET", "/repos/\(repo.full_name)/actions/jobs/\(job.id)/logs")
            let s = String(decoding: d, as: UTF8.self)
            lines = s.split(separator: "\n", omittingEmptySubsequences: false).map { raw in
                var l = String(raw).replacingOccurrences(of: "\r", with: "")
                if let sp = l.firstIndex(of: " "), l.distance(from: l.startIndex, to: sp) == 28 {
                    l = String(l[l.index(after: sp)...])
                }
                return l
            }
        } catch {
            if !isCancel(error) { toast = errText(error) }
        }
        loading = false
    }
}

struct WorkflowsView: View {
    @EnvironmentObject var app: AppState
    let repo: Repo
    @State private var items: [Workflow] = []
    @State private var loading = true
    @State private var running: Int?
    @State private var toast: String?

    var body: some View {
        List {
            Section {
                if loading && items.isEmpty {
                    LoadingRow().cell(.only)
                } else if items.isEmpty {
                    EmptyRow(symbol: "bolt", text: "Workflow не найдены").cell(.only)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, w in
                    HStack(spacing: 12) {
                        IconRow(symbol: "bolt.fill", color: .purple, title: w.name, sub: w.path)
                        Spacer(minLength: 8)
                        if running == w.id {
                            ProgressView()
                        } else {
                            Button { Task { await dispatch(w) } } label: {
                                Image(systemName: "play.circle.fill").font(.system(size: 28))
                            }
                            .buttonStyle(.borderless)
                            .disabled(w.state != "active")
                        }
                    }
                    .cell(CellPos.at(i, items.count))
                }
            } footer: {
                if !items.isEmpty {
                    Text("Запуск работает, если в workflow есть workflow_dispatch.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
        .screen("Workflow")
        .toast($toast)
        .task { await load() }
    }

    func load() async {
        guard let api = app.api else { return }
        do {
            items = try await api.get("/repos/\(repo.full_name)/actions/workflows", WfResp.self).workflows
        } catch {
            if !isCancel(error) { toast = errText(error) }
        }
        loading = false
    }

    func dispatch(_ w: Workflow) async {
        guard let api = app.api else { return }
        running = w.id
        defer { running = nil }
        do {
            _ = try await api.request("POST", "/repos/\(repo.full_name)/actions/workflows/\(w.id)/dispatches",
                                      body: ["ref": repo.default_branch])
            Haptic.ok()
            toast = "Запущено"
        } catch {
            Haptic.fail()
            toast = errText(error)
        }
    }
}

// MARK: - Профиль

struct ProfileView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var theme: ThemeStore
    @AppStorage("notify") private var notify = true
    @State private var confirmLogout = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AsyncImage(url: URL(string: app.user?.avatar_url ?? "")) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        Color(UIColor.systemFill)
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.user?.name ?? app.user?.login ?? "—")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text("@\(app.user?.login ?? "")").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .cell(.only)
            }

            Section("Оформление") {
                Menu {
                    ForEach(Palette.accents.indices, id: \.self) { i in
                        Button {
                            theme.accentIndex = i
                        } label: {
                            Label { Text(Palette.accents[i].name) } icon: { Image(uiImage: Palette.dots[i]) }
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Badge(symbol: "paintpalette.fill", color: theme.accent)
                        Text("Цвет").foregroundStyle(Color.primary)
                        Spacer()
                        Text(Palette.accents[theme.accentIndex].name).foregroundStyle(Color.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.faint)
                    }
                    .padding(.vertical, 2)
                }
                .cell(.first)

                Menu {
                    ForEach(Palette.modes.indices, id: \.self) { i in
                        Button {
                            theme.mode = i
                        } label: {
                            Label(Palette.modes[i], systemImage: Palette.modeIcons[i])
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Badge(symbol: "circle.lefthalf.filled", color: .indigo)
                        Text("Тема").foregroundStyle(Color.primary)
                        Spacer()
                        Text(Palette.modes[theme.mode]).foregroundStyle(Color.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.faint)
                    }
                    .padding(.vertical, 2)
                }
                .cell(.last)
            }

            Section {
                Toggle(isOn: $notify) {
                    HStack(spacing: 12) {
                        Badge(symbol: "bell.fill", color: .red)
                        Text("Уведомления о сборках")
                    }
                }
                .onChange(of: notify) { _, v in
                    if v {
                        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
                    }
                }
                .cell(.only)
            } footer: {
                Text("Уведомления приходят, пока приложение открыто.")
            }

            Section {
                Button(role: .destructive) { confirmLogout = true } label: {
                    Text("Выйти").frame(maxWidth: .infinity)
                }
                .cell(.only)
            } footer: {
                Text("Пушик \(Config.version)").frame(maxWidth: .infinity).padding(.top, 8)
            }
        }
        .listStyle(.insetGrouped)
        .screen("Профиль")
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Выйти", role: .destructive) { app.logout() }
        }
    }
}

// КОНЕЦ ФАЙЛА
