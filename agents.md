# Accessible IPTV Client for iOS - agent notes

iOS port of the Android app (serrebidev/Accessible-IPTV-Client-Android, local checkout
`../accessible IPTV client Android`). One SwiftUI target for iPhone, iPad, Apple TV and Vision Pro,
plus a CarPlay audio scene. iOS 18 / tvOS 18 / visionOS 2 (SwiftVLC's minimum).

## Layout

- `Core/` - Swift package `IPTVCore`: M3U, XMLTV (own streaming XML reader over gzip chunks), catch-up,
  Xtream, Stalker, SQLite guide (`Epg`), `Library` (port of Android `App.kt`), prefs, recording loop,
  TS clock, live cushion and reconnect, subtitle cues. No UIKit. Tests in `Core/Tests` are ports of the
  Android ParsingTest/CoreTest/GuideTest/AppTest/FeatureTest.
- `App/` - SwiftUI screens (one per Android activity), `PlayerController` (libVLC 4 via SwiftVLC),
  `RecorderCenter`, `CarPlay.swift`, `VoiceSearch`.
- `Resources/<lang>.lproj` - generated. `tools/android_strings.py` converts the Android strings.xml
  (14 languages) and holds the iOS-only strings; `tools/build_help.py` builds help.md from the Android
  help with iOS paragraphs. A new user-facing string goes into `EXTRA` with all 14 languages.
  Hungarian uses the desktop translator's terms (műsorújság, rögzítés, importálás). Typographic ’ only.
- `project.yml` - XcodeGen; the .xcodeproj is not committed.

## Test

- Windows: `swift test` in `Core` runs everything except SQLite and gzip (Swift 6.4 toolchain via winget
  Swift.Toolchain; set PATH to Toolchains/6.4.1+Asserts/usr/bin and Runtimes/6.4.1/usr/bin, SDKROOT to the
  Windows.sdk). macOS CI runs all of it.
- The app itself only builds on macOS: push and read the Build workflow.

## Rules

- AVPlayer prefers compatible streams; raw MPEG-TS goes to AetherEngine 7.48.0 (pinned by revision in
  project.yml; FFmpeg demux, VideoToolbox decode) since 0.6.5 — libVLC's fixed network cache rebuffered
  on bursty restreamed sources (KCPQ). Live joins use `liveJoinProfile: .fastZap` and NEVER pass
  `liveEdgeCushionSeconds`: in this engine the cushion is a join gate (a join holds until that much
  media stands behind the edge, 1x on raw TS; .standard's own holdback floor is 18 s), so the saved
  25 s buffer made every tune wait ~20 s in 0.6.5 — fixed in 0.6.6, with probe budgets tightened to
  10 MB / 10 s. An AetherEngine failure before the first frame demotes the screen to libVLC once. libVLC 4 still handles the
  compatibility formats and fallback through SwiftVLC, pinned in project.yml to the serrebi/SwiftVLC
  fork on git.serrebiradio.com (branch accessible-iptv, on harflabs/SwiftVLC), which only adds `Player.setVideoEnabled`. Rebase that one commit to
  update. One `VLCInstance.app` with application-managed audio session; warmed at launch.
- libVLC 4 options (`StreamOptions` in Playback.swift): `:http-reconnect` is dead (legacy HTTP module
  only); live `.ts` uses `:http-continuous=1` (reconnect in place, never on HLS or files: it refetches a
  finished body forever). HLS through VLC ignores network-caching: `:adaptive-livedelay` (15 s floor).
  Provider URLs stay `.ts` (Dispatcharr answers `.m3u8` with 500), unless `allowed_output_formats` has
  m3u8 but no ts (teleelevidenie: `Panel.hlsOnly`). On iPhone/iPad, VideoRelay uses
  shipped VLC transcode/HLS modules to create local H.264/AAC HLS for AirPlay video and Chromecast.
  No separate server. Conversion needs foreground use and receiver access to the phone’s LAN address.
  PlaybackTeardown waits for VLC’s asynchronous stop (`stopAndWait`) before another provider reader
  starts. Preserve HLS manifest normalization, complete-manifest caching and expired-segment cleanup:
  libVLC's hls output emits absent rendition references, an incorrect EVENT tag, and leaves evicted
  files on disk. libVLC 4 has no public cookie API: a playlist Cookie header is not sent.
- Text subtitles come out of libVLC as text (`Player.textSubtitleStream`, enabled before the first
  play): closed captions, teletext, ASS and stream tracks are shown by the app and spoken; libVLC no
  longer draws them. On the AetherEngine path the same text arrives as the engine's published
  subtitle cues; the first subtitle track is selected as soon as tracks are known so cues flow —
  but only when subtitles are on: subtitles are opt-in (`Prefs.subtitlesEnabled`, default off, and
  `speakSubtitles` defaults off too). Picking a track or a subtitle file in the player counts as
  opting in for that session (`PlayerController.subtitlesAllowed`); choosing Off clears it. On the
  native path `appliesMediaSelectionCriteriaAutomatically` follows the opt-in, so system caption
  preferences (and iOS 27 generated subtitles) never switch subtitles on unasked; when opted in,
  the criteria apply and the iOS 26.4+ player shows a System subtitles button
  (`AVLegibleMediaOptionsMenuController`: track selection incl. generated/translated options,
  plus caption style preview). Native track names gain a generated/translated suffix from the
  option's media characteristics, which AVKit's own menu adds automatically but a custom list
  must derive itself.
  Loaded SRT/WebVTT files keep their own cue reader (also spoken while relaying).
  Bitmap subtitles (DVB, PGS) stay in the picture and cannot be spoken.
- Live buffer: `Cushion` in Playback.swift - quick start 0.5 s, the saved setting plus a second per
  stall. The player never sets a rate below 1 (2026-10-17, the desktop's rule): filling the buffer must
  not slow playback down, and the buffer only grows from what the server hands over ahead of real time.
  Dispatcharr channels (`Channel.isDispatcharr`: the M3U header's `catchup-timezone`, or `x-dispatcharr`
  set by `Xtream.panel` when player_api's server_info lacks https_port and rtmp_port) open with the whole
  saved buffer, no quick start (2026-10-27, Android parity: ExoPlayer resumes only with the saved
  buffer after a rebuffer; libVLC cannot grow its cache after the open, so 0.5 s stayed 0.5 s and every
  short source gap was heard). A stall does not grow it. Startup deadlines (`StallTracker`) are the
  cache fill plus 25 s / 30 s, since the server's own startup comes first. Never read
  `player.statistics` before Playing: it stalls libVLC's open.
- Background: UIBackgroundModes audio. Playback continues with the screen locked (video track off).
- Picture in Picture (0.7.2): the native AVPlayerViewController allows PiP and starts it
  automatically from inline when the app backgrounds; its window's transport controls work
  through the player, and its delegate restores the full player screen. The controller's
  `scene()` keeps the native surface attached while PiP is active (detaching kills the
  window). On the AetherEngine path the controller owns an AVPictureInPictureController
  over the engine's `softwarePiPSource` (rebuilt per session), starts it from the player's
  Picture in Picture button or as the app resigns active, sets
  `aether.pictureInPictureActive` from the PiP delegate (the engine's keepalive and its
  in-window subtitle compositor hang off it), and answers the window's play/pause and
  skip from the source. libVLC has no PiP; its sessions keep background audio only.
  Recording keeps the app awake with a silent looping sound while recording or a schedule is within 6 h;
  otherwise a local notification at start time asks to open the app. iOS cannot wake an app on time.
- tvOS: data and recordings live in Caches (no persistent storage); no file picker, voice or notifications.
- Never put `.accessibilityLabel` on an inline Picker: it replaces the name of every option (0.8.18).
- Accessibility: follow cvs-health/ios-swiftui-accessibility-techniques. Rows are one element
  (`.row(speech, actions:)`): VoiceOver custom actions + context menu, never per-row buttons. Headings via
  `.heading()`. Status changes go through `announce()`. Errors: text under the field, VoiceOver focus moved
  there, error announced. Blunt wording, explanations in Help.
- Settings keys and JSON shapes match the Android app, so its export imports here.

## Siri and Apple Intelligence

- Actions live in `App/AppIntents.swift` (channels), `ProgrammeIntents.swift`, `GuideIntents.swift`, `PlayerIntents.swift`, `RecordingIntents.swift`. Time rules are in `Core/.../GuideWindow.swift` so Windows can test them. Audit and decisions: `research_notes/Apple Intelligence iOS 27.3/audit.md`.
- A new action: title and description keys in `tools/siri_strings.py` (14 languages; the description says what it does for someone who has never seen the app, because Siri’s model reads it), a line in `App/SiriAITools.swift`, a test if it has logic. Never put a stream URL, login or key in an entity, dialog or shared text: entity text goes through `ChannelDiscovery.publicText`.
- Apple allows ten `AppShortcut`s and `IPTVShortcuts` is at ten (`SiriActionsTests` enforces it). A new phrase replaces one. Phrase slots take entities and enums, not String. Translate phrases in `SIRI_SHORTCUTS`.
- `App/SiriAITools.swift` compiles only when the Build workflow finds `protocol ToolIntent` in the selected SDK and defines `SIRI_AI_SDK` (run notice says ON or OFF). The runner has had Xcode 27.3 since December 2026. Apple allows 40 tools and `ExtractAppIntentsMetadata` fails the build past that; the list is 39 since 0.8.17 merged the near-identical actions into one tool with a choice parameter (pause/resume/stop, cast/stop, SharePlay start/leave, refresh guide/channels, remind set/cancel, watch/download programme, open guide/programme, the three shares). A new tool means merging or dropping one first. Still to adopt: `.video.playContent` and `@Property(description:)`, and check `Resources/Skills.skillsbundle` was compiled rather than copied.
- Actions that begin a recording or need a window open the app (`openAppWhenRun`); the keep-alive sound cannot start in the background. `ListenToChannelIntent` and player controls are `AudioPlaybackIntent` and run without opening it.

## Release

1. Bump `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION`) in project.yml, add a `## X.Y.Z` section to
   CHANGELOG.md, commit, tag `vX.Y.Z`, push with the tag.
   Builds are signed with the owner's AltStore Apple Development certificate (team J7645K945T) from repo
   secrets IOS_SIGNING_P12 / IOS_SIGNING_P12_PASSWORD. Preserve `App/AccessibleIPTV.entitlements` when
   signing: SharePlay needs `com.apple.developer.group-session`, including in the installation profile.
   AltStore's source must list this entitlement. No secrets (fork PR) = unsigned build.
2. The Build workflow (macos runner) publishes `AccessibleIPTV-X.Y.Z-{iOS,tvOS,visionOS}.ipa` to the release.
3. In `../serrebiALT`: `python add_app.py AccessibleIPTV-X.Y.Z-iOS.ipa --url <release asset url> --notes "..."`,
   commit and push apps.json. AltStore re-signs the .ipa with the user’s own profile on install.
   AltStore PAL refuses the source (no `marketplaceID`: the apps are not notarized) and also answers `altstore://`,
   so the app opens stores through `Updater.storeLink` only. Never invent a `marketplaceID`: Classic then refuses the source.

## Agent skills

### Issue tracker

Issues are tracked in this repo's GitHub Issues, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
