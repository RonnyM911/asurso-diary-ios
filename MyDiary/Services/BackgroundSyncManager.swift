import Foundation
import BackgroundTasks

final class BackgroundSyncManager {
    static let shared = BackgroundSyncManager()
    static let refreshTaskIdentifier = "ru.zhigulevsk.mydiary.refresh"

    private init() {}

    func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.refreshTaskIdentifier,
            using: nil
        ) { task in
            guard let appRefreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleAppRefresh(task: appRefreshTask)
        }
    }

    func scheduleNextRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        // Ask iOS to wake us after ~20 minutes (iOS ultimately decides exact cadence)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Silently ignore on simulator or when Background App Refresh is disabled
        }
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        scheduleNextRefresh()

        let operation = Task {
            let success = await Self.performBackgroundCheck()
            task.setTaskCompleted(success: success)
        }

        task.expirationHandler = {
            operation.cancel()
            task.setTaskCompleted(success: false)
        }
    }

    /// Runs silently in background: syncs ASURSO, diffs grades, saves cache, fires local iOS banners.
    static func performBackgroundCheck() async -> Bool {
        var snapshot = LocalCacheStore.shared.load()
        guard !snapshot.settings.useDemoMode,
              let credentials = KeychainStore.shared.load() else {
            return true
        }

        do {
            let result = try await ASURSOClient.shared.syncTerm(
                credentials: credentials,
                weeksBack: min(snapshot.settings.termWeeksToLoad, 6),
                weeksForward: 1
            )

            let hadBaseline = !snapshot.knownGradeValues.isEmpty
            var newRecords: [GradeNotificationRecord] = []

            if hadBaseline {
                let oldBySubject = Dictionary(grouping: snapshot.grades, by: { $0.subject })
                let newBySubject = Dictionary(grouping: result.grades, by: { $0.subject })

                for grade in result.grades {
                    let prevVal = snapshot.knownGradeValues[grade.id]
                    if prevVal == nil || prevVal != grade.value {
                        let prevGrades = oldBySubject[grade.subject] ?? []
                        let nextGrades = newBySubject[grade.subject] ?? [grade]
                        let prevAvg = prevGrades.isEmpty ? nil : GradeCalculator.weightedAverage(for: prevGrades)
                        let nextAvg = GradeCalculator.weightedAverage(for: nextGrades)

                        let record = GradeNotificationRecord(
                            grade: grade,
                            detectedAt: Date(),
                            previousAverage: prevAvg,
                            newAverage: nextAvg,
                            isRead: false
                        )
                        newRecords.append(record)
                    }
                }
            }

            // Update snapshot
            snapshot.studentName = result.studentName
            snapshot.className = result.className
            snapshot.termName = result.termName
            snapshot.days = result.days
            snapshot.grades = result.grades
            snapshot.homework = result.homework
            if !result.detectedBells.isEmpty && snapshot.bells.isEmpty {
                snapshot.bells = result.detectedBells
            }
            snapshot.lastUpdated = Date()

            var updatedKnown = snapshot.knownGradeValues
            for g in result.grades {
                updatedKnown[g.id] = g.value
            }
            snapshot.knownGradeValues = updatedKnown

            if !newRecords.isEmpty {
                let existingIds = Set(snapshot.notificationHistory.map(\.id))
                let fresh = newRecords.filter { !existingIds.contains($0.id) }
                snapshot.notificationHistory.insert(contentsOf: fresh, at: 0)

                if snapshot.settings.notificationsEnabled {
                    for (idx, rec) in fresh.enumerated() {
                        NotificationManager.shared.sendNewGradeNotification(
                            record: rec,
                            delaySeconds: Double(idx) + 0.5
                        )
                    }
                    let unreadCount = snapshot.notificationHistory.filter { !$0.isRead }.count
                    NotificationManager.shared.updateAppBadge(unreadCount: unreadCount)
                }
            }

            LocalCacheStore.shared.save(snapshot)
            return true
        } catch {
            return false
        }
    }
}
