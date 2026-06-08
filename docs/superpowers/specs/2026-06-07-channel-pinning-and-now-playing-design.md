# Channel Pinning, Hover Tooltips, Live Now-Playing — Design

**Date:** 2026-06-07
**Status:** Draft
**Target:** Pull request to upstream `FlintBeastwood/playSom`

---

## 1. Summary

Add four user-facing improvements that turn playSom into a more glanceable, faster-to-use menubar radio app:

1. **Pin favorite channels to the top of the channel list.** Pinned channels render first, sorted by listener count (same rule as the rest of the list). The existing song-favorites system is untouched.
2. **Hover tooltip on each channel row** showing the full description, genre, and DJ.
3. **Now-playing tooltip on the menubar icon** showing the current channel and track (multi-line).
4. **Real-time track updates** sourced from the audio stream's in-band ICY metadata, replacing the 60-second poll as the source of truth for the current track.

These map to features requested in the user's Reddit comment to the project author, scoped down to the variants chosen during brainstorming.

---

## 2. Goals and Non-Goals

### Goals
- Faster channel switching for users with a small set of regulars.
- Glanceable now-playing without opening the popover.
- More accurate "currently playing" data everywhere it appears (popover, menubar tooltip, favorites capture, macOS Now Playing center).
- Small, focused PR. No renames, no rewrites of existing features.

### Non-Goals
- Renaming the existing song-Favorites feature or its storage.
- Manual drag-to-reorder of pinned channels.
- Separate "All" vs "Favorites" tabs (Option 1 from the Reddit comment — rejected in favor of the single-list approach).
- Most-recently-listened-to sort within the pinned section (simplified during brainstorming — pinned channels sort by listener count, same as unpinned).
- Splitting the ICY `StreamTitle` into separate artist/title fields.

---

## 3. Naming and Disambiguation

**Critical constraint:** the existing `FavoritesService` / `FavoriteSong` / `FavoritesView` system stores favorite *songs*. The new feature stores favorite *channels*.

To avoid user-facing collision and to keep the existing code untouched, the new feature uses the verb **"pin"** and the **pin icon** (`pin` / `pin.fill`). User-facing strings:

- "Pin to top" / "Unpin"
- "Pinned" (section label)

The existing "Favorites" label, star icon, and `FavoritesService` API remain unchanged.

---

## 4. Module Structure

### 4.1 New files

| File | Purpose |
|---|---|
| `playSom/Models/PinnedChannel.swift` | `Codable` value with `id: String`, `pinnedAt: Date`. Date is recorded for possible future use; not consulted by current sort logic. |
| `playSom/Services/PinnedChannelsService.swift` | Manages pin state. Parallels `FavoritesService` in shape. |
| `playSom/Services/MenuBarTooltipUpdater.swift` | AppKit bridge that locates the `NSStatusBarButton` of the `MenuBarExtra` and keeps its `toolTip` in sync with playback state. |

### 4.2 `PinnedChannelsService`

```swift
@MainActor
final class PinnedChannelsService: ObservableObject {
    @Published private(set) var pinnedIds: Set<String> = []

    func isPinned(id: String) -> Bool
    func togglePin(id: String)
    func pin(id: String)
    func unpin(id: String)
    func clearAll()
}
```

- Storage key: `"com.playSom.pinnedChannels"` in `UserDefaults`.
- Persisted shape: `[PinnedChannel]` JSON-encoded. `pinnedIds` is the in-memory `Set` projection for O(1) lookups during sort/render.
- Mutations save synchronously after updating `pinnedIds` (same pattern as `FavoritesService`).
- No `objectWillChange.send()` overrides — the `@Published` `pinnedIds` drives republish.

### 4.3 `MenuBarTooltipUpdater`

`@MainActor` `NSObject`. Single public method:

```swift
func start(viewModel: RadioViewModel)
```

Behavior:
1. Locate the status bar button once. Iterate `NSApp.windows`, find the window whose class name string equals `"NSStatusBarWindow"`, descend its `contentView` subtree to find the first `NSStatusBarButton`. Cache as `weak var statusButton`.
2. Subscribe to a `Publishers.CombineLatest3` of `viewModel.$currentChannel`, `viewModel.$isPlaying`, and `audioPlayer.$liveTrack` (the new ICY-sourced `@Published` on `AudioPlayer`).
3. On every emission, build the tooltip string and assign to `statusButton?.toolTip`.

Tooltip format (multi-line, `\n` joined):

```
{channel.title}
{liveTrack ?? channel.lastPlaying ?? "—"}
```

When `currentChannel` is nil OR `isPlaying` is false:
```
playSom
not playing
```

**Graceful failure:** if `locateStatusButton()` returns nil (future macOS rename of `NSStatusBarWindow`), `statusButton` stays nil and `updateTooltip` early-returns. The popover UI is unaffected.

**Startup race:** SwiftUI may not have inserted the `NSStatusBarWindow` into `NSApp.windows` at the moment `MenuBarExtra` first appears. The implementation does one `Task.yield()` before lookup; if that still fails, retries once after a 200ms delay. After two failures it gives up silently.

### 4.4 Wiring in existing files

| File | Change |
|---|---|
| `playSom/playSomApp.swift` | Add a `@State` `MenuBarTooltipUpdater`. Inside `MenuBarView`'s parent or via a `.task { }` on the `MenuBarExtra` content, call `tooltipUpdater.start(viewModel:)` once. |
| `playSom/ViewModels/RadioViewModel.swift` | Add `let pinnedService = PinnedChannelsService()`. Sink its `objectWillChange` into the existing `cancellables` (same pattern as `favoritesService`). Replace `filteredChannels` with `displayedChannels` (see §5). Add `currentTrackDisplay` computed (see §7). |
| `playSom/Services/AudioPlayer.swift` | Add `@Published private(set) var liveTrack: String?`. Add KVO observer on `AVPlayerItem.timedMetadata`. Clear `liveTrack` in `stop()` and at the start of every new `play(channel:)`. |
| `playSom/Services/NowPlayingService.swift` | Add a method to update only the song title (separate from the channel update), called when `liveTrack` changes. |
| `playSom/Views/MenuBarView.swift` | Change `ChannelListView(channels: viewModel.filteredChannels, ...)` to `viewModel.displayedChannels`. |
| `playSom/Views/ChannelListView.swift` | Refactor to render two sections (`Pinned`, `All channels`) with a labeled divider when both are non-empty and no search is active. Add hover-revealed pin icon, always-visible filled-pin indicator on pinned rows, `.help()` tooltip, and `.contextMenu`. |
| `playSom/Views/NowPlayingView.swift` | Read `viewModel.currentTrackDisplay` instead of `channel.lastPlaying`. |

---

## 5. Sort Logic

`RadioViewModel` replaces `filteredChannels` with:

```swift
var displayedChannels: [Channel] {
    let base = searchText.isEmpty
        ? channels
        : channels.filter { /* existing search predicate */ }

    let pinned   = base.filter {  pinnedService.isPinned(id: $0.id) }
    let unpinned = base.filter { !pinnedService.isPinned(id: $0.id) }
    return pinned + unpinned
}
```

`channels` is already sorted by listener count in `loadChannels` and `refreshChannels`. Partitioning by predicate preserves order, so both halves come out listener-count-descending without further sorting.

**Search interaction:** search filters across both groups. A pinned channel matching the query still shows in the pinned half at the top of the result list.

**Orphan handling:** a `pinnedIds` entry that doesn't match any current `channel.id` (e.g., a seasonal channel no longer in `channels.json`) produces nothing in the rendered list. We do **not** prune `pinnedIds` — if the channel returns to the feed later, it pops back to the pinned section automatically.

---

## 6. Channel Row UI

`ChannelListView.ChannelRow` changes (no height change to existing rows):

### 6.1 Pin indicator and toggle

Between the channel-info VStack and the listener-count VStack, add a small pin control:

- **Pinned row:** `pin.fill` icon, 11pt, tinted `Color.somaAccent`, **always visible**. Hover reveals a subtle background highlight and the cursor becomes a pointing hand. Clicking unpins.
- **Unpinned row:** `pin` outline icon, 11pt, tinted `.secondary`. **Visible only on hover** (tied to existing `isHovered` state). Clicking pins.

Hit-area ~20×20pt. The pin control is a separate `Button` with `.buttonStyle(.plain)`, nested inside the row body via a `ZStack` so its tap doesn't propagate to the outer row-tap (which plays the channel).

`.help("Pin to top")` / `.help("Unpin")` on the pin button itself for native tooltip on the control.

### 6.2 Row hover tooltip (full description)

`.help(rowTooltipText)` on the row body. Multi-line content:

```
{title}
{description}
Genre: {genre}
DJ: {dj}
```

If `dj` is empty, omit the `DJ:` line. macOS native tooltip, ~1 second system delay, no custom code.

### 6.3 Right-click context menu

`.contextMenu` on the row with one item: "Pin to top" / "Unpin" toggling on current pin state. Calls the same `pinnedService.togglePin(id:)`.

### 6.4 Section dividers

In `ChannelListView` body, when `pinned.isNotEmpty && unpinned.isNotEmpty && searchText.isEmpty`:

- Above the pinned group: small `"Pinned"` label (caption2, secondary, leading inset).
- Above the unpinned group: small `"All channels"` label (same style) with a thin divider line above it.

When searching, no labels and no divider — the result list reads as a flat hit list.

When there are no pinned channels yet, the list renders exactly as today.

### 6.5 Animation

Wrap pin-toggle calls in `withAnimation(.spring(response: 0.35, dampingFraction: 0.8))` so rows visually slide between sections when pinned/unpinned.

---

## 7. ICY Metadata Integration

### 7.1 Verification

Spike performed on 2026-06-07. All four SomaFM stream variants for Groove Salad return `icy-metaint: 45000` when requested with `Icy-MetaData: 1`:

| Variant | Bitrate | Format |
|---|---|---|
| mp3 highest | 256 kbps | audio/mpeg |
| aac highest | 128 kbps | audio/aac |
| aacp high | 64 kbps | audio/aacp |
| aacp low | 32 kbps | audio/aac |

Same Icecast/SHOUTcast configuration across the catalog (verified against Covers as a secondary channel). At 128 kbps, a metadata block arrives roughly every 2.8 seconds.

### 7.2 AVPlayer wiring

`AVPlayer` includes the `Icy-MetaData: 1` request header automatically and parses inline metadata, surfacing it via `AVPlayerItem.timedMetadata` (KVO) and `AVPlayerItemMetadataOutput` (delegate). We use the simpler `timedMetadata` KVO path.

In `AudioPlayer.startPlayback(url:)`:

```swift
itemMetadataObserver = item.publisher(for: \.timedMetadata)
    .compactMap { $0 }
    .receive(on: DispatchQueue.main)
    .sink { [weak self] metadataItems in
        guard let title = metadataItems.first(where: {
            $0.commonKey == .commonKeyTitle ||
            $0.keySpace == .icy ||
            $0.identifier == .icyMetadataStreamTitle
        })?.stringValue, !title.isEmpty else { return }
        self?.liveTrack = title
    }
```

`liveTrack` is reset to `nil` in `stop()` and at the top of `play(channel:)`. Not cleared on pause — paused playback keeps the last-known title visible.

### 7.3 ViewModel integration

`Channel` gains a small helper:

```swift
extension Channel {
    func with(lastPlaying: String) -> Channel { /* member-wise copy */ }
}
```

`RadioViewModel` subscribes to `audioPlayer.$liveTrack` and, when a new live title arrives, replaces `currentChannel` with a copy whose `lastPlaying` is the live string. This single update propagates everywhere automatically:

- `NowPlayingView` reads `channel.lastPlaying` — already the live value.
- `TrackParseable`-derived properties (`channel.artist`, `channel.trackName`, `channel.bandcampSearchURL`) — already derive from the live string.
- `toggleCurrentTrackFavorite` reads `channel.lastPlaying` — already captures the live string.
- `MenuBarTooltipUpdater` subscribes to `$currentChannel` — sees the live string.

`RadioViewModel.refreshChannels()` is adjusted to preserve the live track when reconciling with the 60-second poll: if `audioPlayer.liveTrack` is non-nil, the merged `Channel` uses the live string rather than the polled `lastPlaying`.

This avoids threading a separate `track` parameter through `NowPlayingView` and re-deriving artist/track/bandcamp from it.

### 7.4 macOS Now-Playing center

When `liveTrack` changes, `RadioViewModel` calls a new method on `NowPlayingService` (e.g., `updateTrackTitle(_:)`) that updates the `MPNowPlayingInfoCenter` title without rebuilding the full info dictionary. This is wired via a Combine sink in `RadioViewModel.setupBindings`.

### 7.5 Polling interaction

`startPeriodicRefresh` (60s) stays. It continues to update listener counts and the channel list as before. ICY simply overrides the now-playing-track responsibility while playback is active. When playback is stopped, `liveTrack` is nil and the UI falls back to polled `lastPlaying` — same behavior as today.

---

## 8. Popover Sizing

The popover is currently fixed at `width: 320, height: 520` in `MenuBarView.swift`, which renders about 5 channel rows visible in the scroll area. To make pinned channels glanceable without scrolling, the popover height becomes a function of pin count.

### 8.1 Formula

```swift
let visibleRows = max(5, min(10, pinnedService.pinnedIds.count + 2))
```

| Pinned count | Visible rows | Notes |
|---|---|---|
| 0 | 5 | Today's appearance, no behavior change. |
| 1 | 5 | 1 pinned + 4 unpinned visible. |
| 3 | 5 | 3 pinned + 2 unpinned visible. |
| 5 | 7 | 5 pinned + 2 unpinned visible. |
| 7 | 9 | 7 pinned + 2 unpinned visible. |
| 8+ | 10 | Capped. Excess pinned channels require scrolling. |

The `+2` keeps at least two unpinned rows reachable without scrolling, so users can still see and click non-pinned channels at a glance.

### 8.2 Height computation

Per-row footprint ≈ 54 pt (38 pt artwork + 14 pt vertical padding + 2 pt `LazyVStack` spacing). Base popover height with 5 visible rows = 520 pt. Each additional visible row adds ≈ 54 pt:

| Visible rows | Frame height |
|---|---|
| 5 | 520 |
| 6 | 574 |
| 7 | 628 |
| 8 | 682 |
| 9 | 736 |
| 10 | 790 |

These are approximate. Implementation should derive the per-row footprint from the actual layout (artwork size + padding + spacing constants used in `ChannelRow`) rather than hard-coding 54. The section-divider labels ("Pinned" / "All channels", caption2) add ~22 pt total when both groups are visible; account for this in the final frame height when both sections render.

### 8.3 Reactive frame and animation

`MenuBarView`'s `.frame(width: 320, height: 520)` becomes:

```swift
.frame(width: 320, height: computedHeight)
.animation(.spring(response: 0.35, dampingFraction: 0.85), value: computedHeight)
```

`computedHeight` is a computed property on `MenuBarView` (or on `RadioViewModel`) using the formula above. The same `withAnimation` block that animates the row reordering on pin/unpin (see §6.5) drives the height change in lockstep.

### 8.4 Edge cases

- Search active: visible-row count formula still applies (the popover doesn't shrink while typing a search query). Avoids jarring resizes mid-typing.
- All other popover surfaces (header, now-playing card, search bar, bottom controls) keep their current heights; only the scroll area grows.

---

## 9. Edge Cases

| Case | Behavior |
|---|---|
| User pins, quits, relaunches | Pin state restored from UserDefaults. |
| Seasonal channel pinned, then disappears from `channels.json` | Row does not render. ID remains in `pinnedIds`. When the channel returns, it re-appears in the pinned section. |
| All channels pinned | Pinned section renders all rows; unpinned section empty; no divider. |
| No channels pinned | List looks identical to today. No "Pinned" / "All channels" labels. |
| User searches with a pinned channel matching | Pinned channel shows in pinned half; no section labels during search. |
| ICY metadata never arrives (defensive) | `currentTrackDisplay` falls back to `channel.lastPlaying`. UI degrades to current behavior. |
| User pauses playback | `liveTrack` retains last value. Tooltip shows last-known. |
| User stops playback | `liveTrack` cleared. Tooltip shows `"playSom\nnot playing"`. |
| `NSStatusBarWindow` lookup fails | `statusButton` stays nil. Tooltip never appears. No crash. Rest of app unaffected. |
| Pin toggle on a row mid-search | Row stays where search-result order places it. After search clears, it appears in its new (pinned) section. |

---

## 10. Acceptance Criteria

1. Pinning a channel moves it to the top of the list; unpinning returns it to listener-count position.
2. Pin state persists across app restarts.
3. Hover over the pin button shows "Pin to top" or "Unpin"; click toggles state.
4. Right-click on a row shows a context menu with the same toggle.
5. Hover over a channel row (anywhere except the pin button) shows a multi-line tooltip with title, description, genre, and DJ (DJ line omitted if empty).
6. Hovering the menubar icon shows a two-line tooltip with channel name and current track. When stopped, shows "playSom / not playing".
7. The track shown in the popover's Now Playing card updates within ~3 seconds of a song change (ICY-driven), not on the 60-second poll.
8. Favoriting (star) a song captures the live ICY title, not the stale polled value.
9. Existing song-Favorites feature is unchanged: same star icon, same `FavoritesService`, same `com.playSom.favoriteSongs` storage key.
10. Spike-verified: all four SomaFM stream formats deliver ICY metadata.
11. Popover height grows with pin count per the §8.1 formula, animated, capped at 10 visible rows. Default appearance (no pins) is byte-for-byte identical to today's layout.

---

## 11. Out of Scope

- ICY `StreamTitle` parsing into separate artist/title fields.
- Drag-to-reorder of pinned channels.
- Tabbed Favorites view (Channels vs Tracks).
- Customizable tooltip delay.
- Pruning orphan `pinnedIds` for channels removed from the feed.
- Slowing the 60s polling timer.
- A Settings UI for managing pinned channels (the row interactions are the entire management surface).
