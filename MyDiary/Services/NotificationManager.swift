import Foundation
import UserNotifications
import UIKit

final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    @Published var pendingOpenGradeId: String? = nil
    @Published var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private override init() {
        super.init()
    }

    func configure() {
        UNUserNotificationCenter.current().delegate = self
        refreshAuthorizationStatus()
    }

    func refreshAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.authorizationStatus = settings.authorizationStatus
            }
        }
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            await MainActor.run {
                self.refreshAuthorizationStatus()
            }
            return granted
        } catch {
            return false
        }
    }

    /// Fires a rich native iOS banner for a newly discovered grade.
    func sendNewGradeNotification(
        record: GradeNotificationRecord,
        delaySeconds: TimeInterval = 0.5
    ) {
        let grade = record.grade
        let content = UNMutableNotificationContent()
        content.title = "Новая оценка: \(grade.value) (\(grade.weightLabel)) — \(grade.subject)"

        var details: [String] = [grade.assignmentType]
        if let prev = record.previousAverage, prev > 0 {
            details.append("Средний: \(GradeCalculator.formatAverage(prev)) → \(GradeCalculator.formatAverage(record.newAverage))")
        } else {
            details.append("Средний: \(GradeCalculator.formatAverage(record.newAverage))")
        }
        if !grade.comment.isEmpty {
            details.append(grade.comment)
        }
        content.body = details.joined(separator: " • ")
        content.sound = .default
        content.userInfo = ["gradeId": grade.id]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(0.5, delaySeconds), repeats: false)
        let req = UNNotificationRequest(
            identifier: "new-grade-\(grade.id)-\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(req)
    }

    func updateAppBadge(unreadCount: Int) {
        DispatchQueue.main.async {
            UIApplication.shared.applicationIconBadgeNumber = max(0, unreadCount)
        }
    }

    /// Schedules local weekday reminders 5 minutes before each lesson if enabled.
    func rescheduleBellReminders(bells: [BellSlot], enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let bellIds = requests.map(\.identifier).filter { $0.hasPrefix("bell-slot-") }
            center.removePendingNotificationRequests(withIdentifiers: bellIds)

            guard enabled else { return }

            for slot in bells {
                guard let startMin = slot.startMinutes else { continue }
                let remindMin = max(0, startMin - 5)
                let hour = remindMin / 60
                let minute = remindMin % 60

                // Mon..Sat (weekday 2..7 in Gregorian calendar)
                for weekday in 2...7 {
                    var dc = DateComponents()
                    dc.weekday = weekday
                    dc.hour = hour
                    dc.minute = minute

                    let content = UNMutableNotificationContent()
                    content.title = "Через 5 минут \(slot.number)-й урок"
                    content.body = "Начало в \(slot.startTime), конец в \(slot.endTime)"
                    content.sound = .default

                    let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
                    let req = UNNotificationRequest(
                        identifier: "bell-slot-\(slot.number)-d\(weekday)",
                        content: content,
                        trigger: trigger
                    )
                    center.add(req)
                }
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    // Show notification banner even when the app is open in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    // Deep-link straight to the grade card when user taps the notification
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let gradeId = response.notification.request.content.userInfo["gradeId"] as? String {
            DispatchQueue.main.async {
                self.pendingOpenGradeId = gradeId
            }
        }
        completionHandler()
    }
}
