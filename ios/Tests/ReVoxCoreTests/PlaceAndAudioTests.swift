import Foundation
import XCTest
@testable import ReVoxCore

final class PlaceAndAudioTests: XCTestCase {
    func testClustersNearbyRecordingsIntoSamePlace() {
        let s1 = RecordingSession(
            id: "rec-1",
            title: "Morning Sync",
            duration: 120,
            audioCaptureMode: .voiceIsolation,
            channelCount: 1,
            location: RecordingLocation(
                latitude: 25.0339,
                longitude: 121.5645,
                placeName: "Xinyi Office",
                locality: "Taipei",
                country: "Taiwan"
            ),
            activitySamples: [],
            transcript: []
        )

        // ~40 meters away from s1 -> should cluster together
        let s2 = RecordingSession(
            id: "rec-2",
            title: "Evening Check",
            duration: 90,
            audioCaptureMode: .spatialAudio,
            channelCount: 2,
            location: RecordingLocation(
                latitude: 25.0341,
                longitude: 121.5642,
                placeName: "Xinyi Office",
                locality: "Taipei",
                country: "Taiwan"
            ),
            activitySamples: [],
            transcript: []
        )

        // ~3.5 km away -> distinct place cluster
        let s3 = RecordingSession(
            id: "rec-3",
            title: "Cafe Interview",
            duration: 180,
            audioCaptureMode: .standard,
            channelCount: 1,
            location: RecordingLocation(
                latitude: 25.0329,
                longitude: 121.5297,
                placeName: "Yongkang Cafe",
                locality: "Da'an",
                country: "Taiwan"
            ),
            activitySamples: [],
            transcript: []
        )

        let places = PlaceRegistry.clusterPlaces(from: [s1, s2, s3])
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(places[0].sessionCount, 2)
        XCTAssertEqual(places[0].totalDuration, 210, accuracy: 0.1)
        XCTAssertEqual(places[1].placeName, "Yongkang Cafe")

        let matched = PlaceRegistry.findRecordings(forPlaceId: places[0].id, in: [s1, s2, s3])
        XCTAssertEqual(Set(matched.map(\.id)), Set(["rec-1", "rec-2"]))

        let searched = PlaceRegistry.searchPlaces(query: "yongkang", in: places)
        XCTAssertEqual(searched.count, 1)
        XCTAssertEqual(searched[0].locality, "Da'an")
    }

    func testAudioModesAndBackwardCompatibleDecoding() throws {
        XCTAssertEqual(AudioCaptureMode.voiceIsolation.title, "Voice Focus")
        XCTAssertEqual(AudioCaptureMode.spatialAudio.title, "Spatial Audio")
        XCTAssertEqual(PlaybackEnhancementMode.spatialStage.title, "Spatial 3D")

        // Decode legacy JSON without location/audioCaptureMode/channelCount
        let legacyJSON = """
        {
          "id": "legacy-1",
          "title": "Legacy Note",
          "createdAt": "2026-12-20T08:00:00Z",
          "duration": 45.0,
          "localeIdentifier": "zh-TW",
          "isSample": false,
          "deviceName": "iPhone",
          "sourceKind": "mic",
          "isPasskeyProtected": false,
          "speakers": [],
          "activitySamples": [],
          "transcript": [],
          "bookmarks": []
        }
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(RecordingSession.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.audioCaptureMode, .standard)
        XCTAssertEqual(decoded.channelCount, 1)
        XCTAssertNil(decoded.location)
    }
}
