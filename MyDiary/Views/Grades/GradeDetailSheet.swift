import SwiftUI

struct GradeDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: DiaryStore

    let grade: GradeItem
    let notificationRecord: GradeNotificationRecord?

    @State private var detailInfo: AssignmentDetailInfo? = nil
    @State private var isLoadingDetail: Bool = false

    private var subjectAverage: Double {
        let items = store.snapshot.grades.filter { $0.subject == grade.subject }
        return GradeCalculator.weightedAverage(for: items)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Hero Grade Card
                    VStack(spacing: 12) {
                        HStack(spacing: 18) {
                            VStack(spacing: 2) {
                                Text("\(grade.value)")
                                    .font(.system(size: 52, weight: .bold, design: .rounded))
                                Text("Вес \(grade.weightLabel)")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.22))
                                    .cornerRadius(8)
                            }
                            .foregroundColor(.white)
                            .frame(width: 96, height: 102)
                            .background(grade.color)
                            .cornerRadius(22)
                            .shadow(color: grade.color.opacity(0.35), radius: 10, y: 5)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(grade.subject)
                                    .font(.title3.bold())
                                    .fixedSize(horizontal: false, vertical: true)

                                Text(grade.assignmentType)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.secondary)

                                if let rec = notificationRecord, let prev = rec.previousAverage, prev > 0 {
                                    let up = rec.newAverage >= prev
                                    HStack(spacing: 4) {
                                        Image(systemName: up ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                                        Text("Средний: \(GradeCalculator.formatAverage(prev)) → \(GradeCalculator.formatAverage(rec.newAverage))")
                                            .font(.caption.bold())
                                    }
                                    .foregroundColor(up ? .green : .red)
                                    .padding(.top, 2)
                                } else if subjectAverage > 0 {
                                    Text("Средний по предмету: \(GradeCalculator.formatAverage(subjectAverage))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(18)

                    // Detailed Facts: When, Why, Weight, Comment, Teacher
                    VStack(spacing: 0) {
                        DetailRow(icon: "calendar", color: .blue, label: "Дата урока", value: fullDateString(grade.date))
                        if let gradedAt = grade.gradedAt {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "clock.badge.checkmark.fill", color: .green, label: "Выставлена учителем", value: fullDateTimeString(gradedAt))
                        }
                        Divider().padding(.leading, 44)
                        DetailRow(icon: "scalemass.fill", color: .indigo, label: "Вес оценки", value: grade.rawWeight > 5 ? "Вес \(Int(grade.rawWeight))" : "\(grade.weightLabel) (вес \(Int(grade.rawWeight)))")
                        Divider().padding(.leading, 44)
                        DetailRow(icon: "tag.fill", color: .orange, label: "За что (тип работы)", value: grade.assignmentType)

                        if !grade.assignmentTitle.isEmpty {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "doc.text.fill", color: .teal, label: "Задание / тема", value: grade.assignmentTitle)
                        }

                        if !grade.comment.isEmpty {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "text.bubble.fill", color: .purple, label: "Комментарий учителя", value: grade.comment)
                        }

                        let teacher = detailInfo?.teacherName ?? grade.teacherName
                        if let teacher = teacher, !teacher.isEmpty {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "person.fill", color: .gray, label: "Учитель", value: teacher)
                        }

                        if let desc = detailInfo?.description,
                           !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           desc != grade.assignmentTitle {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "info.circle.fill", color: .blue, label: "Подробности задания", value: desc)
                        }

                        if let term = grade.termName, !term.isEmpty {
                            Divider().padding(.leading, 44)
                            DetailRow(icon: "clock.fill", color: .secondary, label: "Период", value: term)
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(16)

                    if isLoadingDetail {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Загружаю подробности из АСУ РСО...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    if let attachments = detailInfo?.attachments, !attachments.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Прикреплённые файлы")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 4)

                            ForEach(attachments) { file in
                                HStack(spacing: 10) {
                                    Image(systemName: "paperclip")
                                        .foregroundColor(Color("AccentColor"))
                                    Text(file.name)
                                        .font(.subheadline)
                                    Spacer()
                                }
                                .padding(12)
                                .background(Color(.secondarySystemGroupedBackground))
                                .cornerRadius(12)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Детали оценки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                guard grade.assignmentId != nil, !store.snapshot.settings.useDemoMode else { return }
                isLoadingDetail = true
                detailInfo = await store.loadAssignmentDetail(for: grade)
                isLoadingDetail = false
            }
        }
    }

    private func fullDateString(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        df.dateFormat = "d MMMM yyyy (EEEE)"
        return df.string(from: date)
    }

    private func fullDateTimeString(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        df.dateFormat = "d MMMM yyyy, HH:mm"
        return df.string(from: date)
    }
}

private struct DetailRow: View {
    let icon: String
    let color: Color
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundColor(color)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
