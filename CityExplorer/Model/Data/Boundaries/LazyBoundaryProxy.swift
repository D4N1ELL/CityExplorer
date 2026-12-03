import Foundation

/// Loads boundaries the first time something asks for them, then keeps them
/// in memory (Proxy, FR-25). Parsing happens on this actor, off the main thread.
actor LazyBoundaryProxy: BoundaryProviding {
    private let load: @Sendable () throws -> [Boundary]
    private var loaded: [Boundary]?

    init(load: @escaping @Sendable () throws -> [Boundary] = { try GeoJSONBoundaryLoader.loadBundled() }) {
        self.load = load
    }

    func boundaries() async throws -> [Boundary] {
        if let loaded { return loaded }
        let result = try load()
        loaded = result
        return result
    }

    var isLoaded: Bool { loaded != nil }
}
