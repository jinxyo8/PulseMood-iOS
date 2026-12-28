import Foundation
import PulseMoodCore

// Usage: pulsemood-audit [--days N] [--seed N] [--format en|zh|json] [--snapshot FILE] [--summary plain|variation]
// --summary prints the calibration summary instead of the report. Without --snapshot it audits made-up data.
var options: [String: String] = [:]
var arguments = CommandLine.arguments.dropFirst()
while let name = arguments.popFirst() {
    guard ["--days", "--seed", "--format", "--snapshot", "--summary"].contains(name), let value = arguments.popFirst() else {
        FileHandle.standardError.write(Data("usage: pulsemood-audit [--days N] [--seed N] [--format en|zh|json] [--snapshot FILE] [--summary plain|variation]\n".utf8))
        exit(2)
    }
    options[name] = value
}
let snapshot: HealthSnapshot
if let path = options["--snapshot"] {
    snapshot = try JSONDecoder().decode(HealthSnapshot.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
} else {
    snapshot = SyntheticData.snapshot(days: max(1, Int(options["--days"] ?? "") ?? 180),
                                      endingAt: Date(timeIntervalSince1970: 1_798_243_200),
                                      seed: UInt64(options["--seed"] ?? "") ?? 1)
}
let prepared = PreparedData(snapshot: snapshot)
let report = AuditEngine.run(prepared)
let summary = options["--summary"].map {
    AuditEngine.calibration(prepared, report: report).shared(includingVariation: $0 == "variation")
}
switch options["--format"] ?? "en" {
case "json": FileHandle.standardOutput.write(try summary?.jsonData() ?? report.jsonData())
case "zh": print(summary?.markdown(.chinese) ?? report.markdown(.chinese))
default: print(summary?.markdown(.english) ?? report.markdown(.english))
}
