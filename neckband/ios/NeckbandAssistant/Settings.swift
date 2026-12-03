import Foundation
import Security

/// Where the assistant's eyes and ears come from.
enum InputSource: String, CaseIterable, Identifiable {
    case phone      // iPhone mic + iPhone camera (test before the hardware arrives)
    case neckband   // the BLE wearable

    var id: String { rawValue }
    var label: String { self == .phone ? "iPhone" : "Neckband" }
}

final class AppSettings: ObservableObject {
    @Published var apiKey: String {
        didSet { Keychain.save(apiKey, account: "anthropic-api-key") }
    }
    @Published var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "model") }
    }
    /// low = fastest replies (best for voice), medium/high = more careful answers.
    @Published var effort: String {
        didSet { UserDefaults.standard.set(effort, forKey: "effort") }
    }
    @Published var source: InputSource {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "source") }
    }
    /// Photo size requested from the neckband (see docs/BLE_PROTOCOL.md).
    @Published var neckbandPhotoSize: Int {
        didSet { UserDefaults.standard.set(neckbandPhotoSize, forKey: "photoSize") }
    }

    static let defaultModel = "claude-opus-5-5"
    static let efforts = ["low", "medium", "high"]

    init() {
        let d = UserDefaults.standard
        apiKey = Keychain.load(account: "anthropic-api-key") ?? ""
        model = d.string(forKey: "model") ?? AppSettings.defaultModel
        effort = d.string(forKey: "effort") ?? "low"
        source = InputSource(rawValue: d.string(forKey: "source") ?? "") ?? .phone
        neckbandPhotoSize = d.object(forKey: "photoSize") as? Int ?? 2
    }
}

/// Minimal Keychain wrapper so the API key isn't stored in plain UserDefaults.
enum Keychain {
    private static let service = "NeckbandAssistant"

    static func save(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
