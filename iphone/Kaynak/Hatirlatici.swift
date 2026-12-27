import SwiftUI
import UserNotifications

/// Program ve abonelik bildirimleri.
@MainActor
final class Hatirlatici: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var kurulu = Set<String>()
    @Published var izinYok = false
    /// Bildirime dokununca açılacak kanal.
    @Published var acilacak: Kanal?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        Task { await tazele() }
    }

    static func kimlik(_ k: Kanal, _ p: Program) -> String { "program|\(k.id)|\(Int(p.bas.timeIntervalSince1970))" }

    private func tazele() async {
        kurulu = Set(await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier))
    }

    private func izinAl() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func degistir(_ k: Kanal, _ p: Program) async {
        let id = Self.kimlik(k, p)
        let m = UNUserNotificationCenter.current()
        if kurulu.contains(id) {
            m.removePendingNotificationRequests(withIdentifiers: [id])
        } else {
            guard await izinAl() else { izinYok = true; return }
            let i = UNMutableNotificationContent()
            i.title = p.ad
            i.body = "\(k.gorunenAd) · \(p.bas.formatted(date: .omitted, time: .shortened)) başlıyor"
            i.sound = .default
            if let v = try? JSONEncoder().encode(k) { i.userInfo = ["kanal": v] }
            // Program başlamadan 5 dakika önce, daha az kaldıysa hemen.
            let kalan = max(p.bas.timeIntervalSinceNow - 300, 1)
            try? await m.add(UNNotificationRequest(identifier: id, content: i,
                                                   trigger: UNTimeIntervalNotificationTrigger(timeInterval: kalan, repeats: false)))
        }
        await tazele()
    }

    /// İzin zaten verilmişse abonelik bitmeden 3 gün önce haber verir; bunun için ayrıca izin istemez.
    func abonelik(_ kaynaklar: [Kaynak]) async {
        let m = UNUserNotificationCenter.current()
        guard await m.notificationSettings().authorizationStatus == .authorized else { return }
        for k in kaynaklar {
            guard let kalan = k.bitis?.addingTimeInterval(-3 * 86400).timeIntervalSinceNow, kalan > 0 else { continue }
            let i = UNMutableNotificationContent()
            i.title = "\(k.ad) aboneliği bitiyor"
            i.body = "3 gün sonra sona eriyor."
            try? await m.add(UNNotificationRequest(identifier: "abonelik|" + k.id, content: i,
                                                   trigger: UNTimeIntervalNotificationTrigger(timeInterval: kalan, repeats: false)))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let v = response.notification.request.content.userInfo["kanal"] as? Data,
              let k = try? JSONDecoder().decode(Kanal.self, from: v) else { return }
        await MainActor.run { acilacak = k }
    }
}
