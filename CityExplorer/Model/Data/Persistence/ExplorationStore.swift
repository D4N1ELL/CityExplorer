import Foundation
import SwiftData

/// The one persistence container for the whole app (Singleton, FR-32, NFR-07).
///
/// The store lives in Application Support with iOS data protection, so it is
/// encrypted on disk and never leaves the device (NFR-10). The protection class
/// is "until first unlock", which still lets background tracking save tiles
/// while the phone is locked in a pocket.
final class ExplorationStore: Sendable {
    static let shared = ExplorationStore()

    let container: ModelContainer
    /// Shared repository; one actor serialises every write.
    let tileRepository: SwiftDataTileRepository
    let routeRepository: SwiftDataRouteRepository
    let storeURL: URL?

    private init() {
        let directory = URL.applicationSupportDirectory.appending(path: "Exploration", directoryHint: .isDirectory)
        let url = directory.appending(path: "exploration.store")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            container = try ModelContainer(for: TileRecord.self, RoutePointRecord.self, configurations: ModelConfiguration(url: url))
        } catch {
            // Never delete and recreate the store: that would lose discovered
            // tiles (NFR-07). Failing loudly keeps the data for a fix.
            fatalError("Could not open the exploration store at \(url.path()): \(error)")
        }
        storeURL = url
        tileRepository = SwiftDataTileRepository(modelContainer: container)
        routeRepository = SwiftDataRouteRepository(modelContainer: container)
        Self.applyProtection(in: directory)
    }

    /// An in-memory store for previews.
    init(inMemory: Bool) {
        precondition(inMemory, "Use ExplorationStore.shared for the on-disk store")
        do {
            container = try ModelContainer(for: TileRecord.self, RoutePointRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        } catch {
            fatalError("Could not create an in-memory store: \(error)")
        }
        storeURL = nil
        tileRepository = SwiftDataTileRepository(modelContainer: container)
        routeRepository = SwiftDataRouteRepository(modelContainer: container)
    }

    /// Size of the store files on disk, for Data and privacy (FR-32 screen).
    func storeSizeInBytes() -> Int64 {
        guard let storeURL else { return 0 }
        let directory = storeURL.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Removes every discovered tile and walked route (FR-32).
    func deleteAllData() async throws {
        try await tileRepository.deleteAll()
        try await routeRepository.deleteAll()
    }

    /// SQLite also writes -wal and -shm files; give them the same protection.
    private static func applyProtection(in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                                   ofItemAtPath: file.path())
        }
    }
}
