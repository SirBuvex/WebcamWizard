import Foundation

// MARK: - Little-endian helpers

struct ByteWriter {
    private(set) var data = Data()

    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func bytes(_ d: Data) { data.append(d) }
}

public struct ByteReader {
    public let data: Data

    public init(_ data: Data) { self.data = Data(data) } // re-base indices to 0

    public func u16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    public func u32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }

    /// Reads a 2- or 4-byte value as UInt32.
    public func value(at offset: Int, size: Int) -> UInt32? {
        switch size {
        case 2: return u16(at: offset).map(UInt32.init)
        case 4: return u32(at: offset)
        default: return nil
        }
    }
}

// MARK: - PTP containers (USB container layout)

public enum PTPContainerType: UInt16 {
    case command = 1, data = 2, response = 3, event = 4
}

public struct PTPCommand: Equatable, Sendable {
    public var code: UInt16
    public var params: [UInt32]
    public var transactionID: UInt32

    public init(code: UInt16, params: [UInt32] = [], transactionID: UInt32 = 0) {
        precondition(params.count <= 5, "PTP allows at most 5 parameters")
        self.code = code
        self.params = params
        self.transactionID = transactionID
    }

    /// Encodes as USB PTP command container: length, type, code, transaction ID, params.
    public func encoded() -> Data {
        var w = ByteWriter()
        w.u32(UInt32(12 + 4 * params.count))
        w.u16(PTPContainerType.command.rawValue)
        w.u16(code)
        w.u32(transactionID)
        params.forEach { w.u32($0) }
        return w.data
    }
}

public struct PTPResponse: Equatable, Sendable {
    public var code: UInt16
    public var transactionID: UInt32
    public var params: [UInt32]

    public var isOK: Bool { code == PTPResponseCode.ok }

    /// Parses a USB PTP response container. Returns nil for malformed data.
    public init?(data: Data) {
        let r = ByteReader(data)
        guard let length = r.u32(at: 0), length >= 12, data.count >= 12,
              let type = r.u16(at: 4), type == PTPContainerType.response.rawValue,
              let code = r.u16(at: 6), let tid = r.u32(at: 8) else { return nil }
        let end = min(Int(length), data.count)
        var params: [UInt32] = []
        var off = 12
        while off + 4 <= end, params.count < 5 {
            params.append(r.u32(at: off)!)
            off += 4
        }
        self.code = code
        self.transactionID = tid
        self.params = params
    }

    public init(code: UInt16, transactionID: UInt32 = 0, params: [UInt32] = []) {
        self.code = code
        self.transactionID = transactionID
        self.params = params
    }
}

public enum PTPResponseCode {
    public static let ok: UInt16 = 0x2001
    public static let generalError: UInt16 = 0x2002
    public static let operationNotSupported: UInt16 = 0x2005
    public static let deviceBusy: UInt16 = 0x2019

    public static func describe(_ code: UInt16) -> String {
        switch code {
        case ok: return "OK"
        case generalError: return "GeneralError"
        case operationNotSupported: return "OperationNotSupported"
        case deviceBusy: return "DeviceBusy"
        default: return String(format: "0x%04X", code)
        }
    }
}

public struct PTPError: Error, CustomStringConvertible {
    public let operation: UInt16
    public let responseCode: UInt16?
    public let underlying: Error?

    public var description: String {
        let op = String(format: "0x%04X", operation)
        if let rc = responseCode { return "PTP \(op) → \(PTPResponseCode.describe(rc))" }
        if let u = underlying as? LumixCameraError { return u.description }
        if let u = underlying { return "PTP \(op) failed: \(u.localizedDescription)" }
        return "PTP \(op) failed"
    }
}
