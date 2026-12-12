// SPDX-License-Identifier: GPL-3.0-or-later
import Charts
import SwiftUI

struct FocusChart: View {
    let minutes: [Int]

    var body: some View {
        HStack {
            Text("Focus minutes").font(.headline)
            Spacer()
            Text("Today  \(minutes.last ?? 0) min")
        }
        Chart(minutes.indices, id: \.self) { index in
            let day = Calendar.current.date(byAdding: .day, value: index + 1 - minutes.count, to: Date())!
            BarMark(x: .value("Day", day, unit: .day),
                    y: .value("Minutes", minutes[index]), width: .ratio(0.5))
                .foregroundStyle(Color.teal.opacity(index == minutes.count - 1 ? 1 : 0.6))
                .cornerRadius(5)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated)) }
        }
        .chartYScale(domain: 0...max(5, minutes.max() ?? 0))
        .frame(height: 96)
    }
}

#Preview {
    VStack {
        FocusChart(minutes: [20, 35, 0, 60, 25, 45, 15])
    }.padding().frame(width: 420)
}
