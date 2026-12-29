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

/// Lightweight 5-language UI string catalog (`en`, `zh-TW`, `zh-CN`, `ja`, `ko`) with live switching.
public enum ReVoxL10n {
    public static func text(_ key: String, language: AppUILanguage, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let lang = language.resolved(preferredLanguages: preferredLanguages)
        return table[lang]?[key] ?? table[.en]?[key] ?? key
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
            "search.library": "Search recordings, transcripts, people, places",
            "dock.stealth": "Stealth",
            "dock.recording_banner": "Recording in progress · Tap to open",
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
            "search.library": "搜尋錄音、逐字稿、人物或地點",
            "dock.stealth": "暗屏",
            "dock.recording_banner": "正在錄音中 · 點擊展開畫面",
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
            "search.library": "搜索录音、逐字稿、人物或地点",
            "dock.stealth": "暗屏",
            "dock.recording_banner": "正在录音中 · 点击展开画面",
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
            "search.library": "録音・文字起こし・人物・場所を検索",
            "dock.stealth": "暗転",
            "dock.recording_banner": "録音中 · タップして開く",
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
            "search.library": "녹음, 스크립트, 인물, 장소 검색",
            "dock.stealth": "다크",
            "dock.recording_banner": "녹음 중 · 탭하여 열기",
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
        let isEN = lowerLocale.hasPrefix("en")

        var latinLetters = 0
        var cjkIdeographs = 0
        var kanaChars = 0
        var hangulChars = 0
        var totalLetters = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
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
            }
        }

        guard totalLetters > 0 else { return 0.0 }

        let scriptMatch: Double
        if isEN {
            scriptMatch = Double(latinLetters) / Double(totalLetters)
        } else if isZH {
            scriptMatch = Double(cjkIdeographs) / Double(totalLetters)
        } else if isJA {
            scriptMatch = Double(cjkIdeographs + kanaChars) / Double(totalLetters)
        } else if isKO {
            scriptMatch = Double(hangulChars) / Double(totalLetters)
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
