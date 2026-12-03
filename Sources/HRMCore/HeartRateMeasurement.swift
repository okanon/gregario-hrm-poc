// HeartRateMeasurement.swift
// Encoding and decoding of the Heart Rate Measurement characteristic (0x2A37).

import Foundation

public struct HeartRateMeasurement: Equatable {
    public var bpm: UInt16
    public var sensorContactSupported: Bool
    public var sensorContactDetected: Bool

    public init(bpm: UInt16, sensorContactSupported: Bool = true, sensorContactDetected: Bool = true) {
        self.bpm = bpm
        self.sensorContactSupported = sensorContactSupported
        self.sensorContactDetected = sensorContactDetected
    }

    /// Encodes to the on-air format.
    /// Uses the uint8 format when bpm fits, otherwise uint16 (little-endian).
    public func encode() -> Data {
        var flags: UInt8 = 0
        if sensorContactSupported { flags |= HeartRateFlags.sensorContactSupported }
        if sensorContactDetected { flags |= HeartRateFlags.sensorContactDetected }

        if bpm <= UInt16(UInt8.max) {
            return Data([flags, UInt8(bpm)])
        } else {
            flags |= HeartRateFlags.valueFormatUInt16
            return Data([flags, UInt8(bpm & 0xFF), UInt8(bpm >> 8)])
        }
    }

    /// Decodes from the on-air format. Returns nil if the data is too short.
    /// Energy expended and RR-interval fields are ignored.
    public static func decode(_ data: Data) -> HeartRateMeasurement? {
        let bytes = [UInt8](data)
        guard let flags = bytes.first else { return nil }

        let bpm: UInt16
        if flags & HeartRateFlags.valueFormatUInt16 != 0 {
            guard bytes.count >= 3 else { return nil }
            bpm = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
        } else {
            guard bytes.count >= 2 else { return nil }
            bpm = UInt16(bytes[1])
        }

        return HeartRateMeasurement(
            bpm: bpm,
            sensorContactSupported: flags & HeartRateFlags.sensorContactSupported != 0,
            sensorContactDetected: flags & HeartRateFlags.sensorContactDetected != 0
        )
    }
}
