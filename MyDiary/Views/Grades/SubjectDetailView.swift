import SwiftUI

struct SubjectDetailView: View {
    @EnvironmentObject var store: DiaryStore
    let summary: SubjectSummary

    // Interactive "What-If" Grade Simulator
    @State private var simulatedGrades: [GradeItem] = []
    @State private var selectedSimWeight: Double = 10.0

    private var usesLargeWeights: Bool {
        summary.grades.contains { $0.rawWeight > 5 }
    }

    private var threshold: Double {
        store.snapshot.settings.roundingThreshold
    }

    private var combinedGrades: [GradeItem] {
        summary.grades + simulatedGrades
    }

    private var simulatedWeightedAverage: Double {
        GradeCalculator.weightedAverage(for: combinedGrades)
    }

    private var simulatedPredictedMark: Int {
        let floorVal = floor(simulatedWeightedAverage)
        let frac = simulatedWeightedAverage - floorVal
        if frac >= (threshold - floor(threshold)) {
            return min(5, max(2, Int(floorVal) + 1))
        }
        return min(5, max(2, Int(floorVal)))
    }

    var body: some View {
        List {
            // Weighted vs Arithmetic Summary
            Section {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Взвешенный балл")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(GradeCalculator.formatAverage(simulatedWeightedAverage))
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .foregroundColor(colorForAverage(simulatedWeightedAverage))
                            Text("итог: \(simulatedPredictedMark)")
                                .font(.subheadline.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(colorForAverage(simulatedWeightedAverage).opacity(0.15))
                                .foregroundColor(colorForAverage(simulatedWeightedAverage))
                                .cornerRadius(8)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Обычный средний")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(GradeCalculator.formatAverage(summary.arithmeticAverage))
                            .font(.headline)
                        Text("Σ весов: \(String(format: "%.1f", combinedGrades.reduce(0) { $0 + $1.effectiveWeight }))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if let advice = targetAdvice {
                    HStack(spacing: 8) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundColor(.yellow)
                        Text(advice)
                            .font(.footnote)
                            .foregroundColor(.primary)
                    }
                }
            }

            // Interactive Simulator ("Что получить, чтобы поднять балл")
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    if usesLargeWeights {
                        Picker("Вес оценки", selection: $selectedSimWeight) {
                            Text("в.5").tag(5.0)
                            Text("в.8").tag(8.0)
                            Text("в.10").tag(10.0)
                            Text("в.15").tag(15.0)
                            Text("в.20").tag(20.0)
                        }
                        .pickerStyle(.segmented)
                    } else {
                        Picker("Вес оценки", selection: $selectedSimWeight) {
                            Text("×1").tag(1.0)
                            Text("×1.5").tag(1.5)
                            Text("×2").tag(2.0)
                            Text("×3").tag(3.0)
                        }
                        .pickerStyle(.segmented)
                    }

                    HStack(spacing: 8) {
                        ForEach([5, 4, 3, 2], id: \.self) { val in
                            Button {
                                addSimulated(value: val, weight: selectedSimWeight)
                            } label: {
                                Text("+\(val)")
                                    .font(.headline.bold())
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(colorForMark(val))
                                    .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !simulatedGrades.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(simulatedGrades) { sim in
                                    Button {
                                        simulatedGrades.removeAll { $0.id == sim.id }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("\(sim.value)\(sim.weightLabel)")
                                                .font(.caption.bold())
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption2)
                                        }
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(sim.color.opacity(0.85))
                                        .cornerRadius(8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Button("Сбросить симуляцию", role: .destructive) {
                            simulatedGrades.removeAll()
                        }
                        .font(.caption)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Калькулятор оценок")
            }

            // All Real Grades Chronologically with Weights & Reason
            Section("Все оценки (\(summary.grades.count))") {
                ForEach(summary.grades) { grade in
                    Button {
                        store.openGrade(grade)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(spacing: 0) {
                                Text("\(grade.value)")
                                    .font(.title3.bold())
                                Text(grade.weightLabel)
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(grade.color)
                            .cornerRadius(11)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(grade.assignmentType)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text(shortDate(grade.date))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                if !grade.assignmentTitle.isEmpty && grade.assignmentTitle != grade.assignmentType {
                                    Text(grade.assignmentTitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                                if !grade.comment.isEmpty {
                                    Text("«\(grade.comment)»")
                                        .font(.caption2)
                                        .foregroundColor(.indigo)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(summary.subject)
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            selectedSimWeight = usesLargeWeights ? 10.0 : 1.0
        }
    }

    private var targetAdvice: String? {
        let cur = simulatedWeightedAverage
        if cur >= threshold {
            return "Отлично! Уже выходишь на 5 (порог \(String(format: "%.2f", threshold)))."
        }
        let nextTarget: (Int, Double)
        if cur >= (threshold - 1.0) {
            nextTarget = (5, threshold)
        } else if cur >= (threshold - 2.0) {
            nextTarget = (4, threshold - 1.0)
        } else {
            nextTarget = (3, threshold - 2.0)
        }

        let wLow: Double = usesLargeWeights ? 5.0 : 1.0
        let wHigh: Double = usesLargeWeights ? 10.0 : 2.0
        let labelLow = usesLargeWeights ? "в.5" : "×1"
        let labelHigh = usesLargeWeights ? "в.10" : "×2"
        let needLow = GradeCalculator.gradesNeeded(currentGrades: combinedGrades, targetAverage: nextTarget.1, withMark: 5, weight: wLow)
        let needHigh = GradeCalculator.gradesNeeded(currentGrades: combinedGrades, targetAverage: nextTarget.1, withMark: 5, weight: wHigh)
        if let n1 = needLow, let n2 = needHigh {
            return "До \(nextTarget.0) (\(String(format: "%.2f", nextTarget.1))) нужно: \(n1) шт. «5» (\(labelLow)) или \(n2) шт. «5» (\(labelHigh))."
        }
        return nil
    }

    private func addSimulated(value: Int, weight: Double) {
        let effectiveW = usesLargeWeights ? weight : min(weight, 3.0)
        let sim = GradeItem(
            id: "sim-\(UUID().uuidString)",
            assignmentId: nil,
            subject: summary.subject,
            value: value,
            rawWeight: effectiveW,
            displayWeight: effectiveW,
            date: Date(),
            gradedAt: Date(),
            assignmentType: "Симуляция",
            assignmentTitle: "",
            comment: "",
            teacherName: nil,
            isDuty: false,
            termName: nil
        )
        simulatedGrades.append(sim)
    }

    private func colorForMark(_ val: Int) -> Color {
        switch val {
        case 5: return Color(red: 0.08, green: 0.68, blue: 0.42)
        case 4: return Color(red: 0.22, green: 0.52, blue: 0.96)
        case 3: return Color(red: 0.94, green: 0.58, blue: 0.12)
        default: return Color(red: 0.90, green: 0.24, blue: 0.26)
        }
    }

    private func colorForAverage(_ avg: Double) -> Color {
        if avg >= threshold { return Color(red: 0.08, green: 0.68, blue: 0.42) }
        if avg >= (threshold - 1.0) { return Color(red: 0.22, green: 0.52, blue: 0.96) }
        if avg >= (threshold - 2.0) { return Color(red: 0.94, green: 0.58, blue: 0.12) }
        return Color(red: 0.90, green: 0.24, blue: 0.26)
    }

    private func shortDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMM"
        return df.string(from: date)
    }
}
