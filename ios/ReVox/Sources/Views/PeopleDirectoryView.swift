import PhotosUI
import SwiftUI
import UIKit

// MARK: - Reusable Speaker Avatar View (Photo > Emoji / SF Symbol > Initials Badge)

public enum SpeakerAvatarPalette {
    public static func color(for id: String, voiceEstimate: VoiceGenderEstimate = .neutral) -> Color {
        switch id {
        case "A": return Color(red: 0.17, green: 0.37, blue: 0.54)
        case "B": return Color(red: 0.72, green: 0.27, blue: 0.36)
        case "C": return Color(red: 0.16, green: 0.50, blue: 0.36)
        case "D": return Color(red: 0.62, green: 0.41, blue: 0.14)
        case "E": return Color(red: 0.46, green: 0.28, blue: 0.58)
        default:
            switch voiceEstimate {
            case .male: return Color(red: 0.17, green: 0.37, blue: 0.54)
            case .female: return Color(red: 0.72, green: 0.27, blue: 0.36)
            case .neutral: return Color(red: 0.35, green: 0.42, blue: 0.48)
            }
        }
    }

    public static let quickSymbols: [String] = [
        "👩🏻", "👨🏻", "🧑🏻‍💻", "👩🏻‍💼", "👨🏻‍🏫", "🎤", "🎧", "🕶️",
        "🦊", "🐱", "🐻", "🦉", "🌟", "⚡️", "🎵", "📚"
    ]
}

@MainActor
private enum AvatarImageLoader {
    private static var cache: [String: UIImage] = [:]

    static func image(for fileName: String?) -> UIImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        if let hit = cache[fileName] { return hit }
        let url = RecordingStore.avatarImageURL(fileName: fileName)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            return nil
        }
        cache[fileName] = img
        return img
    }
}

/// Consistent circular speaker avatar rendered across Transcript Rows, CC Subtitles,
/// Speaker Filter Chips, Recordings List, and People Album.
public struct SpeakerAvatarView: View {
    public let fallbackText: String
    public let tintColor: Color
    public let avatarSymbol: String?
    public let avatarImageFileName: String?
    public var size: CGFloat = 24

    public init(
        fallbackText: String,
        tintColor: Color,
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil,
        size: CGFloat = 24
    ) {
        self.fallbackText = fallbackText
        self.tintColor = tintColor
        self.avatarSymbol = avatarSymbol
        self.avatarImageFileName = avatarImageFileName
        self.size = size
    }

    public init(speaker: SpeakerProfile, size: CGFloat = 24) {
        self.fallbackText = speaker.id
        self.tintColor = SpeakerAvatarPalette.color(for: speaker.id, voiceEstimate: speaker.voiceEstimate)
        self.avatarSymbol = speaker.avatarSymbol
        self.avatarImageFileName = speaker.avatarImageFileName
        self.size = size
    }

    public init(person: VoicePerson, size: CGFloat = 34) {
        self.fallbackText = person.code
        self.tintColor = SpeakerAvatarPalette.color(for: person.code, voiceEstimate: person.voiceEstimate)
        self.avatarSymbol = person.avatarSymbol
        self.avatarImageFileName = person.avatarImageFileName
        self.size = size
    }

    public var body: some View {
        Group {
            if let uiImage = AvatarImageLoader.image(for: avatarImageFileName) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(tintColor.opacity(0.45), lineWidth: size >= 28 ? 1.5 : 1)
                    )
            } else if let sym = avatarSymbol, !sym.isEmpty {
                ZStack {
                    Circle().fill(tintColor.opacity(0.22))
                    if sym.hasPrefix("sf:") {
                        Image(systemName: String(sym.dropFirst(3)))
                            .font(.system(size: size * 0.48, weight: .semibold))
                            .foregroundStyle(tintColor)
                    } else {
                        Text(sym)
                            .font(.system(size: size * 0.56))
                    }
                }
                .frame(width: size, height: size)
            } else {
                Text(fallbackText)
                    .font(.system(size: max(9, size * 0.46), weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(tintColor, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Speaker / Person Name & Avatar Editor Sheet

public struct SpeakerEditorSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue

    let fallbackCode: String
    let tintColor: Color
    let store: RecordingStore
    let learnedUsageCounts: [String: Int]
    let onSave: (_ name: String, _ voiceEstimate: VoiceGenderEstimate, _ avatarSymbol: String?, _ avatarImageFileName: String?, _ preferredLocales: [String], _ clearPhoto: Bool) -> Void

    @State private var draftName: String
    @State private var draftVoice: VoiceGenderEstimate
    @State private var draftSymbol: String?
    @State private var draftImageFileName: String?
    @State private var draftPreferredLocales: [String]
    @State private var clearPhoto: Bool = false
    @State private var pickedPhotoItem: PhotosPickerItem? = nil

    public init(
        initialName: String,
        fallbackCode: String,
        voiceEstimate: VoiceGenderEstimate,
        avatarSymbol: String?,
        avatarImageFileName: String?,
        preferredLocales: [String] = [],
        learnedUsageCounts: [String: Int] = [:],
        tintColor: Color,
        store: RecordingStore,
        onSave: @escaping (_ name: String, _ voiceEstimate: VoiceGenderEstimate, _ avatarSymbol: String?, _ avatarImageFileName: String?, _ preferredLocales: [String], _ clearPhoto: Bool) -> Void
    ) {
        self.fallbackCode = fallbackCode
        self.tintColor = tintColor
        self.store = store
        self.learnedUsageCounts = learnedUsageCounts
        self.onSave = onSave
        self._draftName = State(initialValue: initialName)
        self._draftVoice = State(initialValue: voiceEstimate)
        self._draftSymbol = State(initialValue: avatarSymbol)
        self._draftImageFileName = State(initialValue: avatarImageFileName)
        self._draftPreferredLocales = State(initialValue: preferredLocales)
    }

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    public var body: some View {
        NavigationStack {
            Form {
                // Live Avatar + Name Preview Header
                Section {
                    VStack(spacing: 12) {
                        SpeakerAvatarView(
                            fallbackText: fallbackCode,
                            tintColor: tintColor,
                            avatarSymbol: draftSymbol,
                            avatarImageFileName: clearPhoto ? nil : draftImageFileName,
                            size: 76
                        )

                        HStack(spacing: 12) {
                            PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                                Label(L("speaker.choose_photo"), systemImage: "photo.on.rectangle")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)

                            if !clearPhoto && draftImageFileName != nil {
                                Button(role: .destructive) {
                                    clearPhoto = true
                                    draftImageFileName = nil
                                } label: {
                                    Label(L("speaker.remove_photo"), systemImage: "trash")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Section(L("speaker.name_label")) {
                    TextField(L("speaker.name_label"), text: $draftName)
                        .textInputAutocapitalization(.words)
                }

                Section(L("speaker.voice_type")) {
                    Picker(L("speaker.voice_type"), selection: $draftVoice) {
                        ForEach([VoiceGenderEstimate.male, .female, .neutral], id: \.self) { est in
                            Text(ReVoxL10n.voiceLabel(est, language: uiLanguage)).tag(est)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SpeechLanguageOption.primaryOptions) { opt in
                                let idx = draftPreferredLocales.firstIndex(of: opt.id)
                                Button {
                                    if let existing = idx {
                                        draftPreferredLocales.remove(at: existing)
                                    } else {
                                        draftPreferredLocales.append(opt.id)
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        if let idx {
                                            Text("#\(idx + 1)")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                        }
                                        Text(opt.nativeName)
                                            .font(.caption.weight(.semibold))
                                        if let count = learnedUsageCounts[opt.id], count > 0 {
                                            Text("(\(count))")
                                                .font(.caption2.monospacedDigit())
                                                .opacity(0.75)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        idx != nil ? Color.accentColor : Color(.secondarySystemFill),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(idx != nil ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text(L("speaker.habitual_langs"))
                } footer: {
                    Text(L("speaker.habitual_hint"))
                }

                Section(L("speaker.emoji_presets")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 10) {
                        Button {
                            draftSymbol = nil
                            clearPhoto = true
                            draftImageFileName = nil
                        } label: {
                            Text(fallbackCode)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(tintColor, in: Circle())
                                .overlay(
                                    Circle()
                                        .strokeBorder((draftSymbol == nil && (clearPhoto || draftImageFileName == nil)) ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                )
                        }
                        .buttonStyle(.plain)

                        ForEach(SpeakerAvatarPalette.quickSymbols, id: \.self) { sym in
                            let isChosen = draftSymbol == sym && (clearPhoto || draftImageFileName == nil)
                            Button {
                                draftSymbol = sym
                                clearPhoto = true
                                draftImageFileName = nil
                            } label: {
                                Text(sym)
                                    .font(.title3)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        Circle()
                                            .fill(isChosen ? tintColor.opacity(0.28) : Color(.secondarySystemFill))
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(isChosen ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(L("speaker.edit_profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.save")) {
                        onSave(draftName, draftVoice, draftSymbol, draftImageFileName, draftPreferredLocales, clearPhoto)
                        dismiss()
                    }
                    .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: pickedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let savedName = store.saveAvatarImageData(data) {
                        draftImageFileName = savedName
                        clearPhoto = false
                    }
                }
            }
        }
    }
}

// MARK: - People Album Directory

public struct PeopleDirectoryView: View {
    @ObservedObject var store: RecordingStore
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var searchQuery: String = ""
    @State private var editingPerson: VoicePerson? = nil

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    private var filteredPeople: [VoicePerson] {
        VoicePersonRegistry.searchPeople(query: searchQuery, in: store.voicePeople)
    }

    public var body: some View {
        List {
            if filteredPeople.isEmpty {
                ContentUnavailableView(
                    L("people.empty_title"),
                    systemImage: "person.2.slash",
                    description: Text(L("people.empty_desc"))
                )
            } else {
                Section("\(L("people.section")) (\(filteredPeople.count))") {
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
                                editingPerson = person
                            } label: {
                                Label(L("speaker.edit_profile"), systemImage: "pencil")
                            }
                            .tint(.accentColor)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("tab.people"))
        .searchable(text: $searchQuery, prompt: L("people.search"))
        .sheet(item: $editingPerson) { person in
            SpeakerEditorSheetView(
                initialName: person.name,
                fallbackCode: person.code,
                voiceEstimate: person.voiceEstimate,
                avatarSymbol: person.avatarSymbol,
                avatarImageFileName: person.avatarImageFileName,
                preferredLocales: person.habitualLocales,
                learnedUsageCounts: person.languageUsageCounts ?? [:],
                tintColor: SpeakerAvatarPalette.color(for: person.code, voiceEstimate: person.voiceEstimate),
                store: store
            ) { name, voice, symbol, imageFileName, preferredLocales, clearPhoto in
                store.updatePersonProfile(
                    personId: person.id,
                    name: name,
                    voiceEstimate: voice,
                    avatarSymbol: symbol,
                    avatarImageFileName: imageFileName,
                    preferredLocales: preferredLocales,
                    clearPhoto: clearPhoto
                )
            }
        }
    }

    private func personRow(_ person: VoicePerson) -> some View {
        HStack(spacing: 12) {
            SpeakerAvatarView(person: person, size: 38)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(person.name)
                        .font(.headline)
                    Text(ReVoxL10n.voiceLabel(person.voiceEstimate, language: uiLanguage))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeColor(for: person.voiceEstimate).opacity(0.16), in: Capsule())
                }
                HStack(spacing: 8) {
                    Text("\(person.sessionCount) \(L("people.sessions_unit"))")
                    Text("·")
                    Text("~\(Int(person.meanPitchHz)) Hz")
                        .monospacedDigit()
                    Text("·")
                    Text("\(Int(person.totalSpeakingSeconds))s")
                        .monospacedDigit()
                    if !person.habitualLocales.isEmpty {
                        Text("·")
                        Text(person.habitualLocales.prefix(2).joined(separator: "/"))
                            .foregroundStyle(.tint)
                    }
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

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var showProfileEditor = false

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    private var livePerson: VoicePerson {
        store.voicePeople.first(where: { $0.id == person.id }) ?? person
    }

    private var matches: [PersonRecordingMatch] {
        VoicePersonRegistry.findRecordings(forPersonId: person.id, in: store.sessions)
    }

    public var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    SpeakerAvatarView(person: livePerson, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(livePerson.name)
                            .font(.title3.weight(.semibold))
                        Text("\(ReVoxL10n.voiceLabel(livePerson.voiceEstimate, language: uiLanguage)) · ~\(Int(livePerson.meanPitchHz)) Hz")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        showProfileEditor = true
                    } label: {
                        Image(systemName: "pencil.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }

            Section(L("people.summary")) {
                LabeledContent(L("people.voice_est"), value: ReVoxL10n.voiceLabel(livePerson.voiceEstimate, language: uiLanguage))
                LabeledContent(L("people.avg_pitch"), value: "~\(Int(livePerson.meanPitchHz)) Hz")
                if !livePerson.habitualLocales.isEmpty {
                    LabeledContent(L("speaker.habitual_langs"), value: livePerson.habitualLocales.joined(separator: " · "))
                }
                LabeledContent(L("people.appearances"), value: "\(livePerson.sessionCount) \(L("people.sessions_unit"))")
                LabeledContent(L("people.total_time"), value: TimecodeFormatter.format(livePerson.totalSpeakingSeconds))
            }

            Section("\(L("people.recordings_of")) \(livePerson.name)") {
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
                                    Text("\(L("people.first_spoke")) \(TimecodeFormatter.format(match.firstTimestamp))")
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
                Button(L("common.rename")) {
                    showProfileEditor = true
                }
            }
        }
        .sheet(isPresented: $showProfileEditor) {
            SpeakerEditorSheetView(
                initialName: livePerson.name,
                fallbackCode: livePerson.code,
                voiceEstimate: livePerson.voiceEstimate,
                avatarSymbol: livePerson.avatarSymbol,
                avatarImageFileName: livePerson.avatarImageFileName,
                preferredLocales: livePerson.habitualLocales,
                learnedUsageCounts: livePerson.languageUsageCounts ?? [:],
                tintColor: SpeakerAvatarPalette.color(for: livePerson.code, voiceEstimate: livePerson.voiceEstimate),
                store: store
            ) { name, voice, symbol, imageFileName, preferredLocales, clearPhoto in
                store.updatePersonProfile(
                    personId: livePerson.id,
                    name: name,
                    voiceEstimate: voice,
                    avatarSymbol: symbol,
                    avatarImageFileName: imageFileName,
                    preferredLocales: preferredLocales,
                    clearPhoto: clearPhoto
                )
            }
        }
    }
}
