import { useEffect, useMemo, useRef, useState } from "react"
import {
  ArrowRightIcon,
  CheckIcon,
  CopyIcon,
  CpuIcon,
  ExternalLinkIcon,
  FastForwardIcon,
  FingerprintIcon,
  GlobeIcon,
  HeadphonesIcon,
  MicIcon,
  MoonIcon,
  PauseIcon,
  PictureInPicture2Icon,
  PlayIcon,
  RadioIcon,
  ShieldCheckIcon,
  SmartphoneIcon,
  SparklesIcon,
  SunIcon,
  UsersIcon,
  WavesIcon,
  ZoomInIcon,
} from "lucide-react"

import { Button } from "@/components/ui/button"
import {
  type AppUILanguage,
  type ResolvedUILanguage,
  UI_LANGUAGE_OPTIONS,
  resolveUiLanguage,
} from "@/lib/i18n"
import { cn } from "@/lib/utils"

type DemoSkipMode = "off" | "skipSilence" | "speechOnly"

interface DemoSegment {
  id: string
  start: number
  end: number
  speakerId: "A" | "B"
  speakerName: string
  avatar: string
  locale: string
  kind: "speech" | "motion"
  text: string
  refinedFrom?: string
}

interface LandingCopy {
  navRemote: string
  navMcp: string
  navCoverage: string
  heroTitle: string
  heroLead: string
  ctaSideStore: string
  ctaRemote: string
  ctaMcp: string
  ctaGithub: string
  sideStoreHint: string
  copySourceUrl: string
  demoLabel: string
  demoStealth: string
  demoStealthExit: string
  demoStealthHint: string
  demoZoom: string
  skipOff: string
  skipSilence: string
  skipSpeech: string
  filterAll: string
  bandCaptureTitle: string
  bandCaptureLead: string
  capturePoints: Array<{ title: string; body: string }>
  bandAsrTitle: string
  bandAsrLead: string
  asrPoints: Array<{ title: string; body: string }>
  contextBeforeLabel: string
  contextAfterLabel: string
  contextCaption: string
  bandArchiveTitle: string
  bandArchiveLead: string
  archiveItems: Array<{ title: string; meta: string; body: string }>
  bandRemoteTitle: string
  bandRemoteLead: string
  remoteSteps: Array<{ title: string; body: string }>
  mcpConnectBtn: string
  openRemoteBtn: string
  copyCmd: string
  copied: string
  footerNote: string
}

const LANDING_COPY: Record<ResolvedUILanguage, LandingCopy> = {
  en: {
    navRemote: "Remote Studio",
    navMcp: "MCP Page",
    navCoverage: "Coverage",
    heroTitle: "Discreet voice capture, lined to the second.",
    heroLead:
      "A universal iPhone, iPad, and iPhone Duo voice recorder paired with a zero-backend Webapp Remote (/app) and MCP Pages. Record behind a pure-black stealth screen, transcribe on-device with Apple SpeechAnalyzer, zoom into speech bursts, and skip silence or non-speech gaps in one tap.",
    ctaSideStore: "Install via SideStore",
    ctaRemote: "Open Remote Studio",
    ctaMcp: "Open MCP Page",
    ctaGithub: "GitHub",
    sideStoreHint: "Auto-refreshes every 7 days on-device via SideStore · No Mac required",
    copySourceUrl: "Copy source URL",
    demoLabel: "Interactive acoustic ledger preview",
    demoStealth: "Stealth Preview",
    demoStealthExit: "Exit Stealth",
    demoStealthHint:
      "OLED pure black (#000000) · Double-tap drops a silent bookmark · Hold 1.4s to unlock",
    demoZoom: "Zoom",
    skipOff: "Normal",
    skipSilence: "Skip Silence",
    skipSpeech: "Speech Only",
    filterAll: "All",
    bandCaptureTitle: "Built to disappear on the table.",
    bandCaptureLead:
      "When a room goes quiet or a conversation matters, a bright recorder breaks focus. ReVox keeps hardware capture running reliably in the background, behind a pure-black stealth overlay, or inside a floating PiP monitor while you browse or reply to messages.",
    capturePoints: [
      {
        title: "Pure-Black OLED Stealth & Lock-Screen Capture",
        body: "Hides system overlays behind #000000 with a subtle low-glare status dot, double-tap haptic bookmarks, and a deliberate 1.4-second hold-to-unlock ring so pocket touches never stop a recording.",
      },
      {
        title: "Picture-in-Picture & Notification Controls",
        body: "Keep recording while reading notes or replying to messages—pause, resume, bookmark, or stop directly from the floating PiP window or Lock Screen controls.",
      },
      {
        title: "AirPods Voice Isolation, Spatial Audio & Call Input",
        body: "Switch between Standard, Voice Focus, and multi-channel Spatial Audio, invoke iOS Control Center Microphone Modes directly, or capture phone call sessions cleanly.",
      },
      {
        title: "Adaptive iPhone, iPad & iPhone Duo Layouts",
        body: "Opens straight to your searchable recordings list with a single bottom thumb Record Dock—expanding into dual-pane split studio on iPad and unfolded iPhone Duo.",
      },
    ],
    bandAsrTitle: "On-device speech recognition that learns your room.",
    bandAsrLead:
      "Powered by iOS 26+ SpeechAnalyzer with 20ms capture buffers and fast volatile captions. Pick from 16+ languages, long-press to drag priority order, or let ReVox blend each speaker's habitual languages with the live meeting's dominant language.",
    asrPoints: [
      {
        title: "Tight Live Captions & Per-Segment Re-Scan",
        body: "Stream interim words immediately while recording, then tap any single transcript line—or multi-select filtered lines—to re-transcribe in another language without touching the rest.",
      },
      {
        title: "Bilingual Mix & Direct YouTube ReplayKit Scan",
        body: "Score multiple languages per ~22s window for mixed-language talks, or test against YouTube videos by capturing digital app audio directly without ever opening the microphone.",
      },
      {
        title: "Real-Time Contextual Backfill",
        body: "A 30-second rolling Float32 ring buffer retroactively re-transcribes earlier low-confidence lines whenever conversation context or a recognized speaker's habitual language clarifies.",
      },
    ],
    contextBeforeLabel: "Initial guess (zh-TW on English audio)",
    contextAfterLabel: "Auto-backfilled once context confirms en-US",
    contextCaption:
      "Only replaces earlier lines when the rescanned transcript scores strictly higher on script and confidence alignment.",
    bandArchiveTitle: "Organized like a camera roll—for voices.",
    bandArchiveLead:
      "Every recording pairs its acoustic timeline with cross-recording voiceprints, GPS venues, Passkey protection, and optional post-recording wellness scans.",
    archiveItems: [
      {
        title: "Speaker Avatars, Multi-Select Filter & Restore",
        meta: "People Album",
        body: "Assign custom photos or icons, track each person's habitual languages across sessions, filter transcripts by multiple speakers at once from the sticky bottom toolbar, and restore original auto-detected speakers anytime.",
      },
      {
        title: "Pinch-to-Zoom Timeline & Smart Skip Playback",
        meta: "1.0x – 12.0x · Skip Silence / Speech Only",
        body: "Pinch up to 12x to inspect onset boundaries down to 0.5s ticks. Play normally, skip quiet floor gaps, or play speech-only directly from either the Recordings List or Details view.",
      },
      {
        title: "Per-Recording Passkey Lock & GPS Places",
        meta: "Face ID / Touch ID · MapKit",
        body: "Lock sensitive interviews individually behind Face ID / Passkey before anyone can listen or read transcripts, and browse past recordings grouped by recording venue.",
      },
      {
        title: "On-Demand Snoring & Breathing-Pause Scan",
        meta: "Offline PCM Analysis",
        body: "Scan any saved overnight recording after the fact for rhythmic palatal snores and prolonged breathing pauses with recovery gasps (informational wellness indicator, not a medical diagnosis).",
      },
    ],
    bandRemoteTitle: "Control from any desktop—or let your AI search it.",
    bandRemoteLead:
      "The Webapp Remote lives at /app with zero backend servers. Pair directly with your iPhone over local Wi-Fi using Passkey approval—no PIN required—and expose 14 annotated WebMCP tools through mcp.html for local AI assistants via ai-proxy.",
    remoteSteps: [
      {
        title: "1. Open /app on the same Wi-Fi",
        body: "Connect to your iPhone's embedded Bonjour (_revox._tcp) bridge via one-tap Face ID / Passkey approval, or use /app standalone with browser audio.",
      },
      {
        title: "2. Scrub, search, and bookmark live",
        body: "Watch real-time acoustic levels, live captions, speaker badges, and playback skip controls synchronized across desktop and mobile.",
      },
      {
        title: "3. Register mcp.html with ai-proxy",
        body: "Your local AI tool can query recordings, search transcripts, jump to speech peaks, and—only when you ask—start or bookmark recordings.",
      },
    ],
    mcpConnectBtn: "Connect to ai-proxy",
    openRemoteBtn: "Launch Webapp Remote (/app)",
    copyCmd: "Copy command",
    copied: "Copied",
    footerNote:
      "Universal SwiftUI iOS app + static Vite/shadcn Webapp Remote + MCP Pages. All speech recognition and voice clustering run locally.",
  },
  "zh-TW": {
    navRemote: "遠端控制台",
    navMcp: "MCP 頁面",
    navCoverage: "測試覆蓋率",
    heroTitle: "低調錄音，逐秒對齊的聲紋逐字稿。",
    heroLead:
      "專為 iPhone、iPad 與 iPhone Duo 打造的離線優先錄音 App，搭配零後端 Webapp 遠端控制台（/app）與 MCP Pages。支援 OLED 純黑暗屏錄音、iOS 26+ 本機 SpeechAnalyzer 即時辨識、手勢縮放聲紋時間軸，以及一鍵跳過靜音或未說話片段。",
    ctaSideStore: "用 SideStore 安裝",
    ctaRemote: "開啟遠端控制台 (/app)",
    ctaMcp: "檢視 MCP 頁面",
    ctaGithub: "GitHub 原始碼",
    sideStoreHint: "加入 SideStore 來源後，手機端自動 7 天續簽與一鍵更新，免接電腦",
    copySourceUrl: "複製來源網址",
    demoLabel: "互動式聲紋與逐字稿預覽",
    demoStealth: "暗屏預覽",
    demoStealthExit: "離開暗屏",
    demoStealthHint:
      "OLED 純黑（#000000）· 雙擊無聲標記書籤 · 長按 1.4 秒解鎖防誤觸",
    demoZoom: "縮放",
    skipOff: "正常播放",
    skipSilence: "跳過靜音",
    skipSpeech: "僅播說話",
    filterAll: "全部",
    bandCaptureTitle: "放在桌上，完全不張揚。",
    bandCaptureLead:
      "重要會議、訪談或課堂上，亮起的錄音畫面容易打斷對話。ReVox 讓錄音在純黑暗屏、鎖屏背景、或子母畫面（PiP）中穩定持續進行，同時不影響你查網頁或回訊息。",
    capturePoints: [
      {
        title: "OLED 純黑暗屏與鎖屏背景錄製",
        body: "以 #000000 隱藏系統狀態列與眩光，僅留極低亮度狀態點；支援雙擊震動無聲打書籤與長按 1.4 秒解鎖環，放口袋絕不誤停。",
      },
      {
        title: "子母畫面 PiP 與通知中心控制",
        body: "錄音同時可切換 App 瀏覽網頁或回覆訊息，直接透過浮動 PiP 視窗或鎖定畫面通知暫停、繼續、標記或停止存檔。",
      },
      {
        title: "AirPods 語音隔離、空間音訊與通話錄音",
        body: "支援標準、人聲專注與多聲道空間音訊模式，一鍵呼叫 iOS 原生麥克風模式面板，並支援通話音訊匯入與分析。",
      },
      {
        title: "iPhone、iPad 與 iPhone Duo 自適應介面",
        body: "打開即直達可搜尋的錄音庫與底部單手錄音列；在 iPad 與展開的 iPhone Duo 自動切換雙欄工作台。",
      },
    ],
    bandAsrTitle: "聽得懂現場語境的本機語音辨識。",
    bandAsrLead:
      "採用 iOS 26+ SpeechAnalyzer 搭配 20ms 低延遲緩衝與 fastResults 即時逐字輸出。內建 16 種以上語言並支援長按拖曳優先順序，更能結合每位人物的習慣語言與當場對談主流語言即時修正先前段落。",
    asrPoints: [
      {
        title: "緊貼發聲的即時逐字稿與單段重掃",
        body: "錄音時逐字緊跟輸出；錄完後點擊任一句逐字稿（或多選篩選結果）即可單獨更換語言重掃，不必整份重跑。",
      },
      {
        title: "雙語混講掃描與 YouTube 內錄測試",
        body: "支援每 ~22 秒視窗多語評分拼接；測試 YouTube 影片時透過 ReplayKit 直接擷取 App 音訊，全程不開實體麥克風。",
      },
      {
        title: "30 秒環形緩衝區即時上下文回溯修正",
        body: "當後續對話確立主語言或辨識出已知講者的習慣語言時，背景自動回溯重辨識先前低信心度段落，唯有品質更高才替換。",
      },
    ],
    contextBeforeLabel: "初始誤判（以 zh-TW 辨識英文語音）",
    contextAfterLabel: "上下文確立 en-US 後自動回溯修正",
    contextCaption:
      "僅在新辨識結果的語系與信心度評分顯著高於舊結果時才會替換，絕不覆蓋原本正確的句子。",
    bandArchiveTitle: "像管理相簿一樣管理你的聲音記憶。",
    bandArchiveLead:
      "每筆錄音同時串聯跨錄音人物聲紋、錄製地點、Passkey 獨立加密與事後睡眠呼吸檢測，找人、找地點、找關鍵對話都只需幾秒。",
    archiveItems: [
      {
        title: "講者頭像、多選人物過濾與還原原始講者",
        meta: "人物相簿",
        body: "自訂相簿頭像或圖示並記錄習慣語言；底部 Sticky 工具列可同時多選多位講者搭配關鍵字過濾、批次指派人物，並隨時還原原始講者。",
      },
      {
        title: "手勢捏合縮放聲紋與智慧跳過播放",
        meta: "1.0x – 12.0x · 跳過靜音 / 僅播說話",
        body: "雙指捏合最高放大 12 倍精準對位至 0.5 秒刻度；無論在錄音列表或詳情頁都可自由切換正常播放、跳過靜音或僅播說話。",
      },
      {
        title: "單筆錄音 Passkey 鎖定與 GPS 地點相簿",
        meta: "Face ID / Touch ID · 地圖聚類",
        body: "敏感訪談可個別設定 Passkey 授權才可聆聽與查閱逐字稿，並依錄音地點自動分組檢索。",
      },
      {
        title: "事後臨時開啟打呼與呼吸中止跡象掃描",
        meta: "離線 PCM 聲學分析",
        body: "任何已存錄音皆可事後一鍵掃描規律鼾聲與長時間呼吸停頓（含恢復性喘息），標註時間點方便跳聽（屬健康參考資訊，非醫療診斷）。",
      },
    ],
    bandRemoteTitle: "瀏覽器直接遠端操控，AI 也能安全存取。",
    bandRemoteLead:
      "零後端 Webapp 遠端控制台部署於 /app，在同一個 Wi-Fi 下以 Passkey 一鍵授權配對 iPhone（不需輸入 PIN），並透過 mcp.html 提供 14 個標準 WebMCP 工具給本機 AI 助理呼叫。",
    remoteSteps: [
      {
        title: "1. 在電腦開啟 /app 遠端控制台",
        body: "透過區網 Bonjour（_revox._tcp）連線 iPhone 並在手機上以 Face ID / Passkey 核准配對，未連線時也可直接在瀏覽器獨立錄音體驗。",
      },
      {
        title: "2. 同步檢視聲紋、字幕與書籤",
        body: "遠端開始／暫停／暗屏錄音、拖曳聲紋跳轉說話峰值、即時搜尋逐字稿並匯出 Markdown 或 JSON。",
      },
      {
        title: "3. 透過 ai-proxy 接上 mcp.html",
        body: "將 MCP Page 加入本機 ai-proxy 後，Claude Code 或 Antigravity 即可檢索逐字稿、跳轉峰值，並在你明確指示時操控錄音。",
      },
    ],
    mcpConnectBtn: "一鍵連接 ai-proxy",
    openRemoteBtn: "啟動 Webapp 遠端控制台 (/app)",
    copyCmd: "複製指令",
    copied: "已複製",
    footerNote:
      "通用 SwiftUI iOS App ＋ 靜態 Vite/shadcn 遠端控制台 ＋ MCP Pages。所有語音辨識與人物聲紋皆於本機完成。",
  },
  "zh-CN": {
    navRemote: "远程控制台",
    navMcp: "MCP 页面",
    navCoverage: "测试覆盖率",
    heroTitle: "低调录音，逐秒对齐的声纹逐字稿。",
    heroLead:
      "面向 iPhone、iPad 与 iPhone Duo 的离线优先录音应用，搭配零后端 Webapp 远程控制台（/app）与 MCP Pages。支持 OLED 纯黑暗屏录音、iOS 26+ 本地 SpeechAnalyzer 实时识别、手势缩放声纹时间轴与一键跳过静音或未说话片段。",
    ctaSideStore: "通过 SideStore 安装",
    ctaRemote: "打开远程控制台 (/app)",
    ctaMcp: "查看 MCP 页面",
    ctaGithub: "GitHub 源码",
    sideStoreHint: "添加 SideStore 源后，手机端自动 7 天续签与一键更新，无需连电脑",
    copySourceUrl: "复制源地址",
    demoLabel: "交互式声纹与逐字稿预览",
    demoStealth: "暗屏预览",
    demoStealthExit: "退出暗屏",
    demoStealthHint:
      "OLED 纯黑（#000000）· 双击无声标记书签 · 长按 1.4 秒解锁防误触",
    demoZoom: "缩放",
    skipOff: "正常播放",
    skipSilence: "跳过静音",
    skipSpeech: "仅播说话",
    filterAll: "全部",
    bandCaptureTitle: "放在桌上，低调不打扰。",
    bandCaptureLead:
      "在会议、访谈或课堂上，常亮的录音界面容易分散注意力。ReVox 支持在纯黑暗屏、锁屏后台或画中画（PiP）中稳定录音，同时不影响浏览网页或回复消息。",
    capturePoints: [
      {
        title: "OLED 纯黑暗屏与后台锁屏录制",
        body: "以 #000000 隐藏系统状态栏与炫光，仅留极低亮度状态点；支持双击无声书签与长按 1.4 秒解锁防误停。",
      },
      {
        title: "画中画 PiP 与通知栏快捷控制",
        body: "录音同时可切到其他应用看网页或回消息，通过悬浮 PiP 窗或锁屏通知直接暂停、继续、标书签或停止保存。",
      },
      {
        title: "AirPods 语音凸显、空间音频与通话录音",
        body: "支持标准、人声专注与空间音频模式，可直接调起 iOS 控制中心麦克风模式面板，并支持通话录音导入分析。",
      },
      {
        title: "iPhone、iPad 与 iPhone Duo 自适应布局",
        body: "打开即进入可搜索的录音库与底部单手录音栏；在 iPad 与展开的 iPhone Duo 自动切换双栏工作台。",
      },
    ],
    bandAsrTitle: "理解现场语境的本地语音识别。",
    bandAsrLead:
      "基于 iOS 26+ SpeechAnalyzer 与 20ms 低延迟采集，支持 16+ 语言与长按拖拽优先级，并融合每位人物的习惯语言与当前对话主语言自动回溯修正。",
    asrPoints: [
      {
        title: "紧跟发声的实时字幕与单段重扫",
        body: "录音时逐字实时刷新；点击任意单句或多选筛选结果即可单独切换语言重扫。",
      },
      {
        title: "双语混讲扫描与 YouTube 内录测试",
        body: "支持按 ~22 秒窗口多语评分拼接；YouTube 测试通过 ReplayKit 直接采集应用音频，不开启实体麦克风。",
      },
      {
        title: "30 秒环形缓冲区实时上下文修正",
        body: "当后续对话确立主语言或识别出已知人物习惯语言时，自动回溯重扫先前低置信度片段，仅在质量更高时替换。",
      },
    ],
    contextBeforeLabel: "初始误判（用 zh-TW 识别英文）",
    contextAfterLabel: "上下文确认 en-US 后自动回溯修正",
    contextCaption: "仅当重扫结果的语系与置信度显著高于旧文本时才替换。",
    bandArchiveTitle: "像管理相册一样管理每一段声音。",
    bandArchiveLead:
      "将声纹时间轴与跨录音人物档案、GPS 地点、Passkey 加密和事后睡眠呼吸扫描合而为一。",
    archiveItems: [
      {
        title: "说话人头像、多选人物筛选与还原原始说话人",
        meta: "人物相册",
        body: "支持自定义照片头像与习惯语言；底部 Sticky 工具栏可多选多位说话人叠加搜索过滤，随时还原原始说话人。",
      },
      {
        title: "双指缩放声纹与智能跳过播放",
        meta: "1.0x – 12.0x · 跳过静音 / 仅播说话",
        body: "最高放大 12 倍细至 0.5 秒刻度；在列表和详情页均可切换正常播放、跳过静音或仅播说话。",
      },
      {
        title: "单条录音 Passkey 锁与地点相册",
        meta: "Face ID / Touch ID · 地图聚类",
        body: "为敏感访谈单独开启 Passkey 授权，并按录制地点自动归类检索。",
      },
      {
        title: "事后按需开启打鼾与呼吸暂停迹象扫描",
        meta: "离线 PCM 声学分析",
        body: "对已保存的夜间录音按需扫描打鼾与长时间呼吸停顿并定位跳转（健康参考指标，非医疗诊断）。",
      },
    ],
    bandRemoteTitle: "浏览器零后端远程控制，并开放 MCP 工具。",
    bandRemoteLead:
      "Webapp 远程控制台部署在 /app，局域网内通过 Passkey 一键配对 iPhone（无需 PIN），并通过 mcp.html 向本地 AI 工具开放 14 个 WebMCP 工具。",
    remoteSteps: [
      {
        title: "1. 打开 /app 远程控制台",
        body: "通过局域网 Bonjour（_revox._tcp）发起 Passkey 配对，或在无手机时直接本地体验。",
      },
      {
        title: "2. 实时同步声纹、逐字稿与书签",
        body: "远程启停录音、切换暗屏、拖拽定位发言峰值并导出 Markdown / JSON。",
      },
      {
        title: "3. 用 ai-proxy 接入 mcp.html",
        body: "让本地 AI 助手检索录音与逐字稿，并在你明确要求时执行远程录控。",
      },
    ],
    mcpConnectBtn: "一键连接 ai-proxy",
    openRemoteBtn: "启动 Webapp 远程控制台 (/app)",
    copyCmd: "复制命令",
    copied: "已复制",
    footerNote:
      "通用 SwiftUI iOS 应用 ＋ 静态 Vite/shadcn 远程控制台 ＋ MCP Pages。",
  },
  ja: {
    navRemote: "リモート操作",
    navMcp: "MCP ページ",
    navCoverage: "カバレッジ",
    heroTitle: "目立たず録音し、秒単位で整列する文字起こし。",
    heroLead:
      "iPhone・iPad・iPhone Duo 対応のオフライン優先レコーダーと、サーバー不要の Webapp リモート（/app）・MCP Pages。純黒ステルス画面、iOS 26+ SpeechAnalyzer によるオンデバイス認識、ピンチ拡大タイムライン、無音・非発話スキップ再生を一つに。",
    ctaSideStore: "SideStore でインストール",
    ctaRemote: "リモートスタジオを開く (/app)",
    ctaMcp: "MCP ページを開く",
    ctaGithub: "GitHub",
    sideStoreHint: "SideStore ソース追加で iPhone 上にて 7 日ごとの自動再署名・更新に対応",
    copySourceUrl: "ソース URL をコピー",
    demoLabel: "インタラクティブ音声タイムライン試用",
    demoStealth: "ステルス表示",
    demoStealthExit: "ステルス終了",
    demoStealthHint:
      "OLED 純黒（#000000）· ダブルタップで無音ブックマーク · 1.4 秒長押しで解除",
    demoZoom: "ズーム",
    skipOff: "通常再生",
    skipSilence: "無音スキップ",
    skipSpeech: "発話のみ",
    filterAll: "すべて",
    bandCaptureTitle: "テーブルの上で存在を消す設計。",
    bandCaptureLead:
      "重要な会議やインタビューで画面が光る心配はありません。純黒ステルス画面、ロック画面バックグラウンド録音、PiP モニターで確実に収録します。",
    capturePoints: [
      {
        title: "OLED 純黒ステルス＆バックグラウンド録音",
        body: "#000000 の暗転画面で眩しさを抑え、ダブルタップでの無音ブックマークと 1.4 秒長押し解除で誤停止を防ぎます。",
      },
      {
        title: "PiP＆通知コントロール",
        body: "Web 閲覧や返信をしながら録音を継続し、フローティング PiP や通知から一時停止・ブックマーク・保存が可能です。",
      },
      {
        title: "AirPods 声を分離・空間オーディオ・通話録音",
        body: "標準・ボイスフォーカス・空間オーディオを切り替え、iOS 標準マイクモード画面を直接呼び出せます。",
      },
      {
        title: "iPhone / iPad / iPhone Duo 最適化",
        body: "起動直後に録音一覧と下部録音ドックを表示し、iPad・展開時の Duo では 2 ペイン表示へ自然に拡張します。",
      },
    ],
    bandAsrTitle: "その場の文脈と話者の癖を学ぶオンデバイス認識。",
    bandAsrLead:
      "iOS 26+ SpeechAnalyzer と 20ms バッファにより低遅延で文字起こし。16 言語以上のドラッグ優先順位設定と、話者のよく使う言語＋会話の主言語によるリアルタイム遡及補正を備えます。",
    asrPoints: [
      {
        title: "低遅延ライブ字幕と区間単位の再スキャン",
        body: "話しながら即座に文字を表示し、気になる 1 行や複数選択した行だけ別言語で再認識できます。",
      },
      {
        title: "バイリンガル混在＆YouTube ReplayKit 直接解析",
        body: "約 22 秒単位で言語を判定して結合。YouTube テスト時はマイクを使わずアプリ音声を直接キャプチャします。",
      },
      {
        title: "30 秒リングバッファによる文脈自動補正",
        body: "会話の主言語や既知の話者が特定されると、直前の低信頼区間を自動再認識し、スコアが向上した場合のみ差し替えます。",
      },
    ],
    contextBeforeLabel: "初期誤認識（英語発話を zh-TW で認識）",
    contextAfterLabel: "文脈が en-US に確定後に自動補正",
    contextCaption: "再スキャン結果の品質スコアが明確に高い場合のみ置換します。",
    bandArchiveTitle: "写真アルバムのように声と場所を整理。",
    bandArchiveLead:
      "人物アバター、場所クラスター、録音ごとの Passkey ロック、オンデマンドのいびき・無呼吸兆候スキャンを統合。",
    archiveItems: [
      {
        title: "話者アバター・複数話者フィルタ・元の話者に戻す",
        meta: "人物アルバム",
        body: "写真やアイコン、よく使う言語を登録。下部固定ツールバーから複数話者を同時絞り込みでき、手動変更した話者はいつでも元に戻せます。",
      },
      {
        title: "ピンチズーム波形＆無音・非発話スキップ再生",
        meta: "1.0x – 12.0x · 無音スキップ / 発話のみ",
        body: "最大 12 倍まで拡大して 0.5 秒単位で確認。一覧でも詳細でも通常・無音スキップ・発話のみ再生を切り替えられます。",
      },
      {
        title: "Passkey 個別ロック＆GPS 場所アルバム",
        meta: "Face ID / Touch ID · MapKit",
        body: "機密録音を個別に Passkey で保護し、録音場所ごとに自動でグループ化します。",
      },
      {
        title: "後から実行できるいびき・呼吸停止兆候スキャン",
        meta: "オフライン PCM 解析",
        body: "保存済みの夜間録音からいびきと長い無呼吸区間を検出し該当箇所へジャンプできます（健康参考情報であり医療診断ではありません）。",
      },
    ],
    bandRemoteTitle: "デスクトップから遠隔操作し、AI とも連携。",
    bandRemoteLead:
      "Webapp リモートは /app に配置。同一 Wi-Fi 上の iPhone と Passkey 承認で即接続し、mcp.html から 14 個の WebMCP ツールを ai-proxy 経由で公開します。",
    remoteSteps: [
      {
        title: "1. /app を開いて LAN 接続",
        body: "Bonjour（_revox._tcp）経由で iPhone の Passkey 承認だけでペアリング。未接続でもブラウザ単体で試せます。",
      },
      {
        title: "2. 波形・文字起こしをリアルタイム同期",
        body: "遠隔での録音開始・停止・ステルス切替・ピークへのシーク・Markdown 出力に対応。",
      },
      {
        title: "3. mcp.html を ai-proxy に登録",
        body: "ローカル AI アシスタントから録音検索や文字起こし照会、明示指示時の録音操作が行えます。",
      },
    ],
    mcpConnectBtn: "ai-proxy に接続",
    openRemoteBtn: "リモートスタジオを起動 (/app)",
    copyCmd: "コマンドをコピー",
    copied: "コピーしました",
    footerNote:
      "ユニバーサル SwiftUI iOS アプリ ＋ 静的 Vite/shadcn リモート ＋ MCP Pages。",
  },
  ko: {
    navRemote: "원격 스튜디오",
    navMcp: "MCP 페이지",
    navCoverage: "커버리지",
    heroTitle: "눈에 띄지 않는 녹음, 초 단위로 정렬된 기록.",
    heroLead:
      "iPhone·iPad·iPhone Duo용 오프라인 우선 녹음 앱과 서버 없는 Webapp 원격 제어(/app) 및 MCP Pages. 순흑 스텔스 화면, iOS 26+ SpeechAnalyzer 온디바이스 인식, 핀치 줌 파형 타임라인, 무음·비발화 건너뛰기 재생을 하나로 제공합니다.",
    ctaSideStore: "SideStore로 설치",
    ctaRemote: "원격 스튜디오 열기 (/app)",
    ctaMcp: "MCP 페이지 열기",
    ctaGithub: "GitHub",
    sideStoreHint: "SideStore 소스 추가 시 Mac 없이 iPhone에서 7일 자동 재서명 및 업데이트",
    copySourceUrl: "소스 URL 복사",
    demoLabel: "인터랙티브 음성 타임라인 미리보기",
    demoStealth: "스텔스 미리보기",
    demoStealthExit: "스텔스 종료",
    demoStealthHint:
      "OLED 순흑(#000000) · 더블 탭 무음 북마크 · 1.4초 길게 눌러 잠금 해제",
    demoZoom: "확대",
    skipOff: "일반 재생",
    skipSilence: "무음 건너뛰기",
    skipSpeech: "음성만 재생",
    filterAll: "전체",
    bandCaptureTitle: "테이블 위에서 조용히 사라지는 녹음기.",
    bandCaptureLead:
      "중요한 회의나 인터뷰에서 밝은 화면은 방해가 됩니다. ReVox는 순흑 스텔스 화면, 잠금 화면 백그라운드, 플로팅 PiP 모니터로 안정적으로 녹음합니다.",
    capturePoints: [
      {
        title: "OLED 순흑 스텔스 및 백그라운드 녹음",
        body: "#000000 화면으로 빛 반사를 차단하고 더블 탭 무음 북마크와 1.4초 길게 눌러 잠금 해제로 오작동을 방지합니다.",
      },
      {
        title: "화면 속 화면(PiP) 및 알림 제어",
        body: "웹 서핑이나 메시지 답장 중에도 녹음을 이어가며 플로팅 PiP나 잠금 화면 알림에서 즉시 일시정지·북마크·저장할 수 있습니다.",
      },
      {
        title: "AirPods 음성 분리, 공간 오디오 및 통화 입력",
        body: "표준·음성 집중·공간 오디오를 전환하고 iOS 기본 마이크 모드 선택기를 앱 안에서 바로 호출합니다.",
      },
      {
        title: "iPhone, iPad, iPhone Duo 적응형 UI",
        body: "실행 즉시 검색 가능한 녹음 목록과 하단 한 손 녹음 독을 제공하며 iPad·Duo에서는 2단 스튜디오로 확장됩니다.",
      },
    ],
    bandAsrTitle: "대화 문맥과 화자 습관을 배우는 온디바이스 인식.",
    bandAsrLead:
      "iOS 26+ SpeechAnalyzer와 20ms 버퍼로 실시간 자막을 지연 없이 표시합니다. 16개 이상 언어와 드래그 우선순위 정렬, 화자별 주 언어 + 현장 대화 주 언어 융합 보정을 지원합니다.",
    asrPoints: [
      {
        title: "밀착 실시간 자막 및 구간별 재스캔",
        body: "말하는 즉시 단어를 출력하며, 원하는 한 줄이나 다중 선택한 구간만 다른 언어로 다시 받아쓸 수 있습니다.",
      },
      {
        title: "이중 언어 혼용 및 YouTube ReplayKit 직접 스캔",
        body: "약 22초 창 단위로 다국어를 평가·병합하며, YouTube 테스트 시 마이크를 켜지 않고 앱 오디오를 직접 캡처합니다.",
      },
      {
        title: "30초 링 버퍼 기반 실시간 문맥 자동 보정",
        body: "대화 주 언어나 알려진 화자의 습관 언어가 파악되면 직전 저신뢰 구간을 자동 재인식해 품질이 높을 때만 교체합니다.",
      },
    ],
    contextBeforeLabel: "초기 오인식 (영어 음성을 zh-TW로 인식)",
    contextAfterLabel: "문맥이 en-US로 확정된 뒤 자동 소급 보정",
    contextCaption: "재스캔 결과의 품질 점수가 뚜렷하게 높을 때만 교체합니다.",
    bandArchiveTitle: "사진첩처럼 정리하는 목소리와 장소.",
    bandArchiveLead:
      "교차 녹음 화자 프로필, GPS 장소 앨범, 개별 Passkey 잠금, 사후 코골이·호흡 정지 징후 스캔을 통합했습니다.",
    archiveItems: [
      {
        title: "화자 아바타, 다중 선택 필터 및 원래 화자 복원",
        meta: "인물 앨범",
        body: "사진이나 아이콘과 주 사용 언어를 설정하고, 하단 고정 툴바에서 여러 화자를 동시에 필터링하거나 변경한 화자를 언제든 복원할 수 있습니다.",
      },
      {
        title: "핀치 줌 파형 및 무음·비발화 건너뛰기 재생",
        meta: "1.0x – 12.0x · 무음 건너뛰기 / 음성만",
        body: "최대 12배 확대로 0.5초 단위까지 확인하며 목록과 상세 화면 모두에서 일반·무음 건너뛰기·음성만 재생을 고를 수 있습니다.",
      },
      {
        title: "개별 녹음 Passkey 잠금 및 GPS 장소",
        meta: "Face ID / Touch ID · MapKit",
        body: "민감한 인터뷰는 개별 Passkey 인증으로 보호하고 녹음 장소별로 자동 분류합니다.",
      },
      {
        title: "사후 온디맨드 코골이·호흡 정지 징후 스캔",
        meta: "오프라인 PCM 음향 분석",
        body: "저장된 수면 녹음에서 코골이와 긴 호흡 공백 구간을 분석해 바로 이동합니다(웰니스 참고용이며 의료 진단이 아닙니다).",
      },
    ],
    bandRemoteTitle: "데스크톱 원격 제어와 AI MCP 연동까지.",
    bandRemoteLead:
      "Webapp 원격 스튜디오는 /app에서 백엔드 없이 동작합니다. 같은 Wi-Fi의 iPhone과 Passkey 승인으로 바로 연결하고 mcp.html의 14개 WebMCP 도구를 ai-proxy로 연결하세요.",
    remoteSteps: [
      {
        title: "1. /app 원격 스튜디오 열기",
        body: "LAN Bonjour(_revox._tcp)로 PIN 없이 Passkey 승인 페어링하거나 브라우저 단독 모드로 체험할 수 있습니다.",
      },
      {
        title: "2. 실시간 파형·자막·북마크 동기화",
        body: "원격 녹음 시작/정지, 스텔스 전환, 발화 피크 점프, Markdown/JSON 내보내기를 지원합니다.",
      },
      {
        title: "3. ai-proxy에 mcp.html 추가",
        body: "로컬 AI 어시스턴트가 녹음과 자막을 검색하고 사용자가 요청할 때만 원격 녹음을 제어합니다.",
      },
    ],
    mcpConnectBtn: "ai-proxy에 연결",
    openRemoteBtn: "원격 스튜디오 실행 (/app)",
    copyCmd: "명령 복사",
    copied: "복사됨",
    footerNote:
      "유니버설 SwiftUI iOS 앱 + 정적 Vite/shadcn 원격 스튜디오 + MCP Pages.",
  },
}

const DEMO_DURATION = 42

const DEMO_SEGMENTS: DemoSegment[] = [
  {
    id: "seg-1",
    start: 2.0,
    end: 9.5,
    speakerId: "A",
    speakerName: "Claire",
    avatar: "CL",
    locale: "zh-TW",
    kind: "speech",
    text: "今天的產品評審先確認低延遲逐字稿與暗屏錄音的耗電表現。",
  },
  {
    id: "seg-2",
    start: 14.0,
    end: 17.5,
    speakerId: "B",
    speakerName: "Ambient",
    avatar: "·",
    locale: "—",
    kind: "motion",
    text: "[Chair shift & conference door closing — ambient movement spike]",
  },
  {
    id: "seg-3",
    start: 22.0,
    end: 31.0,
    speakerId: "B",
    speakerName: "Ken",
    avatar: "KN",
    locale: "en-US",
    kind: "speech",
    text: "On iOS 26 SpeechAnalyzer, time to first word dropped to 1.1s with live context backfill.",
    refinedFrom: "On iOS 26 speech analyze time first world drop one point one",
  },
  {
    id: "seg-4",
    start: 34.5,
    end: 40.2,
    speakerId: "A",
    speakerName: "Claire",
    avatar: "CL",
    locale: "zh-TW",
    kind: "speech",
    text: "太好了，接著我們直接從 /app 遠端打開 MCP Pages 測試搜尋與跳轉。",
  },
]

interface AcousticBar {
  time: number
  level: number
  kind: "speech" | "motion" | "quiet"
}

function buildDemoBars(): AcousticBar[] {
  const bars: AcousticBar[] = []
  const count = 126
  for (let i = 0; i < count; i++) {
    const t = (i / count) * DEMO_DURATION
    const inSeg = DEMO_SEGMENTS.find((s) => t >= s.start && t <= s.end)
    if (inSeg?.kind === "speech") {
      const wave =
        0.52 +
        0.34 * Math.abs(Math.sin(t * 2.7 + i * 0.41)) +
        0.12 * Math.cos(t * 5.3)
      bars.push({ time: t, level: Math.min(0.96, wave), kind: "speech" })
    } else if (inSeg?.kind === "motion") {
      const wave = 0.32 + 0.28 * Math.abs(Math.sin(t * 3.9))
      bars.push({ time: t, level: Math.min(0.68, wave), kind: "motion" })
    } else {
      const floor = 0.06 + 0.05 * Math.abs(Math.sin(i * 1.9))
      bars.push({ time: t, level: floor, kind: "quiet" })
    }
  }
  return bars
}

const DEMO_BARS = buildDemoBars()
const DEMO_BOOKMARKS = [9.5, 22.0]
const AI_PROXY_ADD_CMD =
  "npx ai-proxy add https://yongjhih.github.io/revox/mcp.html --name revox"
const AI_PROXY_CONNECT_URL =
  "https://yongjhih.github.io/ai-proxy/dashboard#add-url=https%3A%2F%2Fyongjhih.github.io%2Frevox%2Fmcp.html"
const SIDESTORE_SOURCE_URL = "https://yongjhih.github.io/revox/sidestore.json"
const SIDESTORE_ADD_URL = `sidestore://source?url=${encodeURIComponent(SIDESTORE_SOURCE_URL)}`

interface ScreenshotItem {
  id: string
  src: string
  alt: string
  device: "iphone" | "ipad"
  title: Record<ResolvedUILanguage, string>
  caption: Record<ResolvedUILanguage, string>
}

const REAL_SCREENSHOTS: ScreenshotItem[] = [
  {
    id: "details",
    src: "./media/ios-details.webp",
    alt: "ReVox iOS Details screen with CC subtitles, pinch-zoom timeline, and sticky bottom speaker chips",
    device: "iphone",
    title: {
      en: "Details · Zoom Timeline & Sticky Filter",
      "zh-TW": "詳情頁 · 縮放聲紋與底部過濾列",
      "zh-CN": "详情页 · 缩放声纹与底部过滤栏",
      ja: "詳細 · ズーム波形＆下部フィルタ",
      ko: "상세 · 줌 파형 및 하단 필터 바",
    },
    caption: {
      en: "Synchronized CC subtitle card, 1.0x–12.0x pinch-zoom 3-band timeline, compact time/duration/place metadata, and permanent sticky bottom multi-select speaker chips + search.",
      "zh-TW": "同步 CC 字幕卡、1.0x–12.0x 捏合縮放三色聲紋時間軸、等權重時間／耗時／地點列，以及底部常駐多選講者 Chips 與搜尋過濾列。",
      "zh-CN": "同步 CC 字幕卡、1.0x–12.0x 双指缩放三色声纹时间轴、精简时间／耗时／地点栏，以及底部常驻多选说话人 Chips 与搜索过滤栏。",
      ja: "同期 CC 字幕、1.0x〜12.0x ピンチ拡大タイムライン、日時・長さ・場所の 1 行メタデータ、下部固定の複数話者フィルタ＆検索バー。",
      ko: "동기화 CC 자막 카드, 1.0x–12.0x 핀치 줌 타임라인, 날짜·길이·장소 요약 바, 하단 고정 다중 화자 칩 및 검색 바.",
    },
  },
  {
    id: "library",
    src: "./media/ios-library.webp",
    alt: "ReVox iOS Recordings Library with inline waveforms, relative timestamps, and bottom Record Dock",
    device: "iphone",
    title: {
      en: "Library · Inline Player & Record Dock",
      "zh-TW": "錄音庫 · 行內播放與單手錄音列",
      "zh-CN": "录音库 · 行内播放与单手录音栏",
      ja: "録音一覧 · インライン再生＆録音ドック",
      ko: "녹음 목록 · 인라인 재생 및 녹음 독",
    },
    caption: {
      en: "Opens directly to searchable recordings with relative + exact dates, compact duration (3m 30s), speaker avatars, Passkey lock badges, inline waveforms, and one-tap Record / Stealth dock.",
      "zh-TW": "開啟即直達可搜尋錄音庫，清楚顯示相對與精確日期時間、簡潔耗時（3m 30s）、講者頭像、Passkey 鎖定標記、聲紋預覽與單手錄音／暗屏列。",
      "zh-CN": "打开即直达可搜索录音库，清晰显示相对与精确日期时间、简洁耗时（3m 30s）、说话人头像、Passkey 锁定标记与底部单手录音／暗屏栏。",
      ja: "起動直後に相対＋正確な日時、コンパクトな長さ、話者アバター、Passkey ロック、波形プレビューと下部録音ドックを表示。",
      ko: "실행 즉시 상대+정확한 날짜/시간, 간결한 길이, 화자 아바타, Passkey 잠금, 파형 미리보기와 하단 한 손 녹음/스텔스 독을 표시합니다.",
    },
  },
  {
    id: "live",
    src: "./media/ios-live.webp",
    alt: "ReVox iOS Focused Live Recording Studio with live waveform and speaker badge",
    device: "iphone",
    title: {
      en: "Live Studio · Low-Latency Capture",
      "zh-TW": "即時錄音室 · 低延遲逐字與聲紋",
      "zh-CN": "实时录音室 · 低延迟逐字与声纹",
      ja: "ライブ収録 · 低遅延字幕＆波形",
      ko: "실시간 스튜디오 · 저지연 자막 및 파형",
    },
    caption: {
      en: "Clean capture studio with background audio active, tappable Auto/priority language pill, real-time speech/motion bars, live speaker identification, and streaming captions.",
      "zh-TW": "專注無干擾的錄音畫面：顯示背景音訊就緒、可點擊切換的優先語言標籤、即時語音／動靜聲紋條、即時講者辨識與逐字稿輸出。",
      "zh-CN": "专注无干扰的录音界面：背景音频常驻、可点击切换的优先语言标签、实时语音／动静声纹条、实时说话人识别与逐字稿输出。",
      ja: "バックグラウンド録音対応の集中スタジオ。言語ピル、リアルタイム音声波形、ライブ話者識別、ストリーミング字幕を一画面に集約。",
      ko: "백그라운드 오디오가 활성화된 집중 녹음 화면. 언어 전환 필, 실시간 음성/움직임 파형, 화자 식별과 스트리밍 자막을 제공합니다.",
    },
  },
  {
    id: "stealth",
    src: "./media/ios-stealth.webp",
    alt: "ReVox iOS Pure-Black OLED Stealth screen with subtle standby clock and hold-to-unlock ring",
    device: "iphone",
    title: {
      en: "OLED Stealth · Zero-Glare Recording",
      "zh-TW": "OLED 純黑暗屏 · 不張揚防誤觸",
      "zh-CN": "OLED 纯黑暗屏 · 低调防误触",
      ja: "OLED ステルス · 無眩光録音",
      ko: "OLED 스텔스 · 무반사 저자극 녹음",
    },
    caption: {
      en: "Authentic #000000 screen with ultra-dim standby clock disguise, subtle recording indicator, double-tap silent bookmarking, and deliberate hold-to-unlock protection.",
      "zh-TW": "真實 #000000 純黑介面搭配極低亮度時鐘偽裝、微光錄音指示點、雙擊無聲標記時間點與長按鎖頭退出防誤觸。",
      "zh-CN": "真实 #000000 纯黑界面搭配极低亮度时钟伪装、微光录音指示点、双击无声标记书签与长按锁头退出防误触。",
      ja: "#000000 の純黒画面に極低輝度の時計表示、控えめな収録ドット、ダブルタップ無音ブックマーク、長押し解除リングを装備。",
      ko: "#000000 순흑 화면에 초저휘도 시계 위장, 미세한 녹음 표시점, 더블 탭 무음 북마크, 길게 눌러 잠금 해제 보호를 제공합니다.",
    },
  },
  {
    id: "people",
    src: "./media/ios-people.webp",
    alt: "ReVox iOS Cross-Recording People Album with voice estimates and habitual languages",
    device: "iphone",
    title: {
      en: "People Album · Voiceprints & Habits",
      "zh-TW": "人物相簿 · 跨錄音聲紋與習慣語言",
      "zh-CN": "人物相册 · 跨录音声纹与习惯语言",
      ja: "人物アルバム · 声紋＆よく使う言語",
      ko: "인물 앨범 · 성문 및 주 사용 언어",
    },
    caption: {
      en: "Automatically clusters speakers across recordings with vocal register, pitch, speaking duration, custom photo/icon avatars, and learned habitual spoken languages.",
      "zh-TW": "跨錄音自動歸納每位人物的男／女／中性聲紋、頻率、累積時長、自訂相片頭像與自動學習的習慣用語語言（zh-TW / en-US）。",
      "zh-CN": "跨录音自动归纳每位人物的声纹特征、频率、累计时长、自定义头像以及自动学习的习惯用语语言（zh-TW / en-US）。",
      ja: "複数録音にまたがり話者の声質・ピッチ・発話時間・カスタムアバター・よく使う言語を自動整理。",
      ko: "여러 녹음에 걸쳐 화자별 음역·피치·발화 시간·커스텀 아바타와 학습된 주 사용 언어를 자동으로 정리합니다.",
    },
  },
  {
    id: "ipad",
    src: "./media/ipad-split.webp",
    alt: "ReVox iPad Pro dual-pane NavigationSplitView with inline Skip-Speech playback and Details studio",
    device: "ipad",
    title: {
      en: "iPad & iPhone Duo · Dual-Pane Studio",
      "zh-TW": "iPad 與 iPhone Duo · 雙欄分割工作台",
      "zh-CN": "iPad 与 iPhone Duo · 双栏分屏工作台",
      ja: "iPad / iPhone Duo · 2 ペインスタジオ",
      ko: "iPad / iPhone Duo · 2단 분할 스튜디오",
    },
    caption: {
      en: "Adaptive NavigationSplitView pairs the inline playback list (with Speech-Only skip toggle) directly beside the full CC subtitle, zoomable timeline, and playback DSP controls.",
      "zh-TW": "自適應雙欄分割介面：左側錄音列可直接行內展開播放與切換「僅播說話」，右側同步呈現完整 CC 字幕、縮放聲紋與 DSP 降噪控制。",
      "zh-CN": "自适应双栏分屏界面：左侧录音列直接行内展开播放与切换“仅播说话”，右侧同步展示完整 CC 字幕、缩放声纹与 DSP 降噪控制。",
      ja: "NavigationSplitView により左側のインライン再生一覧と右側の詳細タイムライン・字幕・DSP 操作を同時に表示。",
      ko: "적응형 2단 분할 화면으로 왼쪽 인라인 재생 목록(음성만 건너뛰기)과 오른쪽 전체 자막·파형·DSP 제어를 나란히 표시합니다.",
    },
  },
]

const SHOWCASE_HEADER: Record<
  ResolvedUILanguage,
  {
    title: string
    lead: string
    videoLabel: string
    videoMeta: string
    pauseVideo: string
    playVideo: string
  }
> = {
  en: {
    title: "Recorded straight from the real iOS app.",
    lead: "Watch an unedited screen recording of ReVox moving from inline list playback (Speech Only) into the zoomable timeline, live capture studio, and pure-black stealth screen—then inspect each real iPhone and iPad screen.",
    videoLabel: "Real iPhone 18 Pro capture · 14s walkthrough",
    videoMeta: "List Inline CC → Details Timeline → Live Studio → OLED Stealth",
    pauseVideo: "Pause demo",
    playVideo: "Play demo",
  },
  "zh-TW": {
    title: "真實 iOS 實機錄屏與功能截圖。",
    lead: "直接檢視未經修圖的 ReVox 實機流程錄屏：從錄音庫行內「僅播說話」播放，進入縮放聲紋詳情頁、即時錄音室與 OLED 純黑暗屏，並點選下方各真實 iPhone / iPad 畫面細看細節。",
    videoLabel: "iPhone 實機錄屏 · 14 秒完整流程",
    videoMeta: "列表行內 CC → 詳情聲紋與人物過濾 → 即時錄音 → 純黑暗屏",
    pauseVideo: "暫停錄屏",
    playVideo: "播放錄屏",
  },
  "zh-CN": {
    title: "真实 iOS 实机录屏与功能截图。",
    lead: "观看未经修饰的 ReVox 实机操作录屏：从列表行内“仅播说话”播放，切入缩放声纹详情页、实时录音室与 OLED 纯黑暗屏，并点击右侧各张真实 iPhone / iPad 截图查看细节。",
    videoLabel: "iPhone 实机录屏 · 14 秒完整流程",
    videoMeta: "列表行内 CC → 详情声纹与人物筛选 → 实时录音 → 纯黑暗屏",
    pauseVideo: "暂停录屏",
    playVideo: "播放录屏",
  },
  ja: {
    title: "実機 iOS アプリの画面収録とスクリーンショット。",
    lead: "一覧での「発話のみ」インライン再生から、ピンチ拡大タイムライン、ライブ収録、純黒ステルス画面までを実際のアプリ画面でご覧ください。",
    videoLabel: "iPhone 実機画面収録 · 14 秒ウォークスルー",
    videoMeta: "一覧インライン CC → 詳細タイムライン → ライブ収録 → 純黒ステルス",
    pauseVideo: "一時停止",
    playVideo: "再生",
  },
  ko: {
    title: "실제 iOS 앱 화면 녹화와 기능 스크린샷.",
    lead: "목록의 '음성만 재생' 인라인 플레이어부터 핀치 줌 파형 상세, 실시간 스튜디오, 순흑 OLED 스텔스 화면까지 실제 실행 화면으로 확인하세요.",
    videoLabel: "iPhone 실제 화면 녹화 · 14초 둘러보기",
    videoMeta: "목록 인라인 CC → 상세 파형·화자 필터 → 실시간 녹음 → 순흑 스텔스",
    pauseVideo: "일시정지",
    playVideo: "재생",
  },
}

function formatTC(seconds: number): string {
  const clamped = Math.max(0, seconds)
  const m = Math.floor(clamped / 60)
  const s = Math.floor(clamped % 60)
  const tenths = Math.floor((clamped % 1) * 10)
  return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}.${tenths}`
}

export default function LandingPage() {
  const [uiLangChoice, setUiLangChoice] = useState<AppUILanguage>("auto")
  const [darkMode, setDarkMode] = useState<boolean>(() => {
    if (typeof window === "undefined") return false
    return window.matchMedia?.("(prefers-color-scheme: dark)").matches ?? false
  })
  const [copiedCmd, setCopiedCmd] = useState(false)
  const [copiedSideStore, setCopiedSideStore] = useState(false)

  // Interactive Hero Ledger State
  const [playTime, setPlayTime] = useState(22.4)
  const [isPlaying, setIsPlaying] = useState(false)
  const [skipMode, setSkipMode] = useState<DemoSkipMode>("speechOnly")
  const [zoomScale, setZoomScale] = useState<1 | 3>(1)
  const [selectedSpeakers, setSelectedSpeakers] = useState<Set<string>>(
    () => new Set()
  )
  const [stealthPreview, setStealthPreview] = useState(false)
  const [activeShotId, setActiveShotId] = useState<string>("details")
  const [videoPlaying, setVideoPlaying] = useState<boolean>(true)
  const demoVideoRef = useRef<HTMLVideoElement | null>(null)

  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const resolvedLang = useMemo(
    () => resolveUiLanguage(uiLangChoice),
    [uiLangChoice]
  )
  const copy = LANDING_COPY[resolvedLang]
  const showcaseCopy = SHOWCASE_HEADER[resolvedLang]
  const activeShot =
    REAL_SCREENSHOTS.find((s) => s.id === activeShotId) ?? REAL_SCREENSHOTS[0]

  const toggleDemoVideo = () => {
    const el = demoVideoRef.current
    if (!el) return
    if (el.paused) {
      void el.play()
      setVideoPlaying(true)
    } else {
      el.pause()
      setVideoPlaying(false)
    }
  }

  useEffect(() => {
    document.documentElement.classList.toggle("dark", darkMode)
  }, [darkMode])

  // Interactive playback timer honoring Normal / Skip Silence / Speech Only
  useEffect(() => {
    if (!isPlaying) return
    const id = window.setInterval(() => {
      setPlayTime((prev) => {
        let next = prev + 0.12
        if (next >= DEMO_DURATION) {
          return 0
        }
        if (skipMode !== "off") {
          const allowed = DEMO_SEGMENTS.filter((s) =>
            skipMode === "speechOnly" ? s.kind === "speech" : true
          )
          const inside = allowed.some(
            (s) => next >= s.start - 0.15 && next <= s.end + 0.2
          )
          if (!inside) {
            const upcoming = allowed.find((s) => s.start > next)
            next = upcoming ? Math.max(0, upcoming.start - 0.1) : 0
          }
        }
        return next
      })
    }, 100)
    return () => window.clearInterval(id)
  }, [isPlaying, skipMode])

  const visibleWindow = useMemo(() => {
    if (zoomScale === 1) return { start: 0, end: DEMO_DURATION }
    const span = DEMO_DURATION / zoomScale
    const start = Math.max(
      0,
      Math.min(DEMO_DURATION - span, playTime - span * 0.4)
    )
    return { start, end: start + span }
  }, [playTime, zoomScale])

  // Render high-DPI 3-band Lined Activity Track canvas
  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    const dpr = window.devicePixelRatio || 1
    const rect = canvas.getBoundingClientRect()
    const w = Math.max(240, rect.width)
    const h = Math.max(96, rect.height)
    canvas.width = Math.round(w * dpr)
    canvas.height = Math.round(h * dpr)
    const ctx = canvas.getContext("2d")
    if (!ctx) return
    ctx.scale(dpr, dpr)

    const padX = 12
    const plotW = w - padX * 2
    const topBandY = 8
    const plotTop = 20
    const plotBottom = h - 20
    const plotH = plotBottom - plotTop
    const visSpan = Math.max(1, visibleWindow.end - visibleWindow.start)
    const xFor = (t: number) =>
      padX + ((t - visibleWindow.start) / visSpan) * plotW

    ctx.fillStyle = "#161a22"
    ctx.fillRect(0, 0, w, h)

    // Minimap rail when zoomed
    if (zoomScale > 1) {
      ctx.fillStyle = "rgba(255,255,255,0.12)"
      ctx.fillRect(padX, 2, plotW, 2)
      ctx.fillStyle = "#5695cc"
      const tx = padX + (visibleWindow.start / DEMO_DURATION) * plotW
      const tw = Math.max(18, (visSpan / DEMO_DURATION) * plotW)
      ctx.fillRect(tx, 2, tw, 2)
    }

    // Top flat 4px acoustic bands
    for (const seg of DEMO_SEGMENTS) {
      if (seg.end < visibleWindow.start || seg.start > visibleWindow.end) {
        continue
      }
      const x1 = Math.max(padX, xFor(seg.start))
      const x2 = Math.min(padX + plotW, xFor(seg.end))
      ctx.fillStyle = seg.kind === "speech" ? "#d63a2f" : "#c87a19"
      ctx.fillRect(x1, topBandY, Math.max(3, x2 - x1), 4)
    }

    // Acoustic bars
    const visibleBars = DEMO_BARS.filter(
      (b) => b.time >= visibleWindow.start - 0.5 && b.time <= visibleWindow.end + 0.5
    )
    const barW = Math.min(8, Math.max(2, (plotW / Math.max(1, visibleBars.length)) * 0.72))
    for (const bar of visibleBars) {
      const bx = xFor(bar.time) - barW / 2
      if (bx + barW < padX || bx > padX + plotW) continue
      const bh = Math.max(4, bar.level * plotH)
      const dimmed =
        skipMode === "speechOnly" && bar.kind !== "speech"
          ? 0.25
          : skipMode === "skipSilence" && bar.kind === "quiet"
            ? 0.28
            : 1
      ctx.globalAlpha = dimmed
      ctx.fillStyle =
        bar.kind === "speech"
          ? "#d63a2f"
          : bar.kind === "motion"
            ? "#c87a19"
            : "#384152"
      ctx.fillRect(bx, plotBottom - bh, barW, bh)
    }
    ctx.globalAlpha = 1

    // Bookmark pins
    ctx.fillStyle = "#5695cc"
    for (const bm of DEMO_BOOKMARKS) {
      if (bm < visibleWindow.start || bm > visibleWindow.end) continue
      const bx = xFor(bm)
      ctx.fillRect(bx - 1, topBandY - 1, 2, plotBottom - topBandY)
    }

    // Playhead
    if (playTime >= visibleWindow.start && playTime <= visibleWindow.end) {
      const px = xFor(playTime)
      ctx.fillStyle = "#f5f3ee"
      ctx.fillRect(px - 1, 4, 2, plotBottom - 2)
    }

    // Time ticks
    ctx.fillStyle = "rgba(232,229,221,0.62)"
    ctx.font = '500 10px ui-monospace, "SF Mono", Menlo, monospace'
    ctx.textBaseline = "bottom"
    const tickCount = 5
    for (let i = 0; i < tickCount; i++) {
      const frac = i / (tickCount - 1)
      const tickTime = visibleWindow.start + frac * visSpan
      const tx = padX + frac * plotW
      ctx.textAlign =
        i === 0 ? "left" : i === tickCount - 1 ? "right" : "center"
      ctx.fillText(formatTC(tickTime), tx, h - 4)
    }
  }, [playTime, skipMode, visibleWindow, zoomScale])

  const activeSegment = useMemo(() => {
    const exact = DEMO_SEGMENTS.find(
      (s) => playTime >= s.start && playTime <= s.end + 0.35
    )
    if (exact) return exact
    return (
      [...DEMO_SEGMENTS].reverse().find((s) => s.start <= playTime) ??
      DEMO_SEGMENTS[0]
    )
  }, [playTime])

  const filteredDemoSegments = useMemo(() => {
    if (selectedSpeakers.size === 0) return DEMO_SEGMENTS
    return DEMO_SEGMENTS.filter((s) => selectedSpeakers.has(s.speakerId))
  }, [selectedSpeakers])

  const handleCanvasPointer = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const rect = e.currentTarget.getBoundingClientRect()
    const padX = 12
    const ratio = Math.min(
      1,
      Math.max(0, (e.clientX - rect.left - padX) / Math.max(1, rect.width - padX * 2))
    )
    const target =
      visibleWindow.start + ratio * (visibleWindow.end - visibleWindow.start)
    setPlayTime(target)
  }

  const toggleSpeaker = (id: "A" | "B") => {
    setSelectedSpeakers((prev) => {
      const next = new Set(prev)
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })
  }

  const handleCopyMcpCmd = async () => {
    try {
      await navigator.clipboard.writeText(AI_PROXY_ADD_CMD)
      setCopiedCmd(true)
      window.setTimeout(() => setCopiedCmd(false), 1800)
    } catch {
      setCopiedCmd(false)
    }
  }

  const handleCopySideStoreUrl = async () => {
    try {
      await navigator.clipboard.writeText(SIDESTORE_SOURCE_URL)
      setCopiedSideStore(true)
      window.setTimeout(() => setCopiedSideStore(false), 1800)
    } catch {
      setCopiedSideStore(false)
    }
  }

  return (
    <div className="min-h-dvh bg-background text-foreground selection:bg-selection-wash selection:text-foreground">
      {/* Minimal Sticky Masthead */}
      <header className="sticky top-0 z-30 border-b border-border bg-background/95 backdrop-blur-xs">
        <div className="mx-auto flex h-14 max-w-6xl items-center justify-between gap-4 px-4 sm:px-6">
          <a
            href="./"
            className="flex items-center gap-2.5 text-base font-semibold tracking-tight text-foreground"
          >
            <img
              src="./icon.svg"
              alt="ReVox"
              className="size-6 rounded-sm"
              width={24}
              height={24}
            />
            <span>ReVox</span>
          </a>

          <nav
            aria-label="Primary navigation"
            className="hidden items-center gap-6 text-sm font-medium text-muted-foreground md:flex"
          >
            <a href="./app/" className="transition-colors hover:text-foreground">
              {copy.navRemote}
            </a>
            <a
              href="./mcp.html"
              className="transition-colors hover:text-foreground"
            >
              {copy.navMcp}
            </a>
            <a
              href="./covpages/"
              className="transition-colors hover:text-foreground"
            >
              {copy.navCoverage}
            </a>
            <a
              href="https://github.com/yongjhih/revox"
              target="_blank"
              rel="noreferrer"
              className="transition-colors hover:text-foreground"
            >
              GitHub
            </a>
          </nav>

          <div className="flex items-center gap-2">
            <label className="sr-only" htmlFor="landing-lang-select">
              Language
            </label>
            <div className="relative flex items-center">
              <GlobeIcon className="pointer-events-none absolute left-2 size-3.5 text-muted-foreground" />
              <select
                id="landing-lang-select"
                value={uiLangChoice}
                onChange={(e) =>
                  setUiLangChoice(e.target.value as AppUILanguage)
                }
                className="h-8 rounded-md border border-border bg-card pr-2 pl-7 text-xs font-medium text-foreground focus:outline-none focus:ring-2 focus:ring-ring"
              >
                {UI_LANGUAGE_OPTIONS.map((opt) => (
                  <option key={opt.value} value={opt.value}>
                    {opt.short}
                  </option>
                ))}
              </select>
            </div>

            <Button
              variant="outline"
              size="icon-sm"
              onClick={() => setDarkMode((v) => !v)}
              aria-label="Toggle color theme"
            >
              {darkMode ? (
                <SunIcon className="size-4" />
              ) : (
                <MoonIcon className="size-4" />
              )}
            </Button>

            <Button
              size="sm"
              render={<a href="./app/" />}
              nativeButton={false}
              className="hidden sm:inline-flex"
            >
              {copy.navRemote}
              <ArrowRightIcon data-icon="inline-end" />
            </Button>
          </div>
        </div>
      </header>

      <main>
        {/* Asymmetric Editorial Hero + Live Interactive Acoustic Ledger Artifact */}
        <section className="mx-auto max-w-6xl px-4 pt-12 pb-16 sm:px-6 lg:pt-20 lg:pb-24">
          <div className="grid grid-cols-1 items-start gap-12 lg:grid-cols-12 lg:gap-10">
            <div className="flex flex-col gap-6 lg:col-span-5 lg:pt-2">
              <h1
                className="text-4xl font-semibold tracking-[-0.035em] text-foreground sm:text-5xl lg:text-[3.25rem] lg:leading-[1.08]"
                style={{ textWrap: "balance" }}
              >
                {copy.heroTitle}
              </h1>

              <p className="max-w-[54ch] text-base leading-relaxed text-muted-foreground">
                {copy.heroLead}
              </p>

              <div className="flex flex-wrap items-center gap-3 pt-1">
                <Button
                  size="lg"
                  render={<a href={SIDESTORE_ADD_URL} />}
                  nativeButton={false}
                >
                  <SmartphoneIcon data-icon="inline-start" />
                  {copy.ctaSideStore}
                </Button>

                <Button
                  size="lg"
                  variant="outline"
                  render={<a href="./app/" />}
                  nativeButton={false}
                >
                  <RadioIcon data-icon="inline-start" />
                  {copy.ctaRemote}
                  <ArrowRightIcon data-icon="inline-end" />
                </Button>

                <Button
                  size="lg"
                  variant="outline"
                  render={<a href="./mcp.html" />}
                  nativeButton={false}
                >
                  <CpuIcon data-icon="inline-start" />
                  {copy.ctaMcp}
                </Button>

                <a
                  href="https://github.com/yongjhih/revox"
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex h-10 items-center gap-1.5 px-2 text-sm font-medium text-muted-foreground underline-offset-4 hover:text-foreground hover:underline"
                >
                  {copy.ctaGithub}
                  <ExternalLinkIcon className="size-3.5" />
                </a>
              </div>

              <div className="flex flex-col gap-1.5 rounded-md border border-border bg-card px-3.5 py-2.5 text-xs">
                <span className="text-muted-foreground">
                  {copy.sideStoreHint}
                </span>
                <div className="flex items-center justify-between gap-2">
                  <code className="min-w-0 truncate font-mono text-[11px] text-foreground">
                    {SIDESTORE_SOURCE_URL}
                  </code>
                  <button
                    type="button"
                    onClick={handleCopySideStoreUrl}
                    className="inline-flex shrink-0 items-center gap-1 rounded-xs border border-border bg-background px-2 py-0.5 text-[11px] font-medium text-foreground transition-colors hover:bg-muted"
                  >
                    {copiedSideStore ? (
                      <CheckIcon className="size-3 text-live" />
                    ) : (
                      <CopyIcon className="size-3" />
                    )}
                    {copiedSideStore ? copy.copied : copy.copySourceUrl}
                  </button>
                </div>
              </div>

              <dl className="grid grid-cols-3 gap-4 border-t border-border pt-6 text-sm">
                <div>
                  <dt className="text-xs text-muted-foreground">iOS Native</dt>
                  <dd className="tabular-tc mt-1 font-semibold text-foreground">
                    iPhone · iPad · Duo
                  </dd>
                </div>
                <div>
                  <dt className="text-xs text-muted-foreground">On-Device ASR</dt>
                  <dd className="tabular-tc mt-1 font-semibold text-foreground">
                    16+ Languages
                  </dd>
                </div>
                <div>
                  <dt className="text-xs text-muted-foreground">MCP Pages</dt>
                  <dd className="tabular-tc mt-1 font-semibold text-foreground">
                    14 WebMCP Tools
                  </dd>
                </div>
              </dl>
            </div>

            {/* Interactive Acoustic Ledger Specimen */}
            <div className="lg:col-span-7">
              <div className="overflow-hidden rounded-lg border border-border bg-card">
                {/* Specimen Top Bar */}
                <div className="flex flex-wrap items-center justify-between gap-2 border-b border-border bg-secondary/50 px-4 py-2.5 text-xs">
                  <div className="flex items-center gap-2 font-medium text-foreground">
                    <span
                      className="size-2 rounded-xs bg-speech"
                      aria-hidden="true"
                    />
                    <span>{copy.demoLabel}</span>
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setZoomScale((z) => (z === 1 ? 3 : 1))}
                      className={cn(
                        "tabular-tc inline-flex items-center gap-1 rounded-sm border px-2 py-0.5 font-medium transition-colors",
                        zoomScale > 1
                          ? "border-primary bg-primary text-primary-foreground"
                          : "border-border bg-background text-muted-foreground hover:text-foreground"
                      )}
                    >
                      <ZoomInIcon className="size-3" />
                      {zoomScale}.0x
                    </button>
                    <button
                      type="button"
                      onClick={() => setStealthPreview((s) => !s)}
                      className={cn(
                        "inline-flex items-center gap-1 rounded-sm border px-2 py-0.5 font-medium transition-colors",
                        stealthPreview
                          ? "border-foreground bg-foreground text-background"
                          : "border-border bg-background text-muted-foreground hover:text-foreground"
                      )}
                    >
                      <MoonIcon className="size-3" />
                      {stealthPreview ? copy.demoStealthExit : copy.demoStealth}
                    </button>
                  </div>
                </div>

                {stealthPreview ? (
                  /* Authentic Pure-Black OLED Stealth Preview */
                  <div className="flex min-h-[372px] flex-col items-center justify-between bg-black px-6 py-10 text-center text-white/30">
                    <div className="flex items-center gap-2 text-xs">
                      <span className="size-1.5 animate-pulse rounded-full bg-[#d63a2f]/60" />
                      <span className="tabular-tc">REC · {formatTC(playTime)}</span>
                    </div>
                    <div className="flex flex-col items-center gap-3">
                      <div className="tabular-tc text-5xl font-light tracking-tight text-white/25">
                        {formatTC(playTime)}
                      </div>
                      <p className="max-w-sm text-xs leading-relaxed text-white/35">
                        {copy.demoStealthHint}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => setStealthPreview(false)}
                      className="rounded-full border border-white/20 px-4 py-1.5 text-xs text-white/55 transition-colors hover:border-white/40 hover:text-white/80"
                    >
                      {copy.demoStealthExit}
                    </button>
                  </div>
                ) : (
                  <div className="flex flex-col">
                    {/* Track Canvas */}
                    <div className="bg-track px-3 pt-3 pb-2 text-track-foreground">
                      <div className="mb-2 flex flex-wrap items-center justify-between gap-2 px-1 text-[11px] text-track-muted">
                        <div className="flex items-center gap-3">
                          <span className="inline-flex items-center gap-1.5">
                            <span className="size-2 rounded-xs bg-speech" />
                            Speech
                          </span>
                          <span className="inline-flex items-center gap-1.5">
                            <span className="size-2 rounded-xs bg-motion" />
                            Movement
                          </span>
                          <span className="inline-flex items-center gap-1.5">
                            <span className="size-2 rounded-xs bg-quiet" />
                            Quiet
                          </span>
                        </div>
                        <span className="tabular-tc font-medium text-track-foreground">
                          {formatTC(playTime)} / 00:42.0
                        </span>
                      </div>

                      <canvas
                        ref={canvasRef}
                        onPointerDown={handleCanvasPointer}
                        onPointerMove={(e) => {
                          if (e.buttons === 1) handleCanvasPointer(e)
                        }}
                        className="h-28 w-full cursor-ew-resize rounded-sm"
                        aria-label="Interactive acoustic speech and movement timeline"
                      />

                      {/* Live Transport + Skip Mode + Speaker Multi-Select */}
                      <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2 px-1 pb-1">
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            onClick={() => setIsPlaying((p) => !p)}
                            className="inline-flex h-7 items-center gap-1.5 rounded-sm bg-primary px-3 text-xs font-medium text-primary-foreground transition-opacity hover:opacity-90"
                          >
                            {isPlaying ? (
                              <PauseIcon className="size-3.5" />
                            ) : (
                              <PlayIcon className="size-3.5" />
                            )}
                            {isPlaying ? "Pause" : "Play"}
                          </button>

                          <div
                            role="group"
                            aria-label="Playback skip mode"
                            className="inline-flex overflow-hidden rounded-sm border border-white/15 bg-black/25 text-[11px]"
                          >
                            {(
                              [
                                ["off", copy.skipOff],
                                ["skipSilence", copy.skipSilence],
                                ["speechOnly", copy.skipSpeech],
                              ] as const
                            ).map(([mode, label]) => (
                              <button
                                key={mode}
                                type="button"
                                onClick={() => setSkipMode(mode)}
                                className={cn(
                                  "px-2 py-1 font-medium transition-colors",
                                  skipMode === mode
                                    ? "bg-white/15 text-white"
                                    : "text-track-muted hover:text-white"
                                )}
                              >
                                {label}
                              </button>
                            ))}
                          </div>
                        </div>

                        <div className="flex items-center gap-1.5 text-[11px]">
                          <button
                            type="button"
                            onClick={() => setSelectedSpeakers(new Set())}
                            className={cn(
                              "rounded-full px-2 py-0.5 font-medium transition-colors",
                              selectedSpeakers.size === 0
                                ? "bg-primary text-primary-foreground"
                                : "bg-white/10 text-track-muted hover:text-white"
                            )}
                          >
                            {copy.filterAll}
                          </button>
                          {(
                            [
                              ["A", "Claire", "CL", "#2c5e8a"],
                              ["B", "Ken", "KN", "#b8455c"],
                            ] as const
                          ).map(([id, name, initials, bg]) => {
                            const active = selectedSpeakers.has(id)
                            return (
                              <button
                                key={id}
                                type="button"
                                onClick={() => toggleSpeaker(id)}
                                className={cn(
                                  "inline-flex items-center gap-1 rounded-full py-0.5 pr-2 pl-1 font-medium transition-colors",
                                  active
                                    ? "bg-white text-[#15181e]"
                                    : "bg-white/10 text-track-foreground hover:bg-white/15"
                                )}
                              >
                                <span
                                  className="inline-flex size-4 items-center justify-center rounded-full text-[9px] font-bold text-white"
                                  style={{ backgroundColor: bg }}
                                >
                                  {initials}
                                </span>
                                {name}
                              </button>
                            )
                          })}
                        </div>
                      </div>
                    </div>

                    {/* Synchronized Lined Transcript Rows */}
                    <div className="divide-y divide-border bg-card">
                      {filteredDemoSegments.map((seg) => {
                        const isCurrent = activeSegment.id === seg.id
                        return (
                          <button
                            key={seg.id}
                            type="button"
                            onClick={() => setPlayTime(seg.start + 0.2)}
                            className={cn(
                              "grid w-full grid-cols-[58px_4px_minmax(0,1fr)] items-stretch gap-3 px-4 py-3 text-left transition-colors",
                              isCurrent
                                ? "bg-selection-wash/75 dark:bg-primary/15"
                                : "hover:bg-secondary/50"
                            )}
                          >
                            <span className="tabular-tc pt-0.5 text-xs text-muted-foreground">
                              {formatTC(seg.start)}
                            </span>
                            <span
                              className={cn(
                                "rounded-xs",
                                isCurrent
                                  ? "bg-primary"
                                  : seg.kind === "speech"
                                    ? "bg-speech"
                                    : "bg-motion"
                              )}
                              aria-hidden="true"
                            />
                            <div className="min-w-0">
                              <div className="mb-1 flex flex-wrap items-center gap-2 text-xs">
                                <span className="font-semibold text-foreground">
                                  {seg.speakerName}
                                </span>
                                <span className="tabular-tc rounded-sm bg-secondary px-1.5 py-0.5 text-[10px] font-medium text-muted-foreground">
                                  {seg.locale}
                                </span>
                                {seg.refinedFrom ? (
                                  <span className="inline-flex items-center gap-1 text-[10px] font-medium text-primary">
                                    <SparklesIcon className="size-2.5" />
                                    Context refined
                                  </span>
                                ) : null}
                              </div>
                              <p className="text-sm leading-snug text-foreground">
                                {seg.text}
                              </p>
                            </div>
                          </button>
                        )
                      })}
                    </div>
                  </div>
                )}
              </div>
            </div>
          </div>
        </section>

        {/* Real iOS Screen Recording Demo & 6-Screen Real App Gallery */}
        <section
          aria-labelledby="real-demo-heading"
          className="border-t border-border bg-secondary/30 py-16 lg:py-24"
        >
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="max-w-2xl">
              <h2
                id="real-demo-heading"
                className="text-3xl font-semibold tracking-[-0.03em] text-foreground sm:text-4xl"
                style={{ textWrap: "balance" }}
              >
                {showcaseCopy.title}
              </h2>
              <p className="mt-3 text-base leading-relaxed text-muted-foreground">
                {showcaseCopy.lead}
              </p>
            </div>

            <div className="mt-10 grid grid-cols-1 items-start gap-8 lg:grid-cols-12 lg:gap-10">
              {/* Left: Real 14-Second iPhone Screen Recording */}
              <div className="flex flex-col items-center lg:col-span-4">
                <div className="w-full max-w-[300px] overflow-hidden rounded-[34px] border border-border bg-[#0b0d12] p-2.5 shadow-xl shadow-black/15">
                  <video
                    ref={demoVideoRef}
                    src="./media/revox-ios-demo.mp4"
                    poster="./media/ios-details.webp"
                    autoPlay
                    loop
                    muted
                    playsInline
                    onPlay={() => setVideoPlaying(true)}
                    onPause={() => setVideoPlaying(false)}
                    className="aspect-[9/19.5] w-full rounded-[26px] bg-black object-cover"
                    aria-label="ReVox iOS screen recording walkthrough"
                  />
                </div>
                <div className="mt-4 flex w-full max-w-[300px] flex-col gap-1.5 text-center">
                  <div className="flex items-center justify-center gap-2 text-xs font-semibold text-foreground">
                    <span
                      className="size-2 rounded-full bg-speech"
                      aria-hidden="true"
                    />
                    <span>{showcaseCopy.videoLabel}</span>
                    <button
                      type="button"
                      onClick={toggleDemoVideo}
                      className="ml-1 inline-flex items-center gap-1 rounded-sm border border-border bg-card px-2 py-0.5 text-[11px] font-medium text-foreground transition-colors hover:bg-secondary"
                    >
                      {videoPlaying ? (
                        <PauseIcon className="size-3" />
                      ) : (
                        <PlayIcon className="size-3" />
                      )}
                      {videoPlaying
                        ? showcaseCopy.pauseVideo
                        : showcaseCopy.playVideo}
                    </button>
                  </div>
                  <p className="text-xs text-muted-foreground">
                    {showcaseCopy.videoMeta}
                  </p>
                </div>
              </div>

              {/* Right: Interactive 6-Screen Real App Screenshot Showcase */}
              <div className="flex flex-col gap-5 lg:col-span-8">
                {/* Feature Screen Selector Pills */}
                <div
                  role="tablist"
                  aria-label="ReVox iOS and iPadOS screenshots"
                  className="flex flex-wrap gap-2"
                >
                  {REAL_SCREENSHOTS.map((shot) => {
                    const selected = shot.id === activeShot.id
                    return (
                      <button
                        key={shot.id}
                        type="button"
                        role="tab"
                        aria-selected={selected}
                        onClick={() => setActiveShotId(shot.id)}
                        className={cn(
                          "rounded-md border px-3 py-1.5 text-xs font-medium transition-colors",
                          selected
                            ? "border-primary bg-primary text-primary-foreground"
                            : "border-border bg-card text-muted-foreground hover:border-foreground/30 hover:text-foreground"
                        )}
                      >
                        {shot.title[resolvedLang]}
                      </button>
                    )
                  })}
                </div>

                {/* Focused Real Screenshot Stage + Thumbnail Filmstrip */}
                <div className="grid grid-cols-1 items-center gap-6 rounded-lg border border-border bg-card p-5 sm:grid-cols-12">
                  <div
                    className={cn(
                      "flex justify-center",
                      activeShot.device === "ipad"
                        ? "sm:col-span-7"
                        : "sm:col-span-5"
                    )}
                  >
                    <div
                      className={cn(
                        "overflow-hidden border border-border bg-[#0b0d12] p-2 shadow-lg shadow-black/10",
                        activeShot.device === "ipad"
                          ? "w-full rounded-[22px]"
                          : "w-full max-w-[235px] rounded-[28px]"
                      )}
                    >
                      <img
                        src={activeShot.src}
                        alt={activeShot.alt}
                        loading="lazy"
                        className={cn(
                          "w-full bg-black object-cover",
                          activeShot.device === "ipad"
                            ? "rounded-[15px]"
                            : "aspect-[9/19.5] rounded-[21px]"
                        )}
                      />
                    </div>
                  </div>

                  <div
                    className={cn(
                      "flex flex-col gap-4",
                      activeShot.device === "ipad"
                        ? "sm:col-span-5"
                        : "sm:col-span-7"
                    )}
                  >
                    <div>
                      <h3 className="text-xl font-semibold tracking-tight text-foreground">
                        {activeShot.title[resolvedLang]}
                      </h3>
                      <p className="mt-2.5 text-sm leading-relaxed text-muted-foreground">
                        {activeShot.caption[resolvedLang]}
                      </p>
                    </div>

                    {/* Quick visual thumbnail strip of all 6 real captures */}
                    <div className="grid grid-cols-6 gap-2 border-t border-border pt-4">
                      {REAL_SCREENSHOTS.map((shot) => {
                        const selected = shot.id === activeShot.id
                        return (
                          <button
                            key={shot.id}
                            type="button"
                            onClick={() => setActiveShotId(shot.id)}
                            aria-label={shot.title[resolvedLang]}
                            className={cn(
                              "overflow-hidden rounded-md border bg-black p-0.5 transition-all",
                              selected
                                ? "border-primary ring-2 ring-primary/35"
                                : "border-border opacity-70 hover:opacity-100"
                            )}
                          >
                            <img
                              src={shot.src}
                              alt=""
                              loading="lazy"
                              className="aspect-[9/16] w-full rounded-xs object-cover object-top"
                            />
                          </button>
                        )
                      })}
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Band 1: Full-Bleed Obsidian Band — Stealth Mobile Capture */}
        <section className="rail-surface border-y border-sidebar-border bg-sidebar py-16 text-sidebar-foreground lg:py-24">
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="grid grid-cols-1 gap-10 lg:grid-cols-12">
              <div className="lg:col-span-5">
                <h2
                  className="text-3xl font-semibold tracking-[-0.03em] text-sidebar-foreground sm:text-4xl"
                  style={{ textWrap: "balance" }}
                >
                  {copy.bandCaptureTitle}
                </h2>
                <p className="mt-4 max-w-[50ch] text-base leading-relaxed text-sidebar-foreground/75">
                  {copy.bandCaptureLead}
                </p>

                <div className="mt-8 flex flex-wrap gap-3 text-xs text-sidebar-foreground/80">
                  <span className="inline-flex items-center gap-1.5 rounded-md border border-sidebar-border bg-sidebar-accent px-3 py-1.5">
                    <SmartphoneIcon className="size-3.5 text-speech" />
                    iPhone · iPad · iPhone Duo
                  </span>
                  <span className="inline-flex items-center gap-1.5 rounded-md border border-sidebar-border bg-sidebar-accent px-3 py-1.5">
                    <PictureInPicture2Icon className="size-3.5 text-primary" />
                    PiP + Lock Screen Controls
                  </span>
                  <span className="inline-flex items-center gap-1.5 rounded-md border border-sidebar-border bg-sidebar-accent px-3 py-1.5">
                    <HeadphonesIcon className="size-3.5 text-live" />
                    AirPods Voice Isolation &amp; Spatial
                  </span>
                </div>
              </div>

              <div className="divide-y divide-sidebar-border border-t border-sidebar-border lg:col-span-7 lg:border-t-0">
                {copy.capturePoints.map((pt) => (
                  <div
                    key={pt.title}
                    className="grid grid-cols-1 gap-2 py-5 sm:grid-cols-12 sm:gap-6"
                  >
                    <h3 className="text-sm font-semibold text-sidebar-foreground sm:col-span-5">
                      {pt.title}
                    </h3>
                    <p className="text-sm leading-relaxed text-sidebar-foreground/72 sm:col-span-7">
                      {pt.body}
                    </p>
                  </div>
                ))}
              </div>
            </div>
          </div>
        </section>

        {/* Band 2: On-Device ASR & Contextual Self-Correction */}
        <section className="mx-auto max-w-6xl px-4 py-16 sm:px-6 lg:py-24">
          <div className="grid grid-cols-1 gap-12 lg:grid-cols-12">
            <div className="lg:col-span-6">
              <h2
                className="text-3xl font-semibold tracking-[-0.03em] text-foreground sm:text-4xl"
                style={{ textWrap: "balance" }}
              >
                {copy.bandAsrTitle}
              </h2>
              <p className="mt-4 max-w-[58ch] text-base leading-relaxed text-muted-foreground">
                {copy.bandAsrLead}
              </p>

              <div className="mt-8 space-y-6">
                {copy.asrPoints.map((pt) => (
                  <div
                    key={pt.title}
                    className="border-t border-border pt-4"
                  >
                    <h3 className="text-sm font-semibold text-foreground">
                      {pt.title}
                    </h3>
                    <p className="mt-1.5 text-sm leading-relaxed text-muted-foreground">
                      {pt.body}
                    </p>
                  </div>
                ))}
              </div>
            </div>

            {/* Real Measured Contextual Backfill Specimen */}
            <div className="flex flex-col justify-center lg:col-span-6">
              <div className="overflow-hidden rounded-lg border border-border bg-card">
                <div className="flex items-center justify-between border-b border-border bg-secondary/50 px-4 py-2.5 text-xs">
                  <span className="inline-flex items-center gap-1.5 font-semibold text-foreground">
                    <SparklesIcon className="size-3.5 text-primary" />
                    SpeechAnalyzer · Live Context Backfill
                  </span>
                  <span className="tabular-tc text-muted-foreground">
                    00:20.0 – 00:29.0
                  </span>
                </div>

                <div className="space-y-4 p-5">
                  <div>
                    <div className="mb-1.5 flex items-center justify-between text-xs">
                      <span className="font-medium text-muted-foreground">
                        {copy.contextBeforeLabel}
                      </span>
                      <span className="tabular-tc font-mono text-[11px] text-speech">
                        script 0.00
                      </span>
                    </div>
                    <p className="rounded-md border border-border bg-secondary/40 px-3.5 py-2.5 font-mono text-xs leading-relaxed text-muted-foreground line-through decoration-speech/50">
                      Hi everyone good morning welcome to googleio It&apos;s grat to
                      have alivew with us.e have a few00 dive。
                    </p>
                  </div>

                  <div>
                    <div className="mb-1.5 flex items-center justify-between text-xs">
                      <span className="font-semibold text-foreground">
                        {copy.contextAfterLabel}
                      </span>
                      <span className="tabular-tc font-mono text-[11px] text-live">
                        script 0.95
                      </span>
                    </div>
                    <p className="rounded-md border border-primary/40 bg-selection-wash/70 px-3.5 py-3 text-sm font-medium leading-relaxed text-foreground dark:bg-primary/15">
                      Hi, everyone. Good morning, welcome to Google IO. It&apos;s
                      great to have all of you with us. We have a few thousand
                      developers...
                    </p>
                  </div>

                  <p className="text-xs leading-relaxed text-muted-foreground">
                    {copy.contextCaption}
                  </p>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Band 3: People, Places, Timeline Zoom, Passkey & Sleep Ledger */}
        <section className="border-y border-border bg-secondary/35 py-16 lg:py-24">
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="max-w-2xl">
              <h2
                className="text-3xl font-semibold tracking-[-0.03em] text-foreground sm:text-4xl"
                style={{ textWrap: "balance" }}
              >
                {copy.bandArchiveTitle}
              </h2>
              <p className="mt-4 text-base leading-relaxed text-muted-foreground">
                {copy.bandArchiveLead}
              </p>
            </div>

            <div className="mt-10 divide-y divide-border border-y border-border">
              {copy.archiveItems.map((item, idx) => {
                const icons = [
                  UsersIcon,
                  FastForwardIcon,
                  FingerprintIcon,
                  WavesIcon,
                ]
                const Icon = icons[idx] ?? MicIcon
                return (
                  <div
                    key={item.title}
                    className="grid grid-cols-1 gap-3 py-6 md:grid-cols-12 md:items-baseline md:gap-6"
                  >
                    <div className="flex items-center gap-2.5 md:col-span-4">
                      <Icon className="size-4 shrink-0 text-primary" />
                      <h3 className="text-base font-semibold text-foreground">
                        {item.title}
                      </h3>
                    </div>
                    <div className="tabular-tc text-xs font-medium text-muted-foreground md:col-span-3">
                      {item.meta}
                    </div>
                    <p className="text-sm leading-relaxed text-muted-foreground md:col-span-5">
                      {item.body}
                    </p>
                  </div>
                )
              })}
            </div>
          </div>
        </section>

        {/* Band 4: Zero-Backend Webapp Remote (/app) & MCP Pages */}
        <section className="mx-auto max-w-6xl px-4 py-16 sm:px-6 lg:py-24">
          <div className="grid grid-cols-1 gap-10 lg:grid-cols-12">
            <div className="lg:col-span-5">
              <h2
                className="text-3xl font-semibold tracking-[-0.03em] text-foreground sm:text-4xl"
                style={{ textWrap: "balance" }}
              >
                {copy.bandRemoteTitle}
              </h2>
              <p className="mt-4 text-base leading-relaxed text-muted-foreground">
                {copy.bandRemoteLead}
              </p>

              <div className="mt-6 flex flex-wrap gap-3">
                <Button
                  size="lg"
                  render={<a href="./app/" />}
                  nativeButton={false}
                >
                  {copy.openRemoteBtn}
                  <ArrowRightIcon data-icon="inline-end" />
                </Button>
                <Button
                  size="lg"
                  variant="outline"
                  render={
                    <a
                      href={AI_PROXY_CONNECT_URL}
                      target="_blank"
                      rel="noreferrer"
                    />
                  }
                  nativeButton={false}
                >
                  <CpuIcon data-icon="inline-start" />
                  {copy.mcpConnectBtn}
                </Button>
              </div>
            </div>

            <div className="flex flex-col gap-6 lg:col-span-7">
              <div className="divide-y divide-border rounded-lg border border-border bg-card">
                {copy.remoteSteps.map((step) => (
                  <div key={step.title} className="px-5 py-4">
                    <h3 className="text-sm font-semibold text-foreground">
                      {step.title}
                    </h3>
                    <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                      {step.body}
                    </p>
                  </div>
                ))}
              </div>

              <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-border bg-track px-4 py-3 text-track-foreground">
                <code className="min-w-0 flex-1 overflow-x-auto font-mono text-xs text-track-foreground">
                  {AI_PROXY_ADD_CMD}
                </code>
                <button
                  type="button"
                  onClick={handleCopyMcpCmd}
                  className="inline-flex shrink-0 items-center gap-1.5 rounded-sm border border-white/15 bg-white/10 px-2.5 py-1 text-xs font-medium text-white transition-colors hover:bg-white/20"
                >
                  {copiedCmd ? (
                    <CheckIcon className="size-3.5 text-live" />
                  ) : (
                    <CopyIcon className="size-3.5" />
                  )}
                  {copiedCmd ? copy.copied : copy.copyCmd}
                </button>
              </div>
            </div>
          </div>
        </section>
      </main>

      {/* Clean Editorial Footer */}
      <footer className="border-t border-border bg-card py-10">
        <div className="mx-auto flex max-w-6xl flex-col justify-between gap-6 px-4 sm:flex-row sm:items-center sm:px-6">
          <div className="flex flex-col gap-1.5">
            <div className="flex items-center gap-2 text-sm font-semibold text-foreground">
              <img
                src="./icon.svg"
                alt="ReVox"
                className="size-5 rounded-xs"
                width={20}
                height={20}
              />
              <span>ReVox</span>
              <span className="inline-flex items-center gap-1 text-xs font-normal text-muted-foreground">
                <ShieldCheckIcon className="size-3.5 text-live" />
                Offline-first · Zero backend
              </span>
            </div>
            <p className="max-w-xl text-xs text-muted-foreground">
              {copy.footerNote}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-4 text-xs font-medium text-muted-foreground">
            <a
              href="./sidestore.json"
              className="hover:text-foreground hover:underline"
            >
              SideStore Source
            </a>
            <a href="./app/" className="hover:text-foreground hover:underline">
              /app ({copy.navRemote})
            </a>
            <a
              href="./mcp.html"
              className="hover:text-foreground hover:underline"
            >
              mcp.html
            </a>
            <a
              href="./covpages/"
              className="hover:text-foreground hover:underline"
            >
              {copy.navCoverage}
            </a>
            <a
              href="https://github.com/yongjhih/revox"
              target="_blank"
              rel="noreferrer"
              className="hover:text-foreground hover:underline"
            >
              GitHub
            </a>
          </div>
        </div>
      </footer>
    </div>
  )
}
