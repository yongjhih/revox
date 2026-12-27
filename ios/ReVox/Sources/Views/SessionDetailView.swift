import SwiftUI

public struct SessionDetailView: View {
    let session: RecordingSession
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var store: RecordingStore
    @State private var searchQuery: String = ""
    @State private var filter: TimelineActivityFilter = .all
    @State private var showExportSheet: Bool = false

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

    private var filteredSegments: [TranscriptSegment] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = session.transcript.filter { seg in
            if let f = filter.activityKind, seg.kind != f { return false }
            if q.isEmpty { return true }
            return seg.text.lowercased().contains(q) || seg.speakerLabel.lowercased().contains(q)
        }
        return base
    }

    private var activePlaybackTime: Double {
        recorder.playingSessionId == session.id ? recorder.playbackTime : 0
    }

    private var isPlayingThisSession: Bool {
        recorder.playingSessionId == session.id && recorder.isPlaying
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header metadata
                HStack(spacing: 8) {
                    if session.isSample {
                        Text("Sample")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.secondary.opacity(0.16), in: Capsule())
                    }
                    Text(session.deviceName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(session.speechRatio * 100))% speech")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                // Visual Speech & Movement Seek Timeline
                ActivityTimelineView(
                    samples: session.activitySamples,
                    spikes: session.activitySpikes,
                    bookmarks: session.bookmarks,
                    duration: session.duration,
                    currentTime: activePlaybackTime,
                    isPlaying: isPlayingThisSession,
                    isLiveRecording: false,
                    filter: $filter,
                    skipSilence: $recorder.skipSilenceEnabled,
                    playbackRate: recorder.playbackRate,
                    onSeek: { t in recorder.seek(to: t, in: session) },
                    onTogglePlay: { recorder.loadAndTogglePlay(session: session) },
                    onPrevSpike: { recorder.jumpToPreviousActivity(in: session, kindFilter: filter.activityKind) },
                    onNextSpike: { recorder.jumpToNextActivity(in: session, kindFilter: filter.activityKind) },
                    onCycleRate: {
                        if let idx = rates.firstIndex(of: recorder.playbackRate) {
                            recorder.setPlaybackRate(rates[(idx + 1) % rates.count])
                        } else {
                            recorder.setPlaybackRate(1.0)
                        }
                    },
                    onBookmark: {
                        let t = activePlaybackTime
                        _ = store.addBookmark(
                            sessionId: session.id,
                            time: t,
                            note: "Marked at \(TimecodeFormatter.format(t, showTenths: true))"
                        )
                    }
                )

                // Detected Speech & Movement Spikes quick jump chips
                if !session.activitySpikes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Detected Activity Peaks")
                            .font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(session.activitySpikes) { spike in
                                    Button {
                                        recorder.seek(to: spike.startTime, in: session)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(spike.kind == .speech ? Color(red: 0.84, green: 0.23, blue: 0.18) : Color(red: 0.78, green: 0.48, blue: 0.10))
                                                .frame(width: 8, height: 8)
                                            Text(spike.label)
                                            Text(TimecodeFormatter.format(spike.startTime))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Synchronized Transcript Ledger
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Transcript")
                            .font(.headline)
                        Spacer()
                        Text("\(filteredSegments.count) lines")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if filteredSegments.isEmpty {
                        ContentUnavailableView(
                            "No Transcript Segments",
                            systemImage: "text.magnifyingglass",
                            description: Text(searchQuery.isEmpty ? "Record with on-device speech recognition enabled to see time-synced transcripts." : "No lines matched \"\(searchQuery)\".")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(filteredSegments) { segment in
                                transcriptRow(segment)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: "Search transcript or speaker")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showExportSheet = true
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showExportSheet) {
            NavigationStack {
                ScrollView {
                    Text(store.exportMarkdown(for: session))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Export Transcript")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showExportSheet = false }
                    }
                }
            }
        }
    }

    private func transcriptRow(_ segment: TranscriptSegment) -> some View {
        let isActive = activePlaybackTime >= segment.startTime && activePlaybackTime <= segment.endTime + 0.4
        let seamColor: Color = isActive
            ? .accentColor
            : (segment.kind == .ambientMotion ? Color(red: 0.78, green: 0.48, blue: 0.10) : Color(red: 0.84, green: 0.23, blue: 0.18))

        return HStack(alignment: .top, spacing: 12) {
            Button {
                recorder.seek(to: segment.startTime, in: session)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text(TimecodeFormatter.format(segment.startTime, showTenths: true))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .leading)

                    RoundedRectangle(cornerRadius: 2)
                        .fill(seamColor)
                        .frame(width: 4)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(segment.speakerLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                            Text(segment.kind.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(segment.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            Button {
                store.toggleSegmentBookmark(sessionId: session.id, segmentId: segment.id)
            } label: {
                Image(systemName: segment.isBookmarked ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(segment.isBookmarked ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(segment.isBookmarked ? "Remove bookmark" : "Bookmark segment")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
        )
    }
}
