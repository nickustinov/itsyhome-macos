//
//  CameraViewController+HomeAssistant.swift
//  Itsyhome
//
//  HA camera loading, snapshot fetching, and streaming
//

import UIKit
import os.log

private let logger = Logger(subsystem: "com.nickustinov.itsyhome", category: "CameraHA")

extension CameraViewController {

    // MARK: - Camera loading

    func loadHACameras() {
        let allCameras = Self.cachedHACameras

        // Apply ordering (same keys as PreferencesManager — no home suffix for HA)
        let order = UserDefaults.standard.stringArray(forKey: "cameraOrder") ?? []
        var ordered: [CameraData] = []
        var remaining = allCameras
        for id in order {
            if let index = remaining.firstIndex(where: { $0.uniqueIdentifier == id }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        ordered.append(contentsOf: remaining)

        // Filter hidden cameras
        let hiddenIds = Set(UserDefaults.standard.stringArray(forKey: "hiddenCameraIds") ?? [])
        haCameras = ordered.filter { !hiddenIds.contains($0.uniqueIdentifier) }

        // Resolve HA overlay data
        resolveHAOverlayData()

        if !hasPendingOrActiveStream && Self.pendingAutoOpenCameraId == nil {
            let height = computeGridHeight()
            macOSController?.resizeCameraPanel(width: gridPanelWidth, height: height, aspectRatio: Self.defaultAspectRatio, isStream: false, animated: false)
        }
    }

    // MARK: - Cached camera data (populated when MenuData arrives)

    private static var _cachedHACameras: [CameraData] = []
    private static let cameraDataLock = NSLock()

    static var cachedHACameras: [CameraData] {
        get {
            cameraDataLock.lock()
            defer { cameraDataLock.unlock() }
            return _cachedHACameras
        }
        set {
            cameraDataLock.lock()
            _cachedHACameras = newValue
            cameraDataLock.unlock()
        }
    }

    private static var _cachedHAMenuData: MenuData?
    private static let menuDataLock = NSLock()

    static var cachedHAMenuData: MenuData? {
        get {
            menuDataLock.lock()
            defer { menuDataLock.unlock() }
            return _cachedHAMenuData
        }
        set {
            menuDataLock.lock()
            _cachedHAMenuData = newValue
            menuDataLock.unlock()
        }
    }

    // MARK: - HA snapshot fetching

    func takeAllHASnapshots() {
        guard let serverURL = HAAuthManager.shared.serverURL,
              let token = HAAuthManager.shared.accessToken else {
            logger.error("HA credentials not available for snapshot fetch")
            return
        }

        for camera in haCameras {
            guard let entityId = camera.entityId,
                  let uuid = UUID(uuidString: camera.uniqueIdentifier) else { continue }

            let snapshotURL = serverURL
                .appendingPathComponent("api/camera_proxy")
                .appendingPathComponent(entityId)

            var request = URLRequest(url: snapshotURL)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 10

            URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
                guard let self = self else { return }

                if let error = error {
                    logger.error("Snapshot fetch failed for \(entityId): \(error.localizedDescription)")
                    return
                }

                guard let data = data,
                      let httpResponse = response as? HTTPURLResponse,
                      200..<300 ~= httpResponse.statusCode,
                      let image = UIImage(data: data) else {
                    logger.warning("Invalid snapshot response for \(entityId)")
                    return
                }

                DispatchQueue.main.async {
                    self.haSnapshotImages[uuid] = image
                    self.snapshotTimestamps[uuid] = Date()
                    self.cacheAspectRatio(from: image, for: uuid)

                    // Reload specific cell if visible
                    if let index = self.haCameras.firstIndex(where: { $0.uniqueIdentifier == uuid.uuidString }) {
                        let indexPath = IndexPath(item: index, section: 0)
                        if self.collectionView.cellForItem(at: indexPath) != nil {
                            self.collectionView.reloadItems(at: [indexPath])
                        }
                    }
                }
            }.resume()
        }
    }

    func startHASnapshotTimer() {
        haSnapshotTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(CameraSnapshotInterval.stored()), repeats: true) { [weak self] _ in
            self?.takeAllHASnapshots()
        }
    }

    // MARK: - HA streaming

    /// Debug flag: set to true to test HLS before WebRTC
    private static let preferHLSOverWebRTC = false

    func startHAStream(cameraId: UUID, entityId: String) {
        // Clean up any existing stream
        cleanupExistingHAStream()

        activeHACameraId = cameraId
        activeHAEntityId = entityId

        macOSController?.notifyStreamStarted(cameraIdentifier: cameraId)

        streamContainerView.isHidden = false
        streamSpinner.startAnimating()
        collectionView.isHidden = true
        showsCameraPin()
        stopSnapshotTimer()

        // Hide HK audio controls (HA audio handled differently)
        audioControlsStack.isHidden = true

        if isDoorbellMode && cameraAspectRatios[cameraId] == nil {
            // Auto-open should wait for a real HA snapshot ratio instead of revealing at the default 16:9 size.
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ratio = await self.resolveInitialHAAspectRatio(cameraId: cameraId, entityId: entityId)
                guard self.activeHACameraId == cameraId, self.activeHAEntityId == entityId else { return }
                let streamHeight = Self.streamWidth / ratio
                self.updatePanelSize(width: Self.streamWidth, height: streamHeight, aspectRatio: ratio, isStream: true, animated: false)
            }
        } else {
            let ratio = cameraAspectRatios[cameraId] ?? Self.defaultAspectRatio
            let streamHeight = Self.streamWidth / ratio
            updatePanelSize(width: Self.streamWidth, height: streamHeight, aspectRatio: ratio, isStream: true, animated: false)
        }

        // Show HA stream overlays
        updateHAStreamOverlays(cameraId: cameraId)

        haStreamTask = Task { @MainActor in
            if Self.preferHLSOverWebRTC {
                let hlsSuccess = await tryHLSStream(entityId: entityId)
                if !hlsSuccess, !Task.isCancelled {
                    logger.info("HLS failed, trying WebRTC for \(entityId)")
                    let webrtcSuccess = await tryWebRTCStream(entityId: entityId)
                    if !webrtcSuccess, !Task.isCancelled {
                        if !self.trySnapshotStream(entityId: entityId) {
                            self.streamSpinner.stopAnimating()
                            self.backToGrid()
                        }
                    }
                }
            } else {
                let webrtcSuccess = await tryWebRTCStream(entityId: entityId)
                if !webrtcSuccess, !Task.isCancelled {
                    logger.info("WebRTC failed, trying HLS for \(entityId)")
                    let hlsSuccess = await tryHLSStream(entityId: entityId)
                    if !hlsSuccess, !Task.isCancelled {
                        if !self.trySnapshotStream(entityId: entityId) {
                            self.streamSpinner.stopAnimating()
                            self.backToGrid()
                        }
                    }
                }
            }
        }
    }

    private func tryWebRTCStream(entityId: String) async -> Bool {
        do {
            let signaling = try await createHASignaling()

            // Fetch client config to check if a data channel is needed (e.g. Nest cameras)
            let dataChannelLabel: String?
            do {
                dataChannelLabel = try await signaling.getWebRTCClientConfig(entityId: entityId)
            } catch {
                logger.info("WebRTC client config unavailable, proceeding without data channel")
                dataChannelLabel = nil
            }
            try Task.checkCancellation()

            let client = WebRTCStreamClient()
            self.webrtcClient = client

            client.onDisconnect = { [weak self, weak client] in
                DispatchQueue.main.async {
                    // A client that was replaced has nothing left to fall back from
                    guard let self = self, let client, self.webrtcClient === client else { return }
                    if self.hlsPlayer != nil { return }
                    // Try snapshot polling fallback before giving up
                    if let entityId = self.activeHAEntityId {
                        if let videoView = self.webrtcClient?.videoView {
                            videoView.removeFromSuperview()
                        }
                        self.webrtcClient = nil
                        if !self.trySnapshotStream(entityId: entityId) {
                            self.backToGrid()
                        }
                    } else {
                        self.backToGrid()
                    }
                }
            }

            try await client.connect(entityId: entityId, signaling: signaling, dataChannelLabel: dataChannelLabel)
            try Task.checkCancellation()

            self.streamSpinner.stopAnimating()

            if let videoView = client.videoView {
                videoView.translatesAutoresizingMaskIntoConstraints = false
                self.zoomScrollView.insertSubview(videoView, at: 0)
                NSLayoutConstraint.activate([
                    videoView.topAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.topAnchor),
                    videoView.leadingAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.leadingAnchor),
                    videoView.trailingAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.trailingAnchor),
                    videoView.bottomAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.bottomAnchor),
                    videoView.widthAnchor.constraint(equalTo: self.zoomScrollView.frameLayoutGuide.widthAnchor),
                    videoView.heightAnchor.constraint(equalTo: self.zoomScrollView.frameLayoutGuide.heightAnchor)
                ])
            }

            audioControlsStack.isHidden = false
            talkButton.isHidden = true
            isMuted = false
            updateMuteButtonState()
            return true

        } catch {
            // Whoever cancelled has cleaned up, and the stream properties may
            // already belong to the next camera
            guard !Task.isCancelled else { return false }
            logger.warning("WebRTC failed: \(error.localizedDescription)")
            webrtcClient?.disconnect()
            webrtcClient = nil
            haSignaling?.disconnect()
            haSignaling = nil
            return false
        }
    }

    private func tryHLSStream(entityId: String) async -> Bool {
        let startTime = CFAbsoluteTimeGetCurrent()
        func elapsed() -> String {
            String(format: "%.1fs", CFAbsoluteTimeGetCurrent() - startTime)
        }

        do {
            logger.info("[HLS \(elapsed())] Connecting signaling...")
            let signaling = try await createHASignaling()

            logger.info("[HLS \(elapsed())] Requesting stream URL...")
            let hlsURL = try await signaling.getHLSStreamURL(entityId: entityId)
            try Task.checkCancellation()

            var fullURL = hlsURL
            if hlsURL.host == nil, let serverURL = HAAuthManager.shared.serverURL {
                fullURL = serverURL.appendingPathComponent(hlsURL.path)
            }
            logger.info("[HLS \(elapsed())] Got URL: \(fullURL.absoluteString)")

            let player = HLSStreamPlayer()
            self.hlsPlayer = player

            player.onReady = { [weak self, weak player] in
                guard let self, let player, self.hlsPlayer === player else { return }
                logger.info("[HLS \(elapsed())] Stream ready to play")
                self.streamSpinner.stopAnimating()
            }

            player.onError = { [weak self, weak player] error in
                logger.error("[HLS \(elapsed())] Error: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    guard let self, let player, self.hlsPlayer === player else { return }
                    self.backToGrid()
                }
            }

            logger.info("[HLS \(elapsed())] Starting playback...")
            player.play(url: fullURL)

            if let videoView = player.view {
                logger.info("[HLS \(elapsed())] Adding video view to container")
                videoView.translatesAutoresizingMaskIntoConstraints = false
                self.zoomScrollView.insertSubview(videoView, at: 0)
                NSLayoutConstraint.activate([
                    videoView.topAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.topAnchor),
                    videoView.leadingAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.leadingAnchor),
                    videoView.trailingAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.trailingAnchor),
                    videoView.bottomAnchor.constraint(equalTo: self.zoomScrollView.contentLayoutGuide.bottomAnchor),
                    videoView.widthAnchor.constraint(equalTo: self.zoomScrollView.frameLayoutGuide.widthAnchor),
                    videoView.heightAnchor.constraint(equalTo: self.zoomScrollView.frameLayoutGuide.heightAnchor)
                ])
                // Bring spinner to front so it's visible over video
                self.streamContainerView.bringSubviewToFront(self.streamSpinner)
            } else {
                logger.error("[HLS \(elapsed())] No video view available!")
            }

            audioControlsStack.isHidden = false
            talkButton.isHidden = true
            isMuted = false
            updateMuteButtonState()
            logger.info("[HLS \(elapsed())] Setup complete, returning true")
            return true

        } catch {
            guard !Task.isCancelled else { return false }
            logger.warning("[HLS \(elapsed())] Failed: \(error.localizedDescription)")
            hlsPlayer?.stop()
            hlsPlayer = nil
            haSignaling?.disconnect()
            haSignaling = nil
            return false
        }
    }

    func cleanupExistingHAStream() {
        haStreamTask?.cancel()
        haStreamTask = nil
        activeHACameraId = nil
        activeHAEntityId = nil

        if let videoView = webrtcClient?.videoView {
            videoView.removeFromSuperview()
        }
        webrtcClient?.disconnect()
        webrtcClient = nil

        if let videoView = hlsPlayer?.view {
            videoView.removeFromSuperview()
        }
        hlsPlayer?.stop()
        hlsPlayer = nil

        snapshotStreamTimer?.invalidate()
        snapshotStreamTimer = nil
        snapshotStreamImageView?.removeFromSuperview()
        snapshotStreamImageView = nil

        haSignaling?.disconnect()
        haSignaling = nil
    }

    // MARK: - Snapshot stream fallback

    private func resolveInitialHAAspectRatio(cameraId: UUID, entityId: String) async -> CGFloat {
        if let cachedRatio = cameraAspectRatios[cameraId] {
            return cachedRatio
        }

        guard let image = await fetchHASnapshotImage(entityId: entityId, timeoutInterval: 1.5) else {
            return Self.defaultAspectRatio
        }

        await MainActor.run {
            self.haSnapshotImages[cameraId] = image
            self.snapshotTimestamps[cameraId] = Date()
            self.cacheAspectRatio(from: image, for: cameraId)
        }

        let ratio = image.size.width / image.size.height
        if ratio > 0.3 && ratio < 4.0 {
            return ratio
        }
        return Self.defaultAspectRatio
    }

    private func fetchHASnapshotImage(entityId: String, timeoutInterval: TimeInterval) async -> UIImage? {
        guard let serverURL = HAAuthManager.shared.serverURL,
              let token = HAAuthManager.shared.accessToken else { return nil }

        let snapshotURL = serverURL
            .appendingPathComponent("api/camera_proxy")
            .appendingPathComponent(entityId)

        var request = URLRequest(url: snapshotURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = timeoutInterval

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  200..<300 ~= httpResponse.statusCode else {
                return nil
            }
            return UIImage(data: data)
        } catch {
            logger.debug("Initial HA snapshot ratio fetch failed for \(entityId): \(error.localizedDescription)")
            return nil
        }
    }

    func trySnapshotStream(entityId: String) -> Bool {
        guard let serverURL = HAAuthManager.shared.serverURL,
              let token = HAAuthManager.shared.accessToken else { return false }

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .black
        imageView.translatesAutoresizingMaskIntoConstraints = false
        zoomScrollView.insertSubview(imageView, at: 0)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: zoomScrollView.contentLayoutGuide.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: zoomScrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: zoomScrollView.contentLayoutGuide.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: zoomScrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: zoomScrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: zoomScrollView.frameLayoutGuide.heightAnchor)
        ])

        snapshotStreamImageView = imageView

        // Use cached snapshot as initial image while first poll loads
        if let cameraId = activeHACameraId, let cached = haSnapshotImages[cameraId] {
            imageView.image = cached
            streamSpinner.stopAnimating()
        }

        // Start 1-second polling timer
        snapshotStreamTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.fetchSnapshotStreamImage(entityId: entityId, serverURL: serverURL, token: token)
        }

        // Fetch immediately
        fetchSnapshotStreamImage(entityId: entityId, serverURL: serverURL, token: token)

        audioControlsStack.isHidden = true
        logger.info("Started snapshot polling fallback for \(entityId)")
        return true
    }

    private func fetchSnapshotStreamImage(entityId: String, serverURL: URL, token: String) {
        guard let imageView = snapshotStreamImageView else { return }
        let snapshotURL = serverURL
            .appendingPathComponent("api/camera_proxy")
            .appendingPathComponent(entityId)

        var request = URLRequest(url: snapshotURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 5

        URLSession.shared.dataTask(with: request) { [weak self, weak imageView] data, response, error in
            guard let self = self else { return }

            guard let data = data,
                  let httpResponse = response as? HTTPURLResponse,
                  200..<300 ~= httpResponse.statusCode,
                  let image = UIImage(data: data) else {
                return
            }

            DispatchQueue.main.async {
                // Reopening the same camera starts a fresh polling session.
                guard let imageView, self.snapshotStreamImageView === imageView,
                      self.activeHAEntityId == entityId else { return }
                imageView.image = image
                self.streamSpinner.stopAnimating()

                // Update aspect ratio from fresh snapshot
                if let cameraId = self.activeHACameraId {
                    self.cacheAspectRatio(from: image, for: cameraId)
                }
            }
        }.resume()
    }

    private func createHASignaling() async throws -> HACameraSignaling {
        try Task.checkCancellation()
        let signaling = HACameraSignaling()
        do {
            try await signaling.connect()
            try Task.checkCancellation()
        } catch {
            signaling.disconnect()
            throw error
        }
        self.haSignaling = signaling
        return signaling
    }
}
