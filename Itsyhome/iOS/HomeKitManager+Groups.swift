//
//  HomeKitManager+Groups.swift
//  Itsyhome
//
//  Groups kept in Apple Home. Changes show in the Home app for everyone.
//

import Foundation
import HomeKit

private enum ServiceGroupError: LocalizedError {
    case notFound

    var errorDescription: String? {
        HMError(.notFound).localizedDescription
    }
}

extension HomeKitManager {

    var serviceGroupData: [ServiceGroupData] {
        selectedHome?.serviceGroups.map { group in
            ServiceGroupData(
                uniqueIdentifier: group.uniqueIdentifier,
                name: group.name,
                serviceIds: group.services.map(\.uniqueIdentifier.uuidString)
            )
        } ?? []
    }

    /// HomeKit lets only administrators change the home.
    var canEditHome: Bool {
        guard let home = selectedHome else { return false }
        return home.homeAccessControl(for: home.currentUser).isAdministrator
    }

    // MARK: - Mac2iOS groups

    func createServiceGroup(name: String, serviceIds: [UUID], completion: @escaping (UUID?, String?) -> Void) {
        var newId: UUID?
        changeGroups(completion: { completion(newId, $0) }) { home in
            let group = try await home.addServiceGroup(named: name)
            newId = group.uniqueIdentifier
            for service in self.services(serviceIds) {
                try await group.addService(service)
            }
        }
    }

    func updateServiceGroup(identifier: UUID, name: String, adding: [UUID], removing: [UUID], completion: @escaping (String?) -> Void) {
        changeGroups(completion: completion) { home in
            let group = try self.serviceGroup(identifier, in: home)
            if group.name != name {
                try await group.updateName(name)
            }
            // Add first, so that a group never becomes empty on the way
            for service in self.services(adding) {
                try await group.addService(service)
            }
            for service in self.services(removing) {
                try await group.removeService(service)
            }
        }
    }

    func deleteServiceGroup(identifier: UUID, completion: @escaping (String?) -> Void) {
        changeGroups(completion: completion) { home in
            try await home.removeServiceGroup(self.serviceGroup(identifier, in: home))
        }
    }

    // MARK: - Helpers

    private func serviceGroup(_ identifier: UUID, in home: HMHome) throws -> HMServiceGroup {
        guard let group = home.serviceGroups.first(where: { $0.uniqueIdentifier == identifier }) else {
            throw ServiceGroupError.notFound
        }
        return group
    }

    private func services(_ identifiers: [UUID]) -> [HMService] {
        identifiers.compactMap(findService)
    }

    /// Reloads afterwards either way: HomeKit doesn't tell the app about its own
    /// changes, and a failure can come after some of them went through.
    private func changeGroups(completion: @escaping (String?) -> Void, change: @escaping @MainActor (HMHome) async throws -> Void) {
        Task { @MainActor in
            var failure: String?
            do {
                guard let home = selectedHome else { throw ServiceGroupError.notFound }
                try await change(home)
            } catch {
                failure = error.localizedDescription
            }
            fetchDataAndReloadMenu()
            completion(failure)
        }
    }
}
