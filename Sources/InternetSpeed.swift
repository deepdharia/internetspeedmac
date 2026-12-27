import AppKit
import SwiftUI
import Combine
import Darwin

@MainActor
final class SpeedMonitor: ObservableObject {
    @Published private(set) var downloadBytesPerSecond: Double = 0
    @Published private(set) var uploadBytesPerSecond: Double = 0
    @Published private(set) var downloadHistory: [Double] = Array(repeating: 0, count: 60)
    @Published private(set) var uploadHistory: [Double] = Array(repeating: 0, count: 60)
    @Published private(set) var lastUpdated = Date()

    private var previousCounters: (received: UInt64, sent: UInt64)?
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func sample() {
        let counters = Self.networkCounters()
        let now = Date()
        lastUpdated = now

        guard let previousCounters else {
            self.previousCounters = counters
            return
        }

        let received = counters.received >= previousCounters.received ? counters.received - previousCounters.received : 0
        let sent = counters.sent >= previousCounters.sent ? counters.sent - previousCounters.sent : 0
        downloadBytesPerSecond = Double(received)
        uploadBytesPerSecond = Double(sent)
        self.previousCounters = counters

        downloadHistory.append(Double(received))
        uploadHistory.append(Double(sent))
        if downloadHistory.count > 60 { downloadHistory.removeFirst(downloadHistory.count - 60) }
        if uploadHistory.count > 60 { uploadHistory.removeFirst(uploadHistory.count - 60) }
    }

    private static func networkCounters() -> (received: UInt64, sent: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return (0, 0) }
        defer { freeifaddrs(head) }

        var received: UInt64 = 0
        var sent: UInt64 = 0
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            let interface = item.pointee
            if let address = interface.ifa_addr,
               address.pointee.sa_family == UInt8(AF_LINK),
               let namePointer = interface.ifa_name,
               let dataPointer = interface.ifa_data {
                let name = String(cString: namePointer)
                // Count physical and point-to-point interfaces. Virtual tunnel and
                // bridge counters can duplicate traffic already counted elsewhere.
                if (name.hasPrefix("en") || name.hasPrefix("ppp")),
                   (interface.ifa_flags & UInt32(IFF_UP)) != 0 {
                    let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                    received &+= UInt64(data.ifi_ibytes)
                    sent &+= UInt64(data.ifi_obytes)
                }
            }
            current = interface.ifa_next
        }
        return (received, sent)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let monitor = SpeedMonitor()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var updateTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "↓ --  ↑ --"
            button.toolTip = "Internet speed"
            button.action = #selector(togglePopover)
            button.target = self
        }

        popover.behavior = .transient
        popover.contentSize = NSSize(width: 330, height: 300)
        popover.contentViewController = NSHostingController(rootView: SpeedPopover(monitor: monitor))
        monitor.start()
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshStatusTitle()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func refreshStatusTitle() {
        statusItem.button?.title = "↓ \(SpeedPopover.formatRate(monitor.downloadBytesPerSecond))  ↑ \(SpeedPopover.formatRate(monitor.uploadBytesPerSecond))"
    }
}

struct SpeedPopover: View {
    @ObservedObject var monitor: SpeedMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Internet speed").font(.headline)
                Spacer()
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("Live").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                speedCard(title: "DOWNLOAD", symbol: "arrow.down", value: monitor.downloadBytesPerSecond, color: .blue)
                speedCard(title: "UPLOAD", symbol: "arrow.up", value: monitor.uploadBytesPerSecond, color: .purple)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Last minute").font(.subheadline.weight(.medium))
                    Spacer()
                    Text("1 sample/sec").font(.caption).foregroundStyle(.secondary)
                }
                HistoryChart(download: monitor.downloadHistory, upload: monitor.uploadHistory)
                    .frame(height: 82)
                HStack(spacing: 14) {
                    Label("Download", systemImage: "circle.fill").foregroundStyle(.blue)
                    Label("Upload", systemImage: "circle.fill").foregroundStyle(.purple)
                }
                .font(.caption2)
            }
            Divider()
            HStack {
                Text("Live traffic measured at your Mac’s network interface.")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 330)
    }

    private func speedCard(title: String, symbol: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: symbol)
                .font(.caption2.weight(.semibold)).foregroundStyle(color)
            Text(Self.formatRate(value))
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.75)
            Text("per second").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
    }

    static func formatRate(_ bytes: Double) -> String {
        guard bytes.isFinite, bytes >= 0 else { return "0 bps" }
        let units = ["bps", "Kbps", "Mbps", "Gbps", "Tbps"]
        var value = bytes * 8
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        return unit == 0 ? "\(Int(value.rounded())) \(units[unit])" : String(format: "%.1f %@", value, units[unit])
    }
}

struct HistoryChart: View {
    let download: [Double]
    let upload: [Double]

    var body: some View {
        GeometryReader { geometry in
            let maximum = max(max(download.max() ?? 0, upload.max() ?? 0), 1)
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.35))
                chartPath(download, size: geometry.size, maximum: maximum)
                    .stroke(.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                chartPath(upload, size: geometry.size, maximum: maximum)
                    .stroke(.purple, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func chartPath(_ values: [Double], size: CGSize, maximum: Double) -> Path {
        Path { path in
            guard values.count > 1 else { return }
            for (index, value) in values.enumerated() {
                let x = CGFloat(index) / CGFloat(values.count - 1) * size.width
                let y = size.height - (CGFloat(value / maximum) * (size.height - 8) + 4)
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
    }
}

@main
struct InternetSpeedApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
