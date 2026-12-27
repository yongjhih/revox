import Foundation

/// Groups recordings by geographic proximity (~350m) or matching venue label,
/// turning ReVox's audio library into a Google Photos-style "Places" index alongside "People".
public enum PlaceRegistry {
    public static let clusterRadiusMeters: Double = 350.0

    public static func haversineDistanceMeters(
        lat1: Double,
        lon1: Double,
        lat2: Double,
        lon2: Double
    ) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0

        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(rLat1) * cos(rLat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return earthRadius * c
    }

    public static func clusterPlaces(from sessions: [RecordingSession]) -> [PlaceCluster] {
        struct MutableCluster {
            var id: String
            var placeName: String
            var locality: String
            var country: String?
            var latSum: Double
            var lonSum: Double
            var count: Int
            var sessionIds: [String]
            var totalDuration: Double
            var lastRecordedAt: Date

            var centroidLat: Double { latSum / Double(max(1, count)) }
            var centroidLon: Double { lonSum / Double(max(1, count)) }
        }

        var clusters: [MutableCluster] = []

        for session in sessions {
            guard let loc = session.location else { continue }
            let normalizedPlace = loc.placeName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            let hasValidCoords = abs(loc.latitude) > 0.0001 || abs(loc.longitude) > 0.0001
            var matchedIdx: Int? = nil
            for (idx, cluster) in clusters.enumerated() {
                let clusterHasCoords = abs(cluster.centroidLat) > 0.0001 || abs(cluster.centroidLon) > 0.0001
                let withinRadius = hasValidCoords && clusterHasCoords && haversineDistanceMeters(
                    lat1: cluster.centroidLat,
                    lon1: cluster.centroidLon,
                    lat2: loc.latitude,
                    lon2: loc.longitude
                ) <= clusterRadiusMeters
                let sameName = !normalizedPlace.isEmpty
                    && cluster.placeName.lowercased() == normalizedPlace
                    && cluster.locality.lowercased() == loc.locality.lowercased()
                if withinRadius || sameName {
                    matchedIdx = idx
                    break
                }
            }

            if let idx = matchedIdx {
                clusters[idx].latSum += loc.latitude
                clusters[idx].lonSum += loc.longitude
                clusters[idx].count += 1
                clusters[idx].sessionIds.append(session.id)
                clusters[idx].totalDuration += session.duration
                if session.createdAt > clusters[idx].lastRecordedAt {
                    clusters[idx].lastRecordedAt = session.createdAt
                }
            } else {
                let slug = makePlaceId(placeName: loc.placeName, locality: loc.locality, index: clusters.count + 1)
                clusters.append(
                    MutableCluster(
                        id: slug,
                        placeName: loc.placeName,
                        locality: loc.locality,
                        country: loc.country,
                        latSum: loc.latitude,
                        lonSum: loc.longitude,
                        count: 1,
                        sessionIds: [session.id],
                        totalDuration: session.duration,
                        lastRecordedAt: session.createdAt
                    )
                )
            }
        }

        return clusters
            .map { c in
                PlaceCluster(
                    id: c.id,
                    placeName: c.placeName,
                    locality: c.locality,
                    country: c.country,
                    latitude: c.centroidLat,
                    longitude: c.centroidLon,
                    sessionIds: c.sessionIds,
                    totalDuration: c.totalDuration,
                    lastRecordedAt: c.lastRecordedAt
                )
            }
            .sorted {
                if $0.sessionCount != $1.sessionCount {
                    return $0.sessionCount > $1.sessionCount
                }
                return $0.lastRecordedAt > $1.lastRecordedAt
            }
    }

    public static func searchPlaces(query: String, in places: [PlaceCluster]) -> [PlaceCluster] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return places }
        return places.filter { place in
            place.placeName.lowercased().contains(q)
                || place.locality.lowercased().contains(q)
                || (place.country?.lowercased().contains(q) ?? false)
                || place.id.lowercased().contains(q)
        }
    }

    public static func findRecordings(forPlaceId placeId: String, in sessions: [RecordingSession]) -> [RecordingSession] {
        let places = clusterPlaces(from: sessions)
        guard let cluster = places.first(where: { $0.id == placeId }) else { return [] }
        let idSet = Set(cluster.sessionIds)
        return sessions
            .filter { idSet.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private static func makePlaceId(placeName: String, locality: String, index: Int) -> String {
        let raw = "\(placeName)-\(locality)"
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9\\u4e00-\\u9fff]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return raw.isEmpty ? "place-\(index)" : "place-\(raw)"
    }
}
