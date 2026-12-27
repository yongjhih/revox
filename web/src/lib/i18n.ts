export type AppUILanguage = "auto" | "en" | "zh-TW" | "zh-CN" | "ja" | "ko"
export type ResolvedUILanguage = Exclude<AppUILanguage, "auto">

export type SpeechLocaleChoice =
  | "auto"
  | "en-US"
  | "zh-TW"
  | "zh-CN"
  | "ja-JP"
  | "ko-KR"

export const UI_LANGUAGE_OPTIONS: Array<{
  value: AppUILanguage
  label: string
  short: string
}> = [
  { value: "auto", label: "Auto", short: "AUTO" },
  { value: "en", label: "English", short: "EN" },
  { value: "zh-TW", label: "繁體中文", short: "繁中" },
  { value: "zh-CN", label: "简体中文", short: "简中" },
  { value: "ja", label: "日本語", short: "日本語" },
  { value: "ko", label: "한국어", short: "한국어" },
]

export const SPEECH_LOCALE_OPTIONS: Array<{
  value: SpeechLocaleChoice
  label: string
  short: string
}> = [
  { value: "auto", label: "Auto (UI Priority)", short: "Auto" },
  { value: "en-US", label: "English (en-US)", short: "EN" },
  { value: "zh-TW", label: "繁體中文 (zh-TW)", short: "繁中" },
  { value: "zh-CN", label: "简体中文 (zh-CN)", short: "简中" },
  { value: "ja-JP", label: "日本語 (ja-JP)", short: "JP" },
  { value: "ko-KR", label: "한국어 (ko-KR)", short: "KR" },
]

export function detectBrowserLanguage(
  navigatorLanguages?: readonly string[]
): ResolvedUILanguage {
  const langs =
    navigatorLanguages ??
    (typeof navigator !== "undefined"
      ? navigator.languages?.length
        ? navigator.languages
        : [navigator.language]
      : ["en"])

  for (const raw of langs) {
    const lower = (raw || "").toLowerCase()
    if (
      lower.startsWith("zh-hant") ||
      lower.startsWith("zh-tw") ||
      lower.startsWith("zh-hk") ||
      lower.startsWith("zh-mo")
    ) {
      return "zh-TW"
    }
    if (
      lower.startsWith("zh-hans") ||
      lower.startsWith("zh-cn") ||
      lower.startsWith("zh-sg") ||
      lower === "zh"
    ) {
      return "zh-CN"
    }
    if (lower.startsWith("ja")) return "ja"
    if (lower.startsWith("ko")) return "ko"
    if (lower.startsWith("en")) return "en"
  }
  return "en"
}

export function resolveUiLanguage(
  choice: AppUILanguage,
  navigatorLanguages?: readonly string[]
): ResolvedUILanguage {
  return choice === "auto"
    ? detectBrowserLanguage(navigatorLanguages)
    : choice
}

/**
 * Infers the priority speech recognition locale from the active UI language.
 */
export function inferSpeechLocaleFromUiLanguage(
  uiLang: AppUILanguage,
  navigatorLanguages?: readonly string[]
): Exclude<SpeechLocaleChoice, "auto"> {
  const resolved = resolveUiLanguage(uiLang, navigatorLanguages)
  switch (resolved) {
    case "zh-TW":
      return "zh-TW"
    case "zh-CN":
      return "zh-CN"
    case "ja":
      return "ja-JP"
    case "ko":
      return "ko-KR"
    case "en":
    default:
      return "en-US"
  }
}

export function resolveSpeechLocale(
  speechChoice: SpeechLocaleChoice,
  uiLang: AppUILanguage,
  navigatorLanguages?: readonly string[]
): Exclude<SpeechLocaleChoice, "auto"> {
  if (speechChoice === "auto") {
    return inferSpeechLocaleFromUiLanguage(uiLang, navigatorLanguages)
  }
  return speechChoice
}

export function prioritizedSpeechLocales(
  uiLang: AppUILanguage,
  navigatorLanguages?: readonly string[]
): string[] {
  const primary = inferSpeechLocaleFromUiLanguage(uiLang, navigatorLanguages)
  const all = ["en-US", "zh-TW", "zh-CN", "ja-JP", "ko-KR"]
  return [primary, ...all.filter((loc) => loc !== primary)]
}

const MESSAGES: Record<ResolvedUILanguage, Record<string, string>> = {
  en: {
    "rail.start_ios": "Start iOS Capture",
    "rail.record_mic": "Record Local Mic",
    "rail.stealth": "Dark-Screen Stealth",
    "rail.mic_profile": "Mic Profile (Voice / Spatial)",
    "rail.speech_lang": "Speech Language",
    "rail.filter_places": "Filter by Place",
    "rail.filter_people": "Filter by Person",
    "rail.clear": "Clear",
    "rail.mcp_page": "MCP Page",
    "header.live_recording": "Live Recording Session",
    "header.passkey_lock": "Passkey Lock",
    "header.passkey_unlock": "Unlock Passkey",
    "header.passkey_remove": "Remove Passkey",
    "header.export": "Export",
    "header.dsp_spatial": "DSP & Spatial",
    "tabs.peaks": "Peaks",
    "tabs.sleep": "Sleep",
    "tabs.people": "People",
    "tabs.places": "Places",
    "tabs.lan": "LAN",
    "tabs.mcp": "MCP",
    "sleep.title": "Snoring & Breathing Pause Detection",
    "sleep.scan": "Scan Snoring & Pauses",
    "sleep.rescan": "Re-Scan",
    "sleep.scanning": "Scanning...",
    "sleep.prompt": "Run an on-demand acoustic scan on this recording anytime to detect snoring and ≥10s breathing pauses.",
    "sleep.snores": "Snore Episodes",
    "sleep.pauses": "Breathing Pauses (≥10s)",
    "sleep.none": "No snoring or prolonged breathing pauses detected in this recording.",
    "sleep.disclaimer": "Acoustic wellness indicator only — not a medical diagnosis. Consult a physician for clinical sleep apnea evaluation.",
    "cc.label": "CC Subtitles",
    "cc.waiting": "Press Play or click any line below for synchronized CC subtitles.",
    "lan.connect_passkey": "Connect with Passkey",
    "lan.disconnect": "Disconnect LAN",
  },
  "zh-TW": {
    "rail.start_ios": "啟動 iOS 錄音",
    "rail.record_mic": "本機麥克風錄音",
    "rail.stealth": "全黑暗屏低調模式",
    "rail.mic_profile": "收音模式（人聲 / 空間）",
    "rail.speech_lang": "語音辨識語言",
    "rail.filter_places": "依地點篩選",
    "rail.filter_people": "依人物篩選",
    "rail.clear": "清除",
    "rail.mcp_page": "MCP 頁面",
    "header.live_recording": "即時錄音中",
    "header.passkey_lock": "Passkey 上鎖",
    "header.passkey_unlock": "Passkey 解鎖",
    "header.passkey_remove": "解除 Passkey",
    "header.export": "匯出",
    "header.dsp_spatial": "人聲專注 / 空間音頻",
    "tabs.peaks": "動靜",
    "tabs.sleep": "睡眠",
    "tabs.people": "人物",
    "tabs.places": "地點",
    "tabs.lan": "連線",
    "tabs.mcp": "MCP",
    "sleep.title": "打呼與呼吸暫停跡象偵測",
    "sleep.scan": "掃描打呼與呼吸暫停",
    "sleep.rescan": "重新掃描",
    "sleep.scanning": "掃描中...",
    "sleep.prompt": "隨時對此錄音檔執行聲學掃描，偵測打呼段落與 ≥10 秒疑似呼吸暫停跡象。",
    "sleep.snores": "打呼次數",
    "sleep.pauses": "疑似呼吸暫停 (≥10秒)",
    "sleep.none": "此錄音未偵測到明顯打呼或長時間呼吸暫停跡象。",
    "sleep.disclaimer": "僅供聲學健康參考，非醫療診斷依據；若頻繁出現呼吸暫停跡象請諮詢睡眠專科醫師。",
    "cc.label": "CC 字幕",
    "cc.waiting": "按下播放或點選下方任一句逐字稿，即可同步顯示 CC 字幕。",
    "lan.connect_passkey": "使用 Passkey 授權連線",
    "lan.disconnect": "中斷 LAN 連線",
  },
  "zh-CN": {
    "rail.start_ios": "启动 iOS 录音",
    "rail.record_mic": "本地麦克风录音",
    "rail.stealth": "全黑暗屏低调模式",
    "rail.mic_profile": "收音模式（人声 / 空间）",
    "rail.speech_lang": "语音识别语言",
    "rail.filter_places": "按地点筛选",
    "rail.filter_people": "按人物筛选",
    "rail.clear": "清除",
    "rail.mcp_page": "MCP 页面",
    "header.live_recording": "实时录音中",
    "header.passkey_lock": "Passkey 上锁",
    "header.passkey_unlock": "Passkey 解锁",
    "header.passkey_remove": "解除 Passkey",
    "header.export": "导出",
    "header.dsp_spatial": "人声增强 / 空间音频",
    "tabs.peaks": "声音",
    "tabs.sleep": "睡眠",
    "tabs.people": "人物",
    "tabs.places": "地点",
    "tabs.lan": "连接",
    "tabs.mcp": "MCP",
    "sleep.title": "打鼾与呼吸暂停迹象监测",
    "sleep.scan": "扫描打鼾与呼吸暂停",
    "sleep.rescan": "重新扫描",
    "sleep.scanning": "扫描中...",
    "sleep.prompt": "随时对此录音文件执行声学扫描，检测打鼾片段与 ≥10 秒疑似呼吸暂停迹象。",
    "sleep.snores": "打鼾次数",
    "sleep.pauses": "疑似呼吸暂停 (≥10秒)",
    "sleep.none": "此录音未检测到明显打鼾或长时间呼吸暂停迹象。",
    "sleep.disclaimer": "仅供声学健康参考，非医疗诊断依据；如频繁出现呼吸暂停迹象请咨询专业医生。",
    "cc.label": "CC 字幕",
    "cc.waiting": "点击播放或下方任意逐字稿即可同步显示 CC 字幕。",
    "lan.connect_passkey": "使用 Passkey 授权连接",
    "lan.disconnect": "断开 LAN 连接",
  },
  ja: {
    "rail.start_ios": "iOS 録音を開始",
    "rail.record_mic": "ローカルマイク録音",
    "rail.stealth": "暗転ステルスモード",
    "rail.mic_profile": "収音プロファイル（音声 / 空間）",
    "rail.speech_lang": "音声認識言語",
    "rail.filter_places": "場所で絞り込む",
    "rail.filter_people": "人物で絞り込む",
    "rail.clear": "クリア",
    "rail.mcp_page": "MCP ページ",
    "header.live_recording": "ライブ録音中",
    "header.passkey_lock": "Passkey ロック",
    "header.passkey_unlock": "Passkey 解除",
    "header.passkey_remove": "ロックを解除",
    "header.export": "書き出し",
    "header.dsp_spatial": "音声強調 / 空間オーディオ",
    "tabs.peaks": "ピーク",
    "tabs.sleep": "睡眠",
    "tabs.people": "人物",
    "tabs.places": "場所",
    "tabs.lan": "LAN",
    "tabs.mcp": "MCP",
    "sleep.title": "いびき・呼吸停止兆候検出",
    "sleep.scan": "いびき・無呼吸をスキャン",
    "sleep.rescan": "再スキャン",
    "sleep.scanning": "スキャン中...",
    "sleep.prompt": "録音後にいつでもオンデマンドでいびき・10秒以上の呼吸停止兆候を解析できます。",
    "sleep.snores": "いびき回数",
    "sleep.pauses": "呼吸停止兆候 (10秒以上)",
    "sleep.none": "この録音ではいびきや長時間の呼吸停止兆候は検出されませんでした。",
    "sleep.disclaimer": "音響ベースの参考指標であり医療診断ではありません。気になる場合は専門医にご相談ください。",
    "cc.label": "CC 字幕",
    "cc.waiting": "再生または下の行をクリックすると同期 CC 字幕が表示されます。",
    "lan.connect_passkey": "Passkey で接続",
    "lan.disconnect": "LAN 切断",
  },
  ko: {
    "rail.start_ios": "iOS 녹음 시작",
    "rail.record_mic": "로컬 마이크 녹음",
    "rail.stealth": "다크 스크린 스텔스",
    "rail.mic_profile": "마이크 모드 (음성 / 공간)",
    "rail.speech_lang": "음성 인식 언어",
    "rail.filter_places": "장소별 필터",
    "rail.filter_people": "인물별 필터",
    "rail.clear": "초기화",
    "rail.mcp_page": "MCP 페이지",
    "header.live_recording": "실시간 녹음 중",
    "header.passkey_lock": "Passkey 잠금",
    "header.passkey_unlock": "Passkey 잠금 해제",
    "header.passkey_remove": "Passkey 제거",
    "header.export": "내보내기",
    "header.dsp_spatial": "음성 집중 / 공간 음향",
    "tabs.peaks": "피크",
    "tabs.sleep": "수면",
    "tabs.people": "인물",
    "tabs.places": "장소",
    "tabs.lan": "LAN",
    "tabs.mcp": "MCP",
    "sleep.title": "코골이 및 호흡 정지 징후 감지",
    "sleep.scan": "코골이·호흡 정지 스캔",
    "sleep.rescan": "다시 스캔",
    "sleep.scanning": "스캔 중...",
    "sleep.prompt": "녹음 후 언제든 이 파일에서 코골이와 10초 이상 호흡 정지 징후를 스캔할 수 있습니다.",
    "sleep.snores": "코골이 횟수",
    "sleep.pauses": "호흡 정지 징후 (10초 이상)",
    "sleep.none": "이 녹음에서는 뚜렷한 코골이나 장시간 호흡 정지 징후가 감지되지 않았습니다.",
    "sleep.disclaimer": "음향 기반 참고 지표이며 의료 진단이 아닙니다. 증상이 반복되면 전문의와 상담하세요.",
    "cc.label": "CC 자막",
    "cc.waiting": "재생하거나 아래 대사를 클릭하면 실시간 CC 자막이 표시됩니다.",
    "lan.connect_passkey": "Passkey로 연결",
    "lan.disconnect": "LAN 연결 해제",
  },
}

export function t(
  key: string,
  uiLang: AppUILanguage,
  navigatorLanguages?: readonly string[]
): string {
  const resolved = resolveUiLanguage(uiLang, navigatorLanguages)
  return MESSAGES[resolved]?.[key] ?? MESSAGES.en[key] ?? key
}
