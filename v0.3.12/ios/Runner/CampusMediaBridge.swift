// iOS equivalents of the existing Android local picker, bounded copy,
// private attachment resolution, export and share methods. No backend.
import AVFoundation
import Darwin
import Flutter
import ImageIO
import PhotosUI
import UniformTypeIdentifiers
import UIKit

final class CampusMediaBridge: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private let presenter: () -> UIViewController?
    private let paths: CampusMediaPaths
    private let progressChannel: FlutterMethodChannel
    private let video: CampusVideoBridge
    private let io = DispatchQueue(label: "campus.attachments", qos: .userInitiated)
    private let canceller = DispatchQueue(label: "campus.attachments.cancel", qos: .utility)
    private let fm = FileManager.default
    private var active: Request? // platform thread only
    private var closed = false
    private var lifecycleObserver: NSObjectProtocol?

    private final class Request {
        let id: String?, kind: String, account: String?, backdrop: Bool
        let result: FlutterResult
        let exportSource: URL?
        let exportName: String?
        var started = false
        weak var picker: UIViewController?
        var lastNotice: CFTimeInterval = 0 // serial copy queue
        private let lock = NSLock()
        private var stopped = false
        private var providerProgress: Progress?
        private var providerDone = false
        private var fileCoordinator: NSFileCoordinator?

        init(id: String?, kind: String, account: String?, backdrop: Bool, result: @escaping FlutterResult,
             exportSource: URL? = nil, exportName: String? = nil) {
            self.id = id
            self.kind = kind
            self.account = account
            self.backdrop = backdrop
            self.result = result
            self.exportSource = exportSource
            self.exportName = exportName
        }

        var cancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stopped
        }

        func setProvider(_ progress: Progress) {
            lock.lock()
            if !providerDone { providerProgress = progress }
            let stop = stopped
            lock.unlock()
            if stop { progress.cancel() }
        }
        func finishProvider() {
            lock.lock()
            providerDone = true
            providerProgress = nil
            lock.unlock()
        }
        func setCoordinator(_ coordinator: NSFileCoordinator?) {
            lock.lock()
            fileCoordinator = coordinator
            let stop = stopped
            lock.unlock()
            if stop { coordinator?.cancel() }
        }

        func cancel(on queue: DispatchQueue) {
            lock.lock()
            stopped = true
            let progress = providerProgress
            let coordinator = fileCoordinator
            lock.unlock()
            // Provider cancellation may call into another process. Never
            // wait for that work on the platform thread.
            queue.async { progress?.cancel(); coordinator?.cancel() }
        }
    }

    init(messenger: FlutterBinaryMessenger, textures: FlutterTextureRegistry,
         presenter: @escaping () -> UIViewController?, root: URL) {
        self.presenter = presenter
        let mediaPaths = CampusMediaPaths(root: root)
        self.paths = mediaPaths
        self.progressChannel = FlutterMethodChannel(name: "campus.attachments.progress", binaryMessenger: messenger)
        self.video = CampusVideoBridge(messenger: messenger, textures: textures, paths: mediaPaths)
        super.init()
        // A picker itself may temporarily make the app inactive. Do not
        // cancel a legitimate user-selected photo on ordinary interruption.
        // Shared Dart owner/session invalidation sends cancelAttachmentImport.
        lifecycleObserver = NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification,
                              object: nil, queue: .main) { [weak self] _ in self?.close() }
    }

    convenience init(messenger: FlutterBinaryMessenger, textures: FlutterTextureRegistry,
                     presenter: UIViewController, root: URL) {
        self.init(messenger: messenger, textures: textures, presenter: { [weak presenter] in presenter }, root: root)
    }

    func ownedBackdrop(_ path: String) -> URL? { paths.backdrop(path) }

    func close() {
        guard !closed else { return }
        closed = true
        if let request = active {
            request.cancel(on: canceller)
            active = nil
            request.picker?.dismiss(animated: false)
            request.result(FlutterError(code: "attachment_import", message: "附件读取已关闭", details: nil))
        }
        if let observer = lifecycleObserver { NotificationCenter.default.removeObserver(observer) }
        lifecycleObserver = nil
        video.close()
    }

    @discardableResult
    func handleLocal(_ call: FlutterMethodCall, result: @escaping FlutterResult) -> Bool {
        let methods: Set<String> = ["photo", "video", "file", "pickBackdrop", "privateAttachment",
                                    "exportAttachment", "cancelAttachmentImport", "privateAttachmentPath",
                                    "discardPrivateAttachment", "prunePrivateAttachments",
                                    "discardPhoto", "prunePhotos", "share"]
        guard methods.contains(call.method) else { return false }
        guard !closed else { result(failure("媒体处理已关闭")); return true }
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "photo", "video", "file":
            beginPick(kind: call.method, account: nil, backdrop: false, args: args, result: result)
        case "pickBackdrop":
            beginPick(kind: "photo", account: nil, backdrop: true, args: args, result: result)
        case "privateAttachment":
            guard let account = args["account"] as? String, CampusMediaPaths.validAccount(account),
                  let kind = args["kind"] as? String else {
                result(failure("当前私聊账号不可用")); return true
            }
            beginPick(kind: kind, account: account, backdrop: false, args: args, result: result)
        case "exportAttachment":
            beginExport(args, result: result)
        case "cancelAttachmentImport":
            guard let request = active, let id = args["requestId"] as? String, id == request.id else {
                result(false); return true
            }
            request.cancel(on: canceller)
            result(true)
            if !request.started {
                request.picker?.dismiss(animated: true)
                finish(request, value: nil)
            }
        case "privateAttachmentPath", "discardPrivateAttachment", "prunePrivateAttachments":
            privateOperation(call.method, args: args, result: result)
        case "discardPhoto":
            guard let path = call.arguments as? String else { result(nil); return true }
            io.async {
                do {
                    if let file = self.paths.publicMedia(path), self.fm.fileExists(atPath: file.path) {
                        try self.fm.removeItem(at: file)
                    }
                    DispatchQueue.main.async { result(nil) }
                } catch { DispatchQueue.main.async { result(self.failure("媒体清理失败")) } }
            }
        case "prunePhotos":
            guard let keep = call.arguments as? [String] else { result(failure("附件记录无效")); return true }
            // A picker result is not yet owned by its Dart draft until the
            // actual reply arrives. Never run a stale prune across that handoff.
            guard active == nil else { result(failure("附件正在读取，请稍后重试")); return true }
            io.async {
                do {
                    try self.prunePublic(keep)
                    DispatchQueue.main.async { result(nil) }
                } catch { DispatchQueue.main.async { result(self.failure("媒体清理失败")) } }
            }
        case "share":
            guard let text = call.arguments as? String, let view = topPresenter() else {
                result(failure("暂时无法打开分享")); return true
            }
            let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            anchorPopover(controller, to: view)
            view.present(controller, animated: true)
            result(nil)
        default:
            return false
        }
        return true
    }

    private func failure(_ message: String, code: String = "attachment_import") -> FlutterError {
        FlutterError(code: code, message: message, details: nil)
    }

    private func topPresenter() -> UIViewController? {
        guard UIApplication.shared.applicationState == .active, var vc = presenter() else { return nil }
        while let next = vc.presentedViewController, !next.isBeingDismissed { vc = next }
        guard vc.viewIfLoaded?.window != nil, !vc.isBeingDismissed else { return nil }
        return vc
    }

    private func anchorPopover(_ controller: UIViewController, to parent: UIViewController) {
        if let popover = controller.popoverPresentationController {
            popover.sourceView = parent.view
            popover.sourceRect = CGRect(x: parent.view.bounds.midX, y: parent.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
    }

    private func present(_ vc: UIViewController, request: Request) {
        guard active === request, !request.cancelled, let view = topPresenter() else {
            finish(request, value: failure("系统没有可用的文件选择器")); return
        }
        request.picker = vc
        anchorPopover(vc, to: view)
        vc.presentationController?.delegate = self
        view.present(vc, animated: true) { [weak self, weak vc] in
            guard let self = self, let vc = vc else { return }
            vc.presentationController?.delegate = self
        }
    }

    private func beginPick(kind: String, account: String?, backdrop: Bool,
                           args: [String: Any], result: @escaping FlutterResult) {
        guard active == nil else { result(failure("已有附件正在选择或读取，请稍后重试", code: "picker_busy")); return }
        guard ["photo", "video", "file"].contains(kind) else { result(failure("不支持的附件类型")); return }
        let id = args["requestId"] as? String
        guard args["requestId"] == nil || (id.map(CampusMediaPaths.validRequest) == true) else {
            result(failure("附件请求无效")); return
        }
        let request = Request(id: id, kind: kind, account: account, backdrop: backdrop, result: result)
        active = request
        if kind == "file" {
            presentFiles(request)
            return
        }
        // iOS separates the user-selected photo library and Files providers.
        // Preserve both existing sources without requesting full-library access.
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self, weak menu] _ in
            self?.afterMenu(menu, request: request) { [weak self] in self?.presentPhotos(request) }
        })
        menu.addAction(UIAlertAction(title: "文件", style: .default) { [weak self, weak menu] _ in
            self?.afterMenu(menu, request: request) { [weak self] in self?.presentFiles(request) }
        })
        menu.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in self?.finish(request, value: nil) })
        present(menu, request: request)
    }

    private func afterMenu(_ menu: UIViewController?, request: Request, action: @escaping () -> Void) {
        guard active === request, !request.cancelled else { return }
        // Prevent dismissal of the source selector from also cancelling the
        // newly chosen provider. Wait for the actual UIKit presentation handoff.
        request.picker = nil
        let launch = { [weak self] in
            guard self?.active === request, !request.cancelled else { return }
            action()
        }
        // UIAlertAction itself initiates dismissal. Join that real UIKit
        // transition when it has begun rather than racing a second modal.
        DispatchQueue.main.async {
            if let menu = menu, menu.presentingViewController != nil {
                if menu.isBeingDismissed, let transition = menu.transitionCoordinator,
                   transition.animate(alongsideTransition: nil, completion: { _ in launch() }) {
                    return
                }
                menu.dismiss(animated: true, completion: launch)
            } else {
                launch()
            }
        }
    }

    private func presentPhotos(_ request: Request) {
        var config = PHPickerConfiguration()
        config.filter = request.kind == "video" ? .videos : .images
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, request: request)
    }

    private func presentFiles(_ request: Request) {
        let types: [UTType]
        if request.exportSource != nil { types = [.folder] }
        else if request.kind == "photo" { types = [.image] }
        else if request.kind == "video" { types = [.movie, .video] }
        else { types = [.item] }
        // Open in place under a temporary, explicitly selected security
        // scope so the app controls its real byte limits and cancellation.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        present(picker, request: request)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard let request = active, request.picker === picker, !request.started else { picker.dismiss(animated: true); return }
        request.picker = nil
        picker.dismiss(animated: true)
        guard !request.cancelled, let provider = results.first?.itemProvider else { finish(request, value: nil); return }
        let desired: UTType = request.kind == "video" ? .movie : .image
        let identifiers = provider.registeredTypeIdentifiers
        // Choose the concrete advertised representation, notably GIF. Never
        // request a UIImage or "compatible" representation that strips frames.
        let identifier = identifiers.first(where: { token in
            guard let type = UTType(token) else { return false }
            return (type.conforms(to: desired) || request.kind == "video" && type.conforms(to: .video))
                && type.preferredFilenameExtension != nil
        }) ?? identifiers.first(where: { token in
            guard let type = UTType(token) else { return false }
            return type.conforms(to: desired) || request.kind == "video" && type.conforms(to: .video)
        })
        guard let identifier = identifier else { finish(request, value: failure("系统未返回可读取的原件，请尝试从文件选择")); return }
        request.started = true
        notice(request, phase: "copying", bytes: 0, total: nil, force: true, trackClock: false)
        let originalName = provider.suggestedName
        let originalMime = UTType(identifier)?.preferredMIMEType
        let transfer = provider.loadFileRepresentation(forTypeIdentifier: identifier) { [weak self] url, error in
            defer { request.finishProvider() }
            guard let self = self else { return }
            guard error == nil, let source = url else {
                DispatchQueue.main.async { self.finish(request, value: request.cancelled ? nil : self.failure("无法读取所选原件")) }
                return
            }
            // The provider deletes this temporary file on callback return.
            // Consume it synchronously on the serial I/O queue, never save
            // the ephemeral URL or dispatch a late read after callback return.
            self.io.sync {
                self.importFile(source, request: request,
                                suggestedName: originalName,
                                mime: originalMime)
            }
        }
        request.setProvider(transfer)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let request = active, request.picker === controller, !request.started else { return }
        request.picker = nil
        guard !request.cancelled, let url = urls.first else { finish(request, value: nil); return }
        request.started = true
        io.async {
            if request.exportSource != nil { self.exportFile(to: url, request: request) }
            else { self.importDocument(url, request: request) }
        }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard let request = active, request.picker === controller, !request.started else { return }
        finish(request, value: nil)
    }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard let request = active, request.picker === presentationController.presentedViewController,
              !request.started else { return }
        finish(request, value: nil)
    }

    private func finish(_ request: Request, value: Any?) {
        guard active === request, !closed else { return }
        active = nil
        request.picker = nil
        request.result(value)
    }

    private func notice(_ request: Request, phase: String, bytes: Int64, total: Int64?, force: Bool = false, trackClock: Bool = true) {
        guard let id = request.id, !request.cancelled else { return }
        if trackClock {
            let now = CACurrentMediaTime()
            guard force || now - request.lastNotice >= 0.09 else { return }
            request.lastNotice = now
        }
        var event: [String: Any] = ["requestId": id, "phase": phase, "bytes": bytes]
        if let total = total, total > 0 { event["total"] = total }
        DispatchQueue.main.async {
            guard self.active === request, !self.closed, !request.cancelled else { return }
            self.progressChannel.invokeMethod("progress", arguments: event)
        }
    }

    private func importDocument(_ file: URL, request: Request) {
        guard !request.cancelled, file.isFileURL else { DispatchQueue.main.async { self.finish(request, value: nil) }; return }
        let scoped = file.startAccessingSecurityScopedResource()
        // A picker may also return an already sandbox-local URL whose scope
        // needs no start call. The actual bounded open then determines access.
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        request.setCoordinator(coordinator)
        defer { request.setCoordinator(nil) }
        var coordinationError: NSError?
        var visited = false
        coordinator.coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
            visited = true
            self.importFile(url, request: request, suggestedName: file.lastPathComponent, mime: nil)
        }
        if !visited {
            DispatchQueue.main.async { self.finish(request, value: request.cancelled ? nil : self.failure("无法读取所选文件")) }
        }
    }

    private func createExclusive(_ file: URL) throws -> FileHandle {
        let fd: Int32 = file.path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        }
        guard fd >= 0 else { throw CampusMediaFailure.io }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private func copy(_ source: URL, to output: FileHandle, limit: Int64, total: Int64?,
                      request: Request) throws -> Int64 {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        var count: Int64 = 0
        notice(request, phase: "copying", bytes: 0, total: total, force: true)
        while true {
            if request.cancelled { throw CampusMediaFailure.cancelled }
            let end = try autoreleasepool { () -> Bool in
                guard let data = try input.read(upToCount: 64 * 1024), !data.isEmpty else { return true }
                count += Int64(data.count)
                if count > limit { throw CampusMediaFailure.tooLarge }
                if request.cancelled { throw CampusMediaFailure.cancelled }
                try output.write(contentsOf: data)
                return false
            }
            if end { break }
            notice(request, phase: "copying", bytes: count, total: total)
        }
        guard count > 0 else { throw CampusMediaFailure.invalid("附件为空") }
        if request.cancelled { throw CampusMediaFailure.cancelled }
        try output.synchronize()
        return count
    }

    private func serialName() -> String {
        String(UInt64.random(in: 10_000_000_000_000...UInt64.max))
    }

    private func header(_ file: URL) throws -> [UInt8] {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        return Array(try input.read(upToCount: 32) ?? Data())
    }

    private func photoSuffix(_ bytes: [UInt8]) -> String? {
        if bytes.starts(with: [0xff, 0xd8, 0xff]) { return "jpg" }
        if bytes.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) { return "png" }
        if bytes.starts(with: Array("GIF87a".utf8)) || bytes.starts(with: Array("GIF89a".utf8)) { return "gif" }
        if bytes.count >= 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) { return "webp" }
        return nil
    }

    private func videoSuffix(_ file: URL, name: String, mime: String) throws -> String {
        let bytes = try header(file)
        let atom = bytes.count >= 8 ? String(bytes: bytes[4..<8], encoding: .ascii) : nil
        let ebml = bytes.starts(with: [0x1a, 0x45, 0xdf, 0xa3])
        // Reject playlists/text/unknown containers before AVFoundation.
        guard ebml || ["ftyp", "moov", "mdat", "wide", "free", "skip", "pnot"].contains(atom ?? "") else {
            throw CampusMediaFailure.invalid("视频格式暂不支持预览，可选择「文件」保存原件")
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if ebml { return ext == "webm" ? "webm" : "mkv" }
        if ["mp4", "mov", "3gp"].contains(ext) { return ext }
        if mime == "video/quicktime" { return "mov" }
        if mime == "video/3gpp" { return "3gp" }
        return "mp4"
    }

    private func validateVideo(_ url: URL) throws -> String {
        let asset = CampusMediaPaths.localAsset(url)
        guard asset.isPlayable, !asset.hasProtectedContent,
              let track = asset.tracks(withMediaType: .video).first else {
            throw CampusMediaFailure.invalid("系统无法解码该视频，可作为文件保存原件")
        }
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration.isFinite, duration > 0 else { throw CampusMediaFailure.invalid("无法识别该视频") }
        if duration > 180 { throw CampusMediaFailure.invalid("视频预览支持3分钟以内，较长视频可作为文件保存") }
        let size = try CampusMediaPaths.displaySize(track)
        return "--\(Int(size.width.rounded()))-\(Int(size.height.rounded()))"
    }

    private func validatePhoto(_ file: URL, request: Request) throws -> (String, String) {
        let options: [String: Any] = [kCGImageSourceShouldCache as String: false]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, options as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = (p[kCGImagePropertyPixelWidth as String] as? NSNumber)?.doubleValue,
              let height = (p[kCGImagePropertyPixelHeight as String] as? NSNumber)?.doubleValue,
              width > 0, height > 0, width.isFinite, height.isFinite, width * height <= 140_000_000 else {
            throw CampusMediaFailure.invalid("无法识别图片或图片像素过多，可选择「文件」保存原件")
        }
        if let suffix = photoSuffix(try header(file)) {
            let mime = suffix == "jpg" ? "image/jpeg" : "image/" + suffix
            return (suffix, mime)
        }
        // Keep iPhone HEIF/HEIC original data under the existing legacy .img
        // ownership grammar. Flutter falls back to platform decoding for
        // unsupported formats; actual iOS codec behavior needs device tests.
        guard let type = CGImageSourceGetType(source), let ut = UTType(type as String),
              ut.conforms(to: .image) else {
            throw CampusMediaFailure.invalid("图片格式暂不支持，可作为文件保存原件")
        }
        // Reject multi-frame formats for which the existing controlled
        // playback path is not implemented; do not silently flatten them.
        guard CGImageSourceGetCount(source) == 1 else {
            throw CampusMediaFailure.invalid("该图片格式暂不支持预览，可作为文件保存原件")
        }
        if request.cancelled { throw CampusMediaFailure.cancelled }
        return ("img", CampusMediaPaths.safeMime(ut.preferredMIMEType))
    }

    // Existing static wallpaper contract: one bounded, properly oriented
    // image; no original EXIF/GPS metadata. Only wallpaper is rasterized.
    private func staticBackdrop(_ file: URL, to target: URL, request: Request) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache as String: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 1920
              ] as CFDictionary) else { throw CampusMediaFailure.invalid("无法读取背景照片") }
        if request.cancelled { throw CampusMediaFailure.cancelled }
        // Encode the bounded wallpaper to a private buffer, then create the
        // exact output with O_EXCL. Never let ImageIO replace an unrelated
        // existing temporary name even on a very unlikely random collision.
        guard let data = CFDataCreateMutable(kCFAllocatorDefault, 0),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CampusMediaFailure.io
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality as String: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CampusMediaFailure.io }
        if request.cancelled { throw CampusMediaFailure.cancelled }
        let handle = try createExclusive(target)
        do {
            try paths.protect(target)
            let length = CFDataGetLength(data)
            guard length > 0, let bytes = CFDataGetBytePtr(data) else { throw CampusMediaFailure.io }
            try handle.write(contentsOf: Data(bytes: bytes, count: length))
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            try? fm.removeItem(at: target)
            throw error
        }
    }

    private func importFile(_ file: URL, request: Request, suggestedName: String?, mime: String?) {
        var staging: URL?
        var complete: URL?
        do {
            if request.cancelled { throw CampusMediaFailure.cancelled }
            guard file.isFileURL else { throw CampusMediaFailure.io }
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentTypeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw CampusMediaFailure.io }
            let limit = request.kind == "photo" ? CampusMediaPaths.photoLimit : CampusMediaPaths.fileLimit
            let total = info.fileSize.map { Int64($0) }
            if let total = total, total > limit { throw CampusMediaFailure.tooLarge }
            let name = CampusMediaPaths.safeName(suggestedName ?? file.lastPathComponent)
            var type = CampusMediaPaths.safeMime(mime ?? info.contentType?.preferredMIMEType)
            if request.kind == "file",
               CampusMediaPaths.matches(name.lowercased(), #".*\.(apk|dex|exe|msi|scr|com|bat|cmd|ipa)$"#) ||
               type == "application/vnd.android.package-archive" {
                throw CampusMediaFailure.invalid("不支持安装包或可执行附件")
            }
            let directory: URL
            if request.backdrop { directory = try paths.backdropDirectory() }
            else if let account = request.account { directory = try paths.privateDirectory(account) }
            else { directory = try paths.publicDirectory() }
            let serial = serialName()
            let part = directory.appendingPathComponent("import" + serial + ".part")
            let output = try createExclusive(part)
            staging = part
            let copied: Int64
            do {
                try paths.protect(part)
                copied = try copy(file, to: output, limit: limit, total: total, request: request)
                if let total = total, total > 0, copied != total {
                    throw CampusMediaFailure.invalid("所选文件读取不完整，请重新选择")
                }
                try output.close()
            } catch { try? output.close(); throw error }
            notice(request, phase: "checking", bytes: copied, total: copied, force: true)
            if request.cancelled { throw CampusMediaFailure.cancelled }
            var suffix = "bin"
            var dimensions = ""
            if request.kind == "photo" {
                let (extensionName, actualMime) = try validatePhoto(part, request: request)
                suffix = extensionName
                type = actualMime
                if request.backdrop {
                    let jpg = directory.appendingPathComponent("convert" + serial + ".part.jpg")
                    try staticBackdrop(part, to: jpg, request: request)
                    do { try fm.removeItem(at: part) }
                    catch { try? fm.removeItem(at: jpg); throw error }
                    staging = jpg
                    suffix = "jpg"
                    type = "image/jpeg"
                }
            } else if request.kind == "video" {
                suffix = try videoSuffix(part, name: name, mime: type)
                // AVFoundation gets the true local container extension, not
                // an arbitrary user path or a remote URI.
                let typed = directory.appendingPathComponent("import" + serial + ".part." + suffix)
                try fm.moveItem(at: part, to: typed)
                staging = typed
                dimensions = try validateVideo(typed)
                switch suffix {
                case "mp4": type = "video/mp4"
                case "mov": type = "video/quicktime"
                case "webm": type = "video/webm"
                case "3gp": type = "video/3gpp"
                default: type = "video/x-matroska"
                }
            }
            if request.cancelled { throw CampusMediaFailure.cancelled }
            let identifier = request.account == nil
                ? request.kind + serial + dimensions
                : UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let final = directory.appendingPathComponent(identifier + "." + suffix)
            guard let staged = staging, paths.regular(staged), !fm.fileExists(atPath: final.path) else {
                throw CampusMediaFailure.io
            }
            try fm.moveItem(at: staged, to: final)
            complete = final
            staging = nil
            try paths.protect(final)
            if request.kind == "video", request.account == nil, !request.cancelled {
                video.preparePoster(final) { request.cancelled }
            }
            if request.cancelled { throw CampusMediaFailure.cancelled }
            let value: Any
            if request.account == nil && request.kind != "file" {
                value = final.path
            } else {
                var descriptor: [String: Any] = ["name": name, "mime": type, "bytes": try paths.size(final)]
                if request.account == nil { descriptor["path"] = final.path }
                else { descriptor["id"] = final.lastPathComponent; descriptor["kind"] = request.kind }
                value = descriptor
            }
            // Ownership transfers only to the original active request; a
            // canceled or closed request deletes its new local copy.
            DispatchQueue.main.async {
                guard self.active === request, !self.closed, !request.cancelled else {
                    self.io.async { try? self.fm.removeItem(at: final) }
                    self.finish(request, value: nil)
                    return
                }
                self.finish(request, value: value)
            }
        } catch {
            if let staging = staging { try? fm.removeItem(at: staging) }
            if let complete = complete { try? fm.removeItem(at: complete) }
            let message: String
            switch error {
            case CampusMediaFailure.invalid(let detail): message = detail
            case CampusMediaFailure.tooLarge: message = "附件超出大小限制（\(request.kind == "photo" ? 40 : 128) MB）"
            default: message = "读取附件失败，请检查文件可用性或选择其他文件"
            }
            DispatchQueue.main.async { self.finish(request, value: request.cancelled ? nil : self.failure(message)) }
        }
    }

    private func beginExport(_ args: [String: Any], result: @escaping FlutterResult) {
        guard active == nil else { result(failure("已有附件操作正在进行", code: "picker_busy")); return }
        guard let id = args["requestId"] as? String, CampusMediaPaths.validRequest(id) else {
            result(failure("文件请求无效")); return
        }
        let account = args["account"] as? String
        guard args["account"] == nil || CampusMediaPaths.validAccount(account) else { result(failure("当前账号不可用")); return }
        let source: URL?
        if let account = account {
            if let opaque = args["id"] as? String, opaque.hasSuffix(".bin") {
                source = paths.privateFile(account: account, id: opaque)
            } else { source = nil }
        } else if let path = args["path"] as? String, let publicFile = paths.publicMedia(path),
                  CampusMediaPaths.matches(publicFile.lastPathComponent, CampusMediaPaths.filePattern) {
            source = publicFile
        } else { source = nil }
        guard let file = source, let bytes = try? paths.size(file), bytes > 0, bytes <= CampusMediaPaths.fileLimit else {
            result(failure("本机文件不可用，无法另存")); return
        }
        let request = Request(id: id, kind: "file", account: account, backdrop: false, result: result,
                              exportSource: file, exportName: CampusMediaPaths.safeName(args["name"] as? String))
        active = request
        presentFiles(request)
    }

    private func uniqueDestination(_ folder: URL, name: String) throws -> (URL, FileHandle) {
        // Never replace an existing document, even if the provider returns a
        // directory containing the same filename. POSIX O_EXCL closes races.
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        for index in 0...20 {
            let candidate = index == 0 ? name : stem + " (\(index))" + (ext.isEmpty ? "" : "." + ext)
            let dest = folder.appendingPathComponent(candidate)
            do { return (dest, try createExclusive(dest)) }
            catch { if !fm.fileExists(atPath: dest.path) { throw error } }
        }
        throw CampusMediaFailure.invalid("目标文件同名，请选择其他保存位置")
    }

    private func exportFile(to folder: URL, request: Request) {
        guard let source = request.exportSource, !request.cancelled, folder.isFileURL else {
            DispatchQueue.main.async { self.finish(request, value: nil) }; return
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        request.setCoordinator(coordinator)
        defer { request.setCoordinator(nil) }
        var coordinationError: NSError?
        var visited = false
        coordinator.coordinate(writingItemAt: folder, options: [], error: &coordinationError) { target in
            visited = true
            var created: URL?
            var createdIdentity: stat?
            // Keep the exact output inode alive through the close/ACK or
            // cleanup, so a replaced directory entry cannot reuse its ID.
            var identityFD: Int32 = -1
            defer { if identityFD >= 0 { _ = Darwin.close(identityFD) } }
            do {
                guard !request.cancelled else { throw CampusMediaFailure.cancelled }
                let info = try target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard info.isDirectory == true, info.isSymbolicLink != true,
                      self.paths.regular(source) else { throw CampusMediaFailure.io }
                let total = try self.paths.size(source)
                guard total > 0, total <= CampusMediaPaths.fileLimit else { throw CampusMediaFailure.io }
                let (dest, output) = try self.uniqueDestination(target, name: request.exportName ?? "附件")
                created = dest
                var identity = stat()
                do {
                    guard Darwin.fstat(output.fileDescriptor, &identity) == 0 else {
                        throw CampusMediaFailure.io
                    }
                    createdIdentity = identity
                    guard (identity.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                          identity.st_nlink == 1 else { throw CampusMediaFailure.io }
                    identityFD = Darwin.dup(output.fileDescriptor)
                    guard identityFD >= 0 else { throw CampusMediaFailure.io }
                    let count = try self.copy(source, to: output, limit: total, total: total, request: request)
                    guard count == total else { throw CampusMediaFailure.io }
                    try output.close()
                } catch { try? output.close(); throw error }
                // A full write into an open descriptor is not enough if the
                // provider removed/replaced its pathname. Confirm the actual
                // regular file, inode and byte count inside the coordinated
                // scope immediately before ACK. Keep the duplicated fd open
                // so the original inode can never be reused meanwhile.
                let accepted = DispatchQueue.main.sync { () -> Bool in
                    guard self.active === request, !self.closed, !request.cancelled else { return false }
                    var written = stat(), named = stat()
                    let found = dest.path.withCString { Darwin.lstat($0, &named) }
                    guard Darwin.fstat(identityFD, &written) == 0, found == 0,
                          (written.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                          (named.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                          written.st_nlink == 1, named.st_nlink == 1,
                          written.st_dev == identity.st_dev, written.st_ino == identity.st_ino,
                          named.st_dev == identity.st_dev, named.st_ino == identity.st_ino,
                          written.st_size == total, named.st_size == total else { return false }
                    self.finish(request, value: true)
                    return true
                }
                if !accepted {
                    if request.cancelled { throw CampusMediaFailure.cancelled }
                    throw CampusMediaFailure.io
                }
            } catch {
                var cleaned = true
                if let created = created {
                    // A provider/user could replace the newly created item
                    // during copying. Only delete the exact inode we opened.
                    var current = stat()
                    let read = created.path.withCString { Darwin.lstat($0, &current) }
                    let statError = errno
                    if read == 0, identityFD >= 0, let identity = createdIdentity,
                       (current.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), current.st_nlink == 1,
                       current.st_dev == identity.st_dev, current.st_ino == identity.st_ino {
                        do { try self.fm.removeItem(at: created) } catch { cleaned = false }
                    } else {
                        // Only real ENOENT proves no path remains. Never
                        // remove a different file or call denied access clean.
                        cleaned = read != 0 && statError == ENOENT
                    }
                }
                let message = cleaned ? "另存失败，请重新选择保存位置" : "另存未完成，所选位置可能留有不完整副本，请检查"
                DispatchQueue.main.async {
                    self.finish(request, value: request.cancelled && cleaned ? nil : self.failure(message, code: cleaned ? "export_failed" : "partial_export"))
                }
            }
        }
        if !visited {
            DispatchQueue.main.async { self.finish(request, value: request.cancelled ? nil : self.failure("无法打开所选保存位置", code: "export_failed")) }
        }
    }

    private func privateOperation(_ method: String, args: [String: Any], result: @escaping FlutterResult) {
        guard let account = args["account"] as? String, CampusMediaPaths.validAccount(account) else {
            result(failure("当前私聊账号不可用")); return
        }
        if method == "prunePrivateAttachments", active != nil {
            result(failure("附件正在读取，请稍后重试")); return
        }
        io.async {
            do {
                var value: Any?
                switch method {
                case "privateAttachmentPath":
                    guard let id = args["id"] as? String, CampusMediaPaths.matches(id, CampusMediaPaths.privatePattern) else {
                        throw CampusMediaFailure.io
                    }
                    value = self.paths.privateFile(account: account, id: id)?.path
                case "discardPrivateAttachment":
                    guard let id = args["id"] as? String, CampusMediaPaths.matches(id, CampusMediaPaths.privatePattern) else {
                        throw CampusMediaFailure.io
                    }
                    if let file = self.paths.privateFile(account: account, id: id) { try self.fm.removeItem(at: file) }
                case "prunePrivateAttachments":
                    guard let keep = args["keep"] as? [String],
                          keep.allSatisfy({ CampusMediaPaths.matches($0, CampusMediaPaths.privatePattern) }) else {
                        throw CampusMediaFailure.io
                    }
                    let directory = try self.paths.privateDirectory(account)
                    try self.prune(directory, keep: Set(keep), privateScope: true)
                default: break
                }
                let resolved = value
                DispatchQueue.main.async { result(resolved) }
            } catch {
                DispatchQueue.main.async { result(self.failure("本机附件处理失败", code: "private_attachment")) }
            }
        }
    }

    private func prunePublic(_ pathsToKeep: [String]) throws {
        let directory = try paths.publicDirectory()
        let keep = Set(pathsToKeep.compactMap { paths.publicMedia($0)?.lastPathComponent })
        try prune(directory, keep: keep, privateScope: false)
    }

    private func prune(_ directory: URL, keep: Set<String>, privateScope: Bool) throws {
        let all = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        for file in all {
            guard paths.regular(file), !keep.contains(file.lastPathComponent) else { continue }
            let name = file.lastPathComponent
            let owned = privateScope ? CampusMediaPaths.matches(name, CampusMediaPaths.privatePattern) :
                CampusMediaPaths.matches(name, CampusMediaPaths.photoPattern) ||
                CampusMediaPaths.matches(name, CampusMediaPaths.videoPattern) ||
                CampusMediaPaths.matches(name, CampusMediaPaths.filePattern)
            var stalePart = false
            if CampusMediaPaths.matches(name, #"^(import|convert)[-0-9]+\.part(\.[a-z0-9]+)?$"#) {
                let values = try file.resourceValues(forKeys: [.contentModificationDateKey])
                stalePart = values.contentModificationDate.map { Date().timeIntervalSince($0) > 3600 } ?? false
            }
            if owned || stalePart { try fm.removeItem(at: file) }
        }
    }
}
