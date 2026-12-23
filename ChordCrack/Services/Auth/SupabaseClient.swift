import Foundation
import Supabase
import Combine
import AuthenticationServices

class SupabaseClient: ObservableObject {
    static let shared = SupabaseClient()
    
    private lazy var client = Supabase.SupabaseClient(supabaseURL: supabaseURL, supabaseKey: supabaseKey)
    private let supabaseURL: URL
    private let supabaseKey: String
    private let authMutationGate = AuthMutationGate()
    
    @Published var isAuthenticated = false
    @Published var user: User?
    
    init() {
        if DesignDemo.isEnabled {
            self.supabaseURL = URL(string: "https://design-preview.invalid")!
            self.supabaseKey = ""
            return
        }
        let config = ConfigManager.shared
        self.supabaseURL = URL(string: config.supabaseURL) ?? URL(string: "https://placeholder.supabase.co")!
        self.supabaseKey = config.supabaseAnonKey

        // Check for existing session
        Task {
            await checkSession()
        }
    }
    
    private func checkSession() async {
        guard authMutationGate.begin() else { return }
        defer { authMutationGate.end() }
        do {
            let session = try await client.auth.session
            
            debugLog("🔍 SupabaseClient.checkSession: Found existing session for user: \(session.user.id.uuidString)")
            
            // ALWAYS fetch the actual username from database for existing sessions
            let actualUsername = await fetchUsernameFromDatabase(userId: session.user.id.uuidString)
            
            debugLog("🔍 SupabaseClient.checkSession: Database username: \(actualUsername ?? "nil")")
            
            await MainActor.run {
                self.isAuthenticated = true
                
                // Use database username if available, otherwise keep as nil to force re-fetch
                if let actualUsername = actualUsername, !actualUsername.isEmpty {
                    self.user = User(
                        id: session.user.id.uuidString,
                        email: session.user.email ?? "",
                        userMetadata: UserMetadata(username: actualUsername)
                    )
                    debugLog("🔍 SupabaseClient.checkSession: Set user with username: \(actualUsername)")
                } else {
                    // Don't set a default username - let APIService handle it
                    debugLog("🔍 SupabaseClient.checkSession: No username found, will fetch later")
                }
            }
        } catch {
            await MainActor.run {
                self.isAuthenticated = false
                self.user = nil
            }
        }
    }
    
    // Helper function to fetch username from database
    func fetchUsernameFromDatabase(userId: String) async -> String? {
        do {
            struct UsernameResponse: Codable {
                let username: String
            }
            
            let response: [UsernameResponse] = try await performRequest(
                method: "GET",
                path: "user_stats?id=eq.\(userId)&select=username",
                responseType: [UsernameResponse].self
            )
            
            let username = response.first?.username
            debugLog("📊 fetchUsernameFromDatabase: Found username '\(username ?? "nil")' for user \(userId)")
            return username
        } catch {
            debugLog("❌ fetchUsernameFromDatabase: Failed to fetch username: \(error)")
            return nil
        }
    }
    
    @MainActor
    private func updateUser(from authUser: Supabase.User, overrideUsername: String? = nil) {
        debugLog("🔄 updateUser called with override: \(overrideUsername ?? "nil")")
        
        // ALWAYS use the override username if provided
        let username: String
        if let overrideUsername = overrideUsername, !overrideUsername.isEmpty {
            username = overrideUsername
            debugLog("🔄 updateUser: Using override username: \(username)")
        } else {
            // Generate a temporary placeholder - this should be replaced by APIService
            username = "TempUser\(Int.random(in: 1000...9999))"
            debugLog("⚠️ updateUser: No override provided, using temp: \(username)")
        }
        
        self.user = User(
            id: authUser.id.uuidString,
            email: authUser.email ?? "",
            userMetadata: UserMetadata(username: username)
        )
    }
    
    // MARK: - Authentication Methods
    
    func signUp(email: String, password: String, username: String) async throws -> User {
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        let metadata: [String: AnyJSON] = ["username": .string(username)]
        
        do {
            let response = try await client.auth.signUp(
                email: email,
                password: password,
                data: metadata
            )
            
            // Create user model with the provided username
            let user = User(
                id: response.user.id.uuidString,
                email: email,
                userMetadata: UserMetadata(username: username)
            )
            
            await MainActor.run {
                self.user = user
                self.isAuthenticated = true
            }
            
            return user
            
        } catch {
            debugLog("Supabase signup error: \(error)")
            
            if let supabaseError = error as? AuthError {
                switch supabaseError {
                case .weakPassword:
                    throw APIError.invalidCredentials
                default:
                    throw APIError.networkError
                }
            } else {
                throw APIError.networkError
            }
        }
    }
    
    func signIn(email: String, password: String) async throws -> User {
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        do {
            let response = try await client.auth.signIn(
                email: email,
                password: password
            )
            
            // ALWAYS fetch the actual username from database for email/password sign in
            let actualUsername = await fetchUsernameFromDatabase(userId: response.user.id.uuidString)
            
            await MainActor.run {
                if let actualUsername = actualUsername {
                    self.user = User(
                        id: response.user.id.uuidString,
                        email: response.user.email ?? "",
                        userMetadata: UserMetadata(username: actualUsername)
                    )
                } else {
                    // This shouldn't happen for existing users
                    self.user = User(
                        id: response.user.id.uuidString,
                        email: response.user.email ?? "",
                        userMetadata: UserMetadata(username: "User")
                    )
                }
                self.isAuthenticated = true
            }
            
            guard let user = self.user else {
                throw APIError.invalidResponse
            }
            
            return user
            
        } catch {
            debugLog("Supabase signin error: \(error)")
            
            if let supabaseError = error as? AuthError {
                debugLog("Supabase auth error: \(supabaseError)")
                throw APIError.invalidCredentials
            } else {
                throw APIError.networkError
            }
        }
    }
    
    @MainActor
    func signInWithApple() async throws -> User {
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        debugLog("🍎 SupabaseClient.signInWithApple: Starting...")
        
        return try await withCheckedThrowingContinuation { continuation in
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            // The app uses a chosen username, not Apple full-name data.
            request.requestedScopes = [.email]
            
            let authorizationController = ASAuthorizationController(authorizationRequests: [request])
            let delegate = SupabaseAppleSignInDelegate(client: client) { result in
                continuation.resume(with: result)
            }
            
            // Store delegate to prevent deallocation
            SupabaseAppleSignInDelegateStore.shared.currentDelegate = delegate
            
            authorizationController.delegate = delegate
            authorizationController.presentationContextProvider = delegate
            authorizationController.performRequests()
        }
    }
    
    func signOut() async throws {
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        try await client.auth.signOut()
        
        await MainActor.run {
            self.isAuthenticated = false
            self.user = nil
        }
    }
    
    /// No client-side row deletion: only a fully verified server receipt is success.
    @MainActor
    func deleteCurrentAccount(expectedUserID: String) async throws {
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        let session = try await client.auth.session
        guard session.user.id.uuidString.caseInsensitiveCompare(expectedUserID) == .orderedSame,
              user?.id.caseInsensitiveCompare(expectedUserID) == .orderedSame else {
            throw AccountDeletionError.accountChanged
        }
        let isApple = session.user.identities?.contains { $0.provider == "apple" } == true
        var body: [String: String] = ["confirmation": "DELETE"]
        if isApple {
            let authorization = AppleDeletionAuthorization()
            body["apple_authorization_code"] = try await authorization.authorize()
        }
        try Task.checkCancellation()
        let current = try await client.auth.session
        guard current.user.id == session.user.id,
              user?.id.caseInsensitiveCompare(expectedUserID) == .orderedSame else {
            throw AccountDeletionError.accountChanged
        }
        var request = URLRequest(url: supabaseURL.appendingPathComponent("functions/v1/delete-account"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(current.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(supabaseKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        try Task.checkCancellation()
        do { (data, response) = try await AccountDeletionTransport.send(request) }
        catch { throw AccountDeletionError.unconfirmed }
        guard let http = response as? HTTPURLResponse else { throw AccountDeletionError.unconfirmed }
        guard http.statusCode == 200 else {
            let code = (try? JSONDecoder().decode(AccountDeletionServerError.self, from: data))?.error
            throw AccountDeletionError.server(code ?? "deletion_unavailable")
        }
        guard let receipt = try? JSONDecoder().decode(AccountDeletionReceipt.self, from: data),
              receipt.confirms(userID: expectedUserID, requiresAppleRevocation: isApple) else {
            throw AccountDeletionError.unconfirmed
        }
        // Never clear a different account that signed in while the request ran.
        guard user?.id.caseInsensitiveCompare(expectedUserID) == .orderedSame else {
            throw AccountDeletionError.accountChanged
        }
        FirebaseAnalyticsManager.shared.setAnalyticsEnabled(false)
        FirebaseAnalyticsManager.shared.resetAnalyticsData()
        // Supabase removes the local session before its logout request. A deleted
        // remote identity can legitimately make that logout return 401/404.
        try? await client.auth.signOut(scope: .local)
        self.isAuthenticated = false
        self.user = nil
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        // Keep collection off after clearing preferences instead of restoring its default.
        UserDefaults.standard.set(false, forKey: "firebase_analytics_enabled")
    }

    /// Freeze account mutations and bearer across all pages. A refreshed/expired
    /// token cannot silently turn this export into another user's response.
    @MainActor
    func exportAccountRecords() async throws -> String {
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        guard authMutationGate.begin() else { throw AccountDeletionError.inProgress }
        defer { authMutationGate.end() }
        let session = try await client.auth.session
        guard let snapshot = user, UUID(uuidString: snapshot.id) == session.user.id else {
            throw AccountDeletionError.accountChanged
        }
        let identity = AccountExportIdentity(id: session.user.id, email: snapshot.email, username: snapshot.userMetadata.username)
        let text = try await AccountDataExporter.make(identity: identity) { path, offset, limit in
            try Task.checkCancellation()
            guard UUID(uuidString: self.user?.id ?? "") == identity.id else { throw AccountDeletionError.accountChanged }
            guard let url = URL(string: self.supabaseURL.appendingPathComponent("rest/v1").absoluteString + "/" + path) else { throw AccountExportError.incomplete }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(self.supabaseKey, forHTTPHeaderField: "apikey")
            request.setValue("count=exact", forHTTPHeaderField: "Prefer")
            request.setValue("items", forHTTPHeaderField: "Range-Unit")
            request.setValue("\(offset)-\(offset + limit - 1)", forHTTPHeaderField: "Range")
            return try await AccountExportTransport.accountBound(request, owner: identity.id,
                current: { UUID(uuidString: self.user?.id ?? "") })
        }
        let finalSession = try await client.auth.session
        guard finalSession.user.id == identity.id, UUID(uuidString: user?.id ?? "") == identity.id else {
            throw AccountDeletionError.accountChanged
        }
        return text
    }

    // MARK: - Database Methods (unchanged)
    
    func performRequest<T: Decodable>(
        method: String = "GET",
        path: String,
        body: [String: Any]? = nil,
        responseType: T.Type,
        headers: [String: String] = [:]
    ) async throws -> T {
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        do {
            let session = try await client.auth.session
            
            let baseURL = supabaseURL.appendingPathComponent("rest/v1")
            let components = path.split(separator: "?", maxSplits: 1)
            let tableName = String(components[0])
            let queryString = components.count > 1 ? "?" + String(components[1]) : ""
            let fullURL = baseURL.appendingPathComponent(tableName).absoluteString + queryString
            
            guard let url = URL(string: fullURL) else {
                throw APIError.invalidResponse
            }
            
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(supabaseKey, forHTTPHeaderField: "apikey")
            
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            
            if method == "POST" {
                request.setValue("return=representation", forHTTPHeaderField: "Prefer")
            }
            
            if let body = body {
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse,
               httpResponse.statusCode >= 400 {
                debugLog("HTTP Error \(httpResponse.statusCode) for \(fullURL)")
                debugLog("Response: \(String(data: data, encoding: .utf8) ?? "")")
                throw APIError.networkError
            }
            
            return try JSONDecoder().decode(T.self, from: data)
            
        } catch {
            if error is AuthError {
                throw APIError.notAuthenticated
            }
            throw error
        }
    }
    
    func performVoidRequest(
        method: String = "POST",
        path: String,
        body: [String: Any],
        headers: [String: String] = [:]
    ) async throws {
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        do {
            let session = try await client.auth.session
            
            let baseURL = supabaseURL.appendingPathComponent("rest/v1")
            let components = path.split(separator: "?", maxSplits: 1)
            let tableName = String(components[0])
            let queryString = components.count > 1 ? "?" + String(components[1]) : ""
            let fullURL = baseURL.appendingPathComponent(tableName).absoluteString + queryString
            
            guard let url = URL(string: fullURL) else {
                throw APIError.invalidResponse
            }
            
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(supabaseKey, forHTTPHeaderField: "apikey")
            
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            
            if method == "POST" {
                request.setValue("return=representation", forHTTPHeaderField: "Prefer")
            }
            
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse,
               httpResponse.statusCode >= 400 {
                debugLog("HTTP Error \(httpResponse.statusCode) for \(fullURL)")
                debugLog("Response: \(String(data: data, encoding: .utf8) ?? "")")
                throw APIError.networkError
            }
            
        } catch {
            if error is AuthError {
                throw APIError.notAuthenticated
            }
            throw error
        }
    }
}

// MARK: - Delegate Storage for Apple Sign-In

private class SupabaseAppleSignInDelegateStore {
    static let shared = SupabaseAppleSignInDelegateStore()
    var currentDelegate: SupabaseAppleSignInDelegate?
    
    private init() {}
    
    func clearDelegate() {
        currentDelegate = nil
    }
}

private class SupabaseAppleSignInDelegate: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private let client: Supabase.SupabaseClient
    private let completion: (Result<User, Error>) -> Void
    
    init(client: Supabase.SupabaseClient, completion: @escaping (Result<User, Error>) -> Void) {
        self.client = client
        self.completion = completion
        super.init()
        debugLog("🍎 SupabaseAppleSignInDelegate initialized")
    }
    
    deinit {
        debugLog("🍎 SupabaseAppleSignInDelegate deinitialized")
    }
    
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        if let windowScene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            if let keyWindow = windowScene.windows.first(where: { $0.isKeyWindow }) {
                return keyWindow
            }
            if let firstWindow = windowScene.windows.first {
                return firstWindow
            }
        }
        
        return UIWindow()
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        debugLog("🍎 Apple authorization completed, processing with Supabase...")
        
        defer {
            SupabaseAppleSignInDelegateStore.shared.clearDelegate()
        }
        
        guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            debugLog("❌ Invalid Apple credential")
            completion(.failure(APIError.invalidResponse))
            return
        }
        
        Task {
            do {
                guard let identityTokenData = appleIDCredential.identityToken,
                      let identityToken = String(data: identityTokenData, encoding: .utf8) else {
                    debugLog("❌ No identity token")
                    throw APIError.invalidResponse
                }
                
                debugLog("🍎 Identity token retrieved")
                
                // Use Supabase's Apple Sign-In with the identity token
                let session = try await client.auth.signInWithIdToken(
                    credentials: .init(
                        provider: .apple,
                        idToken: identityToken
                    )
                )
                
                debugLog("🍎 Supabase authentication successful for user: \(session.user.id.uuidString)")
                
                // Try to fetch the actual username from database
                let actualUsername = await SupabaseClient.shared.fetchUsernameFromDatabase(
                    userId: session.user.id.uuidString
                )
                
                debugLog("🍎 Database lookup result: \(actualUsername ?? "nil")")
                
                // DON'T SET ANY USERNAME HERE - let APIService handle it
                // Create a minimal user object that will be updated by APIService
                let user = User(
                    id: session.user.id.uuidString,
                    email: session.user.email ?? appleIDCredential.email ?? "\(session.user.id.uuidString)@privaterelay.appleid.com",
                    userMetadata: UserMetadata(username: actualUsername ?? "PendingUsername")
                )
                
                debugLog("🍎 Created user object with username: \(user.userMetadata.username)")
                
                // Update SupabaseClient state
                await MainActor.run {
                    SupabaseClient.shared.user = user
                    SupabaseClient.shared.isAuthenticated = true
                    debugLog("🍎 SupabaseClient state updated")
                }
                
                completion(.success(user))
                
            } catch {
                debugLog("❌ Supabase Apple authentication failed: \(error)")
                completion(.failure(APIError.networkError))
            }
        }
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        debugLog("❌ Apple authorization failed: \(error)")
        
        defer {
            SupabaseAppleSignInDelegateStore.shared.clearDelegate()
        }
        
        if let authError = error as? ASAuthorizationError {
            switch authError.code {
            case .canceled:
                completion(.failure(APIError.invalidCredentials))
            case .failed:
                completion(.failure(APIError.networkError))
            case .invalidResponse:
                completion(.failure(APIError.invalidResponse))
            case .notHandled:
                completion(.failure(APIError.networkError))
            case .unknown:
                completion(.failure(APIError.invalidResponse))
            case .notInteractive:
                completion(.failure(APIError.networkError))
            @unknown default:
                completion(.failure(APIError.networkError))
            }
        } else {
            completion(.failure(error))
        }
    }
}
