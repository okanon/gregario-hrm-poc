// main.swift
// hrm-relay: receives heart rate from a BLE source on iPhone (AirHRM, HeartCast, ...)
// and relays it to a cycling computer (e.g. iGPSPORT BSC100Max) as a standard
// BLE heart rate sensor.

import Foundation

let config = Config.fromCommandLine()
let relay = Relay(config: config)

// On Ctrl+C, disconnect and stop advertising before exiting.
signal(SIGINT, SIG_IGN)
let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigintSource.setEventHandler {
    relay.shutdown()
    exit(0)
}
sigintSource.resume()

RunLoop.main.run()
