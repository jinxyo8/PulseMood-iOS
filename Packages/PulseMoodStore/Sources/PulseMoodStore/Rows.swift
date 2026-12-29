import Foundation
import PulseMoodCore
import SwiftData

@Model final class RecordRow {
    #Index<RecordRow>([\.metric, \.start])
    @Attribute(.unique) var id: UUID
    var metric: String
    var start: Date
    var end: Date
    var firstSeen: Date
    var value: Double?
    var detail: String?
    var timeZoneId: String?
    var bundleId: String
    var deviceModel: String
    var osVersion: String

    init(_ entry: SampleLedger.Entry) {
        let r = entry.record
        id = r.id
        metric = r.metric.rawValue
        start = r.start
        end = r.end
        firstSeen = entry.firstObservedAt
        value = r.value
        detail = r.detail
        timeZoneId = r.timeZoneId
        bundleId = r.source.bundleId
        deviceModel = r.source.deviceModel
        osVersion = r.source.osVersion
    }

    /// Nil only for a type this version doesn't know.
    var entry: SampleLedger.Entry? {
        MetricType(rawValue: metric).map {
            .init(record: HealthRecord(id: id, metric: $0, start: start, end: end,
                                       source: SampleSource(bundleId: bundleId, deviceModel: deviceModel, osVersion: osVersion),
                                       timeZoneId: timeZoneId, value: value, detail: detail),
                  firstObservedAt: firstSeen)
        }
    }
}

/// A deletion mark: no value and no identifier.
@Model final class MarkRow {
    var metric: String
    var day: Int
    var firstSeen: Date
    var deletedAt: Date

    init(_ t: SampleLedger.Tombstone) {
        metric = t.metric.rawValue
        day = t.day.number
        firstSeen = t.firstObservedAt
        deletedAt = t.deletedAt
    }

    var mark: SampleLedger.Tombstone? {
        MetricType(rawValue: metric).map {
            .init(metric: $0, day: LocalDay(number: day), firstObservedAt: firstSeen, deletedAt: deletedAt)
        }
    }
}

@Model final class StateRow {
    @Attribute(.unique) var metric: String
    var anchor: Data?
    var lastFullCheck: Date?
    var readableFrom: Date?
    var unavailableSince: Date?

    init(metric: String) { self.metric = metric }

    func set(_ s: RecordState) {
        anchor = s.anchor
        lastFullCheck = s.lastFullCheck
        readableFrom = s.readableFrom
        unavailableSince = s.unavailableSince
    }

    func state(_ metric: MetricType) -> RecordState {
        var s = RecordState(metric: metric)
        s.anchor = anchor
        s.lastFullCheck = lastFullCheck
        s.readableFrom = readableFrom
        s.unavailableSince = unavailableSince
        return s
    }
}

@Model final class SettingRow {
    var name: String
    var value: String
    var date: Date

    init(_ s: SettingChange) {
        name = s.name.rawValue
        value = s.value
        date = s.date
    }

    var change: SettingChange? {
        SettingChange.Name(rawValue: name).map { SettingChange(name: $0, value: value, date: date) }
    }
}

/// Identifiers deleted from the record that the saved report may still hold. Emptied once it has been cleaned.
@Model final class PendingRow {
    @Attribute(.unique) var id: UUID
    init(id: UUID) { self.id = id }
}

@Model final class InfoRow {
    var startedAt: Date
    var historyStart: Date
    var lastSync: Date?
    /// Set with every deletion, until the bytes are out of the files too.
    var needsCleaning: Bool

    init(startedAt: Date, historyStart: Date) {
        self.startedAt = startedAt
        self.historyStart = historyStart
        needsCleaning = false
    }
}
