import Foundation

/// Surface temperature in °C. Every material follows the air at its own pace; tools and warm
/// objects heat it locally.
struct TemperatureMap {
    private(set) var value: [Float]
    init(count: Int, air: Float) { value = .init(repeating: air, count: count) }

    mutating func heat(_ i: Int, _ degrees: Float) { value[i] = min(90, value[i] + degrees) }

    /// - Parameter response: per-cell material response, 1/s.
    mutating func relax(to air: Float, response: [Float], dt: Float) {
        value.withUnsafeMutableBufferPointer { v in
            response.withUnsafeBufferPointer { r in
                for i in 0..<v.count {
                    // Tool heat leaves quickly; the last degrees take their time.
                    let k = r[i] * (v[i] > 6 ? 12 : 2)
                    v[i] += (air - v[i]) * min(1, k * dt)
                }
            }
        }
    }
    subscript(i: Int) -> Float { value[i] }
}
