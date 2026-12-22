import SwiftUI

struct HomeworkView: View {
    @EnvironmentObject var store: DiaryStore
    @State private var filterMode: HWFilter = .upcoming

    enum HWFilter: String, CaseIterable {
        case upcoming = "Актуальные"
        case all = "Все"
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        return c
    }

    private var filteredHomework: [HomeworkItem] {
        let startOfToday = calendar.startOfDay(for: Date())
        let list = store.snapshot.homework.filter { item in
            switch filterMode {
            case .upcoming:
                return item.dueDate >= startOfToday || !store.isHomeworkCompleted(item)
            case .all:
                return true
            }
        }
        return list.sorted { $0.dueDate < $1.dueDate }
    }

    private var groupedByDate: [(Date, [HomeworkItem])] {
        let grouped = Dictionary(grouping: filteredHomework) { item in
            calendar.startOfDay(for: item.dueDate)
        }
        return grouped.keys.sorted().map { date in
            (date, grouped[date] ?? [])
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Фильтр ДЗ", selection: $filterMode) {
                    ForEach(HWFilter.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))

                if groupedByDate.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 42))
                            .foregroundColor(.green)
                        Text("Домашних заданий нет")
                            .font(.headline)
                        Text("Потяните вниз для синхронизации с АСУ РСО.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemGroupedBackground))
                } else {
                    List {
                        ForEach(groupedByDate, id: \.0) { date, items in
                            Section(header: Text(sectionTitle(for: date))) {
                                ForEach(items) { hw in
                                    HomeworkRowView(item: hw)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .refreshable {
                        await store.syncNow()
                    }
                }
            }
            .navigationTitle("Домашнее задание")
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
        }
    }

    private func sectionTitle(for date: Date) -> String {
        if calendar.isDateInToday(date) {
            return "Сегодня"
        }
        if calendar.isDateInTomorrow(date) {
            return "Завтра"
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.timeZone = calendar.timeZone
        df.dateFormat = "EEEE, d MMMM"
        return df.string(from: date).capitalized
    }
}

private struct HomeworkRowView: View {
    @EnvironmentObject var store: DiaryStore
    let item: HomeworkItem

    var body: some View {
        let done = store.isHomeworkCompleted(item)
        Button {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
            store.toggleHomeworkCompleted(item)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(done ? .green : .secondary)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.subject)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(done ? .secondary : .primary)
                        Spacer()
                        if let w = item.weight, w > 1.0 {
                            let wText = w > 5 ? "вес \(Int(w))" : "вес ×\(w.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(w))" : String(format: "%.1f", w))"
                            Text(wText)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.indigo.opacity(0.14))
                                .foregroundColor(.indigo)
                                .cornerRadius(5)
                        }
                    }

                    Text(item.title)
                        .font(.subheadline)
                        .strikethrough(done)
                        .foregroundColor(done ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }
}
