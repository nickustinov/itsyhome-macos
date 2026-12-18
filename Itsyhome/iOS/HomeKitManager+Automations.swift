//
//  HomeKitManager+Automations.swift
//  Itsyhome
//
//  The automations that run on the home hub
//

import Foundation
import HomeKit

extension HomeKitManager {

    // MARK: - Mac2iOS automations

    func automationsJSON() -> String? {
        guard let home = selectedHome else { return nil }
        return Self.encode(HomeKitAutomationReader(home: home).data)
    }

    func saveAutomation(_ changeJSON: String, completion: @escaping (String?) -> Void) {
        changeAutomations(completion: completion) { home in
            let change: HomeAutomationChange = try Self.decode(changeJSON)
            let trigger = try change.original.map { try self.trigger($0.id, in: home) }
            let source = try change.source.map { try self.trigger($0, in: home) }
            try await HomeAutomationSaver.save(
                change,
                existing: trigger.map { HomeKitAutomationStore(home: home, trigger: $0, actionsName: change.actionsName) },
                new: HomeKitAutomationStore(home: home, keptFrom: trigger ?? source, actionsName: change.actionsName)
            )
        }
    }

    func deleteAutomation(identifier: UUID, completion: @escaping (String?) -> Void) {
        changeAutomations(completion: completion) { home in
            try await HomeKitAutomationStore(home: home, trigger: self.trigger(identifier.uuidString, in: home)).remove()
        }
    }

    /// Runs the actions as the hub would, whether they're saved or not.
    func runAutomationActions(_ actionsJSON: String, completion: @escaping (String?) -> Void) {
        Task { @MainActor in
            do {
                guard let home = selectedHome else { throw HomeKitAutomationError.notFound }
                let actions: [HomeAutomation.Action] = try Self.decode(actionsJSON)
                for action in actions {
                    try await run(action, in: home)
                }
                completion(nil)
            } catch {
                completion(error.localizedDescription)
            }
        }
    }

    @MainActor
    private func run(_ action: HomeAutomation.Action, in home: HMHome) async throws {
        switch action {
        case .scene(let id):
            guard let scene = home.actionSets.first(where: { $0.uniqueIdentifier.uuidString == id }) else { throw HomeKitAutomationError.notFound }
            try await home.executeActionSet(scene)
        case .set(let id, let value):
            guard let characteristic = id.uuid.flatMap(findCharacteristic) else { throw HomeKitAutomationError.notFound }
            try await characteristic.writeValue(characteristic.number(value))
        }
    }

    // MARK: - Helpers

    private func trigger(_ id: String, in home: HMHome) throws -> HMTrigger {
        guard let trigger = home.triggers.first(where: { $0.uniqueIdentifier.uuidString == id }) else { throw HomeKitAutomationError.notFound }
        return trigger
    }

    /// Tells about the change either way: HomeKit doesn't report the app's own,
    /// and a failure can come after some of them went through.
    private func changeAutomations(completion: @escaping (String?) -> Void, change: @escaping @MainActor (HMHome) async throws -> Void) {
        Task { @MainActor in
            var failure: String?
            do {
                guard let home = selectedHome else { throw HomeKitAutomationError.notFound }
                try await change(home)
            } catch {
                failure = ((error as? HomeAutomationSaveError)?.reason ?? error).localizedDescription
            }
            NotificationCenter.default.post(name: .homeAutomationsDidChange, object: nil)
            completion(failure)
        }
    }

    private static func encode(_ value: some Encodable) -> String? {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}

// MARK: - Scenes that hold actions

extension HMHome {

    /// Apple's hidden kind, or a scene that Itsyhome made for the purpose.
    func holdsActions(_ actionSet: HMActionSet) -> Bool {
        actionSet.actionSetType == HMActionSetTypeTriggerOwned || isRegistered(actionSet)
    }

    /// Whether another automation uses it too. Apple Home lists Itsyhome's as
    /// scenes, so someone can pick one there.
    func isShared(_ actionSet: HMActionSet, besides trigger: HMTrigger) -> Bool {
        triggers.contains { other in
            other.uniqueIdentifier != trigger.uniqueIdentifier && other.actionSets.contains { $0.uniqueIdentifier == actionSet.uniqueIdentifier }
        }
    }

    func isRegistered(_ actionSet: HMActionSet) -> Bool {
        AutomationSceneRegistry.shared.isRegistered(id: actionSet.uniqueIdentifier.uuidString, name: actionSet.name, home: name)
    }
}
