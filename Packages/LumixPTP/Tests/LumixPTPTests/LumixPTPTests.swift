import XCTest
@testable import LumixPTP

final class PTPContainerTests: XCTestCase {
    func testCommandEncoding() {
        let cmd = PTPCommand(code: 0x9412, params: [0x0D00_0010], transactionID: 7)
        XCTAssertEqual([UInt8](cmd.encoded()), [
            0x10, 0, 0, 0, // length 16
            0x01, 0x00, // type command
            0x12, 0x94, // code
            0x07, 0, 0, 0, // tid
            0x10, 0x00, 0x00, 0x0D, // param
        ])
    }

    func testResponseParsing() {
        let data = Data([0x10, 0, 0, 0, 0x03, 0x00, 0x01, 0x20, 0x05, 0, 0, 0, 0xAA, 0xBB, 0, 0])
        let r = PTPResponse(data: data)
        XCTAssertEqual(r?.code, PTPResponseCode.ok)
        XCTAssertEqual(r?.transactionID, 5)
        XCTAssertEqual(r?.params, [0xBBAA])
        XCTAssertTrue(r?.isOK ?? false)
    }

    func testResponseRejectsWrongType() {
        let data = Data([0x0C, 0, 0, 0, 0x02, 0x00, 0x01, 0x20, 0, 0, 0, 0])
        XCTAssertNil(PTPResponse(data: data))
    }
}

final class PanasonicCodecTests: XCTestCase {
    func testGetProperty() {
        // propcode 0x02000021, size 4, value 800
        let data = Data([0x21, 0, 0, 0x02, 4, 0, 0, 0, 0x20, 0x03, 0, 0])
        XCTAssertEqual(PanasonicCodec.parseGetProperty(data), 800)
    }

    func testListProperty() {
        // header: propcode, headerWords=2 → values start at 2*4+8 = 16
        var bytes: [UInt8] = [0x20, 0, 0, 0x02, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        bytes += [0x90, 0x01, 0, 0] // current 400
        bytes += [3, 0, 0, 0] // count
        bytes += [0xC8, 0, 0, 0, 0x90, 0x01, 0, 0, 0x20, 0x03, 0, 0] // 200, 400, 800
        let d = PanasonicCodec.parseListProperty(Data(bytes), valueSize: 4)
        XCTAssertEqual(d, PropertyDescriptor(current: 400, allowed: [200, 400, 800]))
    }

    func testListPropertyRejectsTruncated() {
        let bytes: [UInt8] = [0x20, 0, 0, 0x02, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x90, 0x01, 0, 0, 9, 0, 0, 0]
        XCTAssertNil(PanasonicCodec.parseListProperty(Data(bytes), valueSize: 4))
    }

    func testSetPropertyEncoding() {
        XCTAssertEqual([UInt8](PanasonicCodec.encodeSetProperty(code: 0x0200_0061, value: 0x8003, size: 2)),
                       [0x61, 0, 0, 0x02, 2, 0, 0, 0, 0x03, 0x80])
        XCTAssertEqual([UInt8](PanasonicCodec.encodeSetProperty(code: 0x0200_0021, value: 1600, size: 4)),
                       [0x21, 0, 0, 0x02, 4, 0, 0, 0, 0x40, 0x06, 0, 0])
    }

    func testLiveViewSizes() {
        // Example layout documented in libgphoto2 for the G9.
        let bytes: [UInt8] = [
            0x12, 0x00, 0x80, 0x0D, 0x1C, 0, 0, 0, 0x03, 0x00, 0x08, 0x00,
            0xE0, 0x01, 0x80, 0x02, 0x20, 0x00, 0x1E, 0x00,
            0xD0, 0x02, 0xC0, 0x03, 0x5E, 0x01, 0x1E, 0x00,
            0xC0, 0x03, 0x00, 0x05, 0xBC, 0x02, 0x1E, 0x00,
        ]
        let sizes = PanasonicCodec.parseLiveViewSizes(Data(bytes))
        XCTAssertEqual(sizes.map(\.description), ["640×480 @30", "960×720 @30", "1280×960 @30"])
        let roundTrip = PanasonicCodec.encodeLiveViewSize(sizes[2])
        XCTAssertEqual([UInt8](roundTrip), [0x11, 0x00, 0x80, 0x0D, 8, 0, 0, 0, 0xC0, 0x03, 0x00, 0x05, 0xBC, 0x02, 0x1E, 0x00])
    }

    func testCurrentLiveViewSize() {
        // Captured from a DC-GH7 right after connecting: 320×240, x=0, 30 Hz.
        let bytes: [UInt8] = [0x11, 0x00, 0x80, 0x0D, 0x08, 0, 0, 0, 0xF0, 0x00, 0x40, 0x01, 0x00, 0x00, 0x1E, 0x00]
        XCTAssertEqual(PanasonicCodec.parseCurrentLiveViewSize(Data(bytes)),
                       LiveViewSize(width: 320, height: 240, x: 0, frequency: 30))
    }

    func testExtractJPEG() {
        let jpeg: [UInt8] = [0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9]
        let framed = Data([0x00, 0x11, 0x22] + jpeg + [0x00, 0x00])
        XCTAssertEqual(PanasonicCodec.extractJPEG(framed), Data(jpeg))
        XCTAssertNil(PanasonicCodec.extractJPEG(Data([0, 1, 2, 3, 4])))
    }

    func testExtractJPEGFromSliceAndWithoutEndMarker() {
        let jpeg: [UInt8] = [0xFF, 0xD8, 0x01, 0xFF, 0xD9]
        let whole = Data([0xAA, 0xBB, 0x00, 0x11] + jpeg + [0x00])
        // A slice whose indices do not start at 0.
        let slice = whole[2...]
        XCTAssertEqual(PanasonicCodec.extractJPEG(slice), Data(jpeg))
        // Without an end marker everything from the start marker is returned.
        let open: [UInt8] = [0x00, 0xFF, 0xD8, 0x05, 0x06]
        XCTAssertEqual(PanasonicCodec.extractJPEG(Data(open)), Data([0xFF, 0xD8, 0x05, 0x06]))
        // The last end marker wins (an embedded thumbnail ends earlier).
        let nested: [UInt8] = [0xFF, 0xD8, 0xFF, 0xD9, 0x07, 0xFF, 0xD9, 0x00]
        XCTAssertEqual(PanasonicCodec.extractJPEG(Data(nested)), Data(nested.prefix(7)))
    }

    func testFormatting() {
        XCTAssertEqual(LumixSetting.shutter.format(125_000), "1/125")
        XCTAssertEqual(LumixSetting.shutter.format(0x8000_0000 | 2000), "2\"")
        XCTAssertEqual(LumixSetting.aperture.format(28), "f/2.8")
        XCTAssertEqual(LumixSetting.exposureCompensation.format(0x8002), "−⅔ EV")
        XCTAssertEqual(LumixSetting.exposureCompensation.format(3), "+1 EV")
        XCTAssertEqual(LumixSetting.exposureCompensation.format(4), "+1⅓ EV")
        XCTAssertEqual(LumixSetting.exposureCompensation.format(0), "±0 EV")
        XCTAssertEqual(LumixSetting.whiteBalance.format(0x0002), "Auto")
        XCTAssertEqual(LumixSetting.iso.format(0xFFFF_FFFF), "Auto")
        XCTAssertEqual(LumixSetting.iso.format(0x1000_0032), "L.50")
        XCTAssertEqual(LumixSetting.shutterAngle.format(18000), "180°")
        XCTAssertEqual(LumixSetting.photoStyle.format(0x33), "ARRI LogC3")
        XCTAssertEqual(LumixSetting.photoStyle.format(0x31), "Real Time LUT")
        XCTAssertEqual(LumixSetting.photoStyle.format(0x7F), "Stil 0x7F")
        XCTAssertEqual(LumixSetting.shutterAngle.format(1100), "11°")
        XCTAssertEqual(LumixSetting.shutterAngle.format(35500), "355°")
    }
}

/// Fake transport to check LumixCamera's request/retry logic without hardware.
final class FakeTransport: PTPTransport, @unchecked Sendable {
    var sent: [PTPCommand] = []
    var replies: [(Data, UInt16)]

    init(replies: [(Data, UInt16)]) { self.replies = replies }

    func send(_ command: PTPCommand, outData: Data?) async throws -> (data: Data, response: PTPResponse) {
        sent.append(command)
        let (data, code) = replies.removeFirst()
        return (data, PTPResponse(code: code))
    }
}

final class LumixCameraTests: XCTestCase {
    func testLiveViewFrameRetriesWhenBusy() async throws {
        let jpeg = Data([0xFF, 0xD8, 0x42, 0xFF, 0xD9])
        let t = FakeTransport(replies: [(Data(), PTPResponseCode.deviceBusy), (Data([9, 9]) + jpeg, PTPResponseCode.ok)])
        let cam = LumixCamera(transport: t)
        let frame = try await cam.liveViewFrame()
        XCTAssertEqual(frame, jpeg)
        XCTAssertEqual(t.sent.map(\.code), [0x9706, 0x9706])
    }

    func testSetSendsParamCode() async throws {
        let t = FakeTransport(replies: [(Data(), PTPResponseCode.ok)])
        try await LumixCamera(transport: t).set(.iso, to: 800)
        XCTAssertEqual(t.sent.first?.code, PanasonicOp.setProperty)
        XCTAssertEqual(t.sent.first?.params, [0x0200_0021])
    }

    func testErrorResponseThrows() async {
        let t = FakeTransport(replies: [(Data(), PTPResponseCode.operationNotSupported)])
        do {
            try await LumixCamera(transport: t).startLiveView()
            XCTFail("expected error")
        } catch let e as PTPError {
            XCTAssertEqual(e.responseCode, PTPResponseCode.operationNotSupported)
        } catch { XCTFail("\(error)") }
    }
}

final class ShutterAngleTests: XCTestCase {
    func testAngleListFromGH7() {
        // Shutter angle (0x02000034) as the DC-GH7 reports it in creative video mode with angle
        // display: 2-byte values in 1/100 degree (here a shortened list).
        var bytes: [UInt8] = [0x34, 0, 0, 0x02, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        bytes += [0x50, 0x46] // current 18000
        bytes += [3, 0, 0, 0] // count
        bytes += [0x28, 0x23, 0x50, 0x46, 0x30, 0x75] // 9000, 18000, 30000
        let d = PanasonicCodec.parseListProperty(Data(bytes), valueSize: 2)
        XCTAssertEqual(d, PropertyDescriptor(current: 18000, allowed: [9000, 18000, 30000]))
        XCTAssertEqual(LumixSetting.shutterAngle.valueSize, 2)
        XCTAssertEqual(LumixSetting.shutterAngle.writeCode, 0x0200_0034)
    }
}

final class CubeLUTTests: XCTestCase {
    private func cube(size: Int, header: String = "") -> String {
        var lines = ["# test", "TITLE \"Test LUT\"", "LUT_3D_SIZE \(size)", header]
        let step = Float(size - 1)
        for b in 0 ..< size { for g in 0 ..< size { for r in 0 ..< size {
            lines.append("\(Float(r) / step) \(Float(g) / step) \(Float(b) / step)")
        } } }
        return lines.joined(separator: "\n")
    }

    func testParsesIdentityInCoreImageOrder() throws {
        let lut = try CubeLUT(parsing: cube(size: 3))
        XCTAssertEqual(lut.size, 3)
        XCTAssertEqual(lut.title, "Test LUT")
        XCTAssertEqual(lut, CubeLUT(size: 3, values: CubeLUT.identity(size: 3).values, title: "Test LUT"))
        // red varies fastest: second entry is r = 0.5, g = 0, b = 0
        XCTAssertEqual(Array(lut.values[4 ..< 8]), [0.5, 0, 0, 1])
        XCTAssertEqual(lut.data.count, 3 * 3 * 3 * 4 * MemoryLayout<Float>.size)
    }

    func testDomainIsRescaled() throws {
        let text = "LUT_3D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2\n0 0 0\n2 0 0\n0 2 0\n2 2 0\n0 0 2\n2 0 2\n0 2 2\n2 2 2"
        let lut = try CubeLUT(parsing: text)
        XCTAssertEqual(lut, CubeLUT(size: 2, values: CubeLUT.identity(size: 2).values))
    }

    func testErrors() {
        XCTAssertThrowsError(try CubeLUT(parsing: "0 0 0")) { XCTAssertEqual($0 as? CubeLUT.ParseError, .missingSize) }
        XCTAssertThrowsError(try CubeLUT(parsing: "LUT_1D_SIZE 4")) { XCTAssertEqual($0 as? CubeLUT.ParseError, .only1D) }
        XCTAssertThrowsError(try CubeLUT(parsing: "LUT_3D_SIZE 2\n0 0 0")) {
            XCTAssertEqual($0 as? CubeLUT.ParseError, .wrongValueCount(expected: 8, found: 1))
        }
        XCTAssertThrowsError(try CubeLUT(parsing: "LUT_3D_SIZE 2\n0 0")) { XCTAssertEqual($0 as? CubeLUT.ParseError, .badLine(2)) }
    }
}

final class LogConversionTests: XCTestCase {
    func testMiddleGreyMapsToRec709Grey() {
        // 18 % grey in Rec.709 is code value ≈ 0.409.
        let rec709Grey = 1.099 * pow(0.18, 0.45) - 0.099
        for (profile, logGrey) in [(LogProfile.vLog, 0.4233), (LogProfile.arriLogC3, 0.3910)] {
            XCTAssertEqual(profile.toLinear(logGrey), 0.18, accuracy: 0.002, "\(profile)")
            let out = profile.convert((logGrey, logGrey, logGrey))
            // Neutral grey stays neutral and lands on Rec.709 grey (matrix rows sum to 1).
            XCTAssertEqual(out.0, rec709Grey, accuracy: 0.01, "\(profile)")
            XCTAssertEqual(out.0, out.1, accuracy: 0.005)
            XCTAssertEqual(out.1, out.2, accuracy: 0.005)
        }
    }

    func testLUTShapeAndRange() {
        let lut = LogProfile.vLog.rec709LUT(size: 9)
        XCTAssertEqual(lut.size, 9)
        XCTAssertEqual(lut.values.count, 9 * 9 * 9 * 4)
        XCTAssertTrue(lut.values.allSatisfy { $0 >= 0 && $0 <= 1 })
        // Log black (code 0) is black, log white goes to (near) white thanks to the roll-off.
        XCTAssertEqual(lut.values[0], 0, accuracy: 0.001)
        XCTAssertGreaterThan(lut.values[lut.values.count - 4], 0.95)
    }

    func testPhotoStyleMapping() {
        XCTAssertEqual(LogProfile(photoStyle: 0x28), .vLog)
        XCTAssertEqual(LogProfile(photoStyle: 0x33), .arriLogC3)
        XCTAssertNil(LogProfile(photoStyle: 0x00))
    }
}

final class DisplayAidTests: XCTestCase {
    func testAFAreaAsReportedByGH7() {
        // Captured after moving the AF area to the upper left: x 159, y 212, 318 × 425.
        let bytes: [UInt8] = [0xD1, 0x01, 0x00, 0x02, 0x0C, 0, 0, 0, 0x9F, 0x00, 0xD4, 0x00, 0x3E, 0x01, 0xA9, 0x01, 1, 0, 0, 0]
        XCTAssertEqual(PanasonicCodec.parseAFArea(Data(bytes)), AFArea(x: 159, y: 212, width: 318, height: 425))
    }

    func testZebraAndPeakingLabels() {
        XCTAssertEqual(LumixSetting.zebra.format(3), "Zebra 1+2")
        XCTAssertEqual(LumixSetting.zebra.writeCode, 0x0200_00E7)
        XCTAssertEqual(LumixSetting.focusPeaking.format(1), "An")
    }
}

final class RecCtrlTests: XCTestCase {
    func testAFAreaMovePayload() {
        // As sent to a DC-GH7 that then reported x 800, y 500.
        let data = PanasonicCodec.encodeRecCtrl(PanasonicOp.afAreaStart, payload: PanasonicCodec.encodePosition(x: 800, y: 500))
        XCTAssertEqual([UInt8](data), [0xA1, 0x00, 0x00, 0x03, 4, 0, 0, 0, 0x20, 0x03, 0xF4, 0x01])
        XCTAssertEqual([UInt8](PanasonicCodec.encodeRecCtrl(PanasonicOp.afAreaReset)), [0xA3, 0x00, 0x00, 0x03, 0, 0, 0, 0])
    }

    func testMoveSendsStartThenEnd() async throws {
        let t = FakeTransport(replies: [(Data(), PTPResponseCode.ok), (Data(), PTPResponseCode.ok)])
        try await LumixCamera(transport: t).moveAFArea(x: 1200, y: -5)
        XCTAssertEqual(t.sent.map(\.code), [0x9416, 0x9416])
        XCTAssertEqual(t.sent.map(\.params), [[PanasonicOp.afAreaStart], [PanasonicOp.afAreaEnd]])
    }
}

final class DeviceInfoTests: XCTestCase {
    /// Builds a GetDeviceInfo payload as a camera would send it.
    private func deviceInfoBytes(serial: String = "XY1234567") -> (data: Data, serialOffset: Int) {
        var w = ByteWriter()
        func str(_ s: String) {
            guard !s.isEmpty else { w.bytes(Data([0])); return }
            let units = Array(s.utf16) + [0]
            w.bytes(Data([UInt8(units.count)]))
            units.forEach { w.u16($0) }
        }
        func arr(_ a: [UInt16]) { w.u32(UInt32(a.count)); a.forEach { w.u16($0) } }
        w.u16(100)              // StandardVersion
        w.u32(0x1C)             // VendorExtensionID (Panasonic)
        w.u16(100)              // VendorExtensionVersion
        str("panasonic.co.jp: 1.0")
        w.u16(0)                // FunctionalMode
        arr([0x1001, 0x1002, 0x9412, 0x9706])
        arr([0x4002, 0xC108])
        arr([0x5001])
        arr([])
        arr([0x3801])
        str("Panasonic")
        str("DC-GH7")
        str("1.4")
        let serialOffset = w.data.count
        str(serial)
        return (w.data, serialOffset)
    }

    func testParsesAllFields() {
        let (data, serialOffset) = deviceInfoBytes()
        let info = PTPDeviceInfo.parse(data)
        XCTAssertTrue(info.complete)
        XCTAssertNil(info.failure)
        XCTAssertEqual(info.standardVersion, 100)
        XCTAssertEqual(info.vendorExtensionID, 0x1C)
        XCTAssertEqual(info.vendorExtensionDesc, "panasonic.co.jp: 1.0")
        XCTAssertEqual(info.operations, [0x1001, 0x1002, 0x9412, 0x9706])
        XCTAssertEqual(info.events, [0x4002, 0xC108])
        XCTAssertEqual(info.deviceProperties, [0x5001])
        XCTAssertEqual(info.captureFormats, [])
        XCTAssertEqual(info.imageFormats, [0x3801])
        XCTAssertEqual(info.manufacturer, "Panasonic")
        XCTAssertEqual(info.model, "DC-GH7")
        XCTAssertEqual(info.deviceVersion, "1.4")
        XCTAssertTrue(info.hasSerialNumber)
        XCTAssertEqual(info.safePrefixLength, serialOffset)
    }

    func testSerialNumberNeverInSafePrefixOrReport() {
        let serial = "SECRET42"
        let (data, _) = deviceInfoBytes(serial: serial)
        let info = PTPDeviceInfo.parse(data)
        let safe = data.prefix(info.safePrefixLength)
        let serialBytes = Data(Array(serial.utf16).flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        XCTAssertNil(safe.range(of: serialBytes))
        let text = LumixCamera.describe(info, dataCount: data.count).joined(separator: "\n")
        XCTAssertFalse(text.contains(serial))
    }

    func testAcceptsContainerHeader() {
        let (payload, _) = deviceInfoBytes()
        var w = ByteWriter()
        w.u32(UInt32(payload.count + 12))
        w.u16(PTPContainerType.data.rawValue)
        w.u16(0x1001)
        w.u32(1)
        w.bytes(payload)
        XCTAssertEqual(PTPDeviceInfo.parse(w.data).model, "DC-GH7")
    }

    func testTruncatedDataKeepsWhatWasRead() {
        let (data, _) = deviceInfoBytes()
        // Every truncation must parse without trapping and never claim completeness early.
        for n in 0 ..< data.count {
            let info = PTPDeviceInfo.parse(data.prefix(n))
            XCTAssertLessThanOrEqual(info.safePrefixLength, n)
            if info.complete { XCTFail("complete at \(n) bytes") }
        }
        let cut = PTPDeviceInfo.parse(data.prefix(30))
        XCTAssertEqual(cut.vendorExtensionID, 0x1C)
        XCTAssertNil(cut.model)
        XCTAssertNotNil(cut.failure)
    }

    func testRejectsHugeArrayCount() {
        var w = ByteWriter()
        w.u16(100); w.u32(0x1C); w.u16(100)
        w.bytes(Data([0]))      // empty description
        w.u16(0)
        w.u32(0xFFFF_FFFF)      // absurd operation count
        w.u16(0x1001)
        let info = PTPDeviceInfo.parse(w.data)
        XCTAssertNil(info.operations)
        XCTAssertFalse(info.complete)
        XCTAssertNotNil(info.failure)
    }

    func testRandomGarbageDoesNotTrap() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0 ..< 500 {
            let bytes = (0 ..< Int.random(in: 0 ..< 200, using: &rng)).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }
            let info = PTPDeviceInfo.parse(Data(bytes))
            XCTAssertLessThanOrEqual(info.safePrefixLength, bytes.count)
        }
    }

    func testFrameSampleKeepsOnlyHeader() {
        let header = Data((0 ..< 40).map { UInt8($0) })
        let jpeg = Data([0xFF, 0xD8, 0x11, 0x22, 0x33, 0xFF, 0xD9])
        let sample = LiveFrameSample(data: header + jpeg + Data([0, 0]), responseCode: PTPResponseCode.ok)
        XCTAssertEqual(sample.jpegOffset, 40)
        XCTAssertEqual(sample.jpegBytes, 7)
        XCTAssertEqual(sample.header, header)
        XCTAssertEqual(sample.totalBytes, 49)

        let noJPEG = LiveFrameSample(data: Data(repeating: 1, count: 2000), responseCode: PTPResponseCode.ok)
        XCTAssertNil(noJPEG.jpegOffset)
        XCTAssertEqual(noJPEG.header.count, LiveFrameSample.headerLimit)
    }

    func testHeaderKeepsAllBytesBeforeJPEGUpToLimit() {
        // 308 bytes header (as on the GH7): kept completely, nothing from FF D8 on.
        let gh7 = Self.gh7Frame(jpegLength: 100)
        let s = LiveFrameSample(data: gh7, responseCode: PTPResponseCode.ok)
        XCTAssertEqual(s.jpegOffset, 308)
        XCTAssertEqual(s.header.count, 308)
        XCTAssertNil(s.header.firstRange(of: Data([0xFF, 0xD8])))

        // JPEG later than the limit: capped at 1024, still never reaching the JPEG.
        let late = Data(repeating: 0x11, count: 3000) + Data([0xFF, 0xD8, 1, 2, 0xFF, 0xD9])
        let l = LiveFrameSample(data: late, responseCode: PTPResponseCode.ok)
        XCTAssertEqual(l.header.count, 1024)
        XCTAssertEqual(l.jpegOffset, 3000)

        // Every JPEG position: the header ends exactly before it (or at the limit).
        for start in 0 ..< 1100 where start % 37 == 0 {
            let d = Data(repeating: 0x22, count: start) + Data([0xFF, 0xD8, 9, 9, 0xFF, 0xD9])
            let x = LiveFrameSample(data: d, responseCode: PTPResponseCode.ok)
            XCTAssertEqual(x.header.count, min(start, LiveFrameSample.headerLimit))
            XCTAssertNil(x.header.firstRange(of: Data([0xFF, 0xD8])))
        }
    }

    /// GH7-like frame: tags [tag][length][01 00 01 00][value], header padded to 308 bytes, then the JPEG.
    static func gh7Frame(jpegLength: Int) -> Data {
        var w = ByteWriter()
        func tag(_ t: UInt32, _ value: Data) {
            w.u32(t); w.u32(UInt32(value.count)); w.bytes(Data([1, 0, 1, 0])); w.bytes(value)
        }
        func u32(_ v: UInt32) -> Data { var x = ByteWriter(); x.u32(v); return x.data }
        tag(0x1700_0000, u32(7))
        tag(0x1700_0001, u32(308))
        tag(0x1700_0002, u32(UInt32(jpegLength + 12)))
        tag(0x1700_0003, Data(repeating: 0x05, count: 0x50))
        var header = w.data
        header.append(Data(repeating: 0, count: 308 - header.count))
        var jpeg = Data([0xFF, 0xD8])
        jpeg.append(Data(repeating: 0x42, count: jpegLength - 4))
        jpeg.append(Data([0xFF, 0xD9]))
        return header + jpeg + Data(repeating: 0, count: 12)
    }

    func testParsesGH7HeaderTags() throws {
        let s = LiveFrameSample(data: Self.gh7Frame(jpegLength: 1000), responseCode: PTPResponseCode.ok)
        let parsed = try XCTUnwrap(LiveFrameSample.parseTags(s.header))
        XCTAssertEqual(parsed.layout, .attributesThenValue)
        XCTAssertEqual(parsed.tags.map(\.tag), [0x1700_0000, 0x1700_0001, 0x1700_0002, 0x1700_0003])
        XCTAssertEqual(parsed.tags[1].number, 308)
        XCTAssertEqual(parsed.tags[2].number, 1012)
        XCTAssertEqual(parsed.tags[3].value.count, 0x50)
        XCTAssertEqual(parsed.tags[0].attributes, Data([1, 0, 1, 0]))
    }

    func testTagParserGivesUpOnGarbage() {
        XCTAssertNil(LiveFrameSample.parseTags(Data()))
        XCTAssertNil(LiveFrameSample.parseTags(Data(repeating: 0, count: 64)))
        var w = ByteWriter()
        w.u32(0x1700_0000); w.u32(0xFFFF_FF00) // absurd length
        w.bytes(Data(repeating: 1, count: 40))
        XCTAssertNil(LiveFrameSample.parseTags(w.data))
        var rng = SystemRandomNumberGenerator()
        for _ in 0 ..< 300 {
            let bytes = (0 ..< Int.random(in: 0 ..< 300, using: &rng)).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }
            if let p = LiveFrameSample.parseTags(Data(bytes)) { XCTAssertLessThanOrEqual(p.end, bytes.count) }
        }
    }

    func testReportFileName() {
        let report = CameraReport(createdAt: Date(timeIntervalSince1970: 0), model: "DC-GH7 / X", text: "")
        XCTAssertTrue(report.suggestedFileName.hasPrefix("Kamera-Bericht-DC-GH7---X-"))
        XCTAssertTrue(report.suggestedFileName.hasSuffix(".txt"))
    }
}

/// Answers by opcode, records everything sent.
final class ScriptedTransport: PTPTransport, @unchecked Sendable {
    var sent: [PTPCommand] = []
    let answer: (PTPCommand) -> (Data, UInt16)

    init(_ answer: @escaping (PTPCommand) -> (Data, UInt16)) { self.answer = answer }

    func send(_ command: PTPCommand, outData: Data?) async throws -> (data: Data, response: PTPResponse) {
        sent.append(command)
        let (data, code) = answer(command)
        return (data, PTPResponse(code: code))
    }
}

final class CameraReportTests: XCTestCase {
    func testReportSummaryAndReadOnly() async {
        let frame = DeviceInfoTests.gh7Frame(jpegLength: 500)
        let t = ScriptedTransport { cmd in
            switch cmd.code {
            case PanasonicOp.listProperty where cmd.params.first == LumixSetting.zebra.readCode:
                return (Data(), PTPResponseCode.operationNotSupported)
            case PanasonicOp.liveviewImage: return (frame, PTPResponseCode.ok)
            default: return (Data(), PTPResponseCode.ok)
            }
        }
        let camera = LumixCamera(transport: t)
        let report = await camera.makeReport(CameraReportContext(appName: "Test", appVersion: "1", cameraName: "DC-GH7",
                                                                 liveFrames: .temporaryLiveView))
        let text = report.text
        XCTAssertTrue(text.contains("== Unterstützung (getestet) =="))
        XCTAssertTrue(text.contains("Panasonic meldet Herstellerbefehle nicht in GetDeviceInfo"))
        XCTAssertTrue(text.contains("✓ 0x9706 Live-Bild: OK, 3/3"))
        XCTAssertTrue(text.contains("✓ 0x9414 Live-View-Größen: OK"))
        // The failure is listed before the successes, and the summary comes before the details.
        let fail = text.range(of: "✗ 0x9108 Zebras (Liste): OperationNotSupported")
        let firstOK = text.range(of: "✓ ")
        let details = text.range(of: "== GetDeviceInfo (0x1001) ==")
        XCTAssertNotNil(fail)
        if let fail, let firstOK, let details {
            XCTAssertLessThan(fail.lowerBound, firstOK.lowerBound)
            XCTAssertLessThan(firstOK.lowerBound, details.lowerBound)
        }
        XCTAssertTrue(text.contains("Kamera meldet JPEG ab Byte 308, Länge 512; gefunden (FFD8…FFD9): ab Byte 308, Länge 500"))
        // No picture bytes: the JPEG filler 0x42 never appears as a hex run, no FF D8 in any dump.
        XCTAssertFalse(text.contains("ff d8"))
        XCTAssertFalse(text.contains("42 42 42 42"))
        // Read-only: no set property, set size, AF or rec control.
        let writes: Set<UInt16> = [PanasonicOp.setProperty, PanasonicOp.setLiveViewParameters,
                                   PanasonicOp.recCtrlAFAE, PanasonicOp.recCtrlWithData]
        XCTAssertTrue(t.sent.allSatisfy { !writes.contains($0.code) })
        // Live view started and stopped again.
        XCTAssertEqual(t.sent.filter { $0.code == PanasonicOp.liveview }.map(\.params), [[PanasonicOp.liveviewStart], [PanasonicOp.liveviewStop]])
    }
}
