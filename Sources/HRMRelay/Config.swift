// Config.swift
// Command-line options for hrm-relay.

import Foundation
import HRMCore

struct Config {
    var sourceName: String?
    var excludeNames: [String] = []
    var name: String = CoreDefaults.deviceName
    var staleTimeout: TimeInterval = CoreDefaults.staleTimeout

    static let usage = """
    usage: hrm-relay [--source-name NAME] [--exclude-name NAME]... [--name \(CoreDefaults.deviceName)] [--stale-timeout \(CoreDefaults.staleTimeout)]
      --source-name    only connect to heart rate sources whose name contains NAME
                       (case-insensitive; default: first source found)
      --exclude-name   never connect to sources whose name contains NAME
                       (case-insensitive; repeatable, e.g. to skip bike computers)
      --name           advertised local name towards the bike computer (default \(CoreDefaults.deviceName))
      --stale-timeout  stop relaying after this many seconds without data (default \(CoreDefaults.staleTimeout))
    """

    /// Parses CommandLine.arguments. Exits on --help or invalid input.
    static func fromCommandLine(_ arguments: [String] = CommandLine.arguments) -> Config {
        var config = Config()
        var args = arguments.dropFirst().makeIterator()

        while let arg = args.next() {
            switch arg {
            case "--source-name":
                guard let v = args.next(), !v.isEmpty else {
                    fail("--source-name requires a non-empty string")
                }
                config.sourceName = v
            case "--exclude-name":
                guard let v = args.next(), !v.isEmpty else {
                    fail("--exclude-name requires a non-empty string")
                }
                config.excludeNames.append(v)
            case "--name":
                guard let v = args.next(), !v.isEmpty else {
                    fail("--name requires a non-empty string")
                }
                config.name = v
            case "--stale-timeout":
                guard let v = args.next(), let d = Double(v), d > 0 else {
                    fail("--stale-timeout requires a positive number")
                }
                config.staleTimeout = d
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
