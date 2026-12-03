// Config.swift
// Command-line options for hrm-sim.

import Foundation
import HRMCore

struct Config {
    static let defaultHeartRate: UInt8 = 120

    var heartRate: UInt8 = Config.defaultHeartRate
    var name: String = CoreDefaults.deviceName
    var interval: TimeInterval = CoreDefaults.notifyInterval

    static let usage = """
    usage: hrm-sim [--hr \(defaultHeartRate)] [--name \(CoreDefaults.deviceName)] [--interval \(CoreDefaults.notifyInterval)]
      --hr          heart rate to broadcast (0-255, default \(defaultHeartRate))
      --name        advertised local name (default \(CoreDefaults.deviceName))
      --interval    notification interval in seconds (default \(CoreDefaults.notifyInterval))
    """

    /// Parses CommandLine.arguments. Exits on --help or invalid input.
    static func fromCommandLine(_ arguments: [String] = CommandLine.arguments) -> Config {
        var config = Config()
        var args = arguments.dropFirst().makeIterator()

        while let arg = args.next() {
            switch arg {
            case "--hr":
                guard let v = args.next(), let n = UInt8(v) else {
                    fail("--hr requires an integer between 0 and 255")
                }
                config.heartRate = n
            case "--name":
                guard let v = args.next(), !v.isEmpty else {
                    fail("--name requires a non-empty string")
                }
                config.name = v
            case "--interval":
                guard let v = args.next(), let d = Double(v), d > 0 else {
                    fail("--interval requires a positive number")
                }
                config.interval = d
            case "-h", "--help":
                print(usage)
                exit(0)
            default:
                fail("Unknown argument: \(arg)")
            }
        }
        return config
    }

    private static func fail(_ message: String) -> Never {
        print(message)
        print(usage)
        exit(1)
    }
}
