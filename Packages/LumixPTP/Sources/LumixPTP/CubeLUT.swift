import Foundation

/// A 3D colour lookup table in the Adobe/Resolve ".cube" format.
///
/// `values` holds RGBA floats with red varying fastest, then green, then blue: exactly the
/// layout Core Image's `CIColorCube` filters expect, so it can be passed through as is.
public struct CubeLUT: Equatable, Sendable {
    public let title: String?
    public let size: Int
    public let values: [Float]

    public enum ParseError: Error, CustomStringConvertible, Equatable {
        case missingSize
        case unsupportedSize(Int)
        case only1D
        case wrongValueCount(expected: Int, found: Int)
        case badLine(Int)

        public var description: String {
            switch self {
            case .missingSize: return "Keine LUT_3D_SIZE-Angabe gefunden."
            case .unsupportedSize(let n): return "LUT-Größe \(n) wird nicht unterstützt (2–128)."
            case .only1D: return "1D-LUTs werden nicht unterstützt, nur 3D-LUTs."
            case .wrongValueCount(let e, let f): return "Die LUT hat \(f) statt \(e) Farbwerte."
            case .badLine(let n): return "Zeile \(n) ist kein gültiger Farbwert."
            }
        }
    }

    public init(size: Int, values: [Float], title: String? = nil) {
        self.size = size
        self.values = values
        self.title = title
    }

    /// Parses ".cube" text. Values outside DOMAIN_MIN/DOMAIN_MAX are rescaled to 0…1.
    public init(parsing text: String) throws {
        var size: Int?
        var title: String?
        var domainMin: [Float] = [0, 0, 0]
        var domainMax: [Float] = [1, 1, 1]
        var rgb: [Float] = []

        for (index, rawLine) in text.split(whereSeparator: \.isNewline).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let keyword = parts.first else { continue }
            switch keyword.uppercased() {
            case "TITLE":
                title = line.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
            case "LUT_3D_SIZE":
                guard parts.count > 1, let n = Int(parts[1]) else { throw ParseError.missingSize }
                guard (2 ... 128).contains(n) else { throw ParseError.unsupportedSize(n) }
                size = n
            case "LUT_1D_SIZE":
                throw ParseError.only1D
            case "DOMAIN_MIN":
                domainMin = parts.dropFirst().compactMap { Float($0) }
            case "DOMAIN_MAX":
                domainMax = parts.dropFirst().compactMap { Float($0) }
            case "LUT_3D_INPUT_RANGE", "LUT_1D_INPUT_RANGE":
                continue
            default:
                let numbers = parts.compactMap { Float($0) }
                guard numbers.count == 3, parts.count == 3 else {
                    // Unknown keywords (e.g. vendor extensions) are ignored; bad data lines are not.
                    if Float(keyword) != nil { throw ParseError.badLine(index + 1) }
                    continue
                }
                rgb.append(contentsOf: numbers)
            }
        }

        guard let size else { throw ParseError.missingSize }
        let expected = size * size * size
        guard rgb.count == expected * 3 else {
            throw ParseError.wrongValueCount(expected: expected, found: rgb.count / 3)
        }
        let lo = domainMin.count == 3 ? domainMin : [0, 0, 0]
        let hi = domainMax.count == 3 ? domainMax : [1, 1, 1]
        var rgba = [Float](repeating: 1, count: expected * 4)
        for i in 0 ..< expected {
            for c in 0 ..< 3 {
                let range = hi[c] - lo[c]
                let v = range > 0 ? (rgb[i * 3 + c] - lo[c]) / range : rgb[i * 3 + c]
                rgba[i * 4 + c] = Swift.min(1, Swift.max(0, v))
            }
        }
        self.init(size: size, values: rgba, title: title)
    }

    /// The table as `Data` for `CIColorCube…`'s `inputCubeData`.
    public var data: Data { values.withUnsafeBufferPointer { Data(buffer: $0) } }

    /// A LUT that leaves colours unchanged (for tests and as a reference).
    public static func identity(size: Int) -> CubeLUT {
        var values: [Float] = []
        values.reserveCapacity(size * size * size * 4)
        let step = Float(size - 1)
        for b in 0 ..< size {
            for g in 0 ..< size {
                for r in 0 ..< size {
                    values += [Float(r) / step, Float(g) / step, Float(b) / step, 1]
                }
            }
        }
        return CubeLUT(size: size, values: values, title: "Identity")
    }
}
