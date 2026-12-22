import Foundation

struct CachedDiarySnapshot: Codable {
    var studentId: Int?
    var studentName: String
    var className: String
    var termName: String?
    var lastUpdated: Date?
    var days: [ScheduleDay]
    var grades: [GradeItem]
    var homework: [HomeworkItem]
    var bells: [BellSlot]
    var completedHomeworkIds: Set<String>
    var knownGradeValues: [String: Int] // gradeId -> mark value (for detecting new/updated grades)
    var notificationHistory: [GradeNotificationRecord]
    var settings: DiarySettings

    static let empty = CachedDiarySnapshot(
        studentId: nil,
        studentName: "",
        className: "",
        termName: nil,
        lastUpdated: nil,
        days: [],
        grades: [],
        homework: [],
        bells: BellSlot.standardPreset,
        completedHomeworkIds: [],
        knownGradeValues: [:],
        notificationHistory: [],
        settings: DiarySettings()
    )
}

final class LocalCacheStore {
    static let shared = LocalCacheStore()
    private let fileName = "diary_snapshot_v1.json"

    private init() {}

    private var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(fileName)
    }

    func load() -> CachedDiarySnapshot {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return .empty
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(CachedDiarySnapshot.self, from: data)) ?? .empty
    }

    func save(_ snapshot: CachedDiarySnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
