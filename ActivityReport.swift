// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import Foundation

func focusModeCounts(count: Int, minutes: Int) -> (classic: Int, extended: Int)? {
    guard count >= 0, minutes >= 0, count <= minutes / 25 else { return nil }
    let extra = minutes - 25 * count
    guard extra.isMultiple(of: 25) else { return nil }
    let extended = extra / 25
    guard extended <= count else { return nil }
    return (count - extended, extended)
}

struct ActivityReport: Decodable {
    struct Prompt: Decodable {
        let time: Double
        let agent: String
        let project: String
        let session: String
    }
    struct Interval: Decodable {
        let start: Double
        let end: Double
        let agent: String
        let project: String
        let session: String
    }
    struct ModelInteraction: Decodable {
        let time: Double
        let agent: String
        let project: String
        let model: String
        let effort: String?
    }
    struct Focus: Decodable {
        let count: Int
        let minutes: Int
        let partialSeconds: Int?
        let breakMinutes: Int?
        let breakCount: Int?
        let breakTotalMinutes: Int?

        enum CodingKeys: String, CodingKey {
            case count
            case minutes
            case partialSeconds = "partial_seconds"
            case breakMinutes = "break_minutes"
            case breakCount = "break_count"
            case breakTotalMinutes = "break_total_minutes"
        }
    }
    struct LanguageEvent: Decodable {
        let day: String
        let language: String
        let project: String
        let count: Int
    }
    let today: String
    let prompts: [Prompt]
    let intervals: [Interval]
    let models: [ModelInteraction]?
    let focus: [String: Focus]
    let breakInterruptions: Int?
    let languages: [LanguageEvent]?
    let gitProjects: [String]?
    let warnings: [String]

    enum CodingKeys: String, CodingKey {
        case today, prompts, intervals, models, focus, warnings, languages
        case breakInterruptions = "break_interruptions"
        case gitProjects = "git_projects"
    }
}


struct ActivityStatistics {
    let report: ActivityReport
    let days: Int
    let project: String
    let agent: String
    let calendar = Calendar.current
    let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    struct Day: Identifiable {
        let id: Int
        let date: Date
        let focus: Int
        let partialSeconds: Int
        var focusSeconds: Int { focus * 60 + partialSeconds }
        let breakMinutes: Int
        let breakCount: Int
        let breakTotalMinutes: Int
        let count: Int
        let prompts: Int
    }

    var dates: [Date] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.date(from: report.today) ?? calendar.startOfDay(for: Date())
        return (0..<30).map { calendar.date(byAdding: .day, value: $0 - 29, to: today) ?? today }
    }

    private func dateKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    func projectLabel(_ path: String) -> String {
        path.isEmpty ? "Unknown project" : URL(fileURLWithPath: path).lastPathComponent
    }

    var projects: [String] {
        Array(Set(report.prompts.map(\.project) + report.intervals.map(\.project))).sorted()
    }

    private func matches(_ path: String, _ name: String) -> Bool {
        (project == "all" || project == path) && (agent == "all" || agent == name)
    }

    private var periodStart: Double { dates[30-days].timeIntervalSince1970 }
    private var periodEnd: Double {
        (calendar.date(byAdding: .day, value: 1, to: dates[29]) ?? dates[29]).timeIntervalSince1970
    }

    var prompts: [ActivityReport.Prompt] {
        let start = periodStart
        let end = periodEnd
        return report.prompts.filter { matches($0.project, $0.agent) && $0.time >= start && $0.time < end }
    }

    var modelInteractions: [ActivityReport.ModelInteraction] {
        let start = periodStart
        let end = periodEnd
        return (report.models ?? []).filter {
            matches($0.project, $0.agent) && $0.time >= start && $0.time < end
        }
    }

    var daily: [Day] {
        let grouped = Dictionary(grouping: prompts) { calendar.startOfDay(for: Date(timeIntervalSince1970: $0.time)) }
        return dates.enumerated().map { index, date in
            let key = dateKey(date)
            let focus = report.focus[key]
            return Day(id: index, date: date, focus: focus?.minutes ?? 0,
                       partialSeconds: focus?.partialSeconds ?? 0,
                       breakMinutes: focus?.breakMinutes ?? 0,
                       breakCount: focus?.breakCount ?? 0,
                       breakTotalMinutes: focus?.breakTotalMinutes ?? 0,
                       count: focus?.count ?? 0, prompts: grouped[calendar.startOfDay(for: date)]?.count ?? 0)
        }
    }

    var runtime: (seconds: Double, peak: Int, available: Bool) {
        let lower = periodStart
        let upper = periodEnd
        let relevant = report.intervals.filter {
            matches($0.project, $0.agent) && $0.end > lower && $0.start < upper
        }
        let grouped = Dictionary(grouping: relevant, by: \.session)
        var seconds: Double = 0
        var edges: [(Double, Int)] = []
        for intervals in grouped.values {
            let sorted = intervals.sorted { $0.start < $1.start }
            guard let first = sorted.first else { continue }
            var start = max(lower, first.start)
            var end = min(upper, first.end)
            for interval in sorted.dropFirst() {
                let nextStart = max(lower, interval.start)
                let nextEnd = min(upper, interval.end)
                if nextStart <= end {
                    end = max(end, nextEnd)
                } else {
                    seconds += end - start
                    edges.append((start, 1)); edges.append((end, -1))
                    start = nextStart; end = nextEnd
                }
            }
            seconds += end - start
            edges.append((start, 1)); edges.append((end, -1))
        }
        var active = 0
        var peak = 0
        for (_, delta) in edges.sorted(by: { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }) {
            active += delta
            peak = max(peak, active)
        }
        return (seconds, peak, !relevant.isEmpty)
    }

    var hours: [Int] {
        var counts = Array(repeating: 0, count: 84)
        for prompt in prompts {
            let date = Date(timeIntervalSince1970: prompt.time)
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7
            counts[weekday * 12 + calendar.component(.hour, from: date) / 2] += 1
        }
        return counts
    }

    func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return String(format: "%dh %02dm", minutes / 60, minutes % 60)
    }

    func hourLabel(_ index: Int) -> String {
        let hour = index % 12 * 2
        return String(format: "%@ · %02d:00–%02d:00", weekdays[index / 12], hour, (hour + 2) % 24)
    }

}
