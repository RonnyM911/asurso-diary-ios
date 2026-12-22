import SwiftUI

struct GradesView: View {
    @EnvironmentObject var store: DiaryStore
    @State private var showAllRecent: Bool = false

    private var threshold: Double {
        store.snapshot.settings.roundingThreshold
    }

    var body: some View {
        NavigationStack {
            List {
                // Overall GPA Summary Card
                Section {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Общий средний балл")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(GradeCalculator.formatAverage(store.overallWeightedAverage))
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .foregroundColor(averageColor(store.overallWeightedAverage))
                                Text("по \(store.subjectSummaries.count) предм.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if let updated = store.snapshot.lastUpdated {
                                Text("Обновлено: \(shortDateTime(updated))")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Всего оценок")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text("\(store.snapshot.grades.count)")
                                .font(.title2.bold())
                            Text("Порог: \(String(format: "%.2f", threshold))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                // New Grade Notifications Feed (directly inside app!)
                if !store.snapshot.notificationHistory.isEmpty {
                    Section {
                        let visible = showAllRecent
                            ? store.snapshot.notificationHistory
                            : Array(store.snapshot.notificationHistory.prefix(4))
                        ForEach(visible) { record in
                            Button {
                                store.openGradeById(record.grade.id)
                            } label: {
                                NewGradeRow(record: record)
                            }
                            .buttonStyle(.plain)
                        }

                        if store.snapshot.notificationHistory.count > 4 {
                            Button(showAllRecent ? "Свернуть" : "Показать все (\(store.snapshot.notificationHistory.count))") {
                                withAnimation { showAllRecent.toggle() }
                            }
                            .font(.subheadline)
                        }
                    } header: {
                        HStack {
                            Text("Новые оценки")
                            Spacer()
                            if store.unreadNotificationsCount > 0 {
                                Button("Прочитать все") {
                                    store.markAllNotificationsRead()
                                }
                                .font(.caption)
                                .textCase(nil)
                            }
                        }
                    }
                }

                // Subjects with Weighted Average & Weight Pills
                Section("Предметы (с учётом весов)") {
                    if store.subjectSummaries.isEmpty {
                        Text("Оценок пока нет. Войдите в АСУ РСО или включите демо-режим в настройках.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(store.subjectSummaries) { summary in
                            NavigationLink {
                                SubjectDetailView(summary: summary)
                            } label: {
                                SubjectRowView(summary: summary, threshold: threshold)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Оценки")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.syncNow() }
                    } label: {
                        if store.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .refreshable {
                await store.syncNow()
            }
        }
    }

    private func averageColor(_ avg: Double) -> Color {
        if avg >= threshold { return Color(red: 0.08, green: 0.68, blue: 0.42) }
        if avg >= 3.6 { return Color(red: 0.22, green: 0.52, blue: 0.96) }
        if avg >= 2.6 { return Color(red: 0.94, green: 0.58, blue: 0.12) }
        return avg > 0 ? Color(red: 0.90, green: 0.24, blue: 0.26) : .secondary
    }

    private func shortDateTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMM, HH:mm"
        return df.string(from: date)
    }
}

private struct NewGradeRow: View {
    let record: GradeNotificationRecord

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    Text("\(record.grade.value)")
                        .font(.title3.bold())
                    Text(record.grade.weightLabel)
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(record.grade.color)
                .cornerRadius(12)

                if !record.isRead {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 10, height: 10)
                        .offset(x: 3, y: -3)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(record.grade.subject)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let prev = record.previousAverage, prev > 0 {
                        let up = record.newAverage >= prev
                        Text("\(GradeCalculator.formatAverage(prev)) → \(GradeCalculator.formatAverage(record.newAverage))")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(up ? .green : .red)
                    }
                }
                Text(record.grade.assignmentType)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                if !record.grade.assignmentTitle.isEmpty && record.grade.assignmentTitle != record.grade.assignmentType {
                    Text(record.grade.assignmentTitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct SubjectRowView: View {
    let summary: SubjectSummary
    let threshold: Double

    private var avgColor: Color {
        let avg = summary.weightedAverage
        if avg >= threshold { return Color(red: 0.08, green: 0.68, blue: 0.42) }
        if avg >= (threshold - 1.0) { return Color(red: 0.22, green: 0.52, blue: 0.96) }
        if avg >= (threshold - 2.0) { return Color(red: 0.94, green: 0.58, blue: 0.12) }
        return Color(red: 0.90, green: 0.24, blue: 0.26)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.subject)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 6) {
                    Text(GradeCalculator.formatAverage(summary.weightedAverage))
                        .font(.headline.bold())
                        .foregroundColor(avgColor)
                    Text("→ \(summary.roundedGrade(threshold: threshold))")
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(avgColor.opacity(0.15))
                        .foregroundColor(avgColor)
                        .cornerRadius(6)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(summary.grades) { g in
                        GradePillView(grade: g)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}
