import Foundation
import AVFoundation
import Combine
import CoreAudio
import os.log

struct AudioInputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    let manufacturer: String?
    let inputChannelCount: Int
}

@MainActor
final class AudioInputService: ObservableObject {
    @Published private(set) var devices: [AudioInputDevice] = []
    @Published var selectedDeviceID: AudioDeviceID?

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "audio.input")
    private var listenerInstalled = false

    init() {
        installDeviceListListener()
        refresh()
    }

    func refresh() {
        let scanned = Self.enumerateInputDevices()
        self.devices = scanned
        if selectedDeviceID == nil || !scanned.contains(where: { $0.id == selectedDeviceID }) {
            selectedDeviceID = Self.systemDefaultInputDevice()
        }
    }

    func applySelection(to engine: AVAudioEngine) throws {
        guard let id = selectedDeviceID else { return }
        try Self.setInputDevice(id, on: engine)
    }

    private func installDeviceListListener() {
        guard !listenerInstalled else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        if status == noErr {
            listenerInstalled = true
        } else {
            Self.logger.error("Failed to install device-list listener: \(status)")
        }
    }

    static func enumerateInputDevices() -> [AudioInputDevice] {
        var size: UInt32 = 0
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        )
        guard status == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids
        )
        guard status == noErr else { return [] }

        return ids.compactMap { id -> AudioInputDevice? in
            guard let channelCount = inputChannelCount(for: id), channelCount > 0,
                  let name = stringProperty(id, selector: kAudioObjectPropertyName) else {
                return nil
            }
            let manufacturer = stringProperty(id, selector: kAudioObjectPropertyManufacturer)
            return AudioInputDevice(
                id: id, name: name, manufacturer: manufacturer, inputChannelCount: channelCount
            )
        }
    }

    static func systemDefaultInputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
        )
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    private static func inputChannelCount(for deviceID: AudioDeviceID) -> Int? {
        var size: UInt32 = 0
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        guard status == noErr, size > 0 else { return nil }
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { buffer.deallocate() }
        status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, buffer)
        guard status == noErr else { return nil }
        let abl = UnsafeMutableAudioBufferListPointer(
            buffer.assumingMemoryBound(to: AudioBufferList.self)
        )
        return abl.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<CFString?>.size)
        var cf: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cf)
        guard status == noErr, let value = cf?.takeRetainedValue() else { return nil }
        return value as String
    }

    private static func setInputDevice(_ deviceID: AudioDeviceID, on engine: AVAudioEngine) throws {
        guard let unit = engine.inputNode.audioUnit else {
            throw AudioInputError.inputUnitUnavailable
        }
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &id,
            size
        )
        guard status == noErr else {
            throw AudioInputError.setDeviceFailed(status)
        }
    }
}

enum AudioInputError: Error {
    case inputUnitUnavailable
    case setDeviceFailed(OSStatus)
}
