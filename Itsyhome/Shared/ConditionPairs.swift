//
//  ConditionPairs.swift
//  Itsyhome
//
//  Puts the conditions of several devices back into pairs
//

import Foundation

extension NSPredicate {

    /// With each device's condition as one part of its own. HomeKit writes it
    /// as a pair: which characteristic, and what its value has to be. Other
    /// apps can give the pairs of several devices back as one long list, or
    /// with their sides swapped. It means the same either way.
    func pairingConditions(characteristic: String, value: String) -> NSPredicate {
        if let comparison = self as? NSComparisonPredicate {
            return comparison.startingWithKeyPath([characteristic, value])
        }
        guard let compound = self as? NSCompoundPredicate else { return self }
        let parts = compound.subpredicates.compactMap { $0 as? NSPredicate }.map { $0.pairingConditions(characteristic: characteristic, value: value) }
        guard compound.compoundPredicateType == .and, parts.count > 2 else {
            return NSCompoundPredicate(type: compound.compoundPredicateType, subpredicates: parts)
        }

        func keyPath(_ index: Int) -> String? {
            guard let part = parts[index] as? NSComparisonPredicate, part.leftExpression.expressionType == .keyPath else { return nil }
            return part.leftExpression.keyPath
        }
        let halves = parts.indices.filter { [characteristic, value].contains(keyPath($0)) }
        let starts = halves.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        // All of them or none: else it can't be told which belong together
        let arePairs = halves.count.isMultiple(of: 2) && starts.allSatisfy { start in
            halves.contains(start + 1) && keyPath(start) != keyPath(start + 1)
        }
        guard arePairs else { return NSCompoundPredicate(andPredicateWithSubpredicates: parts) }
        return NSCompoundPredicate(andPredicateWithSubpredicates: parts.indices.compactMap { index in
            if starts.contains(index) { return NSCompoundPredicate(andPredicateWithSubpredicates: [parts[index], parts[index + 1]]) }
            return halves.contains(index) ? nil : parts[index]
        })
    }
}

extension NSComparisonPredicate {

    /// "21 < value" as "value > 21".
    fileprivate func startingWithKeyPath(_ keyPaths: [String]) -> NSPredicate {
        guard rightExpression.expressionType == .keyPath, keyPaths.contains(rightExpression.keyPath), leftExpression.expressionType == .constantValue else { return self }
        let type: Operator
        switch predicateOperatorType {
        case .lessThan: type = .greaterThan
        case .lessThanOrEqualTo: type = .greaterThanOrEqualTo
        case .greaterThan: type = .lessThan
        case .greaterThanOrEqualTo: type = .lessThanOrEqualTo
        default: type = predicateOperatorType
        }
        return NSComparisonPredicate(leftExpression: rightExpression, rightExpression: leftExpression, modifier: comparisonPredicateModifier, type: type, options: options)
    }
}
