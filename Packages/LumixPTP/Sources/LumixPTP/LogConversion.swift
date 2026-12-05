import Foundation

/// Built-in conversion of camera log footage to a Rec.709 display image, generated as a 3D LUT.
///
/// Steps per colour: log curve → scene-linear → gamut matrix to Rec.709 primaries →
/// soft highlight roll-off → BT.709 transfer curve. 18 % grey lands at the Rec.709 code value
/// for 18 % grey (≈ 0.41), so exposure looks as it does on the camera's own Rec.709 view.
public enum LogProfile: String, CaseIterable, Sendable {
    case vLog
    case arriLogC3

    public var name: String {
        switch self {
        case .vLog: return "V-Log"
        case .arriLogC3: return "ARRI LogC3"
        }
    }

    /// The profile matching a Panasonic photo style code, if it is a log style.
    public init?(photoStyle: UInt32) {
        switch photoStyle {
        case 0x28: self = .vLog
        case 0x33: self = .arriLogC3
        default: return nil
        }
    }

    /// Log code value (0…1) to scene-linear reflectance.
    public func toLinear(_ x: Double) -> Double {
        switch self {
        case .vLog:
            // Panasonic V-Log (V-Log/V-Gamut reference manual).
            let b = 0.00873, c = 0.241514, d = 0.598206
            return x < 0.181 ? (x - 0.125) / 5.6 : pow(10, (x - d) / c) - b
        case .arriLogC3:
            // ARRI LogC3, EI 800.
            let cut = 0.010591, a = 5.555556, b = 0.052272, c = 0.247190, d = 0.385537, e = 5.367655, f = 0.092809
            return x > e * cut + f ? (pow(10, (x - d) / c) - b) / a : (x - f) / e
        }
    }

    /// Camera gamut (V-Gamut / ARRI Wide Gamut 3) to Rec.709 primaries, linear light.
    public var toRec709: [[Double]] {
        switch self {
        case .vLog:
            return [[1.806576, -0.695697, -0.110879],
                    [-0.170090, 1.305955, -0.135865],
                    [-0.025206, -0.154468, 1.179674]]
        case .arriLogC3:
            return [[1.617523, -0.537287, -0.080237],
                    [-0.070573, 1.334613, -0.264040],
                    [-0.021102, -0.226954, 1.248056]]
        }
    }

    /// Soft roll-off above `knee` so highlights compress towards white instead of clipping hard.
    static func rollOff(_ x: Double, knee: Double = 0.8) -> Double {
        guard x > knee else { return max(0, x) }
        return knee + (1 - knee) * (1 - exp(-(x - knee) / (1 - knee)))
    }

    /// ITU-R BT.709 transfer curve (scene-linear → video code value).
    static func bt709(_ l: Double) -> Double {
        l < 0.018 ? 4.5 * l : 1.099 * pow(l, 0.45) - 0.099
    }

    /// One colour through the whole conversion.
    public func convert(_ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
        let lin = [toLinear(rgb.0), toLinear(rgb.1), toLinear(rgb.2)]
        let m = toRec709
        let out = (0 ..< 3).map { row in
            let v = m[row][0] * lin[0] + m[row][1] * lin[1] + m[row][2] * lin[2]
            return min(1, max(0, Self.bt709(Self.rollOff(v))))
        }
        return (out[0], out[1], out[2])
    }

    /// The conversion as a 3D LUT (red fastest, as Core Image expects).
    public func rec709LUT(size: Int = 33) -> CubeLUT {
        var values: [Float] = []
        values.reserveCapacity(size * size * size * 4)
        let step = Double(size - 1)
        for b in 0 ..< size {
            for g in 0 ..< size {
                for r in 0 ..< size {
                    let o = convert((Double(r) / step, Double(g) / step, Double(b) / step))
                    values += [Float(o.0), Float(o.1), Float(o.2), 1]
                }
            }
        }
        return CubeLUT(size: size, values: values, title: "\(name) → Rec.709")
    }
}
