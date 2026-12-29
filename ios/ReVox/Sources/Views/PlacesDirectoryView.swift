import MapKit
import SwiftUI

/// Google Photos-style "Places" browser with an interactive Apple Map and clustered venue list.
public struct PlacesDirectoryView: View {
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var searchQuery: String = ""
    @State private var selectedPlaceId: String? = nil
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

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
                                    ZStack {
                                        Circle()
                                            .fill(selectedPlaceId == place.id ? Color.primary : Color.accentColor)
                                            .frame(width: 30, height: 30)
                                        Text("\(place.sessionCount)")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(selectedPlaceId == place.id ? Color(.systemBackground) : Color.white)
                                    }
                                    .shadow(radius: 3)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())
                } header: {
                    Text(L("places.map"))
                }
            }

            if filteredPlaces.isEmpty {
                ContentUnavailableView(
                    L("places.empty_title"),
                    systemImage: "map",
                    description: Text(L("places.empty_desc"))
                )
            } else {
                Section("\(L("tab.places")) (\(filteredPlaces.count))") {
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
                                    .foregroundStyle(selectedPlaceId == place.id ? Color.primary : Color.accentColor)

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
                                    Text("\(place.sessionCount) \(L("places.count_unit"))")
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
        .navigationTitle(L("tab.places"))
        .searchable(text: $searchQuery, prompt: L("places.search"))
    }
}

public struct PlaceRecordingsDetailView: View {
    let place: PlaceCluster
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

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
                        .tint(Color.accentColor)
                }
                .frame(height: 170)
                .listRowInsets(EdgeInsets())

                LabeledContent(L("places.location"), value: place.displayTitle)
                LabeledContent(L("places.coords"), value: String(format: "%.4f, %.4f", place.latitude, place.longitude))
                LabeledContent(L("places.recordings"), value: "\(matchingSessions.count)")
                LabeledContent(L("places.total_audio"), value: TimecodeFormatter.format(place.totalDuration))
            }

            Section("\(L("places.recordings_at")) \(place.placeName)") {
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
                                Text(ReVoxL10n.audioModeLabel(session.audioCaptureMode, language: uiLanguage))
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
