import Foundation
import PulseMoodCore
import PulseMoodStore

// Measures each step from the files on disk to the results, on a Mac and with made-up data.
// Reading runs in a process of its own, so that memory from making the record doesn't count.
//   pulsemood-measure write <folder>
//   pulsemood-measure read <folder>

let end = Date(timeIntervalSinceReferenceDate: 788_918_400), days = 365

struct MadeUp: ChangeSource {
    let records: [MetricType: [HealthRecord]]
    func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch {
        let from = anchor.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let part = (records[metric] ?? []).dropFirst(from).prefix(limit)
        return ChangeBatch(inserted: Array(part), deleted: [], anchor: Data(String(from + part.count).utf8))
    }
    func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID> {
        Set((records[metric] ?? []).filter { $0.start >= start && $0.start < end }.map(\.id))
    }
    func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool { records[metric]?.isEmpty == false }
    func readableFrom() async throws -> [MetricType: Date]? { [:] }
}

/// What this process uses now and has used at most, in MB, as iOS counts it.
func memory() -> (now: Int, peak: Int) {
    var usage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &usage) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    guard result == 0 else { return (-1, -1) }
    return (Int(usage.ri_phys_footprint) / 1_000_000, Int(usage.ri_lifetime_max_phys_footprint) / 1_000_000)
}

var last = ContinuousClock.now
@MainActor func note(_ step: String) {
    let took = ContinuousClock.now - last, used = memory()
    print("MEASURED \(step): \(took.formatted(.units(allowed: [.milliseconds]))), \(used.now) MB now, \(used.peak) MB at most")
    last = .now
}

let arguments = CommandLine.arguments
guard arguments.count == 3, ["write", "read"].contains(arguments[1]) else {
    print("pulsemood-measure write|read <folder>")
    exit(2)
}
let store = RecordStore(folder: URL(filePath: arguments[2], directoryHint: .isDirectory))
note("start")
if arguments[1] == "write" {
    let snapshot = SyntheticData.snapshot(days: days, endingAt: end)
    try await store.begin(at: end, zone: .gmt)
    try await RecordSync(source: MadeUp(records: Dictionary(grouping: snapshot.records, by: \.metric)), storage: store).run()
    note("import of \(snapshot.records.count) records")
} else {
    _ = try await store.info()
    note("opening")
    var history = try await store.history()
    note("reading \(history?.entries.count ?? 0) records")
    let today = LocalDay(end, in: .gmt)
    let baselines = try Baselines.rebuilt(history!, days: today.advanced(by: 1 - days)...today, now: .now)
    note("daily values and baselines")
    history = nil
    note("letting go of the records")
    let assessments = Assessments(baselines)
    note("quality and confidence")
    let changes = GradualChanges(baselines)
    note("gradual change")
    print("\(baselines.values.count { $0.observation.value != nil }) values, \(assessments.values.count) assessments, \(changes.notes.count) notes")
}
