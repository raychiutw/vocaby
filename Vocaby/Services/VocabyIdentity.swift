import Foundation

/// App 的身分(App Group、URL scheme、環境標記)。
///
/// 值只定義在 `Config/*.xcconfig`(正式與 Beta 各一份),經 Info.plist 帶進來;
/// 程式碼不寫死,所以 Vocaby 與 Vocaby Beta 是同一份原始碼、各自的身分。
/// App 與 Widget 都編這個檔,兩邊的 Info.plist 都有同一組鍵,Widget 才讀得到 App 寫的快照。
enum VocabyIdentity {
    static let appGroupKey = "VocabyAppGroup"
    static let urlSchemeKey = "VocabyURLScheme"
    static let environmentKey = "VocabyAppEnvironment"

    static func appGroup(in bundle: Bundle = .main) -> String? {
        value(for: appGroupKey, in: bundle)
    }

    static func urlScheme(in bundle: Bundle = .main) -> String? {
        value(for: urlSchemeKey, in: bundle)
    }

    /// `production` 或 `beta`。
    static func environment(in bundle: Bundle = .main) -> String? {
        value(for: environmentKey, in: bundle)
    }

    /// 組出這個 App 的內部連結(例:`today` 會是「<scheme>://today」,正式與 Beta 的 scheme 不同)。
    /// Info.plist 沒有 scheme 是專案設定錯誤,啟動就該發現,不退回任何預設值。
    static func url(_ path: String, in bundle: Bundle = .main) -> URL {
        guard let scheme = urlScheme(in: bundle), let url = URL(string: "\(scheme)://\(path)") else {
            preconditionFailure("Info.plist 缺少 \(urlSchemeKey)(或路徑不合法:\(path))")
        }
        return url
    }

    private static func value(for key: String, in bundle: Bundle) -> String? {
        guard let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty, !value.hasPrefix("$(") else {
            return nil
        }
        return value
    }
}
