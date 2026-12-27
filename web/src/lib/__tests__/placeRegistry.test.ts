import { describe, expect, it } from "vitest"

import {
  buildOpenStreetMapUrl,
  clusterPlaces,
  findRecordingsByPlace,
  formatLocationLabel,
  haversineDistanceMeters,
  searchPlaces,
} from "@/lib/placeRegistry"
import { SAMPLE_SESSIONS } from "@/lib/sampleSessions"

describe("placeRegistry", () => {
  it("clusters nearby recordings in SAMPLE_SESSIONS into Taipei places", () => {
    const places = clusterPlaces(SAMPLE_SESSIONS)
    expect(places.length).toBe(2)
    // Xinyi District Office has 2 nearby recordings (~40m apart)
    expect(places[0].placeName).toBe("Xinyi District Office")
    expect(places[0].sessionIds.length).toBe(2)
    expect(places[1].placeName).toBe("Yongkang Cafe")
    expect(places[1].sessionIds.length).toBe(1)
  })

  it("computes accurate haversine distance and finds recordings by place query", () => {
    const dist = haversineDistanceMeters(25.0339, 121.5645, 25.0341, 121.5642)
    expect(dist).toBeGreaterThan(20)
    expect(dist).toBeLessThan(80)

    const places = clusterPlaces(SAMPLE_SESSIONS)
    expect(searchPlaces("yongkang", places).length).toBe(1)
    expect(searchPlaces("taipei", places).length).toBe(2)

    const found = findRecordingsByPlace("Xinyi", SAMPLE_SESSIONS)
    expect(found.place?.placeName).toBe("Xinyi District Office")
    expect(found.recordings.length).toBe(2)

    expect(formatLocationLabel(SAMPLE_SESSIONS[0].location)).toBe(
      "Xinyi District Office · Taipei"
    )
    expect(buildOpenStreetMapUrl(25.0339, 121.5645)).toContain(
      "openstreetmap.org"
    )
  })
})
