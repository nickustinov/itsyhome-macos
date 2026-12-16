//
//  MacCameraDetector.swift
//  macOSBridge
//
//  Detects whether any camera (built-in, USB, Continuity, virtual) is currently
//  in use via CoreMediaIO's kCMIODevicePropertyDeviceIsRunningSomewhere.
//  Never opens a capture session or prompts TCC; zero background work when stopped.
//

import CoreMediaIO
import Foundation
import os.log

final class MacCameraDetector {

    private let logger = Logger(subsystem: "com.nickustinov.itsyhome.macOSBridge", category: "MacCameraDetector")
    private let queue = DispatchQueue(label: "com.nickustinov.itsyhome.macCameraDetector")

    private var isRunning = false
    private var observedDeviceIds: [CMIODeviceID] = []
    private var devicesListBlock: CMIOObjectPropertyListenerBlock?
    private var deviceRunningBlock: CMIOObjectPropertyListenerBlock?

    /// Called on the main queue whenever camera usage changes.
    var onCameraUsageChanged: ((Bool) -> Void)?

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true

            let listBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.refreshDeviceListenersAndNotify()
            }
            self.devicesListBlock = listBlock

            var listProp = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            let status = CMIOObjectAddPropertyListenerBlock(
                CMIOObjectID(kCMIOObjectSystemObject),
                &listProp,
                self.queue,
                listBlock
            )
            if status != noErr {
                self.logger.error("Failed to observe CMIO device list: \(status)")
            }

            let runBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.notifyCurrentState()
            }
            self.deviceRunningBlock = runBlock

            self.refreshDeviceListenersAndNotify()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.isRunning = false
            self.detachAllListeners()
        }
    }

    /// Synchronous snapshot of whether any camera is running right now.
    func isAnyCameraInUse() -> Bool {
        Self.queryAnyCameraRunning()
    }

    // MARK: - Listeners (queue-confined)

    private func detachAllListeners() {
        if let listBlock = devicesListBlock {
            var listProp = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            CMIOObjectRemovePropertyListenerBlock(
                CMIOObjectID(kCMIOObjectSystemObject),
                &listProp,
                queue,
                listBlock
            )
            devicesListBlock = nil
        }
        detachDeviceListeners()
        deviceRunningBlock = nil
    }

    private func detachDeviceListeners() {
        guard let runBlock = deviceRunningBlock else {
            observedDeviceIds.removeAll()
            return
        }
        var runProp = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for devId in observedDeviceIds {
            CMIOObjectRemovePropertyListenerBlock(devId, &runProp, queue, runBlock)
        }
        observedDeviceIds.removeAll()
    }

    private func refreshDeviceListenersAndNotify() {
        guard isRunning, let runBlock = deviceRunningBlock else { return }
        detachDeviceListeners()

        let devices = Self.fetchDeviceIDs()
        var runProp = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for devId in devices {
            let st = CMIOObjectAddPropertyListenerBlock(devId, &runProp, queue, runBlock)
            if st == noErr {
                observedDeviceIds.append(devId)
            }
        }
        notifyCurrentState()
    }

    private func notifyCurrentState() {
        guard isRunning else { return }
        let active = Self.queryAnyCameraRunning()
        DispatchQueue.main.async { [weak self] in
            self?.onCameraUsageChanged?(active)
        }
    }

    // MARK: - CMIO queries

    private static func fetchDeviceIDs() -> [CMIODeviceID] {
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, dataSize, &used, &devices
        ) == noErr else {
            return []
        }
        return devices
    }

    private static func queryAnyCameraRunning() -> Bool {
        let devices = fetchDeviceIDs()
        var runProp = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for devId in devices {
            var running: UInt32 = 0
            var used: UInt32 = 0
            let status = CMIOObjectGetPropertyData(
                devId, &runProp, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running
            )
            if status == noErr && running != 0 {
                return true
            }
        }
        return false
    }
}
