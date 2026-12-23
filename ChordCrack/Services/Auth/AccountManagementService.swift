import Foundation

@MainActor
class AccountManagementService: ObservableObject {
    static let shared = AccountManagementService()
    
    private let supabase = SupabaseClient.shared
    
    @Published var isLoading = false
    @Published var showDeletionConfirmation = false
    @Published var errorMessage = ""
    
    private init() {}
    
    /// Export explicitly scoped account records; never claim provider-wide erasure or portability.
    func exportUserData() async throws -> String {
        guard !isLoading else { throw AccountDeletionError.inProgress }
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do { return try await supabase.exportAccountRecords() }
        catch {
            errorMessage = "The account export was not completed. Please try again."
            throw error
        }
    }

    /// Update user's privacy preferences
    func updatePrivacySettings(_ settings: PrivacySettings) async throws {
        guard !DesignDemo.isEnabled else { throw APIError.notAuthenticated }
        guard let userId = supabase.user?.id else {
            throw APIError.notAuthenticated
        }
        
        isLoading = true
        errorMessage = ""
        
        defer { isLoading = false }
        
        do {
            let privacyData: [String: Any] = [
                "user_id": userId,
                "share_stats": settings.shareStats,
                "show_on_leaderboard": settings.showOnLeaderboard,
                "allow_friend_requests": settings.allowFriendRequests,
                "data_processing_consent": settings.dataProcessingConsent,
                "marketing_emails": settings.marketingEmails,
                "updated_at": ISO8601DateFormatter().string(from: Date())
            ]
            
            // First check if record exists
            let existing = try await supabase.performRequest(
                method: "GET",
                path: "user_privacy_settings?user_id=eq.\(userId)",
                responseType: [PrivacySettingsDBResponse].self
            )
            
            if existing.isEmpty {
                // Create new record
                try await supabase.performVoidRequest(
                    method: "POST",
                    path: "user_privacy_settings",
                    body: privacyData
                )
                debugLog("[AccountManager] Created new privacy settings record")
            } else {
                // Update existing record - only update fields, not user_id
                let updateData: [String: Any] = [
                    "share_stats": settings.shareStats,
                    "show_on_leaderboard": settings.showOnLeaderboard,
                    "allow_friend_requests": settings.allowFriendRequests,
                    "data_processing_consent": settings.dataProcessingConsent,
                    "marketing_emails": settings.marketingEmails,
                    "updated_at": ISO8601DateFormatter().string(from: Date())
                ]
                
                try await supabase.performVoidRequest(
                    method: "PATCH",
                    path: "user_privacy_settings?user_id=eq.\(userId)",
                    body: updateData
                )
                debugLog("[AccountManager] Updated existing privacy settings record")
            }
            
            // Also store locally for offline access
            let encoder = JSONEncoder()
            let data = try encoder.encode(settings)
            UserDefaults.standard.set(data, forKey: "privacy_settings_\(userId)")
            
            debugLog("[AccountManager] Privacy settings saved successfully - showOnLeaderboard: \(settings.showOnLeaderboard)")
            
        } catch {
            errorMessage = "Failed to update privacy settings: \(error.localizedDescription)"
            debugLog("[AccountManager] Error updating privacy settings: \(error)")
            throw error
        }
    }
    
    /// Load user's privacy preferences
    func loadPrivacySettings() async -> PrivacySettings {
        guard !DesignDemo.isEnabled else { return .default }
        guard let userId = supabase.user?.id else {
            // Return local settings if not authenticated
            return loadLocalPrivacySettings()
        }
        
        isLoading = true
        errorMessage = ""
        
        defer { isLoading = false }
        
        do {
            let response = try await supabase.performRequest(
                method: "GET",
                path: "user_privacy_settings?user_id=eq.\(userId)",
                responseType: [PrivacySettingsDBResponse].self
            )
            
            if let privacyResponse = response.first {
                let settings = PrivacySettings(
                    shareStats: privacyResponse.shareStats,
                    showOnLeaderboard: privacyResponse.showOnLeaderboard,
                    allowFriendRequests: privacyResponse.allowFriendRequests,
                    dataProcessingConsent: privacyResponse.dataProcessingConsent,
                    marketingEmails: privacyResponse.marketingEmails
                )
                
                // Cache locally
                if let data = try? JSONEncoder().encode(settings) {
                    UserDefaults.standard.set(data, forKey: "privacy_settings_\(userId)")
                }
                
                debugLog("[AccountManager] Privacy settings loaded - showOnLeaderboard: \(settings.showOnLeaderboard)")
                
                return settings
            } else {
                // No remote settings found, create defaults
                debugLog("[AccountManager] No privacy settings found, creating defaults")
                let defaultSettings = PrivacySettings.default
                
                // Try to create the settings in the database
                do {
                    try await updatePrivacySettings(defaultSettings)
                } catch {
                    debugLog("[AccountManager] Failed to create default settings: \(error)")
                }
                
                return defaultSettings
            }
            
        } catch {
            errorMessage = "Failed to load privacy settings: \(error.localizedDescription)"
            debugLog("[AccountManager] Error loading privacy settings: \(error)")
            // Return local settings as fallback
            return loadLocalPrivacySettings()
        }
    }
    
    private func loadLocalPrivacySettings() -> PrivacySettings {
        guard !DesignDemo.isEnabled else { return .default }
        guard let userId = supabase.user?.id,
              let data = UserDefaults.standard.data(forKey: "privacy_settings_\(userId)"),
              let settings = try? JSONDecoder().decode(PrivacySettings.self, from: data) else {
            return PrivacySettings.default
        }
        return settings
    }
    
    /// The server must confirm both identity and data removal before local cleanup.
    func deleteAccount() async throws {
        guard !DesignDemo.isEnabled, let userId = supabase.user?.id else {
            throw APIError.notAuthenticated
        }
        guard !isLoading else { throw AccountDeletionError.inProgress }
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do {
            try await supabase.deleteCurrentAccount(expectedUserID: userId)
            showDeletionConfirmation = true
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

}

// MARK: - Supporting Models

struct PrivacySettingsDBResponse: Codable {
    let userId: String
    let shareStats: Bool
    let showOnLeaderboard: Bool
    let allowFriendRequests: Bool
    let dataProcessingConsent: Bool
    let marketingEmails: Bool
    let updatedAt: String
    
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case shareStats = "share_stats"
        case showOnLeaderboard = "show_on_leaderboard"
        case allowFriendRequests = "allow_friend_requests"
        case dataProcessingConsent = "data_processing_consent"
        case marketingEmails = "marketing_emails"
        case updatedAt = "updated_at"
    }
}

// MARK: - Extensions for Export

extension UserStatsDBResponse {
    func toExportDictionary() -> [String: Any] {
        return [
            "total_games": totalGames,
            "best_score": bestScore,
            "best_streak": bestStreak,
            "average_score": averageScore,
            "total_correct": totalCorrect,
            "total_questions": totalQuestions
        ]
    }
}

extension GameSessionDBResponse {
    func toExportDictionary() -> [String: Any] {
        return [
            "score": score,
            "streak": streak,
            "correct_answers": correctAnswers,
            "total_questions": totalQuestions,
            "game_type": gameType,
            "created_at": createdAt
        ]
    }
}

extension UserAchievementDBResponse {
    func toExportDictionary() -> [String: Any] {
        return [
            "achievement_id": achievementId,
            "unlocked_at": unlockedAt
        ]
    }
}
