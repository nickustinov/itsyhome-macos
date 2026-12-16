//
//  MacAudioInputDetector.swift
//  macOSBridge
//
//  Detects whether any non-excluded process is actively capturing from a
//  microphone using CoreAudio's macOS 14.2+ Process Object List.
//  Zero TCC prompts and zero background work when stopped.
//

import AppKit
import CoreAudio
import Foundation
import os.log

final class MacAudioInputDetector {

    private let logger = Logger(subsystem: "com.nickustinov.itsyhome.macOSBridge", category: "MacAudioInputDetector")
    private let queue = DispatchQueue(label: "com.nickustinov.itsyhome.macAudioInputDetector")

    private var isRunning = false
    private var observedProcessIds: [AudioObjectID] = []
    private var processListBlock: AudioObjectPropertyListenerBlock?
    private var processInputBlock: AudioObjectPropertyListenerBlock?

    /// Called on the main queue whenever the list of actively capturing processes changes.
    var onProcessesChanged: (([AudioInputProcessInfo]) -> Void)?

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            guard MacSensorKind.microphone.isSupportedOnCurrentOS else {
                self.logger.info("Microphone sensor requires macOS 14.2 or later")
                return
            }
            self.isRunning = true

            let listBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.refreshProcessListenersAndNotify()
            }
            self.processListBlock = listBlock

            var listProp = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let status = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &listProp,
                self.queue,
                listBlock
            )
            if status != noErr {
                self.logger.error("Failed to observe CoreAudio process list: \(status)")
            }

            let inputBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.notifyCurrentProcesses()
            }
            self.processInputBlock = inputBlock

            self.refreshProcessListenersAndNotify()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.isRunning = false
            self.detachAllListeners()
        }
    }

    /// Synchronous snapshot of currently capturing processes (safe to call from main actor on wake/start).
    func currentCapturingProcesses() -> [AudioInputProcessInfo] {
        guard MacSensorKind.microphone.isSupportedOnCurrentOS else { return [] }
        return Self.queryCapturingProcesses()
    }

    // MARK: - Listeners (queue-confined)

    private func detachAllListeners() {
        if let listBlock = processListBlock {
            var listProp = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &listProp,
                queue,
                listBlock
            )
            processListBlock = nil
        }
        detachProcessInputListeners()
        processInputBlock = nil
    }

    private func detachProcessInputListeners() {
        guard let inputBlock = processInputBlock else {
            observedProcessIds.removeAll()
            return
        }
        var inputProp = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for pidObj in observedProcessIds {
            AudioObjectRemovePropertyListenerBlock(pidObj, &inputProp, queue, inputBlock)
        }
        observedProcessIds.removeAll()
    }

    private func refreshProcessListenersAndNotify() {
        guard isRunning, let inputBlock = processInputBlock else { return }
        detachProcessInputListeners()

        let currentIds = Self.fetchProcessObjectIDs()
        var inputProp = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for objId in currentIds {
            let st = AudioObjectAddPropertyListenerBlock(objId, &inputProp, queue, inputBlock)
            if st == noErr {
                observedProcessIds.append(objId)
            }
        }
        notifyCurrentProcesses()
    }

    private func notifyCurrentProcesses() {
        guard isRunning else { return }
        let capturing = Self.queryCapturingProcesses()
        DispatchQueue.main.async { [weak self] in
            self?.onProcessesChanged?(capturing)
        }
    }

    // MARK: - CoreAudio queries

    private static func fetchProcessObjectIDs() -> [AudioObjectID] {
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &dataSize, &ids
        ) == noErr else {
            return []
        }
        return ids
    }

    private static func queryCapturingProcesses() -> [AudioInputProcessInfo] {
        let ids = fetchProcessObjectIDs()
        guard !ids.isEmpty else { return [] }

        var result: [AudioInputProcessInfo] = []
        for objId in ids {
            var runningInput: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var inputProp = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(objId, &inputProp, 0, nil, &size, &runningInput) == noErr,
                  runningInput != 0 else {
                continue
            }

            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidProp = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(objId, &pidProp, 0, nil, &pidSize, &pid)

            let bundleId = fetchStringProperty(objId, selector: kAudioProcessPropertyBundleID) ?? ""
            let appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
            let inputDevices = fetchInputDeviceNames(for: objId)

            result.append(AudioInputProcessInfo(
                pid: pid,
                bundleId: bundleId,
                appName: appName,
                inputDeviceNames: inputDevices
            ))
        }
        return result
    }

    private static func fetchInputDeviceNames(for processObject: AudioObjectID) -> [String] {
        var devProp = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyDevices,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(processObject, &devProp, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var deviceIds = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(processObject, &devProp, 0, nil, &dataSize, &deviceIds) == noErr else {
            return []
        }
        return deviceIds.compactMap { fetchStringProperty($0, selector: kAudioObjectPropertyName) }
    }

    private static func fetchStringProperty(_ objectId: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var prop = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectId, &prop, 0, nil, &size, &cfStr) == noErr,
              let str = cfStr?.takeRetainedValue() as String? else {
            return nil
        }
        return str
    }
}
