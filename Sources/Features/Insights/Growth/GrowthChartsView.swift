import SwiftUI
import Charts

struct GrowthChartsView: View {
    let entities: [LocalEntity]
    let childID: Int
    let birthDate: Date?
    let dueDate: Date?
    @State private var period: GrowthPeriod = .all
    @State private var profile = GrowthProfile()
    @State private var reference: WHOGrowthReference?
    @AppStorage(GrowthWeightUnit.key) private var weightUnit: GrowthWeightUnit = .kilograms
    @AppStorage(GrowthLengthUnit.key) private var lengthUnit: GrowthLengthUnit = .centimeters

    var body: some View {
        let samples = GrowthCache.samples(entities)
        let units = GrowthUnits(weight: weightUnit, length: lengthUnit)
        let referenceBirth = profile.referenceBirthDate(birth: birthDate, due: dueDate)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(String(localized: "Growth"))
                NavigationLink {
                    GrowthSettingsView(profile: savedProfile)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(BBColor.brandAccent)
                }
                .accessibilityLabel("Growth settings")
            }
            BBSegmentedControl(selection: $period, options: GrowthPeriod.allCases, label: \.title,
                               spokenLabel: { String(localized: "Growth period: \($0.title)") })
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Growth period")
            ForEach(GrowthMetric.allCases) { metric in
                let series = GrowthSeries().samples(samples, childID: childID, metric: metric, period: period)
                let domain = GrowthSeries().xDomain(series, period: period)
                let curves = referenceBirth.flatMap { birth in
                    reference?.points(metric: metric, sex: profile.referenceSex, birth: birth,
                                      domain: domain, maximumPointsPerCurve: 120)
                } ?? []
                GrowthChartCard(metric: metric, samples: series, units: units,
                                domain: domain, reference: curves)
            }
            if profile.showWHO {
                Text(whoFootnote(referenceBirth: referenceBirth))
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
        .onAppear { profile = GrowthProfileStore.read(childID: childID) }
        // About 700 KB of tables: decoded off the main thread, and only once curves are wanted.
        .task(id: profile.showWHO) {
            guard profile.showWHO, reference == nil else { return }
            reference = await Task.detached(priority: .userInitiated) { WHOGrowthReference.load() }.value
        }
    }

    private func whoFootnote(referenceBirth: Date?) -> String {
        guard profile.referenceSex != .none else {
            return String(localized: "Choose a growth standard in Growth settings to show the WHO curves.")
        }
        let curves = String(localized: "Dashed lines: WHO percentiles 3, 15, 50, 85 and 97 (\(profile.referenceSex.label)).")
        let corrected = referenceBirth != nil && referenceBirth != birthDate
            ? " " + String(localized: "Ages count from the due date.") : ""
        return curves + corrected + " " + String(localized: "For reference only, not a diagnosis.")
    }

    private var savedProfile: Binding<GrowthProfile> {
        Binding(get: { profile }, set: {
            profile = $0
            GrowthProfileStore.write($0, childID: childID)
        })
    }
}

/// How growth values are labelled, and how WHO's kg and cm curves are converted to match them.
struct GrowthUnits {
    let weight: GrowthWeightUnit
    let length: GrowthLengthUnit

    func symbol(_ metric: GrowthMetric) -> String { metric == .weight ? weight.symbol : length.symbol }
    func reference(_ value: Double, metric: GrowthMetric) -> Double {
        metric == .weight ? weight.fromKilograms(value) : length.fromCentimeters(value)
    }
    func format(_ value: Double, metric: GrowthMetric) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(symbol(metric))"
    }
}

private struct GrowthChartCard: View {
    let metric: GrowthMetric
    let samples: [GrowthSample]
    let units: GrowthUnits
    let domain: ClosedRange<Date>
    let reference: [WHOGrowthReference.Point]

    var body: some View {
        BBCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    ActivityTile(kind: EntityKind(rawValue: metric.rawValue)!, size: 30, glyph: 17)
                    Text(metric.title).font(.headline)
                    Spacer(minLength: 8)
                    if let latest = samples.last {
                        Text(units.format(latest.value, metric: metric))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                if samples.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.bar.xaxis").font(.title2).foregroundStyle(.tertiary)
                        Text("No measurements in this period")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 168)
                } else {
                    GrowthPlot(metric: metric, samples: samples, units: units,
                               domain: domain, reference: reference)
                    NavigationLink {
                        GrowthDetailView(metric: metric, samples: samples, units: units,
                                         domain: domain, reference: reference)
                    } label: {
                        Label("View measurements", systemImage: "list.bullet")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(BBColor.brandAccent)
                    }
                    .accessibilityIdentifier("growth-details-\(metric.rawValue)")
                }
            }
        }
    }
}

private struct GrowthDetailView: View {
    let metric: GrowthMetric
    let samples: [GrowthSample]
    let units: GrowthUnits
    let domain: ClosedRange<Date>
    let reference: [WHOGrowthReference.Point]

    var body: some View {
        ScrollView {
            settingsPane {
                BBCard {
                    GrowthPlot(metric: metric, samples: samples, units: units,
                               domain: domain, reference: reference)
                }
                settingsSection(String(localized: "Recorded measurements")) {
                    settingsCard {
                        ForEach(Array(samples.reversed().enumerated()), id: \.element.id) { index, sample in
                            if index > 0 { settingsRowDivider }
                            HStack {
                                Text(sample.date.formatted(date: .abbreviated, time: .omitted))
                                Spacer()
                                Text(units.format(sample.value, metric: metric)).monospacedDigit()
                            }
                            .font(.callout)
                            .padding(.vertical, 13)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .background(BBColor.surface)
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GrowthPlot: View {
    let metric: GrowthMetric
    let samples: [GrowthSample]
    let units: GrowthUnits
    let domain: ClosedRange<Date>
    let reference: [WHOGrowthReference.Point]
    @State private var selectedDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(reference) { point in
                    LineMark(x: .value("Date", point.date),
                             y: .value(metric.title, units.reference(point.value, metric: metric)),
                             series: .value("Series", point.segment))
                        .foregroundStyle(BBColor.brand.opacity(point.percentile == 50 ? 0.6 : 0.3))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .accessibilityHidden(true)
                }
                ForEach(samples) { sample in
                    LineMark(x: .value("Date", sample.date), y: .value(metric.title, sample.value),
                             series: .value("Series", "measurements"))
                        .foregroundStyle(BBColor.brandAccent)
                        .accessibilityHidden(true)
                    PointMark(x: .value("Date", sample.date), y: .value(metric.title, sample.value))
                        .foregroundStyle(BBColor.brandAccent)
                        .symbolSize(40)
                        .accessibilityLabel(sample.date.formatted(date: .complete, time: .omitted))
                        .accessibilityValue(units.format(sample.value, metric: metric))
                }
                if let selected {
                    RuleMark(x: .value("Date", selected.date))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: GrowthSeries.yDomain(samples.map(\.value)
                + reference.map { units.reference($0.value, metric: metric) }))
            .chartYAxisLabel(units.symbol(metric))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        // Labels run right from their gridline, so one near the edge would be cut off.
                        if let date = value.as(Date.self), date <= lastLabelDate {
                            Text(date.formatted(domain.upperBound.timeIntervalSince(domain.lowerBound) > 365 * 86400
                                ? .dateTime.year().month(.abbreviated) : .dateTime.month(.abbreviated).day()))
                        }
                    }
                }
            }
            .chartXSelection(value: $selectedDate)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: 190)
            if let selected {
                Text("\(selected.date.formatted(date: .abbreviated, time: .omitted)): \(units.format(selected.value, metric: metric))")
                    .font(.caption).monospacedDigit()
            }
        }
    }

    private var lastLabelDate: Date {
        domain.upperBound.addingTimeInterval(-0.2 * domain.upperBound.timeIntervalSince(domain.lowerBound))
    }

    private var selected: GrowthSample? {
        guard let selectedDate else { return nil }
        return samples.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
}
