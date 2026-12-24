//
//  CameraStreamEngine.swift
//  Itsyhome
//
//  Concurrent HomeKit camera stream lifecycle for the multi-stream grid
//

import UIKit
import HomeKit

protocol CameraStreamEngineDelegate: AnyObject {
    func streamEngine(_ engine: CameraStreamEngine, didStartStreamFor cameraId: UUID)
    func streamEngine(_ engine: CameraStreamEngine, didStopStreamFor cameraId: UUID, error: Error?)
}

/// Owns every live HomeKit camera stream and its render view, independent of
/// cell/view churn. Streams are reused across quick panel reopens (release
/// grace) because cameras hold a couple of session slots that drain slowly –
/// stop/start cycling stacks draining sessions until the camera degrades.
/// Each camera keeps one persistent HMCameraView that is reparented rather
/// than recreated: binding a running stream into a fresh view degrades
/// playback. The HMCameraStream is only adopted in the delegate callback –
/// the one on the control can be stale right after a stop.
final class CameraStreamEngine: NSObject {

    static let releaseGrace: TimeInterval = 10

    weak var delegate: CameraStreamEngineDelegate?

    private var streams: [UUID: HMCameraStream] = [:]
    private var controls: [UUID: HMCameraStreamControl] = [:]
    private var renderViews: [UUID: HMCameraView] = [:]
    private var releaseWorkItem: DispatchWorkItem?
    /// Controls whose stop confirmation hasn't arrived yet. Restarting the
    /// same control before its async didStop lands lets that confirmation
    /// tear down the new session, so restarts are queued behind it.
    private var stoppingControls: [ObjectIdentifier: UUID] = [:]
    private var pendingRestarts: [UUID: HMAccessory] = [:]
    /// Camera of every control this engine has started, kept after release so
    /// a session that finishes negotiating once nobody owns it can be stopped.
    private var cameraIdsByControl: [ObjectIdentifier: UUID] = [:]
    /// Negotiation watchdogs. Battery doorbells (e.g. Aqara G4) sleep, and a
    /// start against a mid-wake camera can hang without any delegate
    /// callback. The first timeout retries once – the failed attempt usually
    /// woke the camera – and the second reports a failure instead of leaving
    /// an eternal spinner.
    private var startTimeouts: [UUID: DispatchWorkItem] = [:]
    private var retriedCameras: Set<UUID> = []
    static let startTimeout: TimeInterval = 10

    func stream(for cameraId: UUID) -> HMCameraStream? { streams[cameraId] }
    func control(for cameraId: UUID) -> HMCameraStreamControl? { controls[cameraId] }

    /// The camera's persistent render view, only once its stream is live.
    func liveRenderView(for cameraId: UUID) -> HMCameraView? {
        guard streams[cameraId] != nil else { return nil }
        return renderView(for: cameraId)
    }

    private func renderView(for cameraId: UUID) -> HMCameraView {
        if let view = renderViews[cameraId] { return view }
        let view = HMCameraView()
        view.isUserInteractionEnabled = false
        renderViews[cameraId] = view
        return view
    }

    func startStreams(for accessories: [HMAccessory]) {
        for accessory in accessories {
            startStream(for: accessory)
        }
    }

    /// Whether the accessory can stream at all (some cameras are snapshot-only).
    func canStream(_ accessory: HMAccessory) -> Bool {
        accessory.cameraProfiles?.first?.streamControl != nil
    }

    /// Never cancels a scheduled release: only the panel showing does that.
    /// Deferred restarts (watchdog retry, restarts queued behind a stop) can
    /// land inside the release grace, and cancelling it there left every grid
    /// stream running with the panel closed (#177).
    func startStream(for accessory: HMAccessory) {
        let cameraId = accessory.uniqueIdentifier
        guard controls[cameraId] == nil else { return } // live or negotiating
        guard let control = accessory.cameraProfiles?.first?.streamControl else { return }
        if stoppingControls[ObjectIdentifier(control)] != nil {
            // The control is still tearing down its previous session – queue
            // the restart behind the stop confirmation.
            pendingRestarts[cameraId] = accessory
            return
        }
        controls[cameraId] = control
        cameraIdsByControl[ObjectIdentifier(control)] = cameraId
        control.delegate = self
        control.startStream()
        scheduleStartTimeout(for: accessory)
    }

    private func scheduleStartTimeout(for accessory: HMAccessory) {
        let cameraId = accessory.uniqueIdentifier
        startTimeouts[cameraId]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.startTimeouts.removeValue(forKey: cameraId)
            guard self.streams[cameraId] == nil, self.controls[cameraId] != nil else { return }
            if self.retriedCameras.insert(cameraId).inserted {
                // First hang usually means the camera was asleep and the
                // attempt woke it – tear the session down and try once more.
                self.pendingRestarts[cameraId] = accessory
                self.stopStream(for: cameraId)
            } else {
                self.retriedCameras.remove(cameraId)
                self.stopStream(for: cameraId)
                let error = NSError(domain: "CameraStreamEngine", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Stream negotiation timed out"
                ])
                self.delegate?.streamEngine(self, didStopStreamFor: cameraId, error: error)
            }
        }
        startTimeouts[cameraId] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startTimeout, execute: item)
    }

    /// Stops streams for cameras that are no longer in the visible set
    /// (hidden by the user, removed from the home).
    func stopStreams(notIn keep: Set<UUID>) {
        pendingRestarts = pendingRestarts.filter { keep.contains($0.key) }
        retriedCameras.formIntersection(keep)
        for cameraId in controls.keys where !keep.contains(cameraId) {
            stopStream(for: cameraId)
        }
    }

    func setAudio(_ setting: HMCameraAudioStreamSetting, for cameraId: UUID) {
        streams[cameraId]?.updateAudioStreamSetting(setting) { _ in }
    }

    /// Keeps sessions alive briefly after the panel hides so reopening is
    /// instant and open/close churn doesn't accumulate draining sessions.
    func scheduleRelease() {
        releaseWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.stopAll() }
        releaseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseGrace, execute: item)
    }

    func cancelScheduledRelease() {
        releaseWorkItem?.cancel()
        releaseWorkItem = nil
    }

    func stopAll() {
        cancelScheduledRelease()
        pendingRestarts.removeAll()
        retriedCameras.removeAll()
        for cameraId in Array(controls.keys) {
            stopStream(for: cameraId)
        }
    }

    private func stopStream(for cameraId: UUID) {
        startTimeouts.removeValue(forKey: cameraId)?.cancel()
        guard let control = controls.removeValue(forKey: cameraId) else { return }
        streams.removeValue(forKey: cameraId)
        renderViews[cameraId]?.cameraSource = nil
        beginStop(control, cameraId: cameraId)
    }

    /// Stops the control's session. Keeps the delegate so the stop
    /// confirmation is observed and any queued restart of this control runs
    /// strictly after it.
    private func beginStop(_ control: HMCameraStreamControl, cameraId: UUID) {
        let key = ObjectIdentifier(control)
        stoppingControls[key] = cameraId
        control.stopStream()
        // Safety net: if HomeKit never confirms the stop, release the queue
        // after a beat instead of wedging the camera forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, let cameraId = self.stoppingControls.removeValue(forKey: key) else { return }
            if let accessory = self.pendingRestarts.removeValue(forKey: cameraId) {
                self.startStream(for: accessory)
            }
        }
    }

    private func cameraId(for control: HMCameraStreamControl) -> UUID? {
        controls.first { $0.value === control }?.key
    }
}

// MARK: - HMCameraStreamControlDelegate

extension CameraStreamEngine: HMCameraStreamControlDelegate {

    func cameraStreamControlDidStartStream(_ cameraStreamControl: HMCameraStreamControl) {
        DispatchQueue.main.async {
            guard let cameraId = self.cameraId(for: cameraStreamControl) else {
                // The session finished negotiating after its camera was
                // released (stopped mid-negotiation, or the stop safety net
                // already gave up on it). Nobody owns it, so stop it instead
                // of leaving the camera streaming (#177).
                if let orphanId = self.cameraIdsByControl[ObjectIdentifier(cameraStreamControl)] {
                    self.beginStop(cameraStreamControl, cameraId: orphanId)
                }
                return
            }
            guard let stream = cameraStreamControl.cameraStream else { return }
            self.startTimeouts.removeValue(forKey: cameraId)?.cancel()
            self.retriedCameras.remove(cameraId)
            self.streams[cameraId] = stream
            // Grid streams play muted; the detail view opts into audio.
            stream.updateAudioStreamSetting(.muted) { _ in }
            self.renderView(for: cameraId).cameraSource = stream
            self.delegate?.streamEngine(self, didStartStreamFor: cameraId)
        }
    }

    func cameraStreamControl(_ cameraStreamControl: HMCameraStreamControl, didStopStreamWithError error: Error?) {
        DispatchQueue.main.async {
            // A stop we initiated ourselves: run any queued restart, and
            // never touch the maps – they may already hold the new session.
            if let cameraId = self.stoppingControls.removeValue(forKey: ObjectIdentifier(cameraStreamControl)) {
                if let accessory = self.pendingRestarts.removeValue(forKey: cameraId) {
                    self.startStream(for: accessory)
                }
                return
            }
            guard let cameraId = self.cameraId(for: cameraStreamControl) else { return }
            self.controls.removeValue(forKey: cameraId)
            self.streams.removeValue(forKey: cameraId)
            self.renderViews[cameraId]?.cameraSource = nil
            self.delegate?.streamEngine(self, didStopStreamFor: cameraId, error: error)
        }
    }
}
