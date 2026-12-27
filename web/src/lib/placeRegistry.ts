import type {
  PlaceCluster,
  RecordingLocation,
  RecordingSession,
} from "@/types/revox"

export const PLACE_CLUSTER_RADIUS_METERS = 350

export function haversineDistanceMeters(
  lat1: number,
  lon1: number,
  lat2: number,
  lon2: number
): number {
  const earthRadius = 6_371_000
  const dLat = ((lat2 - lat1) * Math.PI) / 180
  const dLon = ((lon2 - lon1) * Math.PI) / 180
  const rLat1 = (lat1 * Math.PI) / 180
  const rLat2 = (lat2 * Math.PI) / 180

  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(rLat1) *
      Math.cos(rLat2) *
      Math.sin(dLon / 2) *
      Math.sin(dLon / 2)
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)))
  return earthRadius * c
}

export function formatLocationLabel(
  location?: RecordingLocation | null
): string {
  if (!location) return ""
  const place = location.placeName.trim()
  const locality = location.locality.trim()
  if (
    place &&
    locality &&
    !place.toLowerCase().includes(locality.toLowerCase())
  ) {
    return `${place} · ${locality}`
  }
  return (
    place ||
    locality ||
    `${location.latitude.toFixed(4)}, ${location.longitude.toFixed(4)}`
  )
}

function makePlaceId(placeName: string, locality: string, idx: number): string {
  const slug = `${placeName}-${locality}`
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff]+/g, "-")
    .replace(/^-+|-+$/g, "")
  return slug ? `place-${slug}` : `place-${idx}`
}

export function clusterPlaces(sessions: RecordingSession[]): PlaceCluster[] {
  interface MutableCluster {
    id: string
    placeName: string
    locality: string
    country?: string | null
    latSum: number
    lonSum: number
    count: number
    sessionIds: string[]
    totalDuration: number
    lastRecordedAt: string
  }

  const clusters: MutableCluster[] = []

  for (const session of sessions) {
    const loc = session.location
    if (!loc) continue
    const normPlace = loc.placeName.trim().toLowerCase()
    const normLocality = loc.locality.trim().toLowerCase()

    const hasValidCoords =
      Math.abs(loc.latitude) > 0.0001 || Math.abs(loc.longitude) > 0.0001
    let matchIdx = -1
    for (let i = 0; i < clusters.length; i += 1) {
      const c = clusters[i]
      const cLat = c.latSum / c.count
      const cLon = c.lonSum / c.count
      const clusterHasCoords =
        Math.abs(cLat) > 0.0001 || Math.abs(cLon) > 0.0001
      const withinRadius =
        hasValidCoords &&
        clusterHasCoords &&
        haversineDistanceMeters(cLat, cLon, loc.latitude, loc.longitude) <=
          PLACE_CLUSTER_RADIUS_METERS
      const sameName =
        Boolean(normPlace) &&
        c.placeName.trim().toLowerCase() === normPlace &&
        c.locality.trim().toLowerCase() === normLocality
      if (withinRadius || sameName) {
        matchIdx = i
        break
      }
    }

    if (matchIdx >= 0) {
      const target = clusters[matchIdx]
      target.latSum += loc.latitude
      target.lonSum += loc.longitude
      target.count += 1
      target.sessionIds.push(session.id)
      target.totalDuration += session.duration
      if (session.createdAt > target.lastRecordedAt) {
        target.lastRecordedAt = session.createdAt
      }
    } else {
      clusters.push({
        id: makePlaceId(loc.placeName, loc.locality, clusters.length + 1),
        placeName: loc.placeName,
        locality: loc.locality,
        country: loc.country ?? null,
        latSum: loc.latitude,
        lonSum: loc.longitude,
        count: 1,
        sessionIds: [session.id],
        totalDuration: session.duration,
        lastRecordedAt: session.createdAt,
      })
    }
  }

  return clusters
    .map((c) => ({
      id: c.id,
      placeName: c.placeName,
      locality: c.locality,
      country: c.country ?? null,
      latitude: Number((c.latSum / c.count).toFixed(5)),
      longitude: Number((c.lonSum / c.count).toFixed(5)),
      sessionIds: c.sessionIds,
      totalDuration: Number(c.totalDuration.toFixed(1)),
      lastRecordedAt: c.lastRecordedAt,
    }))
    .sort((a, b) => {
      if (a.sessionIds.length !== b.sessionIds.length) {
        return b.sessionIds.length - a.sessionIds.length
      }
      return b.lastRecordedAt.localeCompare(a.lastRecordedAt)
    })
}

export function searchPlaces(
  query: string,
  places: PlaceCluster[]
): PlaceCluster[] {
  const q = query.trim().toLowerCase()
  if (!q) return places
  return places.filter(
    (p) =>
      p.placeName.toLowerCase().includes(q) ||
      p.locality.toLowerCase().includes(q) ||
      (p.country ?? "").toLowerCase().includes(q) ||
      p.id.toLowerCase().includes(q)
  )
}

export function findRecordingsByPlace(
  placeQueryOrId: string,
  sessions: RecordingSession[]
): { place: PlaceCluster | null; recordings: RecordingSession[] } {
  const places = clusterPlaces(sessions)
  const q = placeQueryOrId.trim().toLowerCase()
  const matched =
    places.find((p) => p.id.toLowerCase() === q) ??
    searchPlaces(placeQueryOrId, places)[0] ??
    null
  if (!matched) {
    return { place: null, recordings: [] }
  }
  const idSet = new Set(matched.sessionIds)
  return {
    place: matched,
    recordings: sessions.filter((s) => idSet.has(s.id)),
  }
}

export function buildOpenStreetMapUrl(lat: number, lon: number): string {
  return `https://www.openstreetmap.org/?mlat=${lat.toFixed(5)}&mlon=${lon.toFixed(5)}#map=16/${lat.toFixed(5)}/${lon.toFixed(5)}`
}

export async function captureBrowserLocation(): Promise<RecordingLocation | null> {
  if (typeof navigator === "undefined" || !navigator.geolocation) {
    return null
  }
  return new Promise((resolve) => {
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const lat = Number(pos.coords.latitude.toFixed(5))
        const lon = Number(pos.coords.longitude.toFixed(5))
        resolve({
          latitude: lat,
          longitude: lon,
          placeName: `Pinned Spot (${lat.toFixed(3)}, ${lon.toFixed(3)})`,
          locality: "Current Location",
          country: null,
          capturedAt: new Date().toISOString(),
        })
      },
      () => resolve(null),
      { enableHighAccuracy: false, timeout: 4500, maximumAge: 60_000 }
    )
  })
}
