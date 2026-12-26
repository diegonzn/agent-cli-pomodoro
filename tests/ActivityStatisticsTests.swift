// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main
struct ActivityStatisticsTests {
    static func main() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let date = "2026-12-23"
        let midnight = formatter.date(from: date)!.timeIntervalSince1970
        let report = ActivityReport(
            today: date,
            prompts: [
                .init(time: midnight - 1, agent: "Codex", project: "/one", session: "a"),
                .init(time: midnight + 36000, agent: "Codex", project: "/one", session: "a"),
                .init(time: midnight + 36001, agent: "Claude Code", project: "/two", session: "b")
            ],
            intervals: [
                .init(start: midnight - 30, end: midnight + 60, agent: "Codex", project: "/one", session: "a"),
                .init(start: midnight + 30, end: midnight + 90, agent: "Codex", project: "/one", session: "a"),
                .init(start: midnight + 60, end: midnight + 120, agent: "Codex", project: "/two", session: "b")
            ],
            models: [
                .init(time: midnight + 36000, agent: "Codex", project: "/one", model: "model-a", effort: "low"),
                .init(time: midnight + 36001, agent: "Claude Code", project: "/two", model: "model-b", effort: nil)
            ],
            focus: [date: .init(count: 8, minutes: 350, partialSeconds: 233, breakMinutes: nil, breakCount: nil, breakTotalMinutes: nil)],
            breakInterruptions: nil,
            languages: nil,
            gitProjects: nil,
            warnings: []
        )
        let today = ActivityStatistics(report: report, days: 1, project: "all", agent: "all")
        precondition(today.prompts.count == 2)
        precondition(today.daily[29].focus == 350)
        precondition(today.daily[29].focusSeconds == 350 * 60 + 233)
        precondition(today.daily[29].count == 8)
        precondition(today.daily[29].prompts == 2)
        precondition(today.hours.reduce(0, +) == 2)
        precondition(today.runtime.seconds == 150)
        precondition(today.runtime.peak == 2)

        let filtered = ActivityStatistics(report: report, days: 1, project: "/one", agent: "Codex")
        precondition(filtered.prompts.count == 1)
        precondition(filtered.modelInteractions.map(\.model) == ["model-a"])
        precondition(filtered.runtime.seconds == 90)
        precondition(filtered.runtime.peak == 1)
        precondition(filtered.daily[29].focus == 350, "Focus is global")

        let week = ActivityStatistics(report: report, days: 7, project: "all", agent: "all")
        precondition(week.prompts.count == 3)
        precondition(week.runtime.seconds == 180)

        let mix = focusModeCounts(count: 8, minutes: 350)
        precondition(mix?.classic == 2 && mix?.extended == 6)
        precondition(focusModeCounts(count: 0, minutes: 0)?.classic == 0)
        precondition(focusModeCounts(count: 1, minutes: 40) == nil)
        print("Activity statistics checks passed.")
    }
}
