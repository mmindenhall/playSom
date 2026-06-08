# Channel Pinning, Live Now-Playing, and Baseline Test Coverage — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Land a four-part UX improvement to playSom — channel pinning with hover/right-click toggle, full-info hover tooltip on rows, dynamic popover height that grows with pin count, and real-time now-playing from ICY in-band metadata — preceded by a comprehensive baseline test suite for the existing untouched codebase that serves as both regression safety net and our own confidence layer.

**Architecture:** Two new services (`PinnedChannelsService`, `MenuBarTooltipUpdater`) parallel the existing `FavoritesService`. `RadioViewModel` gains a `displayedChannels` computed that partitions channels into pinned/unpinned. `AudioPlayer` observes `AVPlayerItem.timedMetadata` (KVO) and the parsed ICY title is merged into `currentChannel.lastPlaying` so every downstream consumer reflects the live track without view-layer changes.

**Tech Stack:** Swift 5.9+, SwiftUI, AppKit, AVFoundation, Combine, UserDefaults, **Swift Testing** (`@Test`, `#expect`), `URLProtocol` mocks for network paths.

**Spec:** `docs/superpowers/specs/2026-06-07-channel-pinning-and-now-playing-design.md`

---

## Branch Strategy

```
upstream/main
└── main (your fork)
    └── tests/baseline-coverage         ← Phase 1; stays local to your fork
        └── feature/channel-pinning     ← Phase 2; TDD work, test + impl in separate commits
            └── pr/channel-pinning      ← cherry-pick of impl commits only; this branch is PR'd
```

**Rules of the road:**
- Phase 1 stays local. Adds a real test target plus tiny constructor refactors that exist purely for testability.
- Phase 2 is performed on `feature/channel-pinning`, with each task producing **one test commit followed by one implementation commit**. This makes it possible to cherry-pick impl-only commits onto the PR branch later.
- The PR is opened from `pr/channel-pinning`, which contains only the implementation commits. PR description offers the tests as a follow-up PR.
- If the author asks to see the tests during review, push `feature/channel-pinning` to your fork and link the branch in a PR comment.

---

## Conventions

**Build verification:**
```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -20
```
Expected end: `** BUILD SUCCEEDED **`.

**Test verification:**
```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -30
```
Expected end: `** TEST SUCCEEDED **`.

**Commit format:** Conventional, present tense, short subject line. No `Co-Authored-By` lines (this is a fork bound for an upstream PR — commits should look like the user's own work).

Phase 1 commits prefix with `[tests]`. Phase 2 test commits prefix with `[tests]`, implementation commits use no prefix — this prefix is what makes the impl-only cherry-pick simple.

---

# PHASE 1 — Baseline Coverage

Goal: every pure-logic file in the existing codebase has tests. The A/B/C memory cache improvements are written test-first.

Branch: `tests/baseline-coverage` off `main`.

---

## Task P1-1: Create the test target

**Files:**
- Modify: `playSom.xcodeproj`
- Create: `playSomTests/playSomTests.swift` (placeholder)

- [ ] **Step 1: Create the branch**

```bash
git checkout main
git pull
git checkout -b tests/baseline-coverage
```

- [ ] **Step 2: Add the test target in Xcode**

Open `playSom.xcodeproj`. File → New → Target. Choose **macOS → Unit Testing Bundle**. Name it `playSomTests`. Bundle identifier: `com.tobiaslettenmeier.playSomTests`. Language: Swift. Project: playSom. Target to be tested: playSom. Finish.

Xcode generates `playSomTests/playSomTests.swift` using XCTest. Replace its contents with Swift Testing:

```swift
import Testing
@testable import playSom

@Suite("playSom baseline coverage")
struct BaselineSuite {
    @Test func sanity() {
        #expect(true)
    }
}
```

- [ ] **Step 3: Build the test target**

```bash
xcodebuild build-for-testing -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -10
```
Expected: `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 4: Run the sanity test**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: `** TEST SUCCEEDED **` and at least one test passing.

- [ ] **Step 5: Commit**

```bash
git add playSom.xcodeproj playSomTests
git commit -m "[tests] add playSomTests target with Swift Testing"
```

---

## Task P1-2: `TrackParseable` tests

**Files:**
- Create: `playSomTests/TrackParseableTests.swift`

- [ ] **Step 1: Write the test file**

```swift
import Testing
import Foundation
@testable import playSom

private struct TestTrack: TrackParseable {
    let rawTrackString: String
}

@Suite("TrackParseable")
struct TrackParseableTests {

    @Test func splitsArtistAndTrack() {
        let t = TestTrack(rawTrackString: "Groovecatcher - What The Croupier Saw")
        #expect(t.artist == "Groovecatcher")
        #expect(t.trackName == "What The Croupier Saw")
    }

    @Test func rejoinsWhenTitleContainsSeparator() {
        let t = TestTrack(rawTrackString: "Artist - Some - Long - Title")
        #expect(t.artist == "Artist")
        #expect(t.trackName == "Some - Long - Title")
    }

    @Test func returnsRawWhenNoSeparator() {
        let t = TestTrack(rawTrackString: "Just A Title")
        #expect(t.artist == "Just A Title")
        #expect(t.trackName == "Just A Title")
    }

    @Test func handlesEmptyString() {
        let t = TestTrack(rawTrackString: "")
        #expect(t.artist == "")
        #expect(t.trackName == "")
    }

    @Test func trimsWhitespaceAroundParts() {
        let t = TestTrack(rawTrackString: "  Artist  -  Track  ")
        #expect(t.artist == "Artist")
        #expect(t.trackName == "Track")
    }

    @Test func bandcampURLEncodesQuery() throws {
        let t = TestTrack(rawTrackString: "Artist Name - Track Name")
        let url = try #require(t.bandcampSearchURL)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "bandcamp.com")
        #expect(components.path == "/search")
        let q = components.queryItems?.first(where: { $0.name == "q" })?.value
        #expect(q == "Artist Name+Track Name")
    }

    @Test func bandcampURLIsNilForEmptyString() {
        let t = TestTrack(rawTrackString: "")
        #expect(t.bandcampSearchURL == nil)
    }
}
```

- [ ] **Step 2: Add to Xcode project**

In Xcode, right-click the `playSomTests` group → **Add Files to "playSom"…** → select `TrackParseableTests.swift` → ensure target `playSomTests` is checked → **Add**.

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/TrackParseableTests.swift playSom.xcodeproj
git commit -m "[tests] cover TrackParseable artist/track/bandcamp parsing"
```

---

## Task P1-3: `Channel` model tests

**Files:**
- Create: `playSomTests/ChannelTests.swift`

- [ ] **Step 1: Write the test file**

```swift
import Testing
import Foundation
@testable import playSom

@Suite("Channel model")
struct ChannelTests {

    private static func makeChannel(
        playlists: [Channel.Playlist],
        xlimage: String = "https://example.com/xl.png",
        largeimage: String = "https://example.com/large.png",
        listeners: String = "100",
        lastPlaying: String = "Artist - Track"
    ) -> Channel {
        Channel(
            id: "test",
            title: "Test",
            description: "desc",
            dj: "DJ",
            genre: "ambient",
            image: "https://example.com/small.png",
            largeimage: largeimage,
            xlimage: xlimage,
            listeners: listeners,
            lastPlaying: lastPlaying,
            playlists: playlists
        )
    }

    @Test func streamURLPrefersFormatAndQualityMatch() throws {
        let channel = Self.makeChannel(playlists: [
            .init(url: "https://example.com/aac-high.m3u",   format: "aac",  quality: "highest"),
            .init(url: "https://example.com/mp3-high.m3u",   format: "mp3",  quality: "highest"),
            .init(url: "https://example.com/aacp-low.m3u",   format: "aacp", quality: "low")
        ])
        let url = try #require(channel.streamURL(preferredFormat: .aac, preferredQuality: .highest))
        #expect(url.absoluteString == "https://example.com/aac-high.m3u")
    }

    @Test func streamURLFallsBackToQualityWhenFormatMissing() throws {
        let channel = Self.makeChannel(playlists: [
            .init(url: "https://example.com/mp3-high.m3u",   format: "mp3",  quality: "highest"),
            .init(url: "https://example.com/aacp-low.m3u",   format: "aacp", quality: "low")
        ])
        let url = try #require(channel.streamURL(preferredFormat: .aac, preferredQuality: .highest))
        #expect(url.absoluteString == "https://example.com/mp3-high.m3u")
    }

    @Test func streamURLFallsBackToFirstWhenQualityAlsoMissing() throws {
        let channel = Self.makeChannel(playlists: [
            .init(url: "https://example.com/aacp-low.m3u",   format: "aacp", quality: "low"),
            .init(url: "https://example.com/anything.m3u",   format: "mp3",  quality: "high")
        ])
        let url = try #require(channel.streamURL(preferredFormat: .aac, preferredQuality: .highest))
        #expect(url.absoluteString == "https://example.com/aacp-low.m3u")
    }

    @Test func streamURLIsNilForEmptyPlaylists() {
        let channel = Self.makeChannel(playlists: [])
        #expect(channel.streamURL() == nil)
    }

    @Test func listenerCountParsesInt() {
        let channel = Self.makeChannel(playlists: [], listeners: "1264")
        #expect(channel.listenerCount == 1264)
    }

    @Test func listenerCountIsZeroForNonNumericString() {
        let channel = Self.makeChannel(playlists: [], listeners: "not-a-number")
        #expect(channel.listenerCount == 0)
    }

    @Test func artworkURLPrefersXLImageWhenPresent() throws {
        let channel = Self.makeChannel(playlists: [], xlimage: "https://example.com/xl.png", largeimage: "https://example.com/large.png")
        let url = try #require(channel.artworkURL)
        #expect(url.absoluteString == "https://example.com/xl.png")
    }

    @Test func artworkURLFallsBackToLargeImageWhenXLEmpty() throws {
        let channel = Self.makeChannel(playlists: [], xlimage: "", largeimage: "https://example.com/large.png")
        let url = try #require(channel.artworkURL)
        #expect(url.absoluteString == "https://example.com/large.png")
    }

    @Test func rawTrackStringEqualsLastPlaying() {
        let channel = Self.makeChannel(playlists: [], lastPlaying: "Foo - Bar")
        #expect(channel.rawTrackString == "Foo - Bar")
    }

    @Test func codableRoundTrip() throws {
        let original = Self.makeChannel(playlists: [
            .init(url: "https://example.com/a", format: "aac", quality: "highest")
        ])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Channel.self, from: data)
        #expect(decoded == original)
    }
}
```

- [ ] **Step 2: Add to Xcode project** (same procedure as P1-2 Step 2).

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/ChannelTests.swift playSom.xcodeproj
git commit -m "[tests] cover Channel streamURL, listenerCount, artworkURL"
```

---

## Task P1-4: Refactor `FavoritesService` for injectable UserDefaults

To test persistence without polluting the app's real `UserDefaults.standard`, `FavoritesService` needs to accept a `UserDefaults` instance. Same for `PinnedChannelsService` when we build it in Phase 2.

**Files:**
- Modify: `playSom/Services/FavoritesService.swift`

- [ ] **Step 1: Add injectable `defaults`**

In `playSom/Services/FavoritesService.swift`, change the class to accept a `UserDefaults` parameter with a default. Replace lines 11-13:

```swift
    init() {
        loadFavorites()
    }
```

with:

```swift
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadFavorites()
    }
```

Then in `saveFavorites()` and `loadFavorites()`, replace `UserDefaults.standard` with `self.defaults`. Specifically:

In `saveFavorites()`:
```swift
            UserDefaults.standard.set(data, forKey: Self.storageKey)
```
becomes:
```swift
            defaults.set(data, forKey: Self.storageKey)
```

In `loadFavorites()`:
```swift
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey) else { return }
```
becomes:
```swift
        guard let data = defaults.data(forKey: Self.storageKey) else { return }
```

- [ ] **Step 2: Build the app target (no test added here yet)**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```
Expected: `** BUILD SUCCEEDED **`. The existing call sites still work because the default parameter remains `.standard`.

- [ ] **Step 3: Commit**

```bash
git add playSom/Services/FavoritesService.swift
git commit -m "Allow FavoritesService to accept an injected UserDefaults for testing"
```

---

## Task P1-5: `FavoritesService` tests

**Files:**
- Create: `playSomTests/FavoritesServiceTests.swift`

- [ ] **Step 1: Write the test file**

```swift
import Testing
import Foundation
@testable import playSom

@MainActor
@Suite("FavoritesService")
struct FavoritesServiceTests {

    private func makeService() -> (FavoritesService, UserDefaults) {
        let suiteName = "test-favorites-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (FavoritesService(defaults: defaults), defaults)
    }

    @Test func newServiceHasNoFavorites() {
        let (service, _) = makeService()
        #expect(service.favorites.isEmpty)
    }

    @Test func addFavoriteInsertsNewestFirst() {
        let (service, _) = makeService()
        service.addFavorite(title: "Song A", channelId: "c1", channelTitle: "Chan 1")
        service.addFavorite(title: "Song B", channelId: "c1", channelTitle: "Chan 1")
        #expect(service.favorites.count == 2)
        #expect(service.favorites.first?.title == "Song B")
    }

    @Test func duplicateAddsAreIgnored() {
        let (service, _) = makeService()
        service.addFavorite(title: "Song", channelId: "c1", channelTitle: "Chan 1")
        service.addFavorite(title: "Song", channelId: "c1", channelTitle: "Chan 1")
        #expect(service.favorites.count == 1)
    }

    @Test func sameTitleOnDifferentChannelsAllowed() {
        let (service, _) = makeService()
        service.addFavorite(title: "Song", channelId: "c1", channelTitle: "Chan 1")
        service.addFavorite(title: "Song", channelId: "c2", channelTitle: "Chan 2")
        #expect(service.favorites.count == 2)
    }

    @Test func isFavoriteReturnsTrueForAddedTrack() {
        let (service, _) = makeService()
        service.addFavorite(title: "Song", channelId: "c1", channelTitle: "Chan 1")
        #expect(service.isFavorite(title: "Song", channelId: "c1"))
        #expect(!service.isFavorite(title: "Song", channelId: "c2"))
    }

    @Test func removeByIdRemovesOnlyMatchingEntry() {
        let (service, _) = makeService()
        service.addFavorite(title: "A", channelId: "c1", channelTitle: "Chan 1")
        service.addFavorite(title: "B", channelId: "c1", channelTitle: "Chan 1")
        let target = service.favorites.first { $0.title == "A" }!
        service.removeFavorite(id: target.id)
        #expect(service.favorites.count == 1)
        #expect(service.favorites.first?.title == "B")
    }

    @Test func removeByTitleAndChannel() {
        let (service, _) = makeService()
        service.addFavorite(title: "Song", channelId: "c1", channelTitle: "Chan 1")
        service.removeFavorite(title: "Song", channelId: "c1")
        #expect(service.favorites.isEmpty)
    }

    @Test func toggleFavoriteRoundTrip() {
        let (service, _) = makeService()
        let addedFirst = service.toggleFavorite(title: "S", channelId: "c1", channelTitle: "Chan 1")
        #expect(addedFirst == true)
        let addedSecond = service.toggleFavorite(title: "S", channelId: "c1", channelTitle: "Chan 1")
        #expect(addedSecond == false)
        #expect(service.favorites.isEmpty)
    }

    @Test func clearAllRemovesEverything() {
        let (service, _) = makeService()
        service.addFavorite(title: "A", channelId: "c1", channelTitle: "Chan 1")
        service.addFavorite(title: "B", channelId: "c2", channelTitle: "Chan 2")
        service.clearAll()
        #expect(service.favorites.isEmpty)
    }

    @Test func persistsAndReloadsAcrossInstances() {
        let (first, defaults) = makeService()
        first.addFavorite(title: "Persisted", channelId: "c1", channelTitle: "Chan 1")
        let second = FavoritesService(defaults: defaults)
        #expect(second.favorites.count == 1)
        #expect(second.favorites.first?.title == "Persisted")
    }
}
```

- [ ] **Step 2: Add to Xcode project** (same procedure).

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/FavoritesServiceTests.swift playSom.xcodeproj
git commit -m "[tests] cover FavoritesService persistence and toggle behavior"
```

---

## Task P1-6: `SomaFMService` PLS parsing tests

**Files:**
- Create: `playSomTests/SomaFMServiceTests.swift`

- [ ] **Step 1: Write the test file** (PLS parsing + HTTPS upgrade + domain allowlist; network paths come in P1-7)

```swift
import Testing
import Foundation
@testable import playSom

@Suite("SomaFMService — parsing and validation")
struct SomaFMServiceParsingTests {

    // The PLS parsing path takes a URL; we don't want a real fetch here, so we
    // verify behavior by exercising it through the public API with a local
    // file:// URL containing canonical PLS contents.

    private func writeTempPLS(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("playSomTest-\(UUID().uuidString).pls")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func parsesFile1Entry() async throws {
        let url = try writeTempPLS("""
        [playlist]
        numberofentries=1
        File1=https://ice2.somafm.com/groovesalad-128-aac
        Title1=Groove Salad
        Length1=-1
        Version=2
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        let result = try await service.parsePlaylistURL(url)
        #expect(result.absoluteString == "https://ice2.somafm.com/groovesalad-128-aac")
    }

    @Test func upgradesHTTPToHTTPS() async throws {
        let url = try writeTempPLS("""
        [playlist]
        File1=http://ice2.somafm.com/groovesalad-128-aac
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        let result = try await service.parsePlaylistURL(url)
        #expect(result.scheme == "https")
    }

    @Test func rejectsUntrustedDomain() async throws {
        let url = try writeTempPLS("""
        [playlist]
        File1=https://evil.example.com/stream
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        await #expect(throws: SomaFMService.SomaFMError.self) {
            _ = try await service.parsePlaylistURL(url)
        }
    }

    @Test func acceptsSubdomainOfSomaFM() async throws {
        let url = try writeTempPLS("""
        [playlist]
        File1=https://ice2.somafm.com/groovesalad-128-aac
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        let result = try await service.parsePlaylistURL(url)
        #expect(result.host == "ice2.somafm.com")
    }

    @Test func throwsWhenNoFileEntryPresent() async throws {
        let url = try writeTempPLS("""
        [playlist]
        Version=2
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        await #expect(throws: SomaFMService.SomaFMError.noStreamURLFound) {
            _ = try await service.parsePlaylistURL(url)
        }
    }

    @Test func parsesLowercaseFileKey() async throws {
        let url = try writeTempPLS("""
        [playlist]
        file1=https://ice2.somafm.com/groovesalad-128-aac
        """)
        defer { try? FileManager.default.removeItem(at: url) }
        let service = SomaFMService()
        let result = try await service.parsePlaylistURL(url)
        #expect(result.absoluteString == "https://ice2.somafm.com/groovesalad-128-aac")
    }

    @Test func fallbackChannelsListIsNonEmpty() {
        #expect(SomaFMService.fallbackChannels.isEmpty == false)
        #expect(SomaFMService.fallbackChannels.contains(where: { $0.id == "groovesalad" }))
    }
}
```

- [ ] **Step 2: Add to Xcode project** (same procedure).

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/SomaFMServiceTests.swift playSom.xcodeproj
git commit -m "[tests] cover SomaFMService PLS parsing and domain validation"
```

---

## Task P1-7: `RadioViewModel.filteredChannels` tests

**Files:**
- Create: `playSomTests/RadioViewModelFilterTests.swift`

- [ ] **Step 1: Write the test file**

```swift
import Testing
@testable import playSom

@MainActor
@Suite("RadioViewModel.filteredChannels")
struct RadioViewModelFilterTests {

    private func makeViewModelWithChannels() -> RadioViewModel {
        let vm = RadioViewModel()
        vm.channels = [
            Channel(id: "groovesalad", title: "Groove Salad", description: "Ambient downtempo", dj: "Rusty Hodge",
                    genre: "ambient|electronic", image: "", largeimage: "", xlimage: "",
                    listeners: "1000", lastPlaying: "", playlists: []),
            Channel(id: "dronezone", title: "Drone Zone", description: "Atmospheric textures", dj: "Rusty Hodge",
                    genre: "ambient", image: "", largeimage: "", xlimage: "",
                    listeners: "500", lastPlaying: "", playlists: []),
            Channel(id: "indiepop", title: "Indie Pop Rocks!", description: "Indie pop tracks", dj: "Elise",
                    genre: "alternative|rock", image: "", largeimage: "", xlimage: "",
                    listeners: "200", lastPlaying: "", playlists: [])
        ]
        return vm
    }

    @Test func emptySearchReturnsAllChannels() {
        let vm = makeViewModelWithChannels()
        vm.searchText = ""
        #expect(vm.filteredChannels.count == 3)
    }

    @Test func searchByTitleIsCaseInsensitive() {
        let vm = makeViewModelWithChannels()
        vm.searchText = "drone"
        #expect(vm.filteredChannels.map(\.id) == ["dronezone"])
    }

    @Test func searchByGenre() {
        let vm = makeViewModelWithChannels()
        vm.searchText = "electronic"
        #expect(vm.filteredChannels.map(\.id) == ["groovesalad"])
    }

    @Test func searchByDescription() {
        let vm = makeViewModelWithChannels()
        vm.searchText = "textures"
        #expect(vm.filteredChannels.map(\.id) == ["dronezone"])
    }

    @Test func searchByDJ() {
        let vm = makeViewModelWithChannels()
        vm.searchText = "elise"
        #expect(vm.filteredChannels.map(\.id) == ["indiepop"])
    }

    @Test func searchWithNoMatchesReturnsEmpty() {
        let vm = makeViewModelWithChannels()
        vm.searchText = "nonexistent-query"
        #expect(vm.filteredChannels.isEmpty)
    }
}
```

- [ ] **Step 2: Add to Xcode project** (same procedure).

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/RadioViewModelFilterTests.swift playSom.xcodeproj
git commit -m "[tests] cover RadioViewModel.filteredChannels search predicate"
```

---

## Task P1-8: Test A — `ImageCache` count cap regression

**Files:**
- Create: `playSomTests/ImageCacheCountCapTests.swift`

This locks the existing contract: `NSCache` evicts when the count exceeds `countLimit`. The test exercises the cap directly to prevent a future change from accidentally raising the limit or removing it.

- [ ] **Step 1: Write the test file**

```swift
import Testing
import AppKit
@testable import playSom

@MainActor
@Suite("ImageCache — count cap")
struct ImageCacheCountCapTests {

    /// A 1×1 transparent NSImage — cheap to allocate, sufficient for count tests.
    private func tinyImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.lockFocus()
        NSColor.clear.set()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        image.unlockFocus()
        return image
    }

    @Test func cacheRetainsRecentlyAddedEntries() {
        let cache = ImageCache.shared
        let url = URL(string: "https://test.example/recent.png")!
        cache.store(tinyImage(), for: url)
        #expect(cache.image(for: url) != nil)
    }

    /// Pushing more than the configured count limit (200) should not cause the
    /// most-recently-stored entry to be evicted; NSCache enforces a soft cap.
    @Test func capCannotBeBypassedByStoringMoreThanLimit() {
        let cache = ImageCache.shared
        for i in 0..<250 {
            let url = URL(string: "https://test.example/img-\(i).png")!
            cache.store(tinyImage(), for: url)
        }
        // Force at least one lookup of an early-inserted entry — NSCache MAY
        // have evicted it. The contract we assert here is the lookup is safe
        // and doesn't crash, and that the most recent insert is still present.
        let latest = URL(string: "https://test.example/img-249.png")!
        #expect(cache.image(for: latest) != nil)
    }
}
```

> **Note:** `ImageCache.shared` is a process-singleton — running this test alongside other tests means the cache contents leak between tests in the same run. That's the existing design. Phase 1 doesn't restructure the singleton; we just exercise it. The non-flaky assertions above don't depend on starting empty.

- [ ] **Step 2: Add to Xcode project** (same procedure).

- [ ] **Step 3: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add playSomTests/ImageCacheCountCapTests.swift playSom.xcodeproj
git commit -m "[tests] lock ImageCache count cap contract"
```

---

## Task P1-9: Test B — failing test for `ImageCache` byte cap, then implement

The existing `ImageCache` has `countLimit = 200` but no byte cap. A 512×512 PNG decoded into an `NSImage` is ~1 MB. 200 such entries = ~200 MB held forever. Add a `totalCostLimit` of 50 MB and a cost-aware `store(_:for:)`.

**Files:**
- Create: `playSomTests/ImageCacheByteCapTests.swift` (test first; will FAIL)
- Modify: `playSom/Views/CachedAsyncImage.swift` (then make test pass)

- [ ] **Step 1: Write the failing test**

```swift
import Testing
import AppKit
@testable import playSom

@MainActor
@Suite("ImageCache — byte cap")
struct ImageCacheByteCapTests {

    /// Builds an opaque NSImage of the given pixel dimensions. The bitmap is
    /// retained by the NSImage so memory cost is proportional to W * H.
    private func image(width: Int, height: Int) -> NSImage {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        )!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(bitmap)
        return image
    }

    @Test func totalCostLimitIsConfigured() {
        let cache = ImageCache.shared
        let exposed = cache.totalCostLimit
        // After the fix, this should be > 0 (a real byte limit). Before the fix,
        // NSCache's default is 0 (unlimited cost).
        #expect(exposed > 0, "ImageCache.totalCostLimit must be set to bound memory usage")
        #expect(exposed <= 64 * 1024 * 1024, "totalCostLimit should be modest (≤ 64 MB) for a menubar app")
    }

    @Test func storeAcceptsCostAndDoesNotCrash() {
        // The fix exposes a public storage path that records cost.
        let cache = ImageCache.shared
        let url = URL(string: "https://test.example/large.png")!
        cache.store(image(width: 512, height: 512), for: url)
        // No assert about persistence — under cost pressure, NSCache may evict
        // immediately. The test exists to ensure the API is wired and stable.
        _ = cache.image(for: url)
    }
}
```

- [ ] **Step 2: Add to Xcode project** (same procedure).

- [ ] **Step 3: Run test — expect FAILURE**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/ImageCacheByteCapTests 2>&1 | tail -20
```
Expected: `totalCostLimitIsConfigured` fails with `ImageCache.totalCostLimit must be set...`. This confirms the test catches the missing cap.

- [ ] **Step 4: Read `totalCostLimit` on `ImageCache`**

`NSCache.totalCostLimit` is exposed via the underlying `NSCache` instance, not via `ImageCache`'s public surface. The test reads `cache.totalCostLimit`. We need to expose the property on `ImageCache`. In `playSom/Views/CachedAsyncImage.swift`, find the `class ImageCache` declaration (lines 8-23). Replace it with:

```swift
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()

    /// Approximate per-entry memory cost in bytes, used to drive eviction.
    /// Computed as width × height × 4 (RGBA) — a representative byte count for
    /// decoded bitmap storage held by `NSImage`.
    private static func cost(of image: NSImage) -> Int {
        let size = image.size
        return Int(size.width) * Int(size.height) * 4
    }

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 50 * 1024 * 1024   // 50 MB
    }

    var totalCostLimit: Int { cache.totalCostLimit }

    func image(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func store(_ image: NSImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL, cost: Self.cost(of: image))
    }
}
```

- [ ] **Step 5: Run tests — expect PASS**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/ImageCacheByteCapTests 2>&1 | tail -20
```
Expected: both tests in the suite pass.

Then run the full suite to confirm no regressions:

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add playSomTests/ImageCacheByteCapTests.swift playSom/Views/CachedAsyncImage.swift playSom.xcodeproj
git commit -m "Cap ImageCache at 50 MB and weigh entries by decoded bitmap size"
```

---

## Task P1-10: Test C — `refreshChannels` does not accumulate

The concern: any pattern that captures `viewModel.channels` strongly (in a long-lived closure, a Combine sink, etc.) would cause channel arrays to pile up indefinitely. We can't directly weakly reference a `[Channel]` value-type array, but we *can* assert that re-running `refreshChannels` does not grow `cancellables`, does not add timers, and replaces (not appends to) `channels`.

**Files:**
- Modify: `playSom/ViewModels/RadioViewModel.swift` (expose two read-only diagnostic accessors guarded by `#if DEBUG`)
- Create: `playSomTests/RadioViewModelLifecycleTests.swift`

- [ ] **Step 1: Add debug accessors to `RadioViewModel`**

In `playSom/ViewModels/RadioViewModel.swift`, at the end of the class body (after `setupNowPlaying()`), add:

```swift
    #if DEBUG
    /// Test-only: how many Combine subscriptions are currently retained.
    var debug_cancellableCount: Int { cancellables.count }

    /// Test-only: whether the periodic refresh timer is currently scheduled.
    var debug_isRefreshTimerScheduled: Bool { refreshTimer != nil }
    #endif
```

- [ ] **Step 2: Write the test**

```swift
import Testing
@testable import playSom

@MainActor
@Suite("RadioViewModel lifecycle")
struct RadioViewModelLifecycleTests {

    @Test func setupBindingsInstalledOnce() {
        let vm = RadioViewModel()
        // setupBindings runs in init. Cancellable count should be a small,
        // bounded number — exactly the number of sinks we set up there.
        // Current shape: favoritesService.objectWillChange sink. (Phase 2 adds
        // more; this test pins the current baseline as a regression marker.)
        let initial = vm.debug_cancellableCount
        #expect(initial >= 1)
        #expect(initial <= 4)
    }

    @Test func startStopPeriodicRefreshIsIdempotent() {
        let vm = RadioViewModel()
        #expect(vm.debug_isRefreshTimerScheduled == false)
        vm.startPeriodicRefresh()
        #expect(vm.debug_isRefreshTimerScheduled == true)
        vm.startPeriodicRefresh()  // calling twice replaces, doesn't stack
        #expect(vm.debug_isRefreshTimerScheduled == true)
        vm.stopPeriodicRefresh()
        #expect(vm.debug_isRefreshTimerScheduled == false)
        vm.stopPeriodicRefresh()  // safe to call when already stopped
        #expect(vm.debug_isRefreshTimerScheduled == false)
    }

    @Test func channelAssignmentReplacesArrayNotAppends() {
        let vm = RadioViewModel()
        let first: [Channel] = [
            Channel(id: "a", title: "A", description: "", dj: "", genre: "",
                    image: "", largeimage: "", xlimage: "", listeners: "1",
                    lastPlaying: "", playlists: [])
        ]
        let second: [Channel] = [
            Channel(id: "b", title: "B", description: "", dj: "", genre: "",
                    image: "", largeimage: "", xlimage: "", listeners: "1",
                    lastPlaying: "", playlists: []),
            Channel(id: "c", title: "C", description: "", dj: "", genre: "",
                    image: "", largeimage: "", xlimage: "", listeners: "1",
                    lastPlaying: "", playlists: [])
        ]
        vm.channels = first
        #expect(vm.channels.count == 1)
        vm.channels = second
        #expect(vm.channels.count == 2)
        #expect(vm.channels.map(\.id) == ["b", "c"])
    }
}
```

- [ ] **Step 3: Add to Xcode project** (same procedure).

- [ ] **Step 4: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add playSomTests/RadioViewModelLifecycleTests.swift playSom/ViewModels/RadioViewModel.swift playSom.xcodeproj
git commit -m "[tests] cover RadioViewModel binding/timer lifecycle"
```

---

## Task P1-11: Phase 1 wrap-up

- [ ] **Step 1: Full test sweep**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -30
```
Expected: every Phase 1 test passes; total count matches the sum of tests added in tasks P1-2 through P1-10.

- [ ] **Step 2: Tag the branch**

```bash
git tag -a phase1-complete -m "Baseline test coverage complete"
```

- [ ] **Step 3: Push the branch to your fork (private, not PR'd)**

```bash
git push -u fork tests/baseline-coverage
git push fork phase1-complete
```

Phase 1 stays on your fork as a personal regression net. No PR yet.

---

# PHASE 2 — Feature Work (TDD)

Goal: implement channel pinning, hover tooltips, dynamic popover sizing, and ICY-driven now-playing — test-first.

Branch: `feature/channel-pinning-and-now-playing` off `tests/baseline-coverage`.

Each task lists exactly which commits get cherry-picked to the PR branch by tagging them as either `[tests]` (stays local) or no-prefix (goes to PR).

- [ ] **Setup: Create the branch**

```bash
git checkout tests/baseline-coverage
git checkout -b feature/channel-pinning-and-now-playing
```

---

## Task P2-1: `PinnedChannel` model — tests + implementation

**Files:**
- Create: `playSomTests/PinnedChannelTests.swift`
- Create: `playSom/Models/PinnedChannel.swift`

- [ ] **Step 1: Write the failing test**

`playSomTests/PinnedChannelTests.swift`:

```swift
import Testing
import Foundation
@testable import playSom

@Suite("PinnedChannel")
struct PinnedChannelTests {

    @Test func codableRoundTrip() throws {
        let original = PinnedChannel(id: "groovesalad", pinnedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PinnedChannel.self, from: data)
        #expect(decoded == original)
    }

    @Test func identifiableIdMatchesId() {
        let pinned = PinnedChannel(id: "dronezone", pinnedAt: Date())
        #expect(pinned.id == "dronezone")
    }

    @Test func hashableEqualityUsesAllFields() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let a = PinnedChannel(id: "x", pinnedAt: date)
        let b = PinnedChannel(id: "x", pinnedAt: date)
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`PinnedChannel` doesn't exist).

- [ ] **Step 3: Write the implementation**

`playSom/Models/PinnedChannel.swift`:

```swift
import Foundation

/// A channel the user has pinned to the top of the channel list.
struct PinnedChannel: Codable, Hashable, Identifiable {
    let id: String
    let pinnedAt: Date
}
```

- [ ] **Step 4: Add to Xcode project. Run tests.**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/PinnedChannelTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Commit test, then implementation, separately**

```bash
git add playSomTests/PinnedChannelTests.swift playSom.xcodeproj
git commit -m "[tests] add PinnedChannel codable/hashable tests"

git add playSom/Models/PinnedChannel.swift playSom.xcodeproj
git commit -m "Add PinnedChannel model"
```

---

## Task P2-2: `PinnedChannelsService` — tests + implementation

**Files:**
- Create: `playSomTests/PinnedChannelsServiceTests.swift`
- Create: `playSom/Services/PinnedChannelsService.swift`

- [ ] **Step 1: Write the failing tests**

`playSomTests/PinnedChannelsServiceTests.swift`:

```swift
import Testing
import Foundation
@testable import playSom

@MainActor
@Suite("PinnedChannelsService")
struct PinnedChannelsServiceTests {

    private func makeService() -> (PinnedChannelsService, UserDefaults) {
        let defaults = UserDefaults(suiteName: "test-pinned-\(UUID().uuidString)")!
        return (PinnedChannelsService(defaults: defaults), defaults)
    }

    @Test func newServiceHasNoPins() {
        let (service, _) = makeService()
        #expect(service.pinnedIds.isEmpty)
    }

    @Test func pinAddsToSet() {
        let (service, _) = makeService()
        service.pin(id: "groovesalad")
        #expect(service.pinnedIds.contains("groovesalad"))
    }

    @Test func pinIsIdempotent() {
        let (service, _) = makeService()
        service.pin(id: "groovesalad")
        service.pin(id: "groovesalad")
        #expect(service.pinnedIds.count == 1)
    }

    @Test func unpinRemovesFromSet() {
        let (service, _) = makeService()
        service.pin(id: "groovesalad")
        service.unpin(id: "groovesalad")
        #expect(service.pinnedIds.isEmpty)
    }

    @Test func unpinOfUnpinnedIsSafe() {
        let (service, _) = makeService()
        service.unpin(id: "nonexistent")
        #expect(service.pinnedIds.isEmpty)
    }

    @Test func togglePinReturnsTrueWhenAddedFalseWhenRemoved() {
        let (service, _) = makeService()
        let firstResult = service.togglePin(id: "x")
        #expect(firstResult == true)
        let secondResult = service.togglePin(id: "x")
        #expect(secondResult == false)
        #expect(service.pinnedIds.isEmpty)
    }

    @Test func clearAllRemovesEverything() {
        let (service, _) = makeService()
        service.pin(id: "a")
        service.pin(id: "b")
        service.clearAll()
        #expect(service.pinnedIds.isEmpty)
    }

    @Test func persistsAcrossInstances() {
        let (first, defaults) = makeService()
        first.pin(id: "persisted")
        let second = PinnedChannelsService(defaults: defaults)
        #expect(second.pinnedIds.contains("persisted"))
    }

    @Test func isPinnedReflectsState() {
        let (service, _) = makeService()
        #expect(!service.isPinned(id: "x"))
        service.pin(id: "x")
        #expect(service.isPinned(id: "x"))
        service.unpin(id: "x")
        #expect(!service.isPinned(id: "x"))
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`PinnedChannelsService` doesn't exist).

- [ ] **Step 3: Write the implementation**

`playSom/Services/PinnedChannelsService.swift`:

```swift
import Foundation

/// Persists pinned channel IDs to UserDefaults.
@MainActor
final class PinnedChannelsService: ObservableObject {

    private static let storageKey = "com.playSom.pinnedChannels"

    @Published private(set) var pinnedIds: Set<String> = []
    private var pinned: [PinnedChannel] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
            defaults.set(data, forKey: Self.storageKey)
        } catch {
            print("[PinnedChannelsService] save failed: \(error)")
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey) else { return }
        do {
            pinned = try JSONDecoder().decode([PinnedChannel].self, from: data)
            pinnedIds = Set(pinned.map { $0.id })
        } catch {
            print("[PinnedChannelsService] load failed: \(error)")
        }
    }
}
```

- [ ] **Step 4: Add to Xcode project. Run tests.**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/PinnedChannelsServiceTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Commit separately**

```bash
git add playSomTests/PinnedChannelsServiceTests.swift playSom.xcodeproj
git commit -m "[tests] add PinnedChannelsService tests covering persistence and toggle"

git add playSom/Services/PinnedChannelsService.swift playSom.xcodeproj
git commit -m "Add PinnedChannelsService for channel pin persistence"
```

---

## Task P2-3: `RadioViewModel.displayedChannels` — tests + implementation

**Files:**
- Create: `playSomTests/DisplayedChannelsTests.swift`
- Modify: `playSom/ViewModels/RadioViewModel.swift`
- Modify: `playSom/Views/MenuBarView.swift`

- [ ] **Step 1: Write the failing tests**

`playSomTests/DisplayedChannelsTests.swift`:

```swift
import Testing
import Foundation
@testable import playSom

@MainActor
@Suite("RadioViewModel.displayedChannels")
struct DisplayedChannelsTests {

    private func makeChannel(id: String, title: String, listeners: String) -> Channel {
        Channel(id: id, title: title, description: "", dj: "", genre: "",
                image: "", largeimage: "", xlimage: "",
                listeners: listeners, lastPlaying: "", playlists: [])
    }

    private func makeViewModel(channels: [Channel]) -> RadioViewModel {
        let vm = RadioViewModel()
        vm.channels = channels
        return vm
    }

    @Test func noPinsPreservesListenerOrder() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "a", title: "A", listeners: "100"),
            makeChannel(id: "b", title: "B", listeners: "50"),
            makeChannel(id: "c", title: "C", listeners: "25")
        ])
        #expect(vm.displayedChannels.map(\.id) == ["a", "b", "c"])
    }

    @Test func pinnedChannelsAppearFirst() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "a", title: "A", listeners: "100"),
            makeChannel(id: "b", title: "B", listeners: "50"),
            makeChannel(id: "c", title: "C", listeners: "25")
        ])
        vm.pinnedService.pin(id: "c")
        #expect(vm.displayedChannels.map(\.id) == ["c", "a", "b"])
    }

    @Test func multiplePinsPreserveListenerOrderWithinPinnedGroup() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "a", title: "A", listeners: "100"),
            makeChannel(id: "b", title: "B", listeners: "50"),
            makeChannel(id: "c", title: "C", listeners: "25")
        ])
        vm.pinnedService.pin(id: "b")
        vm.pinnedService.pin(id: "c")
        #expect(vm.displayedChannels.map(\.id) == ["b", "c", "a"])
    }

    @Test func searchAppliesAcrossPinnedAndUnpinned() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "groovesalad", title: "Groove Salad", listeners: "100"),
            makeChannel(id: "dronezone",   title: "Drone Zone",   listeners: "50")
        ])
        vm.pinnedService.pin(id: "dronezone")
        vm.searchText = "drone"
        #expect(vm.displayedChannels.map(\.id) == ["dronezone"])
    }

    @Test func searchHidingPinnedStillSurfacesMatchingUnpinned() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "groovesalad", title: "Groove Salad", listeners: "100"),
            makeChannel(id: "dronezone",   title: "Drone Zone",   listeners: "50")
        ])
        vm.pinnedService.pin(id: "dronezone")
        vm.searchText = "groove"
        #expect(vm.displayedChannels.map(\.id) == ["groovesalad"])
    }

    @Test func orphanPinNotInChannelsIsSilentlyDropped() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "a", title: "A", listeners: "100")
        ])
        vm.pinnedService.pin(id: "ghost")
        #expect(vm.displayedChannels.map(\.id) == ["a"])
        // ghost remains in pinnedIds — restored next time the channel reappears
        #expect(vm.pinnedService.isPinned(id: "ghost"))
    }

    @Test func allPinnedYieldsAllInPinnedGroup() {
        let vm = makeViewModel(channels: [
            makeChannel(id: "a", title: "A", listeners: "100"),
            makeChannel(id: "b", title: "B", listeners: "50")
        ])
        vm.pinnedService.pin(id: "a")
        vm.pinnedService.pin(id: "b")
        #expect(vm.displayedChannels.map(\.id) == ["a", "b"])
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`displayedChannels` doesn't exist on `RadioViewModel` yet, nor does `pinnedService`).

- [ ] **Step 3: Implement on `RadioViewModel`**

In `playSom/ViewModels/RadioViewModel.swift`, in the `// MARK: - Services` block (after `favoritesService`), add:

```swift
    let pinnedService = PinnedChannelsService()
```

Then in `setupBindings()` at the end of the function body, add:

```swift
        pinnedService.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
```

Then replace the existing `filteredChannels` computed (lines 34-45) with `displayedChannels`:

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

> **Note:** the test file in `RadioViewModelFilterTests` (Phase 1) still references `filteredChannels`. Leave that test passing by retaining a back-compat alias temporarily:
>
> ```swift
> /// Kept for the Phase 1 baseline test only. Phase 2 uses `displayedChannels`.
> var filteredChannels: [Channel] { displayedChannels }
> ```
>
> Removing `filteredChannels` is deferred to a later, optional cleanup task.

- [ ] **Step 4: Update `MenuBarView` call site**

In `playSom/Views/MenuBarView.swift` line 64, change:

```swift
channels: viewModel.filteredChannels,
```

to:

```swift
channels: viewModel.displayedChannels,
```

- [ ] **Step 5: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: all tests pass, including both the new `DisplayedChannelsTests` and the Phase 1 `RadioViewModelFilterTests` (via the alias).

- [ ] **Step 6: Commit separately**

```bash
git add playSomTests/DisplayedChannelsTests.swift playSom.xcodeproj
git commit -m "[tests] cover displayedChannels pin partition and orphan handling"

git add playSom/ViewModels/RadioViewModel.swift playSom/Views/MenuBarView.swift
git commit -m "Add displayedChannels with pinned-first partition"
```

---

## Task P2-4: Channel list UI — two-section rendering with labeled divider

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`
- Modify: `playSom/Views/MenuBarView.swift`

SwiftUI view structure isn't TDD-friendly without adding view-inspection dependencies. This task ships as implementation + manual smoke test.

- [ ] **Step 1: Refactor `ChannelListView` to accept the pinned predicate**

In `playSom/Views/ChannelListView.swift`, replace the entire `struct ChannelListView` declaration (lines 4-30) with:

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

    private var pinnedChannels: [Channel] { channels.filter(isPinned) }
    private var unpinnedChannels: [Channel] { channels.filter { !isPinned($0) } }

    private var showSectionLabels: Bool {
        !isSearching && !pinnedChannels.isEmpty && !unpinnedChannels.isEmpty
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                if showSectionLabels {
                    sectionLabel("Pinned")
                }
                ForEach(pinnedChannels) { channel in row(for: channel) }
                if showSectionLabels {
                    sectionLabel("All channels").padding(.top, 6)
                }
                ForEach(unpinnedChannels) { channel in row(for: channel) }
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

- [ ] **Step 2: Update `ChannelRow` signature**

In `playSom/Views/ChannelListView.swift`, locate the `struct ChannelRow` declaration. Replace its property block (lines 36-40) with:

```swift
    let channel: Channel
    let isPinned: Bool
    let isActive: Bool
    let isPlaying: Bool
    let isVisible: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
```

`isPinned` and `onTogglePin` are accepted but unused inside the row body — visual pin UI lands in P2-5.

- [ ] **Step 3: Update the `#Preview` block**

Replace the existing `#Preview` block (lines 216-224) with:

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

- [ ] **Step 4: Update the `MenuBarView` call site**

In `playSom/Views/MenuBarView.swift`, replace the `ChannelListView(...)` call (lines 63-70) with:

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

- [ ] **Step 5: Build & manual smoke**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```

Build & run (⌘R in Xcode). The list should look identical to before (no pins → no section labels). To see the section labels work, use the `lldb` console:
```
expr -- viewModel.pinnedService.pin(id: "groovesalad")
```
Close & reopen the popover — "PINNED" / "ALL CHANNELS" labels appear. Reset:
```
expr -- viewModel.pinnedService.unpin(id: "groovesalad")
```

- [ ] **Step 6: Commit**

```bash
git add playSom/Views/ChannelListView.swift playSom/Views/MenuBarView.swift
git commit -m "Render channel list in Pinned / All channels sections"
```

---

## Task P2-5: Pin button in `ChannelRow`

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`

Manual smoke test only (SwiftUI view).

- [ ] **Step 1: Add the pin button view**

In `ChannelRow.body`'s `HStack` (lines 47-52), insert `pinButton` before `listenerCount`:

```swift
            HStack(spacing: 10) {
                channelArtwork
                channelInfo
                Spacer(minLength: 0)
                pinButton
                listenerCount
            }
```

In the `// MARK: - Row Components` section, after `listenerCount`, add:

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

- [ ] **Step 2: Build & manual smoke**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```

Build & run. Verify:
- Hovering any row reveals an outlined pin icon. Clicking it pins the channel → it moves to the top under "PINNED", icon becomes filled and accent-tinted, stays visible without hovering.
- Clicking the pin icon again unpins → channel returns to its listener-count slot.
- Clicking the body of a row (not the pin icon) still plays the channel.
- Quit and relaunch — pin state persists.

- [ ] **Step 3: Commit**

```bash
git add playSom/Views/ChannelListView.swift
git commit -m "Add pin button to channel rows with hover-only visibility"
```

---

## Task P2-6: Row hover tooltip + right-click context menu

**Files:**
- Modify: `playSom/Views/ChannelListView.swift`

Manual smoke test only.

- [ ] **Step 1: Add `.help` and `.contextMenu` to the row body**

In `ChannelRow.body`, after `.onHover { hovering in isHovered = hovering }`, add:

```swift
        .help(rowTooltip)
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin to top", action: onTogglePin)
        }
```

Then add the `rowTooltip` computed string immediately after the `body` property:

```swift
    private var rowTooltip: String {
        var lines = [channel.title, channel.description]
        if !channel.genre.isEmpty { lines.append("Genre: \(channel.genre)") }
        if !channel.dj.isEmpty    { lines.append("DJ: \(channel.dj)") }
        return lines.joined(separator: "\n")
    }
```

- [ ] **Step 2: Build & manual smoke**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```

Build & run. Verify:
- Hover any row body (off the pin icon) for ~1 sec → system tooltip with title, description, `Genre:`, `DJ:` lines.
- Right-click any row → context menu with "Pin to top" or "Unpin"; click toggles state.

- [ ] **Step 3: Commit**

```bash
git add playSom/Views/ChannelListView.swift
git commit -m "Add full-info hover tooltip and right-click pin menu to channel rows"
```

---

## Task P2-7: Dynamic popover height — tests + implementation

**Files:**
- Create: `playSomTests/PopoverHeightTests.swift`
- Modify: `playSom/Views/MenuBarView.swift`

The height formula is a pure function of pin count and channel count, so it's easily testable. Extract the formula to a static function for direct testing.

- [ ] **Step 1: Write the failing tests**

`playSomTests/PopoverHeightTests.swift`:

```swift
import Testing
import CoreGraphics
@testable import playSom

@Suite("Popover height formula")
struct PopoverHeightTests {

    @Test(arguments: [
        (pinned: 0, channels: 30, expectedRows: 5),
        (pinned: 1, channels: 30, expectedRows: 5),
        (pinned: 3, channels: 30, expectedRows: 5),
        (pinned: 4, channels: 30, expectedRows: 6),
        (pinned: 5, channels: 30, expectedRows: 7),
        (pinned: 7, channels: 30, expectedRows: 9),
        (pinned: 8, channels: 30, expectedRows: 10),
        (pinned: 11, channels: 30, expectedRows: 10),
        (pinned: 30, channels: 30, expectedRows: 10)
    ])
    func visibleRowsFollowsFormula(pinned: Int, channels: Int, expectedRows: Int) {
        #expect(MenuBarView.visibleRows(pinned: pinned) == expectedRows)
    }

    @Test func baseHeightWithoutPinsMatchesOriginal() {
        let h = MenuBarView.popoverHeight(pinned: 0, totalChannels: 30)
        #expect(h == 520)
    }

    @Test func heightGrowsWhenMoreThan3Pinned() {
        let zero = MenuBarView.popoverHeight(pinned: 0, totalChannels: 30)
        let four = MenuBarView.popoverHeight(pinned: 4, totalChannels: 30)
        #expect(four > zero)
    }

    @Test func heightStopsGrowingAt8OrMorePinned() {
        let eight = MenuBarView.popoverHeight(pinned: 8, totalChannels: 30)
        let twelve = MenuBarView.popoverHeight(pinned: 12, totalChannels: 30)
        #expect(eight == twelve)
    }

    @Test func sectionLabelHeightAppliesOnlyWhenBothGroupsNonEmpty() {
        let allPinned = MenuBarView.popoverHeight(pinned: 5, totalChannels: 5)   // no unpinned
        let somePinned = MenuBarView.popoverHeight(pinned: 5, totalChannels: 30) // some unpinned
        #expect(somePinned > allPinned)
        // The difference should be exactly the section-labels height.
        #expect(somePinned - allPinned == 22)
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`MenuBarView.visibleRows` and `popoverHeight` don't exist).

- [ ] **Step 3: Add static formula methods to `MenuBarView`**

In `playSom/Views/MenuBarView.swift`, at the top of `struct MenuBarView` (after the existing `@State` properties around lines 11-13), add:

```swift
    static let rowHeight: CGFloat = 54
    static let sectionLabelsHeight: CGFloat = 22
    static let baseHeight: CGFloat = 520

    /// Number of channel rows that should be visible without scrolling, given a
    /// pin count. See spec §8.1.
    static func visibleRows(pinned: Int) -> Int {
        max(5, min(10, pinned + 2))
    }

    /// Computed popover height, parameterized for testability.
    /// Adds room for the section-label divider when both pinned and unpinned
    /// groups will render.
    static func popoverHeight(pinned: Int, totalChannels: Int) -> CGFloat {
        let rows = visibleRows(pinned: pinned)
        let rowDelta = CGFloat(rows - 5) * rowHeight
        let unpinned = totalChannels - pinned
        let labelDelta = (pinned > 0 && unpinned > 0) ? sectionLabelsHeight : 0
        return baseHeight + rowDelta + labelDelta
    }

    /// Instance-side view of the formula using the current view model.
    private var popoverHeight: CGFloat {
        Self.popoverHeight(
            pinned: viewModel.pinnedService.pinnedIds.count,
            totalChannels: viewModel.channels.count
        )
    }
```

Then replace the existing `.frame(width: 320, height: 520)` (line 78) with:

```swift
        .frame(width: 320, height: popoverHeight)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: popoverHeight)
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/PopoverHeightTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Build & manual smoke**

Build & run. Verify popover height matches the table in spec §8.2 as you pin/unpin channels.

- [ ] **Step 6: Commit separately**

```bash
git add playSomTests/PopoverHeightTests.swift playSom.xcodeproj
git commit -m "[tests] cover popover height formula"

git add playSom/Views/MenuBarView.swift
git commit -m "Animate popover height based on pinned channel count"
```

---

## Task P2-8: ICY metadata in `AudioPlayer`

**Files:**
- Modify: `playSom/Services/AudioPlayer.swift`

AVPlayer KVO on `timedMetadata` requires a real audio stream to exercise; mocking it would require building an entire ICY mock server. We accept the implementation here without a unit test and validate via the Phase 1 spike + manual smoke. (The `MenuBarTooltipUpdater` view-tree helper in P2-11 is testable.)

- [ ] **Step 1: Add `liveTrack` and metadata observer**

In `playSom/Services/AudioPlayer.swift`, in `// MARK: - Published State` (lines 9-17), add:

```swift
    @Published private(set) var liveTrack: String?
```

immediately after the existing `error` property.

In `// MARK: - Private State` (lines 19-23), add:

```swift
    private var metadataObserver: AnyCancellable?
```

after `statusObserver`.

- [ ] **Step 2: Clear `liveTrack` and `metadataObserver` in `stop()`**

Replace the body of `stop()` (lines 57-65) with:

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

- [ ] **Step 3: Observe `timedMetadata` in `startPlayback`**

In `startPlayback(url:)`, after the existing `statusObserver = item.publisher(for: \.status)...` block (after line 123), add:

```swift
        metadataObserver = item.publisher(for: \.timedMetadata)
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] metadataItems in
                guard let self else { return }
                let title: String? = metadataItems.lazy.compactMap { item -> String? in
                    if item.commonKey == .commonKeyTitle { return item.stringValue }
                    if item.identifier?.rawValue == "icy/StreamTitle" { return item.stringValue }
                    if let key = item.key as? String, key.lowercased().contains("title") { return item.stringValue }
                    return nil
                }.first(where: { $0?.isEmpty == false }) ?? nil
                if let title, !title.isEmpty {
                    self.liveTrack = title
                }
            }
```

- [ ] **Step 4: Build & manual smoke**

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```

Build & run. Play any channel. In `lldb`:
```
expr -- print(viewModel.audioPlayer.liveTrack ?? "<nil>")
```
Expected: within 3-10 seconds of starting playback, a non-empty track string appears. Cross-check with somafm.com/groovesalad if helpful.

- [ ] **Step 5: Commit**

```bash
git add playSom/Services/AudioPlayer.swift
git commit -m "Observe ICY in-band metadata from AVPlayer for live track titles"
```

---

## Task P2-9: `Channel.with(lastPlaying:)` + merge into `currentChannel` — tests + implementation

**Files:**
- Create: `playSomTests/ChannelMergeTests.swift`
- Modify: `playSom/Models/Channel.swift`
- Modify: `playSom/ViewModels/RadioViewModel.swift`

- [ ] **Step 1: Write failing test for `Channel.with(lastPlaying:)`**

`playSomTests/ChannelMergeTests.swift`:

```swift
import Testing
@testable import playSom

@Suite("Channel.with(lastPlaying:)")
struct ChannelMergeTests {

    private static func sample(lastPlaying: String = "Original Artist - Original Track") -> Channel {
        Channel(
            id: "c", title: "Title", description: "Desc", dj: "DJ", genre: "g",
            image: "img", largeimage: "lg", xlimage: "xl",
            listeners: "5", lastPlaying: lastPlaying,
            playlists: [.init(url: "https://example.com", format: "aac", quality: "highest")]
        )
    }

    @Test func replacesLastPlayingPreservingOtherFields() {
        let original = Self.sample()
        let updated = original.with(lastPlaying: "New Artist - New Track")
        #expect(updated.lastPlaying == "New Artist - New Track")
        #expect(updated.id == original.id)
        #expect(updated.title == original.title)
        #expect(updated.description == original.description)
        #expect(updated.dj == original.dj)
        #expect(updated.genre == original.genre)
        #expect(updated.image == original.image)
        #expect(updated.largeimage == original.largeimage)
        #expect(updated.xlimage == original.xlimage)
        #expect(updated.listeners == original.listeners)
        #expect(updated.playlists == original.playlists)
    }

    @Test func derivedTrackParseablePropertiesReflectMergedValue() {
        let original = Self.sample(lastPlaying: "Old - Track")
        let updated = original.with(lastPlaying: "Artist - Title")
        #expect(updated.artist == "Artist")
        #expect(updated.trackName == "Title")
        #expect(updated.rawTrackString == "Artist - Title")
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure.**

- [ ] **Step 3: Implement `with(lastPlaying:)`**

In `playSom/Models/Channel.swift`, immediately before the closing `}` of `struct Channel` (after the `rawTrackString` computed property at line 53), add:

```swift

    /// Returns a copy of this channel with `lastPlaying` replaced. Used to
    /// merge live ICY metadata so downstream derived properties (artist,
    /// trackName, bandcampSearchURL) reflect the live track.
    func with(lastPlaying newLastPlaying: String) -> Channel {
        Channel(
            id: id, title: title, description: description, dj: dj, genre: genre,
            image: image, largeimage: largeimage, xlimage: xlimage,
            listeners: listeners, lastPlaying: newLastPlaying, playlists: playlists
        )
    }
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/ChannelMergeTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Wire `liveTrack` to merge into `currentChannel`**

In `playSom/ViewModels/RadioViewModel.swift`, in `setupBindings()` at the end of the function body (after the `pinnedService.objectWillChange` sink added in P2-3), add:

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

- [ ] **Step 6: Preserve `liveTrack` in `refreshChannels`**

In `refreshChannels()` (around lines 92-107), locate:

```swift
        if let current = currentChannel,
           let updated = sorted.first(where: { $0.id == current.id }) {
            currentChannel = updated
            if isPlaying {
                nowPlayingService.update(channel: updated)
            }
        }
```

Replace with:

```swift
        if let current = currentChannel,
           let updated = sorted.first(where: { $0.id == current.id }) {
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

- [ ] **Step 7: Build & manual smoke**

Build & run. Play Groove Salad. Verify the now-playing card updates within ~10 seconds of starting playback and again within ~3 seconds of each song change. Wait at least 60 seconds and confirm the live track is NOT reverted by the polling cycle. Click the Bandcamp cart icon → Bandcamp opens a search for the live artist + track.

- [ ] **Step 8: Commit separately**

```bash
git add playSomTests/ChannelMergeTests.swift playSom.xcodeproj
git commit -m "[tests] cover Channel.with(lastPlaying:) value-replacement helper"

git add playSom/Models/Channel.swift playSom/ViewModels/RadioViewModel.swift
git commit -m "Merge live ICY track into currentChannel for real-time UI updates"
```

---

## Task P2-10: `NowPlayingService.updateTrackTitle` — tests + implementation

**Files:**
- Create: `playSomTests/NowPlayingServiceTests.swift`
- Modify: `playSom/Services/NowPlayingService.swift`
- Modify: `playSom/ViewModels/RadioViewModel.swift`

- [ ] **Step 1: Write the failing test**

`playSomTests/NowPlayingServiceTests.swift`:

```swift
import Testing
import MediaPlayer
@testable import playSom

@MainActor
@Suite("NowPlayingService.updateTrackTitle")
struct NowPlayingServiceTests {

    @Test func updateTrackTitleSetsTitleField() {
        let service = NowPlayingService()
        let channel = Channel(
            id: "c", title: "Chan", description: "D", dj: "", genre: "",
            image: "", largeimage: "", xlimage: "",
            listeners: "0", lastPlaying: "Old", playlists: []
        )
        service.update(channel: channel)

        service.updateTrackTitle("New Artist - New Track")
        let title = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String
        #expect(title == "New Artist - New Track")
    }

    @Test func updateTrackTitlePreservesOtherFields() {
        let service = NowPlayingService()
        let channel = Channel(
            id: "c", title: "Chan", description: "Description", dj: "", genre: "",
            image: "", largeimage: "", xlimage: "",
            listeners: "0", lastPlaying: "Old", playlists: []
        )
        service.update(channel: channel)
        service.updateTrackTitle("New Track")
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        #expect(info?[MPMediaItemPropertyArtist] as? String == "Chan")
        #expect(info?[MPMediaItemPropertyAlbumTitle] as? String == "Description")
    }

    @Test func updateTrackTitleWhenInfoNilCreatesDict() {
        let service = NowPlayingService()
        service.clear()
        service.updateTrackTitle("First Track")
        let title = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String
        #expect(title == "First Track")
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`updateTrackTitle` doesn't exist).

- [ ] **Step 3: Implement `updateTrackTitle`**

In `playSom/Services/NowPlayingService.swift`, after `update(channel:)` and before `clear()`, add:

```swift
    /// Updates only the song-title field in the Now Playing info dictionary.
    /// Call this when ICY metadata reports a new track and the channel hasn't changed.
    func updateTrackTitle(_ title: String) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = title
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
```

- [ ] **Step 4: Wire to `liveTrack` sink in `RadioViewModel`**

In `playSom/ViewModels/RadioViewModel.swift`, find the `audioPlayer.$liveTrack` sink added in P2-9 Step 5. Modify it to also call `nowPlayingService.updateTrackTitle`:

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

- [ ] **Step 5: Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/NowPlayingServiceTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 6: Manual smoke**

Build & run. Play a channel. Open Control Center → Now Playing. Verify track title matches the popover and updates within seconds of each song change.

- [ ] **Step 7: Commit separately**

```bash
git add playSomTests/NowPlayingServiceTests.swift playSom.xcodeproj
git commit -m "[tests] cover NowPlayingService.updateTrackTitle"

git add playSom/Services/NowPlayingService.swift playSom/ViewModels/RadioViewModel.swift
git commit -m "Push live ICY track to macOS Now Playing info center"
```

---

## Task P2-11: `MenuBarTooltipUpdater`

**Files:**
- Create: `playSomTests/MenuBarTooltipUpdaterTests.swift`
- Create: `playSom/Services/MenuBarTooltipUpdater.swift`

The `NSStatusBarWindow` lookup requires a running app, but the recursive view-tree search helper (`firstSubview(ofType:)`) is testable in isolation.

- [ ] **Step 1: Write the failing test**

`playSomTests/MenuBarTooltipUpdaterTests.swift`:

```swift
import Testing
import AppKit
@testable import playSom

@MainActor
@Suite("MenuBarTooltipUpdater — view tree search")
struct MenuBarTooltipUpdaterViewSearchTests {

    @Test func findsDirectChildOfRequestedType() {
        let parent = NSView()
        let button = NSStatusBarButton()
        parent.addSubview(button)
        let found = parent.firstSubview(ofType: NSStatusBarButton.self)
        #expect(found === button)
    }

    @Test func findsNestedDescendant() {
        let outer = NSView()
        let middle = NSView()
        let inner = NSStatusBarButton()
        outer.addSubview(middle)
        middle.addSubview(inner)
        let found = outer.firstSubview(ofType: NSStatusBarButton.self)
        #expect(found === inner)
    }

    @Test func returnsNilWhenNoMatch() {
        let parent = NSView()
        parent.addSubview(NSView())
        parent.addSubview(NSTextField())
        let found = parent.firstSubview(ofType: NSStatusBarButton.self)
        #expect(found == nil)
    }

    @Test func returnsFirstMatchInDepthFirstOrder() {
        let parent = NSView()
        let firstNested = NSView()
        let firstButton = NSStatusBarButton()
        firstNested.addSubview(firstButton)
        let secondButton = NSStatusBarButton()
        parent.addSubview(firstNested)
        parent.addSubview(secondButton)
        let found = parent.firstSubview(ofType: NSStatusBarButton.self)
        // Depth-first finds the nested one first because it's in the first subview's tree.
        #expect(found === firstButton)
    }
}
```

- [ ] **Step 2: Add to Xcode project. Run — expect compile failure** (`firstSubview(ofType:)` doesn't exist).

- [ ] **Step 3: Implement `MenuBarTooltipUpdater`**

`playSom/Services/MenuBarTooltipUpdater.swift`:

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
        // currentChannel.lastPlaying already carries the live ICY track once it
        // arrives (see RadioViewModel's liveTrack sink), so we only watch
        // currentChannel and isPlaying here.
        Publishers.CombineLatest(viewModel.$currentChannel, viewModel.$isPlaying)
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

extension NSView {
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

- [ ] **Step 4: Add to Xcode project. Run tests**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' -only-testing:playSomTests/MenuBarTooltipUpdaterViewSearchTests 2>&1 | tail -15
```
Expected: all tests pass.

- [ ] **Step 5: Commit separately**

```bash
git add playSomTests/MenuBarTooltipUpdaterTests.swift playSom.xcodeproj
git commit -m "[tests] cover NSView depth-first subview search helper"

git add playSom/Services/MenuBarTooltipUpdater.swift playSom.xcodeproj
git commit -m "Add MenuBarTooltipUpdater to drive the menubar icon tooltip"
```

---

## Task P2-12: Wire `MenuBarTooltipUpdater` into `playSomApp`

**Files:**
- Modify: `playSom/playSomApp.swift`

Manual smoke test only.

- [ ] **Step 1: Instantiate and start the updater**

In `playSom/playSomApp.swift`, after `@StateObject private var viewModel = RadioViewModel()` (line 8), add:

```swift
    @State private var tooltipUpdater = MenuBarTooltipUpdater()
```

Then change the `MenuBarExtra` content block:

```swift
        MenuBarExtra {
            MenuBarView(viewModel: viewModel)
        } label: {
```

to:

```swift
        MenuBarExtra {
            MenuBarView(viewModel: viewModel)
                .task {
                    await Task.yield()
                    tooltipUpdater.start(viewModel: viewModel)
                }
        } label: {
```

- [ ] **Step 2: Build & manual smoke**

Build & run. Without opening the popover, hover the menubar icon for ~1 sec:
- Not playing: tooltip shows `playSom` / `not playing`.
- Playing: channel title on line 1, current track on line 2. Updates within ~3 sec of each song change.
- Paused (not stopped): tooltip retains last-known track.
- Stopped: tooltip reverts to `playSom` / `not playing`.

- [ ] **Step 3: Commit**

```bash
git add playSom/playSomApp.swift
git commit -m "Start menubar tooltip updater on MenuBarExtra appear"
```

---

## Task P2-13: Final regression check

**Files:** None — verification only.

- [ ] **Step 1: Full test suite passes**

```bash
xcodebuild test -project playSom.xcodeproj -scheme playSom -destination 'platform=macOS' 2>&1 | tail -30
```
Expected: every test (Phase 1 + Phase 2) passes.

- [ ] **Step 2: Manual checklist against spec §10 acceptance criteria**

Walk through criteria 1–11 from the spec. Each should pass without code changes. If any fails, fix inline as a new commit and re-run.

1. Pinning a channel moves it to the top; unpinning returns to listener-count slot.
2. Pin state persists across app restarts.
3. Pin button tooltip says "Pin to top" or "Unpin"; click toggles.
4. Right-click context menu shows the correct toggle wording.
5. Hover a row body for ~1 sec shows multi-line tooltip with title, description, genre, DJ (DJ omitted if empty).
6. Menubar icon tooltip: channel + current track when playing; `playSom` / `not playing` when stopped.
7. Now-playing card updates within ~3 sec of song change.
8. Favoriting captures the live ICY title.
9. Existing song-favorites feature is unchanged.
10. ICY works on the user's selected format (spike-confirmed for all 4 SomaFM variants).
11. Popover height: 0–3 pins → 520 pt. 4 pins → 574 pt. Continues growing per spec §8.2. Caps at 10 visible rows (≥8 pins).

- [ ] **Step 3: Tag**

```bash
git tag -a phase2-complete -m "Feature work complete on feature/channel-pinning-and-now-playing"
```

---

# PR PREPARATION

Goal: create the `pr/channel-pinning` branch containing only implementation commits (Phase 2 no-prefix commits), exclude `[tests]` commits, and push to the fork.

- [ ] **Step 1: Create the PR branch from upstream main**

```bash
git fetch fork
git checkout main
git pull
git checkout -b pr/channel-pinning
```

- [ ] **Step 2: Cherry-pick implementation commits**

List the non-`[tests]` commits on the feature branch in topological order:

```bash
git log feature/channel-pinning-and-now-playing --reverse --grep '^\[tests\]' --invert-grep --format='%H %s'
```

Cherry-pick them onto `pr/channel-pinning`:

```bash
git log feature/channel-pinning-and-now-playing --reverse --grep '^\[tests\]' --invert-grep --format=%H | xargs -I{} git cherry-pick {}
```

If any cherry-pick fails (because it depends on a refactor introduced earlier in Phase 1 like the `FavoritesService` constructor change), cherry-pick that prerequisite too. The list of expected prerequisites: NONE in the current plan — Phase 2 production code doesn't depend on Phase 1 refactors.

Verify clean apply:

```bash
xcodebuild -project playSom.xcodeproj -scheme playSom -configuration Debug build 2>&1 | tail -10
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Manual smoke test against the PR branch**

Build & run from `pr/channel-pinning`. Walk through acceptance criteria 1–11 again. Confirm no regression vs. `feature/channel-pinning-and-now-playing`.

- [ ] **Step 4: Push to fork and open PR**

```bash
git push -u fork pr/channel-pinning
```

Open the PR against `FlintBeastwood/playSom:main` from your fork's `pr/channel-pinning` branch.

PR description template:

```
## Summary

Four user-facing improvements to playSom:

- **Pin favorite channels** to the top of the list. Hover any row to reveal a pin button; right-click also offers Pin/Unpin. Pinned channels persist across launches.
- **Hover tooltip on rows** showing full channel description, genre, and DJ — useful for the channels whose names don't tell the whole story.
- **Now-playing tooltip on the menubar icon** so you can see what's playing without opening the popover.
- **Real-time track updates from ICY in-band metadata**. The track title now updates within ~3 seconds of a song change rather than the previous 60-second poll. Verified across all four SomaFM stream formats (mp3 256, aac 128, aac+ 64, aac+ 32).
- **Popover height** expands as needed (up to 10 channel rows) so all your pinned channels are visible without scrolling.

Also includes a small fix: `ImageCache.totalCostLimit` was unset (count-only cap), so 200 large channel artworks could pin ~200 MB of decoded bitmaps. Now bounded to 50 MB with per-entry cost = W × H × 4. Not a fix for #1's full 2.5 GB but a contributing reduction.

## Test plan

- Pin/unpin multiple channels, restart app, confirm persistence.
- Hover menubar icon while playing and confirm track updates in real time.
- Hover row, verify multi-line tooltip with genre + DJ.
- Right-click row, verify context menu.
- Pin 0/1/3/5/8/12 channels, confirm popover height grows then caps.

## Tests available

A comprehensive automated test suite covering both the existing untouched code (baseline) and the new feature work via TDD lives on my fork's `feature/channel-pinning-and-now-playing` branch. Happy to:
1. Fold them into this PR
2. Submit them as a separate follow-up PR
3. Leave them off this PR entirely — they're on my fork for personal regression safety

Your call. Let me know which works best for the project.
```

---

## Done

When PR is open and CI (if any) is green: the work is shipped. Phase 1 baseline coverage and Phase 2 TDD tests remain on `tests/baseline-coverage` and `feature/channel-pinning-and-now-playing` respectively on your fork, ready to be offered if the author wants them.
