import SwiftUI

struct BellsAndSettingsView: View {
    @EnvironmentObject var store: DiaryStore
    @State private var editingSlot: BellSlot? = nil
    @State private var showAddBellSheet: Bool = false
    @State private var showDiagnostics: Bool = false

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        return c
    }

    var body: some View {
        NavigationStack {
            List {
                // Bell Schedule Section
                Section {
                    ForEach(store.snapshot.bells) { slot in
                        let isActive = isCurrentLesson(slot)
                        Button {
                            editingSlot = slot
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(slot.number)")
                                    .font(.headline.bold())
                                    .foregroundColor(isActive ? .white : Color("AccentColor"))
                                    .frame(width: 30, height: 30)
                                    .background(isActive ? Color("AccentColor") : Color("AccentColor").opacity(0.14))
                                    .cornerRadius(8)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(slot.number)-й урок")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    if isActive {
                                        Text("Идёт прямо сейчас")
                                            .font(.caption2.bold())
                                            .foregroundColor(Color("AccentColor"))
                                    }
                                }

                                Spacer()

                                Text("\(slot.startTime) – \(slot.endTime)")
                                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                    .foregroundColor(.primary)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        var updated = store.snapshot.bells
                        updated.remove(atOffsets: offsets)
                        store.updateBells(updated)
                    }

                    Button {
                        showAddBellSheet = true
                    } label: {
                        Label("Добавить урок в звонки", systemImage: "plus.circle.fill")
                    }

                    HStack(spacing: 10) {
                        Button("Обычные (45 мин)") {
                            store.updateBells(BellSlot.standardPreset)
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)

                        Button("Сокращённые (30 мин)") {
                            store.updateBells(BellSlot.shortenedPreset)
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Расписание звонков")
                } footer: {
                    Text("Нажми на любой урок, чтобы поправить время звонка под расписание 16-й школы.")
                }

                // Notifications Section
                Section {
                    Toggle("Уведомления о новых оценках", isOn: Binding(
                        get: { store.snapshot.settings.notificationsEnabled },
                        set: { val in
                            store.snapshot.settings.notificationsEnabled = val
                            store.saveSnapshot()
                            if val {
                                Task { _ = await NotificationManager.shared.requestAuthorization() }
                            }
                        }
                    ))

                    Toggle("Напоминать за 5 мин до звонка", isOn: Binding(
                        get: { store.snapshot.settings.bellRemindersEnabled },
                        set: { store.toggleBellReminders($0) }
                    ))

                    Button {
                        store.triggerTestGradeNotification()
                    } label: {
                        Label("Тест уведомления о новой оценке (через 3 сек)", systemImage: "bell.and.waves.left.and.right.fill")
                            .foregroundColor(Color("AccentColor"))
                    }
                } header: {
                    Text("Уведомления")
                } footer: {
                    Text("После нажатия теста сверни приложение или подожди 3 секунды — придёт баннер с новой оценкой. Нажми на баннер, чтобы сразу открыть её карточку.")
                }

                // Grading Settings
                Section("Расчёт среднего балла") {
                    Picker("Порог округления", selection: Binding(
                        get: { store.snapshot.settings.roundingThreshold },
                        set: { val in
                            store.snapshot.settings.roundingThreshold = val
                            store.saveSnapshot()
                        }
                    )) {
                        Text("4.50 / 3.50 / 2.50").tag(4.50)
                        Text("4.60 / 3.60 / 2.60").tag(4.60)
                        Text("4.65 / 3.65 / 2.65").tag(4.65)
                    }

                    Stepper(
                        "Загружать недель назад: \(store.snapshot.settings.termWeeksToLoad)",
                        value: Binding(
                            get: { store.snapshot.settings.termWeeksToLoad },
                            set: { val in
                                store.snapshot.settings.termWeeksToLoad = val
                                store.saveSnapshot()
                            }
                        ),
                        in: 4...16
                    )
                }

                // Account & ASURSO Section
                Section("Аккаунт АСУ РСО (asurso.ru)") {
                    if !store.snapshot.studentName.isEmpty {
                        HStack {
                            Text("Ученик")
                            Spacer()
                            Text(store.snapshot.studentName)
                                .foregroundColor(.secondary)
                        }
                    }
                    if !store.snapshot.className.isEmpty {
                        HStack {
                            Text("Класс / школа")
                            Spacer()
                            Text(store.snapshot.className)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        store.showLoginSheet = true
                    } label: {
                        Label(
                            store.isAuthenticated ? "Обновить вход через Госуслуги" : "Войти в АСУ РСО (Госуслуги)",
                            systemImage: "person.badge.key.fill"
                        )
                    }

                    if store.snapshot.settings.useDemoMode {
                        Button("Выйти из демо-режима", role: .destructive) {
                            store.logout()
                        }
                    } else {
                        Button("Включить демо-режим") {
                            store.enableDemoMode()
                        }
                    }

                    if store.isAuthenticated {
                        Button("Выйти из аккаунта АСУ РСО", role: .destructive) {
                            store.logout()
                        }
                    }

                    Button("Диагностика подключения") {
                        showDiagnostics = true
                    }
                    .font(.footnote)
                    .foregroundColor(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Звонки и настройки")
            .sheet(item: $editingSlot) { slot in
                BellSlotEditorSheet(slot: slot) { updated in
                    var bells = store.snapshot.bells
                    if let idx = bells.firstIndex(where: { $0.id == updated.id }) {
                        bells[idx] = updated
                        store.updateBells(bells)
                    }
                }
            }
            .sheet(isPresented: $showAddBellSheet) {
                let nextNum = (store.snapshot.bells.map(\.number).max() ?? 0) + 1
                BellSlotEditorSheet(
                    slot: BellSlot(number: nextNum, startTime: "15:40", endTime: "16:25")
                ) { newSlot in
                    var bells = store.snapshot.bells
                    bells.append(newSlot)
                    store.updateBells(bells)
                }
            }
            .sheet(isPresented: $showDiagnostics) {
                NavigationStack {
                    List {
                        Section("Параметры") {
                            Text("Сервер: \(store.snapshot.settings.customBaseURL)")
                            Text("Авторизован: \(store.isAuthenticated ? "Да" : "Нет")")
                            Text("Демо-режим: \(store.snapshot.settings.useDemoMode ? "Да" : "Нет")")
                            Text("Оценок в кэше: \(store.snapshot.grades.count)")
                        }
                        Section("Лог синхронизации") {
                            if store.diagnosticsLog.isEmpty {
                                Text("Логов пока нет")
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(Array(store.diagnosticsLog.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(.caption, design: .monospaced))
                                }
                            }
                        }
                    }
                    .navigationTitle("Диагностика АСУ РСО")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Копировать") {
                                UIPasteboard.general.string = store.diagnosticsLog.joined(separator: "\n")
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Закрыть") { showDiagnostics = false }
                        }
                    }
                }
            }
        }
    }

    private func isCurrentLesson(_ slot: BellSlot) -> Bool {
        let comps = calendar.dateComponents([.hour, .minute, .weekday], from: Date())
        guard let h = comps.hour, let m = comps.minute, let wd = comps.weekday, wd != 1,
              let start = slot.startMinutes, let end = slot.endMinutes else {
            return false
        }
        let nowMin = h * 60 + m
        return nowMin >= start && nowMin < end
    }
}

private struct BellSlotEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var slot: BellSlot
    let onSave: (BellSlot) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Stepper("Номер урока: \(slot.number)", value: $slot.number, in: 1...12)
                TextField("Начало (ЧЧ:ММ)", text: $slot.startTime)
                    .keyboardType(.numbersAndPunctuation)
                TextField("Конец (ЧЧ:ММ)", text: $slot.endTime)
                    .keyboardType(.numbersAndPunctuation)
            }
            .navigationTitle("Урок №\(slot.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        onSave(slot)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
