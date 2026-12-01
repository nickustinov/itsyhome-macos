//
//  CloudKeyValueStore.swift
//  macOSBridge
//
//  The part of iCloud's key-value store that sync uses
//

import Foundation

/// Lets tests stand in for iCloud.
protocol CloudKeyValueStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudKeyValueStore {}
