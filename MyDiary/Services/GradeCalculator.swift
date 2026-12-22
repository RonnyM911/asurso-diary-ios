import Foundation

enum GradeCalculator {
    /// Weighted average: Σ(mark * weight) / Σ(weight)
    static func weightedAverage(for grades: [GradeItem]) -> Double {
        let valid = grades.filter { $0.value >= 1 && $0.value <= 5 }
        guard !valid.isEmpty else { return 0 }
        let totalWeighted = valid.reduce(0.0) { $0 + Double($1.value) * $1.effectiveWeight }
        let totalWeight = valid.reduce(0.0) { $0 + $1.effectiveWeight }
        guard totalWeight > 0 else { return 0 }
        return totalWeighted / totalWeight
    }

    /// Plain arithmetic average (for comparison in subject view)
    static func arithmeticAverage(for grades: [GradeItem]) -> Double {
        let valid = grades.filter { $0.value >= 1 && $0.value <= 5 }
        guard !valid.isEmpty else { return 0 }
        let sum = valid.reduce(0) { $0 + $1.value }
        return Double(sum) / Double(valid.count)
    }

    /// Normalizes ASURSO/NetSchool weights.
    /// In Samara ASURSO, weights are often stored as 10, 15, 20, 30, 50 (= x1, x1.5, x2, x3, x5),
    /// while some schools use 1, 2, 3 directly.
    static func normalizeWeight(_ rawWeight: Double?, scaleByTen: Bool) -> Double {
        guard let raw = rawWeight, raw > 0 else { return 1.0 }
        if scaleByTen {
            return (raw / 10.0 * 10.0).rounded() / 10.0
        }
        return raw
    }

    /// Detects whether a batch of raw weights uses the x10 NetSchool scale (10, 20, 30...).
    static func usesTenScale(rawWeights: [Double]) -> Bool {
        let positive = rawWeights.filter { $0 > 0 }
        guard !positive.isEmpty else { return false }
        return positive.contains { $0 >= 10 }
    }

    /// Builds sorted subject summaries from all grades.
    static func summarizeBySubject(_ grades: [GradeItem]) -> [SubjectSummary] {
        let grouped = Dictionary(grouping: grades, by: { $0.subject })
        return grouped.map { subject, items in
            let sorted = items.sorted { $0.date > $1.date }
            let wAvg = weightedAverage(for: sorted)
            let aAvg = arithmeticAverage(for: sorted)
            let totalW = sorted.reduce(0.0) { $0 + $1.effectiveWeight }
            return SubjectSummary(
                subject: subject,
                grades: sorted,
                weightedAverage: wAvg,
                arithmeticAverage: aAvg,
                totalWeight: totalW
            )
        }
        .sorted { $0.subject.localizedCaseInsensitiveCompare($1.subject) == .orderedAscending }
    }

    /// How many grades of `gradeValue` (with `weight`) are needed to reach `targetAverage`.
    static func gradesNeeded(
        currentGrades: [GradeItem],
        targetAverage: Double,
        withMark markValue: Int = 5,
        weight: Double = 1.0
    ) -> Int? {
        let currentAvg = weightedAverage(for: currentGrades)
        if currentAvg >= targetAverage { return 0 }
        if Double(markValue) <= targetAverage { return nil }

        let totalWeighted = currentGrades.reduce(0.0) { $0 + Double($1.value) * $1.effectiveWeight }
        let totalWeight = currentGrades.reduce(0.0) { $0 + $1.effectiveWeight }

        // Solve: (totalWeighted + n * markValue * weight) / (totalWeight + n * weight) >= targetAverage
        // n * weight * (markValue - targetAverage) >= targetAverage * totalWeight - totalWeighted
        let numerator = targetAverage * totalWeight - totalWeighted
        let denominator = weight * (Double(markValue) - targetAverage)
        guard denominator > 0 else { return nil }
        let count = Int(ceil(numerator / denominator))
        return max(1, count)
    }

    static func formatAverage(_ value: Double) -> String {
        guard value > 0 else { return "—" }
        return String(format: "%.2f", value)
    }
}
