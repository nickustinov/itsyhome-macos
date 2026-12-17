//
//  HomeAutomationNow.swift
//  macOSBridge
//
//  Whether an automation's conditions are true right now
//

import CoreLocation
import Foundation

/// Nil for what the Mac can't know: HomeKit doesn't tell who is home, and
/// sunset needs a location.
struct HomeAutomationNow {

    /// By characteristic.
    var values: [String: Double]
    var date = Date()
    var sun: SunTimes?
    var calendar = Calendar.current

    func isTrue(_ condition: HomeAutomation.Condition) -> Bool? {
        switch condition {
        case .all(let parts):
            let results = parts.map(isTrue)
            if results.contains(false) { return false }
            return results.contains(nil) ? nil : true
        case .any(let parts):
            let results = parts.map(isTrue)
            if results.contains(true) { return true }
            return results.contains(nil) ? nil : false
        case .time(let after, let before):
            return isBetween(after, before)
        case .device(let characteristic, let comparison, let value):
            return values[characteristic].map { Self.compare($0, comparison, value) }
        case .people, .kept:
            return nil
        }
    }

    func isTrue(_ automation: HomeAutomation) -> Bool? {
        let weekday = calendar.component(.weekday, from: date)
        if !automation.weekdays.isEmpty, !automation.weekdays.contains(weekday) { return false }
        guard let condition = automation.condition else { return true }
        return isTrue(condition)
    }

    private static func compare(_ a: Double, _ comparison: HomeAutomation.Comparison, _ b: Double) -> Bool {
        switch comparison {
        case .equal: return a == b
        case .notEqual: return a != b
        case .above: return a > b
        case .atLeast: return a >= b
        case .below: return a < b
        case .atMost: return a <= b
        }
    }

    // MARK: - Time of day

    private func isBetween(_ after: HomeAutomation.Moment?, _ before: HomeAutomation.Moment?) -> Bool? {
        let now = minutes(date)
        let start = after.flatMap(minute), end = before.flatMap(minute)
        // A moment that isn't known makes the whole unknown
        if after != nil && start == nil || before != nil && end == nil { return nil }
        switch (start, end) {
        case (let start?, let end?): return start <= end ? now >= start && now < end : now >= start || now < end
        case (let start?, nil): return now >= start
        case (nil, let end?): return now < end
        case (nil, nil): return true
        }
    }

    private func minutes(_ date: Date) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    private func minute(_ moment: HomeAutomation.Moment) -> Int? {
        switch moment {
        case .clock(let time): return time.hour * 60 + time.minute
        case .sun(let event, let offset):
            guard let time = event == .sunrise ? sun?.sunrise : sun?.sunset else { return nil }
            return minutes(time.addingTimeInterval(TimeInterval(offset * 60)))
        }
    }
}

/// Sunrise and sunset, to about a minute, by NOAA's formulas.
struct SunTimes: Equatable {

    let sunrise: Date
    let sunset: Date

    /// Nil where the sun doesn't rise or set that day.
    init?(on date: Date, at coordinate: CLLocationCoordinate2D, calendar: Calendar = .current) {
        guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
        let degrees = Double.pi / 180
        let century = (noon.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525

        let meanLongitude = (280.46646 + century * (36000.76983 + century * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = (357.52911 + century * (35999.05029 - 0.0001537 * century)) * degrees
        let eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
        let center = sin(meanAnomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
            + sin(2 * meanAnomaly) * (0.019993 - 0.000101 * century) + sin(3 * meanAnomaly) * 0.000289
        let node = (125.04 - 1934.136 * century) * degrees
        let longitude = (meanLongitude + center - 0.00569 - 0.00478 * sin(node)) * degrees
        let obliquity = (23 + (26 + (21.448 - century * (46.815 + century * (0.00059 - century * 0.001813))) / 60) / 60 + 0.00256 * cos(node)) * degrees
        let declination = asin(sin(obliquity) * sin(longitude))

        let y = pow(tan(obliquity / 2), 2)
        let mean = meanLongitude * degrees
        let equationOfTime = 4 / degrees * (y * sin(2 * mean) - 2 * eccentricity * sin(meanAnomaly)
            + 4 * eccentricity * y * sin(meanAnomaly) * cos(2 * mean)
            - 0.5 * y * y * sin(4 * mean) - 1.25 * eccentricity * eccentricity * sin(2 * meanAnomaly))

        let latitude = coordinate.latitude * degrees
        let cosine = cos(90.833 * degrees) / (cos(latitude) * cos(declination)) - tan(latitude) * tan(declination)
        guard abs(cosine) <= 1 else { return nil }
        let halfDay = acos(cosine) / degrees * 4

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let solarNoon = 720 - 4 * coordinate.longitude - equationOfTime
        let day = utc.startOfDay(for: noon)
        sunrise = day.addingTimeInterval((solarNoon - halfDay) * 60)
        sunset = day.addingTimeInterval((solarNoon + halfDay) * 60)
    }
}
