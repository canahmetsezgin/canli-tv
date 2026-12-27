import Foundation

/// Listeler ve giriş bilgileri yalnızca telefonda, uygulamanın kendi alanında durur.
enum Disk {
    static let klasor: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CanliTV", isDirectory: true)
        ac(u)
        return u
    }()
    static let indirmeler: URL = altKlasor("Indirilenler")
    static let kayitlar: URL = altKlasor("Kayitlar")

    private static func altKlasor(_ ad: String) -> URL {
        let u = klasor.appendingPathComponent(ad, isDirectory: true)
        ac(u)
        return u
    }

    private static func ac(_ klasor: URL) {
        var u = klasor
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var ayar = URLResourceValues()
        ayar.isExcludedFromBackup = true
        try? u.setResourceValues(ayar)
    }

    static func yol(_ ad: String) -> URL { klasor.appendingPathComponent(ad + ".json") }

    static func oku<T: Decodable>(_ ad: String) -> T? {
        guard let v = try? Data(contentsOf: yol(ad)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: v)
    }

    static func yaz<T: Encodable>(_ d: T, _ ad: String) {
        guard let v = try? JSONEncoder().encode(d) else { return }
        try? v.write(to: yol(ad), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func sil(_ ad: String) { try? FileManager.default.removeItem(at: yol(ad)) }
}
