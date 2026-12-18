//
//  HomeAutomationPredicate.swift
//  Itsyhome
//
//  Reads and writes the predicate that holds an automation's conditions
//

import Foundation

/// Understands what Apple's Home app, Eve, Controller and Home+ write. The rest
/// becomes `.kept`, with its place in the tree.
struct HomeAutomationPredicateReader {

    typealias Condition = HomeAutomation.Condition
    typealias Moment = HomeAutomation.Moment

    /// What a HomeKit object in the predicate stands for.
    enum Constant {
        case characteristic(String)
        case sun(HomeAutomation.SunEvent, offset: Int)
        case people(HomeAutomation.Presence)
    }

    struct KeyPaths {
        let characteristic: String
        let value: String
        let people: String
        let sunrise: String
        let sunset: String
    }

    let keyPaths: KeyPaths
    let constant: (Any) -> Constant?

    func condition(from predicate: NSPredicate?) -> Condition? {
        predicate.map { read(regrouped($0), at: []) }
    }

    /// The tree that the places in `.kept` count in.
    func regrouped(_ predicate: NSPredicate) -> NSPredicate {
        predicate.pairingConditions(characteristic: keyPaths.characteristic, value: keyPaths.value)
    }

    // MARK: - Tree

    private func read(_ predicate: NSPredicate, at path: [Int]) -> Condition {
        guard let compound = predicate as? NSCompoundPredicate else {
            return (predicate as? NSComparisonPredicate).flatMap(comparison) ?? .kept(path)
        }
        if let device = device(compound) { return device }

        let parts = compound.subpredicates.enumerated().map { index, part -> Condition in
            (part as? NSPredicate).map { read($0, at: path + [index]) } ?? .kept(path + [index])
        }
        switch compound.compoundPredicateType {
        case .and:
            let all = joiningTimes(parts.flatMap { part -> [Condition] in
                if case .all(let inner) = part { return inner }
                return [part]
            })
            return all.count == 1 ? all[0] : .all(all)
        case .or:
            return parts.count == 1 ? parts[0] : .any(parts)
        default:
            return .kept(path)
        }
    }

    /// "After 22:00" and "before 6:00" belong together.
    private func joiningTimes(_ parts: [Condition]) -> [Condition] {
        var after: [(Int, Moment)] = []
        var before: [(Int, Moment)] = []
        for (index, part) in parts.enumerated() {
            switch part {
            case .time(let moment?, nil): after.append((index, moment))
            case .time(nil, let moment?): before.append((index, moment))
            default: break
            }
        }
        guard after.count == 1, before.count == 1 else { return parts }
        var joined = parts
        joined[Swift.min(after[0].0, before[0].0)] = .time(after: after[0].1, before: before[0].1)
        joined.remove(at: Swift.max(after[0].0, before[0].0))
        return joined
    }

    /// A device's condition is a pair: which characteristic, and its value.
    private func device(_ compound: NSCompoundPredicate) -> Condition? {
        guard compound.compoundPredicateType == .and, compound.subpredicates.count == 2 else { return nil }
        var id: String?
        var comparison: (HomeAutomation.Comparison, Double)?
        for case let part as NSComparisonPredicate in compound.subpredicates {
            guard part.leftExpression.expressionType == .keyPath,
                  part.rightExpression.expressionType == .constantValue,
                  let value = part.rightExpression.constantValue else { return nil }
            switch part.leftExpression.keyPath {
            case keyPaths.characteristic:
                guard case .characteristic(let found) = constant(value) else { return nil }
                id = found
            case keyPaths.value:
                guard let number = value as? NSNumber, let kind = Self.comparison(part.predicateOperatorType) else { return nil }
                comparison = (kind, number.doubleValue)
            default:
                return nil
            }
        }
        guard let id, let comparison else { return nil }
        return .device(characteristic: id, comparison.0, comparison.1)
    }

    private static func comparison(_ operatorType: NSComparisonPredicate.Operator) -> HomeAutomation.Comparison? {
        switch operatorType {
        case .equalTo: return .equal
        case .notEqualTo: return .notEqual
        case .greaterThan: return .above
        case .greaterThanOrEqualTo: return .atLeast
        case .lessThan: return .below
        case .lessThanOrEqualTo: return .atMost
        default: return nil
        }
    }

    // MARK: - Time and people

    private func comparison(_ predicate: NSComparisonPredicate) -> Condition? {
        let left = predicate.leftExpression
        let right = predicate.rightExpression

        if predicate.predicateOperatorType == .between {
            guard isNow(left), let edges = edges(right) else { return nil }
            return .time(after: edges.0, before: edges.1)
        }
        if let people = people(left, right) { return people }

        // "now() < X" and "X > now()" say the same
        let isFlipped = isNow(right)
        guard isFlipped || isNow(left), let moment = moment(isFlipped ? left : right) else { return nil }
        switch predicate.predicateOperatorType {
        case .lessThan, .lessThanOrEqualTo:
            return isFlipped ? .time(after: moment, before: nil) : .time(after: nil, before: moment)
        case .greaterThan, .greaterThanOrEqualTo:
            return isFlipped ? .time(after: nil, before: moment) : .time(after: moment, before: nil)
        default:
            return nil
        }
    }

    private func people(_ left: NSExpression, _ right: NSExpression) -> Condition? {
        let sides = [left, right]
        guard sides.contains(where: { $0.expressionType == .keyPath && $0.keyPath == keyPaths.people }),
              let value = sides.first(where: { $0.expressionType == .constantValue })?.constantValue,
              case .people(let presence) = constant(value) else { return nil }
        return .people(presence)
    }

    private func isNow(_ expression: NSExpression) -> Bool {
        expression.expressionType == .function && expression.function == "now"
    }

    private func edges(_ expression: NSExpression) -> (Moment, Moment)? {
        let values: [NSExpression]
        switch expression.expressionType {
        case .aggregate:
            values = expression.collection as? [NSExpression] ?? []
        case .constantValue:
            values = (expression.constantValue as? [Any])?.map { NSExpression(forConstantValue: $0) } ?? []
        default:
            return nil
        }
        guard values.count == 2, let start = moment(values[0]), let end = moment(values[1]) else { return nil }
        return (start, end)
    }

    private func moment(_ expression: NSExpression) -> Moment? {
        switch expression.expressionType {
        case .keyPath where expression.keyPath == keyPaths.sunrise:
            return .sun(.sunrise, offset: 0)
        case .keyPath where expression.keyPath == keyPaths.sunset:
            return .sun(.sunset, offset: 0)
        case .constantValue:
            guard let value = expression.constantValue else { return nil }
            if case .sun(let event, let offset) = constant(value) { return .sun(event, offset: offset) }
            return (value as? DateComponents).flatMap(HomeAutomation.ClockTime.init).map(Moment.clock)
        default:
            return nil
        }
    }
}

extension HomeAutomation.ClockTime {
    /// Nil when there's more to it than a time of day.
    init?(_ components: DateComponents) {
        guard let hour = components.hour,
              [components.weekday, components.day, components.month, components.year].allSatisfy({ $0 == nil }) else { return nil }
        self.init(hour: hour, minute: components.minute ?? 0)
    }

    var components: DateComponents { DateComponents(hour: hour, minute: minute) }
}

// MARK: - Writing

extension HomeAutomation.Condition {

    /// - Parameter leaf: makes the predicate of a single condition.
    func predicate(leaf: (Self) throws -> NSPredicate) rethrows -> NSPredicate? {
        switch self {
        case .all(let parts), .any(let parts):
            let predicates = try parts.compactMap { try $0.predicate(leaf: leaf) }
            guard predicates.count > 1 else { return predicates.first }
            if case .all = self { return NSCompoundPredicate(andPredicateWithSubpredicates: predicates) }
            return NSCompoundPredicate(orPredicateWithSubpredicates: predicates)
        default:
            return try leaf(self)
        }
    }
}

extension NSPredicate {
    /// The part that `.kept` points to.
    func part(at path: [Int]) -> NSPredicate? {
        guard let index = path.first else { return self }
        guard let parts = (self as? NSCompoundPredicate)?.subpredicates, parts.indices.contains(index) else { return nil }
        return (parts[index] as? NSPredicate)?.part(at: Array(path.dropFirst()))
    }
}
