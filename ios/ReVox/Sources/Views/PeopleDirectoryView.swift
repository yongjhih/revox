import SwiftUI

public struct PeopleDirectoryView: View {
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @State private var searchQuery: String = ""
    @State private var renamingPerson: VoicePerson?
    @State private var draftName: String = ""

    private var filteredPeople: [VoicePerson] {
        VoicePersonRegistry.searchPeople(query: searchQuery, in: store.voicePeople)
    }

    public var body: some View {
        List {
            if filteredPeople.isEmpty {
                ContentUnavailableView(
                    "No Matching Voice Profiles",
                    systemImage: "person.2.slash",
                    description: Text(searchQuery.isEmpty ? "Record conversations with multiple speakers to automatically group voices across recordings." : "No people matched \"\(searchQuery)\".")
                )
            } else {
                Section("Cross-Recording Voice Profiles (\(filteredPeople.count))") {
                    ForEach(filteredPeople) { person in
                        NavigationLink {
                            PersonRecordingsDetailView(
                                person: person,
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                        } label: {
                            personRow(person)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                renamingPerson = person
                                draftName = person.name
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(.accentColor)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("People")
        .searchable(text: $searchQuery, prompt: "Search person, P1, 男聲, 女聲...")
        .alert("Rename Voice Profile", isPresented: Binding(
            get: { renamingPerson != nil },
            set: { if !$0 { renamingPerson = nil } }
        )) {
            TextField("Name (e.g. Alex)", text: $draftName)
            Button("Cancel", role: .cancel) { renamingPerson = nil }
            Button("Save") {
                if let person = renamingPerson {
                    store.renamePerson(personId: person.id, newName: draftName)
                }
                renamingPerson = nil
            }
        } message: {
            Text("This name updates across every recording where this voice appears.")
        }
    }

    private func personRow(_ person: VoicePerson) -> some View {
        HStack(spacing: 12) {
            Text(person.code)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(badgeColor(for: person.voiceEstimate), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(person.name)
                        .font(.headline)
                    Text(person.voiceEstimate.shortLabel)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeColor(for: person.voiceEstimate).opacity(0.16), in: Capsule())
                }
                HStack(spacing: 8) {
                    Text("\(person.sessionCount) 場錄音")
                    Text("·")
                    Text("~\(Int(person.meanPitchHz)) Hz")
                        .monospacedDigit()
                    Text("·")
                    Text("\(Int(person.totalSpeakingSeconds))s")
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func badgeColor(for estimate: VoiceGenderEstimate) -> Color {
        switch estimate {
        case .male: return Color(red: 0.17, green: 0.37, blue: 0.54)
        case .female: return Color(red: 0.72, green: 0.27, blue: 0.36)
        case .neutral: return Color(red: 0.35, green: 0.42, blue: 0.48)
        }
    }
}

public struct PersonRecordingsDetailView: View {
    let person: VoicePerson
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @State private var showRenameAlert = false
    @State private var draftName: String = ""

    private var livePerson: VoicePerson {
        store.voicePeople.first(where: { $0.id == person.id }) ?? person
    }

    private var matches: [PersonRecordingMatch] {
        VoicePersonRegistry.findRecordings(forPersonId: person.id, in: store.sessions)
    }

    public var body: some View {
        List {
            Section("Voiceprint Summary") {
                LabeledContent("Voice Estimate", value: livePerson.voiceEstimate.shortLabel)
                LabeledContent("Average Pitch", value: "~\(Int(livePerson.meanPitchHz)) Hz")
                LabeledContent("Appearances", value: "\(livePerson.sessionCount) recordings")
                LabeledContent("Total Speaking Time", value: TimecodeFormatter.format(livePerson.totalSpeakingSeconds))
            }

            Section("Recordings Featuring \(livePerson.name)") {
                ForEach(matches) { match in
                    if let session = store.sessions.first(where: { $0.id == match.sessionId }) {
                        NavigationLink {
                            SessionDetailView(
                                session: session,
                                recorder: recorder,
                                store: store,
                                passkeyManager: passkeyManager
                            )
                            .onAppear {
                                if !passkeyManager.isLocked(session) {
                                    recorder.seek(to: match.firstTimestamp, in: session)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    if match.isPasskeyProtected {
                                        Image(systemName: passkeyManager.isLocked(session) ? "lock.fill" : "lock.open.fill")
                                            .font(.caption)
                                            .foregroundStyle(.tint)
                                    }
                                    Text(match.sessionTitle)
                                        .font(.headline)
                                        .lineLimit(1)
                                }
                                HStack(spacing: 10) {
                                    Text("Speaker \(match.speakerId)")
                                        .foregroundStyle(.tint)
                                    Text("First spoke at \(TimecodeFormatter.format(match.firstTimestamp))")
                                        .monospacedDigit()
                                    Spacer()
                                    Text("\(Int(match.speakingSeconds))s")
                                        .monospacedDigit()
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(livePerson.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Rename") {
                    draftName = livePerson.name
                    showRenameAlert = true
                }
            }
        }
        .alert("Rename \(livePerson.name)", isPresented: $showRenameAlert) {
            TextField("Name (e.g. Alex)", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                store.renamePerson(personId: livePerson.id, newName: draftName)
            }
        } message: {
            Text("Updates this person's label across all recordings.")
        }
    }
}
