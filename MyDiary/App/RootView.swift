import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: DiaryStore
    @EnvironmentObject var notificationManager: NotificationManager
    @State private var selectedTab: Int = 0

    var body: some View {
        Group {
            if store.needsOnboarding {
                OnboardingView()
            } else {
                TabView(selection: $selectedTab) {
                    ScheduleView()
                        .tabItem {
                            Label("Дневник", systemImage: "calendar")
                        }
                        .tag(0)

                    GradesView()
                        .tabItem {
                            Label("Оценки", systemImage: "chart.bar.fill")
                        }
                        .badge(store.unreadNotificationsCount)
                        .tag(1)

                    HomeworkView()
                        .tabItem {
                            Label("ДЗ", systemImage: "checklist")
                        }
                        .tag(2)

                    BellsAndSettingsView()
                        .tabItem {
                            Label("Звонки", systemImage: "bell.badge.fill")
                        }
                        .tag(3)
                }
                .tint(Color("AccentColor"))
            }
        }
        .sheet(isPresented: $store.showLoginSheet) {
            ASURSOLoginSheet(baseURL: store.snapshot.settings.customBaseURL) { creds in
                store.handleCapturedCredentials(creds)
            }
        }
        .sheet(item: $store.selectedGradeForSheet) { grade in
            GradeDetailSheet(
                grade: grade,
                notificationRecord: store.selectedNotificationForSheet
            )
            .environmentObject(store)
        }
        .onChange(of: notificationManager.pendingOpenGradeId) { gradeId in
            guard let id = gradeId else { return }
            selectedTab = 1
            store.openGradeById(id)
            notificationManager.pendingOpenGradeId = nil
        }
    }
}

private struct OnboardingView: View {
    @EnvironmentObject var store: DiaryStore

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.23, green: 0.36, blue: 0.96), Color(red: 0.49, green: 0.23, blue: 0.93)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 96, height: 96)
                    .shadow(color: Color.indigo.opacity(0.35), radius: 14, y: 8)

                Image(systemName: "book.closed.fill")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(spacing: 8) {
                Text("Мой Дневник")
                    .font(.largeTitle.bold())
                Text("АСУ РСО • ГБОУ СОШ № 16 г. Жигулёвск")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(icon: "scalemass.fill", color: .indigo, title: "Честный средний балл", subtitle: "С учётом весов оценок (×1, ×2, ×3) и калькулятором")
                FeatureRow(icon: "bell.badge.fill", color: .green, title: "Уведомления о новых оценках", subtitle: "Сразу видно предмет, вес, за что и сдвиг среднего")
                FeatureRow(icon: "clock.fill", color: .orange, title: "Расписание уроков, ДЗ и звонков", subtitle: "Таймер до конца урока и локальные отметки ДЗ")
                FeatureRow(icon: "lock.shield.fill", color: .blue, title: "Без сторонних серверов", subtitle: "Вход через Госуслуги хранится только на твоём iPhone")
            }
            .padding(18)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(18)
            .padding(.horizontal, 20)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    store.showLoginSheet = true
                } label: {
                    HStack {
                        Image(systemName: "person.badge.key.fill")
                        Text("Войти в АСУ РСО (Госуслуги)")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color("AccentColor"))
                    .foregroundColor(.white)
                    .cornerRadius(14)
                }

                Button {
                    store.enableDemoMode()
                } label: {
                    Text("Открыть демо-режим и посмотреть функции")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.secondary)
                        .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

private struct FeatureRow: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
