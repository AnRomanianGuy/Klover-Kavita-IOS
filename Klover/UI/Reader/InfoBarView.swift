import SwiftUI

// A quiet line at the bottom of a reader: the title, how far along, the battery and the clock. Each kind of reader has its
// own switches in Settings and in the reader's sheet.
struct InfoBarView: View {
    let bar: InfoBar
    let title: String
    let progress: Double?
    var onPhoto = false

    var body: some View {
        if bar.any {
            HStack(spacing: 12) {
                if bar.title { Text(title).lineLimit(1) }
                Spacer(minLength: 0)
                if bar.progress, let progress { Text("\(Int(progress * 100))%").monospacedDigit().contentTransition(.numericText()).animation(.snappy(duration: 0.3), value: Int(progress * 100)) }
                if bar.battery { BatteryLabel() }
                if bar.clock { TimelineView(.everyMinute) { ctx in let t = ctx.date.formatted(date: .omitted, time: .shortened); Text(t).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: t) } }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            // no backing at all: the line sits straight on the page, with a faint shadow so it still reads over a picture
            .shadow(color: .black.opacity(onPhoto ? 0.55 : 0), radius: 2, y: 1)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct BatteryLabel: View {
    @State private var level: Float = -1
    @State private var charging = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: charging ? "battery.100percent.bolt" : symbol)
            if level >= 0 { Text("\(Int(level * 100))%").monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.snappy, value: Int(level * 100)) }
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in refresh() }
    }

    private var symbol: String {
        switch level { case 0.75...: "battery.100percent"; case 0.5...: "battery.75percent"; case 0.25...: "battery.50percent"; case 0.1...: "battery.25percent"; default: "battery.0percent" }
    }

    private func refresh() {
        level = UIDevice.current.batteryLevel
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
    }
}
