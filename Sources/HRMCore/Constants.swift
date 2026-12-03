// Constants.swift
// Bluetooth SIG identifiers and shared default values.

import CoreBluetooth
import Foundation

/// Standard Bluetooth SIG UUIDs.
public enum BLEUUID {
    /// Heart Rate Service
    public static let heartRateService = CBUUID(string: "180D")
    /// Heart Rate Measurement (notify)
    public static let heartRateMeasurement = CBUUID(string: "2A37")
    /// Body Sensor Location (read)
    public static let bodySensorLocation = CBUUID(string: "2A38")

    /// Services that a heart rate monitor does not normally have, but a bike computer
    /// or fitness device that re-broadcasts heart rate may. A source exposing any of
    /// these (in its advertisement or GATT) is treated as "not an HRM" and skipped.
    public static let nonHRMHintServices: Set<CBUUID> = [
        CBUUID(string: "1816"), // Cycling Speed and Cadence
        CBUUID(string: "1818"), // Cycling Power
        CBUUID(string: "1819"), // Location and Navigation
        CBUUID(string: "1826"), // Fitness Machine
    ]
}

/// Flag bits of the Heart Rate Measurement characteristic (0x2A37).
public enum HeartRateFlags {
    /// bit0: 0 = HR value is uint8, 1 = HR value is uint16
    public static let valueFormatUInt16: UInt8 = 0x01
    /// bit1: sensor contact detected
    public static let sensorContactDetected: UInt8 = 0x02
    /// bit2: sensor contact feature supported
    public static let sensorContactSupported: UInt8 = 0x04
    /// bit3: energy expended field present
    public static let energyExpendedPresent: UInt8 = 0x08
    /// bit4: RR-interval field(s) present
    public static let rrIntervalPresent: UInt8 = 0x10
}

/// Values of the Body Sensor Location characteristic (0x2A38).
public enum BodySensorLocation: UInt8 {
    case other = 0x00
    case chest = 0x01
    case wrist = 0x02
    case finger = 0x03
    case hand = 0x04
    case earLobe = 0x05
    case foot = 0x06
}

/// Defaults shared by all tools.
public enum CoreDefaults {
    /// Advertised local name shown on the bike computer.
    public static let deviceName = "Gregario HRM"
    /// Notification interval towards the bike computer, in seconds.
    public static let notifyInterval: TimeInterval = 1.0
    /// Ear lobe is the closest match for AirPods.
    public static let sensorLocation: BodySensorLocation = .earLobe
    /// Log every N notifications (the first one is always logged).
    public static let logEveryNNotifications = 10
    /// Give up a connection attempt to the source after this many seconds.
    public static let connectTimeout: TimeInterval = 10
    /// Wait before scanning again after the source is lost, in seconds.
    public static let rescanDelay: TimeInterval = 1
    /// While parked on a device without Heart Rate Service, re-check this often.
    public static let parkRecheckInterval: TimeInterval = 10
    /// After giving up on a device, do not try it again for this many seconds.
    public static let noServiceCooldown: TimeInterval = 60
    /// Devices seen only via the background "overflow" advertisement must be at least
    /// this strong (dBm) to be tried. The rider's iPhone is close to the relay on a bike.
    public static let nearbyRSSIThreshold = -55
    /// While parked, release the device if its signal drops below this (dBm).
    /// Lower than nearbyRSSIThreshold to avoid flapping.
    public static let releaseRSSIThreshold = -65
    /// While streaming, read the source's RSSI at most this often, in seconds.
    public static let rssiReadInterval: TimeInterval = 5
    /// Stop relaying when no data arrives from the source for this many seconds.
    public static let staleTimeout: TimeInterval = 5
}
