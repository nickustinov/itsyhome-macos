//
//  FavouriteGroups.swift
//  macOSBridge
//
//  How a starred group appears in the list of favourites
//

import Foundation

/// The list mixes scene, device and group ids, so a group's has a prefix.
enum FavouriteGroups {

    private static let prefix = "groupFav:"

    static func favouriteId(for groupId: String) -> String { prefix + groupId }

    static func groupId(fromFavourite id: String) -> String? {
        id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : nil
    }
}
