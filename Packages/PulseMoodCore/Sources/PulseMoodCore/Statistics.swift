import Foundation

public enum Stats {
    public static func mean(_ x: [Double]) -> Double? {
        x.isEmpty ? nil : x.reduce(0, +) / Double(x.count)
    }

    public static func median(_ x: [Double]) -> Double? { quantile(x, 0.5) }

    /// Linear-interpolated quantile (the R type 7 / NumPy default).
    public static func quantile(_ x: [Double], _ q: Double) -> Double? {
        x.isEmpty ? nil : quantile(sorted: x.sorted(), q)
    }

    static func quantile(sorted s: [Double], _ q: Double) -> Double {
        let h = Double(s.count - 1) * min(max(q, 0), 1)
        let lo = Int(h.rounded(.down)), hi = min(lo + 1, s.count - 1)
        return s[lo] + (h - Double(lo)) * (s[hi] - s[lo])
    }

    public static func mad(_ x: [Double]) -> Double? {
        guard let m = median(x) else { return nil }
        return median(x.map { abs($0 - m) })
    }

    public static func iqr(_ x: [Double]) -> Double? {
        guard !x.isEmpty else { return nil }
        let s = x.sorted()
        return quantile(sorted: s, 0.75) - quantile(sorted: s, 0.25)
    }

    /// Population skewness. Nil when undefined.
    public static func skewness(_ x: [Double]) -> Double? { standardizedMoment(x, 3) }

    /// Excess kurtosis (0 for a normal distribution). Nil when undefined.
    public static func excessKurtosis(_ x: [Double]) -> Double? { standardizedMoment(x, 4).map { $0 - 3 } }

    private static func standardizedMoment(_ x: [Double], _ k: Int) -> Double? {
        guard x.count >= 3, let m = mean(x) else { return nil }
        let variance = x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count)
        guard variance > 1e-18 else { return nil }
        return x.reduce(0) { $0 + pow($1 - m, Double(k)) } / Double(x.count) / pow(variance, Double(k) / 2)
    }

    /// Pearson correlation. Nil when either side doesn't vary.
    static func correlation(_ pairs: [(Double, Double)]) -> Double? {
        guard let a = mean(pairs.map(\.0)), let b = mean(pairs.map(\.1)) else { return nil }
        var ab = 0.0, aa = 0.0, bb = 0.0
        for (x, y) in pairs { ab += (x - a) * (y - b); aa += (x - a) * (x - a); bb += (y - b) * (y - b) }
        return aa > 1e-18 && bb > 1e-18 ? ab / (aa * bb).squareRoot() : nil
    }

    /// Share of the history at or below `x`, 0–100.
    public static func percentileRank(of x: Double, in history: [Double]) -> Double? {
        history.isEmpty ? nil : 100 * Double(history.lazy.filter { $0 <= x }.count) / Double(history.count)
    }
}

/// Centre and spread of a baseline, with a fallback chain (ADR-0002):
/// MAD, then IQR when MAD < 0.01, then "zero_dispersion".
/// `Fallback.unknown` skips the IQR step.
public struct RobustScale: Codable, Hashable, Sendable {
    public enum Method: String, Codable, Sendable { case mad, iqr }

    public enum Fallback: String, Codable, Sendable { case iqrThenUnknown, unknown }

    public var median: Double
    public var scale: Double
    public var method: Method

    public static let zeroDispersionReason = "zero_dispersion"
    static let nearZeroMAD = 0.01

    /// Nil when the history is empty or has no usable spread.
    public init?(_ x: [Double], fallback: Fallback = .iqrThenUnknown) {
        guard let m = Stats.median(x), let mad = Stats.mad(x), let iqr = Stats.iqr(x) else { return nil }
        median = m
        if mad >= Self.nearZeroMAD {
            scale = 1.4826 * mad
            method = .mad
        } else if fallback == .iqrThenUnknown, iqr > 1e-12 {
            scale = iqr / 1.349
            method = .iqr
        } else {
            return nil
        }
    }

    /// For signals with a smallest meaningful spread, in their own unit. A spread below it isn't used, and
    /// the minimum never takes its place.
    public init?(_ x: [Double], minimum: Double) {
        guard let m = Stats.median(x), let mad = Stats.mad(x), let iqr = Stats.iqr(x) else { return nil }
        median = m
        if 1.4826 * mad >= minimum {
            (scale, method) = (1.4826 * mad, .mad)
        } else if iqr / 1.349 >= minimum {
            (scale, method) = (iqr / 1.349, .iqr)
        } else {
            return nil
        }
    }

    public func z(_ x: Double) -> Double { (x - median) / scale }
}
