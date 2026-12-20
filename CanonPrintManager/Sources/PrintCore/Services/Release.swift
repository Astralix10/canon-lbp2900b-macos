import Foundation

public struct Release: Decodable, Equatable {
    public static let url = URL(string: "https://github.com/Astralix10/canon-lbp2900b-macos/releases/latest")!
    public let tag_name: String
    public let draft: Bool
    public let prerelease: Bool

    public static func version(_ text: String) -> [Int]? {
        let clean = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var result = [Int]()
        for part in parts {
            guard !part.isEmpty, part.count <= 6, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                let n = Int(part)
            else { return nil }
            result.append(n)
        }
        if result.count == 2 { result.append(0) }
        return result
    }
    public func newer(than current: String) -> Bool {
        guard !draft, !prerelease, let new = Self.version(tag_name), let old = Self.version(current) else {
            return false
        }
        return old.lexicographicallyPrecedes(new)
    }
    public static func fetch() async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/Astralix10/canon-lbp2900b-macos/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CanonPrintManager", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let r = response as? HTTPURLResponse, r.statusCode == 200, r.url?.host == "api.github.com",
            data.count < 1_000_000, let result = try? JSONDecoder().decode(Release.self, from: data),
            version(result.tag_name) != nil, !result.draft, !result.prerelease
        else {
            throw PMError.message("GitHub не вернул данные стабильного выпуска.")
        }
        return result
    }
}
