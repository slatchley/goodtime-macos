// SPDX-License-Identifier: GPL-3.0-or-later
import Charts
import SwiftUI

struct HistoryChart: View {
    let stats: FocusStatistics
    let countSessions: Bool
    let mint: Color
    @State private var period = HistoryPeriod.weeks
    @State private var offset = 0
    @State private var hover: Int?

    var body: some View {
        let points = stats.history(period, offset: offset)
        let values = points.map { countSessions ? $0.total.sessions : $0.total.minutes }
        let peak = values.max() ?? 0
        let scale = !countSessions && peak >= 180 ? 60 : 1
        let step = max(1, Int(ceil(Double(peak) / Double(5 * scale)))) * scale
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("History").font(.headline).foregroundStyle(mint)
                if peak == 0 {
                    Text("No focus sessions in this period").foregroundStyle(.secondary)
                } else {
                    Text(points[0].date.formatted(.dateTime.month(.abbreviated).year()) + " – " +
                         points[points.count - 1].date.formatted(.dateTime.month(.abbreviated).year()))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { offset += points.count } label: { Image(systemName: "chevron.left") }
                    .disabled((stats.daily.keys.min() ?? stats.today) >= points[0].date)
                    .help("Previous periods")
                Button { offset = max(0, offset - points.count) } label: { Image(systemName: "chevron.right") }
                    .disabled(offset == 0)
                    .help("Next periods")
                Picker("Group by", selection: $period) {
                    ForEach(HistoryPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 128)
            }
            Chart {
                ForEach(points.indices, id: \.self) { index in
                    let x = PlottableValue.value("Period", index)
                    let y = PlottableValue.value(countSessions ? "Sessions" : "Minutes", values[index])
                    AreaMark(x: x, y: y).foregroundStyle(mint.opacity(0.2))
                    LineMark(x: x, y: y).lineStyle(StrokeStyle(lineWidth: 2.5)).foregroundStyle(mint)
                    PointMark(x: x, y: y).foregroundStyle(mint).symbolSize(hover == index ? 90 : 38)
                        .accessibilityLabel(detail(points[index].date, value: values[index]))
                }
                if let hover {
                    RuleMark(x: .value("Selected", hover)).foregroundStyle(mint.opacity(0.5))
                        .lineStyle(StrokeStyle(dash: [4, 3]))
                }
            }
            .chartXScale(domain: 0...(points.count - 1), range: .plotDimension(startPadding: 25, endPadding: 25))
            .chartYScale(domain: 0...(step * 5))
            .chartYAxis {
                AxisMarks(position: .leading, values: Array(stride(from: 0, through: step * 5, by: step))) { axis in
                    AxisGridLine(stroke: StrokeStyle(dash: [4, 4]))
                    if let value = axis.as(Int.self) {
                        AxisValueLabel {
                            Text(countSessions ? "\(value)" : scale == 60 ? "\(value / 60)h" : "\(value)m")
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: Array(points.indices)) { axis in
                    if let index = axis.as(Int.self) {
                        AxisValueLabel(anchor: .top) { Text(label(points[index].date)).font(.caption) }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let frame = geometry[proxy.plotAreaFrame]
                    if let hover, let x = proxy.position(forX: hover) {
                        Text(detail(points[hover].date, value: values[hover]))
                            .font(.callout.weight(.medium)).monospacedDigit()
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .shadow(color: .black.opacity(0.12), radius: 4)
                            .position(x: frame.minX + min(max(120, x), frame.width - 120), y: frame.minY + 16)
                            .allowsHitTesting(false)
                    }
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase, frame.contains(point),
                                  let x: Double = proxy.value(atX: point.x - frame.minX) else {
                                hover = nil
                                return
                            }
                            hover = min(points.count - 1, max(0, Int(x.rounded())))
                        }
                }
            }
            .frame(height: 210)
        }
        .onChange(of: period) { _ in offset = 0 }
        .onChange(of: stats.projects.keys.sorted()) { _ in offset = 0 }
    }

    private func label(_ date: Date) -> String {
        switch period {
        case .days, .weeks: return date.formatted(.dateTime.month(.abbreviated).day())
        case .months: return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        case .years: return date.formatted(.dateTime.year())
        }
    }

    private func detail(_ date: Date, value: Int) -> String {
        let start = date.formatted(date: .abbreviated, time: .omitted)
        let title = period == .weeks ? "Week of \(start)" : period == .days ? start : label(date)
        return "\(title) · " + (countSessions ? (value == 1 ? "1 session" : "\(value) sessions") : value.focusDuration)
    }
}
