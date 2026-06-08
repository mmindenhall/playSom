# Channel Pinning and Live Now-Playing — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add channel pinning (with hover/right-click toggle), per-row hover tooltips, a dynamic popover height that grows with pin count, a live menubar now-playing tooltip, and real-time track updates sourced from ICY in-band metadata.

**Architecture:** Two new services (`PinnedChannelsService`, `MenuBarTooltipUpdater`) parallel the existing `FavoritesService`. `RadioViewModel` gains a `displayedChannels` computed that partitions channels into pinned/unpinned while preserving the existing listener-count sort. `AudioPlayer` observes `AVPlayerItem.timedMetadata` (KVO) and publishes a `liveTrack` string that replaces the 60s-polled `lastPlaying` as the source of truth wherever "currently playing" is shown.

**Tech Stack:** Swift 5, SwiftUI, AppKit (`NSStatusBarButton` for the menubar tooltip), AVFoundation (`AVPlayer`/`AVPlayerItem.timedMetadata`), Combine, `UserDefaults` for pin persistence.

**Testing approach:** This project has no test target. Every task ends with a `xcodebuild` build verification plus an explicit manual smoke-test checklist. Adding a test target is out of scope for the upstream PR.

**Spec:** `docs/superpowers/specs/2026-06-07-channel-pinning-and-now-playing-design.md`

---

## File Map

**New files:**
- `playSom/Models/PinnedChannel.swift` — `Codable` value object.
- `playSom/Services/PinnedChannelsService.swift` — pin state + UserDefaults persistence.
- `playSom/Services/MenuBarTooltipUpdater.swift` — AppKit bridge that updates the `NSStatusBarButton`'s `toolTip`.

**Modified files:**
- `playSom/ViewModels/RadioViewModel.swift` — adds `pinnedService`, replaces `filteredChannels` with `displayedChannels`, adds `currentTrackDisplay`, wires `audioPlayer.$liveTrack` to `NowPlayingService`.
- `playSom/Services/AudioPlayer.swift` — adds `@Published liveTrack`, KVO on `AVPlayerItem.timedMetadata`.
- `playSom/Services/NowPlayingService.swift` — adds `updateTrackTitle(_:)`.
- `playSom/Views/ChannelListView.swift` — two-section rendering with labeled divider; pin button per row; `.help()` tooltip; `.contextMenu`.
- `playSom/Views/MenuBarView.swift` — switch call site to `displayedChannels`; dynamic frame height.
- `playSom/Views/NowPlayingView.swift` — read `currentTrackDisplay` instead of `channel.lastPlaying`.
- `playSom/playSomApp.swift` — instantiate `MenuBarTooltipUpdater` and call `.start(viewModel:)`.

---

## Conventions

**Build verification command** (used at the end of every task):
```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected output ends with `** BUILD SUCCEEDED **`. If there are warnings, leave them; only fix errors.

**Commit format:** Conventional, present tense, focused on the user-visible change. No `Co-Authored-By` lines (this is a fork bound for an upstream PR — commits should look like the user's own work).

**Manual test setup:** Open `playSom.xcodeproj` in Xcode, build & run (⌘R). The app launches as a menubar item. Click the radio icon in the menubar to open the popover.

---

## Task 1: Add `PinnedChannel` model

**Files:**
- Create: `playSom/Models/PinnedChannel.swift`

- [ ] **Step 1: Create the file**

Write `playSom/Models/PinnedChannel.swift`:

```swift
import Foundation

/// A channel the user has pinned to the top of the channel list.
struct PinnedChannel: Codable, Hashable, Identifiable {
    let id: String
    let pinnedAt: Date
}
```

- [ ] **Step 2: Add to Xcode project**

Open `playSom.xcodeproj` in Xcode. In the Project Navigator, right-click the `Models` group, choose **Add Files to "playSom"…**, select `PinnedChannel.swift`, ensure the `playSom` target is checked, click **Add**.

- [ ] **Step 3: Build**

Run:
```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add playSom/Models/PinnedChannel.swift playSom.xcodeproj
git commit -m "Add PinnedChannel model"
```

---

## Task 2: Add `PinnedChannelsService`

**Files:**
- Create: `playSom/Services/PinnedChannelsService.swift`

- [ ] **Step 1: Create the file**

Write `playSom/Services/PinnedChannelsService.swift`:

```swift
import Foundation

/// Persists pinned channel IDs to UserDefaults.
@MainActor
final class PinnedChannelsService: ObservableObject {

    private static let storageKey = "com.playSom.pinnedChannels"

    @Published private(set) var pinnedIds: Set<String> = []
    private var pinned: [PinnedChannel] = []

    init() {
        load()
    }

    // MARK: - Public API

    func isPinned(id: String) -> Bool {
        pinnedIds.contains(id)
    }

    func pin(id: String) {
        guard !pinnedIds.contains(id) else { return }
        pinned.append(PinnedChannel(id: id, pinnedAt: Date()))
        pinnedIds.insert(id)
        save()
    }

    func unpin(id: String) {
        guard pinnedIds.contains(id) else { return }
        pinned.removeAll { $0.id == id }
        pinnedIds.remove(id)
        save()
    }

    @discardableResult
    func togglePin(id: String) -> Bool {
        if pinnedIds.contains(id) {
            unpin(id: id)
            return false
        } else {
            pin(id: id)
            return true
        }
    }

    func clearAll() {
        pinned.removeAll()
        pinnedIds.removeAll()
        save()
    }

    // MARK: - Persistence

    private func save() {
        do {
            let data = try JSONEncoder().encode(pinned)
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        } catch {
            print("[PinnedChannelsService] save failed: \(error)")
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey) else { return }
        do {
            pinned = try JSONDecoder().decode([PinnedChannel].self, from: data)
            pinnedIds = Set(pinned.map { $0.id })
        } catch {
            print("[PinnedChannelsService] load failed: \(error)")
        }
    }
}
```

- [ ] **Step 2: Add to Xcode project**

In Xcode Project Navigator, right-click the `Services` group, **Add Files to "playSom"…**, select `PinnedChannelsService.swift`, ensure `playSom` target is checked, **Add**.

- [ ] **Step 3: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add playSom/Services/PinnedChannelsService.swift playSom.xcodeproj
git commit -m "Add PinnedChannelsService for channel pin persistence"
```

---

## Task 3: Integrate `PinnedChannelsService` into `RadioViewModel`

**Files:**
- Modify: `playSom/ViewModels/RadioViewModel.swift`
- Modify: `playSom/Views/MenuBarView.swift`

- [ ] **Step 1: Add `pinnedService` and `displayedChannels` to `RadioViewModel`**

In `playSom/ViewModels/RadioViewModel.swift`, locate the `// MARK: - Services` section (around line 23) and add `pinnedService` immediately after `favoritesService`:

```swift
let pinnedService = PinnedChannelsService()
```

Then locate `var filteredChannels: [Channel]` (lines 34-45) and replace the entire computed property with:

```swift
/// Channels filtered by search text, partitioned with pinned channels first.
/// Pinned and unpinned groups each preserve the existing listener-count sort.
var displayedChannels: [Channel] {
    let base = searchText.isEmpty
        ? channels
        : channels.filter {
            let query = searchText.lowercased()
            return $0.title.lowercased().contains(query) ||
                   $0.genre.lowercased().contains(query) ||
                   $0.description.lowercased().contains(query) ||
                   $0.dj.lowercased().contains(query)
        }

    let pinned   = base.filter {  pinnedService.isPinned(id: $0.id) }
    let unpinned = base.filter { !pinnedService.isPinned(id: $0.id) }
    return pinned + unpinned
}
```

- [ ] **Step 2: Add Combine sink for `pinnedService`**

In `RadioViewModel.setupBindings()` (around line 160-181), immediately after the existing `favoritesService.objectWillChange` sink, add:

```swift
pinnedService.objectWillChange
    .receive(on: DispatchQueue.main)
    .sink { [weak self] _ in
        self?.objectWillChange.send()
    }
    .store(in: &cancellables)
```

- [ ] **Step 3: Update the call site in `MenuBarView`**

In `playSom/Views/MenuBarView.swift` line 64, change:

```swift
channels: viewModel.filteredChannels,
```

to:

```swift
channels: viewModel.displayedChannels,
```

- [ ] **Step 4: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Manual smoke test**

Build & run (⌘R in Xcode). Open the popover. Verify:
- Channel list renders identically to before.
- Search still filters channels.
- Playing a channel still works.

No pins exist yet, so there's no visible UI change — just verify nothing broke.

- [ ] **Step 6: Commit**

```bash
git add playSom/ViewModels/RadioViewModel.swift playSom/Views/MenuBarView.swift
git commit -m "Wire PinnedChannelsService into RadioViewModel with displayedChannels"
```

---

## Task 4: Two-section channel list with labeled divider

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`

- [ ] **Step 1: Update `ChannelListView` to accept the pinned predicate**

In `playSom/Views/ChannelListView.swift`, change the `ChannelListView` struct (lines 4-30). Replace the entire `struct ChannelListView` declaration with:

```swift
/// Scrollable list of SomaFM channels, partitioned into Pinned and All-channels sections.
struct ChannelListView: View {

    let channels: [Channel]
    let currentChannel: Channel?
    let isPlaying: Bool
    let isVisible: Bool
    let isPinned: (Channel) -> Bool
    let isSearching: Bool
    let onSelect: (Channel) -> Void
    let onTogglePin: (Channel) -> Void

    private var pinnedChannels: [Channel] {
        channels.filter(isPinned)
    }

    private var unpinnedChannels: [Channel] {
        channels.filter { !isPinned($0) }
    }

    private var showSectionLabels: Bool {
        !isSearching && !pinnedChannels.isEmpty && !unpinnedChannels.isEmpty
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                if showSectionLabels {
                    sectionLabel("Pinned")
                }
                ForEach(pinnedChannels) { channel in
                    row(for: channel)
                }
                if showSectionLabels {
                    sectionLabel("All channels")
                        .padding(.top, 6)
                }
                ForEach(unpinnedChannels) { channel in
                    row(for: channel)
                }
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.automatic)
    }

    private func row(for channel: Channel) -> some View {
        ChannelRow(
            channel: channel,
            isPinned: isPinned(channel),
            isActive: currentChannel?.id == channel.id,
            isPlaying: currentChannel?.id == channel.id && isPlaying,
            isVisible: isVisible,
            onSelect: { onSelect(channel) },
            onTogglePin: { onTogglePin(channel) }
        )
    }

    private func sectionLabel(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 2)
    }
}
```

- [ ] **Step 2: Update `ChannelRow` signature (compile-stub for the pin properties)**

Still in `ChannelListView.swift`, find `struct ChannelRow: View` (line 34) and update its property declarations (lines 36-40). Replace:

```swift
    let channel: Channel
    let isActive: Bool
    let isPlaying: Bool
    let isVisible: Bool
    let onSelect: () -> Void
```

with:

```swift
    let channel: Channel
    let isPinned: Bool
    let isActive: Bool
    let isPlaying: Bool
    let isVisible: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
```

The visual pin UI is added in Task 5; for now `isPinned` and `onTogglePin` are accepted but unused inside the row.

- [ ] **Step 3: Update the `#Preview` block**

At the bottom of `ChannelListView.swift`, replace the `#Preview` block (lines 216-224) with:

```swift
#Preview {
    ChannelListView(
        channels: SomaFMService.fallbackChannels,
        currentChannel: SomaFMService.fallbackChannels.first,
        isPlaying: true,
        isVisible: true,
        isPinned: { _ in false },
        isSearching: false,
        onSelect: { _ in },
        onTogglePin: { _ in }
    )
    .frame(width: 320, height: 400)
}
```

- [ ] **Step 4: Update the call site in `MenuBarView`**

In `playSom/Views/MenuBarView.swift`, locate the `ChannelListView(...)` call (lines 63-70). Replace it with:

```swift
ChannelListView(
    channels: viewModel.displayedChannels,
    currentChannel: viewModel.currentChannel,
    isPlaying: viewModel.isPlaying,
    isVisible: isVisible,
    isPinned: { viewModel.pinnedService.isPinned(id: $0.id) },
    isSearching: !viewModel.searchText.isEmpty,
    onSelect: { channel in
        Task { await viewModel.play(channel: channel) }
    },
    onTogglePin: { channel in
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            viewModel.pinnedService.togglePin(id: channel.id)
        }
    }
)
```

- [ ] **Step 5: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Manual smoke test**

Build & run. Open the popover. Verify:
- List looks identical to before (no pins → no section labels).
- Search still works.
- Channel selection still works.

To verify the section labels work, temporarily pin a channel via the debugger console (Xcode `lldb`):
```
expr -- viewModel.pinnedService.pin(id: "groovesalad")
```
Reopen the popover. You should see a "PINNED" label above Groove Salad and an "ALL CHANNELS" label below it. Then unpin to clean up:
```
expr -- viewModel.pinnedService.unpin(id: "groovesalad")
```

- [ ] **Step 7: Commit**

```bash
git add playSom/Views/ChannelListView.swift playSom/Views/MenuBarView.swift
git commit -m "Render channel list in Pinned / All channels sections"
```

---

## Task 5: Pin button in `ChannelRow`

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`

- [ ] **Step 1: Add the pin button view to `ChannelRow`**

In `playSom/Views/ChannelListView.swift`, inside `struct ChannelRow`, locate the `body` property's `HStack` (around lines 47-52). Replace that `HStack` content:

```swift
            HStack(spacing: 10) {
                channelArtwork
                channelInfo
                Spacer(minLength: 0)
                listenerCount
            }
```

with:

```swift
            HStack(spacing: 10) {
                channelArtwork
                channelInfo
                Spacer(minLength: 0)
                pinButton
                listenerCount
            }
```

Then, in the `// MARK: - Row Components` section (after the existing `listenerCount` computed view), add this new computed view:

```swift
    private var pinButton: some View {
        Button(action: onTogglePin) {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isPinned ? Color.somaAccent : Color.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isPinned || isHovered ? 1.0 : 0.0)
        .allowsHitTesting(isPinned || isHovered)
        .help(isPinned ? "Unpin" : "Pin to top")
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isPinned)
    }
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Manual smoke test**

Build & run. Open the popover. Verify:
- Default state: no pin icons visible on any row.
- Hover any row: an outlined pin icon fades in to the left of the listener count.
- Click the pin icon (not the rest of the row): the channel jumps to the top under a new "PINNED" section label. The pin becomes filled and tinted with the accent color. It stays visible even when not hovered.
- Click the pin again on the now-pinned row: channel returns to its listener-count position; pin goes back to hover-only.
- Click the body of a row (not the pin icon): plays the channel as before.
- Quit and relaunch the app: pinned channels stay pinned.

- [ ] **Step 4: Commit**

```bash
git add playSom/Views/ChannelListView.swift
git commit -m "Add pin button to channel rows with hover-only visibility"
```

---

## Task 6: Row hover tooltip and right-click context menu

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`

- [ ] **Step 1: Add tooltip text and context menu to `ChannelRow`**

In `playSom/Views/ChannelListView.swift`, inside `struct ChannelRow`'s `body`, locate the modifiers attached to the outer `Button(action: onSelect)`. After the existing `.onHover { hovering in isHovered = hovering }` line, add:

```swift
        .help(rowTooltip)
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin to top", action: onTogglePin)
        }
```

Then, anywhere inside `ChannelRow` (a good spot is right after the `body` property, before `// MARK: - Row Components`), add the computed string:

```swift
    private var rowTooltip: String {
        var lines = [channel.title, channel.description]
        if !channel.genre.isEmpty {
            lines.append("Genre: \(channel.genre)")
        }
        if !channel.dj.isEmpty {
            lines.append("DJ: \(channel.dj)")
        }
        return lines.joined(separator: "\n")
    }
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Manual smoke test**

Build & run. Open the popover. Verify:
- Hover any row for ~1 second: a system tooltip appears with the channel title, full description, `Genre:` line, and `DJ:` line.
- Right-click any unpinned row: a context menu appears with "Pin to top". Click it — the row moves to the pinned section.
- Right-click any pinned row: the context menu shows "Unpin". Click it — the row returns to the unpinned section.
- Hover specifically over the pin icon (when visible): the tooltip changes to "Pin to top" or "Unpin" (because `.help` on the pin button takes precedence inside its hit area).

- [ ] **Step 4: Commit**

```bash
git add playSom/Views/ChannelListView.swift
git commit -m "Add full-info hover tooltip and right-click pin menu to channel rows"
```

---

## Task 7: Dynamic popover height

**Files:**
- Modify: `playSom/Views/MenuBarView.swift`

- [ ] **Step 1: Add the computed height to `MenuBarView`**

In `playSom/Views/MenuBarView.swift`, inside `struct MenuBarView` near the top (after the `@State` properties around lines 11-13), add:

```swift
    /// Vertical footprint of a single channel row (artwork + padding + LazyVStack spacing).
    /// Derived from `ChannelRow` layout: 38pt artwork + 14pt vertical padding + 2pt VStack spacing.
    private static let rowHeight: CGFloat = 54

    /// Height of "Pinned" / "All channels" label rows when both sections are visible.
    private static let sectionLabelsHeight: CGFloat = 22

    /// Base popover height with 5 visible channel rows (today's appearance).
    private static let baseHeight: CGFloat = 520

    /// Computed popover height. Grows with pin count so all pinned channels
    /// (plus at least 2 unpinned) are reachable without scrolling, capped at 10 rows.
    private var popoverHeight: CGFloat {
        let pinned = viewModel.pinnedService.pinnedIds.count
        let visibleRows = max(5, min(10, pinned + 2))
        let rowDelta = CGFloat(visibleRows - 5) * Self.rowHeight
        let labelDelta = (pinned > 0 && pinned < viewModel.channels.count) ? Self.sectionLabelsHeight : 0
        return Self.baseHeight + rowDelta + labelDelta
    }
```

- [ ] **Step 2: Replace the hard-coded frame**

Still in `MenuBarView.swift`, locate `.frame(width: 320, height: 520)` (around line 78). Replace it with:

```swift
        .frame(width: 320, height: popoverHeight)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: popoverHeight)
```

- [ ] **Step 3: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Manual smoke test**

Build & run. Verify:
- With 0 pinned channels: popover height matches the original (5 rows visible).
- Pin one channel: popover height stays the same (max(5, 1+2) = 5). One pinned + 4 unpinned visible.
- Pin three channels: popover height stays the same (max(5, 3+2) = 5). Three pinned + 2 unpinned visible.
- Pin a fourth channel: popover grows by ~54pt (visibleRows = 6).
- Continue pinning until 8: popover grows incrementally to about 10 rows tall (capped).
- Pin a 9th channel: no further growth.
- Unpin channels: popover shrinks animatedly back toward the original height.
- The expansion/contraction animates smoothly with the row reorder (the same spring drives both because the pin toggle is wrapped in `withAnimation` from Task 4 Step 4).

- [ ] **Step 5: Commit**

```bash
git add playSom/Views/MenuBarView.swift
git commit -m "Animate popover height based on pinned channel count"
```

---

## Task 8: ICY metadata in `AudioPlayer`

**Files:**
- Modify: `playSom/Services/AudioPlayer.swift`

- [ ] **Step 1: Add `liveTrack` published property and the metadata observer storage**

In `playSom/Services/AudioPlayer.swift`, find the `// MARK: - Published State` section (lines 9-17) and add:

```swift
    @Published private(set) var liveTrack: String?
```

immediately after the `@Published private(set) var error: String?` line.

Then in `// MARK: - Private State` (lines 19-23), add:

```swift
    private var metadataObserver: AnyCancellable?
```

immediately after `private var statusObserver: AnyCancellable?`.

- [ ] **Step 2: Clear `liveTrack` in `stop()` and at the start of `play(channel:)`**

In `func stop()` (around lines 57-65), add to the body:

```swift
        liveTrack = nil
        metadataObserver = nil
```

The full updated `stop()` should look like:

```swift
    func stop() {
        player?.pause()
        player = nil
        playerItem = nil
        statusObserver = nil
        metadataObserver = nil
        liveTrack = nil
        isPlaying = false
        isLoading = false
        error = nil
    }
```

In `func play(channel:...)`, find the first line `stop()` (line 32) — `stop()` already runs first, which will clear `liveTrack`. No additional change needed in `play`.

- [ ] **Step 3: Observe `AVPlayerItem.timedMetadata` in `startPlayback`**

In `private func startPlayback(url:)` (lines 99-127), locate the existing `statusObserver = item.publisher(for: \.status)...` block (lines 107-123). Immediately after the closing `}` of that `.sink { ... }` chain (after line 123), add:

```swift
        metadataObserver = item.publisher(for: \.timedMetadata)
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] metadataItems in
                guard let self else { return }
                let title = metadataItems.lazy.compactMap { item -> String? in
                    if item.commonKey == .commonKeyTitle { return item.stringValue }
                    if item.identifier?.rawValue == "icy/StreamTitle" { return item.stringValue }
                    if let key = item.key as? String, key.lowercased().contains("title") { return item.stringValue }
                    return nil
                }.first { $0 != nil && !$0!.isEmpty } ?? nil
                if let title, !title.isEmpty {
                    self.liveTrack = title
                }
            }
```

- [ ] **Step 4: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Manual smoke test**

Build & run. Open the popover. Click any channel (e.g., Groove Salad) to start playing. Then in the Xcode `lldb` console:

```
expr -- print(viewModel.audioPlayer.liveTrack ?? "<nil>")
```

Expected: within 3-10 seconds of starting playback, `liveTrack` contains a string like `"Artist - Track Name"`. Run the same `expr` command after a minute or two — the value should have changed as songs change.

Stop playback. Then:
```
expr -- print(viewModel.audioPlayer.liveTrack ?? "<nil>")
```
Expected: `<nil>`.

- [ ] **Step 6: Commit**

```bash
git add playSom/Services/AudioPlayer.swift
git commit -m "Observe ICY in-band metadata from AVPlayer for live track titles"
```

---

## Task 9: Merge live ICY track into `currentChannel`

**Approach:** Rather than threading a new `track` parameter through `NowPlayingView` (which would force re-deriving `artist`, `trackName`, and `bandcampSearchURL` from a separate string), substitute the live ICY title into a copy of `currentChannel`'s `lastPlaying` field. Every downstream consumer — `NowPlayingView`, `TrackParseable`-derived properties, `toggleCurrentTrackFavorite`, the menubar tooltip fallback — automatically reflects the live track with zero view changes.

**Files:**
- Modify: `playSom/Models/Channel.swift`
- Modify: `playSom/ViewModels/RadioViewModel.swift`

- [ ] **Step 1: Add a `with(lastPlaying:)` helper to `Channel`**

In `playSom/Models/Channel.swift`, immediately before the closing `}` of the `struct Channel` declaration (after `var rawTrackString: String { lastPlaying }` at line 53), add:

```swift

    /// Returns a copy of this channel with `lastPlaying` replaced.
    /// Used to merge live ICY metadata into the channel value object so downstream
    /// derived properties (artist, trackName, bandcampSearchURL) reflect the live track.
    func with(lastPlaying newLastPlaying: String) -> Channel {
        Channel(
            id: id,
            title: title,
            description: description,
            dj: dj,
            genre: genre,
            image: image,
            largeimage: largeimage,
            xlimage: xlimage,
            listeners: listeners,
            lastPlaying: newLastPlaying,
            playlists: playlists
        )
    }
```

- [ ] **Step 2: Sink `audioPlayer.$liveTrack` to update `currentChannel`**

In `playSom/ViewModels/RadioViewModel.swift`, find `setupBindings()` (around line 160). At the end of the function body, add:

```swift
        audioPlayer.$liveTrack
            .receive(on: DispatchQueue.main)
            .sink { [weak self] live in
                guard let self, let live, !live.isEmpty, let channel = self.currentChannel else { return }
                if channel.lastPlaying != live {
                    self.currentChannel = channel.with(lastPlaying: live)
                }
            }
            .store(in: &cancellables)
```

- [ ] **Step 3: Preserve `liveTrack` across periodic refreshes**

In `RadioViewModel.refreshChannels()` (around lines 92-107), the existing code overwrites `currentChannel` with the freshly-fetched value, which would clobber any live ICY title. Locate this block:

```swift
        if let current = currentChannel,
           let updated = sorted.first(where: { $0.id == current.id }) {
            currentChannel = updated
            if isPlaying {
                nowPlayingService.update(channel: updated)
            }
        }
```

Replace it with:

```swift
        if let current = currentChannel,
           let updated = sorted.first(where: { $0.id == current.id }) {
            // Preserve the live ICY track if one has been received; otherwise
            // use whatever was just polled from channels.json.
            let merged: Channel
            if let live = audioPlayer.liveTrack, !live.isEmpty {
                merged = updated.with(lastPlaying: live)
            } else {
                merged = updated
            }
            currentChannel = merged
            if isPlaying {
                nowPlayingService.update(channel: merged)
            }
        }
```

- [ ] **Step 4: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Manual smoke test**

Build & run. Play any channel (e.g., Groove Salad). Verify:
- Within ~10 seconds of starting playback, the now-playing card in the popover shows the actual current track title (from ICY), not the polled value.
- Wait for a song change. The card text updates within ~3 seconds of the actual song change. Cross-check at https://somafm.com/groovesalad/ if helpful.
- Click the star to favorite the current track. Open the Favorites view. The captured title matches the live track that was displayed.
- Click the Bandcamp cart icon (if visible). The browser opens a Bandcamp search for the live artist + track, not a stale value.
- Wait at least 60 seconds (the polling interval) and confirm the displayed track does **not** get reverted to a polled value — the live track stays.

- [ ] **Step 6: Commit**

```bash
git add playSom/Models/Channel.swift playSom/ViewModels/RadioViewModel.swift
git commit -m "Merge live ICY track into currentChannel for real-time UI updates"
```

---

## Task 10: Push live track to macOS Now-Playing center

**Files:**
- Modify: `playSom/Services/NowPlayingService.swift`
- Modify: `playSom/ViewModels/RadioViewModel.swift`

The Task 9 merge updates `currentChannel.lastPlaying` in the popover UI, but the macOS Now-Playing widget (Control Center) only gets refreshed by the 60-second `refreshChannels` call, not on ICY-driven changes. Fix that.

- [ ] **Step 1: Add `updateTrackTitle` to `NowPlayingService`**

Open `playSom/Services/NowPlayingService.swift`. Add a new public method that updates only the title field in the existing Now Playing info dictionary (no full rebuild):

```swift
    /// Updates only the song-title field in the Now Playing info dictionary.
    /// Call this when ICY metadata reports a new track and the channel hasn't changed.
    func updateTrackTitle(_ title: String) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = title
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
```

Place this method near the existing `update(channel:)` method. Match the access level and style of the surrounding code.

- [ ] **Step 2: Call `updateTrackTitle` from the existing `liveTrack` sink**

In `playSom/ViewModels/RadioViewModel.swift`, find the `audioPlayer.$liveTrack` sink added in Task 9 Step 2. Modify it to also push the title to `NowPlayingService` when the channel value changes:

```swift
        audioPlayer.$liveTrack
            .receive(on: DispatchQueue.main)
            .sink { [weak self] live in
                guard let self, let live, !live.isEmpty, let channel = self.currentChannel else { return }
                if channel.lastPlaying != live {
                    self.currentChannel = channel.with(lastPlaying: live)
                    self.nowPlayingService.updateTrackTitle(live)
                }
            }
            .store(in: &cancellables)
```

- [ ] **Step 3: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Manual smoke test**

Build & run. Start playing a channel. Open the macOS Now-Playing widget (Control Center → Now Playing). Verify:
- The track title shown there matches the live ICY title in the popover.
- When the song changes, both update within ~3 seconds (not 60).

- [ ] **Step 5: Commit**

```bash
git add playSom/Services/NowPlayingService.swift playSom/ViewModels/RadioViewModel.swift
git commit -m "Push live ICY track to macOS Now Playing info center"
```

---

## Task 11: `MenuBarTooltipUpdater`

**Files:**
- Create: `playSom/Services/MenuBarTooltipUpdater.swift`

- [ ] **Step 1: Create the file**

Write `playSom/Services/MenuBarTooltipUpdater.swift`:

```swift
import AppKit
import Combine
import Foundation

/// Locates the SwiftUI `MenuBarExtra`'s status-bar button and keeps its
/// `toolTip` in sync with current playback state.
///
/// `MenuBarExtra` doesn't expose its underlying `NSStatusItem`, so we discover
/// the button by walking `NSApp.windows` for a `NSStatusBarWindow` instance and
/// descending its view tree. The reference is cached for the app's lifetime.
@MainActor
final class MenuBarTooltipUpdater: NSObject {

    private weak var statusButton: NSStatusBarButton?
    private var cancellables = Set<AnyCancellable>()
    private var lookupAttempts = 0

    /// Begin updating the menu bar tooltip from the given view model.
    func start(viewModel: RadioViewModel) {
        attemptLookupAndSubscribe(viewModel: viewModel)
    }

    private func attemptLookupAndSubscribe(viewModel: RadioViewModel) {
        locateStatusButton()
        if statusButton == nil && lookupAttempts < 2 {
            lookupAttempts += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak viewModel] in
                guard let self, let viewModel else { return }
                self.attemptLookupAndSubscribe(viewModel: viewModel)
            }
            return
        }
        guard statusButton != nil else {
            print("[MenuBarTooltipUpdater] could not locate NSStatusBarButton; tooltip disabled")
            return
        }
        subscribe(to: viewModel)
    }

    private func locateStatusButton() {
        for window in NSApp.windows {
            let className = String(describing: type(of: window))
            guard className == "NSStatusBarWindow" else { continue }
            if let button = window.contentView?.firstSubview(ofType: NSStatusBarButton.self) {
                statusButton = button
                return
            }
        }
    }

    private func subscribe(to viewModel: RadioViewModel) {
        // `currentChannel.lastPlaying` already carries the live ICY track once it
        // arrives (see RadioViewModel's liveTrack sink), so we only need to watch
        // `currentChannel` and `isPlaying` here.
        Publishers.CombineLatest(
            viewModel.$currentChannel,
            viewModel.$isPlaying
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] channel, isPlaying in
            self?.updateTooltip(channel: channel, isPlaying: isPlaying)
        }
        .store(in: &cancellables)
    }

    private func updateTooltip(channel: Channel?, isPlaying: Bool) {
        guard let button = statusButton else { return }
        let lines: [String]
        if let channel, isPlaying {
            let track = channel.lastPlaying.isEmpty ? "—" : channel.lastPlaying
            lines = [channel.title, track]
        } else {
            lines = ["playSom", "not playing"]
        }
        button.toolTip = lines.joined(separator: "\n")
    }
}

// MARK: - NSView helper

private extension NSView {
    /// Recursive depth-first search for the first subview of the given type.
    func firstSubview<T: NSView>(ofType type: T.Type) -> T? {
        for subview in subviews {
            if let match = subview as? T { return match }
            if let nested = subview.firstSubview(ofType: type) { return nested }
        }
        return nil
    }
}
```

- [ ] **Step 2: Add to Xcode project**

In Xcode Project Navigator, right-click the `Services` group, **Add Files to "playSom"…**, select `MenuBarTooltipUpdater.swift`, ensure `playSom` target is checked, **Add**.

- [ ] **Step 3: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add playSom/Services/MenuBarTooltipUpdater.swift playSom.xcodeproj
git commit -m "Add MenuBarTooltipUpdater to drive the menubar icon tooltip"
```

---

## Task 12: Wire `MenuBarTooltipUpdater` into the app

**Files:**
- Modify: `playSom/playSomApp.swift`

- [ ] **Step 1: Instantiate and start the updater**

In `playSom/playSomApp.swift`, modify the `playSomApp` struct. After `@StateObject private var viewModel = RadioViewModel()` (line 8), add:

```swift
    @State private var tooltipUpdater = MenuBarTooltipUpdater()
```

Then, on the `MenuBarExtra { ... } label: { ... }` block, replace:

```swift
        MenuBarExtra {
            MenuBarView(viewModel: viewModel)
        } label: {
```

with:

```swift
        MenuBarExtra {
            MenuBarView(viewModel: viewModel)
                .task {
                    await Task.yield()
                    tooltipUpdater.start(viewModel: viewModel)
                }
        } label: {
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Manual smoke test**

Build & run. Without opening the popover, hover the radio icon in the menubar for ~1 second. Verify:
- Before playing anything: tooltip shows two lines: `playSom` / `not playing`.
- Click the menubar icon, start playing a channel, close the popover (click elsewhere).
- Hover the menubar icon again: tooltip now shows the channel title on line 1 and the current track on line 2.
- Wait for a song change (cross-check with somafm.com if needed). Hover again — track updates within seconds of the actual change.
- Pause playback (click pause in the popover). Hover icon: tooltip still shows the last-known track (paused, not stopped).
- Stop playback completely. Hover: tooltip reverts to `playSom` / `not playing`.

- [ ] **Step 4: Commit**

```bash
git add playSom/playSomApp.swift
git commit -m "Start menubar tooltip updater on MenuBarExtra appear"
```

---

## Task 13: Final regression check

**Files:** None — verification only.

- [ ] **Step 1: Full manual checklist against the spec acceptance criteria**

Build & run a fresh debug build. Walk through all 11 acceptance criteria from spec §10:

1. Pin a channel → it moves to the top of the list. Unpin → returns to its listener-count position.
2. Pin several channels, quit the app, relaunch — pin state restored.
3. Hover the pin icon shows "Pin to top" or "Unpin"; click toggles.
4. Right-click a row shows context menu with the correct toggle wording.
5. Hover a row (off the pin icon) for ~1 sec shows a multi-line tooltip with title, description, genre, DJ (DJ line omitted if empty — check at least one channel without a DJ if you can find one).
6. Hover the menubar icon: two-line tooltip with channel name and current track. When stopped: `playSom` / `not playing`.
7. Track shown in the popover's Now Playing card updates within ~3 seconds of a song change (not on the 60s timer).
8. Favoriting (star) a song captures the live ICY title — check by playing for a minute, favoriting, then inspecting the Favorites view.
9. The song-favorites UI is unchanged. Star icon, Favorites button in header, FavoritesView all behave identically to before this PR.
10. ICY metadata works across formats — if `SettingsView` exposes a format/quality picker, switch to a different format, click a channel, and confirm the now-playing card track text updates within ~10 seconds (proving ICY arrived for that variant). If no picker is exposed, this criterion is covered by Task 8's smoke test on the default format.
11. Popover height: 0 pins → original height. Pin enough to exceed 3 → popover grows. Verify cap at 10 visible rows by pinning 11+ channels.

- [ ] **Step 2: No commit needed; if everything passes, the feature is done.**

If a check fails, fix the issue inline, commit with a brief message, and re-run the checklist.

---

## Done

When all 13 tasks complete and the regression check passes, the branch is ready for PR. The PR description should reference the spec at `docs/superpowers/specs/2026-06-07-channel-pinning-and-now-playing-design.md` and summarize the four user-facing features:

1. Pin channels to top, with hover icon and right-click toggle.
2. Hover any channel row to see full description, genre, DJ.
3. Hover the menubar icon to see what's playing without opening the popover.
4. Track info updates in real time (within seconds) using ICY in-band metadata.
