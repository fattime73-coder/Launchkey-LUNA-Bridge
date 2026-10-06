#!/usr/bin/env swift

import AppKit
import ApplicationServices
import CoreMIDI
import Darwin
import Foundation

private let appName = "Launchkey LUNA Bridge"
private let virtualEndpointName = "Launchkey LUNA Bridge"
private let virtualSourceUniqueID: MIDIUniqueID = 0x4C554E41
private let virtualDestinationUniqueID: MIDIUniqueID = 0x4C554E42

private struct Options {
    var sourceMatch: String?
    var destinationMatch: String?
    var keyboardOnly = false
    var learn = false
    var list = false
    var verbose = false
    var activateLUNA = true
    var help = false
    var pidFile: String?
}

private struct MIDIEndpoint {
    let ref: MIDIEndpointRef
    let name: String
}

private enum KeyCode {
    static let space: CGKeyCode = 49
    static let `return`: CGKeyCode = 36
    static let k: CGKeyCode = 40
    static let u: CGKeyCode = 32
    static let z: CGKeyCode = 6
    static let l: CGKeyCode = 37
}

private enum MCU {
    static let trackSelectBase: UInt8 = 0x18
    static let channelLeft: UInt8 = 0x30
    static let channelRight: UInt8 = 0x31
    static let cycle: UInt8 = 0x56
    static let click: UInt8 = 0x59
    static let stop: UInt8 = 0x5D
    static let play: UInt8 = 0x5E
    static let record: UInt8 = 0x5F
    static let undo: UInt8 = 0x4C
}

private enum LaunchkeyCC {
    static let shift: UInt8 = 63
    static let trackLeft: UInt8 = 103
    static let trackRight: UInt8 = 102

    static let captureMIDI: UInt8 = 74
    static let quantize: UInt8 = 75
    static let metronome: UInt8 = 76
    static let undo: UInt8 = 77

    static let play: UInt8 = 115
    static let stop: UInt8 = 116
    static let record: UInt8 = 117
    static let loop: UInt8 = 118

    static let firstFader: UInt8 = 5
    static let lastFader: UInt8 = 13
    static let firstEncoder: UInt8 = 21
    static let lastEncoder: UInt8 = 28
    static let firstFaderButton: UInt8 = 37
    static let lastFaderButton: UInt8 = 45
}

private enum LaunchkeyColor {
    static let off: UInt8 = 0
    static let red: UInt8 = 5
    static let amber: UInt8 = 9
    static let green: UInt8 = 21
    static let blue: UInt8 = 45
}

private final class LaunchkeyLunaBridge {
    private let options: Options
    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var outputPort = MIDIPortRef()
    private var launchkeySource: MIDIEndpoint?
    private var launchkeyDestination: MIDIEndpoint?
    private var waitingForLaunchkey = false
    private var virtualSource = MIDIEndpointRef()
    private var virtualDestination = MIDIEndpointRef()
    private var shiftHeld = false
    private var lastEncoderValues: [UInt8: UInt8] = [:]
    private var lastTriggeredAt: [String: TimeInterval] = [:]
    private var internalPlaybackState = false
    private var lastStopAt: TimeInterval = 0
    private var captureWarned = false
    private var pidFilePath: String?

    init(options: Options) {
        self.options = options
    }

    func start() throws {
        try acquirePidFileIfNeeded()

        let createStatus = MIDIClientCreateWithBlock(appName as CFString, &client) { [weak self] notificationPointer in
            let messageID = notificationPointer.pointee.messageID.rawValue
            print("MIDI setup changed: notification \(messageID). Refreshing Launchkey connection.")
            DispatchQueue.main.async {
                self?.refreshLaunchkeyConnection(reason: "MIDI setup changed")
            }
        }
        try check(createStatus, "Could not create MIDI client")

        if options.list {
            printEndpointList()
            Foundation.exit(0)
        }

        try check(MIDIInputPortCreateWithBlock(client, "\(appName) Input" as CFString, &inputPort) { [weak self] packetList, _ in
            self?.handlePacketList(packetList, fromLUNAFeedback: false)
        }, "Could not create MIDI input port")

        try check(MIDIOutputPortCreate(client, "\(appName) Output" as CFString, &outputPort), "Could not create MIDI output port")

        if !options.keyboardOnly {
            try check(MIDISourceCreate(client, virtualEndpointName as CFString, &virtualSource), "Could not create virtual MCU source")
            setStableUniqueID(virtualSource, uniqueID: virtualSourceUniqueID, label: "virtual MCU source")
            try check(MIDIDestinationCreateWithBlock(client, virtualEndpointName as CFString, &virtualDestination) { [weak self] packetList, _ in
                self?.handlePacketList(packetList, fromLUNAFeedback: true)
            }, "Could not create virtual MCU destination")
            setStableUniqueID(virtualDestination, uniqueID: virtualDestinationUniqueID, label: "virtual MCU destination")
        }

        if options.keyboardOnly {
            print("Mode: keyboard-only. LUNA controller setup is not required, but playback state can drift if you also use the mouse/keyboard.")
        } else {
            print("Mode: virtual MCU + keyboard helpers.")
            print("In LUNA, set Settings > Controllers Input and Output to \"\(virtualEndpointName)\", then enable On.")
        }
        if !AXIsProcessTrusted() {
            print("Accessibility permission is not granted. Quantize/Redo keyboard helpers will need it.")
        }

        refreshLaunchkeyConnection(reason: "startup")
        Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.refreshLaunchkeyConnection(reason: "retry")
        }
        print("Bridge is running. Press Control-C to stop.")
        if options.learn {
            print("Learn mode: press Launchkey buttons to see the MIDI messages; no LUNA actions will be sent.")
        }
    }

    func stopAndExit() -> Never {
        exitDAWMode()
        if virtualSource != 0 {
            MIDIEndpointDispose(virtualSource)
        }
        if virtualDestination != 0 {
            MIDIEndpointDispose(virtualDestination)
        }
        removePidFile()
        print("\nBridge stopped.")
        Foundation.exit(0)
    }

    private func acquirePidFileIfNeeded() throws {
        guard let pidFile = options.pidFile else {
            return
        }

        let expandedPath = NSString(string: pidFile).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedPath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if let contents = try? String(contentsOf: url, encoding: .utf8),
           let pid = Int32(contents.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 0 {
            errno = 0
            if kill(pid, 0) == 0 || errno == EPERM {
                throw BridgeError.message("Bridge already appears to be running with PID \(pid).")
            }
        }

        try "\(getpid())\n".write(to: url, atomically: true, encoding: .utf8)
        pidFilePath = url.path
    }

    private func removePidFile() {
        guard let pidFilePath else {
            return
        }
        try? FileManager.default.removeItem(atPath: pidFilePath)
    }

    private func setStableUniqueID(_ endpoint: MIDIEndpointRef, uniqueID: MIDIUniqueID, label: String) {
        let status = MIDIObjectSetIntegerProperty(endpoint, kMIDIPropertyUniqueID, uniqueID)
        if status != noErr {
            print("Could not set stable MIDI unique ID for \(label) (CoreMIDI status \(status)). LUNA may still remember by name.")
        }
    }

    private func refreshLaunchkeyConnection(reason: String) {
        let source = findSource(matching: options.sourceMatch)
        let destination = findDestination(matching: options.destinationMatch)

        if let source {
            if launchkeySource?.ref != source.ref {
                if let oldSource = launchkeySource {
                    MIDIPortDisconnectSource(inputPort, oldSource.ref)
                }

                let status = MIDIPortConnectSource(inputPort, source.ref, nil)
                if status == noErr {
                    launchkeySource = source
                    waitingForLaunchkey = false
                    print("Launchkey source connected: \(source.name)")
                } else {
                    print("Could not connect to \(source.name) (CoreMIDI status \(status))")
                }
            }
        } else {
            if let oldSource = launchkeySource {
                MIDIPortDisconnectSource(inputPort, oldSource.ref)
                launchkeySource = nil
            }
            if !waitingForLaunchkey {
                print("Launchkey source was not found. The virtual LUNA controller is still available, and the bridge will keep waiting.")
                waitingForLaunchkey = true
            }
        }

        if launchkeyDestination?.ref != destination?.ref {
            launchkeyDestination = destination
            if let destination {
                print("Launchkey destination connected: \(destination.name)")
                enterDAWMode()
                initializeLaunchkeyLEDs()
            } else {
                print("Launchkey destination was not found. Input can reconnect later, but DAW LEDs cannot be initialized yet.")
            }
        }
    }

    private func handlePacketList(_ packetListPointer: UnsafePointer<MIDIPacketList>, fromLUNAFeedback: Bool) {
        var packet = packetListPointer.pointee.packet
        for _ in 0..<packetListPointer.pointee.numPackets {
            let bytes = withUnsafeBytes(of: packet.data) { rawBuffer -> [UInt8] in
                Array(rawBuffer.prefix(Int(packet.length)))
            }
            parseMIDIBytes(bytes, fromLUNAFeedback: fromLUNAFeedback)
            packet = MIDIPacketNext(&packet).pointee
        }
    }

    private func parseMIDIBytes(_ bytes: [UInt8], fromLUNAFeedback: Bool) {
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0xFA {
                handleRealtimeStart()
                index += 1
                continue
            }
            if byte == 0xFB {
                handleRealtimeStart()
                index += 1
                continue
            }
            if byte == 0xFC {
                handleRealtimeStop()
                index += 1
                continue
            }
            guard byte >= 0x80 else {
                index += 1
                continue
            }

            let status = byte
            let type = status & 0xF0
            let channel = (status & 0x0F) + 1
            let length = (type == 0xC0 || type == 0xD0) ? 2 : 3
            guard index + length <= bytes.count else {
                break
            }
            let data1 = bytes[index + 1]
            let data2 = length > 2 ? bytes[index + 2] : 0

            if fromLUNAFeedback {
                handleLUNAFeedback(status: status, channel: channel, data1: data1, data2: data2)
            } else if options.learn {
                printMIDI(status: status, channel: channel, data1: data1, data2: data2)
            } else if type == 0xB0 {
                handleControlChange(channel: channel, cc: data1, value: data2)
            } else if options.verbose {
                printMIDI(status: status, channel: channel, data1: data1, data2: data2)
            }

            index += length
        }
    }

    private func handleControlChange(channel: UInt8, cc: UInt8, value: UInt8) {
        if cc == LaunchkeyCC.shift {
            shiftHeld = value > 0
            return
        }

        if cc >= LaunchkeyCC.firstFader && cc <= LaunchkeyCC.lastFader {
            handleFader(cc: cc, value: value)
            return
        }

        if cc >= LaunchkeyCC.firstEncoder && cc <= LaunchkeyCC.lastEncoder {
            handleEncoder(cc: cc, value: value)
            return
        }

        guard value > 0 else {
            return
        }

        guard shouldTrigger("cc-\(cc)") else {
            return
        }

        switch cc {
        case LaunchkeyCC.play:
            play()
        case LaunchkeyCC.stop:
            stop()
        case LaunchkeyCC.record:
            record()
        case LaunchkeyCC.loop:
            loop()
        case LaunchkeyCC.metronome:
            metronome()
        case LaunchkeyCC.quantize:
            if shiftHeld {
                openQuantizeBrowser()
            } else {
                quantize()
            }
        case LaunchkeyCC.undo:
            if shiftHeld {
                redo()
            } else {
                undo()
            }
        case LaunchkeyCC.captureMIDI:
            captureMIDI()
        case LaunchkeyCC.trackLeft:
            previousTrack()
        case LaunchkeyCC.trackRight:
            nextTrack()
        case LaunchkeyCC.firstFaderButton...LaunchkeyCC.lastFaderButton:
            selectTrackFromFaderButton(cc: cc)
        default:
            if options.verbose {
                print("Unmapped CC \(cc), value \(value), channel \(channel)")
            }
        }
    }

    private func handleRealtimeStart() {
        guard !options.learn else {
            print("Realtime Start")
            return
        }
        play()
    }

    private func handleRealtimeStop() {
        guard !options.learn else {
            print("Realtime Stop")
            return
        }
        stop()
    }

    private func play() {
        if options.keyboardOnly {
            if !internalPlaybackState {
                postKey(KeyCode.space)
            }
            internalPlaybackState = true
            return
        }
        sendMCUNote(MCU.play)
        setLaunchkeyLED(LaunchkeyCC.play, color: LaunchkeyColor.green)
    }

    private func stop() {
        let now = Date().timeIntervalSince1970
        let doubleStop = now - lastStopAt < 0.8
        lastStopAt = now

        if options.keyboardOnly {
            if internalPlaybackState {
                postKey(KeyCode.space)
            } else if doubleStop {
                postKey(KeyCode.return)
            }
            internalPlaybackState = false
            return
        }

        sendMCUNote(MCU.stop)
        if doubleStop {
            postKey(KeyCode.return)
        }
        setLaunchkeyLED(LaunchkeyCC.stop, color: LaunchkeyColor.amber)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.setLaunchkeyLED(LaunchkeyCC.stop, color: LaunchkeyColor.off)
        }
    }

    private func record() {
        if options.keyboardOnly {
            postKey(KeyCode.space, flags: .maskCommand)
            internalPlaybackState = true
            return
        }
        sendMCUNote(MCU.record)
        setLaunchkeyLED(LaunchkeyCC.record, color: LaunchkeyColor.red)
    }

    private func loop() {
        if options.keyboardOnly {
            postKey(KeyCode.l, flags: .maskControl)
            return
        }
        sendMCUNote(MCU.cycle)
        pulseLaunchkeyLED(LaunchkeyCC.loop, color: LaunchkeyColor.green)
    }

    private func metronome() {
        if options.keyboardOnly {
            postKey(KeyCode.k)
            return
        }
        sendMCUNote(MCU.click)
        pulseLaunchkeyLED(LaunchkeyCC.metronome, color: LaunchkeyColor.blue)
    }

    private func quantize() {
        postKey(KeyCode.u, flags: .maskCommand)
        pulseLaunchkeyLED(LaunchkeyCC.quantize, color: LaunchkeyColor.blue)
    }

    private func openQuantizeBrowser() {
        postKey(KeyCode.u, flags: [.maskCommand, .maskShift])
        pulseLaunchkeyLED(LaunchkeyCC.quantize, color: LaunchkeyColor.blue)
    }

    private func undo() {
        if options.keyboardOnly {
            postKey(KeyCode.z, flags: .maskCommand)
            return
        }
        sendMCUNote(MCU.undo)
        pulseLaunchkeyLED(LaunchkeyCC.undo, color: LaunchkeyColor.amber)
    }

    private func redo() {
        postKey(KeyCode.z, flags: [.maskCommand, .maskShift])
        pulseLaunchkeyLED(LaunchkeyCC.undo, color: LaunchkeyColor.amber)
    }

    private func captureMIDI() {
        if !captureWarned {
            print("Capture MIDI is not mapped: LUNA does not expose a default Capture MIDI command. Edit this script if you assign one in LUNA Keyboard Shortcuts.")
            captureWarned = true
        }
        pulseLaunchkeyLED(LaunchkeyCC.captureMIDI, color: LaunchkeyColor.amber)
    }

    private func previousTrack() {
        if options.keyboardOnly {
            return
        }
        sendMCUNote(MCU.channelLeft)
    }

    private func nextTrack() {
        if options.keyboardOnly {
            return
        }
        sendMCUNote(MCU.channelRight)
    }

    private func selectTrackFromFaderButton(cc: UInt8) {
        guard !options.keyboardOnly else {
            return
        }
        let index = cc - LaunchkeyCC.firstFaderButton
        guard index < 8 else {
            return
        }
        sendMCUNote(MCU.trackSelectBase + index)
    }

    private func handleFader(cc: UInt8, value: UInt8) {
        guard !options.keyboardOnly else {
            return
        }
        let faderIndex = cc - LaunchkeyCC.firstFader
        guard faderIndex <= 8 else {
            return
        }
        let channel = faderIndex
        let scaled = UInt16(value) * 129
        let lsb = UInt8(scaled & 0x7F)
        let msb = UInt8((scaled >> 7) & 0x7F)
        sendVirtualMIDI([0xE0 + channel, lsb, msb])
    }

    private func handleEncoder(cc: UInt8, value: UInt8) {
        guard !options.keyboardOnly else {
            return
        }
        let encoderIndex = cc - LaunchkeyCC.firstEncoder
        guard encoderIndex < 8 else {
            return
        }

        if value == 0x41 || value == 0x3F {
            sendVirtualMIDI([0xB0, 0x10 + encoderIndex, value])
            return
        }

        guard let previous = lastEncoderValues[cc] else {
            lastEncoderValues[cc] = value
            return
        }

        lastEncoderValues[cc] = value
        var delta = Int(value) - Int(previous)
        if delta > 64 {
            delta -= 128
        } else if delta < -64 {
            delta += 128
        }

        guard delta != 0 else {
            return
        }

        let directionValue: UInt8 = delta > 0 ? 0x41 : 0x3F
        let steps = min(abs(delta), 8)
        for _ in 0..<steps {
            sendVirtualMIDI([0xB0, 0x10 + encoderIndex, directionValue])
        }
    }

    private func sendMCUNote(_ note: UInt8) {
        sendVirtualMIDI([0x90, note, 0x7F])
        sendVirtualMIDI([0x90, note, 0x00])
    }

    private func handleLUNAFeedback(status: UInt8, channel: UInt8, data1: UInt8, data2: UInt8) {
        let type = status & 0xF0
        guard type == 0x90 || type == 0x80 else {
            return
        }

        let isOn = type == 0x90 && data2 > 0
        switch data1 {
        case MCU.play:
            setLaunchkeyLED(LaunchkeyCC.play, color: isOn ? LaunchkeyColor.green : LaunchkeyColor.off)
        case MCU.record:
            setLaunchkeyLED(LaunchkeyCC.record, color: isOn ? LaunchkeyColor.red : LaunchkeyColor.off)
        case MCU.cycle:
            setLaunchkeyLED(LaunchkeyCC.loop, color: isOn ? LaunchkeyColor.green : LaunchkeyColor.off)
        case MCU.click:
            setLaunchkeyLED(LaunchkeyCC.metronome, color: isOn ? LaunchkeyColor.blue : LaunchkeyColor.off)
        default:
            break
        }
    }

    private func postKey(_ key: CGKeyCode, flags: CGEventFlags = []) {
        guard AXIsProcessTrusted() else {
            print("Skipped keyboard shortcut: grant Accessibility permission to the app running this script.")
            return
        }

        if options.activateLUNA {
            activateLUNA()
        }
        guard isLUNAFrontmost() else {
            print("Skipped keyboard shortcut: LUNA is not frontmost. Open LUNA or click its window first.")
            return
        }

        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(20_000)
        up?.post(tap: .cghidEventTap)
    }

    private func activateLUNA() {
        guard !isLUNAFrontmost() else {
            return
        }
        let candidates = NSWorkspace.shared.runningApplications.filter { app in
            let name = app.localizedName?.lowercased() ?? ""
            let bundle = app.bundleIdentifier?.lowercased() ?? ""
            return name.contains("luna") || bundle.contains("luna")
        }
        candidates.first?.activate(options: [])
        usleep(80_000)
    }

    private func isLUNAFrontmost() -> Bool {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else {
            return false
        }
        let name = frontmost.localizedName?.lowercased() ?? ""
        let bundle = frontmost.bundleIdentifier?.lowercased() ?? ""
        return name.contains("luna") || bundle.contains("luna")
    }

    private func enterDAWMode() {
        sendToLaunchkey([0x9F, 0x0C, 0x7F])
    }

    private func exitDAWMode() {
        sendToLaunchkey([0x9F, 0x0C, 0x00])
    }

    private func initializeLaunchkeyLEDs() {
        setLaunchkeyLED(LaunchkeyCC.captureMIDI, color: LaunchkeyColor.amber)
        setLaunchkeyLED(LaunchkeyCC.quantize, color: LaunchkeyColor.blue)
        setLaunchkeyLED(LaunchkeyCC.metronome, color: LaunchkeyColor.blue)
        setLaunchkeyLED(LaunchkeyCC.undo, color: LaunchkeyColor.amber)
        setLaunchkeyLED(LaunchkeyCC.play, color: LaunchkeyColor.green)
        setLaunchkeyLED(LaunchkeyCC.stop, color: LaunchkeyColor.off)
        setLaunchkeyLED(LaunchkeyCC.loop, color: LaunchkeyColor.green)
        setLaunchkeyLED(LaunchkeyCC.record, color: LaunchkeyColor.red)
    }

    private func setLaunchkeyLED(_ cc: UInt8, color: UInt8) {
        sendToLaunchkey([0xB0, cc, color])
    }

    private func pulseLaunchkeyLED(_ cc: UInt8, color: UInt8) {
        setLaunchkeyLED(cc, color: color)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.setLaunchkeyLED(cc, color: LaunchkeyColor.off)
        }
    }

    private func sendVirtualMIDI(_ bytes: [UInt8]) {
        guard !options.keyboardOnly, virtualSource != 0 else {
            return
        }
        sendMIDI(bytes) { packetList in
            MIDIReceived(virtualSource, packetList)
        }
    }

    private func sendToLaunchkey(_ bytes: [UInt8]) {
        guard let destination = launchkeyDestination else {
            return
        }
        sendMIDI(bytes) { packetList in
            MIDISend(outputPort, destination.ref, packetList)
        }
    }

    private func sendMIDI(_ bytes: [UInt8], sender: (UnsafePointer<MIDIPacketList>) -> Void) {
        guard !bytes.isEmpty else {
            return
        }
        var packetList = MIDIPacketList()
        bytes.withUnsafeBufferPointer { buffer in
            withUnsafeMutablePointer(to: &packetList) { listPointer in
                let packet = MIDIPacketListInit(listPointer)
                _ = MIDIPacketListAdd(listPointer, MemoryLayout<MIDIPacketList>.size, packet, 0, buffer.count, buffer.baseAddress!)
                sender(UnsafePointer(listPointer))
            }
        }
    }

    private func shouldTrigger(_ key: String) -> Bool {
        let now = Date().timeIntervalSince1970
        if let last = lastTriggeredAt[key], now - last < 0.05 {
            return false
        }
        lastTriggeredAt[key] = now
        return true
    }

    private func printMIDI(status: UInt8, channel: UInt8, data1: UInt8, data2: UInt8) {
        let type = status & 0xF0
        switch type {
        case 0xB0:
            print("CC channel \(channel), cc \(data1), value \(data2)")
        case 0x90:
            print("Note channel \(channel), note \(data1), velocity \(data2)")
        default:
            print(String(format: "MIDI %02X %02X %02X", status, data1, data2))
        }
    }
}

private enum BridgeError: Error, LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .message(message):
            return message
        }
    }
}

private func check(_ status: OSStatus, _ message: String) throws {
    guard status == noErr else {
        throw BridgeError.message("\(message) (CoreMIDI status \(status))")
    }
}

private func endpointName(_ ref: MIDIEndpointRef) -> String {
    var unmanagedDisplayName: Unmanaged<CFString>?
    if MIDIObjectGetStringProperty(ref, kMIDIPropertyDisplayName, &unmanagedDisplayName) == noErr,
       let displayName = unmanagedDisplayName?.takeRetainedValue() {
        return displayName as String
    }

    var unmanagedName: Unmanaged<CFString>?
    if MIDIObjectGetStringProperty(ref, kMIDIPropertyName, &unmanagedName) == noErr,
       let name = unmanagedName?.takeRetainedValue() {
        return name as String
    }

    return "Unknown MIDI Endpoint"
}

private func allSources() -> [MIDIEndpoint] {
    (0..<MIDIGetNumberOfSources()).map { index in
        let ref = MIDIGetSource(index)
        return MIDIEndpoint(ref: ref, name: endpointName(ref))
    }
}

private func allDestinations() -> [MIDIEndpoint] {
    (0..<MIDIGetNumberOfDestinations()).map { index in
        let ref = MIDIGetDestination(index)
        return MIDIEndpoint(ref: ref, name: endpointName(ref))
    }
}

private func findSource(matching explicitMatch: String?) -> MIDIEndpoint? {
    findEndpoint(in: allSources(), explicitMatch: explicitMatch)
}

private func findDestination(matching explicitMatch: String?) -> MIDIEndpoint? {
    findEndpoint(in: allDestinations(), explicitMatch: explicitMatch)
}

private func findEndpoint(in endpoints: [MIDIEndpoint], explicitMatch: String?) -> MIDIEndpoint? {
    let hardwareEndpoints = endpoints.filter { $0.name != virtualEndpointName }
    if let explicitMatch {
        return hardwareEndpoints.first { $0.name.range(of: explicitMatch, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    let candidates = hardwareEndpoints
        .filter { $0.name.range(of: "Launchkey", options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        .sorted { scoreEndpoint($0.name) > scoreEndpoint($1.name) }
    return candidates.first
}

private func scoreEndpoint(_ name: String) -> Int {
    let lower = name.lowercased()
    var score = 0
    if lower.contains("launchkey") { score += 100 }
    if lower.contains("daw") { score += 50 }
    if lower.contains("mk4") { score += 20 }
    if lower.contains("midi") { score += 5 }
    if lower.contains("din") { score -= 30 }
    if lower.contains("bridge") { score -= 100 }
    return score
}

private func printEndpointList() {
    print("MIDI Sources:")
    for source in allSources() {
        print("  - \(source.name)")
    }
    print("")
    print("MIDI Destinations:")
    for destination in allDestinations() {
        print("  - \(destination.name)")
    }
}

private func parseOptions(_ arguments: [String]) throws -> Options {
    var options = Options()
    var iterator = arguments.dropFirst().makeIterator()

    while let argument = iterator.next() {
        switch argument {
        case "--source":
            guard let value = iterator.next() else {
                throw BridgeError.message("--source needs a value")
            }
            options.sourceMatch = value
        case "--destination":
            guard let value = iterator.next() else {
                throw BridgeError.message("--destination needs a value")
            }
            options.destinationMatch = value
        case "--keyboard-only":
            options.keyboardOnly = true
        case "--learn":
            options.learn = true
        case "--list":
            options.list = true
        case "--verbose":
            options.verbose = true
        case "--no-activate-luna":
            options.activateLUNA = false
        case "--pid-file":
            guard let value = iterator.next() else {
                throw BridgeError.message("--pid-file needs a value")
            }
            options.pidFile = value
        case "--help", "-h":
            options.help = true
        default:
            throw BridgeError.message("Unknown option: \(argument)")
        }
    }

    return options
}

private func printHelp() {
    print("""
    LaunchkeyLunaBridge.swift

    Usage:
      ./launchkey-luna-bridge [options]
      swift LaunchkeyLunaBridge.swift [options]

    Options:
      --list                         Show MIDI sources and destinations.
      --source "name"                Pick a Launchkey source by partial name.
      --destination "name"           Pick a Launchkey destination by partial name.
      --keyboard-only                Do not create a virtual MCU device; only send keyboard shortcuts.
      --learn                        Print incoming Launchkey messages without controlling LUNA.
      --verbose                      Print unmapped messages.
      --no-activate-luna             Do not bring LUNA forward before sending shortcut helpers.
      --pid-file "path"              Refuse duplicate bridge instances using a PID file.
      --help                         Show this help.
    """)
}

do {
    let options = try parseOptions(CommandLine.arguments)
    if options.help {
        printHelp()
        Foundation.exit(0)
    }

    let bridge = LaunchkeyLunaBridge(options: options)
    try bridge.start()

    signal(SIGINT, SIG_IGN)
    let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigint.setEventHandler {
        bridge.stopAndExit()
    }
    sigint.resume()

    signal(SIGTERM, SIG_IGN)
    let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigterm.setEventHandler {
        bridge.stopAndExit()
    }
    sigterm.resume()

    RunLoop.main.run()
} catch {
    print("Error: \(error.localizedDescription)")
    print("")
    printHelp()
    Foundation.exit(1)
}
