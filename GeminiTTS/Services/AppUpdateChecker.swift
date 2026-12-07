import Foundation

/// 语义化版本号解析与比较（支持 v 前缀及 -rc / -beta.1 / -alpha2 等预发布标识）
struct AppSemanticVersion: Equatable, Comparable, CustomStringConvertible {
    enum PreReleaseToken: Equatable, Comparable {
        case number(Int)
        case text(String)

        static func < (lhs: PreReleaseToken, rhs: PreReleaseToken) -> Bool {
            switch (lhs, rhs) {
            case (.number(let a), .number(let b)):
                return a < b
            case (.text(let a), .text(let b)):
                return a < b
            case (.number, .text):
                // 遵循 SemVer 2.0.0：纯数字标识优先级低于字符标识
                return true
            case (.text, .number):
                return false
            }
        }
    }

    let raw: String
    let core: [Int]
    let prereleaseTokens: [PreReleaseToken]

    var isPrerelease: Bool { !prereleaseTokens.isEmpty }
    var description: String { raw }

    init?(_ string: String) {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // 忽略 SemVer build metadata（+ 之后的内容）
        let withoutBuild = trimmed.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? trimmed
        let parts = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreStrings = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard !coreStrings.isEmpty else { return nil }

        var parsedCore: [Int] = []
        parsedCore.reserveCapacity(coreStrings.count)
        for segment in coreStrings {
            guard !segment.isEmpty, let value = Int(segment), value >= 0 else { return nil }
            parsedCore.append(value)
        }

        let tokens: [PreReleaseToken]
        if parts.count > 1 {
            let pre = String(parts[1])
            guard !pre.isEmpty else { return nil }
            tokens = Self.tokenizePrerelease(pre)
            guard !tokens.isEmpty else { return nil }
        } else {
            tokens = []
        }

        self.raw = trimmed
        self.core = parsedCore
        self.prereleaseTokens = tokens
    }

    static func == (lhs: AppSemanticVersion, rhs: AppSemanticVersion) -> Bool {
        let count = max(lhs.core.count, rhs.core.count)
        for index in 0..<count {
            let a = index < lhs.core.count ? lhs.core[index] : 0
            let b = index < rhs.core.count ? rhs.core[index] : 0
            if a != b { return false }
        }
        return lhs.prereleaseTokens == rhs.prereleaseTokens
    }

    static func < (lhs: AppSemanticVersion, rhs: AppSemanticVersion) -> Bool {
        let count = max(lhs.core.count, rhs.core.count)
        for index in 0..<count {
            let a = index < lhs.core.count ? lhs.core[index] : 0
            let b = index < rhs.core.count ? rhs.core[index] : 0
            if a != b { return a < b }
        }

        // 同主版本号下：正式版 > 预发布版
        if lhs.prereleaseTokens.isEmpty && rhs.prereleaseTokens.isEmpty {
            return false
        }
        if lhs.prereleaseTokens.isEmpty {
            return false
        }
        if rhs.prereleaseTokens.isEmpty {
            return true
        }

        let shared = min(lhs.prereleaseTokens.count, rhs.prereleaseTokens.count)
        for index in 0..<shared {
            let a = lhs.prereleaseTokens[index]
            let b = rhs.prereleaseTokens[index]
            if a != b { return a < b }
        }
        return lhs.prereleaseTokens.count < rhs.prereleaseTokens.count
    }

    private static func tokenizePrerelease(_ prerelease: String) -> [PreReleaseToken] {
        var tokens: [PreReleaseToken] = []
        let segments = prerelease.split { $0 == "." || $0 == "-" || $0 == "_" }
        for segment in segments {
            var current = ""
            var currentIsDigit: Bool?
            for scalar in segment.unicodeScalars {
                let isDigit = CharacterSet.decimalDigits.contains(scalar)
                if let prev = currentIsDigit, prev != isDigit, !current.isEmpty {
                    appendToken(current, isDigit: prev, to: &tokens)
                    current = ""
                }
                current.unicodeScalars.append(scalar)
                currentIsDigit = isDigit
            }
            if let prev = currentIsDigit, !current.isEmpty {
                appendToken(current, isDigit: prev, to: &tokens)
            }
        }
        return tokens
    }

    private static func appendToken(_ value: String, isDigit: Bool, to tokens: inout [PreReleaseToken]) {
        if isDigit, let number = Int(value) {
            tokens.append(.number(number))
        } else {
            tokens.append(.text(value.lowercased()))
        }
    }
}

struct GitHubRelease: Identifiable, Equatable, Decodable {
    struct Asset: Identifiable, Equatable, Decodable {
        let id: Int
        let name: String
        let browserDownloadURL: URL
        let size: Int64

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    let id: Int
    let tagName: String
    let name: String
    let body: String
    let htmlURL: URL
    let isPrerelease: Bool
    let isDraft: Bool
    let publishedAt: Date?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case id
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case isPrerelease = "prerelease"
        case isDraft = "draft"
        case publishedAt = "published_at"
        case assets
    }

    init(
        id: Int,
        tagName: String,
        name: String,
        body: String,
        htmlURL: URL,
        isPrerelease: Bool,
        isDraft: Bool,
        publishedAt: Date?,
        assets: [Asset]
    ) {
        self.id = id
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.isPrerelease = isPrerelease
        self.isDraft = isDraft
        self.publishedAt = publishedAt
        self.assets = assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tag = try container.decode(String.self, forKey: .tagName)
        self.id = try container.decode(Int.self, forKey: .id)
        self.tagName = tag
        let decodedName = try container.decodeIfPresent(String.self, forKey: .name)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = (decodedName?.isEmpty == false) ? decodedName! : tag
        self.body = (try container.decodeIfPresent(String.self, forKey: .body) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.htmlURL = try container.decode(URL.self, forKey: .htmlURL)
        self.isPrerelease = try container.decodeIfPresent(Bool.self, forKey: .isPrerelease) ?? false
        self.isDraft = try container.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
        self.assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []

        if let publishedString = try container.decodeIfPresent(String.self, forKey: .publishedAt) {
            self.publishedAt = Self.parseISO8601Date(publishedString)
        } else {
            self.publishedAt = nil
        }
    }

    var displayVersion: String {
        if tagName.hasPrefix("v") || tagName.hasPrefix("V") {
            return String(tagName.dropFirst())
        }
        return tagName
    }

    var ipaAsset: Asset? {
        assets.first { $0.name.lowercased().hasSuffix(".ipa") }
    }

    private static func parseISO8601Date(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }
}

struct AppUpdateInfo: Equatable, Identifiable {
    let currentVersion: String
    /// 仓库中版本号最高的正式版（若存在）
    let latestStable: GitHubRelease?
    /// 当存在高于当前版本且高于最新正式版的测试版时返回
    let latestPrerelease: GitHubRelease?

    var id: String {
        "\(latestStable?.id ?? 0)-\(latestPrerelease?.id ?? 0)"
    }

    var hasStableUpdate: Bool {
        guard let current = AppSemanticVersion(currentVersion),
              let stable = latestStable,
              let stableVersion = AppSemanticVersion(stable.tagName) else { return false }
        return stableVersion > current
    }

    var hasPrereleaseUpdate: Bool {
        latestPrerelease != nil
    }

    var headlineTagName: String {
        latestPrerelease?.tagName ?? latestStable?.tagName ?? ""
    }
}

enum AppUpdateCheckResult: Equatable {
    case updateAvailable(AppUpdateInfo)
    case upToDate(currentVersion: String, latestRelease: GitHubRelease?)
}

enum AppUpdateCheckerError: LocalizedError, Equatable {
    case invalidCurrentVersion(String)
    case rateLimited
    case httpError(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidCurrentVersion(let version):
            return "无法识别当前版本号（\(version)）。"
        case .rateLimited:
            return "GitHub API 请求频率受限，请稍后再试或直接前往 GitHub 查看。"
        case .httpError(let code):
            return "检查更新失败（HTTP \(code)）。"
        case .invalidResponse:
            return "未能解析 GitHub 返回的版本信息。"
        }
    }
}

struct AppUpdateChecker {
    static let repository = "MiQieR/Sonora-TTS-iOS"
    static let repositoryURL = URL(string: "https://github.com/\(repository)")!

    let session: URLSession
    let releasesURL: URL

    init(session: URLSession = .shared, repository: String = AppUpdateChecker.repository) {
        self.session = session
        self.releasesURL = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=20")!
    }

    /// 检查 GitHub Releases（包含正式版与预发布版，自动过滤草稿）
    func checkForUpdates(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let current = AppSemanticVersion(currentVersion) else {
            throw AppUpdateCheckerError.invalidCurrentVersion(currentVersion)
        }

        var request = URLRequest(url: releasesURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Sonora-iOS/\(current.raw)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateCheckerError.invalidResponse
        }
        if http.statusCode == 403 {
            throw AppUpdateCheckerError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppUpdateCheckerError.httpError(http.statusCode)
        }

        let releases: [GitHubRelease]
        do {
            releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        } catch {
            throw AppUpdateCheckerError.invalidResponse
        }

        let candidates: [(version: AppSemanticVersion, release: GitHubRelease)] = releases.compactMap { release in
            guard !release.isDraft, let version = AppSemanticVersion(release.tagName) else { return nil }
            return (version, release)
        }

        let pickHighest: ([(version: AppSemanticVersion, release: GitHubRelease)]) -> (version: AppSemanticVersion, release: GitHubRelease)? = { items in
            items.max { lhs, rhs in
                if lhs.version != rhs.version {
                    return lhs.version < rhs.version
                }
                return (lhs.release.publishedAt ?? .distantPast) < (rhs.release.publishedAt ?? .distantPast)
            }
        }

        let highestStable = pickHighest(candidates.filter { !$0.release.isPrerelease })
        let highestPrerelease = pickHighest(candidates.filter { $0.release.isPrerelease })
        let highestOverall = pickHighest(candidates)

        let newerPrerelease: GitHubRelease? = {
            guard let pre = highestPrerelease, pre.version > current else { return nil }
            if let stable = highestStable, pre.version <= stable.version {
                return nil
            }
            return pre.release
        }()

        let hasNewerStable = highestStable.map { $0.version > current } ?? false
        if hasNewerStable || newerPrerelease != nil {
            let info = AppUpdateInfo(
                currentVersion: current.raw,
                latestStable: highestStable?.release,
                latestPrerelease: newerPrerelease
            )
            return .updateAvailable(info)
        }

        return .upToDate(currentVersion: current.raw, latestRelease: highestOverall?.release)
    }
}
