// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import SwiftUI

struct ActivityDashboard: View {
    let report: ActivityReport
    let refreshFailed: Bool
    @State var days = 7
    @State private var project = "all"
    @State private var agent = "all"
    @State var metric = "Focus"
    @State var tab = "Overview"
    @State var selectedDay = 29
    @State var selectedHour: Int?
    @State private var showFilters = false
    @State private var expandedFilter: String?
    @State private var showAllProjects = false
    @State private var showModels = false
    let coral = Color(red: 0.78, green: 0.34, blue: 0.24)
    let green = Color(red: 0.25, green: 0.52, blue: 0.42)
    private let agentColors: [Color] = [
        Color(red: 0.28, green: 0.53, blue: 0.47),
        Color(red: 0.77, green: 0.54, blue: 0.27),
        Color(red: 0.43, green: 0.47, blue: 0.66)
    ]
    private let agentNames = ["Codex", "Claude Code", "Antigravity"]
    var statistics: ActivityStatistics {
        ActivityStatistics(report: report, days: days, project: project, agent: agent)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 760
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 18 : 12) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Your activity").font(.system(size: wide ? 36 : 30, weight: .bold))
                        Spacer()
                        Menu {
                            Button { days = 1 } label: {
                                if days == 1 { Label("Today", systemImage: "checkmark") } else { Text("Today") }
                            }
                            Button { days = 7 } label: {
                                if days == 7 { Label("7 days", systemImage: "checkmark") } else { Text("7 days") }
                            }
                            Button { days = 30 } label: {
                                if days == 30 { Label("30 days", systemImage: "checkmark") } else { Text("30 days") }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(days == 1 ? "Today" : "\(days) days")
                                    .font(.system(size: 13, weight: .medium))
                                Image(systemName: "arrowtriangle.down.fill")
                                    .font(.system(size: 7))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.28)))
                        }
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .onChange(of: days) { _ in selectedDay = 29; selectedHour = nil }
                        let activeFilters = (project == "all" ? 0 : 1) + (agent == "all" ? 0 : 1)
                        Button {
                            showFilters.toggle()
                            if !showFilters { expandedFilter = nil }
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(activeFilters > 0 ? coral : .primary)
                                .frame(width: 32, height: 32)
                                .background(activeFilters > 0 ? coral.opacity(0.12) : Color.primary.opacity(0.04),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(activeFilters > 0 ? coral.opacity(0.45) : Color.secondary.opacity(0.28)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(activeFilters == 0 ? "Filters" : "Filters (\(activeFilters))")
                    }
                    if !showFilters && (project != "all" || agent != "all") {
                        activeFilters
                    }
                    if showFilters {
                        HStack(alignment: .top, spacing: 10) {
                            projectPicker
                            agentPicker
                        }.frame(maxWidth: wide ? 540 : .infinity, alignment: .leading)
                        if expandedFilter == "Project" {
                            filterOptions("Project", selection: $project, options: projectOptions)
                        } else if expandedFilter == "Agent" {
                            filterOptions("Agent", selection: $agent, options: agentOptions)
                        }
                        if project != "all" || agent != "all" {
                            HStack {
                                Spacer()
                                Button("Clear filters") {
                                    clearFilters()
                                    showFilters = false
                                }.font(.caption).buttonStyle(.link)
                            }
                        }
                    }
                    HStack(alignment: .bottom, spacing: 22) {
                        if !wide {
                            ForEach(["Overview", "Hours", "Projects"], id: \.self) { item in
                                let selected = tab == item
                                Button {
                                    tab = item
                                } label: {
                                    VStack(spacing: 9) {
                                        Text(item)
                                            .font(.system(size: 14, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? .primary : .secondary)
                                        Rectangle()
                                            .fill(selected ? coral : .clear)
                                            .frame(height: 2)
                                    }
                                    .fixedSize()
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                        Text(days == 1 ? statistics.shortDate(statistics.dates[29]) : statistics.shortDate(statistics.dates[30-days]) + " – " + statistics.shortDate(statistics.dates[29]))
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                            .padding(.bottom, wide ? 0 : 9)
                    }
                    .padding(.top, 10)
                    .overlay(alignment: .bottom) {
                        if !wide {
                            Rectangle().fill(Color.secondary.opacity(0.22)).frame(height: 1)
                        }
                    }
                    ForEach(report.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                    }
                    if refreshFailed {
                        Label("Unable to refresh. Showing the last report.", systemImage: "exclamationmark.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if wide {
                        HStack(alignment: .top, spacing: 18) {
                            focusCard(wide: true).frame(maxWidth: .infinity)
                            stats(wide: true).frame(width: min(320, geometry.size.width * 0.29))
                        }
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 18) {
                                hourCard
                                breaksCard
                            }.frame(maxWidth: .infinity)
                            projectCard.frame(maxWidth: .infinity)
                        }
                    } else if tab == "Overview" {
                        focusCard(wide: false)
                        stats(wide: false)
                        peakCard
                        breaksCard
                    } else if tab == "Hours" {
                        hourCard
                    } else {
                        projectCard
                    }
                }
                .padding(wide ? 26 : 18)
                .frame(maxWidth: 1260)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollIndicators(.hidden)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var activeFilters: some View {
        HStack(spacing: 6) {
            if project != "all" {
                removableFilter(title: "Project", value: project, name: statistics.projectLabel(project)) {
                    project = "all"
                }
            }
            if agent != "all" {
                removableFilter(title: "Agent", value: agent, name: agent) {
                    agent = "all"
                }
            }
            Spacer(minLength: 0)
            Button("Clear filters") {
                clearFilters()
            }.font(.caption).buttonStyle(.link)
        }
    }

    private func clearFilters() {
        project = "all"
        agent = "all"
        selectedHour = nil
        expandedFilter = nil
    }

    private func removableFilter(title: String, value: String, name: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                filterIcon(title, value: value)
                Text(name).font(.caption.weight(.medium)).lineLimit(1)
                Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.2)))
        }.buttonStyle(.plain).accessibilityLabel("Remove \(title.lowercased()) filter: \(name)")
    }

    private var projectOptions: [(String, String)] {
        [("all", "All projects")] + statistics.projects.map { ($0, statistics.projectLabel($0)) }
    }

    private var agentOptions: [(String, String)] {
        [("all", "All agents")] + agentNames.map { ($0, $0) }
    }

    private var projectPicker: some View {
        filterButton("Project", selection: project, options: projectOptions)
    }

    private var agentPicker: some View {
        filterButton("Agent", selection: agent, options: agentOptions)
    }

    private func agentIcon(_ name: String) -> NSImage? {
        let identifiers: [String: String] = [
            "Codex": "com.openai.codex",
            "Claude Code": "com.anthropic.claudefordesktop",
            "Antigravity": "com.google.antigravity-ide"
        ]
        if let id = identifiers[name], let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            if name == "Codex",
               let icon = NSImage(contentsOf: url.appendingPathComponent("Contents/Resources/icon-codex-light.png")) {
                return icon
            }
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if name == "Codex" {
            let localIcon = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".local/share/pomodoro/codex-agent-icon.png")
            return NSImage(contentsOf: localIcon)
        }
        return nil
    }

    @ViewBuilder private func filterIcon(_ title: String, value: String) -> some View {
        if title == "Agent", let icon = agentIcon(value) {
            Image(nsImage: icon).resizable().scaledToFit().frame(width: 21, height: 21)
        } else if title == "Project", value != "all", FileManager.default.fileExists(atPath: value) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: value))
                .resizable().scaledToFit().frame(width: 21, height: 21)
        } else {
            Image(systemName: title == "Project" ? "folder" : "terminal")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary).frame(width: 21, height: 21)
        }
    }

    private func filterButton(_ title: String, selection: String,
                              options: [(String, String)]) -> some View {
        let selected = options.first { $0.0 == selection }?.1 ?? "All"
        return Button {
            expandedFilter = expandedFilter == title ? nil : title
        } label: {
            HStack(spacing: 8) {
                filterIcon(title, value: selection)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption2).foregroundStyle(.secondary)
                    Text(selected).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 2)
                Image(systemName: expandedFilter == title ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 48)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                expandedFilter == title ? coral.opacity(0.7) : Color.secondary.opacity(0.18)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(selected)
        .frame(maxWidth: .infinity)
    }

    private func filterOptions(_ title: String, selection: Binding<String>,
                               options: [(String, String)]) -> some View {
        ScrollView {
            VStack(spacing: 3) {
                ForEach(options.indices, id: \.self) { index in
                    let (value, name) = options[index]
                    Button {
                        selection.wrappedValue = value
                        expandedFilter = nil
                        showFilters = false
                        selectedHour = nil
                    } label: {
                        HStack(spacing: 10) {
                            filterIcon(title, value: value)
                            Text(name).font(.subheadline).lineLimit(1)
                            Spacer()
                            if selection.wrappedValue == value {
                                Image(systemName: "checkmark").font(.caption.weight(.semibold))
                                    .foregroundStyle(coral)
                            }
                        }.padding(.horizontal, 10).frame(height: 34)
                            .background(selection.wrappedValue == value ? coral.opacity(0.10) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityLabel(name)
                }
            }.padding(5)
        }
        .frame(height: min(210, CGFloat(options.count * 37 + 10)))
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.18)))
    }

    func panel<Content: View>(padding: CGFloat = 18, spacing: CGFloat = 14,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.14)))
    }

    private var breaksCard: some View {
        let rows = Array(statistics.daily.suffix(days))
        let totalBreakCount = rows.reduce(0) { $0 + $1.breakCount }
        let totalBreakDuration = rows.reduce(0) { $0 + $1.breakTotalMinutes }
        let totalBreakMinutes = rows.reduce(0) { $0 + $1.breakMinutes }
        let avgBreakText = totalBreakCount > 0
            ? "\(Int((Double(totalBreakDuration) / Double(totalBreakCount)).rounded()))m"
            : "—"
        let breakHits = report.breakInterruptions ?? 0
        let showCard = totalBreakCount > 0 || totalBreakMinutes > 0 || (days == 1 && breakHits > 0)
        return Group {
            if showCard {
                panel(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Breaks").font(.title2.weight(.semibold))
                        Text("Rest duration and interruptions").font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        breakMetricBox(label: "Breaks", value: "\(totalBreakCount)")
                        breakMetricBox(label: "Avg break", value: avgBreakText)
                        breakMetricBox(label: "Worked in break", value: "\(totalBreakMinutes)m")
                    }
                    Divider()
                    let isToday = days == 1
                    let periodLabel = days == 7 ? "last 7 days" : "last 30 days"
                    let hasWork = isToday ? breakHits > 0 : totalBreakMinutes > 0
                    let emoji = hasWork ? "😢" : "☕"
                    let title = isToday
                        ? (breakHits > 0 ? "You worked during \(breakHits) break\(breakHits == 1 ? "" : "s") today" : "You respected every break today")
                        : (totalBreakMinutes > 0
                           ? "\(statistics.duration(Double(totalBreakMinutes * 60))) worked during breaks (\(periodLabel))"
                           : "Avg break · \(avgBreakText) (\(periodLabel))")
                    let detail = hasWork
                        ? "Pomodoro is about clearing your mind so you can focus on what really matters."
                        : "Nice balance between focus and rest."
                    HStack(alignment: .center, spacing: 12) {
                        Text(emoji).font(.system(size: 32))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.subheadline.weight(.semibold))
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func breakMetricBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var projectCard: some View {
        let interactions = statistics.prompts
        let groups = Dictionary(grouping: interactions, by: \.project)
        let ranked = groups.keys.sorted {
            (groups[$0]?.count ?? 0) > (groups[$1]?.count ?? 0)
        }
        let gitProjects = Set(report.gitProjects ?? [])
        return VStack(spacing: 14) {
            panel {
                HStack {
                    Text("Projects").font(.title2.weight(.semibold))
                    Spacer()
                    if project != "all" {
                        Button {
                            project = "all"
                        } label: {
                            Label("All projects", systemImage: "chevron.left")
                        }.buttonStyle(.link)
                    }
                }
                Text("Interactions by project" + (ranked.isEmpty ? "" : " · \(ranked.count) \(ranked.count == 1 ? "project" : "projects") total"))
                    .font(.subheadline).foregroundStyle(.secondary)
                if ranked.isEmpty {
                    Text("No interactions in this period.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(ranked.prefix(showAllProjects ? ranked.count : 6)), id: \.self) { path in
                    let count = groups[path]?.count ?? 0
                    Button {
                        project = project == path ? "all" : path
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Group {
                                    if gitProjects.contains(path) {
                                        GitBranchIcon()
                                            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
                                    } else {
                                        Image(systemName: "folder")
                                            .font(.system(size: 11.5, weight: .light))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 13, height: 13)
                                Text(statistics.projectLabel(path)).font(.subheadline.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
                            }
                            GeometryReader { geometry in
                                RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.1))
                                    .overlay(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 3).fill(coral)
                                            .frame(width: geometry.size.width * CGFloat(count) / CGFloat(max(1, interactions.count)))
                                    }
                            }.frame(height: 5)
                        }.padding(.vertical, 3)
                    }.buttonStyle(.plain).help(path)
                }
                if ranked.count > 6 {
                    Button(showAllProjects ? "Show fewer projects" : "Show all \(ranked.count) projects →") {
                        showAllProjects.toggle()
                    }.font(.subheadline.weight(.medium)).foregroundStyle(coral).buttonStyle(.plain)
                }
            }
            panel(spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(showModels ? "Models" : "Agents").font(.title2.weight(.semibold))
                        Text(showModels ? "Recorded turns by model" : "Interactions by agent")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    usageTab("Agents", selected: !showModels) { showModels = false }
                    usageTab("Models", selected: showModels) { showModels = true }
                }
                if agent != "all" {
                    Button {
                        agent = "all"
                    } label: {
                        Label("All agents", systemImage: "chevron.left")
                    }
                    .buttonStyle(.link)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if showModels {
                    modelsRanking
                } else {
                    agentsRanking
                }
            }
            languagesCard
        }
    }

    private func usageTab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Text(title).font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                Rectangle().fill(selected ? coral : .clear).frame(height: 2)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var agentsRanking: some View {
        let agents = Dictionary(grouping: statistics.prompts, by: \.agent)
        let maxAgentCount = max(1, agentNames.map { agents[$0]?.count ?? 0 }.max() ?? 1)
        let sortedAgents = Array(agentNames.enumerated()).sorted {
            (agents[$0.element]?.count ?? 0) > (agents[$1.element]?.count ?? 0)
        }
        return VStack(spacing: 8) {
            ForEach(sortedAgents, id: \.offset) { index, name in
                let count = agents[name]?.count ?? 0
                let fraction = CGFloat(count) / CGFloat(maxAgentCount)
                Button {
                    agent = agent == name ? "all" : name
                } label: {
                    HStack(spacing: 10) {
                        Circle().fill(agentColors[index]).frame(width: 8, height: 8)
                        filterIcon("Agent", value: name)
                        Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 8)
                        GeometryReader { geometry in
                            Capsule().fill(Color.secondary.opacity(0.16))
                                .overlay(alignment: .leading) {
                                    if count > 0 {
                                        Capsule().fill(agentColors[index])
                                            .frame(width: max(4, geometry.size.width * fraction))
                                    }
                                }
                        }.frame(width: 96, height: 6)
                        Text("\(count)").font(.subheadline.weight(.medium)).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(agent == name ? agentColors[index].opacity(0.14) : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain)
            }
        }
    }

    private var modelsRanking: some View {
        let groups = Dictionary(grouping: statistics.modelInteractions, by: \.model)
        let ranked = groups.keys.sorted {
            let left = groups[$0]?.count ?? 0
            let right = groups[$1]?.count ?? 0
            return left == right ? $0 < $1 : left > right
        }
        let maximum = max(1, ranked.first.flatMap { groups[$0]?.count } ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            Divider()
            if ranked.isEmpty {
                Text("No model activity recorded for this period.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(ranked, id: \.self) { model in
                let turns = groups[model] ?? []
                let efforts = Set(turns.map(\.effort))
                modelRow(model, count: turns.count, maximum: maximum,
                         effort: efforts.count == 1 ? turns.first?.effort : nil)
            }
        }
    }

    private func modelRow(_ name: String, count: Int, maximum: Int, effort: String?) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                if let effort {
                    Text(effort).font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(coral.opacity(0.12), in: Capsule())
                }
            }
            .frame(width: 150, alignment: .leading)
            .help(name)
            GeometryReader { geometry in
                Capsule().fill(Color.secondary.opacity(0.16))
                    .overlay(alignment: .leading) {
                        Capsule().fill(coral)
                            .frame(width: geometry.size.width * CGFloat(count) / CGFloat(maximum))
                    }
            }
            .frame(height: 6)
            Text("\(count)").font(.subheadline).monospacedDigit()
                .foregroundStyle(.secondary).frame(minWidth: 32, alignment: .trailing)
        }
    }

    private var languagesCard: some View {
        let allEvents = report.languages ?? []
        let startKey = dateString(statistics.dates[30 - days])
        let endKey = dateString(statistics.dates[29])
        let matchesProject: (ActivityReport.LanguageEvent) -> Bool = { project == "all" || $0.project == project }
        let currentEvents = allEvents.filter { matchesProject($0) && $0.day >= startKey && $0.day <= endKey }
        let priorLanguages = Set(allEvents.filter { matchesProject($0) && $0.day < startKey }.map(\.language))
        let grouped = Dictionary(grouping: currentEvents, by: \.language)
            .mapValues { $0.reduce(0) { $0 + $1.count } }
        let ranked = grouped.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
        let total = max(1, ranked.reduce(0) { $0 + $1.value })
        let palette: [Color] = [coral, green, Color(red: 0.85, green: 0.71, blue: 0.29),
                                Color(red: 0.43, green: 0.47, blue: 0.66), Color(red: 0.77, green: 0.54, blue: 0.27)]
        return Group {
            if !ranked.isEmpty {
                panel(spacing: 12) {
                    Text("Languages").font(.title2.weight(.semibold))
                    Text("Files changed by language").font(.subheadline).foregroundStyle(.secondary)
                    languageStack(ranked: Array(ranked.prefix(5)), total: total, palette: palette)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(Array(ranked.prefix(6).enumerated()), id: \.offset) { index, item in
                            languageChip(
                                name: item.key,
                                count: item.value,
                                total: total,
                                color: palette[index % palette.count],
                                isNew: days < 30 && !priorLanguages.contains(item.key)
                            )
                        }
                    }
                }
            }
        }
    }

    private func languageStack(ranked: [(key: String, value: Int)], total: Int, palette: [Color]) -> some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 1.5
            let totalSpacing = CGFloat(max(0, ranked.count - 1)) * spacing
            let available = max(0, geometry.size.width - totalSpacing)
            HStack(spacing: spacing) {
                ForEach(Array(ranked.enumerated()), id: \.offset) { index, item in
                    let barWidth = max(3, available * CGFloat(item.value) / CGFloat(total))
                    Rectangle()
                        .fill(palette[index % palette.count])
                        .frame(width: barWidth)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(Capsule())
        }
        .frame(height: 10)
        .padding(.vertical, 2)
    }

    private func languageChip(name: String, count: Int, total: Int, color: Color, isNew: Bool) -> some View {
        let pct = Int((Double(count) / Double(total) * 100).rounded())
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(.caption.weight(.medium)).lineLimit(1)
            if isNew {
                Text("NEW")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(green)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(green.opacity(0.16), in: Capsule())
            }
            Spacer(minLength: 2)
            Text("\(pct)%").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private struct GitBranchIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let r = min(w, h) * 0.14
        var p = Path()
        // Top-left node
        p.addEllipse(in: CGRect(x: w * 0.22 - r, y: h * 0.20 - r, width: r * 2, height: r * 2))
        // Bottom-left node
        p.addEllipse(in: CGRect(x: w * 0.22 - r, y: h * 0.80 - r, width: r * 2, height: r * 2))
        // Top-right node
        p.addEllipse(in: CGRect(x: w * 0.78 - r, y: h * 0.26 - r, width: r * 2, height: r * 2))
        // Vertical trunk
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.20 + r))
        p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.80 - r))
        // Curved branch
        p.move(to: CGPoint(x: w * 0.78, y: h * 0.26 + r))
        p.addCurve(to: CGPoint(x: w * 0.22, y: h * 0.70),
                   control1: CGPoint(x: w * 0.78, y: h * 0.56),
                   control2: CGPoint(x: w * 0.22, y: h * 0.48))
        return p
    }
}
