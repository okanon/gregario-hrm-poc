// Log.swift
// Minimal timestamped logger for the terminal.

import Foundation

public enum Log {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    public static func info(_ message: String) {
        print("[\(formatter.string(from: Date()))] \(message)")
        fflush(stdout)
    }
}
