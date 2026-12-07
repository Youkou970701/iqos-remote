//  IQOSManager.swift
//  CoreBluetooth central: scan, connect, auto-reconnect, and a serialized
//  request/response queue over the IQOS SCP control characteristic.

import CoreBluetooth
import Foundation
import Observation
import UIKit

struct LogLine: Identifiable {
    enum Kind { case tx, rx, info, error }
    let id = UUID()
    let date = Date()
    let kind: Kind
    let text: String
}

struct FoundDevice: Identifiable {
    let id: UUID
    let peripheral: CBPeripheral
    var name: String
    var rssi: Int
}

enum ConnState: Equatable {
    case bluetoothOff, idle, scanning, connecting, discovering, ready
}

@MainActor
@Observable
final class IQOSManager: NSObject {
    // MARK: Published state
    var state: ConnState = .bluetoothOff
    var found: [FoundDevice] = []
    var deviceName: String?
    var model: DeviceModel = .unknown
    var modelNumber: String?
    var serialNumber: String?
    var softwareRevision: String?
    var stickFirmware: String?
    var holderFirmware: String?
    var stickProduct: String?
    var holderProduct: String?

    var chargerBattery: Int?
    var holderBattery: Int?
    var chargerVoltage: Double?
    var lastBatteryFrame: [UInt8]?
    var batteryVoltage: Double?
    var puffCount: Int?
    var daysUsed: Int?
    var counters: [(tag: UInt8, value: Int)] = []
    var timestampRaw: Int?

    var brightnessHigh: Bool?
    var vibration: VibrationSettings?
    var flexPuff: Bool?
    var flexBatteryEco: Bool?
    var pauseMode: Bool?
    var autoStart: Bool?
    var smartGesture: Bool?   // write-only on device; remembered locally
    var locked: Bool?
    var vibrating = false
    var busy = false

    var log: [LogLine] = []
    var showAllDevices = false
    var autoReconnect: Bool {
        didSet { UserDefaults.standard.set(autoReconnect, forKey: "autoReconnect") }
    }

    // MARK: Private
    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var scp: CBCharacteristic?
    @ObservationIgnored private var batteryChar: CBCharacteristic?
    @ObservationIgnored private var pending: (id: UUID, req: IQOSRequest, cont: CheckedContinuation<[UInt8], Error>)?
    @ObservationIgnored private var writeWaiter: CheckedContinuation<Void, Error>?
    @ObservationIgnored private var queueTail: Task<Void, Never>?
    @ObservationIgnored private var userDisconnected = false
    @ObservationIgnored private var vibrateTask: Task<Void, Never>?

    private static let savedIDKey = "savedPeripheralID"

    override init() {
        autoReconnect = UserDefaults.standard.object(forKey: "autoReconnect") as? Bool ?? true
        super.init()
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: true])
    }

    var savedID: UUID? {
        UserDefaults.standard.string(forKey: Self.savedIDKey).flatMap(UUID.init)
    }

    // MARK: - Scanning / connecting

    func startScan() {
        guard central.state == .poweredOn else { return }
        found.removeAll()
        state = .scanning
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        info("Scanning… open the charger lid or press the button to wake the IQOS")
        Task {
            try? await Task.sleep(for: .seconds(20))
            if state == .scanning { stopScan() }
        }
    }

    func stopScan() {
        central.stopScan()
        if state == .scanning { state = .idle }
    }

    func connect(_ p: CBPeripheral) {
        stopScan()
        userDisconnected = false
        peripheral = p
        p.delegate = self
        state = .connecting
        deviceName = p.name
        info("Connecting to \(p.name ?? p.identifier.uuidString)…")
        central.connect(p, options: nil)
    }

    func disconnect() {
        userDisconnected = true
        if let p = peripheral { central.cancelPeripheralConnection(p) }
    }

    func forget() {
        disconnect()
        UserDefaults.standard.removeObject(forKey: Self.savedIDKey)
        peripheral = nil
        deviceName = nil
    }

    /// iOS keeps a pending connect alive until the device shows up, so this is
    /// all "reconnect when in range" needs.
    private func reconnectSaved() {
        guard autoReconnect, !userDisconnected, let id = savedID,
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = p
        p.delegate = self
        deviceName = p.name
        state = .connecting
        info("Waiting for saved device \(p.name ?? "IQOS")…")
        central.connect(p, options: nil)
    }

    private func resetDeviceState() {
        scp = nil; batteryChar = nil
        chargerBattery = nil; holderBattery = nil; chargerVoltage = nil; batteryVoltage = nil; lastBatteryFrame = nil
        brightnessHigh = nil; vibration = nil; flexPuff = nil; flexBatteryEco = nil
        pauseMode = nil; autoStart = nil; vibrating = false
        if let p = pending { p.cont.resume(throwing: IQOSError.disconnected); pending = nil }
        if let w = writeWaiter { w.resume(throwing: IQOSError.disconnected); writeWaiter = nil }
    }

    // MARK: - Transport

    enum IQOSError: LocalizedError {
        case notReady, timeout, disconnected
        var errorDescription: String? {
            switch self {
            case .notReady: "Not connected"
            case .timeout: "Device did not answer"
            case .disconnected: "Disconnected"
            }
        }
    }

    /// Runs `body` after everything queued before it, so frames never interleave.
    @discardableResult
    private func enqueue<T>(_ body: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = queueTail
        let task = Task { @MainActor in
            await previous?.value
            return try await body()
        }
        queueTail = Task { _ = try? await task.value }
        return try await task.value
    }

    private func rawWrite(_ bytes: [UInt8]) async throws {
        guard let p = peripheral, let c = scp, state == .ready || state == .discovering else { throw IQOSError.notReady }
        log(.tx, bytes.hex)
        if c.properties.contains(.write) {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                writeWaiter = cont
                p.writeValue(Data(bytes), for: c, type: .withResponse)
            }
        } else {
            p.writeValue(Data(bytes), for: c, type: .withoutResponse)
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    func send(_ commands: [[UInt8]]) async throws {
        try await enqueue {
            for c in commands {
                try await self.rawWrite(c)
                try await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    func request(_ req: IQOSRequest, timeout: Double = 2.5) async throws -> [UInt8] {
        try await enqueue {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[UInt8], Error>) in
                let token = UUID()
                self.pending = (token, req, cont)
                Task { @MainActor in
                    do { try await self.rawWrite(req.bytes) } catch {
                        if let p = self.pending, p.id == token { self.pending = nil; p.cont.resume(throwing: error) }
                        return
                    }
                    try? await Task.sleep(for: .seconds(timeout))
                    if let p = self.pending, p.id == token {
                        self.pending = nil
                        self.log(.error, "\(req.name): timeout")
                        p.cont.resume(throwing: IQOSError.timeout)
                    }
                }
            }
        }
    }

    private func handleSCP(_ frame: [UInt8]) {
        log(.rx, frame.hex)
        if let p = pending, p.req.matches(frame) {
            pending = nil
            p.cont.resume(returning: frame)
        }
    }

    // MARK: - High-level reads

    func refreshAll() async {
        busy = true
        defer { busy = false }
        if let c = batteryChar { peripheral?.readValue(for: c) }
        await readInfo()
        await readSettings()
        await readStats()
    }

    func readInfo() async {
        if let f = try? await request(Cmd.stickFirmware) { stickFirmware = Parse.firmware(f) }
        if let f = try? await request(Cmd.stickProduct) { stickProduct = Parse.product(f, holder: false) }
        if model.hasHolder || model == .unknown {
            if let f = try? await request(Cmd.holderFirmware) { holderFirmware = Parse.firmware(f) }
            if let f = try? await request(Cmd.holderProduct) { holderProduct = Parse.product(f, holder: true) }
        }
    }

    func readSettings() async {
        if let f = try? await request(Cmd.brightness) { brightnessHigh = Parse.brightnessHigh(f) }
        if var v = (try? await request(Cmd.vibration)).flatMap(Parse.vibration) {
            if model.supportsChargeStartVibration, let f = try? await request(Cmd.chargeStartVibration) {
                v.chargeStart = Parse.chargeStart(f)
            }
            vibration = v
        }
        if model.supportsFlex {
            if let f = try? await request(Cmd.flexPuff) { flexPuff = Parse.flag(f) }
            if let f = try? await request(Cmd.flexBattery) { flexBatteryEco = Parse.flexBatteryEco(f) }
            if let f = try? await request(Cmd.pauseMode) { pauseMode = Parse.flag(f) }
        }
        if model.supportsAutoStart, let f = try? await request(Cmd.autoStart) { autoStart = Parse.flag(f) }
    }

    func readStats() async {
        if let f = try? await request(Cmd.telemetry) {
            counters = Parse.telemetryBlocks(f)
            let t = Parse.telemetry(f)
            if let c = t.count { puffCount = c }
            if let d = t.days { daysUsed = d }
        }
        // Unverified: logged only, to work out which field (if any) is days of use.
        if let f = try? await request(Cmd.timestamp), f.count >= 6 {
            timestampRaw = Int(UInt16(f[4]) | UInt16(f[5]) << 8)
            info("timestamp raw: \(f.hex)")
        }
        if let f = try? await request(Cmd.batteryVoltage) { batteryVoltage = Parse.batteryVoltage(f) }
    }

    // MARK: - High-level writes (write, then read back to confirm)

    func run(_ label: String, _ body: @escaping () async throws -> Void) {
        Task {
            busy = true
            defer { busy = false }
            do { try await body(); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            catch { self.log(.error, "\(label): \(error.localizedDescription)") }
        }
    }

    func setBrightness(high: Bool) {
        run("brightness") {
            try await self.send(Cmd.brightness(high: high))
            self.brightnessHigh = Parse.brightnessHigh(try await self.request(Cmd.brightness)) ?? high
        }
    }

    func setFlexPuff(_ on: Bool) {
        run("FlexPuff") {
            try await self.send([Cmd.flexPuff(on)])
            self.flexPuff = Parse.flag(try await self.request(Cmd.flexPuff)) ?? on
        }
    }

    func setFlexBattery(eco: Bool) {
        run("FlexBattery") {
            try await self.send([Cmd.flexBattery(eco: eco)])
            self.flexBatteryEco = Parse.flexBatteryEco(try await self.request(Cmd.flexBattery)) ?? eco
        }
    }

    func setPauseMode(_ on: Bool) {
        run("Pause Mode") {
            try await self.send([Cmd.pauseMode(on)])
            self.pauseMode = Parse.flag(try await self.request(Cmd.pauseMode)) ?? on
        }
    }

    func setAutoStart(_ on: Bool) {
        run("AutoStart") {
            try await self.send([Cmd.autoStart(on)])
            self.autoStart = (try? await self.request(Cmd.autoStart)).flatMap { Parse.flag($0) } ?? on
        }
    }

    func setSmartGesture(_ on: Bool) {
        run("SmartGesture") {
            try await self.send([Cmd.smartGesture(on)])
            self.smartGesture = on
        }
    }

    func setVibration(_ v: VibrationSettings) {
        run("vibration") {
            try await self.send(Cmd.vibration(v, model: self.model))
            if var r = Parse.vibration(try await self.request(Cmd.vibration)) {
                if self.model.supportsChargeStartVibration, let f = try? await self.request(Cmd.chargeStartVibration) {
                    r.chargeStart = Parse.chargeStart(f)
                }
                self.vibration = r
            } else {
                self.vibration = v
            }
        }
    }

    func setLocked(_ lock: Bool) {
        run(lock ? "lock" : "unlock") {
            try await self.send(lock ? Cmd.lock : Cmd.unlock)
            self.locked = lock
        }
    }

    /// Find my IQOS: vibrate for `seconds`, or until stopped.
    func findDevice(seconds: Int = 10) {
        vibrateTask?.cancel()
        run("vibrate") {
            try await self.send([Cmd.vibrateStart])
            self.vibrating = true
            self.vibrateTask = Task {
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self.stopFind() }
            }
        }
    }

    func stopFind() {
        vibrateTask?.cancel()
        run("vibrate stop") {
            try await self.send([Cmd.vibrateStop])
            self.vibrating = false
        }
    }

    func sendRaw(_ hex: String) {
        guard let bytes = [UInt8](hexString: hex) else { log(.error, "Bad hex: \(hex)"); return }
        run("raw") { try await self.send([bytes]) }
    }

    // MARK: - Logging

    func info(_ s: String) { log(.info, s) }

    func log(_ kind: LogLine.Kind, _ text: String) {
        log.append(LogLine(kind: kind, text: text))
        #if DEBUG
        print("[IQOS] \(kind) \(text)")
        #endif
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }

    var logText: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        return log.map { l in
            let tag = switch l.kind { case .tx: "TX"; case .rx: "RX"; case .info: "--"; case .error: "!!" }
            return "\(f.string(from: l.date)) \(tag) \(l.text)"
        }.joined(separator: "\n")
    }
}

// MARK: - CBCentralManagerDelegate

extension IQOSManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                state = .idle
                info("Bluetooth on")
                reconnectSaved()
            case .unauthorized:
                state = .bluetoothOff
                log(.error, "Bluetooth permission denied. Turn it on in Settings › IQOS Remote.")
            default:
                state = .bluetoothOff
                resetDeviceState()
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        MainActor.assumeIsolated {
            let name = advName ?? peripheral.name ?? ""
            guard showAllDevices || name.uppercased().contains("IQOS") else { return }
            let display = name.isEmpty ? peripheral.identifier.uuidString.prefix(8).description : name
            if let i = found.firstIndex(where: { $0.id == peripheral.identifier }) {
                found[i].rssi = RSSI.intValue
                found[i].name = display
            } else {
                found.append(FoundDevice(id: peripheral.identifier, peripheral: peripheral, name: display, rssi: RSSI.intValue))
                info("Found \(display) (\(RSSI) dBm)")
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            state = .discovering
            deviceName = peripheral.name ?? deviceName
            model = DeviceModel(localName: deviceName ?? "")
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedIDKey)
            info("Connected. Model: \(model.rawValue). Discovering services…")
            peripheral.discoverServices([IQOSUUID.coreService, IQOSUUID.deviceInfoService])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            log(.error, "Connect failed: \(error?.localizedDescription ?? "unknown")")
            state = .idle
            reconnectSaved()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            resetDeviceState()
            state = .idle
            info("Disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
            if !userDisconnected { reconnectSaved() }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension IQOSManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            if let error { log(.error, "Service discovery: \(error.localizedDescription)") }
            for s in peripheral.services ?? [] {
                info("Service \(s.uuid)")
                peripheral.discoverCharacteristics(nil, for: s)
            }
            if peripheral.services?.contains(where: { $0.uuid == IQOSUUID.coreService }) != true {
                log(.error, "IQOS core service not found — is this an ILUMA?")
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case IQOSUUID.scpControl:
                    scp = c
                    peripheral.setNotifyValue(true, for: c)
                case IQOSUUID.battery:
                    batteryChar = c
                    if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: c)
                    }
                    peripheral.readValue(for: c)
                case IQOSUUID.modelNumber, IQOSUUID.softwareRevision, IQOSUUID.manufacturerName, IQOSUUID.serialNumber:
                    peripheral.readValue(for: c)
                default:
                    info("Char \(c.uuid) props=\(c.properties.rawValue)")
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                log(.error, "Notify \(characteristic.uuid): \(error.localizedDescription)")
                return
            }
            if characteristic.uuid == IQOSUUID.scpControl, state == .discovering {
                state = .ready
                info("Ready")
                Task { await refreshAll() }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let bytes = characteristic.value.map { [UInt8]($0) } ?? []
        MainActor.assumeIsolated {
            if let error {
                log(.error, "Read \(characteristic.uuid): \(error.localizedDescription)")
                return
            }
            let text = String(decoding: bytes, as: UTF8.self)
            switch characteristic.uuid {
            case IQOSUUID.scpControl: handleSCP(bytes)
            case IQOSUUID.battery:
                lastBatteryFrame = bytes
                log(.rx, "battery: \(bytes.hex)")
                // Observed on ILUMA i PRIME: [2] charger %, [4..5] charger mV (LE), [6] holder %.
                if bytes.count >= 3 { chargerBattery = Int(bytes[2]) }
                if bytes.count >= 6 { chargerVoltage = Double(UInt16(bytes[4]) | UInt16(bytes[5]) << 8) / 1000 }
                if bytes.count >= 7, model.hasHolder || model == .unknown { holderBattery = Int(bytes[6]) }
            case IQOSUUID.modelNumber: modelNumber = text
            case IQOSUUID.serialNumber: serialNumber = text
            case IQOSUUID.softwareRevision: softwareRevision = text
            case IQOSUUID.manufacturerName: info("Manufacturer: \(text)")
            default: log(.rx, "\(characteristic.uuid): \(bytes.hex)")
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard let w = writeWaiter else { return }
            writeWaiter = nil
            if let error { w.resume(throwing: error) } else { w.resume() }
        }
    }
}
