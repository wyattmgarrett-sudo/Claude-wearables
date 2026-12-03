// Live signal chart for the hub. Kept separate from any hub screens so it can be dropped into
// either the macOS or the iPhone app. Needs SwiftUI and Swift Charts (macOS 13+, iOS 16+).
// STATUS: written but not compiled. The browser version in ../../../web/signal-chart.html is tested.
#if canImport(SwiftUI) && canImport(Charts)
import SwiftUI
import Charts

public struct SignalChartView: View {
    public let title: String
    public let buffer: SignalBuffer
    public let onThreshold: Double?
    public let eventTimes: [Double]      // seconds relative to now (negative = in the past)

    public init(title: String, buffer: SignalBuffer, onThreshold: Double? = nil, eventTimes: [Double] = []) {
        self.title = title
        self.buffer = buffer
        self.onThreshold = onThreshold
        self.eventTimes = eventTimes
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("packets \(buffer.packets), dropped \(buffer.droppedPackets)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(Array(stride(from: 0, to: buffer.envelope.count, by: 4)), id: \.self) { i in
                    LineMark(x: .value("seconds", buffer.time(ofIndex: i)),
                             y: .value("envelope", Double(buffer.envelope[i])))
                        .foregroundStyle(.blue)
                }
                if let t = onThreshold {
                    RuleMark(y: .value("on threshold", t))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .foregroundStyle(.red)
                }
                ForEach(eventTimes, id: \.self) { t in
                    RuleMark(x: .value("clench group", t)).foregroundStyle(.green)
                }
            }
            .chartXScale(domain: -5...0)
            .frame(minHeight: 160)
        }
        .padding(10)
    }
}
#endif
