import SwiftUI
import Charts

struct DailyRhythmCard: View {
    let entities: [LocalEntity]
    let childID: Int
    let period: ChartPeriod
    @State private var selected: RhythmDay?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 32
    @ScaledMetric(relativeTo: .caption2) private var hourLabelHeight: CGFloat = 14

    private var rows: [RhythmDay] {
        DailyRhythmAggregator().days(entities, childID: childID, period: period)
    }

    var body: some View {
        let days = rows
        BBCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(DailyRhythmPreferences.text("Daily rhythm"), systemImage: "clock").font(.headline)
                if days.allSatisfy({ $0.sleeps.isEmpty && $0.feedings.isEmpty }) {
                    ContentUnavailableView(DailyRhythmPreferences.text("No sleep or feedings logged"), systemImage: "chart.bar.xaxis")
                } else {
                    chart(days)
                    legendLayout {
                        Label("Sleep", systemImage: "rectangle.fill")
                            .foregroundStyle(BBColor.sleep)
                            .accessibilityHidden(true)
                        Label("Feedings", systemImage: "circle.fill")
                            .foregroundStyle(BBColor.feeding)
                            .accessibilityHidden(true)
                    }
                    .font(.caption)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([String(localized: "Sleep"), String(localized: "Feedings")]
                        .formatted(.list(type: .and)))
                    Text(DailyRhythmPreferences.text("Local clock time. Sleep is split at midnight and clock changes; feedings mark their start."))
                        .font(.caption).foregroundStyle(.secondary)
                    Menu(DailyRhythmPreferences.text("Show daily details"), systemImage: "list.bullet") {
                        ForEach(days.reversed()) { day in
                            Button(day.day.formatted(date: .abbreviated, time: .omitted)) { selected = day }
                                .accessibilityIdentifier(day.id == days.last?.id ? "rhythm-today" : "rhythm-day-\(day.axisID)")
                        }
                    }
                    .menuOrder(.fixed)
                    .font(.subheadline)
                    .accessibilityIdentifier("rhythm-details")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("daily-rhythm")
        .onChange(of: childID) { _, _ in selected = nil }
        .onChange(of: period) { _, _ in selected = nil }
        .sheet(item: $selected) { day in details(day) }
    }

    private var legendLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 16))
    }

    private func dayLabel(_ day: RhythmDay) -> String {
        day.day.formatted(.dateTime.day().month(.twoDigits))
    }

    private func chart(_ days: [RhythmDay]) -> some View {
        let dates = days.map(dayLabel)

        return HStack(alignment: .top, spacing: 8) {
            // Match the plot's equal-height rows without relying on Charts' axis label placement.
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(dates.reversed(), id: \.self) { date in
                    Text(date)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(height: rowHeight)
                }
            }
            .accessibilityHidden(true)
            plot(days, dates: dates)
        }
    }

    private func plot(_ days: [RhythmDay], dates: [String]) -> some View {
        let hours = [0, 6, 12, 18, 24]
        let labelHours = typeSize.isAccessibilitySize ? [0, 12] : Array(hours.dropLast())

        return Chart {
            ForEach(days) { day in
                let date = dayLabel(day)
                ForEach(day.sleeps) { sleep in
                    RectangleMark(xStart: .value("Time", sleep.startHour), xEnd: .value("Time", sleep.endHour),
                                  y: .value("Day", date), height: .ratio(0.55))
                        .foregroundStyle(BBColor.sleep)
                        .accessibilityLabel(String(localized: "Sleep"))
                        .accessibilityValue(interval(sleep))
                }
                ForEach(day.feedings) { feeding in
                    PointMark(x: .value("Time", feeding.hour), y: .value("Day", date))
                        .foregroundStyle(BBColor.feeding)
                        .symbolSize(28)
                        .accessibilityLabel(String(localized: "Feeding"))
                        .accessibilityValue(feeding.time.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: dates.reversed())
        .chartXAxis {
            AxisMarks(values: hours) {
                AxisGridLine()
            }
        }
        .chartYAxis {
            AxisMarks(preset: .aligned, position: .leading, values: dates) {
                AxisGridLine()
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { tap in
                                guard plot.contains(tap.location),
                                      let date: String = proxy.value(atY: tap.location.y - plot.minY),
                                      let index = dates.firstIndex(of: date) else { return }
                                selected = days[index]
                            })
                            .accessibilityHidden(true)
                        // Charts' custom tick text is hidden from VoiceOver. Place readable
                        // SwiftUI text at the corresponding grid lines below the plot.
                        ForEach(labelHours, id: \.self) { hour in
                            if let x = proxy.position(forX: Double(hour)) {
                                Text(String(format: "%02d:00", hour))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                    .offset(x: plot.minX + x, y: plot.maxY + 4)
                            }
                        }
                    }
                }
            }
        }
        .frame(height: CGFloat(days.count) * rowHeight)
        .accessibilityIdentifier("rhythm-chart")
        .padding(.bottom, hourLabelHeight + 4)
    }

    private func details(_ day: RhythmDay) -> some View {
        NavigationStack {
            List {
                Section("Sleep") {
                    if day.sleeps.isEmpty { Text("No sleep logged") }
                    ForEach(day.sleeps) { sleep in
                        VStack(alignment: .leading) {
                            Text(interval(sleep))
                            Text(EntityFormatting.spokenDuration(sleep.end.timeIntervalSince(sleep.start)))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Feedings") {
                    if day.feedings.isEmpty { Text("No feedings logged") }
                    ForEach(day.feedings) { feeding in
                        VStack(alignment: .leading) {
                            Text(feeding.time.formatted(date: .omitted, time: .shortened))
                            if let method = feeding.method { Text(method.label).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .navigationTitle(day.day.formatted(date: .abbreviated, time: .omitted))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { selected = nil } } }
        }
    }

    private func interval(_ sleep: RhythmSleep) -> String {
        sleep.start.formatted(date: .abbreviated, time: .shortened) + " – "
            + sleep.end.formatted(date: .abbreviated, time: .shortened)
    }
}
