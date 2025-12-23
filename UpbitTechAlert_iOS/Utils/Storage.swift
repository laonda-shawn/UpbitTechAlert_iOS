//
//  Storage.swift
//  UpbitTechAlert
//
//  UserDefaults 기반 데이터 저장
//

import Foundation
import Security

class Storage {
    static let shared = Storage()
    private init() {}

    private let userDefaults = UserDefaults.standard
    private let alertConfigsKey = "alertConfigs"
    private let telegramEnabledKey = "telegramEnabled"
    private let telegramChatIdKey = "telegramChatId"
    private let autoTradingTasksKey = "autoTradingTasks"

    // Keychain 서비스 식별자
    private let keychainService = "com.upbittechalert.api"
    private let accessKeyAccount = "upbit_access_key"
    private let secretKeyAccount = "upbit_secret_key"

    /// 알림 설정 저장
    func saveAlertConfigs(_ configs: [AlertConfig]) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(configs)
            userDefaults.set(data, forKey: alertConfigsKey)
            print("💾 알림 설정 저장 완료: \(configs.count)개")
        } catch {
            print("❌ 알림 설정 저장 실패: \(error.localizedDescription)")
        }
    }

    /// 알림 설정 불러오기
    func loadAlertConfigs() -> [AlertConfig] {
        guard let data = userDefaults.data(forKey: alertConfigsKey) else {
            print("ℹ️ 저장된 알림 설정 없음")
            return []
        }

        do {
            let decoder = JSONDecoder()
            let configs = try decoder.decode([AlertConfig].self, from: data)
            print("📂 알림 설정 불러오기 완료: \(configs.count)개")
            return configs
        } catch {
            print("❌ 알림 설정 불러오기 실패: \(error.localizedDescription)")
            return []
        }
    }

    /// 알림 설정 삭제
    func deleteAlertConfigs() {
        userDefaults.removeObject(forKey: alertConfigsKey)
        print("🗑️ 알림 설정 삭제 완료")
    }

    // MARK: - 텔레그램 설정

    /// 텔레그램 활성화 상태 저장
    func setTelegramEnabled(_ enabled: Bool) {
        userDefaults.set(enabled, forKey: telegramEnabledKey)
    }

    /// 텔레그램 활성화 상태 불러오기
    func isTelegramEnabled() -> Bool {
        return userDefaults.bool(forKey: telegramEnabledKey)
    }

    /// 텔레그램 채팅 ID 저장
    func setTelegramChatId(_ chatId: String) {
        userDefaults.set(chatId, forKey: telegramChatIdKey)
    }

    /// 텔레그램 채팅 ID 불러오기
    func getTelegramChatId() -> String? {
        return userDefaults.string(forKey: telegramChatIdKey)
    }

    // MARK: - Upbit API Key (Keychain)

    /// Keychain에 값 저장
    private func saveToKeychain(account: String, value: String) -> Bool {
        let data = Data(value.utf8)

        // 기존 항목 삭제
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        // 새 항목 추가
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }

    /// Keychain에서 값 로드
    private func loadFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }

        return value
    }

    /// Keychain에서 값 삭제
    private func deleteFromKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Upbit Access Key 저장
    func setUpbitAccessKey(_ key: String) -> Bool {
        return saveToKeychain(account: accessKeyAccount, value: key)
    }

    /// Upbit Access Key 불러오기
    func getUpbitAccessKey() -> String? {
        return loadFromKeychain(account: accessKeyAccount)
    }

    /// Upbit Secret Key 저장
    func setUpbitSecretKey(_ key: String) -> Bool {
        return saveToKeychain(account: secretKeyAccount, value: key)
    }

    /// Upbit Secret Key 불러오기
    func getUpbitSecretKey() -> String? {
        return loadFromKeychain(account: secretKeyAccount)
    }

    /// Upbit API Key 삭제
    func deleteUpbitApiKeys() {
        deleteFromKeychain(account: accessKeyAccount)
        deleteFromKeychain(account: secretKeyAccount)
    }

    /// Upbit API Key 설정 여부 확인
    func hasUpbitApiKeys() -> Bool {
        return getUpbitAccessKey() != nil && getUpbitSecretKey() != nil
    }

    // MARK: - 자동매매 태스크 저장

    /// 자동매매 태스크 저장
    func saveAutoTradingTasks(_ tasks: [AutoTradingTask]) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(tasks)
            userDefaults.set(data, forKey: autoTradingTasksKey)
            print("💾 자동매매 태스크 저장 완료: \(tasks.count)개")
        } catch {
            print("❌ 자동매매 태스크 저장 실패: \(error.localizedDescription)")
        }
    }

    /// 자동매매 태스크 불러오기
    func loadAutoTradingTasks() -> [AutoTradingTask] {
        guard let data = userDefaults.data(forKey: autoTradingTasksKey) else {
            print("ℹ️ 저장된 자동매매 태스크 없음")
            return []
        }

        do {
            let decoder = JSONDecoder()
            let tasks = try decoder.decode([AutoTradingTask].self, from: data)
            print("📂 자동매매 태스크 불러오기 완료: \(tasks.count)개")
            return tasks
        } catch {
            print("❌ 자동매매 태스크 불러오기 실패: \(error.localizedDescription)")
            return []
        }
    }
}
