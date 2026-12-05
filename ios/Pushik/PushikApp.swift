import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import Security
import Compression

// MARK: - Настройки

enum Config {
    static let version = "1.3"
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func ok() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func err() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func errText(_ e: Error) -> String {
    if let a = e as? APIError { return a.text }
    return (e as NSError).localizedDescription
}

func isCancel(_ e: Error) -> Bool {
    e is CancellationError || (e as? URLError)?.code == .cancelled
}

func copyToClipboard(_ s: String) {
    UIPasteboard.general.string = s
    Haptic.ok()
}

func joinPath(_ a: String, _ b: String) -> String {
    let set = CharacterSet(charactersIn: "/ ")
    return [a, b]
        .map { $0.trimmingCharacters(in: set) }
        .filter { !$0.isEmpty }
        .joined(separator: "/")
}

enum Fmt {
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let rel: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.unitsStyle = .short
        return f
    }()

    static func date(_ s: String?) -> Date? {
        guard let s = s else { return nil }
        return iso.date(from: s)
    }

    static func ago(_ s: String?) -> String {
        guard let d = date(s) else { return "" }
        return rel.localizedString(for: d, relativeTo: Date())
    }

    static func size(_ n: Int?) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n ?? 0), countStyle: .file)
    }

    static func span(_ a: String?, _ b: String?) -> String {
        guard let s = date(a) else { return "" }
        let e = date(b) ?? Date()
        let t = max(0, Int(e.timeIntervalSince(s)))
        if t < 60 { return "\(t) с" }
        return "\(t / 60) мин \(t % 60) с"
    }
}

// MARK: - Тема

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255,
                  opacity: 1)
    }
}

struct AccentOption {
    let name: String
    let hex: UInt32
    var color: Color { Color(hex: hex) }
}

enum Palette {
    static let accents: [AccentOption] = [
        AccentOption(name: "Синий", hex: 0x007AFF),
        AccentOption(name: "Фиолетовый", hex: 0x AF52DE),
        AccentOption(name: "Розовый", hex: 0xFF2D55),
        AccentOption(name: "Красный", hex: 0xFF3B30),
        AccentOption(name: "Оранжевый", hex: 0xFF9500),
        AccentOption(name: "Жёлтый", hex: 0xFFCC00),
        AccentOption(name: "Зелёный", hex: 0x34C759),
        AccentOption(name: "Бирюзовый", hex: 0x30B0C7),
        AccentOption(name: "Графит", hex: 0x636366)
    ]

    static func dot(_ i: Int) -> UIImage {
        let hex = accents[min(max(i, 0), accents.count - 1)].hex
        let ui = UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                         green: CGFloat((hex >> 8) & 255) / 255,
                         blue: CGFloat(hex & 255) / 255,
                         alpha: 1)
        let size = CGSize(width: 22, height: 22)
        let img = UIGraphicsImageRenderer(size: size).image { _ in
            ui.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}

@MainActor
final class ThemeStore: ObservableObject {
    @Published var accentIndex: Int = 0 {
        didSet { UserDefaults.standard.set(accentIndex, forKey: "accentIndex") }
    }
    @Published var mode: Int = 0 {
        didSet { UserDefaults.standard.set(mode, forKey: "themeMode") }
    }

    init() {
        let d = UserDefaults.standard
        accentIndex = d.object(forKey: "accentIndex") as? Int ?? 0
        mode = d.object(forKey: "themeMode") as? Int ?? 0
    }

    var accent: Color {
        Palette.accents[min(max(accentIndex, 0), Palette.accents.count - 1)].color
    }

    var scheme: ColorScheme? {
        mode == 1 ? .light : (mode == 2 ? .dark : nil)
    }
}

// MARK: - Модели

struct GHUser: Decodable, Hashable {
    let login: String
    let name: String?
    let avatarUrl: String?
    let publicRepos: Int?
    let followers: Int?
}

struct Repo: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let fullName: String
    let isPrivate: Bool
    let description: String?
    let defaultBranch: String?
    let htmlUrl: String?
    let updatedAt: String?
    let language: String?
    let stargazersCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, fullName, isPrivate = "private", description, defaultBranch, htmlUrl, updatedAt, language, stargazersCount
    }
}

struct ContentItem: Decodable, Identifiable, Hashable {
    let name: String
    let path: String
    let sha: String
    let size: Int?
    let type: String
    var id: String { sha + path }
    var isDir: Bool { type == "dir" }
}

struct WorkflowRun: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let displayTitle: String?
    let status: String?
    let conclusion: String?
    let runNumber: Int?
    let headBranch: String?
    let event: String?
    let createdAt: String?
    let updatedAt: String?
    let runStartedAt: String?
    let htmlUrl: String?

    var title: String { displayTitle ?? name ?? "Сборка" }
    var state: RunState { RunState(status, conclusion) }
}

struct Step: Decodable, Identifiable, Hashable {
    let name: String
    let status: String?
    let conclusion: String?
    let number: Int
    var id: Int { number }
}

struct Job: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let status: String?
    let conclusion: String?
    let startedAt: String?
    let completedAt: String?
    let steps: [Step]?
}

struct Artifact: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let sizeInBytes: Int?
    let expired: Bool?
    let archiveDownloadUrl: String
}

struct Workflow: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let path: String?
    let state: String?
}

struct Branch: Decodable, Identifiable, Hashable {
    let name: String
    var id: String { name }
}

struct RunsResponse: Decodable { let workflowRuns: [WorkflowRun] }
struct JobsResponse: Decodable { let jobs: [Job] }
struct ArtifactsResponse: Decodable { let artifacts: [Artifact] }
struct WorkflowsResponse: Decodable { let workflows: [Workflow] }
struct FileJSON: Decodable { let sha: String; let content: String?; let encoding: String?; let size: Int? }
struct ShaHolder: Decodable { let sha: String }
struct PutResponse: Decodable { let content: ShaHolder? }

struct FileBlob {
    let data: Data
    let sha: String
}

struct PickedFile: Identifiable {
    let id = UUID()
    var name: String
    let data: Data
}

struct ShareItem: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

struct RunItem: Identifiable {
    let repo: Repo
    let run: WorkflowRun
    var id: Int { run.id }
}

enum RunState {
    case running, queued, success, failure, cancelled, skipped, unknown

    init(_ status: String?, _ conclusion: String?) {
        switch status {
        case "in_progress":
            self = .running
        case "queued", "waiting", "pending", "requested":
            self = .queued
        default:
            switch conclusion {
            case "success": self = .success
            case "failure", "timed_out", "startup_failure": self = .failure
            case "cancelled": self = .cancelled
            case "skipped": self = .skipped
            default: self = .unknown
            }
        }
    }

    var title: String {
        switch self {
        case .running: return "Идёт"
        case .queued: return "В очереди"
        case .success: return "Успешно"
        case .failure: return "Ошибка"
        case .cancelled: return "Отменено"
        case .skipped: return "Пропущено"
        case .unknown: return "—"
        }
    }

    var color: Color {
        switch self {
        case .running: return .orange
        case .queued: return .gray
        case .success: return .green
        case .failure: return .red
        case .cancelled: return .gray
        case .skipped: return .gray
        case .unknown: return .gray
        }
    }

    var symbol: String {
        switch self {
        case .running: return "arrow.triangle.2.circlepath"
        case .queued: return "clock.fill"
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .cancelled: return "slash.circle.fill"
        case .skipped: return "forward.circle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

// MARK: - Zip (артефакт сразу открывается как файл)

enum ZipError: Error { case bad }

struct ZipEntry {
    let name: String
    let data: Data
}

enum ZipReader {
    static func firstName(_ zip: Data) -> String? {
        let b = [UInt8](zip.prefix(512))
        guard b.count > 30, b[0] == 0x50, b[1] == 0x4B, b[2] == 3, b[3] == 4 else { return nil }
        let n = Int(b[26]) | (Int(b[27]) << 8)
        guard 30 + n <= b.count else { return nil }
        return String(decoding: b[30..<(30 + n)], as: UTF8.self)
    }

    static func extract(_ zip: Data) throws -> [ZipEntry] {
        let b = [UInt8](zip)
        guard b.count >= 22 else { throw ZipError.bad }
        var eocd = -1
        var i = b.count - 22
        let lowest = max(0, b.count - 22 - 65535)
        while i >= lowest {
            if b[i] == 0x50 && b[i + 1] == 0x4B && b[i + 2] == 5 && b[i + 3] == 6 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.bad }

        func u16(_ o: Int) -> Int { Int(b[o]) | (Int(b[o + 1]) << 8) }
        func u32(_ o: Int) -> Int { u16(o) | (u16(o + 2) << 16) }

        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        var out: [ZipEntry] = []

        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x02014B50 else { throw ZipError.bad }
            let method = u16(p + 10)
            let csize = u32(p + 20)
            let usize = u32(p + 24)
            let nlen = u16(p + 28)
            let elen = u16(p + 30)
            let clen = u16(p + 32)
            let lho = u32(p + 42)
            guard p + 46 + nlen <= b.count else { throw ZipError.bad }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + elen + clen
            if name.hasSuffix("/") { continue }

            guard lho + 30 <= b.count, u32(lho) == 0x04034B50 else { throw ZipError.bad }
            let ln = u16(lho + 26)
            let le = u16(lho + 28)
            let start = lho + 30 + ln + le
            guard start + csize <= b.count else { throw ZipError.bad }
            let comp = Data(b[start..<(start + csize)])

            if method == 0 {
                out.append(ZipEntry(name: name, data: comp))
            } else if method == 8 {
                out.append(ZipEntry(name: name, data: try inflate(comp, usize)))
            } else {
                throw ZipError.bad
            }
        }
        return out
    }

    static func inflate(_ src: Data, _ size: Int) throws -> Data {
        if size == 0 { return Data() }
        var dst = [UInt8](repeating: 0, count: size)
        let srcCount = src.count
        let n: Int = src.withUnsafeBytes { (sp: UnsafeRawBufferPointer) -> Int in
            guard let sBase = sp.baseAddress else { return 0 }
            return dst.withUnsafeMutableBytes { (dp: UnsafeMutableRawBufferPointer) -> Int in
                guard let dBase = dp.baseAddress else { return 0 }
                return compression_decode_buffer(
                    dBase.assumingMemoryBound(to: UInt8.self), size,
                    sBase.assumingMemoryBound(to: UInt8.self), srcCount,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw ZipError.bad }
        return Data(dst)
    }
}

enum ArtifactFiles {
    static let rawExt: Set<String> = ["ipa", "apk", "aab", "zip", "jar", "dmg", "tar", "gz", "deb", "exe", "msi", "pdf", "txt", "json", "log"]

    static func prepare(name: String, data: Data) throws -> [URL] {
        let ext = (name as NSString).pathExtension.lowercased()
        let looksZip = data.count > 4 && data[data.startIndex] == 0x50 && data[data.startIndex + 1] == 0x4B
        var shouldExtract = looksZip && !rawExt.contains(ext)
        if looksZip && rawExt.contains(ext), let first = ZipReader.firstName(data), first == name {
            shouldExtract = true
        }

        var files: [(String, Data)] = []
        if shouldExtract, let entries = try? ZipReader.extract(data), !entries.isEmpty {
            files = entries.map { ($0.name, $0.data) }
        }
        if files.isEmpty {
            let fallback = (looksZip && ext.isEmpty) ? name + ".zip" : name
            files = [(fallback, data)]
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var used = Set<String>()
        var urls: [URL] = []
        for (idx, f) in files.enumerated() {
            var fname = (f.0 as NSString).lastPathComponent
            if fname.isEmpty { fname = "file\(idx)" }
            if used.contains(fname) { fname = "\(idx)_" + fname }
            used.insert(fname)
            let u = dir.appendingPathComponent(fname)
            try f.1.write(to: u)
            urls.append(u)
        }
        return urls
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "com.letniyev.pushik"

    private static func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "token"]
    }

    static func save(_ value: String) {
        SecItemDelete(base() as CFDictionary)
        var a = base()
        a[kSecValueData as String] = Data(value.utf8)
        a[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let st = SecItemAdd(a as CFDictionary, nil)
        if st != errSecSuccess {
            UserDefaults.standard.set(value, forKey: "tokenFallback")
        } else {
            UserDefaults.standard.removeObject(forKey: "tokenFallback")
        }
    }

    static func load() -> String? {
        var q = base()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data,
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: "tokenFallback")
    }

    static func clear() {
        SecItemDelete(base() as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "tokenFallback")
    }
}

// MARK: - GitHub API

enum APIError: Error {
    case http(Int, String)
    case bad

    var text: String {
        switch self {
        case .bad:
            return "Неверный ответ сервера"
        case .http(let code, let msg):
            switch code {
            case 401: return "Токен не подходит или истёк"
            case 403: return "Нет прав или лимит запросов. " + msg
            case 404: return "Не найдено (или нет доступа). " + msg
            case 409: return "Конфликт: " + msg
            case 422: return "Отклонено GitHub: " + msg
            default: return "Ошибка \(code). " + msg
            }
        }
    }
}

final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var r = request
        if request.url?.host != task.originalRequest?.url?.host {
            r.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(r)
    }
}

final class GitHubAPI {
    private let token: String
    private let session: URLSession
    private let decoder: JSONDecoder

    init(token: String) {
        self.token = token
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 90
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg, delegate: RedirectGuard(), delegateQueue: nil)
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        decoder = d
    }

    private func enc(_ path: String) -> String {
        path.split(separator: "/").map {
            String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0)
        }.joined(separator: "/")
    }

    private func cpath(_ r: Repo, _ path: String) -> String {
        path.isEmpty ? "/repos/\(r.fullName)/contents" : "/repos/\(r.fullName)/contents/\(enc(path))"
    }

    private func refQ(_ branch: String) -> [String: String] {
        branch.isEmpty ? [:] : ["ref": branch]
    }

    private func url(_ path: String, _ query: [String: String]) -> URL {
        var c = URLComponents(string: "https://api.github.com")!
        c.percentEncodedPath = path
        if !query.isEmpty {
            c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return c.url!
    }

    private func build(_ method: String, url: URL, body: [String: Any]? = nil, accept: String = "application/vnd.github+json") throws -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body = body {
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private func make(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil, accept: String = "application/vnd.github+json") throws -> URLRequest {
        try build(method, url: url(path, query), body: body, accept: accept)
    }

    private func perform(_ r: URLRequest) async throws -> Data {
        let (data, resp) = try await session.data(for: r)
        guard let h = resp as? HTTPURLResponse else { throw APIError.bad }
        if (200..<300).contains(h.statusCode) { return data }
        var msg = ""
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let m = o["message"] as? String {
            msg = m
        }
        throw APIError.http(h.statusCode, msg)
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        let data = try await perform(try make("GET", path, query: query))
        return try decoder.decode(T.self, from: data)
    }

    // Пользователь и репозитории

    func user() async throws -> GHUser {
        try await get("/user")
    }

    func repos() async throws -> [Repo] {
        var all: [Repo] = []
        for page in 1...5 {
            let part: [Repo] = try await get("/user/repos", query: ["per_page": "100", "page": "\(page)", "sort": "updated"])
            all += part
            if part.count < 100 { break }
        }
        return all
    }

    func createRepo(name: String, description: String, isPrivate: Bool, readme: Bool) async throws -> Repo {
        let body: [String: Any] = ["name": name, "description": description, "private": isPrivate, "auto_init": readme]
        let d = try await perform(try make("POST", "/user/repos", body: body))
        return try decoder.decode(Repo.self, from: d)
    }

    func deleteRepo(_ r: Repo) async throws {
        _ = try await perform(try make("DELETE", "/repos/\(r.fullName)"))
    }

    func branches(_ r: Repo) async throws -> [Branch] {
        try await get("/repos/\(r.fullName)/branches", query: ["per_page": "100"])
    }

    // Файлы

    func contents(_ r: Repo, path: String, branch: String) async throws -> [ContentItem] {
        try await get(cpath(r, path), query: refQ(branch))
    }

    func fileData(_ r: Repo, path: String, branch: String) async throws -> FileBlob {
        let meta: FileJSON = try await get(cpath(r, path), query: refQ(branch))
        if let c = meta.content, !c.isEmpty, meta.encoding == "base64" {
            let clean = c.replacingOccurrences(of: "\n", with: "")
            if let d = Data(base64Encoded: clean) {
                return FileBlob(data: d, sha: meta.sha)
            }
        }
        let raw = try await perform(try make("GET", cpath(r, path), query: refQ(branch), accept: "application/vnd.github.raw+json"))
        return FileBlob(data: raw, sha: meta.sha)
    }

    func existingSha(_ r: Repo, path: String, branch: String) async -> String? {
        do {
            let m: FileJSON = try await get(cpath(r, path), query: refQ(branch))
            return m.sha
        } catch {
            return nil
        }
    }

    func putFile(_ r: Repo, path: String, data: Data, message: String, branch: String, sha: String?) async throws -> String {
        var body: [String: Any] = ["message": message, "content": data.base64EncodedString()]
        if !branch.isEmpty { body["branch"] = branch }
        if let sha = sha, !sha.isEmpty { body["sha"] = sha }
        let d = try await perform(try make("PUT", cpath(r, path), body: body))
        let res = try decoder.decode(PutResponse.self, from: d)
        return res.content?.sha ?? ""
    }

    func deleteFile(_ r: Repo, path: String, sha: String, message: String, branch: String) async throws {
        var body: [String: Any] = ["message": message, "sha": sha]
        if !branch.isEmpty { body["branch"] = branch }
        _ = try await perform(try make("DELETE", cpath(r, path), body: body))
    }

    // Actions

    func runs(_ r: Repo, perPage: Int) async throws -> [WorkflowRun] {
        let res: RunsResponse = try await get("/repos/\(r.fullName)/actions/runs", query: ["per_page": "\(perPage)"])
        return res.workflowRuns
    }

    func run(_ r: Repo, id: Int) async throws -> WorkflowRun {
        try await get("/repos/\(r.fullName)/actions/runs/\(id)")
    }

    func jobs(_ r: Repo, runID: Int) async throws -> [Job] {
        let res: JobsResponse = try await get("/repos/\(r.fullName)/actions/runs/\(runID)/jobs", query: ["per_page": "50"])
        return res.jobs
    }

    func artifacts(_ r: Repo, runID: Int) async throws -> [Artifact] {
        let res: ArtifactsResponse = try await get("/repos/\(r.fullName)/actions/runs/\(runID)/artifacts")
        return res.artifacts
    }

    func rerun(_ r: Repo, runID: Int) async throws {
        _ = try await perform(try make("POST", "/repos/\(r.fullName)/actions/runs/\(runID)/rerun"))
    }

    func cancel(_ r: Repo, runID: Int) async throws {
        _ = try await perform(try make("POST", "/repos/\(r.fullName)/actions/runs/\(runID)/cancel"))
    }

    func deleteRun(_ r: Repo, runID: Int) async throws {
        _ = try await perform(try make("DELETE", "/repos/\(r.fullName)/actions/runs/\(runID)"))
    }

    func workflows(_ r: Repo) async throws -> [Workflow] {
        let res: WorkflowsResponse = try await get("/repos/\(r.fullName)/actions/workflows")
        return res.workflows
    }

    func dispatch(_ r: Repo, workflowID: Int, ref: String) async throws {
        _ = try await perform(try make("POST", "/repos/\(r.fullName)/actions/workflows/\(workflowID)/dispatches", body: ["ref": ref]))
    }

    func jobLog(_ r: Repo, jobID: Int) async throws -> String {
        let d = try await perform(try make("GET", "/repos/\(r.fullName)/actions/jobs/\(jobID)/logs"))
        return String(decoding: d, as: UTF8.self)
    }

    func downloadArtifact(_ a: Artifact) async throws -> Data {
        guard let u = URL(string: a.archiveDownloadUrl) else { throw APIError.bad }
        return try await perform(try build("GET", url: u))
    }
}

// MARK: - Уведомления

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@MainActor
final class RunWatcher {
    private var task: Task<Void, Never>?
    private var known: [Int: RunState] = [:]

    func start(app: AppState) {
        stop()
        task = Task { [weak app] in
            while !Task.isCancelled {
                if let app = app { await self.poll(app) }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func poll(_ app: AppState) async {
        for r in app.repos.prefix(6) {
            guard let runs = try? await app.client.runs(r, perPage: 5) else { continue }
            for run in runs {
                let now = run.state
                if let before = known[run.id],
                   before == .running || before == .queued,
                   now != .running, now != .queued {
                    notify(title: "Сборка: \(now.title)", body: "\(r.name) · \(run.title)")
                }
                known[run.id] = now
            }
        }
    }

    private func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

// MARK: - Состояние приложения

@MainActor
final class AppState: ObservableObject {
    @Published var token: String?
    @Published var user: GHUser?
    @Published var repos: [Repo] = []
    @Published var reposLoading = false
    @Published var toast: Toast?
    @Published var notifOn = false {
        didSet {
            UserDefaults.standard.set(notifOn, forKey: "notifOn")
            if notifOn {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
                watcher.start(app: self)
            } else {
                watcher.stop()
            }
        }
    }

    private var api: GitHubAPI?
    let watcher = RunWatcher()

    init() {
        let t = Keychain.load()
        token = t
        if let t = t { api = GitHubAPI(token: t) }
        notifOn = UserDefaults.standard.bool(forKey: "notifOn")
    }

    var client: GitHubAPI {
        api ?? GitHubAPI(token: "")
    }

    func login(_ t: String) async throws {
        let a = GitHubAPI(token: t)
        let u = try await a.user()
        Keychain.save(t)
        api = a
        user = u
        token = t
    }

    func bootstrap() async {
        guard api != nil else { return }
        if user == nil {
            user = try? await client.user()
        }
        await loadRepos()
        if notifOn { watcher.start(app: self) }
    }

    func loadRepos() async {
        guard api != nil else { return }
        if repos.isEmpty { reposLoading = true }
        do {
            let r = try await client.repos()
            if r != repos { repos = r }
        } catch {
            if let e = error as? APIError, case .http(let code, _) = e, code == 401 {
                logout()
            } else if !isCancel(error) {
                say(errText(error), error: true)
            }
        }
        reposLoading = false
    }

    func deleteRepo(_ r: Repo) async {
        do {
            try await client.deleteRepo(r)
            repos.removeAll { $0.id == r.id }
            say("Репозиторий удалён")
        } catch {
            say(errText(error), error: true)
        }
    }

    func logout() {
        watcher.stop()
        Keychain.clear()
        api = nil
        user = nil
        repos = []
        token = nil
    }

    func say(_ text: String, error: Bool = false) {
        let t = Toast(text: text, isError: error)
        withAnimation(.snappy) { toast = t }
        if error { Haptic.err() } else { Haptic.ok() }
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if self.toast?.id == t.id {
                withAnimation(.snappy) { self.toast = nil }
            }
        }
    }
}

// MARK: - Навигация

enum Route: Hashable {
    case repo(Repo)
    case files(Repo, String, String)
    case file(Repo, ContentItem, String)
    case runs(Repo)
    case run(Repo, WorkflowRun)
    case log(Repo, Job)
    case workflows(Repo)
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .repo(let r):
            RepoDetailView(repo: r)
        case .files(let r, let path, let branch):
            FilesView(repo: r, path: path, branch: branch)
        case .file(let r, let item, let branch):
            FileView(repo: r, item: item, branch: branch)
        case .runs(let r):
            RunsListView(repo: r)
        case .run(let r, let run):
            RunDetailView(repo: r, initial: run)
        case .log(let r, let job):
            LogView(repo: r, job: job)
        case .workflows(let r):
            WorkflowsView(repo: r)
        }
    }
}

extension View {
    func routes() -> some View {
        navigationDestination(for: Route.self) { RouteView(route: $0) }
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
    @EnvironmentObject private var app: AppState

    var body: some View {
        ZStack {
            if app.token == nil {
                LoginView()
            } else {
                MainTabs()
            }
        }
        .overlay(alignment: .top) {
            if let t = app.toast {
                ToastView(toast: t)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: app.token) {
            if app.token != nil {
                await app.bootstrap()
            }
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            ReposView()
                .tabItem { Label("Репозитории", systemImage: "books.vertical") }
            ActionsView()
                .tabItem { Label("Сборки", systemImage: "bolt.horizontal") }
            ProfileView()
                .tabItem { Label("Профиль", systemImage: "person.crop.circle") }
        }
    }
}

// MARK: - Мелкие компоненты

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? Color.red : Color.green)
            Text(toast.text)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 20)
    }
}

struct IconTile: View {
    let symbol: String
    var color: Color = .accentColor
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.white)
            .padding(size * 0.2)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
    }
}

struct StatusBadge: View {
    let state: RunState

    var body: some View {
        Text(state.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(state.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(state.color.opacity(0.15), in: Capsule())
    }
}

struct ErrorRow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.red)
    }
}

struct LoadingRow: View {
    var text = "Загрузка…"

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).foregroundStyle(.secondary)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct RunRow: View {
    let run: WorkflowRun
    var repoName: String? = nil

    var subtitle: String {
        var parts: [String] = []
        if let r = repoName { parts.append(r) }
        if let n = run.runNumber { parts.append("#\(n)") }
        if let b = run.headBranch { parts.append(b) }
        let a = Fmt.ago(run.createdAt)
        if !a.isEmpty { parts.append(a) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: run.state.symbol)
                .font(.system(size: 20))
                .foregroundStyle(run.state.color)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(run.title).lineLimit(2)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Вход

struct LoginView: View {
    @EnvironmentObject private var app: AppState
    @State private var token = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                IconTile(symbol: "paperplane.fill", size: 88)
                    .padding(.top, 70)
                Text("Пушик").font(.largeTitle.bold())
                Text("Клиент GitHub: репозитории, файлы и сборки")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                SecureField("Токен GitHub", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 10)

                if let e = error { ErrorRow(text: e) }

                Button {
                    Task {
                        busy = true
                        error = nil
                        do { try await app.login(token.trimmed) } catch { self.error = errText(error) }
                        busy = false
                    }
                } label: {
                    HStack {
                        if busy { ProgressView() }
                        Text("Войти").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(token.trimmed.isEmpty || busy)

                Button("Вставить из буфера") {
                    token = UIPasteboard.general.string?.trimmed ?? ""
                }

                if let u = URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=Pushik") {
                    Link("Создать токен на GitHub", destination: u)
                        .font(.footnote)
                }
                Text("Токену нужны права repo, workflow и delete_repo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - Репозитории

struct ReposView: View {
    @EnvironmentObject private var app: AppState
    @State private var query = ""
    @State private var filter = 0
    @State private var showCreate = false
    @State private var showDelete = false
    @State private var toDelete: Repo?

    var filtered: [Repo] {
        app.repos.filter { r in
            let okFilter = filter == 0 || (filter == 1 && !r.isPrivate) || (filter == 2 && r.isPrivate)
            let okQuery = query.isEmpty || r.name.localizedCaseInsensitiveContains(query)
            return okFilter && okQuery
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Фильтр", selection: $filter) {
                        Text("Все").tag(0)
                        Text("Публичные").tag(1)
                        Text("Приватные").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
                Section {
                    if app.reposLoading && app.repos.isEmpty {
                        LoadingRow()
                    } else if filtered.isEmpty {
                        Text("Ничего не найдено").foregroundStyle(.secondary)
                    }
                    ForEach(filtered) { r in
                        NavigationLink(value: Route.repo(r)) {
                            RepoRow(repo: r)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                toDelete = r
                                showDelete = true
                            } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Репозитории")
            .searchable(text: $query, prompt: "Поиск")
            .refreshable { await app.loadRepos() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                }
            }
            .routes()
        }
        .sheet(isPresented: $showCreate) { CreateRepoView() }
        .confirmationDialog("Удалить репозиторий?", isPresented: $showDelete, titleVisibility: .visible, presenting: toDelete) { r in
            Button("Удалить \(r.name)", role: .destructive) {
                Task { await app.deleteRepo(r) }
            }
        } message: { r in
            Text("Это действие нельзя отменить.")
        }
    }
}

struct RepoRow: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: repo.isPrivate ? "lock.fill" : "book.closed.fill",
                     color: repo.isPrivate ? .orange : .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(repo.name).lineLimit(1)
                if let d = repo.description, !d.isEmpty {
                    Text(d)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

struct CreateRepoView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var isPrivate = true
    @State private var readme = true
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Описание", text: $desc)
                }
                Section {
                    Toggle("Приватный", isOn: $isPrivate)
                    Toggle("Добавить README", isOn: $readme)
                }
                if busy {
                    Section { LoadingRow(text: "Создаю…") }
                }
            }
            .navigationTitle("Новый репозиторий")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Создать") { create() }
                        .disabled(name.trimmed.isEmpty || busy)
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func create() {
        busy = true
        Task {
            do {
                let r = try await app.client.createRepo(name: name.trimmed, description: desc.trimmed, isPrivate: isPrivate, readme: readme)
                app.repos.insert(r, at: 0)
                app.say("Репозиторий создан")
                dismiss()
            } catch {
                app.say(errText(error), error: true)
            }
            busy = false
        }
    }
}

struct RepoDetailView: View {
    let repo: Repo
    @EnvironmentObject private var app: AppState
    @State private var branches: [Branch] = []
    @State private var branch: String
    @State private var showUpload = false
    @State private var showNew = false

    init(repo: Repo) {
        self.repo = repo
        _branch = State(initialValue: repo.defaultBranch ?? "main")
    }

    var body: some View {
        List {
            Section {
                if let d = repo.description, !d.isEmpty {
                    Text(d)
                }
                LabeledContent("Доступ", value: repo.isPrivate ? "Приватный" : "Публичный")
                if let l = repo.language {
                    LabeledContent("Язык", value: l)
                }
                LabeledContent("Ветка", value: branch)
            }

            Section("Код") {
                NavigationLink(value: Route.files(repo, "", branch)) {
                    Label("Файлы", systemImage: "folder")
                }
                Button { showUpload = true } label: {
                    Label("Залить файлы", systemImage: "square.and.arrow.up")
                }
                Button { showNew = true } label: {
                    Label("Новый текстовый файл", systemImage: "doc.badge.plus")
                }
            }

            Section("Actions") {
                NavigationLink(value: Route.runs(repo)) {
                    Label("Сборки", systemImage: "bolt.horizontal")
                }
                NavigationLink(value: Route.workflows(repo)) {
                    Label("Запуск процессов", systemImage: "play.circle")
                }
            }

            Section {
                if let s = repo.htmlUrl, let u = URL(string: s) {
                    Link(destination: u) {
                        Label("Открыть на GitHub", systemImage: "safari")
                    }
                    Button { copyToClipboard(s) } label: {
                        Label("Скопировать ссылку", systemImage: "link")
                    }
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if branches.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Ветка", selection: $branch) {
                            ForEach(branches) { b in Text(b.name).tag(b.name) }
                        }
                    } label: {
                        Image(systemName: "arrow.triangle.branch")
                    }
                }
            }
        }
        .task {
            branches = (try? await app.client.branches(repo)) ?? []
        }
        .sheet(isPresented: $showUpload) {
            UploadSheet(repo: repo, branch: branch, folder: "", onDone: {})
        }
        .sheet(isPresented: $showNew) {
            NewFileSheet(repo: repo, branch: branch, folder: "", onDone: {})
        }
    }
}

// MARK: - Файлы

func fileSymbol(_ name: String) -> String {
    let ext = (name as NSString).pathExtension.lowercased()
    switch ext {
    case "png", "jpg", "jpeg", "gif", "webp", "heic": return "photo"
    case "swift", "dart", "kt", "java", "js", "ts", "py", "go", "rs", "c", "cpp", "h", "html", "css": return "chevron.left.forwardslash.chevron.right"
    case "md", "txt": return "doc.text"
    case "zip", "ipa", "apk", "gz", "tar": return "shippingbox"
    default: return "doc"
    }
}

struct FilesView: View {
    let repo: Repo
    let path: String
    let branch: String
    @EnvironmentObject private var app: AppState
    @State private var items: [ContentItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var showUpload = false
    @State private var showNew = false
    @State private var showDelete = false
    @State private var toDelete: ContentItem?

    var title: String { path.isEmpty ? "Файлы" : (path as NSString).lastPathComponent }

    var sorted: [ContentItem] {
        items.sorted { a, b in
            a.isDir != b.isDir ? a.isDir : a.name.lowercased() < b.name.lowercased()
        }
    }

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            if loading && items.isEmpty {
                LoadingRow()
            } else if items.isEmpty && error == nil {
                Text("Папка пуста").foregroundStyle(.secondary)
            }
            ForEach(sorted) { item in
                if item.isDir {
                    NavigationLink(value: Route.files(repo, item.path, branch)) {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 26)
                            Text(item.name).lineLimit(1)
                        }
                    }
                } else {
                    NavigationLink(value: Route.file(repo, item, branch)) {
                        HStack(spacing: 12) {
                            Image(systemName: fileSymbol(item.name))
                                .foregroundStyle(.secondary)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1)
                                Text(Fmt.size(item.size))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            toDelete = item
                            showDelete = true
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showUpload = true } label: {
                        Label("Залить файлы", systemImage: "square.and.arrow.up")
                    }
                    Button { showNew = true } label: {
                        Label("Новый текстовый файл", systemImage: "doc.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showUpload) {
            UploadSheet(repo: repo, branch: branch, folder: path, onDone: { Task { await load() } })
        }
        .sheet(isPresented: $showNew) {
            NewFileSheet(repo: repo, branch: branch, folder: path, onDone: { Task { await load() } })
        }
        .confirmationDialog("Удалить файл?", isPresented: $showDelete, titleVisibility: .visible, presenting: toDelete) { item in
            Button("Удалить \(item.name)", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteFile(repo, path: item.path, sha: item.sha, message: "Delete \(item.name)", branch: branch)
                        app.say("Файл удалён")
                        await load()
                    } catch {
                        app.say(errText(error), error: true)
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            let r = try await app.client.contents(repo, path: path, branch: branch)
            if r != items { items = r }
            error = nil
        } catch {
            if !isCancel(error) { self.error = errText(error) }
        }
        loading = false
    }
}

struct FileView: View {
    let repo: Repo
    let item: ContentItem
    let branch: String
    @EnvironmentObject private var app: AppState
    @State private var text = ""
    @State private var original = ""
    @State private var sha = ""
    @State private var data: Data?
    @State private var isText = true
    @State private var loading = true
    @State private var error: String?
    @State private var saving = false
    @State private var askCommit = false
    @State private var message = ""
    @State private var share: ShareItem?
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if loading {
                ProgressView()
            } else if let e = error {
                ErrorRow(text: e).padding()
            } else if isText {
                TextEditor(text: $text)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 8)
            } else if let d = data, let ui = UIImage(data: d) {
                ScrollView {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("Это не текстовый файл").font(.headline)
                    Text(Fmt.size(item.size)).foregroundStyle(.secondary)
                    Button("Поделиться") {
                        if let d = data, let u = try? stageFile(name: item.name, data: d) {
                            share = ShareItem(urls: [u])
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if isText && !loading && error == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        message = "Update \(item.name)"
                        askCommit = true
                    }
                    .disabled(text == original || saving)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Вставить всё") {
                        if let s = UIPasteboard.general.string {
                            text = s
                            Haptic.ok()
                        }
                    }
                    Spacer()
                    Button("Копировать") { copyToClipboard(text) }
                    Spacer()
                    Button("Очистить") { text = "" }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { focused = false }
                }
            }
        }
        .alert("Сохранить изменения", isPresented: $askCommit) {
            TextField("Сообщение коммита", text: $message)
            Button("Сохранить") { save() }
            Button("Отмена", role: .cancel) {}
        }
        .sheet(item: $share) { s in ShareSheet(urls: s.urls) }
        .task { await load() }
    }

    private func stageFile(name: String, data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent(name)
        try data.write(to: u)
        return u
    }

    private func load() async {
        do {
            let blob = try await app.client.fileData(repo, path: item.path, branch: branch)
            sha = blob.sha
            data = blob.data
            if let s = String(data: blob.data, encoding: .utf8) {
                text = s
                original = s
                isText = true
            } else {
                isText = false
            }
        } catch {
            if !isCancel(error) { self.error = errText(error) }
        }
        loading = false
    }

    private func save() {
        let m = message.trimmed.isEmpty ? "Update \(item.name)" : message.trimmed
        saving = true
        Task {
            do {
                let newSha = try await app.client.putFile(repo, path: item.path, data: Data(text.utf8), message: m, branch: branch, sha: sha)
                if !newSha.isEmpty { sha = newSha }
                original = text
                app.say("Сохранено")
            } catch {
                app.say(errText(error), error: true)
            }
            saving = false
        }
    }
}

// MARK: - Заливка файлов

struct UploadSheet: View {
    let repo: Repo
    let branch: String
    let onDone: () -> Void
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var folder: String
    @State private var files: [PickedFile] = []
    @State private var message = ""
    @State private var picking = false
    @State private var busy = false
    @State private var progress = ""

    init(repo: Repo, branch: String, folder: String, onDone: @escaping () -> Void) {
        self.repo = repo
        self.branch = branch
        self.onDone = onDone
        _folder = State(initialValue: folder)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($files) { $f in
                        TextField("Имя файла", text: $f.name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .onDelete { files.remove(atOffsets: $0) }
                    Button { picking = true } label: {
                        Label("Выбрать файлы", systemImage: "folder.badge.plus")
                    }
                    Button { pasteFromClipboard() } label: {
                        Label("Вставить из буфера", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("Файлы")
                } footer: {
                    Text("Имя файла можно изменить: он зальётся под этим именем. Файл с таким именем будет заменён.")
                }

                Section("Куда") {
                    TextField("Папка (пусто — корень)", text: $folder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Сообщение коммита", text: $message)
                }

                if busy {
                    Section { LoadingRow(text: progress) }
                }
            }
            .navigationTitle("Залить файлы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Залить") { Task { await upload() } }
                        .disabled(files.isEmpty || busy)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    for u in urls {
                        let ok = u.startAccessingSecurityScopedResource()
                        if let d = try? Data(contentsOf: u) {
                            files.append(PickedFile(name: u.lastPathComponent, data: d))
                        }
                        if ok { u.stopAccessingSecurityScopedResource() }
                    }
                case .failure(let e):
                    app.say(errText(e), error: true)
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func pasteFromClipboard() {
        if let s = UIPasteboard.general.string, !s.isEmpty {
            files.append(PickedFile(name: "file.txt", data: Data(s.utf8)))
        } else if let img = UIPasteboard.general.image, let d = img.pngData() {
            files.append(PickedFile(name: "image.png", data: d))
        } else {
            app.say("В буфере пусто", error: true)
        }
    }

    private func upload() async {
        busy = true
        var done = 0
        for f in files {
            let name = f.name.trimmed
            if name.isEmpty { continue }
            let path = joinPath(folder, name)
            progress = "\(done + 1) из \(files.count): \(name)"
            do {
                let sha = await app.client.existingSha(repo, path: path, branch: branch)
                let msg = message.trimmed.isEmpty ? "Add \(name)" : message.trimmed
                _ = try await app.client.putFile(repo, path: path, data: f.data, message: msg, branch: branch, sha: sha)
                done += 1
            } catch {
                app.say("\(name): \(errText(error))", error: true)
                busy = false
                return
            }
        }
        busy = false
        app.say("Залито файлов: \(done)")
        onDone()
        dismiss()
    }
}

struct NewFileSheet: View {
    let repo: Repo
    let branch: String
    let folder: String
    let onDone: () -> Void
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Имя файла, например notes.txt", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Имя")
                } footer: {
                    if !folder.isEmpty { Text("Папка: \(folder)") }
                }

                Section("Содержимое") {
                    TextEditor(text: $text)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 220)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let s = UIPasteboard.general.string {
                            text = s
                            Haptic.ok()
                        }
                    } label: {
                        Label("Вставить из буфера", systemImage: "doc.on.clipboard")
                    }
                }

                if busy {
                    Section { LoadingRow(text: "Создаю…") }
                }
            }
            .navigationTitle("Новый файл")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Создать") { create() }
                        .disabled(name.trimmed.isEmpty || busy)
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func create() {
        busy = true
        let n = name.trimmed
        let path = joinPath(folder, n)
        Task {
            do {
                let sha = await app.client.existingSha(repo, path: path, branch: branch)
                _ = try await app.client.putFile(repo, path: path, data: Data(text.utf8), message: "Add \(n)", branch: branch, sha: sha)
                app.say("Файл создан")
                onDone()
                dismiss()
            } catch {
                app.say(errText(error), error: true)
            }
            busy = false
        }
    }
}

// MARK: - Сборки

struct ActionsView: View {
    @EnvironmentObject private var app: AppState
    @State private var items: [RunItem] = []
    @State private var loading = true

    var body: some View {
        NavigationStack {
            List {
                if loading && items.isEmpty {
                    LoadingRow()
                } else if items.isEmpty {
                    Text("Сборок пока нет").foregroundStyle(.secondary)
                }
                if !items.isEmpty {
                    Section("Последние") {
                        ForEach(items) { it in
                            NavigationLink(value: Route.run(it.repo, it.run)) {
                                RunRow(run: it.run, repoName: it.repo.name)
                            }
                        }
                    }
                }
                if !app.repos.isEmpty {
                    Section("По репозиториям") {
                        ForEach(app.repos) { r in
                            NavigationLink(value: Route.runs(r)) {
                                Label(r.name, systemImage: "shippingbox")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Сборки")
            .refreshable { await load() }
            .routes()
        }
        .task(id: app.repos.count) {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    private func load() async {
        let list = Array(app.repos.prefix(8))
        if list.isEmpty {
            loading = app.reposLoading
            return
        }
        let api = app.client
        var out: [RunItem] = []
        await withTaskGroup(of: [RunItem].self) { g in
            for r in list {
                g.addTask {
                    let runs = (try? await api.runs(r, perPage: 5)) ?? []
                    return runs.map { RunItem(repo: r, run: $0) }
                }
            }
            for await part in g { out += part }
        }
        out.sort { (Fmt.date($0.run.createdAt) ?? .distantPast) > (Fmt.date($1.run.createdAt) ?? .distantPast) }
        let top = Array(out.prefix(30))
        if top.map({ $0.run }) != items.map({ $0.run }) { items = top }
        loading = false
    }
}

struct RunsListView: View {
    let repo: Repo
    @EnvironmentObject private var app: AppState
    @State private var runs: [WorkflowRun] = []
    @State private var loading = true
    @State private var error: String?
    @State private var filter = 0

    var shown: [WorkflowRun] {
        switch filter {
        case 1: return runs.filter { $0.state == .running || $0.state == .queued }
        case 2: return runs.filter { $0.state == .success }
        case 3: return runs.filter { $0.state == .failure }
        default: return runs
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Фильтр", selection: $filter) {
                    Text("Все").tag(0)
                    Text("Идут").tag(1)
                    Text("Успех").tag(2)
                    Text("Ошибки").tag(3)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            Section {
                if let e = error, runs.isEmpty { ErrorRow(text: e) }
                if loading && runs.isEmpty {
                    LoadingRow()
                } else if shown.isEmpty && error == nil {
                    Text("Ничего нет").foregroundStyle(.secondary)
                }
                ForEach(shown) { r in
                    NavigationLink(value: Route.run(repo, r)) {
                        RunRow(run: r)
                    }
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            while !Task.isCancelled {
                await load()
                let active = runs.contains { $0.state == .running || $0.state == .queued }
                try? await Task.sleep(nanoseconds: active ? 6_000_000_000 : 20_000_000_000)
            }
        }
    }

    private func load() async {
        do {
            let r = try await app.client.runs(repo, perPage: 40)
            if r != runs { runs = r }
            error = nil
        } catch {
            if !isCancel(error) { self.error = errText(error) }
        }
        loading = false
    }
}

struct RunDetailView: View {
    let repo: Repo
    let initial: WorkflowRun
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var run: WorkflowRun?
    @State private var jobs: [Job] = []
    @State private var artifacts: [Artifact] = []
    @State private var downloading: Int?
    @State private var share: ShareItem?
    @State private var showDelete = false

    var cur: WorkflowRun { run ?? initial }

    var body: some View {
        List {
            Section {
                HStack {
                    StatusBadge(state: cur.state)
                    Spacer()
                    Text(Fmt.span(cur.runStartedAt ?? cur.createdAt, cur.state == .running ? nil : cur.updatedAt))
                        .foregroundStyle(.secondary)
                }
                Text(cur.title)
                LabeledContent("Ветка", value: cur.headBranch ?? "—")
                LabeledContent("Событие", value: cur.event ?? "—")
            }

            ForEach(jobs) { job in
                Section(job.name) {
                    ForEach(job.steps ?? []) { s in
                        let st = RunState(s.status, s.conclusion)
                        HStack(spacing: 12) {
                            Image(systemName: st.symbol)
                                .foregroundStyle(st.color)
                                .frame(width: 22)
                            Text(s.name).lineLimit(2)
                        }
                    }
                    NavigationLink(value: Route.log(repo, job)) {
                        Label("Лог", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }

            if !artifacts.isEmpty {
                Section {
                    ForEach(artifacts) { a in
                        Button { download(a) } label: {
                            HStack {
                                Label(a.name, systemImage: "shippingbox")
                                Spacer()
                                if downloading == a.id {
                                    ProgressView()
                                } else {
                                    Text(a.expired == true ? "Истёк" : Fmt.size(a.sizeInBytes))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(a.expired == true || downloading != nil)
                    }
                } header: {
                    Text("Артефакты")
                } footer: {
                    Text("Нажмите, чтобы скачать готовый файл.")
                }
            }
        }
        .navigationTitle("Сборка #\(cur.runNumber ?? 0)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if cur.state == .running || cur.state == .queued {
                        Button { act { try await app.client.cancel(repo, runID: initial.id) } } label: {
                            Label("Отменить", systemImage: "stop.circle")
                        }
                    }
                    Button { act { try await app.client.rerun(repo, runID: initial.id) } } label: {
                        Label("Перезапустить", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) { showDelete = true } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Удалить сборку?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                Task {
                    do {
                        try await app.client.deleteRun(repo, runID: initial.id)
                        app.say("Сборка удалена")
                        dismiss()
                    } catch {
                        app.say(errText(error), error: true)
                    }
                }
            }
        }
        .sheet(item: $share) { s in ShareSheet(urls: s.urls) }
        .task {
            while !Task.isCancelled {
                await load()
                let active = cur.state == .running || cur.state == .queued
                try? await Task.sleep(nanoseconds: active ? 4_000_000_000 : 30_000_000_000)
            }
        }
    }

    private func load() async {
        if let r = try? await app.client.run(repo, id: initial.id), r != run { run = r }
        if let j = try? await app.client.jobs(repo, runID: initial.id), j != jobs { jobs = j }
        if let a = try? await app.client.artifacts(repo, runID: initial.id), a != artifacts { artifacts = a }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                app.say("Готово")
                await load()
            } catch {
                app.say(errText(error), error: true)
            }
        }
    }

    private func download(_ a: Artifact) {
        downloading = a.id
        Task {
            do {
                let d = try await app.client.downloadArtifact(a)
                let urls = try ArtifactFiles.prepare(name: a.name, data: d)
                share = ShareItem(urls: urls)
            } catch {
                app.say(errText(error), error: true)
            }
            downloading = nil
        }
    }
}

struct LogView: View {
    let repo: Repo
    let job: Job
    @EnvironmentObject private var app: AppState
    @State private var allLines: [String] = []
    @State private var errLines: [String] = []
    @State private var loading = true
    @State private var error: String?
    @State private var onlyErrors = true

    var lines: [String] {
        let src = onlyErrors ? errLines : allLines
        return Array(src.suffix(2000))
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Режим", selection: $onlyErrors) {
                Text("Ошибки").tag(true)
                Text("Весь лог").tag(false)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if loading {
                Spacer()
                ProgressView()
                Spacer()
            } else if let e = error {
                ErrorRow(text: e).padding()
                Spacer()
            } else if lines.isEmpty {
                Spacer()
                Text(onlyErrors ? "Ошибок в логе не найдено" : "Лог пуст")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                            Text(l)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle(job.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { copyToClipboard(lines.joined(separator: "\n")) } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(lines.isEmpty)
            }
        }
        .task { await load() }
    }

    private func stripStamp(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\u{FEFF}", with: "")
        if let sp = t.firstIndex(of: " ") {
            let head = t[t.startIndex..<sp]
            if head.hasSuffix("Z") && head.contains("T") {
                t = String(t[t.index(after: sp)...])
            }
        }
        return t
    }

    private func load() async {
        do {
            let raw = try await app.client.jobLog(repo, jobID: job.id)
            let all = raw.split(separator: "\n", omittingEmptySubsequences: true).map { stripStamp(String($0)) }
            allLines = all
            errLines = all.filter { l in
                let low = l.lowercased()
                return low.contains("error") || low.contains("fatal") || low.contains("failed") || low.contains("exception")
            }
        } catch {
            if !isCancel(error) { self.error = errText(error) }
        }
        loading = false
    }
}

struct WorkflowsView: View {
    let repo: Repo
    @EnvironmentObject private var app: AppState
    @State private var flows: [Workflow] = []
    @State private var branches: [Branch] = []
    @State private var loading = true

    var branchNames: [String] {
        branches.isEmpty ? [repo.defaultBranch ?? "main"] : branches.map { $0.name }
    }

    var body: some View {
        List {
            if loading && flows.isEmpty {
                LoadingRow()
            } else if flows.isEmpty {
                Text("Процессов нет").foregroundStyle(.secondary)
            }
            ForEach(flows) { w in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.name).lineLimit(1)
                        if let p = w.path {
                            Text(p)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Menu {
                        ForEach(branchNames, id: \.self) { b in
                            Button(b) { run(w, b) }
                        }
                    } label: {
                        Text("Запустить")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle("Запуск")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        flows = ((try? await app.client.workflows(repo)) ?? []).filter { $0.state == nil || $0.state == "active" }
        branches = (try? await app.client.branches(repo)) ?? []
        loading = false
    }

    private func run(_ w: Workflow, _ branch: String) {
        Task {
            do {
                try await app.client.dispatch(repo, workflowID: w.id, ref: branch)
                app.say("Запущено")
            } catch {
                app.say(errText(error), error: true)
            }
        }
    }
}

// MARK: - Профиль

struct ProfileView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var theme: ThemeStore
    @State private var showLogout = false

    var body: some View {
        NavigationStack {
            List {
                if let u = app.user {
                    Section {
                        HStack(spacing: 14) {
                            AsyncImage(url: URL(string: u.avatarUrl ?? "")) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                Color.gray.opacity(0.2)
                            }
                            .frame(width: 56, height: 56)
                            .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.name ?? u.login).font(.headline)
                                Text("@" + u.login).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Оформление") {
                    Menu {
                        ForEach(Palette.accents.indices, id: \.self) { i in
                            Button {
                                theme.accentIndex = i
                            } label: {
                                Label {
                                    Text(Palette.accents[i].name)
                                } icon: {
                                    Image(uiImage: Palette.dot(i))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            IconTile(symbol: "paintpalette.fill", color: .pink)
                            Text("Цвет").foregroundStyle(Color.primary)
                            Spacer()
                            Image(uiImage: Palette.dot(theme.accentIndex))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }

                    Picker(selection: $theme.mode) {
                        Text("Системная").tag(0)
                        Text("Светлая").tag(1)
                        Text("Тёмная").tag(2)
                    } label: {
                        HStack(spacing: 12) {
                            IconTile(symbol: "circle.lefthalf.filled", color: .indigo)
                            Text("Тема")
                        }
                    }
                }

                Section {
                    Toggle(isOn: $app.notifOn) {
                        HStack(spacing: 12) {
                            IconTile(symbol: "bell.fill", color: .red)
                            Text("Уведомления о сборках")
                        }
                    }
                } footer: {
                    Text("Уведомления приходят, пока приложение открыто.")
                }

                Section {
                    LabeledContent("Версия", value: Config.version)
                }

                Section {
                    Button("Выйти", role: .destructive) { showLogout = true }
                }
            }
            .navigationTitle("Профиль")
            .confirmationDialog("Выйти из аккаунта?", isPresented: $showLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { app.logout() }
            }
        }
    }
}

// КОНЕЦ ФАЙЛА
