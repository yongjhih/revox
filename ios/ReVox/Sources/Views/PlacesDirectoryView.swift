import MapKit
import SwiftUI

/// Google Photos-style "Places" browser with an interactive Apple Map and clustered venue list.
public struct PlacesDirectoryView: View {
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @State private var searchQuery: String = ""
    @State private var selectedPlaceId: String? = nil
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var allPlaces: [PlaceCluster] {
        PlaceRegistry.clusterPlaces(from: store.sessions)
    }

    private var filteredPlaces: [PlaceCluster] {
        PlaceRegistry.searchPlaces(query: searchQuery, in: allPlaces)
    }

    public var body: some View {
        List {
            if !filteredPlaces.isEmpty {
                Section {
                    Map(position: $cameraPosition) {
                        ForEach(filteredPlaces) { place in
                            let coord = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                            Annotation(place.placeName, coordinate: coord) {
                                Button {
                                    selectedPlaceId = place.id
                                    withAnimation {
                                        cameraPosition = .region(
                                            MKCoordinateRegion(
                                                center: coord,
                                                span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                                            )
                                        )
                                    }
                                } label: {
                                    VStack(spacing: 2) {
                                        ZStack {
                                            Circle()
                                                .fill(selectedPlaceId == place.id ? Color(red: 0.84, green: 0.23, blue: 0.18) : Color.accentColor)
                                                .frame(width: 30, height: 30)
                                            Text("\(place.sessionCount)")
                                                .font(.caption.weight(.bold).monospacedDigit())
                                                .foregroundStyle(.white)
                                        }
                                        .shadow(radius: 3)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())
                } header: {
                    Text("Recording Map")
                }
            }

            if filteredPlaces.isEmpty {
                ContentUnavailableView(
                    "No Geotagged Recordings",
                    systemImage: "map",
                    description: Text(searchQuery.isEmpty ? "Enable Location Tagging when recording to organize sessions by venue and city." : "No places matched \"\(searchQuery)\".")
                )
            } else {
                Section("Places (\(filteredPlaces.count))") {
                    ForEach(filteredPlaces) { place in
                        NavigationLink {
                            PlaceRecordingsDetailView(
                                place: place,
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(selectedPlaceId == place.id ? Color(red: 0.84, green: 0.23, blue: 0.18) : Color.accentColor)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(place.placeName)
                                        .font(.headline)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        if !place.locality.isEmpty {
                                            Text(place.locality)
                                        }
                                        if let country = place.country, !country.isEmpty {
                                            Text("· \(country)")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(place.sessionCount) 筆")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    Text(TimecodeFormatter.format(place.totalDuration))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Places")
        .searchable(text: $searchQuery, prompt: "Search city, district, or venue...")
    }
}

public struct PlaceRecordingsDetailView: View {
    let place: PlaceCluster
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    private var matchingSessions: [RecordingSession] {
        PlaceRegistry.findRecordings(forPlaceId: place.id, in: store.sessions)
    }

    public var body: some View {
        List {
            Section {
                let coord = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                Map(initialPosition: .region(
                    MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                    )
                )) {
                    Marker(place.placeName, coordinate: coord)
                        .tint(Color(red: 0.84, green: 0.23, blue: 0.18))
                }
                .frame(height: 170)
                .listRowInsets(EdgeInsets())

                LabeledContent("Location", value: place.displayTitle)
                LabeledContent("Coordinates", value: String(format: "%.4f, %.4f", place.latitude, place.longitude))
                LabeledContent("Recordings", value: "\(matchingSessions.count)")
                LabeledContent("Total Audio", value: TimecodeFormatter.format(place.totalDuration))
            }

            Section("Recordings at \(place.placeName)") {
                ForEach(matchingSessions) { session in
                    NavigationLink {
                        SessionDetailView(
                            session: session,
                            recorder: recorder,
                            store: store,
                            passkeyManager: passkeyManager
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if session.isPasskeyProtected {
                                    Image(systemName: passkeyManager.isLocked(session) ? "lock.fill" : "lock.open.fill")
                                        .font(.caption)
                                        .foregroundStyle(.tint)
                                }
                                Text(session.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                Spacer()
                                Text(TimecodeFormatter.format(session.duration))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 8) {
                                Text(session.participantSummary.conciseLabel)
                                Text("·")
                                Text(session.audioCaptureMode.title)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(place.placeName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
