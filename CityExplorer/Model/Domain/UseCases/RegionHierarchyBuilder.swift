import Foundation

/// All discovered tiles arranged as Country → City → District → Tile.
struct RegionHierarchy: Sendable, Hashable {
    /// Countries with their cities sorted by most recent visit (FR-23).
    var countries: [Country]
    /// Tiles whose region is still pending (for example, offline geocoding).
    var unresolvedTiles: [Tile]

    var allCities: [City] {
        countries.flatMap(\.cities).sorted { lastVisit(of: $0) > lastVisit(of: $1) }
    }

    func stats() -> StatsSummary {
        let pending = unresolvedTiles.map { $0.accept(StatsVisitor()) }.reduce(StatsSummary()) { $0.merged(with: $1) }
        return StatsSummary.total(of: countries).merged(with: pending)
    }

    func city(named name: String) -> City? {
        countries.lazy.flatMap(\.cities).first { $0.name == name }
    }

    private func lastVisit(of city: City) -> Date {
        city.accept(ExploredPercentageVisitor()).lastVisitedAt ?? .distantPast
    }
}

/// Groups tiles into the region hierarchy and attaches official areas from
/// boundaries (FR-22 to FR-24).
struct RegionHierarchyBuilder: Sendable {
    let grid: TriangleGrid

    init(grid: TriangleGrid) {
        self.grid = grid
    }

    func build(tiles: [TileSnapshot], boundaries: [Boundary]) -> RegionHierarchy {
        var unresolved: [Tile] = []
        // countryKey → cityName? → districtName? → tiles
        var tree: [String: (code: String?, name: String, cities: [String?: [String?: [Tile]]])] = [:]

        for snapshot in tiles {
            let tile = Tile(
                id: snapshot.id,
                firstDiscoveredAt: snapshot.firstDiscoveredAt,
                lastVisitedAt: snapshot.lastVisitedAt,
                areaKm2: grid.groundArea(of: snapshot.id) / 1_000_000
            )
            guard let region = snapshot.region else {
                unresolved.append(tile)
                continue
            }
            let countryName = region.countryName ?? region.countryCode ?? "Unknown"
            let key = region.countryCode ?? countryName
            tree[key, default: (region.countryCode, countryName, [:])].cities[region.cityName, default: [:]][region.districtName, default: []].append(tile)
        }

        let cityBoundaries = Dictionary(boundaries.filter { $0.kind == .city }.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let districtAreas = Dictionary(
            boundaries.filter { $0.kind == .district }.compactMap { district -> (String, Double)? in
                guard let parent = boundaries.first(where: { $0.id == district.parentID }) else { return nil }
                return ("\(parent.name)/\(district.name)", district.areaKm2)
            },
            uniquingKeysWith: { first, _ in first }
        )

        let countries = tree.values.map { entry in
            var cities: [City] = []
            var countryOther: [Tile] = []
            for (cityName, districtsByName) in entry.cities {
                guard let cityName else {
                    countryOther += districtsByName.values.flatMap(\.self)
                    continue
                }
                var districts: [District] = []
                var cityOther: [Tile] = []
                for (districtName, tiles) in districtsByName {
                    guard let districtName else {
                        cityOther += tiles
                        continue
                    }
                    districts.append(District(name: districtName, cityName: cityName,
                                              totalAreaKm2: districtAreas["\(cityName)/\(districtName)"], tiles: tiles))
                }
                districts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                cities.append(City(name: cityName, countryName: entry.name, totalAreaKm2: cityBoundaries[cityName]?.areaKm2,
                                   districts: districts, otherTiles: cityOther))
            }
            cities.sort { lastVisit($0) > lastVisit($1) }
            return Country(name: entry.name, code: entry.code, cities: cities, otherTiles: countryOther)
        }
        .sorted { lastVisit($0) > lastVisit($1) }

        return RegionHierarchy(countries: countries, unresolvedTiles: unresolved)
    }

    private func lastVisit(_ node: some RegionNode) -> Date {
        node.accept(ExploredPercentageVisitor()).lastVisitedAt ?? .distantPast
    }
}
