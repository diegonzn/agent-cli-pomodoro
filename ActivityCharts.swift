// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

extension ActivityDashboard {
    func focusCard(wide: Bool) -> some View {
        let rows = Array(statistics.daily.suffix(days))
        let total = rows.reduce(0) { $0 + $1.focus }
        let count = rows.reduce(0) { $0 + $1.count }
        let totalBreakMinutes = rows.reduce(0) { $0 + $1.breakMinutes }
        let totalBreakCount = rows.reduce(0) { $0 + $1.breakCount }
        let totalBreakDuration = rows.reduce(0) { $0 + $1.breakTotalMinutes }
        let hasBreakWork = metric == "Focus" && rows.contains { $0.breakMinutes > 0 }
        let unripeTomato = Color(red: 0.85, green: 0.71, blue: 0.29)
        let maximum = max(1, rows.map { metric == "Focus" ? ($0.focus + $0.breakMinutes) : $0.prompts }.max() ?? 0)
        let selected = statistics.daily[selectedDay]
        let avgBreakPart = totalBreakCount > 0 ? " · \(Int((Double(totalBreakDuration) / Double(totalBreakCount)).rounded()))m avg break" : ""
        let breakWorkPart = totalBreakMinutes > 0 ? " · \(statistics.duration(Double(totalBreakMinutes * 60))) worked during breaks" : ""
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Focus time · all projects").font(.subheadline.weight(.medium))
                Spacer()
                ZStack(alignment: .top) {
                    Circle().fill(coral.opacity(0.14)).frame(width: 38, height: 38)
                    Circle().fill(coral).frame(width: 23, height: 23).offset(y: 9)
                    Image(systemName: "leaf.fill").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(green).rotationEffect(.degrees(-30)).offset(x: 2, y: 4)
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white).offset(y: 14)
                }.accessibilityHidden(true)
            }
            Text(statistics.duration(Double(total * 60))).font(.system(size: wide ? 43 : 38, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("\(count) completed pomodoros\(avgBreakPart)\(breakWorkPart)").foregroundStyle(.secondary).font(.subheadline)
            if days == 1 {
                if let mix = focusModeCounts(count: count, minutes: total) {
                    HStack(spacing: 8) {
                        modeSummary(minutes: 25, count: mix.classic)
                        modeSummary(minutes: 50, count: mix.extended)
                    }
                } else {
                    Text("Mode breakdown unavailable").font(.caption).foregroundStyle(.secondary)
                }
                todayChart(wide: wide)
            } else {
                HStack {
                    Text("Daily activity").font(.headline)
                    Spacer()
                    Picker("Metric", selection: $metric) {
                        Text("Focus").tag("Focus"); Text("Prompts").tag("Prompts")
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 145)
                }
                chartSelection(
                    title: statistics.shortDate(selected.date),
                    value: metric == "Focus" ? statistics.duration(Double(selected.focus * 60)) : "\(selected.prompts)",
                    unit: metric == "Focus" ? "focus" : "interactions",
                    detail: metric == "Focus"
                        ? "\(selected.prompts) interactions" + (selected.breakMinutes > 0 ? " · \(selected.breakMinutes)m break work" : "")
                        : statistics.duration(Double(selected.focus * 60)) + " focus"
                )
                VStack(spacing: 4) {
                    HStack(alignment: .bottom, spacing: days == 30 ? 2 : 3) {
                        ForEach(rows) { row in
                            let focusValue = metric == "Focus" ? row.focus : row.prompts
                            let breakValue = metric == "Focus" ? row.breakMinutes : 0
                            let totalValue = focusValue + breakValue
                            let barHeight = max(2, CGFloat(totalValue) / CGFloat(maximum) * (wide ? 135 : 92))
                            let breakHeight = totalValue > 0 && breakValue > 0 ? max(2, barHeight * CGFloat(breakValue) / CGFloat(totalValue)) : 0
                            Button {
                                selectedDay = row.id
                            } label: {
                                VStack(spacing: 6) {
                                    Spacer(minLength: 0)
                                    VStack(spacing: 0) {
                                        if breakHeight > 0 {
                                            Rectangle().fill(unripeTomato).frame(height: breakHeight)
                                        }
                                        Rectangle()
                                            .fill(selectedDay == row.id ? coral : coral.opacity(0.37))
                                    }
                                    .frame(height: barHeight)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    if days == 7 {
                                        Text("\(statistics.calendar.component(.day, from: row.date))")
                                            .font(.caption2.weight(selectedDay == row.id ? .semibold : .regular))
                                            .foregroundStyle(selectedDay == row.id ? coral : Color.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: (wide ? 155 : 112) - (days == 30 ? 14 : 0))
                                .background(selectedDay == row.id ? coral.opacity(0.10) : .clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .help(metric == "Focus"
                                      ? "\(statistics.shortDate(row.date)) · \(statistics.duration(Double(row.focus * 60))) focus" + (row.breakMinutes > 0 ? " · \(row.breakMinutes)m worked during break" : "")
                                      : "\(statistics.shortDate(row.date)) · \(row.prompts) interactions")
                                .accessibilityLabel("\(statistics.shortDate(row.date)), \(focusValue) \(metric == "Focus" ? "focus minutes" : "interactions")")
                        }
                    }
                    if days == 30 {
                        monthAxis(rows: rows)
                    }
                    if hasBreakWork {
                        HStack(spacing: 14) {
                            Label { Text("Focus").font(.caption2).foregroundStyle(.secondary) } icon: {
                                RoundedRectangle(cornerRadius: 2).fill(coral.opacity(0.5)).frame(width: 9, height: 9)
                            }
                            Label { Text("Worked during break").font(.caption2).foregroundStyle(.secondary) } icon: {
                                RoundedRectangle(cornerRadius: 2).fill(unripeTomato).frame(width: 9, height: 9)
                            }
                            Spacer()
                        }.padding(.top, 4)
                    }
                }
            }
        }
        .padding(wide ? 20 : 15).frame(maxWidth: .infinity, alignment: .leading)
        .background(coral.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(coral.opacity(0.23)))
    }

    private func monthAxis(rows: [ActivityStatistics.Day]) -> some View {
        GeometryReader { geometry in
            ForEach([0, 7, 14, 21, 29], id: \.self) { index in
                let row = rows[index]
                let center = (CGFloat(index) + 0.5) / 30 * geometry.size.width
                Text(statistics.shortDate(row.date))
                    .font(.caption2.weight(selectedDay == row.id ? .semibold : .regular))
                    .foregroundStyle(selectedDay == row.id ? coral : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: min(max(20, center), geometry.size.width - 20), y: 7)
            }
        }.frame(height: 14)
    }

    private func modeSummary(minutes: Int, count: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(minutes) min")
                    .font(.subheadline.weight(.medium))
                Text(count == 1 ? "session" : "sessions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text("\(count)")
                .font(.system(size: 35, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 11)
        .frame(height: 61)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75),
                    in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(count) \(minutes)-minute pomodoros")
    }

    private func todayChart(wide: Bool) -> some View {
        let values = statistics.hours
        let first = ((statistics.calendar.component(.weekday, from: statistics.dates[29]) + 5) % 7) * 12
        let range = first..<(first + 12)
        let peak = range.max(by: { values[$0] < values[$1] }) ?? first
        let selection = selectedHour.flatMap { range.contains($0) && values[$0] > 0 ? $0 : nil } ?? peak
        let maximum = max(1, values[peak])
        return VStack(alignment: .leading, spacing: 10) {
            Text("Today's interactions").font(.headline)
            chartSelection(title: values[selection] > 0 ? statistics.hourLabel(selection) : "No interactions yet",
                           value: "\(values[selection])",
                           unit: "interactions", detail: nil)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(range), id: \.self) { index in
                    Button {
                        selectedHour = index
                    } label: {
                        VStack(spacing: 6) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(values[index] == 0 ? Color.secondary.opacity(0.18)
                                      : selection == index ? coral : coral.opacity(0.37))
                                .frame(height: max(2, CGFloat(values[index]) / CGFloat(maximum) * (wide ? 135 : 92)))
                            Text(index % 2 == 0 ? String(format: "%02d", (index % 12) * 2) : " ")
                                .font(.caption2.weight(selection == index && values[index] > 0 ? .semibold : .regular))
                                .foregroundStyle(selection == index && values[index] > 0 ? coral : Color.secondary)
                        }.frame(maxWidth: .infinity).frame(height: wide ? 155 : 112)
                            .background(selection == index && values[index] > 0 ? coral.opacity(0.10) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .disabled(values[index] == 0)
                        .accessibilityLabel("\(statistics.hourLabel(index)), \(values[index]) interactions")
                }
            }
        }
    }

    private func chartSelection(title: String, value: String, unit: String, detail: String?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let detail {
                    Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(value).font(.title3.weight(.bold)).foregroundStyle(coral).monospacedDigit()
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(coral.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(coral.opacity(0.18)))
        .accessibilityElement(children: .combine)
    }

    func stats(wide: Bool) -> some View {
        let run = statistics.runtime
        return VStack(spacing: 10) {
            stat("Interactions", "\(statistics.prompts.count)", "\(Set(statistics.prompts.map(\.session)).count) active sessions")
            if wide {
                stat("Codex runtime", run.available ? statistics.duration(run.seconds) : "—", "Completed Codex turns")
                stat("Peak parallel", run.available ? "\(run.peak)" : "—", "Codex sessions")
            } else {
                HStack(spacing: 10) {
                    compactStat("Codex runtime", run.available ? statistics.duration(run.seconds) : "—", "Completed turns")
                    compactStat("Peak parallel", run.available ? "\(run.peak)" : "—", "Codex sessions")
                }
            }
        }
    }

    private func compactStat(_ label: String, _ value: String, _ detail: String) -> some View {
        panel(padding: 12, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func stat(_ label: String, _ value: String, _ detail: String) -> some View {
        panel {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.subheadline.weight(.medium))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(value).font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
            }
        }
    }

    var peakCard: some View {
        let values = statistics.hours
        let maximum = values.max() ?? 0
        let index = values.firstIndex(of: maximum) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your busiest hours").font(.headline)
                Spacer()
                Button("View hours") {
                    selectedHour = nil
                    tab = "Hours"
                }.buttonStyle(.link)
            }
            Button {
                selectedHour = nil
                tab = "Hours"
            } label: {
                hourInsight(title: maximum > 0 ? statistics.hourLabel(index) : "No interactions yet",
                            count: maximum, selected: false)
            }.buttonStyle(.plain)
        }
    }

    private func hourInsight(title: String, count: Int, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: selected ? "clock" : "chart.line.uptrend.xyaxis")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(green)
                .frame(width: 40, height: 40)
                .background(green.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text("\(count) interactions in this window")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            if selected {
                Text("\(count)").font(.title2.weight(.bold)).monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            } else {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(green.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(green.opacity(0.20)))
        .contentShape(Rectangle())
    }

    var hourCard: some View {
        let values = statistics.hours
        let maximum = values.max() ?? 0
        let peakIndex = values.firstIndex(of: maximum) ?? 0
        let activeSelection = selectedHour.flatMap { values[$0] > 0 ? $0 : nil }
        let selection = activeSelection ?? peakIndex
        return panel {
            Text("Busiest hours").font(.title2.weight(.semibold))
            Text("Interactions in 2-hour windows").font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Text(activeSelection == nil ? "Busiest window" : "Selected window")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button("Show peak") { selectedHour = nil }.buttonStyle(.link)
                    .disabled(activeSelection == nil)
            }.frame(height: 22)
            hourInsight(title: maximum > 0
                        ? statistics.hourLabel(selection) : "No interactions yet",
                        count: values[selection], selected: true)
            let rowOrder: [(day: Int, label: String)] = days == 1
                ? [statistics.dates[29]].map { date in
                    let weekday = (statistics.calendar.component(.weekday, from: date) + 5) % 7
                    let dayNum = statistics.calendar.component(.day, from: date)
                    return (weekday, "\(statistics.weekdays[weekday]) \(dayNum)")
                }
                : days == 7
                    ? Array(statistics.dates.suffix(7)).map { date in
                        let weekday = (statistics.calendar.component(.weekday, from: date) + 5) % 7
                        let dayNum = statistics.calendar.component(.day, from: date)
                        return (weekday, "\(statistics.weekdays[weekday]) \(dayNum)")
                    }
                    : (0..<7).map { ($0, statistics.weekdays[$0]) }
            HStack(spacing: 4) {
                Text("").frame(width: days == 30 ? 30 : 48)
                ForEach(0..<6) { i in
                    Text(String(format: "%02d:00", i * 4)).font(.caption2)
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(rowOrder, id: \.day) { row in
                let day = row.day
                HStack(spacing: 4) {
                    Text(row.label).font(.caption).foregroundStyle(.secondary).frame(width: days == 30 ? 30 : 48, alignment: .leading)
                    ForEach(0..<12) { hour in
                        let index = day * 12 + hour
                        Button {
                            selectedHour = index
                        } label: {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(values[index] == 0 ? Color.secondary.opacity(0.09) : coral.opacity(0.18 + 0.82 * Double(values[index]) / Double(max(1, maximum))))
                                .frame(height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selection == index && values[index] > 0 ? Color.primary : .clear, lineWidth: 1.5))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .disabled(values[index] == 0)
                            .help("\(statistics.hourLabel(index)) · \(values[index]) interactions")
                            .accessibilityLabel("\(statistics.hourLabel(index)), \(values[index]) interactions")
                    }
                }
            }
            HStack {
                Text(maximum > 0 ? "\(statistics.hourLabel(selection)) · \(values[selection]) interactions"
                     : "No interactions in this period")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Less").font(.caption2).foregroundStyle(.secondary)
                ForEach(0..<5) { index in
                    RoundedRectangle(cornerRadius: 2).fill(coral.opacity(Double(index) * 0.24 + 0.04))
                        .frame(width: 10, height: 10)
                }
                Text("More").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

}
