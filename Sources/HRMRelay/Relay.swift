// Relay.swift
// Wires the heart rate source (iPhone) to the sink (bike computer).
// Payloads are forwarded unchanged as soon as they arrive.

import Foundation
import HRMCore

final class Relay {
    private let central: HeartRateCentral
    private let peripheral: HeartRatePeripheral
    private let staleTimeout: TimeInterval
    private var staleTimer: Timer?
    private var receivedCount = 0
    private var isStale = true

    init(config: Config) {
        staleTimeout = config.staleTimeout
        // Push mode: nothing is sent until the first value arrives from the source.
        peripheral = HeartRatePeripheral(name: config.name, notifyInterval: nil, measurement: nil)
        central = HeartRateCentral(sourceName: config.sourceName, excludeNames: config.excludeNames)

        // Only look for a source while a bike computer is subscribed.
        peripheral.onSubscribersChanged = { [weak self] count in
            guard let self = self else { return }
            if count > 0 {
                self.central.start()
            } else {
                Log.info("[relay] Bike computer unsubscribed")
                self.central.stop()
                self.markStale(reason: "no bike computer")
            }
        }
        central.onReady = { name in
            Log.info("[relay] Source ready: \"\(name)\". Waiting for heart rate")
        }
        central.onData = { [weak self] data in
            self?.handle(data)
        }
        central.onLost = { [weak self] in
            self?.markStale(reason: "source lost")
        }
    }

    func shutdown() {
        staleTimer?.invalidate()
        central.shutdown()
        peripheral.shutdown()
    }

    private func handle(_ data: Data) {
        guard let measurement = HeartRateMeasurement.decode(data) else {
            Log.info("[relay] Dropped invalid payload: \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")
            return
        }

        peripheral.publish(data)
        receivedCount += 1

        if isStale {
            isStale = false
            let rssi = central.sourceRSSI.map { " rssi=\($0)" } ?? ""
            Log.info("[relay] Relaying started: \(measurement.bpm) bpm\(rssi)")
        }
        if receivedCount % CoreDefaults.logEveryNNotifications == 0 {
            let contact = measurement.sensorContactDetected ? "contact" : "no contact"
            let rssi = central.sourceRSSI.map { " rssi=\($0)" } ?? ""
            Log.info("[relay] Received #\(receivedCount): \(measurement.bpm) bpm (\(contact))\(rssi)")
        }
        resetStaleTimer()
    }

    private func resetStaleTimer() {
        staleTimer?.invalidate()
        staleTimer = Timer.scheduledTimer(withTimeInterval: staleTimeout, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.markStale(reason: "no data for \(self.staleTimeout)s")
        }
    }

    /// Stops relaying so that stale values are not shown on the bike computer.
    private func markStale(reason: String) {
        staleTimer?.invalidate()
        staleTimer = nil
        peripheral.clear()
        guard !isStale else { return }
        isStale = true
        Log.info("[relay] Relaying paused (\(reason))")
    }
}
