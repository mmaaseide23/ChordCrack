import Foundation

struct AccountExportIdentity {
    let id: UUID
    let email: String
    let username: String?
}
struct AccountExportPage {
    let data: Data
    let contentRange: String?
}
enum AccountExportError: LocalizedError {
    case incomplete
    var errorDescription: String? { "The account export could not be verified complete. Nothing was exported. Please try again." }
}

/// Account-scoped records, not an assertion that provider diagnostics or local
/// game progress are included. Pagination never silently accepts a server cap.
enum AccountDataExporter {
    struct Table {
        let name: String
        let filter: String
        let order: String
        let keys: [String]
        let owners: [String]
    }
    static func tables(userID: String) -> [Table] {
        [Table(name:"user_stats",filter:"id=eq.\(userID)",order:"id.asc",keys:["id"],owners:["id"]),
         Table(name:"game_sessions",filter:"user_id=eq.\(userID)",order:"id.asc",keys:["id"],owners:["user_id"]),
         Table(name:"user_achievements",filter:"user_id=eq.\(userID)",order:"achievement_id.asc",keys:["achievement_id"],owners:["user_id"]),
         Table(name:"user_privacy_settings",filter:"user_id=eq.\(userID)",order:"user_id.asc",keys:["user_id"],owners:["user_id"]),
         Table(name:"profile_avatars",filter:"user_id=eq.\(userID)",order:"user_id.asc",keys:["user_id"],owners:["user_id"]),
         Table(name:"friends",filter:"or=(user_id.eq.\(userID),friend_id.eq.\(userID))",order:"id.asc",keys:["id"],owners:["user_id","friend_id"])]
    }
    static func make(identity: AccountExportIdentity,
                     fetch: (String, Int, Int) async throws -> AccountExportPage) async throws -> String {
        let started = Date()
        let owner = identity.id.uuidString.lowercased()
        var records: [String: Any] = [:]
        var bytes = 0
        for table in tables(userID: owner) {
            var rows: [[String: Any]] = []
            var total: Int?
            var seen = Set<String>()
            while true {
                try Task.checkCancellation()
                let offset = rows.count
                let page = try await fetch("\(table.name)?select=*&\(table.filter)&order=\(table.order)", offset, 500)
                bytes += page.data.count
                guard bytes <= 32 * 1024 * 1024,
                      let parsed = try JSONSerialization.jsonObject(with: page.data) as? [[String: Any]],
                      let range = page.contentRange?.split(separator:"/",omittingEmptySubsequences:false), range.count == 2,
                      !range[1].isEmpty, range[1].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                      let reported = Int(range[1]), reported >= 0, reported <= 50_000,
                      total == nil || total == reported else { throw AccountExportError.incomplete }
                total = reported
                if reported == 0 {
                    guard offset == 0, parsed.isEmpty, range[0] == "*" else { throw AccountExportError.incomplete }
                    break
                }
                let limits = range[0].split(separator:"-",omittingEmptySubsequences:false)
                guard limits.count == 2, limits.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) }), Int(limits[0]) == offset,
                      Int(limits[1]) == offset + parsed.count - 1,
                      !parsed.isEmpty, parsed.count <= 500,
                      offset + parsed.count <= reported else { throw AccountExportError.incomplete }
                for row in parsed {
                    guard table.owners.contains(where: { (row[$0] as? String)?.lowercased() == owner }) else { throw AccountExportError.incomplete }
                    var key: [String] = []
                    for column in table.keys {
                        guard let value = row[column], !(value is NSNull) else { throw AccountExportError.incomplete }
                        key.append(String(describing:value))
                    }
                    guard seen.insert(key.joined(separator:"|")).inserted else { throw AccountExportError.incomplete }
                    rows.append(row)
                }
                if rows.count == reported { break }
            }
            records[table.name] = rows
        }
        try Task.checkCancellation()
        let export: [String:Any] = [
            "data_export_version":"2.0", "started_at":ISO8601DateFormatter().string(from:started),
            "completed_at":ISO8601DateFormatter().string(from:Date()),
            "account":["user_id":owner,"email":identity.email,"username":identity.username ?? ""],
            "account_records":records,
            "scope":"Account profile and accessible records from the six listed Supabase tables, retrieved during this export. Not a transactional database snapshot.",
            "excluded":["Device-local Daily Riff progress and preferences", "Previously sent Firebase analytics and diagnostics", "Provider backups, logs and internal authentication records", "Any records outside the listed tables"]
        ]
        let data = try JSONSerialization.data(withJSONObject:export,options:[.prettyPrinted,.sortedKeys])
        guard data.count <= 32 * 1024 * 1024, let text = String(data:data,encoding:.utf8) else { throw AccountExportError.incomplete }
        return text
    }
}

/// Isolated, non-caching export transport. Redirects are rejected and both
/// declared and actual streamed bytes are bounded before JSON allocation.
final class AccountExportRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
enum AccountExportTransport {
    static let maximumPageBytes = 4 * 1024 * 1024
    static func bounded(_ request: URLRequest) async throws -> AccountExportPage {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        let session = URLSession(configuration: configuration, delegate: AccountExportRedirectPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, [200,206].contains(http.statusCode),
              response.expectedContentLength <= Int64(maximumPageBytes) else { throw AccountExportError.incomplete }
        let data = try await collect(bytes, maximum: maximumPageBytes)
        return AccountExportPage(data: data, contentRange: http.value(forHTTPHeaderField: "Content-Range"))
    }
    static func collect<S: AsyncSequence>(_ bytes: S, maximum: Int) async throws -> Data where S.Element == UInt8 {
        var result = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard result.count < maximum else { throw AccountExportError.incomplete }
            result.append(byte)
        }
        return result
    }
    @MainActor static func accountBound(_ request: URLRequest, owner: UUID,
                                       current: () -> UUID?,
                                       transport: (URLRequest) async throws -> AccountExportPage = bounded) async throws -> AccountExportPage {
        try Task.checkCancellation()
        guard current() == owner else { throw AccountExportError.incomplete }
        let response = try await transport(request)
        try Task.checkCancellation()
        guard current() == owner else { throw AccountExportError.incomplete }
        return response
    }
}
