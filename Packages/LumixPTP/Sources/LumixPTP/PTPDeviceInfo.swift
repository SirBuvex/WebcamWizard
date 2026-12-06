import Foundation

/// Standard PTP operation codes used besides the Panasonic vendor operations.
public enum PTPOp {
    public static let getDeviceInfo: UInt16 = 0x1001
}

/// Parsed answer of PTP GetDeviceInfo (0x1001), PTP 1.0 spec section 5.5.1.
///
/// The serial number is deliberately not kept (privacy: the camera report must not contain it).
/// Every field is optional: parsing stops at the first field that does not fit, and the fields
/// read so far stay available.
public struct PTPDeviceInfo: Equatable, Sendable {
    public var standardVersion: UInt16?
    public var vendorExtensionID: UInt32?
    public var vendorExtensionVersion: UInt16?
    public var vendorExtensionDesc: String?
    public var functionalMode: UInt16?
    public var operations: [UInt16]?
    public var events: [UInt16]?
    public var deviceProperties: [UInt16]?
    public var captureFormats: [UInt16]?
    public var imageFormats: [UInt16]?
    public var manufacturer: String?
    public var model: String?
    public var deviceVersion: String?
    /// True when the data contained a (non-empty) serial number. Its value is never stored.
    public var hasSerialNumber = false
    /// True when every field up to and including the serial number was read.
    public var complete = false
    /// Number of payload bytes that can be shown safely: everything before the serial number
    /// (or before the point where parsing stopped). Never includes serial number bytes.
    public var safePrefixLength = 0
    /// Where parsing stopped, if it did not complete.
    public var failure: String?

    public init() {}
}

extension PTPDeviceInfo {
    /// Most elements a PTP array may claim before it is treated as corrupt.
    static let maxArrayCount = 4096

    /// Parses the data phase of GetDeviceInfo. Also accepts the data with a 12-byte USB
    /// container header in front (type 2, code 0x1001), which some transports leave in place.
    /// Never traps: every read is bounds-checked.
    public static func parse(_ raw: Data) -> PTPDeviceInfo {
        let data = stripContainerHeader(Data(raw))
        var info = PTPDeviceInfo()
        var cursor = Cursor(data: data)

        func fail(_ field: String) -> PTPDeviceInfo {
            info.failure = "\(field) bei Byte \(cursor.offset) unvollständig (\(data.count) Bytes gesamt)"
            info.safePrefixLength = cursor.offset
            return info
        }

        guard let std = cursor.u16() else { return fail("StandardVersion") }
        info.standardVersion = std
        guard let extID = cursor.u32() else { return fail("VendorExtensionID") }
        info.vendorExtensionID = extID
        guard let extVer = cursor.u16() else { return fail("VendorExtensionVersion") }
        info.vendorExtensionVersion = extVer
        guard let desc = cursor.string() else { return fail("VendorExtensionDesc") }
        info.vendorExtensionDesc = desc
        guard let mode = cursor.u16() else { return fail("FunctionalMode") }
        info.functionalMode = mode
        guard let ops = cursor.u16Array() else { return fail("OperationsSupported") }
        info.operations = ops
        guard let events = cursor.u16Array() else { return fail("EventsSupported") }
        info.events = events
        guard let props = cursor.u16Array() else { return fail("DevicePropertiesSupported") }
        info.deviceProperties = props
        guard let capture = cursor.u16Array() else { return fail("CaptureFormats") }
        info.captureFormats = capture
        guard let image = cursor.u16Array() else { return fail("ImageFormats") }
        info.imageFormats = image
        guard let manufacturer = cursor.string() else { return fail("Manufacturer") }
        info.manufacturer = manufacturer
        guard let model = cursor.string() else { return fail("Model") }
        info.model = model
        guard let version = cursor.string() else { return fail("DeviceVersion") }
        info.deviceVersion = version
        // Everything from here on is the serial number: never part of the safe prefix.
        info.safePrefixLength = cursor.offset
        guard let serial = cursor.string() else {
            info.failure = "SerialNumber bei Byte \(cursor.offset) unvollständig (\(data.count) Bytes gesamt)"
            return info
        }
        info.hasSerialNumber = !serial.isEmpty
        info.complete = true
        return info
    }

    /// Removes a USB container header (length, type 2 = data, code 0x1001, transaction ID) if present.
    static func stripContainerHeader(_ data: Data) -> Data {
        let r = ByteReader(data)
        guard data.count >= 12, let length = r.u32(at: 0), Int(length) == data.count,
              r.u16(at: 4) == PTPContainerType.data.rawValue, r.u16(at: 6) == PTPOp.getDeviceInfo else { return data }
        return Data(data.dropFirst(12))
    }

    /// Sequential little-endian reader over PTP data types.
    struct Cursor {
        let reader: ByteReader
        var offset = 0

        init(data: Data) { reader = ByteReader(data) }

        var remaining: Int { reader.data.count - offset }

        mutating func u16() -> UInt16? {
            guard let v = reader.u16(at: offset) else { return nil }
            offset += 2
            return v
        }

        mutating func u32() -> UInt32? {
            guard let v = reader.u32(at: offset) else { return nil }
            offset += 4
            return v
        }

        /// PTP array of UINT16: u32 count, then the elements. Rejects counts that do not fit.
        mutating func u16Array() -> [UInt16]? {
            guard let count = reader.u32(at: offset), count <= UInt32(PTPDeviceInfo.maxArrayCount),
                  Int(count) * 2 <= remaining - 4 else { return nil }
            offset += 4
            var result: [UInt16] = []
            result.reserveCapacity(Int(count))
            for _ in 0 ..< Int(count) {
                guard let v = u16() else { return nil }
                result.append(v)
            }
            return result
        }

        /// PTP string: u8 number of UTF-16 code units including the terminating null, then the
        /// code units. 0 = empty string. Undecodable characters become U+FFFD.
        mutating func string() -> String? {
            guard offset < reader.data.count else { return nil }
            let count = Int(reader.data[offset])
            guard count * 2 <= remaining - 1 else { return nil }
            offset += 1
            var units: [UInt16] = []
            units.reserveCapacity(count)
            for _ in 0 ..< count {
                guard let u = u16() else { return nil }
                units.append(u)
            }
            while units.last == 0 { units.removeLast() }
            return String(decoding: units, as: UTF16.self)
        }
    }
}
