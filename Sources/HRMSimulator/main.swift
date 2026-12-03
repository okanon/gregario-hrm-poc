// main.swift
// hrm-sim: makes this Mac act as a BLE heart rate sensor and broadcasts
// a fixed heart rate to a cycling computer (e.g. iGPSPORT BSC100Max).

import Foundation
import HRMCore

let config = Config.fromCommandLine()
let peripheral = HeartRatePeripheral(
    name: config.name,
    notifyInterval: config.interval,
    measurement: HeartRateMeasurement(bpm: UInt16(config.heartRate))
)

// On Ctrl+C, stop advertising before exiting.
signal(SIGINT, SIG_IGN)
let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigintSource.setEventHandler {
    peripheral.shutdown()
    exit(0)
}
sigintSource.resume()

RunLoop.main.run()
