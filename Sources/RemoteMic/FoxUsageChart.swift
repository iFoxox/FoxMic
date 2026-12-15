import SwiftUI

struct FoxUsageChart: View {
    @ObservedObject var settings: AppSettings
    @State private var period = 7
    @State private var voice = false
    @State private var hovered: Date?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private func amount(_ day: UsageStatisticsBucket) -> Double {
        voice ? day.statistics.voiceDuration : Double(day.statistics.buttonPressCount)
    }

    var body: some View {
        let days = settings.dailyUsageStatistics(days: period)
        let top = days.map(amount).max() ?? 0
        let selected = days.first { $0.startDate == hovered } ?? days.last
        VStack(spacing: 15) {
            HStack {
                Text("fox.trend").font(.system(size: 17, weight: .semibold))
                if let selected {
                    Text(selected.startDate, format: .dateTime.month(.defaultDigits).day())
                        .foregroundStyle(.secondary)
                    HStack(spacing: 3) {
                        Text(amount(selected), format: .number.precision(.fractionLength(0...1)))
                        Text(voice ? "fox.second" : "statistics.metric.count_unit")
                    }.monospacedDigit().foregroundStyle(FoxStyle.accent)
                }
                Spacer()
                Picker("", selection: $voice) {
                    Text("statistics.metric.button_count").tag(false)
                    Text("statistics.metric.voice_duration").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Picker("", selection: $period) {
                    Text("fox.week").tag(7)
                    Text("fox.month").tag(30)
                }.labelsHidden().fixedSize()
            }
            ZStack {
                VStack(spacing: 0) {
                    Divider()
                    Spacer()
                    Divider()
                    Spacer()
                    Divider()
                }.padding(.bottom, 21)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(days) { day in
                        let highlight = selected?.id == day.id
                        VStack(spacing: 8) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 5)
                                .fill(FoxStyle.orange.opacity(highlight ? 1 : 0.46))
                                .frame(maxWidth: period == 7 ? 32 : 13)
                                .frame(height: max(2, 120 * amount(day) / max(1, top)))
                            Text(day.startDate, format: .dateTime.day())
                                .font(.caption).foregroundStyle(.secondary).frame(height: 13)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        .onHover { inside in
                            if inside { hovered = day.id } else if hovered == day.id { hovered = nil }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(day.id, style: .date))
                        .accessibilityValue(Text(amount(day), format: .number))
                    }
                }
                .animation(reduced ? nil : .easeOut(duration: 0.25), value: voice)
                .animation(reduced ? nil : .easeOut(duration: 0.25), value: period)
            }.frame(height: 141)
        }.foxPanel()
    }
}
