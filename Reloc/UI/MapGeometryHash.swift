import CoreLocation

/// Zero-allocation FNV-1a 64-bit coordinate geometry hashing used to diff map overlays and
/// waypoint pins across SwiftUI `updateUIView` passes without formatting strings.
enum MapGeometryHash {
    private static let fnvOffsetBasis: UInt64 = 14_695_981_039_346_656_037
    private static let fnvPrime: UInt64 = 1_099_511_628_211

    /// Returns `0` for empty polylines and a non-zero 64-bit signature otherwise.
    static func polylineSignature(for polyline: [CLLocationCoordinate2D]) -> UInt64 {
        guard !polyline.isEmpty else { return 0 }
        var hash = fnvOffsetBasis ^ UInt64(polyline.count)
        hash &*= fnvPrime
        let strideStep = max(1, polyline.count / 32)
        var idx = 0
        while idx < polyline.count {
            mixCoordinate(polyline[idx], into: &hash)
            idx += strideStep
        }
        if let last = polyline.last {
            mixCoordinate(last, into: &hash)
        }
        return hash == 0 ? 1 : hash
    }

    /// Returns `0` for empty waypoints and a non-zero 64-bit signature otherwise.
    static func waypointsSignature(for waypoints: [CLLocationCoordinate2D]) -> UInt64 {
        guard !waypoints.isEmpty else { return 0 }
        var hash = fnvOffsetBasis ^ UInt64(waypoints.count)
        hash &*= fnvPrime
        for wp in waypoints {
            mixCoordinate(wp, into: &hash)
        }
        return hash == 0 ? 1 : hash
    }

    @inline(__always)
    private static func mixCoordinate(_ coord: CLLocationCoordinate2D, into hash: inout UInt64) {
        let latBits = Int64((coord.latitude * 1e5).rounded())
        let lonBits = Int64((coord.longitude * 1e5).rounded())
        hash = (hash ^ UInt64(bitPattern: latBits)) &* fnvPrime
        hash = (hash ^ UInt64(bitPattern: lonBits)) &* fnvPrime
    }
}
