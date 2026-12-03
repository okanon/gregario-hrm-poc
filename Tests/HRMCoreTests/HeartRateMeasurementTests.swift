// HeartRateMeasurementTests.swift

import Foundation
import Testing
@testable import HRMCore

@Suite("HeartRateMeasurement")
struct HeartRateMeasurementTests {

    // MARK: Encode

    @Test func encodeUInt8WithSensorContact() {
        let m = HeartRateMeasurement(bpm: 120)
        #expect(m.encode() == Data([0x06, 0x78]))
    }

    @Test func encodeUInt8WithoutSensorContact() {
        let m = HeartRateMeasurement(bpm: 60, sensorContactSupported: false, sensorContactDetected: false)
        #expect(m.encode() == Data([0x00, 0x3C]))
    }

    @Test func encodeUInt16WhenAbove255() {
        let m = HeartRateMeasurement(bpm: 300)
        // flags 0x07 = uint16 + contact supported + detected; 300 = 0x012C (little-endian)
        #expect(m.encode() == Data([0x07, 0x2C, 0x01]))
    }

    // MARK: Decode

    @Test func decodeUInt8() {
        let m = HeartRateMeasurement.decode(Data([0x06, 0x78]))
        #expect(m == HeartRateMeasurement(bpm: 120))
    }

    @Test func decodeUInt16() throws {
        let m = try #require(HeartRateMeasurement.decode(Data([0x01, 0x2C, 0x01])))
        #expect(m.bpm == 300)
        #expect(!m.sensorContactSupported)
        #expect(!m.sensorContactDetected)
    }

    @Test func decodeContactSupportedButNotDetected() throws {
        let m = try #require(HeartRateMeasurement.decode(Data([0x04, 0x50])))
        #expect(m.bpm == 80)
        #expect(m.sensorContactSupported)
        #expect(!m.sensorContactDetected)
    }

    @Test func decodeIgnoresRRIntervals() {
        // flags 0x16 = contact supported + detected + RR present; bpm 72; one RR = 0x0340
        let m = HeartRateMeasurement.decode(Data([0x16, 0x48, 0x40, 0x03]))
        #expect(m?.bpm == 72)
    }

    @Test func decodeIgnoresEnergyExpended() {
        // flags 0x0E = contact supported + detected + energy expended; bpm 90; energy 0x0010
        let m = HeartRateMeasurement.decode(Data([0x0E, 0x5A, 0x10, 0x00]))
        #expect(m?.bpm == 90)
    }

    @Test(arguments: [
        Data(),
        Data([0x06]),
        Data([0x07, 0x2C]),
    ])
    func decodeTooShortReturnsNil(data: Data) {
        #expect(HeartRateMeasurement.decode(data) == nil)
    }

    // MARK: Round trip

    @Test(arguments: [0, 1, 60, 120, 255, 256, 300, UInt16.max] as [UInt16])
    func roundTrip(bpm: UInt16) {
        let m = HeartRateMeasurement(bpm: bpm)
        #expect(HeartRateMeasurement.decode(m.encode()) == m)
    }
}
