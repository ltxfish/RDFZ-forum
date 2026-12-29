// iOS counterpart to campus.video.local + campus.media.playback. The shared
// Dart coordinator continues to own a single local playback lease.
import AVFoundation
import CoreVideo
import Darwin
import Flutter
import ImageIO
import QuartzCore
import UIKit

final class CampusVideoBridge {
    private let paths: CampusMediaPaths
    private let textures: FlutterTextureRegistry
    private let video: FlutterMethodChannel
    private let playback: FlutterMethodChannel
    private let io = DispatchQueue(label: "campus.media.poster", qos: .utility)
    private var sessions: [Int64: Session] = [:] // accessed on platform thread
    private var observers: [NSObjectProtocol] = []
    private var suspendedIDs: Set<Int64> = []
    private var focused = false
    private var closed = false
    private let preference = "campus.media.dataSaver"

    init(messenger: FlutterBinaryMessenger, textures: FlutterTextureRegistry, paths: CampusMediaPaths) {
        self.paths = paths
        self.textures = textures
        video = FlutterMethodChannel(name: "campus.video.local", binaryMessenger: messenger)
        playback = FlutterMethodChannel(name: "campus.media.playback", binaryMessenger: messenger)
        video.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(FlutterError(code: "video", message: "播放器已关闭", details: nil)); return }
            self.handleVideo(call, result)
        }
        playback.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(FlutterError(code: "media", message: "媒体已关闭", details: nil)); return }
            self.handlePlayback(call, result)
        }
        // Muted auto-play must not seize another application's audio. Only
        // requestFocus switches to the explicit movie-playback session.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.suspend(release: false)
        })
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.suspend(release: true)
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notice in
            guard let raw = notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            self?.loseFocus(interrupted: true)
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notice in
            guard let raw = notice.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self?.loseFocus()
        })
    }

    private func handlePlayback(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        guard !closed else { reply(error("媒体已关闭")); return }
        switch call.method {
        case "readDataSaver":
            reply(UserDefaults.standard.bool(forKey: preference))
        case "setDataSaver":
            guard let value = call.arguments as? Bool else { reply(error("设置无效")); return }
            UserDefaults.standard.set(value, forKey: preference)
            reply(nil)
        case "requestFocus":
            reply(acquireFocus())
        case "abandonFocus":
            abandonFocus()
            reply(nil)
        case "posterInfo":
            guard let path = call.arguments as? String,
                  let source = paths.video(path, account: nil) else { reply([String: Any]()); return }
            io.async { [weak self] in
                guard let self = self else { DispatchQueue.main.async { reply([String: Any]()) }; return }
                let answer = self.posterInfo(source)
                DispatchQueue.main.async { reply(self.closed ? [String: Any]() : answer) }
            }
        default:
            reply(FlutterMethodNotImplemented)
        }
    }

    private func acquireFocus() -> Bool {
        if focused { return true }
        guard UIApplication.shared.applicationState == .active else { return false }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            focused = true
            return true
        } catch {
            return false
        }
    }

    private func abandonFocus() {
        guard focused else { return }
        focused = false
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient, mode: .default)
    }

    private func loseFocus(interrupted: Bool = false) {
        guard focused || interrupted && !sessions.isEmpty else { return }
        // Native silence precedes the async Flutter callback. An actual
        // interruption pauses playback; unplugging headphones merely mutes.
        // Neither resumes audible playback without a new user intent.
        for player in sessions.values {
            player.mute()
            if interrupted { player.pause() }
        }
        abandonFocus()
        if !closed { playback.invokeMethod("focusLost", arguments: nil) }
    }

    private func suspend(release: Bool) {
        loseFocus()
        let active = Array(sessions.values)
        if release {
            // A queued status callback for the former lease can arrive even
            // after the OS foregrounds. Keep only tiny ID tombstones until
            // Dart disposes them (bounded, no player or pixels retained).
            suspendedIDs.formUnion(sessions.keys)
            if suspendedIDs.count > 4 { suspendedIDs = Set(suspendedIDs.sorted().suffix(4)) }
            sessions.removeAll()
            for session in active { session.close(suspended: true) }
        } else {
            // The actual pinned Flutter external texture caches its previous
            // pixel buffer if copyPixelBuffer returns nil. Clear it with
            // an opaque replacement while keeping a truthful paused state.
            // A failed replacement retires the actual texture instead.
            for (id, session) in Array(sessions) {
                if !session.suspend() {
                    sessions.removeValue(forKey: id)
                    suspendedIDs.insert(id)
                    session.close(suspended: true)
                }
            }
            if suspendedIDs.count > 4 { suspendedIDs = Set(suspendedIDs.sorted().suffix(4)) }
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        video.setMethodCallHandler(nil)
        playback.setMethodCallHandler(nil)
        suspend(release: true)
        abandonFocus()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }

    private func error(_ message: String) -> FlutterError {
        FlutterError(code: "video", message: message, details: nil)
    }

    private func handleVideo(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        guard !closed, let args = call.arguments as? [String: Any],
              let id = (args["id"] as? NSNumber)?.int64Value else { reply(error("视频会话无效")); return }
        if call.method == "dispose" {
            suspendedIDs.remove(id)
            sessions.removeValue(forKey: id)?.close()
            reply(nil)
            return
        }
        if call.method == "open" {
            // The shared coordinator releases first. A second simultaneous
            // decoder lease is not a valid request even if the path differs.
            guard UIApplication.shared.applicationState == .active else {
                reply(FlutterError(code: "video_suspended", message: "播放器未在前台", details: nil)); return
            }
            guard sessions.isEmpty, let path = args["path"] as? String else { reply(error("视频暂不可用")); return }
            let account = args["account"] as? String
            guard args["account"] == nil || account != nil,
                  let source = paths.video(path, account: account),
                  let bytes = try? paths.size(source), bytes > 0, bytes <= CampusMediaPaths.fileLimit else {
                reply(error("本机视频不可用")); return
            }
            let session = Session(registry: textures, source: source, result: reply)
            sessions[id] = session
            session.onFailed = { [weak self, weak session] in
                guard let self = self, let session = session, self.sessions[id] === session else { return }
                self.sessions.removeValue(forKey: id)
                session.close()
            }
            session.prepare()
            return
        }
        guard let session = sessions[id], session.ready, !session.failed else {
            if UIApplication.shared.applicationState != .active || suspendedIDs.contains(id) {
                reply(FlutterError(code: "video_suspended", message: "播放器未在前台", details: nil))
            } else { reply(error("视频暂不可用")) }
            return
        }
        let value = (args["value"] as? NSNumber)?.doubleValue
        switch call.method {
        case "play":
            guard UIApplication.shared.applicationState == .active else {
                reply(FlutterError(code: "video_suspended", message: "播放器未在前台", details: nil)); return
            }
            session.play()
        case "pause":
            session.pause()
        case "gain":
            guard let value = value, value.isFinite, value >= 0, value <= 1,
                  value == 0 || focused else {
                // Gain may be stored while paused before a Dart focus request.
                // Native must remain silent until requestFocus succeeds.
                if let value = value, value > 0, value <= 1, !session.wantsPlay {
                    session.setGain(Float(value), audible: false)
                    reply(session.status())
                    return
                }
                reply(error("音量设置无效或未获得音频焦点")); return
            }
            session.setGain(Float(value), audible: focused)
        case "repeat":
            guard value == 0 || value == 1 else { reply(error("循环设置无效")); return }
            session.looping = value == 1
        case "speed":
            guard let value = value, value.isFinite, value >= 0.5, value <= 2 else { reply(error("播放速度无效")); return }
            session.setSpeed(Float(value))
        case "seek":
            guard let value = value, value.isFinite, value >= 0 else { reply(error("播放位置无效")); return }
            session.seek(milliseconds: Int64(min(value, Double(session.duration))), reply: reply)
            return
        case "status":
            break
        default:
            reply(FlutterMethodNotImplemented)
            return
        }
        // play() applies pending gain only after the explicit focus result.
        if call.method == "play" { session.applyGain(audible: focused) }
        reply(session.status())
    }

    // The optional poster is generated only at import using bounded pixels.
    // Loading a poster never opens another decoder while scrolling.
    private func posterDirectory() throws -> URL {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw CampusMediaFailure.io
        }
        let root = base.resolvingSymlinksInPath().appendingPathComponent("forum_video_posters", isDirectory: true)
        guard root.path == root.resolvingSymlinksInPath().path else { throw CampusMediaFailure.io }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func posterURL(_ file: URL) throws -> URL {
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let identity = "\(file.lastPathComponent)-\(values.fileSize ?? 0)-\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        return try posterDirectory().appendingPathComponent(CampusMediaPaths.accountHash(identity) + ".jpg")
    }

    func preparePoster(_ file: URL, cancelled: () -> Bool) {
        guard !cancelled(), paths.video(file.path, account: nil) != nil else { return }
        do {
            let target = try posterURL(file)
            let generator = AVAssetImageGenerator(asset: CampusMediaPaths.localAsset(file))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 640, height: 640)
            let cg = try generator.copyCGImage(at: .zero, actualTime: nil)
            guard !cancelled(), let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.78),
                  data.count <= 512 * 1024 else { return }
            try data.write(to: target, options: [.atomic])
            let all = try FileManager.default.contentsOfDirectory(at: target.deletingLastPathComponent(),
                       includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
            let ordered = all.compactMap { f -> (URL, Date, Int)? in
                guard f.pathExtension == "jpg", paths.regular(f),
                      let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let n = v.fileSize else { return nil }
                return (f, v.contentModificationDate ?? .distantPast, n)
            }.sorted { $0.1 > $1.1 }
            var total = 0
            for (index, item) in ordered.enumerated() {
                total += item.2
                if index >= 64 || total > 16 * 1024 * 1024 { try? FileManager.default.removeItem(at: item.0) }
            }
        } catch { /* Poster is optional. Never discard the original video. */ }
    }

    private func posterInfo(_ source: URL) -> [String: Any] {
        guard let file = try? posterURL(source), paths.regular(file),
              let n = try? paths.size(file), n > 0, n < 512 * 1024,
              let data = try? Data(contentsOf: file), Int64(data.count) == n,
              let image = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any],
              let w = (properties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.doubleValue,
              let h = (properties[kCGImagePropertyPixelHeight as String] as? NSNumber)?.doubleValue,
              w > 0, h > 0 else { return [:] }
        return ["ratio": w / h, "bytes": FlutterStandardTypedData(bytes: data)]
    }

    // Native session state and AVPlayer commands remain on the platform
    // thread. The raster thread sees only the latest actual CVPixelBuffer
    // behind a lock, never an AVPlayer or a retired source.
    private final class Session: NSObject, FlutterTexture, AVPlayerItemOutputPullDelegate, @unchecked Sendable {
        private let registry: FlutterTextureRegistry
        private let asset: AVURLAsset
        private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        private let lock = NSLock()
        private var pixels: CVPixelBuffer?
        private var pixelsClosed = false
        private var player: AVPlayer?
        private var item: AVPlayerItem?
        private var texture: Int64?
        private var display: CADisplayLink?
        private var observer: NSKeyValueObservation?
        private var endObserver: NSObjectProtocol?
        private var failedObserver: NSObjectProtocol?
        private var openReply: FlutterResult?
        private var seekReply: FlutterResult?
        private var seekToken = 0
        private var openTimeout: DispatchWorkItem?
        private var seekTimeout: DispatchWorkItem?
        private var frameDeadline: CFTimeInterval = 0
        private var firstFrameDeadline: CFTimeInterval = 0
        private var lastStartupProgress: CFTimeInterval = 0
        private var lastStartupTime: Double = 0
        private var hasActualFrame = false
        private var expectedFirstTime: Double = 0
        private var nominalRate: Float = 0
        private var nativeSeekInFlight = false
        private var awaitingSeekFrame = false
        private var requestedSeekWake = false
        private var previousSeekPosition: Int64?
        private var closed = false
        private(set) var failed = false, ready = false, wantsPlay = false
        var looping = true
        private var completed = false
        private var speed: Float = 1
        private var gain: Float = 0
        private var ratio: Double = 16.0 / 9.0
        private(set) var duration: Int64 = 0
        var onFailed: (() -> Void)?

        init(registry: FlutterTextureRegistry, source: URL, result: @escaping FlutterResult) {
            self.registry = registry
            self.asset = CampusMediaPaths.localAsset(source)
            self.openReply = result
            super.init()
        }

        private func failure(_ message: String) -> FlutterError {
            FlutterError(code: "video", message: message, details: nil)
        }

        func prepare() {
            let timeout = DispatchWorkItem { [weak self] in self?.fail("无法打开本机视频") }
            openTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: timeout)
            let keys = ["playable", "tracks", "duration", "hasProtectedContent"]
            asset.loadValuesAsynchronously(forKeys: keys) { [weak self] in
                guard let self = self else { return }
                do {
                    guard keys.allSatisfy({ self.asset.statusOfValue(forKey: $0, error: nil) == .loaded }),
                          self.asset.isPlayable, !self.asset.hasProtectedContent,
                          let track = self.asset.tracks(withMediaType: .video).first else {
                        throw CampusMediaFailure.io
                    }
                    let duration = CMTimeGetSeconds(self.asset.duration)
                    guard duration.isFinite, duration > 0, duration <= 180 else { throw CampusMediaFailure.io }
                    let size = try CampusMediaPaths.displaySize(track)
                    let composition = try self.orientationComposition(track, display: size)
                    let start = CMTimeGetSeconds(track.timeRange.start)
                    let rate = track.nominalFrameRate
                    DispatchQueue.main.async {
                        guard !self.closed else { return }
                        if UIApplication.shared.applicationState != .active {
                            self.fail("播放器未在前台", suspended: true)
                            return
                        }
                        self.duration = Int64((duration * 1000).rounded())
                        self.ratio = Double(size.width / size.height)
                        self.expectedFirstTime = start.isFinite ? max(0, start) : 0
                        self.nominalRate = rate.isFinite ? max(0, rate) : 0
                        self.createPlayer(composition)
                    }
                } catch {
                    DispatchQueue.main.async { self.fail("无法解码该视频，可作为文件保存原件") }
                }
            }
        }

        private func orientationComposition(_ track: AVAssetTrack, display size: CGSize) throws -> AVVideoComposition? {
            let transform = track.preferredTransform
            // No composition for normal landscape; original hardware decoder
            // supplies untouched pixels. A rotated/mirrored file needs its
            // metadata transform, not a re-encode or fixed 30/60 fps cap.
            if transform.isIdentity { return nil }
            let box = CGRect(origin: .zero, size: track.naturalSize).applying(transform).standardized
            let translated = transform.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            layer.setTransform(translated, at: .zero)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
            instruction.layerInstructions = [layer]
            let composition = AVMutableVideoComposition()
            composition.instructions = [instruction]
            composition.renderSize = CGSize(width: size.width.rounded(), height: size.height.rounded())
            composition.renderScale = 1
            composition.sourceTrackIDForFrameTiming = track.trackID
            let minimum = CMTimeGetSeconds(track.minFrameDuration)
            if minimum.isFinite && minimum > 0 {
                composition.frameDuration = track.minFrameDuration
            } else if track.nominalFrameRate > 0, track.nominalFrameRate.isFinite {
                composition.frameDuration = CMTime(seconds: 1 / Double(track.nominalFrameRate), preferredTimescale: 600_000)
            } else {
                // Only used for empty edits; real sample timing is the source track.
                composition.frameDuration = CMTime(value: 1, timescale: 60)
            }
            return composition
        }

        private func createPlayer(_ composition: AVVideoComposition?) {
            guard !closed else { return }
            let item = AVPlayerItem(asset: asset)
            item.videoComposition = composition
            output.setDelegate(self, queue: .main)
            item.add(output)
            self.item = item
            let player = AVPlayer(playerItem: item)
            player.volume = 0
            player.isMuted = true
            player.actionAtItemEnd = .pause
            player.automaticallyWaitsToMinimizeStalling = false
            self.player = player
            texture = registry.register(self)
            let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            display = link
            updateDisplayRate()
            link.add(to: .main, forMode: .common)
            link.isPaused = true
            observer = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.itemStatus() }
            }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                 object: item, queue: .main) { [weak self] _ in self?.didEnd() }
            failedObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime,
                                    object: item, queue: .main) { [weak self] _ in self?.fail("视频播放失败") }
        }

        private func itemStatus() {
            guard !closed, let item = item else { return }
            if !ready && UIApplication.shared.applicationState != .active {
                fail("播放器未在前台", suspended: true)
                return
            }
            if item.status == .failed { fail("视频播放失败"); return }
            guard !ready, item.status == .readyToPlay, let texture = texture, let reply = openReply else { return }
            ready = true
            openReply = nil
            openTimeout?.cancel()
            openTimeout = nil
            // Metadata readiness is not a decoded frame. Until an actual
            // CVPixelBuffer exists status() reports buffering, not playing.
            // Preroll can produce a first paused frame without advancing time.
            wakeForFrame()
            player?.preroll(atRate: 1) { [weak self] finished in
                DispatchQueue.main.async {
                    guard let self = self, !self.closed, finished,
                          UIApplication.shared.applicationState == .active,
                          !self.wantsPlay, !self.hasActualFrame,
                          !self.nativeSeekInFlight, !self.awaitingSeekFrame else { return }
                    self.wakeForFrame(seconds: 0.5)
                }
            }
            var result = status()
            result["texture"] = texture
            result["ratio"] = ratio
            reply(result)
        }

        private func wakeForFrame(seconds: CFTimeInterval = 1.0) {
            guard UIApplication.shared.applicationState == .active, !closed else { return }
            frameDeadline = CACurrentMediaTime() + seconds
            display?.isPaused = false
        }

        private func updateDisplayRate() {
            guard let link = display else { return }
            let maximum = Float(UIScreen.main.maximumFramesPerSecond)
            // Source rate is a preference, not a cap. Leave the actual
            // display maximum and system adaptive/thermal policy intact.
            // Only newly decoded samples ever repaint Flutter.
            if #available(iOS 15.0, *) {
                let preferred = nominalRate > 0 ? min(maximum, max(24, nominalRate * speed)) : maximum
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 0, maximum: maximum, preferred: preferred)
            } else {
                link.preferredFramesPerSecond = 0
            }
        }

        @objc private func frame(_ link: CADisplayLink) {
            guard !closed, ready, !nativeSeekInFlight,
                  UIApplication.shared.applicationState == .active,
                  let player = player, let texture = texture else {
                link.isPaused = true
                return
            }
            var time = wantsPlay ? output.itemTime(forHostTime: link.targetTimestamp) : player.currentTime()
            if !CMTimeGetSeconds(time).isFinite { time = player.currentTime() }
            let mayHaveFrame = CMTimeGetSeconds(time).isFinite &&
                (output.hasNewPixelBuffer(forItemTime: time) || awaitingSeekFrame)
            if mayHaveFrame,
               let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
                lock.lock()
                if !pixelsClosed { pixels = buffer }
                lock.unlock()
                hasActualFrame = true
                registry.textureFrameAvailable(texture)
                if awaitingSeekFrame {
                    finishSeekFrame()
                }
                if !wantsPlay { frameDeadline = 0 }
            }
            let now = CACurrentMediaTime()
            if wantsPlay && !hasActualFrame && firstFrameDeadline > 0 {
                let actual = CMTimeGetSeconds(player.currentTime())
                if actual.isFinite && actual > lastStartupTime + 0.02 {
                    lastStartupTime = actual
                    lastStartupProgress = now
                }
                if (now >= firstFrameDeadline && actual >= expectedFirstTime) ||
                    now - lastStartupProgress >= 5 {
                    // Real audio lead-in can precede a video track. A stuck
                    // clock or missing expected frame is failure, not an
                    // indefinitely polling fake playing surface.
                    fail("无法显示视频画面，可尝试重新播放")
                    return
                }
            }
            if !wantsPlay && now >= frameDeadline {
                if awaitingSeekFrame && !requestedSeekWake {
                    // Do not keep a display-rate poll running for a paused
                    // slow seek. One AVFoundation data-change notification,
                    // not repeated empty wakeups, may supply its real frame.
                    // The already-armed seek timeout remains the fail limit.
                    requestedSeekWake = true
                    output.requestNotificationOfMediaDataChange(withAdvanceInterval: 0.03)
                }
                link.isPaused = true
            }
        }

        func outputMediaDataWillChange(_ sender: AVPlayerItemOutput) {
            guard !closed, awaitingSeekFrame, !wantsPlay,
                  UIApplication.shared.applicationState == .active else { return }
            wakeForFrame(seconds: 0.2)
        }

        func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
            lock.lock()
            defer { lock.unlock() }
            guard !pixelsClosed, let pixels = pixels else { return nil }
            return Unmanaged.passRetained(pixels)
        }

        func mute() {
            gain = 0
            player?.volume = 0
            player?.isMuted = true
        }

        func setGain(_ value: Float, audible: Bool) {
            gain = value
            applyGain(audible: audible)
        }
        func applyGain(audible: Bool) {
            player?.volume = audible ? gain : 0
            player?.isMuted = !audible || gain == 0
        }

        func setSpeed(_ value: Float) {
            speed = value
            updateDisplayRate()
            if wantsPlay { player?.playImmediately(atRate: speed) }
        }
        func play() {
            guard ready, !closed else { return }
            wantsPlay = true
            if !hasActualFrame {
                let now = CACurrentMediaTime()
                firstFrameDeadline = now + 5
                lastStartupProgress = now
                lastStartupTime = CMTimeGetSeconds(player?.currentTime() ?? .zero)
                if !lastStartupTime.isFinite { lastStartupTime = 0 }
            }
            if completed {
                completed = false
                seekInternal(to: .zero, reply: nil)
                return
            }
            player?.playImmediately(atRate: speed)
            display?.isPaused = false
        }
        func pause() {
            wantsPlay = false
            player?.pause()
            if !nativeSeekInFlight { wakeForFrame(seconds: 0.2) }
        }
        // Two opaque black pixels in both axes are a privacy surface, not
        // a decoded video frame or a readiness signal. Returning nil alone
        // would leave Flutter's previously cached external image visible.
        private func inactivePixels() -> CVPixelBuffer? {
            var result: CVPixelBuffer?
            let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
            guard CVPixelBufferCreate(kCFAllocatorDefault, 2, 2, kCVPixelFormatType_32BGRA,
                                      attributes, &result) == kCVReturnSuccess,
                  let pixel = result,
                  CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
            guard let address = CVPixelBufferGetBaseAddress(pixel) else { return nil }
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            guard stride >= 8 else { return nil }
            memset(address, 0, stride * 2)
            let bytes = address.assumingMemoryBound(to: UInt8.self)
            for y in 0..<2 {
                for x in 0..<2 { bytes[y * stride + x * 4 + 3] = 255 }
            }
            return pixel
        }

        func suspend() -> Bool {
            wantsPlay = false
            player?.pause()
            frameDeadline = 0
            display?.isPaused = true
            seekToken += 1
            seekTimeout?.cancel()
            seekTimeout = nil
            let pending = seekReply
            seekReply = nil
            nativeSeekInFlight = false
            awaitingSeekFrame = false
            previousSeekPosition = nil
            item?.cancelPendingSeeks()
            pending?(FlutterError(code: "video_suspended", message: "播放器未在前台", details: nil))
            hasActualFrame = false
            if let texture = texture {
                guard let blank = inactivePixels() else { return false }
                lock.lock()
                pixels = blank
                lock.unlock()
                registry.textureFrameAvailable(texture)
            }
            return true
        }

        func seek(milliseconds: Int64, reply: @escaping FlutterResult) {
            completed = false
            // Exactly the terminal time has no video sample. The last
            // millisecond is a real in-range seek, with actual clock ACK.
            let target = min(milliseconds, max(0, duration - 1))
            if hasActualFrame && abs(actualPosition() - target) <= 1 {
                reply(status())
                return
            }
            seekInternal(to: CMTime(value: target, timescale: 1000), reply: reply)
        }

        private func seekInternal(to: CMTime, reply: FlutterResult?) {
            guard !closed, let player = player else { reply?(failure("视频已关闭")); return }
            seekToken += 1
            let token = seekToken
            let previous = seekReply
            seekReply = reply
            previous?(failure("播放位置已改变"))
            seekTimeout?.cancel()
            if previousSeekPosition == nil { previousSeekPosition = actualPosition() }
            nativeSeekInFlight = true
            awaitingSeekFrame = false
            requestedSeekWake = false
            display?.isPaused = true
            item?.cancelPendingSeeks()
            let timeout = DispatchWorkItem { [weak self] in
                guard let self = self, !self.closed, token == self.seekToken else { return }
                self.failSeek("定位视频失败")
            }
            seekTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
            player.seek(to: to, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                DispatchQueue.main.async {
                    guard let self = self, !self.closed, token == self.seekToken else { return }
                    guard finished else { self.failSeek("定位视频失败"); return }
                    // A completed AVPlayer seek does not itself prove the
                    // requested picture is available. Keep last lawful pixels
                    // with the real buffering state, and acknowledge only
                    // once the output supplies a frame at the actual time.
                    self.nativeSeekInFlight = false
                    self.awaitingSeekFrame = true
                    self.wakeForFrame()
                    if self.wantsPlay { self.player?.playImmediately(atRate: self.speed) }
                }
            }
        }

        private func finishSeekFrame() {
            guard awaitingSeekFrame, !closed else { return }
            awaitingSeekFrame = false
            previousSeekPosition = nil
            seekTimeout?.cancel()
            seekTimeout = nil
            let pending = seekReply
            seekReply = nil
            pending?(status())
        }

        private func failSeek(_ message: String) {
            guard !closed else { return }
            seekToken += 1
            nativeSeekInFlight = false
            awaitingSeekFrame = false
            previousSeekPosition = nil
            seekTimeout?.cancel()
            seekTimeout = nil
            item?.cancelPendingSeeks()
            wantsPlay = false
            player?.pause()
            display?.isPaused = true
            let pending = seekReply
            seekReply = nil
            pending?(failure(message))
            if pending == nil { fail(message) }
        }

        private func didEnd() {
            guard !closed, !nativeSeekInFlight, !awaitingSeekFrame else { return }
            if looping && wantsPlay {
                seekInternal(to: .zero, reply: nil)
            } else {
                completed = true
                wantsPlay = false
                wakeForFrame()
            }
        }

        private func actualPosition() -> Int64 {
            let sec = player.map { CMTimeGetSeconds($0.currentTime()) } ?? 0
            return sec.isFinite ? Int64(max(0, min(sec * 1000, Double(duration)))) : 0
        }

        func status() -> [String: Any] {
            let pos = previousSeekPosition ?? actualPosition()
            let seeking = nativeSeekInFlight || awaitingSeekFrame
            let actuallyPlaying = !completed && !seeking && hasActualFrame &&
                (player?.timeControlStatus == .playing)
            // Distinguish metadata/seek/native wait from actual video pixels.
            // Pending seek keeps the previous confirmed position until the
            // real output frame arrives, never a requested target guess.
            let buffering = !completed &&
                (seeking || wantsPlay && !actuallyPlaying ||
                 !hasActualFrame && CACurrentMediaTime() < frameDeadline)
            return [
                "duration": duration,
                "position": completed ? duration : pos,
                "playing": actuallyPlaying,
                "buffering": buffering,
                "completed": completed
            ]
        }

        private func fail(_ message: String, suspended: Bool = false) {
            guard !closed else { return }
            failed = true
            let reply = openReply
            openReply = nil
            reply?(suspended ? FlutterError(code: "video_suspended", message: message, details: nil) : failure(message))
            onFailed?()
        }

        func close(suspended: Bool = false) {
            guard !closed else { return }
            closed = true
            wantsPlay = false
            ready = false
            onFailed = nil
            seekToken += 1
            openTimeout?.cancel()
            seekTimeout?.cancel()
            openTimeout = nil
            seekTimeout = nil
            let preparing = openReply
            let seeking = seekReply
            openReply = nil
            seekReply = nil
            let reason = suspended
                ? FlutterError(code: "video_suspended", message: "播放器未在前台", details: nil)
                : failure("视频已关闭")
            preparing?(reason)
            seeking?(reason)
            observer?.invalidate()
            observer = nil
            if let observer = endObserver { NotificationCenter.default.removeObserver(observer) }
            if let observer = failedObserver { NotificationCenter.default.removeObserver(observer) }
            endObserver = nil
            failedObserver = nil
            display?.invalidate()
            display = nil
            player?.pause()
            item?.cancelPendingSeeks()
            output.setDelegate(nil, queue: nil)
            item?.remove(output)
            player?.replaceCurrentItem(with: nil)
            item = nil
            player = nil
            asset.cancelLoading()
            lock.lock()
            pixelsClosed = true
            pixels = nil
            lock.unlock()
            if let texture = texture { registry.unregisterTexture(texture) }
            texture = nil
        }
    }
}
