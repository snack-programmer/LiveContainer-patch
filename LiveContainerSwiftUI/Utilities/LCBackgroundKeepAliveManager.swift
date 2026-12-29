import AVFoundation
import Foundation
import SwiftUI
import UIKit

// MARK: - Persistent Background Keep-Alive Manager (Silent Audio .mixWithOthers)

@MainActor
final class LCBackgroundKeepAliveManager: NSObject, ObservableObject {
    static let shared = LCBackgroundKeepAliveManager()
    static let defaultsKey = "LCBackgroundKeepAliveEnabled"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isActive: Bool = false

    private var player: AVAudioPlayer?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var didRegisterObservers = false

    private override init() {
        self.isEnabled = LCUtils.appGroupUserDefault.bool(forKey: Self.defaultsKey)
        super.init()
        registerLifecycleObserversIfNeeded()
    }

    private func registerLifecycleObserversIfNeeded() {
        guard !didRegisterObservers else { return }
        didRegisterObservers = true
        let nc = NotificationCenter.default
        nc.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleDidEnterBackground()
            }
        }
        nc.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.endSafetyBackgroundTask()
                self?.ensureActiveIfEnabled()
            }
        }
        nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let rawType = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            let type = rawType.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            Task { @MainActor in
                guard let self, self.isEnabled else { return }
                if type == .began {
                    self.isActive = false
                } else if type == .ended {
                    self.startPlayback()
                }
            }
        }
        nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEnabled else { return }
                self.player = nil
                self.isActive = false
                self.startPlayback()
            }
        }
    }

    func syncWithPreference() {
        let saved = LCUtils.appGroupUserDefault.bool(forKey: Self.defaultsKey)
        if saved != isEnabled {
            isEnabled = saved
        }
        if saved {
            startPlayback()
        } else {
            stopPlayback(deactivateSessionIfAllowed: false)
        }
    }

    func setEnabled(_ enabled: Bool) {
        LCUtils.appGroupUserDefault.set(enabled, forKey: Self.defaultsKey)
        isEnabled = enabled
        if enabled {
            startPlayback()
        } else {
            stopPlayback(deactivateSessionIfAllowed: true)
        }
    }

    func ensureActiveIfEnabled() {
        guard isEnabled else { return }
        if player?.isPlaying != true {
            startPlayback()
        } else if !isActive {
            isActive = true
        }
    }

    private func handleDidEnterBackground() {
        guard isEnabled else { return }
        beginSafetyBackgroundTask()
        ensureActiveIfEnabled()
    }

    private func beginSafetyBackgroundTask() {
        guard bgTaskID == .invalid else { return }
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "LiveContainerKeepAliveTransition") { [weak self] in
            Task { @MainActor in
                self?.endSafetyBackgroundTask()
            }
        }
    }

    private func endSafetyBackgroundTask() {
        guard bgTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTaskID)
        bgTaskID = .invalid
    }

    private static func makeSilentWavData() -> Data {
        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let dataSize: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let chunkSize: UInt32 = 36 + dataSize
        let byteRate: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)

        var wav = Data()
        wav.reserveCapacity(44 + Int(dataSize))

        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var little = v.littleEndian
            withUnsafeBytes(of: &little) { wav.append(contentsOf: $0) }
        }

        wav.append(contentsOf: "RIFF".utf8)
        appendLE(chunkSize)
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(channels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        wav.append(contentsOf: "data".utf8)
        appendLE(dataSize)
        wav.append(contentsOf: Data(count: Int(dataSize)))
        return wav
    }

    private func startPlayback() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if player == nil {
                let p = try AVAudioPlayer(data: Self.makeSilentWavData(), fileTypeHint: AVFileType.wav.rawValue)
                p.numberOfLoops = -1
                p.volume = 0.0
                p.prepareToPlay()
                player = p
            }
            if player?.isPlaying != true {
                player?.play()
            }
            isActive = (player?.isPlaying == true)
        } catch {
            isActive = false
        }
    }

    private func stopPlayback(deactivateSessionIfAllowed: Bool) {
        player?.stop()
        player = nil
        isActive = false
        endSafetyBackgroundTask()
        if deactivateSessionIfAllowed {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }
}
