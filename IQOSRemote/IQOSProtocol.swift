//  IQOSProtocol.swift
//  Command bytes and response parsers for the IQOS ILUMA BLE "SCP" control channel.
//
//  Protocol facts come from the open-source reverse-engineering work in
//  https://github.com/okhsunrog/iqos and https://github.com/hauntedfail/iqos_cli (GPL-3.0).

import CoreBluetooth
import Foundation

enum IQOSUUID {
    static let deviceInfoService = CBUUID(string: "180A")
    static let coreService = CBUUID(string: "DAEBB240-B041-11E4-9E45-0002A5D5C51B")
    static let battery = CBUUID(string: "F8A54120-B041-11E4-9BE7-0002A5D5C51B")
    static let scpControl = CBUUID(string: "E16C6E20-B041-11E4-A4C3-0002A5D5C51B")
    static let modelNumber = CBUUID(string: "2A24")
    static let serialNumber = CBUUID(string: "2A25")
    static let softwareRevision = CBUUID(string: "2A28")
    static let manufacturerName = CBUUID(string: "2A29")
}

enum DeviceModel: String, CaseIterable {
    case ilumaOne = "ILUMA ONE"
    case iluma = "ILUMA"
    case ilumaPrime = "ILUMA PRIME"
    case ilumaIOne = "ILUMA i ONE"
    case ilumaI = "ILUMA i"
    case ilumaIPrime = "ILUMA i PRIME"
    case unknown = "Unknown"

    init(localName: String) {
        let n = localName.uppercased()
        if n.contains("ILUMA I PRIME") { self = .ilumaIPrime }
        else if n.contains("ILUMA I ONE") { self = .ilumaIOne }
        else if n.contains("ILUMA I") { self = .ilumaI }
        else if n.contains("ILUMA PRIME") { self = .ilumaPrime }
        else if n.contains("ILUMA ONE") { self = .ilumaOne }
        else if n.contains("ILUMA") { self = .iluma }
        else { self = .unknown }
    }

    var isIFamily: Bool { [.ilumaIOne, .ilumaI, .ilumaIPrime].contains(self) }
    var hasHolder: Bool { [.iluma, .ilumaPrime, .ilumaI, .ilumaIPrime].contains(self) }

    // Unknown models are allowed to try everything; the debug log shows what answers.
    var supportsBasics: Bool { true }
    var supportsFlex: Bool { self == .ilumaI || self == .ilumaIPrime || self == .unknown }
    var supportsSmartGesture: Bool { self != .ilumaOne }
    var supportsAutoStart: Bool { isIFamily || self == .unknown }
    var supportsChargeStartVibration: Bool { hasHolder || self == .unknown }
}

/// A command plus a predicate that recognises its reply among the notifications.
struct IQOSRequest {
    let name: String
    let bytes: [UInt8]
    let matches: ([UInt8]) -> Bool

    init(_ name: String, _ bytes: [UInt8], header: [Int: UInt8]) {
        self.name = name
        self.bytes = bytes
        self.matches = { frame in
            header.allSatisfy { idx, val in idx < frame.count && frame[idx] == val }
        }
    }
}

enum Cmd {
    // MARK: Reads
    static let brightness = IQOSRequest("brightness", [0x00, 0xC0, 0x02, 0x23, 0xC3], header: [1: 0xC0, 2: 0x86, 3: 0x23])
    static let vibration = IQOSRequest("vibration", [0x00, 0xC9, 0x00, 0x23, 0xE9], header: [1: 0x08, 2: 0x84, 3: 0x23])
    static let chargeStartVibration = IQOSRequest("chargeStartVibration", [0x00, 0xC9, 0x07, 0x04, 0x04, 0x00, 0x00, 0x00, 0x08], header: [2: 0x8B, 3: 0x04])
    static let flexPuff = IQOSRequest("flexPuff", [0x00, 0xD2, 0x05, 0x22, 0x03, 0x00, 0x00, 0x00, 0x17], header: [1: 0x90, 2: 0x85, 3: 0x22, 4: 0x03])
    static let flexBattery = IQOSRequest("flexBattery", [0x00, 0xC9, 0x00, 0x25, 0xFB], header: [1: 0x08, 2: 0x84, 3: 0x25])
    static let pauseMode = IQOSRequest("pauseMode", [0x00, 0xC9, 0x07, 0x24, 0x02, 0x00, 0x00, 0x00, 0x18], header: [2: 0x87, 3: 0x24, 4: 0x02])
    static let autoStart = IQOSRequest("autoStart", [0x00, 0xC9, 0x07, 0x24, 0x01, 0x00, 0x00, 0x00, 0x22], header: [2: 0x87, 3: 0x24, 4: 0x01])
    static let telemetry = IQOSRequest("telemetry", [0x00, 0xC9, 0x10, 0x02, 0x01, 0x01, 0x75, 0xD6], header: [2: 0x90, 3: 0x22])
    static let timestamp = IQOSRequest("timestamp", [0x00, 0xC0, 0x10, 0x02, 0x00, 0x04, 0x38, 0xEF], header: [2: 0x80, 3: 0x02])
    static let batteryVoltage = IQOSRequest("batteryVoltage", [0x00, 0xC0, 0x00, 0x21, 0xE7], header: [2: 0x88, 3: 0x21])
    static let stickFirmware = IQOSRequest("stickFirmware", [0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00], header: [1: 0xC0, 2: 0x88, 3: 0x00])
    static let holderFirmware = IQOSRequest("holderFirmware", [0x00, 0xC9, 0x00, 0x00, 0x00, 0x00, 0x00], header: [1: 0x08, 2: 0x88, 3: 0x00])
    static let stickProduct = IQOSRequest("stickProduct", [0x00, 0xC0, 0x00, 0x03, 0x09], header: [1: 0xC0, 2: 0x88, 3: 0x03])
    static let holderProduct = IQOSRequest("holderProduct", [0x00, 0xC9, 0x00, 0x03, 0x09], header: [1: 0x08, 2: 0x88, 3: 0x03])

    // MARK: Writes
    static func brightness(high: Bool) -> [[UInt8]] {
        high ? [[0x00, 0xC0, 0x46, 0x23, 0x64, 0x00, 0x00, 0x00, 0x4F],
                [0x00, 0xC0, 0x02, 0x23, 0xC3],
                [0x00, 0xC9, 0x44, 0x24, 0x64, 0x00, 0x00, 0x00, 0x34]]
             : [[0x00, 0xC0, 0x46, 0x23, 0x1E, 0x00, 0x00, 0x00, 0xE1],
                [0x00, 0xC0, 0x02, 0x23, 0xC3],
                [0x00, 0xC9, 0x44, 0x24, 0x1E, 0x00, 0x00, 0x00, 0x9A]]
    }

    static let confirm: [UInt8] = [0x00, 0xC0, 0x01, 0x00, 0xF6]
    static let lock: [[UInt8]] = [[0x00, 0xC9, 0x44, 0x04, 0x02, 0xFF, 0x00, 0x00, 0x5A], [0x00, 0xC9, 0x00, 0x04, 0x1C], confirm]
    static let unlock: [[UInt8]] = [[0x00, 0xC9, 0x44, 0x04, 0x00, 0x00, 0x00, 0x00, 0x5D], [0x00, 0xC9, 0x00, 0x04, 0x1C], confirm]

    static let vibrateStart: [UInt8] = [0x00, 0xC0, 0x45, 0x22, 0x01, 0x1E, 0x00, 0x00, 0xC3]
    static let vibrateStop: [UInt8] = [0x00, 0xC0, 0x45, 0x22, 0x00, 0x1E, 0x00, 0x00, 0xD5]

    static func flexPuff(_ on: Bool) -> [UInt8] { [0x00, 0xD2, 0x45, 0x22, 0x03, on ? 0x01 : 0x00, 0x00, 0x00, 0x0A] }
    static func flexBattery(eco: Bool) -> [UInt8] {
        eco ? [0x00, 0xC9, 0x44, 0x25, 0x01, 0x00, 0x00, 0x00, 0x4D] : [0x00, 0xC9, 0x44, 0x25, 0x00, 0x00, 0x00, 0x00, 0x5B]
    }
    static func pauseMode(_ on: Bool) -> [UInt8] {
        on ? [0x00, 0xC9, 0x47, 0x24, 0x02, 0x01, 0x00, 0x00, 0x05] : [0x00, 0xC9, 0x47, 0x24, 0x02, 0x00, 0x00, 0x00, 0x6E]
    }
    static func smartGesture(_ on: Bool) -> [UInt8] {
        on ? [0x00, 0xC9, 0x47, 0x24, 0x04, 0x01, 0x00, 0x00, 0x3C] : [0x00, 0xC9, 0x47, 0x24, 0x04, 0x00, 0x00, 0x00, 0x57]
    }
    static func autoStart(_ on: Bool) -> [UInt8] {
        on ? [0x00, 0xC9, 0x47, 0x24, 0x01, 0x01, 0x00, 0x00, 0x3F] : [0x00, 0xC9, 0x47, 0x24, 0x01, 0x00, 0x00, 0x00, 0x54]
    }

    static func vibration(_ v: VibrationSettings, model: DeviceModel) -> [[UInt8]] {
        var reg: UInt16 = 0
        var sum: UInt8 = 0x77
        if v.heatingStart { reg |= 0x0100; sum ^= 0x15 }
        if v.startingToUse { reg |= 0x1000; sum ^= 0x57 }
        if v.manuallyTerminated { reg |= 0x0010; sum ^= 0x70 }
        if v.puffEnd { reg |= 0x0001; sum ^= 0x07 }
        var cmds: [[UInt8]] = [[0x00, 0xC9, 0x44, 0x23, 0x10, 0x00, UInt8(reg >> 8), UInt8(reg & 0xFF), sum]]

        if model.supportsChargeStartVibration, let charge = v.chargeStart {
            let allCoreOff = !v.heatingStart && !v.startingToUse && !v.puffEnd && !v.manuallyTerminated
            if charge || !allCoreOff {
                cmds += charge ? chargeStartOn : chargeStartOff
            }
        }
        return cmds
    }

    private static let chargeStartOn: [[UInt8]] = [
        [0x01, 0xC9, 0x4F, 0x04, 0x5B, 0x04, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06],
        [0x01, 0xC9, 0x4F, 0x04, 0x72, 0x05, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x72],
        [0x00, 0xC9, 0x47, 0x04, 0x00, 0xFF, 0xFF, 0x00, 0xDA],
        [0x00, 0xC9, 0x07, 0x04, 0x04, 0x00, 0x00, 0x00, 0x08],
        [0x00, 0xC9, 0x07, 0x04, 0x05, 0x00, 0x00, 0x00, 0x1E],
    ]
    private static let chargeStartOff: [[UInt8]] = [
        [0x01, 0xC9, 0x4F, 0x04, 0x64, 0x04, 0x00, 0xFF, 0xFF, 0xFF, 0x09, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C],
        [0x01, 0xC9, 0x4F, 0x04, 0x4D, 0x05, 0x00, 0xFF, 0xFF, 0xFF, 0x09, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x78],
        [0x00, 0xC9, 0x47, 0x04, 0x00, 0xFF, 0xFF, 0x00, 0xDA],
        [0x00, 0xC9, 0x07, 0x04, 0x04, 0x00, 0x00, 0x00, 0x08],
        [0x00, 0xC9, 0x07, 0x04, 0x05, 0x00, 0x00, 0x00, 0x1E],
    ]
}

struct VibrationSettings: Equatable {
    var heatingStart = false
    var startingToUse = false
    var puffEnd = false
    var manuallyTerminated = false
    var chargeStart: Bool? = nil
}

enum Parse {
    static func brightnessHigh(_ f: [UInt8]) -> Bool? {
        guard f.count >= 5 else { return nil }
        switch f[4] { case 0x64: return true; case 0x1E: return false; default: return nil }
    }

    static func vibration(_ f: [UInt8]) -> VibrationSettings? {
        guard f.count >= 8 else { return nil }
        return VibrationSettings(heatingStart: f[6] & 0x01 != 0,
                                 startingToUse: f[6] & 0x10 != 0,
                                 puffEnd: f[7] & 0x01 != 0,
                                 manuallyTerminated: f[7] & 0x10 != 0)
    }

    static func chargeStart(_ f: [UInt8]) -> Bool? {
        guard f.count >= 10 else { return nil }
        // Observed: byte 9 == 0x00 when on, 0x09 when off.
        if f[9] == 0x00 { return true }
        if f[9] == 0x09 { return false }
        return f[8] == 0x01
    }

    static func flag(_ f: [UInt8], at i: Int = 5) -> Bool? {
        guard f.count > i else { return nil }
        switch f[i] { case 0x00: return false; case 0x01: return true; default: return nil }
    }

    static func flexBatteryEco(_ f: [UInt8]) -> Bool? { flag(f, at: 4) }

    static func batteryVoltage(_ f: [UInt8]) -> Double? {
        guard f.count >= 7 else { return nil }
        return Double(UInt16(f[5]) | UInt16(f[6]) << 8) / 1000.0
    }

    /// All (tag, value) counters in a telemetry frame, in order.
    static func telemetryBlocks(_ f: [UInt8]) -> [(tag: UInt8, value: Int)] {
        guard f.count >= 6, f[4] == 0x01, f[5] == 0x01 else { return [] }
        let blocks = max(0, Int(f[3]) - 2) / 8
        return (0..<blocks).compactMap { i in
            let o = 6 + i * 8
            guard o + 8 <= f.count else { return nil }
            return (f[o + 7], Int(UInt16(f[o + 4]) | UInt16(f[o + 5]) << 8))
        }
    }

    /// Returns (total puff count, days used) from a telemetry frame.
    static func telemetry(_ f: [UInt8]) -> (count: Int?, days: Int?) {
        guard f.count >= 6, f[4] == 0x01, f[5] == 0x01 else { return (nil, nil) }
        let blocks = max(0, Int(f[3]) - 2) / 8
        var count: Int?, days: Int?
        for i in 0..<blocks {
            let o = 6 + i * 8
            guard o + 8 <= f.count else { break }
            let value = Int(UInt16(f[o + 4]) | UInt16(f[o + 5]) << 8)
            switch f[o + 7] {
            case 0x8E: count = value
            case 0x17: days = value
            default: break
            }
        }
        return (count, days)
    }

    static func firmware(_ f: [UInt8]) -> String? {
        guard f.count >= 10 else { return nil }
        return "v\(f[6]).\(f[7]).\(f[8]).\(f[9])"
    }

    static func product(_ f: [UInt8], holder: Bool) -> String? {
        guard f.count > 4 else { return nil }
        let payload = holder ? f[4...] : f[4..<(f.count - 1)]
        return String(payload.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }
}

extension Array where Element == UInt8 {
    var hex: String { map { String(format: "%02X", $0) }.joined(separator: " ") }

    init?(hexString: String) {
        let clean = hexString.replacingOccurrences(of: "0x", with: "")
            .components(separatedBy: CharacterSet(charactersIn: " ,:")).joined()
        guard clean.count % 2 == 0, !clean.isEmpty else { return nil }
        var out: [UInt8] = []
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let b = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(b)
            idx = next
        }
        self = out
    }
}
