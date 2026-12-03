// HeartRatePeripheral.swift
// Exposes a standard Heart Rate Service and notifies subscribed centrals
// (e.g. iGPSPORT BSC100Max) with the current measurement.
//
// Two ways to feed data:
// - Timer mode (hrm-sim): set `measurement` and a `notifyInterval`;
//   the current value is re-sent periodically.
// - Push mode (hrm-relay): pass `notifyInterval: nil` and call `publish(_:)`
//   whenever new data arrives; it is sent immediately.

import CoreBluetooth
import Foundation

public final class HeartRatePeripheral: NSObject {
    private let name: String
    private let notifyInterval: TimeInterval?
    private var manager: CBPeripheralManager!
    private var hrCharacteristic: CBMutableCharacteristic?
    private var timer: Timer?
    private var subscribers: [UUID: CBCentral] = [:]
    private var pending: Data?
    private var sentCount = 0

    /// Called with the number of subscribed centrals whenever it changes.
    public var onSubscribersChanged: ((Int) -> Void)?

    /// Current on-air payload of Heart Rate Measurement (0x2A37).
    /// While nil, nothing is sent (no fake value reaches the bike computer).
    private var payload: Data?

    /// The current measurement. Setting it replaces the payload.
    public var measurement: HeartRateMeasurement? {
        get { payload.flatMap(HeartRateMeasurement.decode) }
        set { payload = newValue?.encode() }
    }

    /// - Parameters:
    ///   - name: Advertised local name.
    ///   - notifyInterval: Re-send interval in seconds, or nil for push mode.
    ///   - measurement: Initial measurement, or nil to wait for one.
    public init(name: String = CoreDefaults.deviceName,
                notifyInterval: TimeInterval? = CoreDefaults.notifyInterval,
                measurement: HeartRateMeasurement? = nil) {
        self.name = name
        self.notifyInterval = notifyInterval
        self.payload = measurement?.encode()
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: nil)
    }

    /// Push mode: replaces the payload with raw 0x2A37 data and sends it immediately.
    public func publish(_ data: Data) {
        payload = data
        sendCurrent()
    }

    /// Clears the payload so that nothing is sent until new data arrives.
    public func clear() {
        payload = nil
        pending = nil
    }

    public func shutdown() {
        stopTimer()
        manager.stopAdvertising()
        manager.removeAllServices()
        Log.info("[sink] Stopped")
    }

    // MARK: - Setup

    private func setupServices() {
        manager.removeAllServices()

        let measurementChar = CBMutableCharacteristic(
            type: BLEUUID.heartRateMeasurement,
            properties: [.notify],
            value: nil,
            permissions: [.readable]
        )
        let locationChar = CBMutableCharacteristic(
            type: BLEUUID.bodySensorLocation,
            properties: [.read],
            value: Data([CoreDefaults.sensorLocation.rawValue]),
            permissions: [.readable]
        )

        let service = CBMutableService(type: BLEUUID.heartRateService, primary: true)
        service.characteristics = [measurementChar, locationChar]

        hrCharacteristic = measurementChar
        manager.add(service)
        // Note: Battery Service (0x180F) and Device Information (0x180A) are
        // reserved by macOS and cannot be registered from an app.
    }

    private func startAdvertising() {
        // On macOS, only the local name and service UUIDs can be advertised.
        manager.startAdvertising([
            CBAdvertisementDataLocalNameKey: name,
            CBAdvertisementDataServiceUUIDsKey: [BLEUUID.heartRateService],
        ])
    }

    // MARK: - Notifications

    private func startTimer() {
        guard timer == nil, let interval = notifyInterval else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.sendCurrent()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func sendCurrent() {
        guard let characteristic = hrCharacteristic,
              let data = payload,
              !subscribers.isEmpty else { return }

        if manager.updateValue(data, for: characteristic, onSubscribedCentrals: nil) {
            sentCount += 1
            if sentCount == 1 || sentCount % CoreDefaults.logEveryNNotifications == 0 {
                let bpm = HeartRateMeasurement.decode(data).map { "\($0.bpm) bpm" } ?? "invalid"
                Log.info("[sink] Sent #\(sentCount): \(bpm)")
            }
        } else {
            // Transmit queue is full; resend in peripheralManagerIsReady.
            pending = data
        }
    }
}

// MARK: - CBPeripheralManagerDelegate

extension HeartRatePeripheral: CBPeripheralManagerDelegate {
    public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            Log.info("[sink] Bluetooth is ON. Registering services")
            setupServices()
        case .poweredOff:
            Log.info("[sink] Bluetooth is OFF. Please turn it on")
            stopTimer()
        case .unauthorized:
            Log.info("[sink] Bluetooth access not authorized. Allow your terminal app in System Settings > Privacy & Security > Bluetooth")
            exit(1)
        case .unsupported:
            Log.info("[sink] This Mac does not support the BLE peripheral role")
            exit(1)
        case .resetting:
            Log.info("[sink] Bluetooth is resetting...")
        case .unknown:
            Log.info("[sink] Bluetooth state unknown...")
        @unknown default:
            Log.info("[sink] Bluetooth state: \(peripheral.state.rawValue)")
        }
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error = error {
            Log.info("[sink] Failed to register service \(service.uuid): \(error.localizedDescription)")
            exit(1)
        }
        Log.info("[sink] Service registered: \(service.uuid)")
        startAdvertising()
    }

    public func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error = error {
            Log.info("[sink] Failed to start advertising: \(error.localizedDescription)")
            exit(1)
        }
        let hr = measurement.map { "\($0.bpm)bpm" } ?? "waiting for source"
        Log.info("[sink] Advertising started: name=\"\(name)\" HR=\(hr)")
        Log.info("[sink] Search for a heart rate sensor on your cycling computer")
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                                  didSubscribeTo characteristic: CBCharacteristic) {
        guard characteristic.uuid == BLEUUID.heartRateMeasurement else { return }
        subscribers[central.identifier] = central
        Log.info("[sink] Subscribed: central=\(central.identifier) (max payload \(central.maximumUpdateValueLength) bytes) total=\(subscribers.count)")
        sendCurrent()
        startTimer()
        onSubscribersChanged?(subscribers.count)
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                                  didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard characteristic.uuid == BLEUUID.heartRateMeasurement else { return }
        subscribers.removeValue(forKey: central.identifier)
        Log.info("[sink] Unsubscribed: central=\(central.identifier) remaining=\(subscribers.count)")
        if subscribers.isEmpty { stopTimer() }
        onSubscribersChanged?(subscribers.count)
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        // Heart Rate Measurement has no static value, so answer reads here.
        guard request.characteristic.uuid == BLEUUID.heartRateMeasurement,
              let data = payload else {
            peripheral.respond(to: request, withResult: .requestNotSupported)
            return
        }
        guard request.offset <= data.count else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = data.subdata(in: request.offset..<data.count)
        peripheral.respond(to: request, withResult: .success)
    }

    public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        guard let data = pending, let characteristic = hrCharacteristic else { return }
        if manager.updateValue(data, for: characteristic, onSubscribedCentrals: nil) {
            pending = nil
        }
    }
}
