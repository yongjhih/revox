import Foundation

/// Supported UI languages for ReVox (iOS + Web), plus `auto` system detection.
public enum AppUILanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case en = "en"
    case zhTW = "zh-TW"
    case zhCN = "zh-CN"
    case ja = "ja"
    case ko = "ko"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .en: return "English"
        case .zhTW: return "繁體中文"
        case .zhCN: return "简体中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    public var shortCode: String {
        switch self {
        case .auto: return "AUTO"
        case .en: return "EN"
        case .zhTW: return "繁中"
        case .zhCN: return "简中"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    public var locale: Locale {
        switch resolved() {
        case .zhTW: return Locale(identifier: "zh_Hant_TW")
        case .zhCN: return Locale(identifier: "zh_Hans_CN")
        case .ja: return Locale(identifier: "ja_JP")
        case .ko: return Locale(identifier: "ko_KR")
        case .en, .auto: return Locale(identifier: "en_US")
        }
    }

    /// Resolves `auto` from system preferred languages (e.g. `Locale.preferredLanguages`).
    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> AppUILanguage {
        guard self == .auto else { return self }
        for raw in preferredLanguages {
            let lower = raw.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
                return .zhTW
            }
            if lower.hasPrefix("zh-hans") || lower.hasPrefix("zh-cn") || lower.hasPrefix("zh-sg") || lower == "zh" {
                return .zhCN
            }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("ko") { return .ko }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }

    /// Infers the highest-priority speech recognition locale from the active UI language.
    public func inferredSpeechLocale(preferredLanguages: [String] = Locale.preferredLanguages) -> SpeechLocaleChoice {
        switch resolved(preferredLanguages: preferredLanguages) {
        case .zhTW: return .zhTW
        case .zhCN: return .zhCN
        case .ja: return .jaJP
        case .ko: return .koKR
        case .en, .auto: return .enUS
        }
    }
}

/// Supported speech recognition locales (`auto` infers priority language from the active App UI language).
public enum SpeechLocaleChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case enUS = "en-US"
    case zhTW = "zh-TW"
    case zhCN = "zh-CN"
    case jaJP = "ja-JP"
    case koKR = "ko-KR"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto (UI Priority)"
        case .enUS: return "English (en-US)"
        case .zhTW: return "繁體中文 (zh-TW)"
        case .zhCN: return "简体中文 (zh-CN)"
        case .jaJP: return "日本語 (ja-JP)"
        case .koKR: return "한국어 (ko-KR)"
        }
    }

    public var shortCode: String {
        switch self {
        case .auto: return "Auto"
        case .enUS: return "EN"
        case .zhTW: return "繁中"
        case .zhCN: return "简中"
        case .jaJP: return "JP"
        case .koKR: return "KR"
        }
    }

    /// Resolves to a concrete BCP-47 speech locale identifier, using the active UI language when set to `auto`.
    public func resolvedLocaleIdentifier(
        uiLanguage: AppUILanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        if self == .auto {
            return uiLanguage.inferredSpeechLocale(preferredLanguages: preferredLanguages).rawValue
        }
        return rawValue
    }

    /// Ordered candidate speech locales starting with the UI-inferred priority language, followed by English & CJK fallbacks.
    public static func prioritizedLocales(
        uiLanguage: AppUILanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> [String] {
        let primary = uiLanguage.inferredSpeechLocale(preferredLanguages: preferredLanguages).rawValue
        let all = ["en-US", "zh-TW", "zh-CN", "ja-JP", "ko-KR"]
        return [primary] + all.filter { $0 != primary }
    }
}

/// Extended speech recognition language catalog for single- or multi-language Re-Scan.
public struct SpeechLanguageOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let nativeName: String
    public let isPrimary: Bool

    public init(id: String, nativeName: String, isPrimary: Bool = false) {
        self.id = id
        self.nativeName = nativeName
        self.isPrimary = isPrimary
    }

    public static let primaryOptions: [SpeechLanguageOption] = [
        SpeechLanguageOption(id: "en-US", nativeName: "English (US)", isPrimary: true),
        SpeechLanguageOption(id: "zh-TW", nativeName: "繁體中文 (台灣)", isPrimary: true),
        SpeechLanguageOption(id: "zh-CN", nativeName: "简体中文 (中国大陆)", isPrimary: true),
        SpeechLanguageOption(id: "ja-JP", nativeName: "日本語", isPrimary: true),
        SpeechLanguageOption(id: "ko-KR", nativeName: "한국어", isPrimary: true),
    ]

    public static let additionalOptions: [SpeechLanguageOption] = [
        SpeechLanguageOption(id: "zh-HK", nativeName: "廣東話 / 繁體中文 (香港)"),
        SpeechLanguageOption(id: "en-GB", nativeName: "English (UK)"),
        SpeechLanguageOption(id: "en-AU", nativeName: "English (Australia)"),
        SpeechLanguageOption(id: "fr-FR", nativeName: "Français"),
        SpeechLanguageOption(id: "de-DE", nativeName: "Deutsch"),
        SpeechLanguageOption(id: "es-ES", nativeName: "Español"),
        SpeechLanguageOption(id: "it-IT", nativeName: "Italiano"),
        SpeechLanguageOption(id: "pt-BR", nativeName: "Português (Brasil)"),
        SpeechLanguageOption(id: "th-TH", nativeName: "ไทย (Thai)"),
        SpeechLanguageOption(id: "vi-VN", nativeName: "Tiếng Việt"),
        SpeechLanguageOption(id: "id-ID", nativeName: "Bahasa Indonesia"),
    ]

    public static let allOptions: [SpeechLanguageOption] = primaryOptions + additionalOptions

    /// Validates and normalizes a user-entered BCP-47 locale tag (e.g. "es-mx" -> "es-MX", "fr" -> "fr-FR").
    public static func normalizedCustomLocale(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
        guard !cleaned.isEmpty, cleaned.count <= 15 else { return nil }
        let parts = cleaned.split(separator: "-").map(String.init)
        guard !parts.isEmpty, parts[0].count >= 2, parts[0].count <= 3,
              parts[0].allSatisfy(\.isLetter) else { return nil }
        if parts.count == 1 {
            return parts[0].lowercased()
        }
        let lang = parts[0].lowercased()
        let rest = parts.dropFirst().map { part -> String in
            if part.count == 2 { return part.uppercased() }
            if part.count == 4 { return part.prefix(1).uppercased() + part.dropFirst().lowercased() }
            return part
        }
        return ([lang] + rest).joined(separator: "-")
    }
}

/// Complete 5-language UI string catalog (`en`, `zh-TW`, `zh-CN`, `ja`, `ko`) with live switching.
public enum ReVoxL10n {
    public static var allLanguages: [AppUILanguage] {
        [.en, .zhTW, .zhCN, .ja, .ko]
    }

    public static var allKeys: [String] {
        (table[.en].map { Array($0.keys) } ?? []).sorted()
    }

    public static func text(_ key: String, language: AppUILanguage, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let lang = language.resolved(preferredLanguages: preferredLanguages)
        return table[lang]?[key] ?? table[.en]?[key] ?? key
    }

    public static func voiceLabel(_ estimate: VoiceGenderEstimate, language: AppUILanguage) -> String {
        switch estimate {
        case .male: return text("voice.male", language: language)
        case .female: return text("voice.female", language: language)
        case .neutral: return text("voice.neutral", language: language)
        }
    }

    public static func activityLabel(_ kind: ActivityKind, language: AppUILanguage) -> String {
        switch kind {
        case .speech: return text("activity.speech", language: language)
        case .ambientMotion: return text("activity.movement", language: language)
        case .quiet: return text("activity.quiet", language: language)
        }
    }

    public static func audioModeLabel(_ mode: AudioCaptureMode, language: AppUILanguage) -> String {
        switch mode {
        case .standard: return text("audio.standard", language: language)
        case .voiceIsolation: return text("audio.voice_focus", language: language)
        case .spatialAudio: return text("audio.spatial", language: language)
        }
    }

    public static func playbackDSPTitle(_ mode: PlaybackEnhancementMode, language: AppUILanguage) -> String {
        switch mode {
        case .original: return text("audio.original", language: language)
        case .voiceFocus: return text("audio.voice_focus", language: language)
        case .noiseReduction: return text("audio.denoise", language: language)
        case .spatialStage: return text("audio.spatial", language: language)
        }
    }

    public static func playbackSkipLabel(_ mode: PlaybackSkipMode, language: AppUILanguage) -> String {
        switch mode {
        case .off: return text("skip.off", language: language)
        case .skipSilence: return text("skip.silence", language: language)
        case .speechOnly: return text("skip.speech_only", language: language)
        }
    }

    public static func compressionTitle(_ preset: RecordingCompressionPreset, language: AppUILanguage) -> String {
        switch preset {
        case .ultraCompact: return text("compression.ultra_compact", language: language)
        case .voiceEfficient: return text("compression.voice_efficient", language: language)
        case .balanced: return text("compression.balanced", language: language)
        case .studioLossless: return text("compression.lossless", language: language)
        }
    }

    private static let table: [AppUILanguage: [String: String]] = [
        .en: [
            "tab.record": "Record",
            "tab.library": "Recordings",
            "tab.albums": "Albums",
            "tab.settings": "Settings",
            "tab.people": "People",
            "tab.places": "Places",
            "tab.remote": "Remote",
            "common.done": "Done",
            "common.cancel": "Cancel",
            "common.save": "Save",
            "common.edit": "Edit",
            "common.delete": "Delete",
            "common.close": "Close",
            "common.clear": "Clear",
            "common.hide": "Hide",
            "common.more": "More",
            "common.rename": "Rename",
            "common.details": "Details",
            "common.export": "Export",
            "common.import": "Import",
            "common.sample": "Sample",
            "common.lines": "lines",
            "common.next": "Next",
            "common.prev": "Prev",
            "activity.all": "All",
            "activity.speech": "Speech",
            "activity.movement": "Movement",
            "activity.quiet": "Quiet",
            "timeline.play": "Play",
            "timeline.pause": "Pause",
            "timeline.skip_silence": "Skip Silence",
            "timeline.scanned": "Scanned",
            "timeline.scanning": "Scanning",
            "voice.male": "Male",
            "voice.female": "Female",
            "voice.neutral": "Neutral",
            "audio.standard": "Standard",
            "audio.voice_focus": "Voice Focus",
            "audio.spatial": "Spatial",
            "audio.original": "Original",
            "audio.denoise": "Denoise",
            "search.library": "Search recordings, transcripts, people, places",
            "dock.stealth": "Stealth",
            "dock.recording_banner": "Recording in progress · Tap to open",
            "list.empty_title": "No Recordings",
            "list.empty_desc": "Tap the red record button below to capture your first recording.",
            "list.select_title": "Select a Recording",
            "list.select_desc": "Tap the red button to start recording or select a saved session.",
            "list.rescan": "Re-Scan",
            "list.clear_rescan": "Clear Transcript & Re-Scan",
            "list.delete_recording": "Delete Recording",
            "list.downloading_model": "Downloading Speech Model",
            "list.not_scanned": "Not scanned yet · Play to transcribe",
            "list.yt_scanned": "YouTube transcript scanned",
            "list.no_transcript_yet": "No transcript yet — open Details to transcribe.",
            "list.live_placeholder": "Speak naturally — live captions appear here while audio records safely in the background or dark screen.",
            "record.ready": "Ready for Discreet Capture",
            "record.active": "Recording · Background Audio Active",
            "record.paused": "Paused · Background Ready",
            "record.start": "Start Recording",
            "record.stop": "Stop & Save Recording",
            "record.pause": "Pause",
            "record.resume": "Resume",
            "record.bookmark": "Bookmark",
            "record.stealth.enter": "Enter Dark-Screen Stealth",
            "record.stealth.start": "Record in Dark-Screen Stealth",
            "record.call": "Phone Call Import / Speakerphone Mode",
            "record.audio_mode": "Audio Mode",
            "record.speech_lang": "Speech Language",
            "record.ui_lang": "App Language",
            "record.tag_location": "Tag Recording Location",
            "record.sleep_monitor": "Snore & Breathing Pause Monitor",
            "record.live_transcript": "Live Transcript",
            "sleep.title": "Snoring & Breathing Pause Insights",
            "sleep.scan": "Scan Snoring & Pauses",
            "sleep.rescan": "Re-Scan",
            "sleep.scanning": "Scanning audio...",
            "sleep.prompt": "Run an on-demand acoustic scan on this recording to find snoring bursts and ≥10s breathing pauses.",
            "sleep.snores": "Snore Episodes",
            "sleep.pauses": "Breathing Pauses (≥10s)",
            "sleep.none": "No snoring or prolonged breathing pauses detected.",
            "sleep.disclaimer": "Wellness acoustic indicator only — not a medical diagnosis. Consult a physician for sleep apnea evaluation.",
            "cc.label": "CC Subtitles",
            "cc.waiting": "Press Play or tap any line below to display synchronized CC captions.",
            "pip.title": "Floating PiP & Notification Controls",
            "pip.auto": "Auto-Float PiP When Switching Apps",
            "pip.float_now": "Float PiP Window",
            "pip.close": "Exit PiP",
            "pip.notif": "Notification Controls (Pause / Bookmark / Stop)",
            "detail.playback_dsp": "Playback DSP & Spatial",
            "detail.retranscribe": "Re-Transcribe",
            "detail.transcript": "Transcript",
            "detail.peaks": "Detected Activity Peaks",
            "detail.lock_now": "Lock Now",
            "detail.remove_passkey": "Remove Passkey Requirement",
            "detail.require_passkey": "Require Passkey to Listen",
            "detail.passkey_required": "Passkey Authorization Required",
            "detail.passkey_desc": "This recording is individually protected. Authenticate to listen to audio and view its transcript.",
            "detail.unlock": "Unlock with Passkey",
            "detail.passkey_unlocked": "Passkey Unlocked",
            "detail.speech_ratio": "speech",
            "detail.no_location": "No location tagged",
            "detail.add_place": "Add Place",
            "detail.tag_place_title": "Tag Recording Place",
            "detail.tag_place_msg": "Label where this recording was captured so it groups neatly in Places.",
            "detail.yt_input": "YouTube Test Input",
            "detail.hide_video": "Hide Video",
            "detail.show_video": "Show Video",
            "detail.scan_unscanned": "Scan Unscanned",
            "detail.scan_off": "Scan OFF",
            "detail.not_scanned_title": "Transcript Not Scanned Yet",
            "detail.yt_scan_progress": "YouTube Transcript Scan Progress",
            "detail.yt_scan_hint": "Seek to any part of the video and press Play to scan & transcribe from there first.",
            "detail.delete_confirm_msg": "This removes the recording, its transcript, and any local audio file from this device.",
            "detail.export_title": "Export Transcript",
            "detail.export_md": "Export Markdown",
            "detail.auto_detect_rec": "Auto-Detect Language (Recommended)",
            "detail.no_segments_title": "No Transcript Segments",
            "detail.no_segments_desc": "Record with speech recognition enabled or scan a YouTube video to see time-synced transcripts.",
            "detail.search_transcript": "Search transcript or speaker",
            "detail.refining": "Refining transcript with Apple SpeechAnalyzer...",
            "settings.capture_mode": "Capture Mode",
            "settings.active_input": "Active Input",
            "settings.airpods_mic": "AirPods / System Mic Mode",
            "settings.lang_speech": "Language & Speech",
            "settings.dark_face": "Dark-Screen Face",
            "settings.lan_bridge": "LAN Remote & Webapp Bridge",
            "settings.enable_lan": "Enable LAN Server (_revox._tcp)",
            "settings.endpoint": "Endpoint URL",
            "settings.live_remotes": "Live Remotes",
            "settings.connected": "connected",
            "settings.status": "Status",
            "settings.copy_lan": "Copy LAN URL for Webapp Remote",
            "settings.scan_qr": "Scan from Desktop Webapp",
            "settings.pairing_security": "Pairing Security",
            "settings.passkey_approval": "Require Passkey Approval (No PIN Needed)",
            "settings.passkey_approval_desc": "Approve Webapp Remote connections with Face ID / Touch ID / Passkey instead of typing a PIN.",
            "settings.authorized_remotes": "Authorized Remotes",
            "settings.revoke_remotes": "Revoke Paired Remotes",
            "settings.pin_fallback": "Allow Optional 4-Digit PIN Fallback",
            "settings.optional_pin": "Optional PIN",
            "settings.rotate_pin": "Rotate Optional PIN",
            "settings.mcp_integration": "MCP Pages Integration",
            "settings.mcp_desc": "Control ReVox from Claude Code or Antigravity via MCP Pages:",
            "people.empty_title": "No Matching Voice Profiles",
            "people.empty_desc": "Record conversations with multiple speakers to automatically group voices across recordings.",
            "people.section": "Cross-Recording Voice Profiles",
            "people.search": "Search person, P1, Male, Female...",
            "people.rename_title": "Rename Voice Profile",
            "people.rename_msg": "This name updates across every recording where this voice appears.",
            "people.summary": "Voiceprint Summary",
            "people.voice_est": "Voice Estimate",
            "people.avg_pitch": "Average Pitch",
            "people.appearances": "Appearances",
            "people.total_time": "Total Speaking Time",
            "people.recordings_of": "Recordings Featuring",
            "people.first_spoke": "First spoke at",
            "people.sessions_unit": "recordings",
            "places.map": "Recording Map",
            "places.empty_title": "No Geotagged Recordings",
            "places.empty_desc": "Enable Location Tagging when recording to organize sessions by venue and city.",
            "places.search": "Search city, district, or venue...",
            "places.location": "Location",
            "places.coords": "Coordinates",
            "places.recordings": "Recordings",
            "places.total_audio": "Total Audio",
            "places.recordings_at": "Recordings at",
            "places.count_unit": "items",
            "yt.title": "YouTube Test Input",
            "yt.presets": "Quick Test Presets (Pre-Scanned Official CC)",
            "yt.url_section": "YouTube URL",
            "yt.custom_title": "Custom Title (optional)",
            "yt.scan_on_play": "Scan Live App Audio on Play (Custom URL)",
            "yt.ref_captions": "Official Reference SRT / VTT Captions (Optional)",
            "call.title": "Phone Call Recording",
            "call.status": "Live Call Status (CallKit)",
            "call.phone_state": "Phone State",
            "call.sandbox_note": "iOS restricts third-party apps from tapping cellular voice streams directly. Import iOS 18+ Call Recording here for full timeline, speaker separation, and Passkey lock—or capture speakerphone / desktop VoIP calls.",
            "call.opt1": "Option 1 — Import iOS Call Recording (.m4a / .wav / .mp3)",
            "call.call_title_hint": "Call Title (optional, e.g. Client Call)",
            "call.protect_passkey": "Protect Call with Passkey",
            "call.import_btn": "Import Call Audio from Files / Notes / Voice Memos",
            "call.analyzing": "Analyzing Call Audio & Voices...",
            "call.opt2": "Option 2 — Speakerphone / VoIP Desk Call Capture",
            "call.opt2_desc": "Place your call on speakerphone and start discreet dark-screen capture. ReVox automatically separates Caller & Callee into Speaker A / B.",
            "call.start_speakerphone": "Start Speakerphone Call Capture (Dark Screen)",
            "stealth.hold_hint": "Hold lock to exit · Double-tap to bookmark",
            "stealth.keep_holding": "Keep holding to exit dark screen",
            "stealth.marked": "Marked",
            "stealth.pure_black": "Pure Black",
            "stealth.dim_clock": "Dim Clock",
            "rescan.title": "Choose Languages to Re-Scan",
            "rescan.pick_languages": "Choose Languages to Re-Scan...",
            "rescan.primary_langs": "Primary Languages",
            "rescan.more_langs": "Other Languages",
            "rescan.custom_section": "Custom Locale Code (BCP-47)",
            "rescan.custom_placeholder": "e.g. es-MX, ru-RU, hi-IN, ar-SA",
            "rescan.custom_add": "Add",
            "rescan.mode_section": "Multi-Language Scan Mode",
            "rescan.mode_auto_best": "Auto-pick best language among selected",
            "rescan.mode_bilingual": "Mixed / Bilingual Segment Scan",
            "rescan.mode_bilingual_desc": "Evaluates selected languages per ~22s window so bilingual recordings keep each spoken language intact.",
            "rescan.clear_first": "Clear existing transcript first",
            "rescan.start_btn": "Start Re-Scan",
            "rescan.selected_count": "selected",
            "rescan.priority_header": "Priority Order (Hold & Drag to Reorder)",
            "rescan.priority_hint": "Top language is tried first. Long-press and drag rows to adjust priority.",
            "rescan.add_or_reorder": "Add / Reorder Priority Languages…",
            "segment.change_lang": "Change Segment Language",
            "segment.change_speaker": "Change Speaker",
            "segment.new_speaker": "New Speaker",
            "segment.rescanning": "Re-transcribing segment...",
            "segment.edit_lang_tap": "Tap to edit or add languages",
            "speaker.edit_profile": "Edit Speaker & Avatar",
            "speaker.name_label": "Display Name",
            "speaker.avatar_section": "Avatar",
            "speaker.choose_photo": "Choose Photo",
            "speaker.remove_photo": "Remove Photo",
            "speaker.emoji_presets": "Quick Icons",
            "speaker.voice_type": "Voice Type",
            "speaker.filter_all": "All",
            "multiselect.select": "Select",
            "multiselect.select_all": "Select Filtered",
            "multiselect.clear": "Clear",
            "multiselect.selected_count": "selected",
            "multiselect.batch_rescan": "Language / Re-Scan",
            "multiselect.batch_speaker": "Assign Speaker",
            "timeline.zoom_reset": "Reset Zoom",
            "speaker.habitual_langs": "Habitual Languages",
            "speaker.habitual_hint": "Used to prioritize ASR when this person speaks, blended with the live conversation's main language.",
            "context.auto_refine": "Context & Speaker Refine",
            "context.refined_badge": "Context refined",
            "segment.restore_speaker": "Restore Original Speaker",
            "skip.mode_label": "Playback Skip",
            "skip.off": "Normal",
            "skip.silence": "Skip Silence",
            "skip.speech_only": "Speech Only",
            "import.audio_file": "Import Audio File & Scan",
            "import.voice_memos": "Import from Voice Memos",
            "import.vm_sheet_title": "Import from Voice Memos",
            "import.vm_step1": "1. Open Apple Voice Memos and tap ··· on any recording.",
            "import.vm_step2": "2. Tap Share → choose ReVox directly in the app row (or tap More ··· if hidden).",
            "import.vm_step3": "3. ReVox opens automatically, builds the 3-band timeline, and transcribes on-device.",
            "import.vm_why": "iOS keeps Apple Voice Memos in a private sandbox outside the Files picker, so sharing directly to ReVox (or saving to On My iPhone → ReVox) is the fastest way.",
            "import.browse_files": "Browse Files (.m4a / .mp3 / .wav)",
            "import.inbox_btn": "Scan ReVox Files Folder",
            "import.analyzing_waveform": "Analyzing waveform & speakers...",
            "import.scanning_audio": "Scanning & transcribing file...",
            "import.failed": "Unable to import audio file",
            "settings.compression_section": "Real-Time Audio Compression",
            "settings.compression_preset": "Compression Profile",
            "settings.compression_est": "Estimated Storage",
            "settings.compression_footer": "Encodes live directly to compressed M4A during recording to save storage while preserving on-device speech recognition accuracy.",
            "compression.ultra_compact": "Ultra Compact (AAC 24 kbps)",
            "compression.voice_efficient": "Voice Efficient (AAC 48 kbps)",
            "compression.balanced": "Balanced (AAC 96 kbps)",
            "compression.lossless": "Studio Lossless (ALAC)",
            "filter.people": "Filter by Person",
            "filter.places": "Filter by Place",
            "filter.all": "All"
        ],
        .zhTW: [
            "tab.record": "錄音",
            "tab.library": "錄音",
            "tab.albums": "人物與地點",
            "tab.settings": "設定",
            "tab.people": "人物",
            "tab.places": "地點",
            "tab.remote": "遠端",
            "common.done": "完成",
            "common.cancel": "取消",
            "common.save": "儲存",
            "common.edit": "編輯",
            "common.delete": "刪除",
            "common.close": "關閉",
            "common.clear": "清除",
            "common.hide": "收起",
            "common.more": "更多",
            "common.rename": "重新命名",
            "common.details": "詳情",
            "common.export": "匯出",
            "common.import": "匯入",
            "common.sample": "範例",
            "common.lines": "句",
            "common.next": "下一句",
            "common.prev": "上一句",
            "activity.all": "全部",
            "activity.speech": "語音",
            "activity.movement": "動靜",
            "activity.quiet": "安靜",
            "timeline.play": "播放",
            "timeline.pause": "暫停",
            "timeline.skip_silence": "跳過靜音",
            "timeline.scanned": "已掃描",
            "timeline.scanning": "掃描中",
            "voice.male": "男聲",
            "voice.female": "女聲",
            "voice.neutral": "中性",
            "audio.standard": "標準",
            "audio.voice_focus": "人聲專注",
            "audio.spatial": "空間音頻",
            "audio.original": "原音",
            "audio.denoise": "降噪",
            "search.library": "搜尋錄音、逐字稿、人物或地點",
            "dock.stealth": "暗屏",
            "dock.recording_banner": "正在錄音中 · 點擊展開畫面",
            "list.empty_title": "尚無錄音",
            "list.empty_desc": "點擊下方紅色錄音鍵即可開始第一筆背景錄音。",
            "list.select_title": "請選擇一筆錄音",
            "list.select_desc": "點擊紅色按鈕開始錄音，或從清單挑選已存檔案。",
            "list.rescan": "重掃",
            "list.clear_rescan": "清除逐字稿並重掃",
            "list.delete_recording": "刪除錄音",
            "list.downloading_model": "正在下載語音模型",
            "list.not_scanned": "尚未掃描 · 按播放開始辨識",
            "list.yt_scanned": "YouTube 逐字稿已掃描",
            "list.no_transcript_yet": "尚無逐字稿，點進詳情即可開始辨識。",
            "list.live_placeholder": "自然說話即可——背景與暗屏錄音時都會即時顯示逐字稿。",
            "record.ready": "低調背景錄音就緒",
            "record.active": "錄音中 · 背景音訊已啟用",
            "record.paused": "已暫停 · 背景待機",
            "record.start": "開始錄音",
            "record.stop": "停止並儲存錄音",
            "record.pause": "暫停",
            "record.resume": "繼續",
            "record.bookmark": "標記時間點",
            "record.stealth.enter": "進入全黑暗屏模式",
            "record.stealth.start": "以全黑暗屏開始錄音",
            "record.call": "電話錄音匯入 / 擴音通話模式",
            "record.audio_mode": "收音與降噪模式",
            "record.speech_lang": "語音辨識語言",
            "record.ui_lang": "介面語言",
            "record.tag_location": "記錄錄音地點",
            "record.sleep_monitor": "打呼與呼吸中止跡象偵測",
            "record.live_transcript": "即時逐字稿",
            "sleep.title": "打呼與呼吸暫停跡象分析",
            "sleep.scan": "掃描打呼與呼吸暫停",
            "sleep.rescan": "重新掃描",
            "sleep.scanning": "正在掃描音訊...",
            "sleep.prompt": "隨時對此錄音檔執行離線聲學掃描，偵測打呼段落與 ≥10 秒疑似呼吸暫停跡象。",
            "sleep.snores": "打呼次數",
            "sleep.pauses": "疑似呼吸暫停 (≥10秒)",
            "sleep.none": "未偵測到明顯打呼或長時間呼吸暫停跡象。",
            "sleep.disclaimer": "僅供聲學健康參考，非醫療診斷依據；若頻繁出現呼吸暫停跡象請諮詢睡眠專科醫師。",
            "cc.label": "CC 字幕",
            "cc.waiting": "按下播放或點選下方逐字稿，即會同步顯示 CC 字幕。",
            "pip.title": "子母畫面 PiP 與背景通知控制",
            "pip.auto": "切換去瀏覽網頁或回訊息時自動浮出 PiP",
            "pip.float_now": "開啟浮動 PiP 視窗",
            "pip.close": "關閉 PiP",
            "pip.notif": "通知列背景控制（暫停 / 標記 / 停止）",
            "detail.playback_dsp": "播放人聲專注 / 降噪 / 空間音頻",
            "detail.retranscribe": "重新辨識逐字稿",
            "detail.transcript": "逐字稿",
            "detail.peaks": "偵測到的動靜高峰",
            "detail.lock_now": "立即上鎖",
            "detail.remove_passkey": "移除 Passkey 保護",
            "detail.require_passkey": "聆聽前需 Passkey 驗證",
            "detail.passkey_required": "需要 Passkey 授權",
            "detail.passkey_desc": "這筆錄音已個別上鎖，請驗證身分後再聆聽音訊與檢視逐字稿。",
            "detail.unlock": "使用 Passkey 解鎖",
            "detail.passkey_unlocked": "Passkey 已解鎖",
            "detail.speech_ratio": "語音佔比",
            "detail.no_location": "尚未標記地點",
            "detail.add_place": "新增地點",
            "detail.tag_place_title": "標記錄音地點",
            "detail.tag_place_msg": "輸入這筆錄音的地點名稱，方便在「地點」中自動歸類。",
            "detail.yt_input": "YouTube 測試輸入",
            "detail.hide_video": "隱藏影片",
            "detail.show_video": "顯示影片",
            "detail.scan_unscanned": "掃描未辨識區段",
            "detail.scan_off": "關閉掃描",
            "detail.not_scanned_title": "逐字稿尚未掃描",
            "detail.yt_scan_progress": "YouTube 逐字稿掃描進度",
            "detail.yt_scan_hint": "拖曳時間軸到任意位置再按播放，即會優先從該處開始辨識。",
            "detail.delete_confirm_msg": "這將會從本機移除此錄音、逐字稿與音訊檔。",
            "detail.export_title": "匯出逐字稿",
            "detail.export_md": "匯出 Markdown",
            "detail.auto_detect_rec": "自動偵測語系（推薦）",
            "detail.no_segments_title": "尚無逐字稿段落",
            "detail.no_segments_desc": "開啟語音辨識錄音，或播放 YouTube 區段即可產生時間同步逐字稿。",
            "detail.search_transcript": "搜尋逐字稿或講者",
            "detail.refining": "正在使用 Apple SpeechAnalyzer 精修逐字稿...",
            "settings.capture_mode": "收音模式",
            "settings.active_input": "目前輸入裝置",
            "settings.airpods_mic": "AirPods / 系統麥克風模式",
            "settings.lang_speech": "語言與語音辨識",
            "settings.dark_face": "暗屏顯示風格",
            "settings.lan_bridge": "區域網路遠端與 Webapp 橋接",
            "settings.enable_lan": "啟用區網伺服器 (_revox._tcp)",
            "settings.endpoint": "連線位址",
            "settings.live_remotes": "已連線遠端",
            "settings.connected": "個已連線",
            "settings.status": "狀態",
            "settings.copy_lan": "複製區網位址給 Webapp 遠端",
            "settings.scan_qr": "從桌面 Webapp 掃碼連線",
            "settings.pairing_security": "配對安全性",
            "settings.passkey_approval": "啟用 Passkey 授權（免輸入 PIN）",
            "settings.passkey_approval_desc": "Webapp 遠端連線時直接以 Face ID / Touch ID / Passkey 確認授權。",
            "settings.authorized_remotes": "已授權遠端裝置",
            "settings.revoke_remotes": "撤銷所有已配對裝置",
            "settings.pin_fallback": "允許選用 4 位數 PIN 備援",
            "settings.optional_pin": "備援 PIN 碼",
            "settings.rotate_pin": "重新產生 PIN 碼",
            "settings.mcp_integration": "MCP Pages 整合",
            "settings.mcp_desc": "透過 MCP Pages 從 Claude Code 或 Antigravity 控制 ReVox：",
            "people.empty_title": "尚無相符的聲紋人物",
            "people.empty_desc": "錄製多人對話後，系統會自動跨錄音歸納相同講者。",
            "people.section": "跨錄音人物聲紋庫",
            "people.search": "搜尋人物、P1、男聲、女聲...",
            "people.rename_title": "重新命名人物",
            "people.rename_msg": "更新後的名稱會同步套用到所有包含此人聲的錄音。",
            "people.summary": "聲紋摘要",
            "people.voice_est": "聲線推測",
            "people.avg_pitch": "平均基頻",
            "people.appearances": "出現次數",
            "people.total_time": "累計發言時間",
            "people.recordings_of": "相關錄音",
            "people.first_spoke": "首次發言",
            "people.sessions_unit": "場錄音",
            "places.map": "錄音地圖",
            "places.empty_title": "尚無含地點的錄音",
            "places.empty_desc": "開啟「記錄錄音地點」後，錄音將如同相簿依地點自動分組。",
            "places.search": "搜尋城市、區域或地點...",
            "places.location": "地點",
            "places.coords": "經緯度",
            "places.recordings": "錄音數量",
            "places.total_audio": "累計時長",
            "places.recordings_at": "在此地點的錄音",
            "places.count_unit": "筆",
            "yt.title": "YouTube 測試輸入",
            "yt.presets": "內建測試範例（已預掃官方 CC）",
            "yt.url_section": "YouTube 網址",
            "yt.custom_title": "自訂標題（選填）",
            "yt.scan_on_play": "播放時即時掃描 App 音訊（自訂網址）",
            "yt.ref_captions": "官方參考 SRT / VTT 字幕（選填）",
            "call.title": "電話錄音",
            "call.status": "即時通話狀態 (CallKit)",
            "call.phone_state": "通話狀態",
            "call.sandbox_note": "iOS 沙盒限制第三方 App 直接擷取電信通話語音串流。你可以匯入 iOS 18+ 內建通話錄音進行時間軸、講者分離與 Passkey 保護，或開啟擴音通話模式錄製。",
            "call.opt1": "方式一：匯入 iOS 通話錄音檔 (.m4a / .wav / .mp3)",
            "call.call_title_hint": "通話標題（選填，例如：客戶通話）",
            "call.protect_passkey": "使用 Passkey 保護通話錄音",
            "call.import_btn": "從檔案 / 備忘錄 / 語音備忘錄匯入",
            "call.analyzing": "正在分析通話音訊與人聲...",
            "call.opt2": "方式二：擴音 / 桌面 VoIP 通話暗屏錄製",
            "call.opt2_desc": "將通話切為擴音後啟動全黑暗屏收音，ReVox 會自動分離雙方聲音為 Speaker A / B。",
            "call.start_speakerphone": "以暗屏模式開始擴音通話錄音",
            "stealth.hold_hint": "長按鎖頭退出暗屏 · 雙擊畫面標記時間點",
            "stealth.keep_holding": "持續按住以退出暗屏",
            "stealth.marked": "已標記",
            "stealth.pure_black": "純黑畫面",
            "stealth.dim_clock": "微光時鐘",
            "rescan.title": "選擇語系重新掃描",
            "rescan.pick_languages": "選擇多語系 / 其他語言重掃...",
            "rescan.primary_langs": "常用語系",
            "rescan.more_langs": "其他語言",
            "rescan.custom_section": "自訂語言代碼 (BCP-47)",
            "rescan.custom_placeholder": "例如 es-MX、ru-RU、hi-IN、ar-SA",
            "rescan.custom_add": "加入",
            "rescan.mode_section": "多語言掃描模式",
            "rescan.mode_auto_best": "從所選語言中自動判定最佳語系",
            "rescan.mode_bilingual": "雙語 / 混語分段掃描",
            "rescan.mode_bilingual_desc": "每隔約 22 秒分別評估所選語言，適合中英夾雜或跨語言對話錄音。",
            "rescan.clear_first": "重掃前先清除原有逐字稿",
            "rescan.start_btn": "開始重新掃描",
            "rescan.selected_count": "種語言已選",
            "rescan.priority_header": "優先順序（長按拖曳排序）",
            "rescan.priority_hint": "排在最前面的語言將優先辨識；長按並上下拖曳即可調整優先順序。",
            "rescan.add_or_reorder": "新增或排序優先語言…",
            "segment.change_lang": "指定此句語系",
            "segment.change_speaker": "重選講者",
            "segment.new_speaker": "新增講者",
            "segment.rescanning": "正在重新辨識此段落...",
            "segment.edit_lang_tap": "點擊修改或新增語言",
            "speaker.edit_profile": "編輯講者名稱與頭像",
            "speaker.name_label": "顯示名稱",
            "speaker.avatar_section": "頭像",
            "speaker.choose_photo": "從相簿選擇照片",
            "speaker.remove_photo": "移除照片",
            "speaker.emoji_presets": "快速圖示",
            "speaker.voice_type": "聲音特徵",
            "speaker.filter_all": "全部",
            "multiselect.select": "多選",
            "multiselect.select_all": "全選目前篩選",
            "multiselect.clear": "取消全選",
            "multiselect.selected_count": "已選",
            "multiselect.batch_rescan": "重掃／語言",
            "multiselect.batch_speaker": "指定人物",
            "timeline.zoom_reset": "重設縮放",
            "speaker.habitual_langs": "習慣用語語言",
            "speaker.habitual_hint": "當此人物發言時會優先辨識這些語言，同時結合當場對談的主要語言動態修正。",
            "context.auto_refine": "依人物習慣與上下文修正",
            "context.refined_badge": "已依上下文修正",
            "segment.restore_speaker": "還原原始講者",
            "skip.mode_label": "播放跳過",
            "skip.off": "正常播放",
            "skip.silence": "跳過靜音",
            "skip.speech_only": "僅播說話",
            "import.audio_file": "匯入音訊檔並掃描辨識",
            "import.voice_memos": "從「語音備忘錄」匯入",
            "import.vm_sheet_title": "從 Apple 語音備忘錄匯入",
            "import.vm_step1": "1. 打開 Apple「語音備忘錄」，點選任一錄音旁的 ···。",
            "import.vm_step2": "2. 點選「分享」→ 直接選擇「ReVox」（若沒看到請滑到最右邊點「更多 ···」）。",
            "import.vm_step3": "3. 會自動跳回 ReVox 匯入檔案、建立三色聲紋並離線掃描逐字稿。",
            "import.vm_why": "iOS 將語音備忘錄獨立存放在私密沙盒，不會出現在「檔案」選取器裡；透過「分享 → ReVox」或先儲存到「我的 iPhone → ReVox」資料夾就能一鍵匯入。",
            "import.browse_files": "從「檔案」挑選音訊 (.m4a / .mp3 / .wav)",
            "import.inbox_btn": "掃描「我的 iPhone → ReVox」資料夾",
            "import.analyzing_waveform": "正在分析聲紋與講者...",
            "import.scanning_audio": "正在掃描並辨識逐字稿...",
            "import.failed": "無法匯入音訊檔案",
            "settings.compression_section": "即時錄音壓縮率",
            "settings.compression_preset": "壓縮效率模式",
            "settings.compression_est": "預估空間佔用",
            "settings.compression_footer": "錄音當下即時壓縮編碼為 M4A，大幅節省手機空間，同時完整保留本機語音辨識準確度。",
            "compression.ultra_compact": "極致省空間（AAC 24 kbps）",
            "compression.voice_efficient": "語音高效（AAC 48 kbps · 推薦）",
            "compression.balanced": "均衡音質（AAC 96 kbps）",
            "compression.lossless": "無損封存（ALAC）",
            "filter.people": "依人物篩選",
            "filter.places": "依地點篩選",
            "filter.all": "全部"
        ],
        .zhCN: [
            "tab.record": "录音",
            "tab.library": "录音",
            "tab.albums": "人物与地点",
            "tab.settings": "设置",
            "tab.people": "人物",
            "tab.places": "地点",
            "tab.remote": "远程",
            "common.done": "完成",
            "common.cancel": "取消",
            "common.save": "保存",
            "common.edit": "编辑",
            "common.delete": "删除",
            "common.close": "关闭",
            "common.clear": "清除",
            "common.hide": "收起",
            "common.more": "更多",
            "common.rename": "重命名",
            "common.details": "详情",
            "common.export": "导出",
            "common.import": "导入",
            "common.sample": "示例",
            "common.lines": "句",
            "common.next": "下一句",
            "common.prev": "上一句",
            "activity.all": "全部",
            "activity.speech": "语音",
            "activity.movement": "动静",
            "activity.quiet": "安静",
            "timeline.play": "播放",
            "timeline.pause": "暂停",
            "timeline.skip_silence": "跳过静音",
            "timeline.scanned": "已扫描",
            "timeline.scanning": "扫描中",
            "voice.male": "男声",
            "voice.female": "女声",
            "voice.neutral": "中性",
            "audio.standard": "标准",
            "audio.voice_focus": "人声专注",
            "audio.spatial": "空间音频",
            "audio.original": "原音",
            "audio.denoise": "降噪",
            "search.library": "搜索录音、逐字稿、人物或地点",
            "dock.stealth": "暗屏",
            "dock.recording_banner": "正在录音中 · 点击展开画面",
            "list.empty_title": "暂无录音",
            "list.empty_desc": "点击下方红色录音键即可开始第一条后台录音。",
            "list.select_title": "请选择一条录音",
            "list.select_desc": "点击红色按钮开始录音，或从列表选择已保存文件。",
            "list.rescan": "重扫",
            "list.clear_rescan": "清除逐字稿并重扫",
            "list.delete_recording": "删除录音",
            "list.downloading_model": "正在下载语音模型",
            "list.not_scanned": "尚未扫描 · 点击播放开始识别",
            "list.yt_scanned": "YouTube 逐字稿已扫描",
            "list.no_transcript_yet": "暂无逐字稿，进入详情即可开始识别。",
            "list.live_placeholder": "自然说话即可——后台与暗屏录音时都会实时显示逐字稿。",
            "record.ready": "低调后台录音就绪",
            "record.active": "录音中 · 后台音频已启用",
            "record.paused": "已暂停 · 后台待机",
            "record.start": "开始录音",
            "record.stop": "停止并保存录音",
            "record.pause": "暂停",
            "record.resume": "继续",
            "record.bookmark": "标记时间点",
            "record.stealth.enter": "进入全黑暗屏模式",
            "record.stealth.start": "以全黑暗屏开始录音",
            "record.call": "通话录音导入 / 免提通话模式",
            "record.audio_mode": "收音与降噪模式",
            "record.speech_lang": "语音识别语言",
            "record.ui_lang": "界面语言",
            "record.tag_location": "记录录音地点",
            "record.sleep_monitor": "打鼾与呼吸暂停迹象监测",
            "record.live_transcript": "实时转写",
            "sleep.title": "打鼾与呼吸暂停迹象分析",
            "sleep.scan": "扫描打鼾与呼吸暂停",
            "sleep.rescan": "重新扫描",
            "sleep.scanning": "正在扫描音频...",
            "sleep.prompt": "随时对此录音文件执行离线声学扫描，检测打鼾片段与 ≥10 秒疑似呼吸暂停迹象。",
            "sleep.snores": "打鼾次数",
            "sleep.pauses": "疑似呼吸暂停 (≥10秒)",
            "sleep.none": "未检测到明显打鼾或长时间呼吸暂停迹象。",
            "sleep.disclaimer": "仅供声学健康参考，非医疗诊断依据；如频繁出现呼吸暂停迹象请咨询专业医生。",
            "cc.label": "CC 字幕",
            "cc.waiting": "点击播放或下方任意逐字稿即可同步显示 CC 字幕。",
            "pip.title": "画中画 PiP 与后台通知控制",
            "pip.auto": "切去浏览网页或回消息时自动浮出 PiP",
            "pip.float_now": "开启浮动 PiP 窗口",
            "pip.close": "关闭 PiP",
            "pip.notif": "通知栏后台控制（暂停 / 标记 / 停止）",
            "detail.playback_dsp": "播放人声增强 / 降噪 / 空间音频",
            "detail.retranscribe": "重新识别转写",
            "detail.transcript": "逐字稿",
            "detail.peaks": "检测到的声音峰值",
            "detail.lock_now": "立即上锁",
            "detail.remove_passkey": "移除 Passkey 保护",
            "detail.require_passkey": "收听前需 Passkey 验证",
            "detail.passkey_required": "需要 Passkey 授权",
            "detail.passkey_desc": "此录音已单独加密保护，请验证身份后再收听音频与查看逐字稿。",
            "detail.unlock": "使用 Passkey 解锁",
            "detail.passkey_unlocked": "Passkey 已解锁",
            "detail.speech_ratio": "语音占比",
            "detail.no_location": "尚未标记地点",
            "detail.add_place": "添加地点",
            "detail.tag_place_title": "标记录音地点",
            "detail.tag_place_msg": "输入此录音的地点名称，便于在“地点”中自动归类。",
            "detail.yt_input": "YouTube 测试输入",
            "detail.hide_video": "隐藏视频",
            "detail.show_video": "显示视频",
            "detail.scan_unscanned": "扫描未识别区段",
            "detail.scan_off": "关闭扫描",
            "detail.not_scanned_title": "逐字稿尚未扫描",
            "detail.yt_scan_progress": "YouTube 逐字稿扫描进度",
            "detail.yt_scan_hint": "拖动时间轴到任意位置再按播放，即可优先从该处开始识别。",
            "detail.delete_confirm_msg": "这将从本机移除该录音、逐字稿及本地音频文件。",
            "detail.export_title": "导出逐字稿",
            "detail.export_md": "导出 Markdown",
            "detail.auto_detect_rec": "自动检测语种（推荐）",
            "detail.no_segments_title": "暂无逐字稿段落",
            "detail.no_segments_desc": "开启语音识别录音，或播放 YouTube 片段即可生成时间同步逐字稿。",
            "detail.search_transcript": "搜索逐字稿或讲者",
            "detail.refining": "正在使用 Apple SpeechAnalyzer 精修逐字稿...",
            "settings.capture_mode": "收音模式",
            "settings.active_input": "当前输入设备",
            "settings.airpods_mic": "AirPods / 系统麦克风模式",
            "settings.lang_speech": "语言与语音识别",
            "settings.dark_face": "暗屏显示风格",
            "settings.lan_bridge": "局域网远程与 Webapp 桥接",
            "settings.enable_lan": "启用局域网服务器 (_revox._tcp)",
            "settings.endpoint": "连接地址",
            "settings.live_remotes": "在线远程端",
            "settings.connected": "个已连接",
            "settings.status": "状态",
            "settings.copy_lan": "复制局域网地址给 Webapp 远程端",
            "settings.scan_qr": "从桌面 Webapp 扫码连接",
            "settings.pairing_security": "配对安全",
            "settings.passkey_approval": "启用 Passkey 授权（免输 PIN）",
            "settings.passkey_approval_desc": "Webapp 远程连接时直接通过 Face ID / Touch ID / Passkey 确认授权。",
            "settings.authorized_remotes": "已授权远程设备",
            "settings.revoke_remotes": "撤销所有已配对设备",
            "settings.pin_fallback": "允许可选 4 位 PIN 备用",
            "settings.optional_pin": "备用 PIN 码",
            "settings.rotate_pin": "刷新 PIN 码",
            "settings.mcp_integration": "MCP Pages 集成",
            "settings.mcp_desc": "通过 MCP Pages 从 Claude Code 或 Antigravity 控制 ReVox：",
            "people.empty_title": "暂无匹配的声纹人物",
            "people.empty_desc": "录制多人对话后，系统会自动跨录音归类同一讲者。",
            "people.section": "跨录音人物声纹库",
            "people.search": "搜索人物、P1、男声、女声...",
            "people.rename_title": "重命名人物",
            "people.rename_msg": "更新后的名称会同步应用到包含该声音的所有录音。",
            "people.summary": "声纹摘要",
            "people.voice_est": "声线推测",
            "people.avg_pitch": "平均基频",
            "people.appearances": "出现次数",
            "people.total_time": "累计发言时间",
            "people.recordings_of": "相关录音",
            "people.first_spoke": "首次发言",
            "people.sessions_unit": "条录音",
            "places.map": "录音地图",
            "places.empty_title": "暂无含地点的录音",
            "places.empty_desc": "开启“记录录音地点”后，录音将像相册一样按地点自动分组。",
            "places.search": "搜索城市、区域或地点...",
            "places.location": "地点",
            "places.coords": "经纬度",
            "places.recordings": "录音数量",
            "places.total_audio": "累计时长",
            "places.recordings_at": "该地点的录音",
            "places.count_unit": "条",
            "yt.title": "YouTube 测试输入",
            "yt.presets": "内置测试示例（已预扫官方 CC）",
            "yt.url_section": "YouTube 链接",
            "yt.custom_title": "自定义标题（选填）",
            "yt.scan_on_play": "播放时实时扫描 App 音频（自定义链接）",
            "yt.ref_captions": "官方参考 SRT / VTT 字幕（选填）",
            "call.title": "通话录音",
            "call.status": "实时通话状态 (CallKit)",
            "call.phone_state": "通话状态",
            "call.sandbox_note": "iOS 沙盒限制第三方应用直接采集蜂窝通话语音流。你可以导入 iOS 18+ 内置通话录音以获得完整时间轴、讲者分离和 Passkey 保护，或开启免提通话模式录制。",
            "call.opt1": "方式一：导入 iOS 通话录音 (.m4a / .wav / .mp3)",
            "call.call_title_hint": "通话标题（选填，例如：客户沟通）",
            "call.protect_passkey": "使用 Passkey 保护通话录音",
            "call.import_btn": "从文件 / 备忘录 / 语音备忘录导入",
            "call.analyzing": "正在分析通话音频与人声...",
            "call.opt2": "方式二：免提 / 桌面 VoIP 通话暗屏录制",
            "call.opt2_desc": "将通话切换至免提后启动暗屏录音，ReVox 会自动区分双方声音为 Speaker A / B。",
            "call.start_speakerphone": "以暗屏模式开始免提通话录音",
            "stealth.hold_hint": "长按锁图标退出暗屏 · 双击屏幕标记时间点",
            "stealth.keep_holding": "继续按住以退出暗屏",
            "stealth.marked": "已标记",
            "stealth.pure_black": "纯黑画面",
            "stealth.dim_clock": "微光时钟",
            "rescan.title": "选择语种重新扫描",
            "rescan.pick_languages": "选择多语种 / 其他语言重扫...",
            "rescan.primary_langs": "常用语种",
            "rescan.more_langs": "其他语言",
            "rescan.custom_section": "自定义语言代码 (BCP-47)",
            "rescan.custom_placeholder": "例如 es-MX、ru-RU、hi-IN、ar-SA",
            "rescan.custom_add": "添加",
            "rescan.mode_section": "多语言扫描模式",
            "rescan.mode_auto_best": "从所选语言中自动判定最佳语种",
            "rescan.mode_bilingual": "双语 / 混语分段扫描",
            "rescan.mode_bilingual_desc": "每隔约 22 秒分别评估所选语言，适合中英夹杂或跨语言对话录音。",
            "rescan.clear_first": "重扫前先清除原有逐字稿",
            "rescan.start_btn": "开始重新扫描",
            "rescan.selected_count": "种语言已选",
            "rescan.priority_header": "优先顺序（长按拖动排序）",
            "rescan.priority_hint": "排在最前面的语言将优先识别；长按并上下拖动即可调整优先级。",
            "rescan.add_or_reorder": "添加或排序优先语言…",
            "segment.change_lang": "指定此句语种",
            "segment.change_speaker": "重选讲者",
            "segment.new_speaker": "新建讲者",
            "segment.rescanning": "正在重新识别该片段...",
            "segment.edit_lang_tap": "点击修改或添加语言",
            "speaker.edit_profile": "编辑说话人名称与头像",
            "speaker.name_label": "显示名称",
            "speaker.avatar_section": "头像",
            "speaker.choose_photo": "从相册选择照片",
            "speaker.remove_photo": "移除照片",
            "speaker.emoji_presets": "快捷图标",
            "speaker.voice_type": "声音特征",
            "speaker.filter_all": "全部",
            "multiselect.select": "多选",
            "multiselect.select_all": "全选当前筛选",
            "multiselect.clear": "取消全选",
            "multiselect.selected_count": "已选",
            "multiselect.batch_rescan": "重扫／语言",
            "multiselect.batch_speaker": "指定人物",
            "timeline.zoom_reset": "重置缩放",
            "speaker.habitual_langs": "习惯用语语言",
            "speaker.habitual_hint": "当此人物发言时会优先识别这些语言，同时结合当场对谈的主要语言动态修正。",
            "context.auto_refine": "按人物习惯与上下文修正",
            "context.refined_badge": "已按上下文修正",
            "segment.restore_speaker": "还原原始说话人",
            "skip.mode_label": "播放跳过",
            "skip.off": "正常播放",
            "skip.silence": "跳过静音",
            "skip.speech_only": "仅播说话",
            "import.audio_file": "导入音频并扫描识别",
            "import.voice_memos": "从“语音备忘录”导入",
            "import.vm_sheet_title": "从 Apple 语音备忘录导入",
            "import.vm_step1": "1. 打开 Apple“语音备忘录”，点击任意录音旁的 ···。",
            "import.vm_step2": "2. 点击“共享”→ 直接选择“ReVox”（若未显示请滑到最右侧点“更多 ···”）。",
            "import.vm_step3": "3. 将自动打开 ReVox 导入音频、生成三色声纹并本地扫描逐字稿。",
            "import.vm_why": "iOS 将语音备忘录保存在独立沙盒中，不会出现在“文件”选择器里；通过“共享 → ReVox”或存储到“我的 iPhone → ReVox”文件夹即可一键导入。",
            "import.browse_files": "从“文件”选择音频 (.m4a / .mp3 / .wav)",
            "import.inbox_btn": "扫描“我的 iPhone → ReVox”文件夹",
            "import.analyzing_waveform": "正在分析声纹与说话人...",
            "import.scanning_audio": "正在扫描并识别逐字稿...",
            "import.failed": "无法导入音频文件",
            "settings.compression_section": "实时录音压缩率",
            "settings.compression_preset": "压缩效率模式",
            "settings.compression_est": "预估存储占用",
            "settings.compression_footer": "录音时实时编码压缩为 M4A，大幅节省存储空间，同时保留本地语音识别准确度。",
            "compression.ultra_compact": "极致省空间（AAC 24 kbps）",
            "compression.voice_efficient": "语音高效（AAC 48 kbps · 推荐）",
            "compression.balanced": "均衡音质（AAC 96 kbps）",
            "compression.lossless": "无损归档（ALAC）",
            "filter.people": "按人物筛选",
            "filter.places": "按地点筛选",
            "filter.all": "全部"
        ],
        .ja: [
            "tab.record": "録音",
            "tab.library": "録音一覧",
            "tab.albums": "人物・場所",
            "tab.settings": "設定",
            "tab.people": "人物",
            "tab.places": "場所",
            "tab.remote": "リモート",
            "common.done": "完了",
            "common.cancel": "キャンセル",
            "common.save": "保存",
            "common.edit": "編集",
            "common.delete": "削除",
            "common.close": "閉じる",
            "common.clear": "クリア",
            "common.hide": "隠す",
            "common.more": "その他",
            "common.rename": "名前を変更",
            "common.details": "詳細",
            "common.export": "書き出し",
            "common.import": "読み込み",
            "common.sample": "サンプル",
            "common.lines": "行",
            "common.next": "次へ",
            "common.prev": "前へ",
            "activity.all": "すべて",
            "activity.speech": "音声",
            "activity.movement": "物音",
            "activity.quiet": "静寂",
            "timeline.play": "再生",
            "timeline.pause": "一時停止",
            "timeline.skip_silence": "無音をスキップ",
            "timeline.scanned": "スキャン済",
            "timeline.scanning": "スキャン中",
            "voice.male": "男性声",
            "voice.female": "女性声",
            "voice.neutral": "中性",
            "audio.standard": "標準",
            "audio.voice_focus": "声フォーカス",
            "audio.spatial": "空間オーディオ",
            "audio.original": "オリジナル",
            "audio.denoise": "ノイズ低減",
            "search.library": "録音・文字起こし・人物・場所を検索",
            "dock.stealth": "暗転",
            "dock.recording_banner": "録音中 · タップして開く",
            "list.empty_title": "録音がありません",
            "list.empty_desc": "下の赤い録音ボタンをタップして最初の録音を開始してください。",
            "list.select_title": "録音を選択",
            "list.select_desc": "赤いボタンで録音を開始するか、一覧から録音を選択してください。",
            "list.rescan": "再スキャン",
            "list.clear_rescan": "文字起こしを消去して再スキャン",
            "list.delete_recording": "録音を削除",
            "list.downloading_model": "音声モデルをダウンロード中",
            "list.not_scanned": "未スキャン · 再生で文字起こし開始",
            "list.yt_scanned": "YouTube 文字起こし済",
            "list.no_transcript_yet": "文字起こしはまだありません。詳細を開いて実行できます。",
            "list.live_placeholder": "そのまま話してください — バックグラウンドや暗転中でもリアルタイム字幕が表示されます。",
            "record.ready": "バックグラウンド録音待機中",
            "record.active": "録音中 · バックグラウンド有効",
            "record.paused": "一時停止中",
            "record.start": "録音を開始",
            "record.stop": "録音を停止して保存",
            "record.pause": "一時停止",
            "record.resume": "再開",
            "record.bookmark": "ブックマーク",
            "record.stealth.enter": "暗転ステルス画面へ",
            "record.stealth.start": "暗転画面で録音を開始",
            "record.call": "通話録音インポート / スピーカー通話",
            "record.audio_mode": "収音・ノイズ低減モード",
            "record.speech_lang": "音声認識言語",
            "record.ui_lang": "表示言語",
            "record.tag_location": "録音場所を記録",
            "record.sleep_monitor": "いびき・無呼吸兆候モニター",
            "record.live_transcript": "リアルタイム文字起こし",
            "sleep.title": "いびき・呼吸停止兆候レポート",
            "sleep.scan": "いびき・無呼吸をスキャン",
            "sleep.rescan": "再スキャン",
            "sleep.scanning": "音声を解析中...",
            "sleep.prompt": "録音後にいつでもオンデマンドでいびきや10秒以上の呼吸停止兆候を解析できます。",
            "sleep.snores": "いびき回数",
            "sleep.pauses": "呼吸停止兆候 (10秒以上)",
            "sleep.none": "いびきや長時間の呼吸停止兆候は検出されませんでした。",
            "sleep.disclaimer": "音響ベースの参考指標であり医療診断ではありません。症状が続く場合は専門医にご相談ください。",
            "cc.label": "CC 字幕",
            "cc.waiting": "再生するか下の行をタップすると同期 CC 字幕が表示されます。",
            "pip.title": "ピクチャ・イン・ピクチャ & 通知コントロール",
            "pip.auto": "別アプリへ切替時に自動で PiP 表示",
            "pip.float_now": "PiP ウィンドウを表示",
            "pip.close": "PiP を終了",
            "pip.notif": "通知センター操作（一時停止 / マーカー / 停止）",
            "detail.playback_dsp": "再生DSP・空間オーディオ",
            "detail.retranscribe": "再文字起こし",
            "detail.transcript": "文字起こし",
            "detail.peaks": "検出された音声・物音ピーク",
            "detail.lock_now": "今すぐロック",
            "detail.remove_passkey": "Passkey ロックを解除",
            "detail.require_passkey": "再生時に Passkey 認証を要求",
            "detail.passkey_required": "Passkey 認証が必要です",
            "detail.passkey_desc": "この録音は個別に保護されています。音声の再生と文字起こしの閲覧には認証が必要です。",
            "detail.unlock": "Passkey でロック解除",
            "detail.passkey_unlocked": "Passkey 解除済",
            "detail.speech_ratio": "発話率",
            "detail.no_location": "場所未設定",
            "detail.add_place": "場所を追加",
            "detail.tag_place_title": "録音場所をタグ付け",
            "detail.tag_place_msg": "場所名を設定すると「場所」タブで自動的に分類されます。",
            "detail.yt_input": "YouTube テスト入力",
            "detail.hide_video": "動画を隠す",
            "detail.show_video": "動画を表示",
            "detail.scan_unscanned": "未スキャン区間を解析",
            "detail.scan_off": "スキャン OFF",
            "detail.not_scanned_title": "文字起こし未スキャン",
            "detail.yt_scan_progress": "YouTube 文字起こし進捗",
            "detail.yt_scan_hint": "見たい位置にシークして再生すると、その位置から優先的に文字起こしします。",
            "detail.delete_confirm_msg": "この録音・文字起こし・ローカル音声ファイルが端末から削除されます。",
            "detail.export_title": "文字起こしを書き出す",
            "detail.export_md": "Markdown を書き出す",
            "detail.auto_detect_rec": "言語を自動判定（推奨）",
            "detail.no_segments_title": "文字起こしがありません",
            "detail.no_segments_desc": "音声認識オンで録音するか、YouTube 区間を再生するとタイムスタンプ付き字幕が表示されます。",
            "detail.search_transcript": "文字起こし・話者を検索",
            "detail.refining": "Apple SpeechAnalyzer で高精度に清書中...",
            "settings.capture_mode": "収音モード",
            "settings.active_input": "現在の入力",
            "settings.airpods_mic": "AirPods / システムマイクモード",
            "settings.lang_speech": "言語と音声認識",
            "settings.dark_face": "暗転画面デザイン",
            "settings.lan_bridge": "LAN リモート & Webapp 連携",
            "settings.enable_lan": "LAN サーバーを有効化 (_revox._tcp)",
            "settings.endpoint": "接続エンドポイント",
            "settings.live_remotes": "接続中リモート",
            "settings.connected": "台接続中",
            "settings.status": "ステータス",
            "settings.copy_lan": "Webapp 用の LAN URL をコピー",
            "settings.scan_qr": "デスクトップ Webapp からスキャン",
            "settings.pairing_security": "ペアリングセキュリティ",
            "settings.passkey_approval": "Passkey 承認を使用（PIN 不要）",
            "settings.passkey_approval_desc": "Webapp 接続時に PIN 入力の代わりに Face ID / Touch ID / Passkey で承認します。",
            "settings.authorized_remotes": "承認済リモート",
            "settings.revoke_remotes": "ペアリングをすべて解除",
            "settings.pin_fallback": "4桁 PIN フォールバックを許可",
            "settings.optional_pin": "予備 PIN",
            "settings.rotate_pin": "PIN を更新",
            "settings.mcp_integration": "MCP Pages 連携",
            "settings.mcp_desc": "Claude Code や Antigravity から MCP Pages 経由で ReVox を操作できます:",
            "people.empty_title": "一致する話者がいません",
            "people.empty_desc": "複数人の会話を録音すると、録音をまたいで話者が自動分類されます。",
            "people.section": "録音横断の話者プロフィール",
            "people.search": "名前、P1、男性声、女性声で検索...",
            "people.rename_title": "話者名を変更",
            "people.rename_msg": "この名前は該当するすべての録音に反映されます。",
            "people.summary": "声紋サマリー",
            "people.voice_est": "声質推定",
            "people.avg_pitch": "平均ピッチ",
            "people.appearances": "登場回数",
            "people.total_time": "合計発話時間",
            "people.recordings_of": "関連する録音",
            "people.first_spoke": "最初の発話",
            "people.sessions_unit": "件の録音",
            "places.map": "録音マップ",
            "places.empty_title": "位置情報付きの録音がありません",
            "places.empty_desc": "「録音場所を記録」を有効にすると、写真アプリのように場所ごとに整理されます。",
            "places.search": "都市・エリア・施設名で検索...",
            "places.location": "場所",
            "places.coords": "座標",
            "places.recordings": "録音数",
            "places.total_audio": "合計時間",
            "places.recordings_at": "この場所の録音",
            "places.count_unit": "件",
            "yt.title": "YouTube テスト入力",
            "yt.presets": "テストプリセット（公式 CC 済）",
            "yt.url_section": "YouTube URL",
            "yt.custom_title": "カスタムタイトル（任意）",
            "yt.scan_on_play": "再生時にアプリ音声を直接スキャン（カスタム URL）",
            "yt.ref_captions": "公式参考 SRT / VTT 字幕（任意）",
            "call.title": "通話録音",
            "call.status": "通話ステータス (CallKit)",
            "call.phone_state": "通話状態",
            "call.sandbox_note": "iOS の仕様上、サードパーティ製アプリが携帯通話の音声を直接取得することはできません。iOS 18+ 標準の通話録音をインポートするか、スピーカー通話モードで録音してください。",
            "call.opt1": "方法1 — iOS 通話録音ファイルを読み込む (.m4a / .wav / .mp3)",
            "call.call_title_hint": "通話タイトル（任意）",
            "call.protect_passkey": "Passkey で通話を保護",
            "call.import_btn": "ファイル / メモ / ボイスメモから読み込む",
            "call.analyzing": "通話音声と話者を解析中...",
            "call.opt2": "方法2 — スピーカー / VoIP 通話の暗転録音",
            "call.opt2_desc": "スピーカー通話に切り替えて暗転録音を開始すると、自動的に Speaker A / B に分離します。",
            "call.start_speakerphone": "暗転画面でスピーカー通話録音を開始",
            "stealth.hold_hint": "ロック長押しで解除 · ダブルタップでマーカー",
            "stealth.keep_holding": "そのまま押し続けて暗転を解除",
            "stealth.marked": "マーク済",
            "stealth.pure_black": "ピュアブラック",
            "stealth.dim_clock": "微光時計",
            "rescan.title": "言語を選んで再スキャン",
            "rescan.pick_languages": "複数言語・他の言語を指定して再スキャン...",
            "rescan.primary_langs": "主要言語",
            "rescan.more_langs": "その他の言語",
            "rescan.custom_section": "カスタム言語コード (BCP-47)",
            "rescan.custom_placeholder": "例: es-MX, ru-RU, hi-IN, ar-SA",
            "rescan.custom_add": "追加",
            "rescan.mode_section": "多言語スキャンモード",
            "rescan.mode_auto_best": "選択した言語から最適な言語を自動選択",
            "rescan.mode_bilingual": "バイリンガル / 混在区間スキャン",
            "rescan.mode_bilingual_desc": "約22秒ごとに選択言語を評価し、日英混在などの会話もそのまま正確に文字起こしします。",
            "rescan.clear_first": "再スキャン前に既存テキストを消去",
            "rescan.start_btn": "再スキャンを開始",
            "rescan.selected_count": "言語を選択中",
            "rescan.priority_header": "優先順位（長押しドラッグで並べ替え）",
            "rescan.priority_hint": "上位の言語から優先的に認識します。長押しして上下にドラッグできます。",
            "rescan.add_or_reorder": "優先言語を追加・並べ替え…",
            "segment.change_lang": "この行の言語を指定",
            "segment.change_speaker": "話者を変更",
            "segment.new_speaker": "新しい話者を追加",
            "segment.rescanning": "この区間を再認識中...",
            "segment.edit_lang_tap": "タップして言語を変更・追加",
            "speaker.edit_profile": "話者の名前とアバターを編集",
            "speaker.name_label": "表示名",
            "speaker.avatar_section": "アバター",
            "speaker.choose_photo": "写真を選択",
            "speaker.remove_photo": "写真を削除",
            "speaker.emoji_presets": "クイックアイコン",
            "speaker.voice_type": "声質",
            "speaker.filter_all": "すべて",
            "multiselect.select": "選択",
            "multiselect.select_all": "絞り込み全選択",
            "multiselect.clear": "選択解除",
            "multiselect.selected_count": "件選択",
            "multiselect.batch_rescan": "言語・再スキャン",
            "multiselect.batch_speaker": "話者を変更",
            "timeline.zoom_reset": "ズームリセット",
            "speaker.habitual_langs": "よく使う言語",
            "speaker.habitual_hint": "この話者が話す際に優先認識し、その場の会話の主要言語も考慮して動的に補正します。",
            "context.auto_refine": "話者習慣と文脈で補正",
            "context.refined_badge": "文脈で補正済み",
            "segment.restore_speaker": "元の話者に戻す",
            "skip.mode_label": "無音スキップ",
            "skip.off": "通常再生",
            "skip.silence": "無音スキップ",
            "skip.speech_only": "発話のみ",
            "import.audio_file": "音声ファイルを読み込み・解析",
            "import.voice_memos": "「ボイスメモ」から読み込む",
            "import.vm_sheet_title": "Apple ボイスメモから読み込む",
            "import.vm_step1": "1. Apple「ボイスメモ」を開き、録音の ··· をタップします。",
            "import.vm_step2": "2. 「共有」→ アプリ一覧から「ReVox」を選択（見つからない場合は右端の「その他 ···」）。",
            "import.vm_step3": "3. ReVox が自動で開き、波形解析とオンデバイス文字起こしを開始します。",
            "import.vm_why": "iOS の仕様によりボイスメモは「ファイル」ピッカーに表示されません。「共有 → ReVox」または「この iPhone 内 → ReVox」フォルダへ保存すると直接読み込めます。",
            "import.browse_files": "「ファイル」から音声を選択 (.m4a / .mp3 / .wav)",
            "import.inbox_btn": "「この iPhone 内 → ReVox」フォルダをスキャン",
            "import.analyzing_waveform": "波形と話者を解析中...",
            "import.scanning_audio": "文字起こしスキャン中...",
            "import.failed": "音声ファイルを読み込めません",
            "settings.compression_section": "リアルタイム録音圧縮率",
            "settings.compression_preset": "圧縮プロファイル",
            "settings.compression_est": "容量目安",
            "settings.compression_footer": "録音中にリアルタイムで M4A へ高効率圧縮し、オンデバイス認識の精度を保ちながら容量を節約します。",
            "compression.ultra_compact": "超省容量（AAC 24 kbps）",
            "compression.voice_efficient": "音声高効率（AAC 48 kbps・推奨）",
            "compression.balanced": "バランス音質（AAC 96 kbps）",
            "compression.lossless": "スタジオロスレス（ALAC）",
            "filter.people": "人物で絞り込む",
            "filter.places": "場所で絞り込む",
            "filter.all": "すべて"
        ],
        .ko: [
            "tab.record": "녹음",
            "tab.library": "녹음 목록",
            "tab.albums": "인물·장소",
            "tab.settings": "설정",
            "tab.people": "인물",
            "tab.places": "장소",
            "tab.remote": "원격",
            "common.done": "완료",
            "common.cancel": "취소",
            "common.save": "저장",
            "common.edit": "편집",
            "common.delete": "삭제",
            "common.close": "닫기",
            "common.clear": "지우기",
            "common.hide": "숨기기",
            "common.more": "더보기",
            "common.rename": "이름 변경",
            "common.details": "상세",
            "common.export": "내보내기",
            "common.import": "가져오기",
            "common.sample": "샘플",
            "common.lines": "줄",
            "common.next": "다음",
            "common.prev": "이전",
            "activity.all": "전체",
            "activity.speech": "음성",
            "activity.movement": "움직임",
            "activity.quiet": "고요",
            "timeline.play": "재생",
            "timeline.pause": "일시정지",
            "timeline.skip_silence": "무음 건너뛰기",
            "timeline.scanned": "스캔 완료",
            "timeline.scanning": "스캔 중",
            "voice.male": "남성",
            "voice.female": "여성",
            "voice.neutral": "중성",
            "audio.standard": "표준",
            "audio.voice_focus": "음성 집중",
            "audio.spatial": "공간 음향",
            "audio.original": "원음",
            "audio.denoise": "노이즈 제거",
            "search.library": "녹음, 스크립트, 인물, 장소 검색",
            "dock.stealth": "다크",
            "dock.recording_banner": "녹음 중 · 탭하여 열기",
            "list.empty_title": "녹음 없음",
            "list.empty_desc": "아래 빨간 녹음 버튼을 눌러 첫 녹음을 시작하세요.",
            "list.select_title": "녹음을 선택하세요",
            "list.select_desc": "빨간 버튼으로 녹음을 시작하거나 저장된 항목을 선택하세요.",
            "list.rescan": "다시 스캔",
            "list.clear_rescan": "스크립트 지우고 다시 스캔",
            "list.delete_recording": "녹음 삭제",
            "list.downloading_model": "음성 모델 다운로드 중",
            "list.not_scanned": "미스캔 · 재생 시 자동 받아쓰기",
            "list.yt_scanned": "YouTube 스크립트 스캔됨",
            "list.no_transcript_yet": "아직 스크립트가 없습니다. 상세 페이지에서 시작하세요.",
            "list.live_placeholder": "자연스럽게 말씀하세요 — 백그라운드나 다크 스크린에서도 실시간 자막이 표시됩니다.",
            "record.ready": "백그라운드 녹음 준비됨",
            "record.active": "녹음 중 · 백그라운드 활성",
            "record.paused": "일시 정지됨",
            "record.start": "녹음 시작",
            "record.stop": "녹음 중지 및 저장",
            "record.pause": "일시 정지",
            "record.resume": "재개",
            "record.bookmark": "북마크",
            "record.stealth.enter": "다크 스크린 스텔스 진입",
            "record.stealth.start": "다크 스크린으로 녹음 시작",
            "record.call": "통화 녹음 가져오기 / 스피커폰 모드",
            "record.audio_mode": "오디오 및 노이즈 감소 모드",
            "record.speech_lang": "음성 인식 언어",
            "record.ui_lang": "앱 언어",
            "record.tag_location": "녹음 위치 기록",
            "record.sleep_monitor": "코골이 및 무호흡 징후 감지",
            "record.live_transcript": "실시간 자막",
            "sleep.title": "코골이 및 호흡 정지 징후 분석",
            "sleep.scan": "코골이·호흡 정지 스캔",
            "sleep.rescan": "다시 스캔",
            "sleep.scanning": "오디오 스캔 중...",
            "sleep.prompt": "녹음 후 언제든 이 파일에서 코골이 구간과 10초 이상 호흡 정지 징후를 스캔할 수 있습니다.",
            "sleep.snores": "코골이 횟수",
            "sleep.pauses": "호흡 정지 징후 (10초 이상)",
            "sleep.none": "뚜렷한 코골이나 장시간 호흡 정지 징후가 감지되지 않았습니다.",
            "sleep.disclaimer": "음향 기반 참고 지표이며 의료 진단이 아닙니다. 증상이 반복되면 전문의와 상담하세요.",
            "cc.label": "CC 자막",
            "cc.waiting": "재생하거나 아래 대사를 탭하면 실시간 CC 자막이 표시됩니다.",
            "pip.title": "화면 속 화면(PiP) 및 알림 제어",
            "pip.auto": "다른 앱으로 전환 시 자동 PiP 띄우기",
            "pip.float_now": "PiP 창 띄우기",
            "pip.close": "PiP 닫기",
            "pip.notif": "알림 센터 제어 (일시정지 / 북마크 / 중지)",
            "detail.playback_dsp": "재생 음성 집중 / 노이즈 제거 / 공간 음향",
            "detail.retranscribe": "다시 받아쓰기",
            "detail.transcript": "스크립트",
            "detail.peaks": "감지된 소리 피크",
            "detail.lock_now": "지금 잠그기",
            "detail.remove_passkey": "Passkey 보호 해제",
            "detail.require_passkey": "재생 시 Passkey 인증 요구",
            "detail.passkey_required": "Passkey 인증 필요",
            "detail.passkey_desc": "이 녹음은 개별 보호되어 있습니다. 오디오 재생과 스크립트 보기를 위해 인증하세요.",
            "detail.unlock": "Passkey로 잠금 해제",
            "detail.passkey_unlocked": "Passkey 잠금 해제됨",
            "detail.speech_ratio": "음성 비율",
            "detail.no_location": "위치 태그 없음",
            "detail.add_place": "장소 추가",
            "detail.tag_place_title": "녹음 장소 태그",
            "detail.tag_place_msg": "장소 이름을 입력하면 '장소' 탭에서 자동으로 분류됩니다.",
            "detail.yt_input": "YouTube 테스트 입력",
            "detail.hide_video": "영상 숨기기",
            "detail.show_video": "영상 보기",
            "detail.scan_unscanned": "미스캔 구간 분석",
            "detail.scan_off": "스캔 끄기",
            "detail.not_scanned_title": "스크립트 미스캔",
            "detail.yt_scan_progress": "YouTube 스크립트 스캔 진행률",
            "detail.yt_scan_hint": "원하는 위치로 이동 후 재생하면 해당 위치부터 우선 받아쓰기합니다.",
            "detail.delete_confirm_msg": "이 녹음, 스크립트 및 기기 내 로컬 오디오 파일이 삭제됩니다.",
            "detail.export_title": "스크립트 내보내기",
            "detail.export_md": "Markdown 내보내기",
            "detail.auto_detect_rec": "언어 자동 감지 (추천)",
            "detail.no_segments_title": "스크립트 없음",
            "detail.no_segments_desc": "음성 인식을 켜고 녹음하거나 YouTube 구간을 재생하면 시간 동기화 자막이 생성됩니다.",
            "detail.search_transcript": "스크립트 또는 화자 검색",
            "detail.refining": "Apple SpeechAnalyzer로 정밀 보정 중...",
            "settings.capture_mode": "녹음 모드",
            "settings.active_input": "현재 입력",
            "settings.airpods_mic": "AirPods / 시스템 마이크 모드",
            "settings.lang_speech": "언어 및 음성 인식",
            "settings.dark_face": "다크 스크린 스타일",
            "settings.lan_bridge": "LAN 원격 및 Webapp 브리지",
            "settings.enable_lan": "LAN 서버 활성화 (_revox._tcp)",
            "settings.endpoint": "연결 주소",
            "settings.live_remotes": "연결된 원격",
            "settings.connected": "개 연결됨",
            "settings.status": "상태",
            "settings.copy_lan": "Webapp 원격용 LAN URL 복사",
            "settings.scan_qr": "데스크톱 Webapp에서 QR 스캔",
            "settings.pairing_security": "페어링 보안",
            "settings.passkey_approval": "Passkey 승인 사용 (PIN 불필요)",
            "settings.passkey_approval_desc": "Webapp 연결 시 PIN 입력 대신 Face ID / Touch ID / Passkey로 승인합니다.",
            "settings.authorized_remotes": "승인된 원격 기기",
            "settings.revoke_remotes": "페어링 모두 해제",
            "settings.pin_fallback": "선택적 4자리 PIN 허용",
            "settings.optional_pin": "보조 PIN",
            "settings.rotate_pin": "PIN 새로고침",
            "settings.mcp_integration": "MCP Pages 연동",
            "settings.mcp_desc": "Claude Code 또는 Antigravity에서 MCP Pages로 ReVox를 제어할 수 있습니다:",
            "people.empty_title": "일치하는 화자가 없습니다",
            "people.empty_desc": "여러 사람이 대화하는 녹음을 진행하면 자동으로 화자별로 분류됩니다.",
            "people.section": "전체 녹음 화자 프로필",
            "people.search": "이름, P1, 남성, 여성 검색...",
            "people.rename_title": "화자 이름 변경",
            "people.rename_msg": "변경된 이름은 해당 화자가 등장하는 모든 녹음에 반영됩니다.",
            "people.summary": "성문 요약",
            "people.voice_est": "음성 추정",
            "people.avg_pitch": "평균 피치",
            "people.appearances": "등장 횟수",
            "people.total_time": "총 발화 시간",
            "people.recordings_of": "관련 녹음",
            "people.first_spoke": "첫 발화",
            "people.sessions_unit": "개 녹음",
            "places.map": "녹음 지도",
            "places.empty_title": "위치 태그된 녹음 없음",
            "places.empty_desc": "'녹음 위치 기록'을 켜면 사진 앱처럼 장소별로 자동 정리됩니다.",
            "places.search": "도시, 지역 또는 장소 검색...",
            "places.location": "위치",
            "places.coords": "좌표",
            "places.recordings": "녹음 수",
            "places.total_audio": "총 오디오 시간",
            "places.recordings_at": "이 장소의 녹음",
            "places.count_unit": "개",
            "yt.title": "YouTube 테스트 입력",
            "yt.presets": "테스트 프리셋 (공식 CC 완료)",
            "yt.url_section": "YouTube URL",
            "yt.custom_title": "사용자 지정 제목 (선택)",
            "yt.scan_on_play": "재생 시 앱 오디오 직접 스캔 (사용자 URL)",
            "yt.ref_captions": "공식 참고 SRT / VTT 자막 (선택)",
            "call.title": "통화 녹음",
            "call.status": "실시간 통화 상태 (CallKit)",
            "call.phone_state": "통화 상태",
            "call.sandbox_note": "iOS 보안 정책상 서드파티 앱은 이동통신 음성 스트림을 직접 캡처할 수 없습니다. iOS 18+ 기본 통화 녹음을 가져오거나 스피커폰 모드로 녹음하세요.",
            "call.opt1": "방법 1 — iOS 통화 녹음 가져오기 (.m4a / .wav / .mp3)",
            "call.call_title_hint": "통화 제목 (선택)",
            "call.protect_passkey": "Passkey로 통화 보호",
            "call.import_btn": "파일 / 메모 / 음성 메모에서 가져오기",
            "call.analyzing": "통화 오디오 및 화자 분석 중...",
            "call.opt2": "방법 2 — 스피커폰 / VoIP 통화 다크 스크린 녹음",
            "call.opt2_desc": "스피커폰으로 전환 후 다크 스크린 녹음을 시작하면 자동으로 Speaker A / B로 분리됩니다.",
            "call.start_speakerphone": "다크 스크린으로 스피커폰 통화 녹음 시작",
            "stealth.hold_hint": "잠금 길게 눌러 종료 · 두 번 탭해 북마크",
            "stealth.keep_holding": "계속 눌러 다크 스크린 종료",
            "stealth.marked": "북마크됨",
            "stealth.pure_black": "퓨어 블랙",
            "stealth.dim_clock": "희미한 시계",
            "rescan.title": "언어 선택 후 다시 스캔",
            "rescan.pick_languages": "여러 언어 / 기타 언어 선택해 다시 스캔...",
            "rescan.primary_langs": "주요 언어",
            "rescan.more_langs": "기타 언어",
            "rescan.custom_section": "사용자 지정 언어 코드 (BCP-47)",
            "rescan.custom_placeholder": "예: es-MX, ru-RU, hi-IN, ar-SA",
            "rescan.custom_add": "추가",
            "rescan.mode_section": "다국어 스캔 모드",
            "rescan.mode_auto_best": "선택한 언어 중 최적 언어 자동 선택",
            "rescan.mode_bilingual": "이중언어 / 혼합 구간 스캔",
            "rescan.mode_bilingual_desc": "약 22초 단위로 선택한 언어를 평가해 한·영 혼용 대화도 정확하게 받아씁니다.",
            "rescan.clear_first": "다시 스캔 전 기존 스크립트 지우기",
            "rescan.start_btn": "다시 스캔 시작",
            "rescan.selected_count": "개 언어 선택됨",
            "rescan.priority_header": "우선순위 (길게 눌러 드래그 정렬)",
            "rescan.priority_hint": "위쪽 언어부터 우선 인식됩니다. 길게 눌러 위아래로 순서를 바꾸세요.",
            "rescan.add_or_reorder": "우선 언어 추가 및 순서 변경…",
            "segment.change_lang": "이 구간 언어 지정",
            "segment.change_speaker": "화자 변경",
            "segment.new_speaker": "새 화자 추가",
            "segment.rescanning": "이 구간 다시 받아쓰는 중...",
            "segment.edit_lang_tap": "탭하여 언어 변경 또는 추가",
            "speaker.edit_profile": "화자 이름 및 아바타 편집",
            "speaker.name_label": "표시 이름",
            "speaker.avatar_section": "아바타",
            "speaker.choose_photo": "사진 선택",
            "speaker.remove_photo": "사진 제거",
            "speaker.emoji_presets": "빠른 아이콘",
            "speaker.voice_type": "음성 유형",
            "speaker.filter_all": "전체",
            "multiselect.select": "다중 선택",
            "multiselect.select_all": "필터 전체 선택",
            "multiselect.clear": "선택 해제",
            "multiselect.selected_count": "개 선택",
            "multiselect.batch_rescan": "언어/재스캔",
            "multiselect.batch_speaker": "화자 지정",
            "timeline.zoom_reset": "확대 재설정",
            "speaker.habitual_langs": "주로 사용하는 언어",
            "speaker.habitual_hint": "이 화자가 말할 때 우선 인식하며, 현재 대화의 주 언어도 함께 반영해 실시간 보정합니다.",
            "context.auto_refine": "화자 습관 및 문맥 보정",
            "context.refined_badge": "문맥 보정됨",
            "segment.restore_speaker": "원래 화자로 복원",
            "skip.mode_label": "건너뛰기",
            "skip.off": "일반 재생",
            "skip.silence": "무음 건너뛰기",
            "skip.speech_only": "음성만 재생",
            "import.audio_file": "오디오 파일 가져오기 및 스캔",
            "import.voice_memos": "'음성 메모'에서 가져오기",
            "import.vm_sheet_title": "Apple 음성 메모에서 가져오기",
            "import.vm_step1": "1. Apple '음성 메모'를 열고 녹음 항목의 ··· 버튼을 누르세요.",
            "import.vm_step2": "2. '공유' → 앱 목록에서 'ReVox'를 선택하세요(안 보이면 오른쪽 끝 '더 보기 ···').",
            "import.vm_step3": "3. ReVox가 자동으로 열리며 파형 분석과 온디바이스 음성 인식을 시작합니다.",
            "import.vm_why": "iOS는 음성 메모를 별도 샌드박스에 보관해 파일 선택기에 표시하지 않습니다. '공유 → ReVox' 또는 '나의 iPhone → ReVox' 폴더 저장이 가장 빠릅니다.",
            "import.browse_files": "'파일'에서 오디오 선택 (.m4a / .mp3 / .wav)",
            "import.inbox_btn": "'나의 iPhone → ReVox' 폴더 스캔",
            "import.analyzing_waveform": "파형 및 화자 분석 중...",
            "import.scanning_audio": "음성 인식 스캔 중...",
            "import.failed": "오디오 파일을 가져올 수 없습니다",
            "settings.compression_section": "실시간 녹음 압축률",
            "settings.compression_preset": "압축 프로파일",
            "settings.compression_est": "예상 저장 용량",
            "settings.compression_footer": "녹음 중 실시간으로 고효율 M4A로 압축하여 음성 인식 정확도를 유지하면서 저장 공간을 크게 절약합니다.",
            "compression.ultra_compact": "초절약 (AAC 24 kbps)",
            "compression.voice_efficient": "음성 고효율 (AAC 48 kbps · 권장)",
            "compression.balanced": "균형 음질 (AAC 96 kbps)",
            "compression.lossless": "스튜디오 무손실 (ALAC)",
            "filter.people": "인물별 필터",
            "filter.places": "장소별 필터",
            "filter.all": "전체"
        ]
    ]
}

// MARK: - Speech Transcript Quality Scoring, Normalization & Accuracy Metrics

/// Pure, deterministic speech transcript quality scorer and language-detection helper.
/// Used both for automatic language detection (`Auto` mode) and unit-tested WER/CER benchmarks.
public enum SpeechTranscriptScorer {
    /// Cleans extraneous spaces before CJK punctuation emitted by neural ASR models and trims whitespace.
    public static func normalizeText(_ text: String, localeIdentifier: String) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return "" }

        while out.contains("  ") {
            out = out.replacingOccurrences(of: "  ", with: " ")
        }

        let lower = localeIdentifier.lowercased()
        if lower.hasPrefix("zh") || lower.hasPrefix("ja") {
            for punct in ["，", "。", "？", "！", "：", "；", "、", "」", "』", "）"] {
                out = out.replacingOccurrences(of: " \(punct)", with: punct)
            }
            for openPunct in ["「", "『", "（"] {
                out = out.replacingOccurrences(of: "\(openPunct) ", with: openPunct)
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Scores how well `text` + `avgConfidence` matches `localeIdentifier` on a 0...1 scale.
    /// Strongly penalizes cross-language gibberish:
    /// - CJK recognizer hearing English produces low confidence + glued Latin tokens ("Miliomoreroingeroulyondehe")
    /// - English recognizer hearing Chinese produces near-zero confidence + repetition loops ("jing, jing, jing")
    public static func scoreQuality(text: String, avgConfidence: Double, localeIdentifier: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0.0 }

        let lowerLocale = localeIdentifier.lowercased()
        let isZH = lowerLocale.hasPrefix("zh")
        let isJA = lowerLocale.hasPrefix("ja")
        let isKO = lowerLocale.hasPrefix("ko")
        let isTH = lowerLocale.hasPrefix("th")
        let isLatinScript = ["en", "fr", "de", "es", "it", "pt", "vi", "id", "nl", "sv", "pl", "tr"].contains { lowerLocale.hasPrefix($0) }

        var latinLetters = 0
        var cjkIdeographs = 0
        var kanaChars = 0
        var hangulChars = 0
        var thaiChars = 0
        var totalLetters = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) || (0x00C0...0x024F).contains(v) || (0x1E00...0x1EFF).contains(v) {
                latinLetters += 1
                totalLetters += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjkIdeographs += 1
                totalLetters += 1
            } else if (0x3040...0x30FF).contains(v) {
                kanaChars += 1
                totalLetters += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) {
                hangulChars += 1
                totalLetters += 1
            } else if (0x0E00...0x0E7F).contains(v) {
                thaiChars += 1
                totalLetters += 1
            } else if CharacterSet.letters.contains(scalar) {
                totalLetters += 1
            }
        }

        guard totalLetters > 0 else { return 0.0 }

        let scriptMatch: Double
        if isLatinScript {
            scriptMatch = Double(latinLetters) / Double(totalLetters)
        } else if isZH {
            scriptMatch = Double(cjkIdeographs) / Double(totalLetters)
        } else if isJA {
            scriptMatch = Double(cjkIdeographs + kanaChars) / Double(totalLetters)
        } else if isKO {
            scriptMatch = Double(hangulChars) / Double(totalLetters)
        } else if isTH {
            scriptMatch = Double(thaiChars) / Double(totalLetters)
        } else {
            scriptMatch = 0.8
        }

        // Glued Latin gibberish penalty (e.g., zh-TW model outputting unspaced garbled English)
        let tokens = trimmed.split { !$0.isLetter && $0 != "'" }.map { String($0).lowercased() }
        let latinTokens = tokens.filter { tok in
            !tok.isEmpty && tok.unicodeScalars.allSatisfy {
                ($0.value >= 0x41 && $0.value <= 0x5A) || ($0.value >= 0x61 && $0.value <= 0x7A) || $0.value == 0x27
            }
        }
        let gluedTokenCount = latinTokens.filter { $0.count >= 16 }.count
        let gluedPenalty = min(0.38, Double(gluedTokenCount) * 0.13)

        // Repetition-loop hallucination penalty (e.g., en-US model hearing Chinese -> "jing, jing, jing, jing")
        var consecutiveRepeats = 0
        if tokens.count >= 4 {
            for i in 1..<tokens.count where tokens[i] == tokens[i - 1] && tokens[i].count >= 2 {
                consecutiveRepeats += 1
            }
        }
        let repeatRatio = tokens.isEmpty ? 0.0 : Double(consecutiveRepeats) / Double(tokens.count)
        let repeatPenalty = repeatRatio >= 0.25 ? min(0.35, repeatRatio * 0.6) : 0.0

        // Completeness factor so a 1-word fluke cannot outscore a full sentence
        let lengthFactor = min(1.0, Double(totalLetters) / 20.0)
        let conf = avgConfidence > 0 ? min(1.0, avgConfidence) : 0.62

        let raw = (conf * 0.50) + (scriptMatch * 0.30) + (lengthFactor * 0.20) - gluedPenalty - repeatPenalty
        return max(0.0, min(1.0, raw))
    }

    /// Returns `true` when live auto-detect streaming output clearly indicates a language mismatch.
    public static func shouldLiveHotSwap(text: String, avgConfidence: Double, currentLocale: String) -> Bool {
        let letterCount = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letterCount >= 18 else { return false }
        return scoreQuality(text: text, avgConfidence: avgConfidence, localeIdentifier: currentLocale) < 0.62
    }

    /// Picks the best alternate live locale to try when `Auto` mode detects a mismatch.
    public static func alternateLiveLocale(from currentLocale: String, preferredLocales: [String]) -> String? {
        if !currentLocale.lowercased().hasPrefix("en") {
            return "en-US"
        }
        return preferredLocales.first(where: { !$0.lowercased().hasPrefix("en") })
    }

    /// Standard Word Error Rate (WER) against ground-truth CC subtitles (English / space-delimited languages).
    public static func wordErrorRate(reference: String, hypothesis: String) -> Double {
        let r = normalizeEnglishWords(reference)
        let h = normalizeEnglishWords(hypothesis)
        guard !r.isEmpty else { return h.isEmpty ? 0.0 : 1.0 }
        return Double(levenshtein(r, h)) / Double(r.count)
    }

    /// Standard Character Error Rate (CER) against ground-truth CC subtitles (CJK languages).
    public static func charErrorRate(reference: String, hypothesis: String) -> Double {
        let r = normalizeCJKChars(reference)
        let h = normalizeCJKChars(hypothesis)
        guard !r.isEmpty else { return h.isEmpty ? 0.0 : 1.0 }
        return Double(levenshtein(r, h)) / Double(r.count)
    }

    private static func normalizeEnglishWords(_ text: String) -> [String] {
        let lowered = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "i/o", with: "io")
        let chars: [Character] = lowered.unicodeScalars.map { scalar in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "'" {
                return Character(scalar)
            }
            return " "
        }
        return String(chars).split(separator: " ").map(String.init)
    }

    private static func normalizeCJKChars(_ text: String) -> [String] {
        text.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map { String($0).lowercased() }
    }

    private static func levenshtein(_ a: [String], _ b: [String]) -> Int {
        let m = a.count
        let n = b.count
        if m == 0 { return n }
        if n == 0 { return m }
        var prev = Array(0...n)
        var cur = Array(repeating: 0, count: n + 1)
        for i in 1...m {
            cur[0] = i
            for j in 1...n {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[n]
    }
}

// MARK: - Pure ReplayKit PCM Endian Converter & Incremental Scan Range Merger

/// Pure, unit-tested converter matching Apple ReplayKit `.audioApp` wire format
/// (Big-Endian signed 16-bit stereo interleaved -> Little-Endian Float32 mono).
public enum ReplayKitPCMConverter {
    public static func decodeInt16InterleavedToMonoFloat(
        bytes: Data,
        channels: Int,
        isBigEndian: Bool
    ) -> [Float] {
        guard channels > 0 else { return [] }
        let bytesPerFrame = channels * 2
        let frameCount = bytes.count / bytesPerFrame
        guard frameCount > 0 else { return [] }

        var out = [Float](repeating: 0, count: frameCount)
        let scale: Float = 1.0 / 32768.0
        let invCh: Float = 1.0 / Float(channels)

        bytes.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            for i in 0..<frameCount {
                var sum: Float = 0
                for ch in 0..<channels {
                    let offset = (i * channels + ch) * 2
                    let b0 = UInt16(ptr.load(fromByteOffset: offset, as: UInt8.self))
                    let b1 = UInt16(ptr.load(fromByteOffset: offset + 1, as: UInt8.self))
                    let u16: UInt16 = isBigEndian ? ((b0 << 8) | b1) : ((b1 << 8) | b0)
                    let s16 = Int16(bitPattern: u16)
                    sum += Float(s16) * scale
                }
                out[i] = sum * invCh
            }
        }
        return out
    }
}

/// Pure incremental transcript range merger & scanned-coverage calculator used for seek-first YouTube scanning.
public enum TranscriptRangeMerger {
    public static func merge(
        existing: [TranscriptSegment],
        incoming: [TranscriptSegment],
        replaceStart: Double,
        replaceEnd: Double
    ) -> [TranscriptSegment] {
        let kept = existing.filter { seg in
            seg.endTime < replaceStart - 0.4 || seg.startTime > replaceEnd + 0.4
        }
        return (kept + incoming).sorted { $0.startTime < $1.startTime }
    }

    public static func coverageFraction(segments: [TranscriptSegment], duration: Double) -> Double {
        guard !segments.isEmpty, duration > 0 else { return 0 }
        let sorted = segments
            .map { max(0, $0.startTime)...max(max(0, $0.startTime) + 0.5, $0.endTime) }
            .sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if r.lowerBound <= last.upperBound + 4.0 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        let covered = merged.reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) }
        return min(1.0, max(0.0, covered / max(1.0, duration)))
    }
}
