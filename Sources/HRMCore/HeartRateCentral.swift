// HeartRateCentral.swift
// Finds a BLE heart rate source (e.g. AirHRM / HeartCast on iPhone),
// subscribes to Heart Rate Measurement (0x2A37) and hands every
// notification to `onData`.
//
// Lifecycle:
// - Does nothing until `start()` is called (the relay calls it only while
//   a bike computer is subscribed), and releases everything on `stop()`.
// - If a connected device has no Heart Rate Service yet (e.g. iPhone whose HR
//   app is not broadcasting), it keeps the connection and waits ("parks")
//   instead of reconnecting over and over. An idle connection costs far less
//   power than repeated scanning.
//
// Background iOS apps advertise their services only in the "overflow area",
// which can also match devices that do not actually have the service.
// iPhones also rotate their BLE address, so they cannot be remembered by ID.
// Instead, devices seen only via the overflow area must be nearby
// (RSSI >= nearbyRSSIThreshold): on a bike, the rider's iPhone is close to the relay.
// While parked, the device is released if it moves away.

import CoreBluetooth
import Foundation

public final class HeartRateCentral: NSObject {
    /// Called with the source name when subscribed and ready.
    public var onReady: ((String) -> Void)?
    /// Called when a ready source is lost (disconnected or service removed).
    public var onLost: (() -> Void)?
    /// Called with the raw 0x2A37 payload for every notification.
    public var onData: ((Data) -> Void)?

    private let sourceName: String?
    private let excludeNames: [String]
    private var manager: CBCentralManager!

    private var isActive = false
    private var source: CBPeripheral?
    private var sourceDisplayName = "unknown"
    private var isStreaming = false
    private var isParked = false

    /// Latest signal strength of the source in dBm (nil if unknown).
    public private(set) var sourceRSSI: Int?
    private var lastRSSIRead = Date.distantPast

    private var connectTimer: Timer?
    private var parkTimer: Timer?

    private var seen: Set<UUID> = []
    /// Devices found not to be an HRM; never connected again.
    private var rejected: Set<UUID> = []
    /// Devices given up on, and when they may be tried again.
    private var cooldownUntil: [UUID: Date] = [:]

    /// - Parameters:
    ///   - sourceName: Only connect to sources whose name contains this (case-insensitive).
    ///   - excludeNames: Never connect to sources whose name contains any of these.
    public init(sourceName: String? = nil, excludeNames: [String] = []) {
        self.sourceName = sourceName
        self.excludeNames = excludeNames
        super.init()
        manager = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - Public control

    /// Starts looking for a source.
    public func start() {
        guard !isActive else { return }
        isActive = true
        Log.info("[source] Looking for a heart rate source")
        startScan()
    }

    /// Releases the source and stops all radio activity on the central side.
    public func stop() {
        guard isActive else { return }
        isActive = false
        manager.stopScan()
        let p = source
        clearSource()
        if let p = p { manager.cancelPeripheralConnection(p) }
        Log.info("[source] Idle")
    }

    public func shutdown() {
        stop()
        Log.info("[source] Stopped")
    }

    // MARK: - Scan / connect

    private func startScan() {
        guard isActive, manager.state == .poweredOn, source == nil, !manager.isScanning else { return }
        let filter = sourceName.map { " matching \"\($0)\"" } ?? ""
        Log.info("[source] Scanning for heart rate sources\(filter)...")
        // Allow duplicates so that a device in cooldown is reported again once it expires.
        manager.scanForPeripherals(withServices: [BLEUUID.heartRateService],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func scheduleRescan() {
        DispatchQueue.main.asyncAfter(deadline: .now() + CoreDefaults.rescanDelay) { [weak self] in
            self?.startScan()
        }
    }

    private func connect(_ peripheral: CBPeripheral, name: String, rssi: Int) {
        manager.stopScan()
        source = peripheral
        sourceDisplayName = name
        peripheral.delegate = self
        Log.info("[source] Connecting to \"\(name)\" (\(peripheral.identifier)) rssi=\(rssi)")
        manager.connect(peripheral, options: nil)

        connectTimer?.invalidate()
        connectTimer = Timer.scheduledTimer(withTimeInterval: CoreDefaults.connectTimeout, repeats: false) { [weak self] _ in
            guard let self = self, let p = self.source, p.state != .connected else { return }
            self.giveUp(on: p, reason: "Connection timed out")
        }
    }

    /// Clears the current source state (does not touch the connection).
    private func clearSource() {
        connectTimer?.invalidate()
        connectTimer = nil
        unpark()
        source = nil
        sourceRSSI = nil
        if isStreaming {
            isStreaming = false
            onLost?()
        }
    }

    /// Drops the current source after a disconnect and starts over.
    private func reset(reason: String) {
        Log.info("[source] \(reason)")
        clearSource()
        scheduleRescan()
    }

    /// Disconnects from a device and does not try it again for a while.
    private func giveUp(on peripheral: CBPeripheral, reason: String) {
        let wait = CoreDefaults.noServiceCooldown
        Log.info("[source] \(reason). Retrying \"\(sourceDisplayName)\" in \(Int(wait))s")
        cooldownUntil[peripheral.identifier] = Date().addingTimeInterval(wait)
        clearSource()
        manager.cancelPeripheralConnection(peripheral)
        scheduleRescan()
    }

    // MARK: - Parking

    /// Keeps the connection and waits for the Heart Rate Service to appear.
    private func park(_ peripheral: CBPeripheral) {
        if isStreaming {
            isStreaming = false
            onLost?()
        }
        guard !isParked else { return }
        isParked = true

        Log.info("[source] \"\(sourceDisplayName)\" has no Heart Rate Service yet. Waiting on the connection")

        // iOS should send "Service Changed" when the app starts broadcasting,
        // but re-check periodically in case it does not.
        // Also watch the signal strength to release devices that move away.
        parkTimer = Timer.scheduledTimer(withTimeInterval: CoreDefaults.parkRecheckInterval, repeats: true) { [weak self] _ in
            guard let p = self?.source else { return }
            p.readRSSI()
            p.discoverServices([BLEUUID.heartRateService])
        }
    }

    private func unpark() {
        parkTimer?.invalidate()
        parkTimer = nil
        isParked = false
    }

    // MARK: - Filtering

    /// Returns why a discovered source should be skipped, or nil to accept it.
    private func rejectionReason(name: String?, advertisementData: [String: Any], rssi: Int) -> String? {
        let main = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? []

        if let hint = (main + overflow).first(where: { BLEUUID.nonHRMHintServices.contains($0) }) {
            return "advertises \(hint), not an HRM"
        }
        if let name = name,
           let excluded = excludeNames.first(where: { name.range(of: $0, options: .caseInsensitive) != nil }) {
            return "excluded by \"\(excluded)\""
        }
        if let filter = sourceName,
           name?.range(of: filter, options: .caseInsensitive) == nil {
            return "does not match \"\(filter)\""
        }
        // Seen only via the background "overflow area": accept nearby devices only.
        // RSSI 127 means "not available".
        let overflowOnly = !main.contains(BLEUUID.heartRateService)
        let threshold = CoreDefaults.nearbyRSSIThreshold
        if overflowOnly, rssi == 127 || rssi < threshold {
            return "background advertisement from a distant device (rssi \(rssi) < \(threshold))"
        }
        return nil
    }

    /// One-line summary of an advertisement, for diagnosing what a device is.
    private static func describe(_ advertisementData: [String: Any], rssi: NSNumber) -> String {
        var parts: [String] = ["rssi=\(rssi)"]
        if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID], !services.isEmpty {
            parts.append("services=[\(services.map(\.uuidString).joined(separator: ","))]")
        }
        if let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID], !overflow.isEmpty {
            parts.append("overflow=[\(overflow.map(\.uuidString).joined(separator: ","))]")
        }
        if let mfr = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, mfr.count >= 2 {
            parts.append(String(format: "company=0x%04X", UInt16(mfr[mfr.startIndex]) | UInt16(mfr[mfr.startIndex + 1]) << 8))
        }
        return parts.joined(separator: " ")
    }

    private func name(of peripheral: CBPeripheral, advertisementData: [String: Any]) -> String? {
        (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
    }
}

// MARK: - CBCentralManagerDelegate

extension HeartRateCentral: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            Log.info("[source] Bluetooth is ON")
            startScan()
        case .poweredOff:
            Log.info("[source] Bluetooth is OFF. Please turn it on")
            if source != nil { reset(reason: "Bluetooth turned off") }
        case .unauthorized:
            Log.info("[source] Bluetooth access not authorized. Allow your terminal app in System Settings > Privacy & Security > Bluetooth")
            exit(1)
        case .unsupported:
            Log.info("[source] This Mac does not support the BLE central role")
            exit(1)
        default:
            Log.info("[source] Bluetooth state: \(central.state.rawValue)")
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard isActive, source == nil, !rejected.contains(peripheral.identifier) else { return }
        if let until = cooldownUntil[peripheral.identifier] {
            guard Date() >= until else { return }
            cooldownUntil.removeValue(forKey: peripheral.identifier)
        }

        let name = self.name(of: peripheral, advertisementData: advertisementData)
        let firstSeen = seen.insert(peripheral.identifier).inserted
        if firstSeen {
            Log.info("[source] Found \"\(name ?? "unnamed")\" \(Self.describe(advertisementData, rssi: RSSI))")
        }
        if let reason = rejectionReason(name: name, advertisementData: advertisementData, rssi: RSSI.intValue) {
            if firstSeen { Log.info("[source] Ignored \"\(name ?? "unnamed")\" (\(reason))") }
            return
        }
        sourceRSSI = RSSI.intValue
        connect(peripheral, name: name ?? "unnamed", rssi: RSSI.intValue)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == source else { return }
        connectTimer?.invalidate()
        Log.info("[source] Connected. Discovering services")
        // Discover all services so that non-HRM devices can be detected.
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral == source else { return }
        reset(reason: "Failed to connect: \(error?.localizedDescription ?? "unknown error")")
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral == source else { return }
        reset(reason: "Disconnected: \(error?.localizedDescription ?? "by request")")
    }
}

// MARK: - CBPeripheralDelegate

extension HeartRateCentral: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == source else { return }
        let services = peripheral.services ?? []

        if let hint = services.first(where: { BLEUUID.nonHRMHintServices.contains($0.uuid) }) {
            Log.info("[source] \"\(sourceDisplayName)\" exposes \(hint.uuid), not an HRM. Skipping it from now on")
            Log.info("[source]   services=[\(services.map(\.uuid.uuidString).joined(separator: ","))]")
            rejected.insert(peripheral.identifier)
            clearSource()
            manager.cancelPeripheralConnection(peripheral)
            scheduleRescan()
            return
        }

        guard let service = services.first(where: { $0.uuid == BLEUUID.heartRateService }) else {
            park(peripheral)
            return
        }
        if isParked {
            Log.info("[source] Heart Rate Service appeared on \"\(sourceDisplayName)\"")
            unpark()
        }
        peripheral.discoverCharacteristics([BLEUUID.heartRateMeasurement], for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                           error: Error?) {
        guard peripheral == source else { return }
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == BLEUUID.heartRateMeasurement }),
              characteristic.properties.contains(.notify) else {
            giveUp(on: peripheral, reason: "Heart Rate Measurement (notify) not found")
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral == source else { return }
        if let error = error {
            giveUp(on: peripheral, reason: "Failed to subscribe: \(error.localizedDescription)")
            return
        }
        guard characteristic.isNotifying, !isStreaming else { return }
        isStreaming = true
        Log.info("[source] Subscribed to heart rate from \"\(sourceDisplayName)\"")
        onReady?(sourceDisplayName)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral == source,
              error == nil,
              characteristic.uuid == BLEUUID.heartRateMeasurement,
              let data = characteristic.value else { return }
        if Date().timeIntervalSince(lastRSSIRead) >= CoreDefaults.rssiReadInterval {
            lastRSSIRead = Date()
            peripheral.readRSSI()
        }
        onData?(data)
    }

    public func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard peripheral == source, error == nil else { return }
        let rssi = RSSI.intValue
        sourceRSSI = rssi
        guard isParked else { return }
        if rssi < CoreDefaults.releaseRSSIThreshold {
            giveUp(on: peripheral, reason: "Device moved away (rssi \(rssi) < \(CoreDefaults.releaseRSSIThreshold))")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // Called when the source's GATT changes, e.g. the HR app started or stopped
        // broadcasting. Re-check the Heart Rate Service; if it is gone, park.
        guard peripheral == source else { return }
        let hrInvalidated = invalidatedServices.contains(where: { $0.uuid == BLEUUID.heartRateService })
        guard hrInvalidated || isParked else { return }
        Log.info("[source] Services changed on \"\(sourceDisplayName)\". Re-checking")
        peripheral.discoverServices([BLEUUID.heartRateService])
    }
}
