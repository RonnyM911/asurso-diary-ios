import Foundation
import SwiftUI

@MainActor
final class DiaryStore: ObservableObject {
    @Published var snapshot: CachedDiarySnapshot
    @Published var isSyncing: Bool = false
    @Published var errorMessage: String? = nil
    @Published var showLoginSheet: Bool = false
    @Published var selectedGradeForSheet: GradeItem? = nil
    @Published var selectedNotificationForSheet: GradeNotificationRecord? = nil
    @Published var diagnosticsLog: [String] = []
    @Published var isAuthenticated: Bool = false

    private let cache = LocalCacheStore.shared
    private let keychain = KeychainStore.shared
    private let client = ASURSOClient.shared

    init() {
        let loaded = LocalCacheStore.shared.load()
        self.snapshot = loaded
        self.isAuthenticated = KeychainStore.shared.load() != nil
        updateBadge()
    }

    // MARK: - Computed Properties

    var subjectSummaries: [SubjectSummary] {
        GradeCalculator.summarizeBySubject(snapshot.grades)
    }

    var overallWeightedAverage: Double {
        let summaries = subjectSummaries
        guard !summaries.isEmpty else { return 0 }
        let sum = summaries.reduce(0.0) { $0 + $1.weightedAverage }
        return sum / Double(summaries.count)
    }

    var unreadNotificationsCount: Int {
        snapshot.notificationHistory.filter { !$0.isRead }.count
    }

    var needsOnboarding: Bool {
        !isAuthenticated && !snapshot.settings.useDemoMode && snapshot.grades.isEmpty && snapshot.days.isEmpty
    }

    // MARK: - Authentication & Demo Mode

    func handleCapturedCredentials(_ creds: ASURSOSessionCredentials) {
        keychain.save(creds)
        isAuthenticated = true
        snapshot.settings.useDemoMode = false
        snapshot.settings.customBaseURL = creds.baseURL
        saveSnapshot()
        showLoginSheet = false

        Task {
            _ = await NotificationManager.shared.requestAuthorization()
            await syncNow()
        }
    }

    func enableDemoMode() {
        let demo = DemoDataProvider.buildDemoSnapshot(settings: snapshot.settings)
        snapshot = demo
        errorMessage = nil
        saveSnapshot()
        updateBadge()
        Task {
            _ = await NotificationManager.shared.requestAuthorization()
        }
    }

    func logout() {
        keychain.clear()
        isAuthenticated = false
        snapshot.settings.useDemoMode = false
        saveSnapshot()
    }

    // MARK: - Syncing with ASURSO

    func syncNow() async {
        if snapshot.settings.useDemoMode {
            snapshot.lastUpdated = Date()
            saveSnapshot()
            return
        }

        guard let creds = keychain.load() else {
            isAuthenticated = false
            errorMessage = ASURSOError.notAuthenticated.localizedDescription
            showLoginSheet = true
            return
        }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            let result = try await client.syncTerm(
                credentials: creds,
                weeksBack: snapshot.settings.termWeeksToLoad,
                weeksForward: 1
            )
            diagnosticsLog = result.diagnostics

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

                        newRecords.append(
                            GradeNotificationRecord(
                                grade: grade,
                                detectedAt: Date(),
                                previousAverage: prevAvg,
                                newAverage: nextAvg,
                                isRead: false
                            )
                        )
                    }
                }
            }

            snapshot.studentId = result.studentId
            snapshot.studentName = result.studentName
            snapshot.className = result.className
            snapshot.termName = result.termName
            snapshot.days = result.days
            snapshot.grades = result.grades
            snapshot.homework = result.homework
            snapshot.lastUpdated = Date()

            // Auto-populate bell schedule from real ASURSO lesson times when first syncing
            if !result.detectedBells.isEmpty && !hadBaseline {
                snapshot.bells = result.detectedBells
            }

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
                }
            }

            saveSnapshot()
            updateBadge()
        } catch ASURSOError.sessionExpired {
            errorMessage = ASURSOError.sessionExpired.localizedDescription
            showLoginSheet = true
        } catch {
            errorMessage = error.localizedDescription
            diagnosticsLog.append("ERR: \(error.localizedDescription)")
        }
    }

    /// Loads extra grade details (teacher, full description, attachments) on demand from ASURSO.
    func loadAssignmentDetail(for grade: GradeItem) async -> AssignmentDetailInfo? {
        guard !snapshot.settings.useDemoMode,
              let assignId = grade.assignmentId,
              let creds = keychain.load() else {
            return nil
        }

        do {
            let studentId: Int
            if let cached = snapshot.studentId {
                studentId = cached
            } else {
                let boot = try await client.fetchBootstrap(credentials: creds)
                snapshot.studentId = boot.studentId
                saveSnapshot()
                studentId = boot.studentId
            }
            return try await client.fetchAssignmentDetail(
                assignmentId: assignId,
                studentId: studentId,
                credentials: creds
            )
        } catch {
            return nil
        }
    }

    // MARK: - Homework Checkboxes

    func isHomeworkCompleted(_ hw: HomeworkItem) -> Bool {
        snapshot.completedHomeworkIds.contains(hw.id)
    }

    func toggleHomeworkCompleted(_ hw: HomeworkItem) {
        if snapshot.completedHomeworkIds.contains(hw.id) {
            snapshot.completedHomeworkIds.remove(hw.id)
        } else {
            snapshot.completedHomeworkIds.insert(hw.id)
        }
        saveSnapshot()
    }

    // MARK: - Bell Schedule Management

    func updateBells(_ newBells: [BellSlot]) {
        snapshot.bells = newBells.sorted { $0.number < $1.number }
        saveSnapshot()
        NotificationManager.shared.rescheduleBellReminders(
            bells: snapshot.bells,
            enabled: snapshot.settings.bellRemindersEnabled
        )
    }

    func toggleBellReminders(_ enabled: Bool) {
        snapshot.settings.bellRemindersEnabled = enabled
        saveSnapshot()
        Task {
            if enabled {
                _ = await NotificationManager.shared.requestAuthorization()
            }
            NotificationManager.shared.rescheduleBellReminders(
                bells: snapshot.bells,
                enabled: enabled
            )
        }
    }

    // MARK: - Notifications & Deep-Link Opening

    func openGradeById(_ gradeId: String) {
        if let idx = snapshot.notificationHistory.firstIndex(where: { $0.grade.id == gradeId }) {
            snapshot.notificationHistory[idx].isRead = true
            let rec = snapshot.notificationHistory[idx]
            selectedNotificationForSheet = rec
            selectedGradeForSheet = rec.grade
            saveSnapshot()
            updateBadge()
            return
        }

        if let grade = snapshot.grades.first(where: { $0.id == gradeId }) {
            selectedNotificationForSheet = nil
            selectedGradeForSheet = grade
        }
    }

    func openGrade(_ grade: GradeItem) {
        if let idx = snapshot.notificationHistory.firstIndex(where: { $0.grade.id == grade.id }) {
            snapshot.notificationHistory[idx].isRead = true
            selectedNotificationForSheet = snapshot.notificationHistory[idx]
            saveSnapshot()
            updateBadge()
        } else {
            selectedNotificationForSheet = nil
        }
        selectedGradeForSheet = grade
    }

    func markAllNotificationsRead() {
        for idx in snapshot.notificationHistory.indices {
            snapshot.notificationHistory[idx].isRead = true
        }
        saveSnapshot()
        updateBadge()
    }

    /// Simulates a new grade arriving in 3 seconds so user can verify iOS banner + deep link!
    func triggerTestGradeNotification() {
        Task {
            _ = await NotificationManager.shared.requestAuthorization()

            let newGrade = DemoDataProvider.makeSimulatedNewGrade()
            let existingSubjectGrades = snapshot.grades.filter { $0.subject == newGrade.subject }
            let prevAvg = existingSubjectGrades.isEmpty ? nil : GradeCalculator.weightedAverage(for: existingSubjectGrades)
            let nextAvg = GradeCalculator.weightedAverage(for: existingSubjectGrades + [newGrade])

            let record = GradeNotificationRecord(
                grade: newGrade,
                detectedAt: Date(),
                previousAverage: prevAvg,
                newAverage: nextAvg,
                isRead: false
            )

            snapshot.grades.insert(newGrade, at: 0)
            snapshot.knownGradeValues[newGrade.id] = newGrade.value
            snapshot.notificationHistory.insert(record, at: 0)
            saveSnapshot()
            updateBadge()

            NotificationManager.shared.sendNewGradeNotification(
                record: record,
                delaySeconds: 3.0
            )
        }
    }

    func reloadFromDisk() {
        snapshot = cache.load()
        updateBadge()
    }

    func saveSnapshot() {
        cache.save(snapshot)
    }

    private func updateBadge() {
        NotificationManager.shared.updateAppBadge(unreadCount: unreadNotificationsCount)
    }
}
