import Foundation
import SwiftUI
import os.log

/// What one CGM host has delivered to the app so far.
struct PipelineStats: Equatable {
    var callbacks = 0
    var samplesReceived = 0
    var samplesMerged = 0
    var lastResult = "none yet"
    var lastResultAt: Date?
    var newestSampleDate: Date?
}

/// In-app troubleshooting log: a ring buffer shown in the Troubleshooting screen and mirrored to the unified log.
final class DiagnosticsLog: ObservableObject {
    static let shared = DiagnosticsLog()
    private static let maxLines = 500
    private let logger = Logger(subsystem: "MFS", category: "Diagnostics")
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let store = HistoryStore<String>(filename: "diagnostics-log.json")
    @Published private(set) var lines: [String]
    @Published private(set) var stats: [String: PipelineStats] = [:]

    static let traceKey = "MFS.TraceActions"
    /// Records every user action and screen as an [Action] line. On by default; turn off in Manage > Logs when things work.
    @Published var traceEnabled: Bool = UserDefaults.standard.object(forKey: DiagnosticsLog.traceKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(traceEnabled, forKey: Self.traceKey) }
    }

    init() { lines = store.load() }

    func trace(_ action: String, _ detail: String = "") {
        guard traceEnabled else { return }
        record("Action", detail.isEmpty ? action : "\(action): \(detail)")
    }

    func record(_ source: String, _ message: String) {
        let line = "\(stamp.string(from: Date())) [\(source)] \(message)"
        logger.info("\(line, privacy: .public)")
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > Self.maxLines { self.lines.removeFirst(self.lines.count - Self.maxLines) }
            self.store.save(self.lines)
        }
    }

    func update(_ source: String, _ change: @escaping (inout PipelineStats) -> Void) {
        DispatchQueue.main.async { change(&self.stats[source, default: PipelineStats()]) }
    }

    func clear() {
        DispatchQueue.main.async { self.lines = []; self.stats = [:]; self.store.save([]) }
    }
}

/// Records a user action when action tracing is on.
func trace(_ action: String, _ detail: String = "") {
    DiagnosticsLog.shared.trace(action, detail)
}

extension View {
    /// Records when this screen appears, when action tracing is on.
    func traceScreen(_ name: String) -> some View {
        onAppear { trace("Screen opened", name) }
    }
}
