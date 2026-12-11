import Foundation
import UIKit
import UserNotifications

/// Sends throttled local notifications when accessory GPS lock is lost or blocked while backgrounded.
@MainActor
public final class BackgroundAlertManager {
    public static let shared = BackgroundAlertManager()

    private var lastAlertUptime: TimeInterval = 0
    private let cooldownSeconds: TimeInterval = 60.0

    private init() {}

    public func requestAuthorizationIfNeeded() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    public func notifyLockLost(reason: String, placeName: String, hint: String?) {
        guard UIApplication.shared.applicationState != .active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard lastAlertUptime == 0 || (now - lastAlertUptime) >= cooldownSeconds else { return }
        lastAlertUptime = now

        let content = UNMutableNotificationContent()
        content.title = L10n.tr("alert.lock_lost.title")
        let bodyBase = L10n.format("alert.lock_lost.body", placeName, reason)
        if let hint, !hint.isEmpty {
            content.body = "\(bodyBase)\n\(hint)"
        } else {
            content.body = bodyBase
        }
        content.sound = .default

        let req = UNNotificationRequest(
            identifier: "app.xavierlab.reloc.locklost.\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}
