import AppKit
import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

let camVersion = "1.0.0"

// MARK: - XDG Paths & Configuration

func expandPath(_ path: String) -> String {
    return NSString(string: path).expandingTildeInPath
}

func defaultConfigDirURL() -> URL {
    if let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
        return URL(fileURLWithPath: expandPath(xdg), isDirectory: true).appendingPathComponent("cam", isDirectory: true)
    }
    return URL(fileURLWithPath: expandPath("~/.config/cam"), isDirectory: true)
}

func defaultCacheDirPath() -> String {
    if let xdg = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"], !xdg.isEmpty {
        return URL(fileURLWithPath: expandPath(xdg), isDirectory: true).appendingPathComponent("cam", isDirectory: true).path
    }
    return "~/.cache/cam"
}

let configDirURL = defaultConfigDirURL()
let configFileURL = configDirURL.appendingPathComponent("config.json")

struct CamConfig: Codable {
    var video_device: String
    var audio_device: String
    var audio_enabled: Bool
    var snap_max_height: Int
    var snap_quality: Double
    var clip_max_height: Int
    var clip_fps: Int
    var clip_duration: Double
    var burst_count: Int
    var burst_interval: Double
    var burst_sheet: Bool
    var warmup_seconds: Double
    var cache_dir: String
    var retention_days: Int
    var confirm: Bool
    var notify: Bool
    var agent_policy: String

    static var defaults: CamConfig {
        CamConfig(
            video_device: "system",
            audio_device: "system",
            audio_enabled: true,
            snap_max_height: 1080,
            snap_quality: 0.85,
            clip_max_height: 720,
            clip_fps: 15,
            clip_duration: 5.0,
            burst_count: 6,
            burst_interval: 0.5,
            burst_sheet: true,
            warmup_seconds: 0.8,
            cache_dir: defaultCacheDirPath(),
            retention_days: 7,
            confirm: true,
            notify: true,
            agent_policy: "explicit"
        )
    }

    init(
        video_device: String,
        audio_device: String,
        audio_enabled: Bool,
        snap_max_height: Int,
        snap_quality: Double,
        clip_max_height: Int,
        clip_fps: Int,
        clip_duration: Double,
        burst_count: Int,
        burst_interval: Double,
        burst_sheet: Bool,
        warmup_seconds: Double,
        cache_dir: String,
        retention_days: Int,
        confirm: Bool,
        notify: Bool,
        agent_policy: String
    ) {
        self.video_device = video_device
        self.audio_device = audio_device
        self.audio_enabled = audio_enabled
        self.snap_max_height = snap_max_height
        self.snap_quality = snap_quality
        self.clip_max_height = clip_max_height
        self.clip_fps = clip_fps
        self.clip_duration = clip_duration
        self.burst_count = burst_count
        self.burst_interval = burst_interval
        self.burst_sheet = burst_sheet
        self.warmup_seconds = warmup_seconds
        self.cache_dir = cache_dir
        self.retention_days = retention_days
        self.confirm = confirm
        self.notify = notify
        self.agent_policy = agent_policy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CamConfig.defaults
        self.video_device = try c.decodeIfPresent(String.self, forKey: .video_device) ?? d.video_device
        self.audio_device = try c.decodeIfPresent(String.self, forKey: .audio_device) ?? d.audio_device
        self.audio_enabled = try c.decodeIfPresent(Bool.self, forKey: .audio_enabled) ?? d.audio_enabled
        self.snap_max_height = try c.decodeIfPresent(Int.self, forKey: .snap_max_height) ?? d.snap_max_height
        self.snap_quality = try c.decodeIfPresent(Double.self, forKey: .snap_quality) ?? d.snap_quality
        self.clip_max_height = try c.decodeIfPresent(Int.self, forKey: .clip_max_height) ?? d.clip_max_height
        self.clip_fps = try c.decodeIfPresent(Int.self, forKey: .clip_fps) ?? d.clip_fps
        self.clip_duration = try c.decodeIfPresent(Double.self, forKey: .clip_duration) ?? d.clip_duration
        self.burst_count = try c.decodeIfPresent(Int.self, forKey: .burst_count) ?? d.burst_count
        self.burst_interval = try c.decodeIfPresent(Double.self, forKey: .burst_interval) ?? d.burst_interval
        self.burst_sheet = try c.decodeIfPresent(Bool.self, forKey: .burst_sheet) ?? d.burst_sheet
        self.warmup_seconds = try c.decodeIfPresent(Double.self, forKey: .warmup_seconds) ?? d.warmup_seconds
        self.cache_dir = try c.decodeIfPresent(String.self, forKey: .cache_dir) ?? d.cache_dir
        self.retention_days = try c.decodeIfPresent(Int.self, forKey: .retention_days) ?? d.retention_days
        self.confirm = try c.decodeIfPresent(Bool.self, forKey: .confirm) ?? d.confirm
        self.notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? d.notify
        self.agent_policy = try c.decodeIfPresent(String.self, forKey: .agent_policy) ?? d.agent_policy
    }
}

func loadRawConfig(createIfMissing: Bool = true) -> (config: CamConfig, parseError: String?) {
    let fm = FileManager.default
    if fm.fileExists(atPath: configFileURL.path) {
        do {
            let data = try Data(contentsOf: configFileURL)
            let decoded = try JSONDecoder().decode(CamConfig.self, from: data)
            return (decoded, nil)
        } catch {
            return (.defaults, error.localizedDescription)
        }
    }
    if createIfMissing {
        try? saveConfig(.defaults)
    }
    return (.defaults, nil)
}

func applyEnvOverrides(_ base: CamConfig) -> (config: CamConfig, activeEnv: [String: String]) {
    var cfg = base
    var active: [String: String] = [:]
    let env = ProcessInfo.processInfo.environment

    if let v = env["CAM_DEVICE"], !v.isEmpty {
        cfg.video_device = v
        active["CAM_DEVICE"] = v
    }
    if let v = env["CAM_AUDIO_DEVICE"], !v.isEmpty {
        cfg.audio_device = v
        active["CAM_AUDIO_DEVICE"] = v
    }
    if let v = env["CAM_AUDIO_ENABLED"], let b = parseBool(v) {
        cfg.audio_enabled = b
        active["CAM_AUDIO_ENABLED"] = v
    }
    if let v = env["CAM_NOTIFY"], let b = parseBool(v) {
        cfg.notify = b
        active["CAM_NOTIFY"] = v
    }
    if let v = env["CAM_AGENT_POLICY"], !v.isEmpty {
        let norm = v.lowercased()
        if norm == "explicit" || norm == "proactive" {
            cfg.agent_policy = norm
            active["CAM_AGENT_POLICY"] = norm
        }
    }
    if let v = env["CAM_CACHE_DIR"], !v.isEmpty {
        cfg.cache_dir = v
        active["CAM_CACHE_DIR"] = v
    }
    return (cfg, active)
}

func loadEffectiveConfig(createIfMissing: Bool = true) -> CamConfig {
    let (raw, err) = loadRawConfig(createIfMissing: createIfMissing)
    if let err = err {
        eprintln("Warning: could not parse \(configFileURL.path) (\(err)); using defaults.")
    }
    return applyEnvOverrides(raw).config
}

func saveConfig(_ cfg: CamConfig) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: configDirURL, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(cfg)
    data.append(0x0A)
    try data.write(to: configFileURL, options: .atomic)
}

// MARK: - Helpers

func eprintln(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    eprintln("cam: error: \(message)")
    exit(code)
}

func printJSON(_ obj: Any) {
    do {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if let s = String(data: data, encoding: .utf8) {
            print(s)
        }
    } catch {
        fail("Failed to encode JSON: \(error.localizedDescription)")
    }
}

func timestampString() -> String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    return df.string(from: Date())
}

func isoTimestamp() -> String {
    let df = ISO8601DateFormatter()
    df.formatOptions = [.withInternetDateTime]
    return df.string(from: Date())
}

func sendNotification(title: String, message: String) {
    func escapeAppleScript(_ s: String) -> String {
        return s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
    let script = "display notification \"\(escapeAppleScript(message))\" with title \"\(escapeAppleScript(title))\""
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-e", script]
    proc.standardInput = FileHandle.nullDevice
    proc.standardOutput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    try? proc.run()
}

func requireCaptureConfirmation(title: String, details: String, symbolName: String, timeoutSeconds: Double = 60.0) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let alert = NSAlert()
    alert.alertStyle = .informational
    alert.messageText = title
    alert.informativeText = details
    if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Camera") {
        let cfg = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
        alert.icon = img.withSymbolConfiguration(cfg) ?? img
    }

    let allowBtn = alert.addButton(withTitle: "Allow")
    let cancelBtn = alert.addButton(withTitle: "Cancel")
    // Require an explicit click on Allow so typing in another window can't accidentally approve.
    allowBtn.keyEquivalent = ""
    cancelBtn.keyEquivalent = "\u{1b}"

    alert.window.level = .floating
    alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    var timedOut = false
    let timer = Timer(timeInterval: timeoutSeconds, repeats: false) { _ in
        timedOut = true
        app.abortModal()
    }
    RunLoop.main.add(timer, forMode: .modalPanel)
    RunLoop.main.add(timer, forMode: .common)

    app.activate(ignoringOtherApps: true)
    let response = alert.runModal()
    timer.invalidate()
    alert.window.orderOut(nil)

    if timedOut {
        fail("Capture confirmation timed out after \(Int(timeoutSeconds))s.", code: 125)
    }
    if response != .alertFirstButtonReturn {
        fail("Capture cancelled by user.", code: 130)
    }
}

func ensureCacheDirAndPrune(config: CamConfig) -> URL {
    let dirURL = URL(fileURLWithPath: expandPath(config.cache_dir), isDirectory: true)
    let fm = FileManager.default
    do {
        try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
    } catch {
        fail("Could not create cache directory \(dirURL.path): \(error.localizedDescription)")
    }

    if config.retention_days > 0 {
        let cutoff = Date().addingTimeInterval(-Double(config.retention_days) * 86400.0)
        if let entries = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for entry in entries {
                if let vals = try? entry.resourceValues(forKeys: [.contentModificationDateKey]),
                   let mdate = vals.contentModificationDate,
                   mdate < cutoff
                {
                    try? fm.removeItem(at: entry)
                }
            }
        }
    }
    return dirURL
}

func findExecutableInPath(_ name: String) -> String? {
    guard let pathEnv = ProcessInfo.processInfo.environment["PATH"] else { return nil }
    let fm = FileManager.default
    for dir in pathEnv.split(separator: ":") {
        let candidate = "\(dir)/\(name)"
        if fm.isExecutableFile(atPath: candidate) {
            return candidate
        }
    }
    return nil
}

// MARK: - RunLoop Wait Helpers

func waitOnMainRunLoop(timeoutSeconds: Double, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while !condition() {
        if Date() >= deadline {
            return false
        }
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    return true
}

// MARK: - Permissions

func authStatusName(_ status: AVAuthorizationStatus) -> String {
    switch status {
    case .authorized: return "authorized"
    case .notDetermined: return "not_determined"
    case .denied: return "denied"
    case .restricted: return "restricted"
    @unknown default: return "unknown"
    }
}

func ensureMediaPermission(for mediaType: AVMediaType) {
    let status = AVCaptureDevice.authorizationStatus(for: mediaType)
    let kind = (mediaType == .video) ? "Camera" : "Microphone"
    switch status {
    case .authorized:
        return
    case .notDetermined:
        let lock = NSLock()
        var done = false
        var granted = false
        AVCaptureDevice.requestAccess(for: mediaType) { ok in
            lock.lock()
            granted = ok
            done = true
            lock.unlock()
        }
        _ = waitOnMainRunLoop(timeoutSeconds: 120.0) {
            lock.lock()
            defer { lock.unlock() }
            return done
        }
        if !granted {
            fail("\(kind) permission denied. Enable access for your terminal/host app in System Settings -> Privacy & Security -> \(kind).")
        }
    case .denied, .restricted:
        fail("\(kind) permission is \(status == .denied ? "denied" : "restricted"). Enable access for your terminal/host app in System Settings -> Privacy & Security -> \(kind)\(mediaType == .audio ? " (or pass --no-audio)." : ".")")
    @unknown default:
        fail("Unknown \(kind) authorization status.")
    }
}

// MARK: - Device Discovery & Resolution

func discoverVideoDevices() -> [AVCaptureDevice] {
    var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
    if #available(macOS 14.0, *) {
        types.insert(.external, at: 0)
        types.append(.continuityCamera)
        types.append(.deskViewCamera)
    } else {
        types.insert(.externalUnknown, at: 0)
    }
    let session = AVCaptureDevice.DiscoverySession(
        deviceTypes: types,
        mediaType: .video,
        position: .unspecified
    )
    var seen = Set<String>()
    var result: [AVCaptureDevice] = []
    for dev in session.devices where !dev.isSuspended {
        if seen.insert(dev.uniqueID).inserted {
            result.append(dev)
        }
    }
    return result
}

func discoverAudioDevices() -> [AVCaptureDevice] {
    var types: [AVCaptureDevice.DeviceType] = []
    if #available(macOS 14.0, *) {
        types = [.microphone, .external]
    } else {
        types = [.builtInMicrophone, .externalUnknown]
    }
    let session = AVCaptureDevice.DiscoverySession(
        deviceTypes: types,
        mediaType: .audio,
        position: .unspecified
    )
    var seen = Set<String>()
    var result: [AVCaptureDevice] = []
    for dev in session.devices where !dev.isSuspended {
        if seen.insert(dev.uniqueID).inserted {
            result.append(dev)
        }
    }
    if let def = AVCaptureDevice.default(for: .audio), !def.isSuspended, seen.insert(def.uniqueID).inserted {
        result.insert(def, at: 0)
    }
    return result
}

func systemPreferredVideoDevice(from devices: [AVCaptureDevice]) -> AVCaptureDevice? {
    if #available(macOS 14.0, *) {
        if let userPref = AVCaptureDevice.userPreferredCamera,
           !userPref.isSuspended,
           devices.contains(where: { $0.uniqueID == userPref.uniqueID })
        {
            return userPref
        }
        if let sysPref = AVCaptureDevice.systemPreferredCamera,
           !sysPref.isSuspended,
           devices.contains(where: { $0.uniqueID == sysPref.uniqueID })
        {
            return sysPref
        }
    }
    if let def = AVCaptureDevice.default(for: .video),
       !def.isSuspended,
       devices.contains(where: { $0.uniqueID == def.uniqueID })
    {
        return def
    }
    return devices.first
}

func systemPreferredAudioDevice(from devices: [AVCaptureDevice]) -> AVCaptureDevice? {
    if let def = AVCaptureDevice.default(for: .audio), !def.isSuspended {
        return def
    }
    return devices.first
}

func matchDevice(query: String, in devices: [AVCaptureDevice]) -> AVCaptureDevice? {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if let exactID = devices.first(where: { $0.uniqueID == q }) {
        return exactID
    }
    if let exactName = devices.first(where: { $0.localizedName.caseInsensitiveCompare(q) == .orderedSame }) {
        return exactName
    }
    let qLower = q.lowercased()
    if let subName = devices.first(where: { $0.localizedName.lowercased().contains(qLower) }) {
        return subName
    }
    if let subModel = devices.first(where: { $0.modelID.lowercased().contains(qLower) }) {
        return subModel
    }
    return nil
}

struct ResolvedVideo {
    let device: AVCaptureDevice
    let fellBack: Bool
    let note: String?
}

func resolveVideoDevice(
    explicitOverride: String?,
    config: CamConfig,
    allowFallback: Bool
) -> ResolvedVideo {
    let devices = discoverVideoDevices()
    guard !devices.isEmpty else {
        fail("No physical cameras found. Check that your camera is plugged in.")
    }

    let requested = explicitOverride ?? config.video_device
    let isExplicit = explicitOverride != nil

    if requested.caseInsensitiveCompare("system") == .orderedSame || requested.isEmpty {
        guard let dev = systemPreferredVideoDevice(from: devices) else {
            fail("No available camera found.")
        }
        return ResolvedVideo(device: dev, fellBack: false, note: nil)
    }

    if let matched = matchDevice(query: requested, in: devices) {
        return ResolvedVideo(device: matched, fellBack: false, note: nil)
    }

    if isExplicit || !allowFallback {
        let names = devices.map { "  - \($0.localizedName)" }.joined(separator: "\n")
        fail("Camera '\(requested)' not found. Available cameras:\n\(names)")
    }

    guard let fallback = systemPreferredVideoDevice(from: devices) else {
        fail("Camera '\(requested)' not found and no fallback camera available.")
    }
    let note = "Preferred camera '\(requested)' not connected; falling back to '\(fallback.localizedName)'."
    return ResolvedVideo(device: fallback, fellBack: true, note: note)
}

struct ResolvedAudio {
    let device: AVCaptureDevice
    let fellBack: Bool
    let note: String?
}

func resolveAudioDevice(
    explicitOverride: String?,
    config: CamConfig,
    videoDevice: AVCaptureDevice,
    allowFallback: Bool
) -> ResolvedAudio? {
    let devices = discoverAudioDevices()
    guard !devices.isEmpty else { return nil }

    let requested = explicitOverride ?? config.audio_device
    let isExplicit = explicitOverride != nil

    if requested.caseInsensitiveCompare("system") == .orderedSame || requested.isEmpty {
        guard let dev = systemPreferredAudioDevice(from: devices) else { return nil }
        return ResolvedAudio(device: dev, fellBack: false, note: nil)
    }

    if requested.caseInsensitiveCompare("match_video") == .orderedSame {
        if let matched = matchDevice(query: videoDevice.localizedName, in: devices) {
            return ResolvedAudio(device: matched, fellBack: false, note: nil)
        }
        if let fallback = systemPreferredAudioDevice(from: devices) {
            return ResolvedAudio(
                device: fallback,
                fellBack: true,
                note: "No mic matching '\(videoDevice.localizedName)'; falling back to system mic '\(fallback.localizedName)'."
            )
        }
        return nil
    }

    if let matched = matchDevice(query: requested, in: devices) {
        return ResolvedAudio(device: matched, fellBack: false, note: nil)
    }

    if isExplicit || !allowFallback {
        let names = devices.map { "  - \($0.localizedName)" }.joined(separator: "\n")
        fail("Audio input '\(requested)' not found. Available audio inputs:\n\(names)")
    }

    guard let fallback = systemPreferredAudioDevice(from: devices) else { return nil }
    let note = "Preferred audio input '\(requested)' not connected; falling back to '\(fallback.localizedName)'."
    return ResolvedAudio(device: fallback, fellBack: true, note: note)
}

func configureBestPreset(session: AVCaptureSession, maxHeight: Int) {
    let candidates: [AVCaptureSession.Preset]
    if maxHeight > 1080 {
        candidates = [.hd4K3840x2160, .hd1920x1080, .hd1280x720, .high, .medium]
    } else if maxHeight > 720 {
        candidates = [.hd1920x1080, .hd1280x720, .high, .medium]
    } else {
        candidates = [.hd1280x720, .hd1920x1080, .high, .medium]
    }
    for preset in candidates {
        if session.canSetSessionPreset(preset) {
            session.sessionPreset = preset
            return
        }
    }
}

// MARK: - Image Utilities

let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

func cgImageFromPixelBuffer(_ pixelBuffer: CVPixelBuffer, maxHeight: Int) -> CGImage? {
    var ciImage = CIImage(cvPixelBuffer: pixelBuffer)
    let extent = ciImage.extent
    if maxHeight > 0 && extent.height > CGFloat(maxHeight) {
        let scale = CGFloat(maxHeight) / extent.height
        if let filter = CIFilter(name: "CILanczosScaleTransform") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(scale, forKey: kCIInputScaleKey)
            filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
            if let scaled = filter.outputImage {
                ciImage = scaled
            }
        } else {
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
    }
    return sharedCIContext.createCGImage(ciImage, from: ciImage.extent)
}

func saveImage(_ cgImage: CGImage, to url: URL, quality: Double) throws {
    let ext = url.pathExtension.lowercased()
    let utType: CFString = (ext == "png") ? (UTType.png.identifier as CFString) : (UTType.jpeg.identifier as CFString)
    let parent = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, utType, 1, nil) else {
        throw NSError(domain: "cam", code: 10, userInfo: [NSLocalizedDescriptionKey: "Could not create image destination at \(url.path)"])
    }
    var props: [CFString: Any] = [:]
    if ext != "png" {
        props[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
    }
    CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "cam", code: 11, userInfo: [NSLocalizedDescriptionKey: "Failed to write image to \(url.path)"])
    }
}

func buildContactSheet(frames: [(image: CGImage, elapsed: Double)], quality: Double, to url: URL) throws -> (width: Int, height: Int) {
    guard let first = frames.first else {
        throw NSError(domain: "cam", code: 12, userInfo: [NSLocalizedDescriptionKey: "No frames to stitch"])
    }
    let count = frames.count
    let cols = Int(ceil(sqrt(Double(count))))
    let rows = Int(ceil(Double(count) / Double(cols)))

    let gutter = 10
    let maxSheetWidth = 1920
    let srcAspect = Double(first.image.width) / max(1.0, Double(first.image.height))
    let rawTileW = (maxSheetWidth - gutter * (cols + 1)) / cols
    let tileW = min(first.image.width, max(240, rawTileW))
    let tileH = max(135, Int(round(Double(tileW) / srcAspect)))

    let sheetW = cols * tileW + (cols + 1) * gutter
    let sheetH = rows * tileH + (rows + 1) * gutter

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: sheetW,
        height: sheetH,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "cam", code: 13, userInfo: [NSLocalizedDescriptionKey: "Could not allocate contact sheet context"])
    }

    ctx.interpolationQuality = .high
    ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0))
    ctx.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))

    let fontSize = max(12.0, min(20.0, Double(tileH) * 0.055))
    let font = NSFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .semibold)
    let textAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
    ]

    for (idx, item) in frames.enumerated() {
        let col = idx % cols
        let row = idx / cols
        let x = gutter + col * (tileW + gutter)
        let y = sheetH - gutter - (row + 1) * tileH - row * gutter
        let tileRect = CGRect(x: x, y: y, width: tileW, height: tileH)
        ctx.draw(item.image, in: tileRect)

        let label = String(format: "#%d  %.1fs", idx + 1, item.elapsed)
        let attrStr = NSAttributedString(string: label, attributes: textAttrs)
        let textSize = attrStr.size()
        let padX: CGFloat = 8
        let padY: CGFloat = 4
        let pillW = textSize.width + padX * 2
        let pillH = textSize.height + padY * 2
        let pillRect = CGRect(
            x: CGFloat(x) + 8,
            y: CGFloat(y + tileH) - pillH - 8,
            width: pillW,
            height: pillH
        )

        ctx.saveGState()
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.68))
        ctx.fillPath()
        ctx.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current = nsCtx
        attrStr.draw(at: NSPoint(x: pillRect.origin.x + padX, y: pillRect.origin.y + padY))
        NSGraphicsContext.restoreGraphicsState()
    }

    guard let sheetCG = ctx.makeImage() else {
        throw NSError(domain: "cam", code: 14, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize contact sheet image"])
    }
    try saveImage(sheetCG, to: url, quality: quality)
    return (sheetW, sheetH)
}

// MARK: - Frame Capture Delegate (Snap & Burst)

final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var firstFrameDate: Date?
    private var captureStartDate: Date?
    private var lastCaptureDate: Date?
    private var collected: [(image: CGImage, elapsed: Double)] = []
    private var finished = false

    private let targetCount: Int
    private let interval: Double
    private let warmupSeconds: Double
    private let maxHeight: Int
    private let videoDevice: AVCaptureDevice

    init(
        videoDevice: AVCaptureDevice,
        targetCount: Int,
        interval: Double,
        warmupSeconds: Double,
        maxHeight: Int
    ) {
        self.videoDevice = videoDevice
        self.targetCount = max(1, targetCount)
        self.interval = max(0.0, interval)
        self.warmupSeconds = max(0.0, warmupSeconds)
        self.maxHeight = maxHeight
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date()
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        if firstFrameDate == nil {
            firstFrameDate = now
        }
        let elapsedSinceFirst = now.timeIntervalSince(firstFrameDate!)
        let adjusting = videoDevice.isAdjustingExposure || videoDevice.isAdjustingWhiteBalance
        let extraAdjustCap = warmupSeconds + 1.0
        if elapsedSinceFirst < warmupSeconds || (adjusting && elapsedSinceFirst < extraAdjustCap) {
            lock.unlock()
            return
        }

        if let last = lastCaptureDate, now.timeIntervalSince(last) < interval {
            lock.unlock()
            return
        }

        let startDate: Date
        if let existing = captureStartDate {
            startDate = existing
        } else {
            captureStartDate = now
            startDate = now
        }
        lastCaptureDate = now
        let elapsed = now.timeIntervalSince(startDate)
        lock.unlock()

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let cgImg = cgImageFromPixelBuffer(pixelBuffer, maxHeight: maxHeight)
        else {
            return
        }

        lock.lock()
        if !finished {
            collected.append((image: cgImg, elapsed: elapsed))
            if collected.count >= targetCount {
                finished = true
            }
        }
        lock.unlock()
    }

    func waitForFrames(timeoutSeconds: Double) -> [(image: CGImage, elapsed: Double)] {
        _ = waitOnMainRunLoop(timeoutSeconds: timeoutSeconds) {
            lock.lock()
            defer { lock.unlock() }
            return finished
        }
        lock.lock()
        let result = collected
        finished = true
        lock.unlock()
        return result
    }
}

func captureFrames(
    videoDevice: AVCaptureDevice,
    count: Int,
    interval: Double,
    warmupSeconds: Double,
    maxHeight: Int
) -> [(image: CGImage, elapsed: Double)] {
    let session = AVCaptureSession()
    session.beginConfiguration()
    configureBestPreset(session: session, maxHeight: maxHeight)

    do {
        let input = try AVCaptureDeviceInput(device: videoDevice)
        guard session.canAddInput(input) else {
            fail("Could not add camera input for '\(videoDevice.localizedName)'.")
        }
        session.addInput(input)
    } catch {
        fail("Failed to open camera '\(videoDevice.localizedName)': \(error.localizedDescription)")
    }

    let output = AVCaptureVideoDataOutput()
    output.alwaysDiscardsLateVideoFrames = true
    output.videoSettings = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    let queue = DispatchQueue(label: "cam.frame.capture")
    let grabber = FrameGrabber(
        videoDevice: videoDevice,
        targetCount: count,
        interval: interval,
        warmupSeconds: warmupSeconds,
        maxHeight: maxHeight
    )
    output.setSampleBufferDelegate(grabber, queue: queue)

    guard session.canAddOutput(output) else {
        fail("Could not configure video frame output.")
    }
    session.addOutput(output)
    session.commitConfiguration()

    session.startRunning()
    let timeout = max(12.0, warmupSeconds + Double(count) * max(interval, 0.25) + 10.0)
    let frames = grabber.waitForFrames(timeoutSeconds: timeout)
    session.stopRunning()

    if frames.isEmpty {
        fail("Timed out waiting for frames from '\(videoDevice.localizedName)'. Check if another app has exclusive control or if the device is awake.")
    }
    return frames
}

// MARK: - Native Zero-Dependency MP4 Recorder (AVAssetWriter)

struct ClipResult {
    let width: Int
    let height: Int
    let videoFrames: Int
    let audioRecorded: Bool
    let actualDuration: Double
}

final class NativeMP4Recorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue: DispatchQueue
    private let stateLock = NSLock()

    private let outputURL: URL
    private let videoDevice: AVCaptureDevice
    private let expectAudio: Bool
    private let duration: Double
    private let warmupSeconds: Double
    private let maxHeight: Int
    private let targetFps: Int

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?

    private var firstVideoDate: Date?
    private var recordStartPTS: CMTime = .invalid
    private var lastVideoPTS: CMTime = .invalid
    private var lastSeenPTS: CMTime = .invalid
    private var detectedAudioSampleRate: Double = 44100
    private var detectedAudioChannels: Int = 1

    private var outWidth: Int = 0
    private var outHeight: Int = 0
    private var videoFrameCount: Int = 0
    private var audioSampleCount: Int = 0

    private var finishing = false
    private var completed = false
    private var fatalError: String?

    init(
        queue: DispatchQueue,
        outputURL: URL,
        videoDevice: AVCaptureDevice,
        expectAudio: Bool,
        duration: Double,
        warmupSeconds: Double,
        maxHeight: Int,
        targetFps: Int
    ) {
        self.queue = queue
        self.outputURL = outputURL
        self.videoDevice = videoDevice
        self.expectAudio = expectAudio
        self.duration = max(0.2, duration)
        self.warmupSeconds = max(0.0, warmupSeconds)
        self.maxHeight = maxHeight
        self.targetFps = max(1, min(60, targetFps))
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Runs exclusively on `self.queue`
        if finishing || completed { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        if output is AVCaptureAudioDataOutput {
            handleAudioBuffer(sampleBuffer)
        } else if output is AVCaptureVideoDataOutput {
            handleVideoBuffer(sampleBuffer)
        }
    }

    private func handleAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        if writer == nil {
            if let fmt = CMSampleBufferGetFormatDescription(sampleBuffer),
               let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)
            {
                let asbd = asbdPtr.pointee
                if asbd.mSampleRate > 0 {
                    detectedAudioSampleRate = asbd.mSampleRate
                }
                if asbd.mChannelsPerFrame > 0 {
                    detectedAudioChannels = min(2, Int(asbd.mChannelsPerFrame))
                }
            }
            return
        }

        guard let aInput = audioInput,
              let w = writer,
              w.status == .writing,
              recordStartPTS.isValid
        else {
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if CMTimeCompare(pts, recordStartPTS) < 0 {
            return
        }
        let elapsed = CMTimeGetSeconds(CMTimeSubtract(pts, recordStartPTS))
        if elapsed > duration + 0.05 {
            return
        }
        if aInput.isReadyForMoreMediaData {
            if aInput.append(sampleBuffer) {
                audioSampleCount += 1
            }
        }
    }

    private func handleVideoBuffer(_ sampleBuffer: CMSampleBuffer) {
        let now = Date()
        if firstVideoDate == nil {
            firstVideoDate = now
        }
        let sinceFirst = now.timeIntervalSince(firstVideoDate!)
        let adjusting = videoDevice.isAdjustingExposure || videoDevice.isAdjustingWhiteBalance
        let extraAdjustCap = warmupSeconds + 0.8
        if writer == nil && (sinceFirst < warmupSeconds || (adjusting && sinceFirst < extraAdjustCap)) {
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard pts.isValid else { return }

        if writer == nil {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let srcW = CVPixelBufferGetWidth(pixelBuffer)
            let srcH = CVPixelBufferGetHeight(pixelBuffer)
            guard startWriter(srcWidth: srcW, srcHeight: srcH, startPTS: pts) else { return }
        }

        guard let w = writer, let vInput = videoInput else { return }
        if w.status == .failed {
            abortWithError(w.error?.localizedDescription ?? "AVAssetWriter entered failed state.")
            return
        }
        guard w.status == .writing else { return }

        let elapsed = CMTimeGetSeconds(CMTimeSubtract(pts, recordStartPTS))
        lastSeenPTS = pts

        if elapsed >= duration {
            finishWriting()
            return
        }

        let minFrameGap = (1.0 / Double(targetFps)) * 0.92
        if lastVideoPTS.isValid {
            let gap = CMTimeGetSeconds(CMTimeSubtract(pts, lastVideoPTS))
            if gap < minFrameGap {
                return
            }
        }

        if vInput.isReadyForMoreMediaData {
            if vInput.append(sampleBuffer) {
                lastVideoPTS = pts
                videoFrameCount += 1
            } else if w.status == .failed {
                abortWithError(w.error?.localizedDescription ?? "Failed appending video frame.")
            }
        }
    }

    private func startWriter(srcWidth: Int, srcHeight: Int, startPTS: CMTime) -> Bool {
        var targetW = srcWidth
        var targetH = srcHeight
        if maxHeight > 0 && srcHeight > maxHeight {
            let scale = Double(maxHeight) / Double(srcHeight)
            targetH = maxHeight
            targetW = Int(round(Double(srcWidth) * scale))
        }
        targetW = max(2, targetW - (targetW % 2))
        targetH = max(2, targetH - (targetH % 2))
        outWidth = targetW
        outHeight = targetH

        let fileType: AVFileType = (outputURL.pathExtension.lowercased() == "mov") ? .mov : .mp4
        try? FileManager.default.removeItem(at: outputURL)

        let newWriter: AVAssetWriter
        do {
            newWriter = try AVAssetWriter(outputURL: outputURL, fileType: fileType)
        } catch {
            abortWithError("Could not initialize AVAssetWriter: \(error.localizedDescription)")
            return false
        }
        newWriter.shouldOptimizeForNetworkUse = true

        let pixelsPerSec = Double(targetW * targetH * targetFps)
        let videoBitrate = max(450_000, min(6_000_000, Int(pixelsPerSec * 0.14)))
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: targetW,
            AVVideoHeightKey: targetH,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: videoBitrate,
                AVVideoExpectedSourceFrameRateKey: targetFps,
                AVVideoMaxKeyFrameIntervalKey: max(15, targetFps * 2),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel,
            ],
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        guard newWriter.canAdd(vInput) else {
            abortWithError("Could not add H.264 video input to AVAssetWriter.")
            return false
        }
        newWriter.add(vInput)

        var aInput: AVAssetWriterInput? = nil
        if expectAudio {
            let channels = max(1, min(2, detectedAudioChannels))
            let sampleRate: Double = (detectedAudioSampleRate >= 44100) ? detectedAudioSampleRate : 44100
            let bitrate = (channels == 1) ? 96_000 : 128_000
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: bitrate,
            ]
            let candidate = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            candidate.expectsMediaDataInRealTime = true
            if newWriter.canAdd(candidate) {
                newWriter.add(candidate)
                aInput = candidate
            }
        }

        guard newWriter.startWriting() else {
            abortWithError("AVAssetWriter failed to start: \(newWriter.error?.localizedDescription ?? "unknown error")")
            return false
        }
        newWriter.startSession(atSourceTime: startPTS)

        writer = newWriter
        videoInput = vInput
        audioInput = aInput
        recordStartPTS = startPTS
        return true
    }

    private func finishWriting() {
        if finishing { return }
        finishing = true
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        guard let w = writer else {
            markCompleted(error: "No frames were recorded.")
            return
        }
        w.finishWriting { [weak self] in
            guard let self = self else { return }
            if w.status == .completed {
                self.markCompleted(error: nil)
            } else {
                self.markCompleted(error: w.error?.localizedDescription ?? "AVAssetWriter finished with status \(w.status.rawValue)")
            }
        }
    }

    private func abortWithError(_ message: String) {
        if finishing { return }
        finishing = true
        writer?.cancelWriting()
        markCompleted(error: message)
    }

    private func markCompleted(error: String?) {
        stateLock.lock()
        if let err = error, fatalError == nil {
            fatalError = err
        }
        completed = true
        stateLock.unlock()
    }

    func forceFinishIfRunning() {
        queue.sync {
            if !self.finishing && !self.completed {
                if self.writer != nil && self.videoFrameCount > 0 {
                    self.finishWriting()
                } else {
                    self.abortWithError("Timed out waiting for video frames from '\(self.videoDevice.localizedName)'.")
                }
            }
        }
        _ = waitOnMainRunLoop(timeoutSeconds: 8.0) { self.isCompleted() }
    }

    func isCompleted() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return completed
    }

    func result() -> (ClipResult?, String?) {
        stateLock.lock()
        let err = fatalError
        stateLock.unlock()
        if let err = err {
            return (nil, err)
        }
        let actualDur: Double
        if recordStartPTS.isValid && lastSeenPTS.isValid {
            actualDur = max(0, CMTimeGetSeconds(CMTimeSubtract(lastSeenPTS, recordStartPTS)))
        } else {
            actualDur = duration
        }
        return (
            ClipResult(
                width: outWidth,
                height: outHeight,
                videoFrames: videoFrameCount,
                audioRecorded: audioSampleCount > 0,
                actualDuration: actualDur
            ),
            nil
        )
    }
}

func recordClip(
    videoDevice: AVCaptureDevice,
    audioDevice: AVCaptureDevice?,
    duration: Double,
    warmupSeconds: Double,
    maxHeight: Int,
    fps: Int,
    outputURL: URL
) -> ClipResult {
    let session = AVCaptureSession()
    session.beginConfiguration()
    configureBestPreset(session: session, maxHeight: maxHeight)

    do {
        let videoInput = try AVCaptureDeviceInput(device: videoDevice)
        guard session.canAddInput(videoInput) else {
            fail("Could not add video input for '\(videoDevice.localizedName)'.")
        }
        session.addInput(videoInput)
    } catch {
        fail("Failed to open camera '\(videoDevice.localizedName)': \(error.localizedDescription)")
    }

    var audioAttached = false
    if let audioDev = audioDevice {
        do {
            let audioInput = try AVCaptureDeviceInput(device: audioDev)
            if session.canAddInput(audioInput) {
                session.addInput(audioInput)
                audioAttached = true
            } else {
                eprintln("Warning: could not attach audio input '\(audioDev.localizedName)'; recording video only.")
            }
        } catch {
            eprintln("Warning: failed to open audio input '\(audioDev.localizedName)' (\(error.localizedDescription)); recording video only.")
        }
    }

    let parentDir = outputURL.deletingLastPathComponent()
    do {
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
    } catch {
        fail("Could not create output directory \(parentDir.path): \(error.localizedDescription)")
    }

    let writerQueue = DispatchQueue(label: "cam.clip.writer")
    let recorder = NativeMP4Recorder(
        queue: writerQueue,
        outputURL: outputURL,
        videoDevice: videoDevice,
        expectAudio: audioAttached,
        duration: duration,
        warmupSeconds: warmupSeconds,
        maxHeight: maxHeight,
        targetFps: fps
    )

    let videoOutput = AVCaptureVideoDataOutput()
    videoOutput.alwaysDiscardsLateVideoFrames = true
    videoOutput.videoSettings = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    videoOutput.setSampleBufferDelegate(recorder, queue: writerQueue)
    guard session.canAddOutput(videoOutput) else {
        fail("Could not configure video output.")
    }
    session.addOutput(videoOutput)

    if audioAttached {
        let audioOutput = AVCaptureAudioDataOutput()
        audioOutput.setSampleBufferDelegate(recorder, queue: writerQueue)
        if session.canAddOutput(audioOutput) {
            session.addOutput(audioOutput)
        } else {
            eprintln("Warning: could not attach audio output; recording video only.")
        }
    }

    session.commitConfiguration()
    session.startRunning()

    let timeout = max(14.0, warmupSeconds + duration + 10.0)
    let doneInTime = waitOnMainRunLoop(timeoutSeconds: timeout) {
        recorder.isCompleted()
    }
    if !doneInTime {
        recorder.forceFinishIfRunning()
    }
    session.stopRunning()

    let (res, err) = recorder.result()
    if let err = err {
        fail("Recording failed: \(err)")
    }
    guard let clipResult = res, clipResult.videoFrames > 0 else {
        fail("Recording produced no video frames from '\(videoDevice.localizedName)'.")
    }
    return clipResult
}

// MARK: - CLI Argument Parsing

struct ParsedArgs {
    var positionals: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []
}

let booleanFlags: Set<String> = [
    "--json", "--no-audio", "--audio", "--no-notify", "--notify",
    "--confirm", "--sheet", "--no-sheet", "--no-fallback", "-h", "--help", "--version",
]

func parseArgs(_ raw: [String]) -> ParsedArgs {
    var result = ParsedArgs()
    var i = 0
    while i < raw.count {
        let arg = raw[i]
        if arg == "--" {
            result.positionals.append(contentsOf: raw[(i + 1)...])
            break
        }
        if arg.hasPrefix("-") && arg != "-" {
            if let eq = arg.firstIndex(of: "=") {
                let key = String(arg[..<eq])
                let val = String(arg[arg.index(after: eq)...])
                result.options[key] = val
            } else if booleanFlags.contains(arg) {
                result.flags.insert(arg)
            } else if i + 1 < raw.count {
                result.options[arg] = raw[i + 1]
                i += 1
            } else {
                fail("Option '\(arg)' requires a value.")
            }
        } else {
            result.positionals.append(arg)
        }
        i += 1
    }
    return result
}

func optionValue(_ parsed: ParsedArgs, _ names: String...) -> String? {
    for n in names {
        if let v = parsed.options[n] { return v }
    }
    return nil
}

func parseBool(_ s: String) -> Bool? {
    switch s.lowercased() {
    case "true", "1", "yes", "on": return true
    case "false", "0", "no", "off": return false
    default: return nil
    }
}

func printUsage() {
    let usage = """
    cam \(camVersion) — Zero-dependency macOS CLI for grabbing camera frames, bursts, and MP4 clips.

    USAGE:
      cam <command> [options]

    COMMANDS:
      list                      List connected cameras & audio inputs (shows macOS defaults)
      snap [options]            Capture a single still frame (JPEG/PNG)
      clip [seconds] [options]  Record a short H.264 + AAC MP4 clip (video + audio by default)
      burst [count] [options]   Capture multiple frames + timestamped contact sheet
      config [show|path|get <key>|set <key> <val>|reset]
                                View or update config (\(configFileURL.path))
      doctor [--json]           Check macOS permissions, cameras, mics, config, and PATH

    COMMON OPTIONS:
      -d, --device <name>       Camera name/substring or "system" (default: macOS preference)
      --audio-device <name>     Mic name/substring, "system", or "match_video"
      --no-audio / --audio      Disable or enable microphone audio on clips
      -o, --output <path>       Save to explicit path (bypasses rolling cache)
      --max-height <px>         Max output height (default: 1080 snap, 720 clip)
      --fps <n>                 Video framerate for clip (default: 15)
      --quality <0.1-1.0>       JPEG quality for snap/burst (default: 0.85)
      --warmup <sec>            Auto-exposure settle time in seconds (default: 0.8)
      --interval <sec>          Seconds between burst frames (default: 0.5)
      --sheet / --no-sheet      Generate contact sheet on burst (default: on)
      --confirm                 Force Allow/Cancel confirmation popup (default: on in config)
      --notify / --no-notify    Override macOS capture notification
      --no-fallback             Fail instead of falling back if preferred device is unplugged
      --json                    Print structured JSON metadata to stdout
      --version                 Print version
      -h, --help                Show this help

    ENVIRONMENT VARIABLES:
      CAM_DEVICE, CAM_AUDIO_DEVICE, CAM_AUDIO_ENABLED, CAM_NOTIFY, CAM_AGENT_POLICY,
      CAM_CACHE_DIR, XDG_CONFIG_HOME, XDG_CACHE_HOME
    """
    print(usage)
}

// MARK: - Subcommands

func cmdList(_ parsed: ParsedArgs, config: CamConfig) {
    let videoDevices = discoverVideoDevices()
    let audioDevices = discoverAudioDevices()
    let sysVideo = systemPreferredVideoDevice(from: videoDevices)
    let sysAudio = systemPreferredAudioDevice(from: audioDevices)

    let activeVideo: AVCaptureDevice? = {
        if videoDevices.isEmpty { return nil }
        if config.video_device.caseInsensitiveCompare("system") == .orderedSame {
            return sysVideo
        }
        return matchDevice(query: config.video_device, in: videoDevices) ?? sysVideo
    }()

    let activeAudio: AVCaptureDevice? = {
        if audioDevices.isEmpty { return nil }
        if config.audio_device.caseInsensitiveCompare("system") == .orderedSame {
            return sysAudio
        }
        if config.audio_device.caseInsensitiveCompare("match_video") == .orderedSame, let av = activeVideo {
            return matchDevice(query: av.localizedName, in: audioDevices) ?? sysAudio
        }
        return matchDevice(query: config.audio_device, in: audioDevices) ?? sysAudio
    }()

    if parsed.flags.contains("--json") {
        let vList: [[String: Any]] = videoDevices.map { d in
            [
                "name": d.localizedName,
                "unique_id": d.uniqueID,
                "model_id": d.modelID,
                "is_system_default": d.uniqueID == sysVideo?.uniqueID,
                "is_active": d.uniqueID == activeVideo?.uniqueID,
            ]
        }
        let aList: [[String: Any]] = audioDevices.map { d in
            [
                "name": d.localizedName,
                "unique_id": d.uniqueID,
                "model_id": d.modelID,
                "is_system_default": d.uniqueID == sysAudio?.uniqueID,
                "is_active": d.uniqueID == activeAudio?.uniqueID,
            ]
        }
        printJSON([
            "video_devices": vList,
            "audio_devices": aList,
            "configured_video_device": config.video_device,
            "configured_audio_device": config.audio_device,
        ])
        return
    }

    print("Cameras (video_device=\(config.video_device)):")
    if videoDevices.isEmpty {
        print("  (none connected)")
    } else {
        for (i, d) in videoDevices.enumerated() {
            var tags: [String] = []
            if d.uniqueID == sysVideo?.uniqueID { tags.append("macos-default") }
            if d.uniqueID == activeVideo?.uniqueID { tags.append("active") }
            let suffix = tags.isEmpty ? "" : " [\(tags.joined(separator: ", "))]"
            print("  [\(i)] \(d.localizedName)\(suffix)")
        }
    }

    print("\nAudio Inputs (audio_device=\(config.audio_device), audio_enabled=\(config.audio_enabled)):")
    if audioDevices.isEmpty {
        print("  (none connected)")
    } else {
        for (i, d) in audioDevices.enumerated() {
            var tags: [String] = []
            if d.uniqueID == sysAudio?.uniqueID { tags.append("macos-default") }
            if d.uniqueID == activeAudio?.uniqueID { tags.append("active") }
            let suffix = tags.isEmpty ? "" : " [\(tags.joined(separator: ", "))]"
            print("  [\(i)] \(d.localizedName)\(suffix)")
        }
    }
}

func cmdDoctor(_ parsed: ParsedArgs) {
    let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
    let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
    let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    let videoDevices = discoverVideoDevices()
    let audioDevices = discoverAudioDevices()
    let sysVideo = systemPreferredVideoDevice(from: videoDevices)
    let sysAudio = systemPreferredAudioDevice(from: audioDevices)
    let (rawCfg, parseErr) = loadRawConfig(createIfMissing: false)
    let (cfg, activeEnv) = applyEnvOverrides(rawCfg)
    let pathHit = findExecutableInPath("cam")
    let cachePath = expandPath(cfg.cache_dir)
    let cacheWritable: Bool = {
        let fm = FileManager.default
        if fm.fileExists(atPath: cachePath) {
            return fm.isWritableFile(atPath: cachePath)
        }
        let parent = URL(fileURLWithPath: cachePath).deletingLastPathComponent().path
        return fm.isWritableFile(atPath: parent)
    }()

    let activeVideo: AVCaptureDevice? = {
        if videoDevices.isEmpty { return nil }
        if cfg.video_device.caseInsensitiveCompare("system") == .orderedSame { return sysVideo }
        return matchDevice(query: cfg.video_device, in: videoDevices) ?? sysVideo
    }()

    let activeAudio: AVCaptureDevice? = {
        if audioDevices.isEmpty { return nil }
        if cfg.audio_device.caseInsensitiveCompare("system") == .orderedSame { return sysAudio }
        if cfg.audio_device.caseInsensitiveCompare("match_video") == .orderedSame, let av = activeVideo {
            return matchDevice(query: av.localizedName, in: audioDevices) ?? sysAudio
        }
        return matchDevice(query: cfg.audio_device, in: audioDevices) ?? sysAudio
    }()

    let hasBlocker = (camStatus == .denied || camStatus == .restricted || videoDevices.isEmpty)

    if parsed.flags.contains("--json") {
        printJSON([
            "version": camVersion,
            "macos_version": osVersion,
            "camera_permission": authStatusName(camStatus),
            "microphone_permission": authStatusName(micStatus),
            "cameras_count": videoDevices.count,
            "active_camera": activeVideo?.localizedName ?? NSNull(),
            "system_default_camera": sysVideo?.localizedName ?? NSNull(),
            "audio_inputs_count": audioDevices.count,
            "active_audio_input": activeAudio?.localizedName ?? NSNull(),
            "system_default_audio_input": sysAudio?.localizedName ?? NSNull(),
            "config_path": configFileURL.path,
            "config_exists": FileManager.default.fileExists(atPath: configFileURL.path),
            "config_error": parseErr ?? NSNull(),
            "env_overrides": activeEnv,
            "agent_policy": cfg.agent_policy,
            "confirm": cfg.confirm,
            "notify": cfg.notify,
            "cache_dir": cachePath,
            "cache_writable": cacheWritable,
            "retention_days": cfg.retention_days,
            "cam_in_path": pathHit ?? NSNull(),
            "ok": !hasBlocker,
        ])
        if hasBlocker { exit(1) }
        return
    }

    print("cam doctor (v\(camVersion))")
    print("  [ok]   macOS: \(osVersion)")

    if let p = pathHit {
        print("  [ok]   PATH: \(p)")
    } else {
        print("  [warn] PATH: 'cam' not found in PATH (add your install dir, e.g. ~/.local/bin, to PATH)")
    }

    switch camStatus {
    case .authorized:
        print("  [ok]   Camera permission: authorized")
    case .notDetermined:
        print("  [warn] Camera permission: not_determined (macOS will prompt on first capture)")
    case .denied, .restricted:
        print("  [fail] Camera permission: \(authStatusName(camStatus)) -> enable your terminal/host app in System Settings -> Privacy & Security -> Camera")
    @unknown default:
        print("  [warn] Camera permission: unknown")
    }

    switch micStatus {
    case .authorized:
        print("  [ok]   Microphone permission: authorized")
    case .notDetermined:
        print("  [warn] Microphone permission: not_determined (macOS will prompt on first clip with audio)")
    case .denied, .restricted:
        print("  [warn] Microphone permission: \(authStatusName(micStatus)) -> enable in System Settings -> Privacy & Security -> Microphone (or use --no-audio)")
    @unknown default:
        print("  [warn] Microphone permission: unknown")
    }

    if let av = activeVideo {
        print("  [ok]   Cameras (\(videoDevices.count)): active='\(av.localizedName)' (macos-default='\(sysVideo?.localizedName ?? "none")')")
    } else {
        print("  [fail] Cameras: none detected (connect a webcam or enable Continuity Camera)")
    }

    if let aa = activeAudio {
        print("  [ok]   Audio inputs (\(audioDevices.count)): active='\(aa.localizedName)' (macos-default='\(sysAudio?.localizedName ?? "none")')")
    } else {
        print("  [warn] Audio inputs: none detected (clips will record video only)")
    }

    if let err = parseErr {
        print("  [warn] Config (\(configFileURL.path)): parse error (\(err)); using defaults")
    } else if FileManager.default.fileExists(atPath: configFileURL.path) {
        print("  [ok]   Config: \(configFileURL.path) (confirm=\(cfg.confirm), agent_policy=\(cfg.agent_policy), notify=\(cfg.notify))")
    } else {
        print("  [ok]   Config: using defaults (confirm=\(cfg.confirm), will create \(configFileURL.path) on first run)")
    }

    if !activeEnv.isEmpty {
        let pairs = activeEnv.keys.sorted().map { "\($0)=\(activeEnv[$0]!)" }.joined(separator: ", ")
        print("  [ok]   Env overrides: \(pairs)")
    }

    if cacheWritable {
        print("  [ok]   Cache: \(cachePath) (retention=\(cfg.retention_days)d)")
    } else {
        print("  [warn] Cache: \(cachePath) is not writable")
    }

    if hasBlocker {
        exit(1)
    }
}

func cmdSnap(_ parsed: ParsedArgs, config: CamConfig) {
    let explicitDevice = optionValue(parsed, "--device", "-d")
    let allowFallback = !parsed.flags.contains("--no-fallback")
    let resolved = resolveVideoDevice(explicitOverride: explicitDevice, config: config, allowFallback: allowFallback)
    if let note = resolved.note { eprintln("Note: \(note)") }

    let maxHeight = optionValue(parsed, "--max-height", "--res").flatMap(Int.init) ?? config.snap_max_height
    let quality = optionValue(parsed, "--quality").flatMap(Double.init) ?? config.snap_quality
    let warmup = optionValue(parsed, "--warmup").flatMap(Double.init) ?? config.warmup_seconds
    let shouldConfirm = config.confirm || parsed.flags.contains("--confirm")
    let shouldNotify = parsed.flags.contains("--no-notify") ? false : (parsed.flags.contains("--notify") ? true : config.notify)

    if shouldConfirm {
        requireCaptureConfirmation(
            title: "Allow camera snapshot?",
            details: "cam wants to capture a single frame from \"\(resolved.device.localizedName)\".",
            symbolName: "camera.fill"
        )
    }

    ensureMediaPermission(for: .video)

    let outURL: URL
    if let explicitOut = optionValue(parsed, "-o", "--output") {
        outURL = URL(fileURLWithPath: expandPath(explicitOut))
    } else {
        let cacheDir = ensureCacheDirAndPrune(config: config)
        outURL = cacheDir.appendingPathComponent("snap-\(timestampString()).jpg")
    }

    if shouldNotify {
        sendNotification(title: "cam", message: "Capturing frame from \(resolved.device.localizedName)")
    }

    let frames = captureFrames(
        videoDevice: resolved.device,
        count: 1,
        interval: 0,
        warmupSeconds: warmup,
        maxHeight: maxHeight
    )
    let frame = frames[0].image
    do {
        try saveImage(frame, to: outURL, quality: quality)
    } catch {
        fail(error.localizedDescription)
    }

    if parsed.flags.contains("--json") {
        printJSON([
            "mode": "snap",
            "path": outURL.path,
            "device": resolved.device.localizedName,
            "width": frame.width,
            "height": frame.height,
            "fell_back": resolved.fellBack,
            "timestamp": isoTimestamp(),
        ])
    } else {
        print(outURL.path)
    }
}

func cmdBurst(_ parsed: ParsedArgs, config: CamConfig) {
    let explicitDevice = optionValue(parsed, "--device", "-d")
    let allowFallback = !parsed.flags.contains("--no-fallback")
    let resolved = resolveVideoDevice(explicitOverride: explicitDevice, config: config, allowFallback: allowFallback)
    if let note = resolved.note { eprintln("Note: \(note)") }

    let count: Int
    if let pos = parsed.positionals.first, let n = Int(pos), n > 0 {
        count = n
    } else if let opt = optionValue(parsed, "--count", "-n").flatMap(Int.init), opt > 0 {
        count = opt
    } else {
        count = config.burst_count
    }

    let interval: Double
    if parsed.positionals.count >= 2, let iv = Double(parsed.positionals[1]), iv >= 0 {
        interval = iv
    } else if let opt = optionValue(parsed, "--interval", "-i").flatMap(Double.init), opt >= 0 {
        interval = opt
    } else {
        interval = config.burst_interval
    }

    let maxHeight = optionValue(parsed, "--max-height", "--res").flatMap(Int.init) ?? config.snap_max_height
    let quality = optionValue(parsed, "--quality").flatMap(Double.init) ?? config.snap_quality
    let warmup = optionValue(parsed, "--warmup").flatMap(Double.init) ?? config.warmup_seconds
    let makeSheet = parsed.flags.contains("--no-sheet") ? false : (parsed.flags.contains("--sheet") ? true : config.burst_sheet)
    let shouldConfirm = config.confirm || parsed.flags.contains("--confirm")
    let shouldNotify = parsed.flags.contains("--no-notify") ? false : (parsed.flags.contains("--notify") ? true : config.notify)

    if shouldConfirm {
        requireCaptureConfirmation(
            title: "Allow camera burst?",
            details: String(format: "cam wants to capture %d frames (%.1fs apart) from \"%@\".", count, interval, resolved.device.localizedName),
            symbolName: "camera.fill"
        )
    }

    ensureMediaPermission(for: .video)

    let burstDir: URL
    var customSheetURL: URL? = nil
    if let explicitOut = optionValue(parsed, "-o", "--output") {
        let expanded = expandPath(explicitOut)
        let lower = expanded.lowercased()
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") {
            let url = URL(fileURLWithPath: expanded)
            customSheetURL = url
            burstDir = url.deletingLastPathComponent()
        } else {
            burstDir = URL(fileURLWithPath: expanded, isDirectory: true)
        }
    } else {
        let cacheDir = ensureCacheDirAndPrune(config: config)
        burstDir = cacheDir.appendingPathComponent("burst-\(timestampString())", isDirectory: true)
    }

    if shouldNotify {
        sendNotification(
            title: "cam",
            message: String(format: "Capturing %d-frame burst (%.1fs interval) from %@", count, interval, resolved.device.localizedName)
        )
    }

    let frames = captureFrames(
        videoDevice: resolved.device,
        count: count,
        interval: interval,
        warmupSeconds: warmup,
        maxHeight: maxHeight
    )

    var framePaths: [String] = []
    if customSheetURL == nil {
        do {
            try FileManager.default.createDirectory(at: burstDir, withIntermediateDirectories: true)
            for (idx, item) in frames.enumerated() {
                let fURL = burstDir.appendingPathComponent(String(format: "frame-%02d.jpg", idx + 1))
                try saveImage(item.image, to: fURL, quality: quality)
                framePaths.append(fURL.path)
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    var sheetPath: String? = nil
    var sheetDims: (width: Int, height: Int)? = nil
    if makeSheet || customSheetURL != nil {
        let targetSheetURL = customSheetURL ?? burstDir.appendingPathComponent("sheet.jpg")
        do {
            sheetDims = try buildContactSheet(frames: frames, quality: quality, to: targetSheetURL)
            sheetPath = targetSheetURL.path
        } catch {
            fail("Failed to create contact sheet: \(error.localizedDescription)")
        }
    }

    if parsed.flags.contains("--json") {
        var payload: [String: Any] = [
            "mode": "burst",
            "device": resolved.device.localizedName,
            "count": frames.count,
            "interval": interval,
            "frames": framePaths,
            "dir": burstDir.path,
            "fell_back": resolved.fellBack,
            "timestamp": isoTimestamp(),
        ]
        if let sp = sheetPath {
            payload["sheet"] = sp
            if let dims = sheetDims {
                payload["sheet_width"] = dims.width
                payload["sheet_height"] = dims.height
            }
        }
        printJSON(payload)
    } else if let sp = sheetPath {
        print(sp)
        if !framePaths.isEmpty {
            eprintln("Individual frames (\(framePaths.count)): \(burstDir.path)")
        }
    } else {
        for p in framePaths {
            print(p)
        }
    }
}

func cmdClip(_ parsed: ParsedArgs, config: CamConfig) {
    let explicitDevice = optionValue(parsed, "--device", "-d")
    let explicitAudio = optionValue(parsed, "--audio-device")
    let allowFallback = !parsed.flags.contains("--no-fallback")
    let audioEnabled = parsed.flags.contains("--no-audio") ? false : (parsed.flags.contains("--audio") ? true : config.audio_enabled)

    let resolvedVideo = resolveVideoDevice(explicitOverride: explicitDevice, config: config, allowFallback: allowFallback)
    if let note = resolvedVideo.note { eprintln("Note: \(note)") }

    var resolvedAudio: ResolvedAudio? = nil
    if audioEnabled {
        resolvedAudio = resolveAudioDevice(
            explicitOverride: explicitAudio,
            config: config,
            videoDevice: resolvedVideo.device,
            allowFallback: allowFallback
        )
        if let note = resolvedAudio?.note { eprintln("Note: \(note)") }
        if resolvedAudio == nil {
            eprintln("Warning: no audio input found; recording video only.")
        }
    }

    let duration: Double
    if let pos = parsed.positionals.first, let d = Double(pos), d > 0 {
        duration = d
    } else if let opt = optionValue(parsed, "--duration", "-t").flatMap(Double.init), opt > 0 {
        duration = opt
    } else {
        duration = config.clip_duration
    }

    let maxHeight = optionValue(parsed, "--max-height", "--res").flatMap(Int.init) ?? config.clip_max_height
    let fps = optionValue(parsed, "--fps").flatMap(Int.init) ?? config.clip_fps
    let warmup = optionValue(parsed, "--warmup").flatMap(Double.init) ?? config.warmup_seconds
    let shouldConfirm = config.confirm || parsed.flags.contains("--confirm")
    let shouldNotify = parsed.flags.contains("--no-notify") ? false : (parsed.flags.contains("--notify") ? true : config.notify)

    if shouldConfirm {
        let title = (resolvedAudio != nil) ? "Allow video + audio recording?" : "Allow video recording?"
        let details: String
        if let a = resolvedAudio {
            details = String(
                format: "cam wants to record a %.1fs clip from camera \"%@\" and microphone \"%@\".",
                duration,
                resolvedVideo.device.localizedName,
                a.device.localizedName
            )
        } else {
            details = String(
                format: "cam wants to record a %.1fs video-only clip from camera \"%@\".",
                duration,
                resolvedVideo.device.localizedName
            )
        }
        requireCaptureConfirmation(
            title: title,
            details: details,
            symbolName: "video.fill"
        )
    }

    ensureMediaPermission(for: .video)
    if resolvedAudio != nil {
        ensureMediaPermission(for: .audio)
    }

    let outURL: URL
    if let explicitOut = optionValue(parsed, "-o", "--output") {
        outURL = URL(fileURLWithPath: expandPath(explicitOut))
    } else {
        let cacheDir = ensureCacheDirAndPrune(config: config)
        outURL = cacheDir.appendingPathComponent("clip-\(timestampString()).mp4")
    }

    if shouldNotify {
        let audioLabel = (resolvedAudio != nil) ? "video + audio" : "video only"
        sendNotification(
            title: "cam",
            message: String(format: "Recording %.1fs clip (%@) from %@", duration, audioLabel, resolvedVideo.device.localizedName)
        )
    }

    let clipRes = recordClip(
        videoDevice: resolvedVideo.device,
        audioDevice: resolvedAudio?.device,
        duration: duration,
        warmupSeconds: warmup,
        maxHeight: maxHeight,
        fps: fps,
        outputURL: outURL
    )

    if parsed.flags.contains("--json") {
        var payload: [String: Any] = [
            "mode": "clip",
            "path": outURL.path,
            "device": resolvedVideo.device.localizedName,
            "audio_enabled": clipRes.audioRecorded,
            "duration": round(clipRes.actualDuration * 100) / 100,
            "width": clipRes.width,
            "height": clipRes.height,
            "fps": fps,
            "frames": clipRes.videoFrames,
            "fell_back": resolvedVideo.fellBack,
            "timestamp": isoTimestamp(),
        ]
        if clipRes.audioRecorded, let a = resolvedAudio {
            payload["audio_device"] = a.device.localizedName
        }
        printJSON(payload)
    } else {
        print(outURL.path)
    }
}

func cmdConfig(_ parsed: ParsedArgs) {
    let (rawConfig, parseErr) = loadRawConfig(createIfMissing: true)
    if let err = parseErr {
        eprintln("Warning: could not parse \(configFileURL.path) (\(err)); using defaults.")
    }
    let effective = applyEnvOverrides(rawConfig).config

    let action = parsed.positionals.first ?? "show"
    switch action {
    case "show":
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(rawConfig), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    case "path":
        print(configFileURL.path)
    case "reset":
        do {
            try saveConfig(.defaults)
            print("Reset \(configFileURL.path) to defaults.")
        } catch {
            fail("Could not write config: \(error.localizedDescription)")
        }
    case "get":
        guard parsed.positionals.count >= 2 else {
            fail("Usage: cam config get <key>")
        }
        let key = parsed.positionals[1]
        let mirror = Mirror(reflecting: effective)
        for child in mirror.children {
            if child.label == key {
                print("\(child.value)")
                return
            }
        }
        fail("Unknown config key '\(key)'. Run 'cam config show' to see valid keys.")
    case "set":
        guard parsed.positionals.count >= 3 else {
            fail("Usage: cam config set <key> <value>")
        }
        let key = parsed.positionals[1]
        let val = parsed.positionals[2]
        var updated = rawConfig
        switch key {
        case "video_device": updated.video_device = val
        case "audio_device": updated.audio_device = val
        case "audio_enabled":
            guard let b = parseBool(val) else { fail("Expected boolean for audio_enabled") }
            updated.audio_enabled = b
        case "snap_max_height":
            guard let n = Int(val), n > 0 else { fail("Expected positive integer for snap_max_height") }
            updated.snap_max_height = n
        case "snap_quality":
            guard let d = Double(val), d >= 0.1, d <= 1.0 else { fail("Expected number 0.1-1.0 for snap_quality") }
            updated.snap_quality = d
        case "clip_max_height":
            guard let n = Int(val), n > 0 else { fail("Expected positive integer for clip_max_height") }
            updated.clip_max_height = n
        case "clip_fps":
            guard let n = Int(val), n > 0, n <= 60 else { fail("Expected integer 1-60 for clip_fps") }
            updated.clip_fps = n
        case "clip_duration":
            guard let d = Double(val), d > 0 else { fail("Expected positive number for clip_duration") }
            updated.clip_duration = d
        case "burst_count":
            guard let n = Int(val), n > 0 else { fail("Expected positive integer for burst_count") }
            updated.burst_count = n
        case "burst_interval":
            guard let d = Double(val), d >= 0 else { fail("Expected non-negative number for burst_interval") }
            updated.burst_interval = d
        case "burst_sheet":
            guard let b = parseBool(val) else { fail("Expected boolean for burst_sheet") }
            updated.burst_sheet = b
        case "warmup_seconds":
            guard let d = Double(val), d >= 0 else { fail("Expected non-negative number for warmup_seconds") }
            updated.warmup_seconds = d
        case "cache_dir":
            updated.cache_dir = val
        case "retention_days":
            guard let n = Int(val), n >= 0 else { fail("Expected non-negative integer for retention_days") }
            updated.retention_days = n
        case "confirm":
            guard let b = parseBool(val) else { fail("Expected boolean for confirm") }
            updated.confirm = b
        case "notify":
            guard let b = parseBool(val) else { fail("Expected boolean for notify") }
            updated.notify = b
        case "agent_policy":
            let norm = val.lowercased()
            guard norm == "explicit" || norm == "proactive" else {
                fail("agent_policy must be 'explicit' or 'proactive'")
            }
            updated.agent_policy = norm
        default:
            fail("Unknown config key '\(key)'. Run 'cam config show' to see valid keys.")
        }
        do {
            try saveConfig(updated)
            print("Set \(key) = \(val)")
        } catch {
            fail("Could not save config: \(error.localizedDescription)")
        }
    default:
        fail("Unknown config subcommand '\(action)'. Use show, path, get, set, or reset.")
    }
}

// MARK: - Main

let rawArgs = Array(CommandLine.arguments.dropFirst())
if rawArgs.isEmpty || rawArgs.first == "-h" || rawArgs.first == "--help" {
    printUsage()
    exit(0)
}
if rawArgs.first == "--version" {
    print("cam \(camVersion)")
    exit(0)
}

let subcommand = rawArgs[0]
let parsed = parseArgs(Array(rawArgs.dropFirst()))
if parsed.flags.contains("-h") || parsed.flags.contains("--help") {
    printUsage()
    exit(0)
}

switch subcommand {
case "doctor":
    cmdDoctor(parsed)
case "config":
    cmdConfig(parsed)
case "list", "devices":
    cmdList(parsed, config: loadEffectiveConfig(createIfMissing: true))
case "snap", "photo", "frame":
    cmdSnap(parsed, config: loadEffectiveConfig(createIfMissing: true))
case "burst", "frames":
    cmdBurst(parsed, config: loadEffectiveConfig(createIfMissing: true))
case "clip", "video", "record":
    cmdClip(parsed, config: loadEffectiveConfig(createIfMissing: true))
default:
    eprintln("cam: unknown command '\(subcommand)'")
    printUsage()
    exit(2)
}
