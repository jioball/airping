import Foundation
import AVFoundation
import MediaPlayer
import CoreBluetooth
import UIKit
import AudioToolbox

/// Core of AirPing.
///
/// 1. Armed mode plays a near-silent audio loop and owns the Now Playing slot.
///    A single/double/triple press on the AirPods stem arrives as a remote media
///    command; any of them triggers the alarm.
/// 2. Sonar mode scans BLE advertisements and turns AirPods RSSI into faster/higher
///    ticks, giving you hot/cold guidance in your ears while you walk.
final class FinderEngine: NSObject, ObservableObject {

    // MARK: Published state
    @Published var isArmed = false
    @Published var isRinging = false
    @Published var airPodsConnected = false
    @Published var airPodsName: String?
    @Published var routeDescription = "No audio route"
    @Published var sonarEnabled = false
    @Published var rssi: Int?
    @Published var proximity: Double = 0
    @Published var distanceMeters: Double?
    @Published var detectedName: String?
    @Published var scanState = "Sonar off"
    @Published var lastEvent = "Ready"
    @Published var autoArmOnBackground: Bool = UserDefaults.standard.bool(forKey: "airping.autoArmOnBackground")
    @Published var restoreArmedOnLaunch: Bool =
        (UserDefaults.standard.object(forKey: "airping.restoreArmedOnLaunch") as? Bool) ?? true
    @Published var loopbackStatus = "Loopback trigger: starting…"

    // MARK: Audio
    private let session = AVAudioSession.sharedInstance()
    private var silentPlayer: AVAudioPlayer?
    private var alarmPlayer: AVAudioPlayer?
    private var tickPlayer: AVAudioPlayer?
    private var routeObserver: NSObjectProtocol?
    private var vibrateTimer: Timer?
    private var torchTimer: Timer?
    private var savedBrightness: CGFloat?
    private var sonarToken = 0
    private let localTrigger = LocalTriggerServer(port: 8765)
    private var serverStarted = false
    private var interruptionObserver: NSObjectProtocol?
    private var mediaResetObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?

    // MARK: Bluetooth
    private var central: CBCentralManager?
    private var wantScan = false
    private var devices: [UUID: SeenDevice] = [:]
    private var pruneTimer: Timer?

    private struct SeenDevice {
        var name: String?
        var rssi: Double
        var lastSeen: Date
        var apple: Bool
        var isAirPods: Bool
    }

    override init() {
        super.init()
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshRoute()
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        }
        mediaResetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleMediaReset()
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.autoArmIfNeeded()
        }
        registerRemoteCommands()
        refreshRoute()
    }

    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let mediaResetObserver { NotificationCenter.default.removeObserver(mediaResetObserver) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        localTrigger.stop()
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
    }

    // MARK: Lifecycle / background robustness
    func onAppear() {
        if !serverStarted {
            serverStarted = true
            localTrigger.onStateChange = { [weak self] running, error in
                if running {
                    self?.loopbackStatus = "Loopback trigger: http://127.0.0.1:8765"
                } else if let error {
                    self?.loopbackStatus = "Loopback trigger error: \(error)"
                }
            }
            localTrigger.onRequest = { [weak self] path in
                self?.handleLocalHTTP(path: path) ?? "OK\n"
            }
            localTrigger.start()
        }
        if restoreArmedOnLaunch,
           UserDefaults.standard.bool(forKey: "airping.armed"),
           !isArmed {
            arm()
            lastEvent = "Armed — restored after relaunch"
        }
    }

    func setAutoArmOnBackground(_ on: Bool) {
        autoArmOnBackground = on
        UserDefaults.standard.set(on, forKey: "airping.autoArmOnBackground")
    }

    func setRestoreArmedOnLaunch(_ on: Bool) {
        restoreArmedOnLaunch = on
        UserDefaults.standard.set(on, forKey: "airping.restoreArmedOnLaunch")
    }

    private func autoArmIfNeeded() {
        guard autoArmOnBackground, !isArmed, !isRinging else { return }
        arm()
        if isArmed { lastEvent = "Armed automatically when app left foreground" }
    }

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            lastEvent = isArmed ? "Audio interrupted — will re-arm" : lastEvent
        case .ended:
            guard isArmed, !isRinging else { return }
            reArmAudio()
        @unknown default:
            break
        }
    }

    private func handleMediaReset() {
        guard isArmed, !isRinging else { return }
        reArmAudio()
    }

    private func reArmAudio() {
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            lastEvent = "Re-arm audio error: \(error.localizedDescription)"
            return
        }
        silentPlayer?.stop()
        silentPlayer = nil
        startSilentLoop()
        setRemoteCommands(enabled: true)
        updateNowPlaying(playing: true)
        lastEvent = "Armed — audio resumed"
        refreshRoute()
    }

    private func handleLocalHTTP(path: String) -> String {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let clean = (trimmed.components(separatedBy: "?").first ?? "").lowercased()
        if clean == "status" {
            return "armed=\(isArmed) ringing=\(isRinging) sonar=\(sonarEnabled) route=\(routeDescription)\n"
        }
        let command = trimmed.isEmpty ? "status" : trimmed
        guard let url = URL(string: "airping://\(command)") else { return "bad request\n" }
        handle(url: url)
        return "ok armed=\(isArmed) ringing=\(isRinging) sonar=\(sonarEnabled)\n"
    }

    // MARK: URL commands (Shortcuts / LiveContainer Launch App)
    /// Handles links of the form `airping://lost`, `airping://found`, `airping://ring`,
    /// `airping://stop`, `airping://arm`, `airping://disarm`, `airping://sonar?on=1`.
    /// A Shortcut's "Launch App" action (LiveContainer) passes these through `open-url`.
    func handle(url: URL) {
        guard url.scheme?.lowercased() == "airping" else { return }
        let host = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        let query = url.airPingQuery
        switch host {
        case "lost", "lostmode", "search":
            if !isArmed { arm() }
            setSonar(true)
            lastEvent = "Lost mode — sonar armed"
            if query["ring"] == "1" {
                startAlarm(trigger: "Lost shortcut")
            }
        case "found", "foundit", "disarm":
            setSonar(false)
            stopAlarm()
            setArmed(false)
            lastEvent = "Found — disarmed"
        case "ring", "alarm":
            if !isArmed { arm() }
            startAlarm(trigger: "Shortcut")
        case "stop", "quiet":
            stopAlarm()
            if sonarEnabled { scheduleSonar() }
            lastEvent = isArmed ? "Alarm stopped — still armed" : "Alarm stopped"
        case "arm":
            arm()
        case "sonar":
            let on = query["on"].map { $0 == "1" || $0.lowercased() == "true" } ?? !sonarEnabled
            setSonar(on)
        default:
            lastEvent = "Unknown AirPing link: \(host)"
        }
    }

    // MARK: Remote commands from the AirPods stem
    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handleRemote("play") }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handleRemote("pause") }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handleRemote("toggle") }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handleRemote("next") }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.handleRemote("previous") }
            return .success
        }
        setRemoteCommands(enabled: false)
    }

    private func setRemoteCommands(enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.togglePlayPauseCommand.isEnabled = enabled
        center.nextTrackCommand.isEnabled = enabled
        center.previousTrackCommand.isEnabled = enabled
    }

    private func handleRemote(_ label: String) {
        guard isArmed || isRinging else { return }
        if isRinging {
            lastEvent = "AirPods \(label) — silenced"
            stopAlarm()
        } else {
            lastEvent = "AirPods \(label) — ringing"
            startAlarm(trigger: "AirPods \(label)")
        }
    }

    // MARK: Arm / disarm
    func setArmed(_ on: Bool) {
        if on { arm() } else { disarm() }
    }

    private func arm() {
        guard !isArmed else { return }
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            startSilentLoop()
            setRemoteCommands(enabled: true)
            updateNowPlaying(playing: true)
            isArmed = true
            UserDefaults.standard.set(true, forKey: "airping.armed")
            lastEvent = "Armed — listening for AirPods button presses"
            refreshRoute()
        } catch {
            lastEvent = "Could not arm audio: \(error.localizedDescription)"
        }
    }

    private func disarm() {
        if sonarEnabled { setSonar(false) }
        if isRinging { stopAlarm() }
        silentPlayer?.stop()
        silentPlayer = nil
        setRemoteCommands(enabled: false)
        isArmed = false
        UserDefaults.standard.set(false, forKey: "airping.armed")
        tickPlayer?.stop()
        try? session.overrideOutputAudioPort(.none)
        try? session.setActive(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        lastEvent = "Disarmed"
        refreshRoute()
    }

    private func startSilentLoop() {
        if silentPlayer?.isPlaying == true { return }
        guard let player = try? AVAudioPlayer(data: SoundFactory.silentWAV(seconds: 1.0)) else { return }
        player.numberOfLoops = -1
        player.volume = 0.02
        player.prepareToPlay()
        player.play()
        silentPlayer = player
    }

    private func updateNowPlaying(playing: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "AirPing",
            MPMediaItemPropertyArtist: isRinging ? "Ringing — press AirPods to stop" : "Tap your AirPods to ring your iPhone",
            MPMediaItemPropertyPlaybackDuration: 1.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: 0.0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        if isRinging {
            info[MPMediaItemPropertyArtist] = "Ringing — press AirPods to stop"
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    // MARK: Ring
    func ringNow() {
        if isRinging { stopAlarm() } else { startAlarm(trigger: "Test button") }
    }

    private func startAlarm(trigger: String) {
        guard !isRinging else { return }
        isRinging = true
        lastEvent = "Ringing (\(trigger))"
        sonarToken += 1
        silentPlayer?.stop()
        do {
            // overrideOutputAudioPort(.speaker) is only honoured by the
            // playAndRecord category; .playback leaves the AirPods as the
            // output and fails with OSStatus -50. defaultToSpeaker + no
            // Bluetooth options keeps the siren on the iPhone speaker.
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true)
            try session.overrideOutputAudioPort(.speaker)
        } catch {
            lastEvent = "Audio route error: \(error.localizedDescription)"
        }
        if let player = try? AVAudioPlayer(data: SoundFactory.alarmWAV()) {
            player.numberOfLoops = -1
            player.volume = 1.0
            player.prepareToPlay()
            player.play()
            alarmPlayer = player
        }
        raiseSystemVolume()
        savedBrightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1.0
        startTorchFlashing()
        startVibration()
        updateNowPlaying(playing: true)
    }

    private func stopAlarm() {
        guard isRinging else { return }
        isRinging = false
        alarmPlayer?.stop()
        alarmPlayer = nil
        vibrateTimer?.invalidate(); vibrateTimer = nil
        torchTimer?.invalidate(); torchTimer = nil
        setTorch(false)
        if let savedBrightness {
            UIScreen.main.brightness = savedBrightness
            self.savedBrightness = nil
        }
        try? session.overrideOutputAudioPort(.none)
        if isArmed {
            do {
                try session.setCategory(.playback, mode: .default, options: [])
                try session.setActive(true)
                startSilentLoop()
                updateNowPlaying(playing: true)
            } catch {
                lastEvent = "Re-arm audio error: \(error.localizedDescription)"
            }
        } else {
            try? session.setActive(false)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
        lastEvent = isArmed ? "Armed — alarm stopped" : "Alarm stopped"
        refreshRoute()
        if sonarEnabled { scheduleSonar() }
    }

    private func raiseSystemVolume() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
                ?? scenes.flatMap({ $0.windows }).first else { return }
        let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 120, height: 44))
        window.addSubview(volumeView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first {
                slider.value = 1.0
                slider.sendActions(for: .touchUpInside)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                volumeView.removeFromSuperview()
            }
        }
    }

    private func startVibration() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let timer = Timer(timeInterval: 1.1, repeats: true) { _ in
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
        RunLoop.main.add(timer, forMode: .common)
        vibrateTimer = timer
    }

    private func startTorchFlashing() {
        torchTimer?.invalidate()
        var on = true
        setTorch(on)
        let timer = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            on.toggle()
            self?.setTorch(on)
        }
        RunLoop.main.add(timer, forMode: .common)
        torchTimer = timer
    }

    private func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if on {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {
            // Torch is a bonus; ignore failures (simulator, camera in use, etc.).
        }
    }

    // MARK: Audio route
    private func refreshRoute() {
        let outputs = session.currentRoute.outputs
        routeDescription = outputs.isEmpty
            ? "No audio route"
            : outputs.map { "\($0.portName) [\($0.portType.rawValue)]" }.joined(separator: ", ")
        let bluetoothTypes: [AVAudioSession.Port] = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        if let bt = outputs.first(where: { bluetoothTypes.contains($0.portType) }) {
            airPodsConnected = true
            airPodsName = bt.portName
        } else {
            airPodsConnected = false
            airPodsName = nil
        }
    }

    // MARK: Sonar
    func setSonar(_ on: Bool) {
        if on == sonarEnabled { return }
        if on {
            sonarEnabled = true
            if !isArmed { arm() }
            if tickPlayer == nil, let player = try? AVAudioPlayer(data: SoundFactory.tickWAV()) {
                player.enableRate = true
                player.prepareToPlay()
                tickPlayer = player
            }
            if central == nil {
                central = CBCentralManager(delegate: self, queue: .main,
                                           options: [CBCentralManagerOptionShowPowerAlertKey: true])
            }
            wantScan = true
            startScanIfPossible()
        } else {
            sonarEnabled = false
            wantScan = false
            central?.stopScan()
            devices.removeAll()
            pruneTimer?.invalidate(); pruneTimer = nil
            rssi = nil; distanceMeters = nil; detectedName = nil; proximity = 0
            scanState = "Sonar off"
            sonarToken += 1
            tickPlayer?.stop()
        }
    }

    private func startScanIfPossible() {
        guard wantScan, let central else { return }
        guard central.state == .poweredOn else {
            switch central.state {
            case .unauthorized: scanState = "Bluetooth permission denied — enable in Settings"
            case .poweredOff: scanState = "Bluetooth is off"
            default: scanState = "Waiting for Bluetooth…"
            }
            return
        }
        if !central.isScanning {
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            scanState = "Scanning for AirPods…"
            pruneTimer?.invalidate()
            let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.pruneDevices()
            }
            RunLoop.main.add(timer, forMode: .common)
            pruneTimer = timer
        }
        scheduleSonar()
    }

    private func scheduleSonar() {
        sonarToken += 1
        let token = sonarToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.sonarTick(token)
        }
    }

    private func sonarTick(_ token: Int) {
        guard token == sonarToken, sonarEnabled, !isRinging else { return }
        if rssi != nil, let player = tickPlayer {
            let p = Float(proximity)
            player.rate = 0.75 + 0.75 * p
            player.volume = 0.2 + 0.8 * p
            player.currentTime = 0
            player.play()
        }
        let interval: Double = rssi == nil ? 0.6 : max(0.13, 1.15 - 1.0 * proximity)
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self] in
            self?.sonarTick(token)
        }
    }

    private func pruneDevices() {
        let now = Date()
        devices = devices.filter { now.timeIntervalSince($0.value.lastSeen) < 5 }
        updateBest()
    }

    private func updateBest() {
        let fresh = devices.values.sorted { $0.rssi > $1.rssi }
        let airpods = fresh.filter { $0.isAirPods }
        let apple = fresh.filter { $0.apple }
        if let best = airpods.first ?? apple.first {
            rssi = Int(best.rssi.rounded())
            detectedName = best.name ?? (best.isAirPods ? "AirPods" : "Unnamed Apple device")
            proximity = max(0.0, min(1.0, (best.rssi + 90.0) / 55.0))
            distanceMeters = pow(10.0, (-50.0 - best.rssi) / (10.0 * 2.2))
            scanState = best.isAirPods
                ? "Tracking \(best.name ?? "AirPods")"
                : "Nearest Apple signal: \(best.name ?? "unnamed")"
        } else {
            rssi = nil
            detectedName = nil
            proximity = 0
            distanceMeters = nil
            scanState = "Scanning for AirPods…"
        }
    }
}

extension FinderEngine: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if wantScan { startScanIfPossible() }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let r = RSSI.doubleValue
        guard r < 0 else { return }
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let apple = (manufacturer?.count ?? 0) >= 2
            && manufacturer?[0] == 0x4C
            && manufacturer?[1] == 0x00
        let isAirPods = (name ?? "").lowercased().contains("airpods")
        guard apple || isAirPods else { return }

        var device = devices[peripheral.identifier]
            ?? SeenDevice(name: name, rssi: r, lastSeen: Date(), apple: apple, isAirPods: isAirPods)
        device.name = name ?? device.name
        device.rssi = device.rssi * 0.55 + r * 0.45
        device.lastSeen = Date()
        device.apple = device.apple || apple
        device.isAirPods = device.isAirPods || isAirPods
        devices[peripheral.identifier] = device
        updateBest()
    }
}

private extension URL {
    var airPingQuery: [String: String] {
        guard let items = URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems else {
            return [:]
        }
        var result: [String: String] = [:]
        for item in items {
            result[item.name] = item.value ?? ""
        }
        return result
    }
}
