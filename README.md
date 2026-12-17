# Movie Roulette Tuesday

iOS companion for [Movie Roulette Tuesday: The Podcast](https://podcasts.apple.com/us/podcast/movie-roulette-tuesday-the-podcast/id1666123849) — spin the wheel, browse every episode and film, track your spins and ratings on device, and vote in anonymous listener polls. This branch also has the Apple TV app.

**Current release:** [iPhone and iPad 1.2 (22)](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.2) (approved 5 December 2026) and [Apple TV 1.2 (18)](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.2-tvos) (live 4 December 2026). Apple TV ships from [`feature/tvos`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/tree/feature/tvos) and is tagged separately as [v1.2-tvos](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.2-tvos). See [CHANGELOG.md](CHANGELOG.md) for what landed in 1.2.

Unzip, open `MovieRouletteTuesday.xcodeproj`, select an iPhone simulator, Run. For Apple TV, choose the `MovieRouletteTuesdayTV` scheme.

## One-time Xcode / CloudKit setup

The project uses automatic signing. To build under your own Apple Developer team, change the Team once:

1. **Signing Team.** Project → Signing & Capabilities → pick your Team for **MovieRouletteTuesday**, **MovieRouletteTuesdayWidgetExtension**, **MovieRouletteTuesdayTV**, and **MovieRouletteTuesdayTopShelf**. The App Group `group.com.movieroulettetuesday.app` is already in those entitlements; Xcode registers it for your team. Until that's done the iOS widget still works but only shows Spin of the Day, and Apple TV Top Shelf stays on the static brand image.
2. **iCloud container.** The app target already has the CloudKit entitlements (`iCloud.com.movieroulettetuesday.app`). If Xcode asks you to enable the iCloud container under Signing & Capabilities → iCloud → CloudKit, accept. The widget does **not** need iCloud.
3. **CloudKit schema (before App Store).** Open [CloudKit Console](https://icloud.developer.apple.com) → your team → container `iCloud.com.movieroulettetuesday.app` → Development → Schema → **Import** `CloudKit/MovieRouletteTuesday.ckdb` (or create record types `PollVote` and `ListenerRating` by hand; mark `pollId` and `movieId` **Queryable**). Then **Deploy Schema Changes → Promote to Production**. Until the schema exists the app still runs — polls and listener ratings simply show empty / “couldn't load”. Details in `CloudKit/SCHEMA.md`.

## Privacy

This app collects no personal data. No accounts, no analytics, no third-party SDKs, zero hosting cost.

- **On device only:** spin history, your ratings, watchlist, settings, “last viewed Episodes” timestamp, and your For You taste (including Not for Me). Letterboxd import, on iPhone and iPad, reads your export on the device and never sends it.
- **Anonymous iCloud (optional):** poll votes, listener star ratings and in-app movie suggestions go to the CloudKit **public** database. Records store only a poll/movie id and an option or star count (a suggestion stores the title, optional category and note, and an optional credit name you type). Your iCloud user record ID is hashed into the record name so re-voting overwrites instead of duplicating — it is never written to a field. Reading results does not require iCloud sign-in; writing does (you'll see “Sign in to iCloud in Settings to vote”).
- **Public reads only (no user data sent):** the RSS feed (Episodes tab and the optional new-episode check), Apple's iTunes Lookup API (`itunes.apple.com/lookup?id=1666123849&entity=podcastEpisode`, to link the exact Apple Podcasts episode; only the show's public ID is sent; cached in Caches), the Listen / Follow the Show links, which open in the other app or the browser, and TMDB (`image.tmdb.org`) for movie posters and streaming-service logos (only your IP is visible, as with any web request). Credits & About includes the required notice: this product uses the TMDB API but is not endorsed or certified by TMDB.
- **New-episode alert (off by default):** a `BGAppRefreshTask` re-reads the public RSS feed and posts a *local* notification. No push server, no device token. Notification permission is requested only when you turn it on; the "last seen" marker stays in UserDefaults.
- **Apple TV Top Shelf:** the extension re-reads that same public RSS feed when its cached episode is older than six hours, so the shelf can show the latest episode before the app is opened. No user data is sent.
- **Suggest a movie:** one sheet. **Send** saves an anonymous `Suggestion` record to the CloudKit public database (create-only; needs iCloud). **Send by email instead** builds an email in Mail (or your mail app via `mailto:`) to theMrtPodcast@gmail.com; the app never sends it, you do. No mail app? It copies the address.
- **Siri / Shortcuts:** Siri phrases and Shortcuts actions run in the app process. A Siri spin writes only to the on-device spin history. There is no Spotlight index on Apple TV.

## Features

- **Roulette** — tap the glowing hub (or anywhere on the wheel) to spin; VoiceOver Magic Tap spins too. A short opening animation plays on cold launch only (tap to skip; Reduce Motion crossfades; deep links/widget taps skip it). 10 categories and the real episode-by-episode movie list (`movies.json` with Buzzsprout guids; the copy on GitHub `main` is fetched at launch and on pull-to-refresh, validated, and cached, with the bundled copy as fallback; see [CATALOG.md](CATALOG.md)). The 1.2 release ships 186 movies. Spin sound is a real recorded wheel spin (`wheel-spin.m4a`, played once per spin off the main thread); the wheel's motion is timed to the clip so each click lands as a slice passes the pointer and the wheel stops on the final thunk; haptics on each crossing. Outcomes stay uniformly random. Rare outcomes (always on, ~1% Re-spin forced!, ~1% Infamous jackpot: a random catalog movie weighted toward low listener ratings, see `InfamousSelection`). Shareable branded result card that names the episode that covered the movie and links its public page. Settings gear for Appearance / Spin sound / Haptics / New-episode alert / My services / Auto-share ratings + the privacy note. Only the hub's ■ stops a spin early. Spin and Stop are easier to tap on smaller wheels (hit area at least 44 pt; the hub looks the same). The result sheet scrolls only when the content does not fit.
- **Pick for Me** — on the Roulette tab, Pick for Me chooses one movie you haven't watched, favoring your watchlist and your services, and tells you why. It's on purpose, not random. It needs Apple Intelligence; the button is hidden when Apple Intelligence isn't available or is turned off.
- **Episodes** — live Buzzsprout RSS (`https://rss.buzzsprout.com/2117292.rss`). Search by title, year, or episode number (like S4E39). Tab badge for episodes published since you last viewed the tab (never badges the whole back catalog on first launch). Per-episode anonymous listener poll (Good/Bad, Recommend, or Who won the argument? with Rachael / Karl / Matt). Optional overrides in bundled `polls.json`. Episode **Listen** card (Apple Podcasts exact episode via GUID lookup with show fallback, Spotify episode search, Overcast show, Buzzsprout episode).
- **Movies** — search, sort, and filter by title, year, episode, genre, or streaming service, plus category, watchlist, watched, rated by me, and haven't spun yet. Per-movie Your Take (1–5 stars + Want to Watch / Watched) and anonymous Listener Rating. Marking an unrated movie watched asks how it was. Movie and episode pages show an If You Like This row. Where to Watch lists your services first, with badges for free, subscription, and rent or buy, and no prices. **Suggest a movie** from the Movies tab or Settings.
- **For You** — on the Movies tab, your top 10 with the first reason under each poster, then Because You Liked X. Long-press a poster for Watchlist, Mark Watched, Not for Me (with Undo), or Why This?. See All opens New to Me and Rewatch Favorites (movies you've watched and rated 4 stars or more, including onboarding picks you've rated that highly). Worked out on your device; nothing is sent.
- **Onboarding and Personalization** — new users see a welcome once (Spin the Wheel, or Personalize in 30 Seconds: pick 3 movies you love, then where you watch). Skip is always there. Settings › Personalization: turn personalization off, choose My Services, review Not for Me, or Reset My Taste (ratings stay). On iPhone and iPad, Import from Letterboxd reads the export ZIP or CSV on the device, adds only movies on the show, and never changes what you already set.
- **Search** — search Movies and Episodes by title, year, episode (like S4E39), genre or streaming service. With Apple Intelligence, type a question like "free 80s horror I haven't watched" and it becomes filter chips you can remove.
- **Siri, Shortcuts, and Spotlight** — ask Siri to spin the wheel and the app opens on the result. You can also find a movie, open the latest episode, check your watchlist, or see where a movie is streaming. Movies and episodes show up in Spotlight. House Rules explain Spin and Pick for Me, search, and every Siri phrase. In the Shortcuts app you can also add a Find Episode action (no Siri phrase).
- **Stats** — this-device spin overview + Your Ratings (count, average, top-rated by you; you-vs-hosts only where `hostRating` exists).
- **Widget** — Spin of the Day (+ latest episode / last spin once the App Group is signed). iPhone and iPad only; Apple TV has no widget.
- **Apple TV Search** — a Search tab finds movies and episodes by title, year, episode (like S4E39), genre or streaming service. The Movies tab keeps its filters and sort.
- **Apple TV Siri** — ask Siri to spin the wheel, and the app opens on the result. You can also ask Siri to open or find a movie, open the latest episode, check your watchlist, or see where a movie is streaming. Ask Siri "Pick a movie for me in Movie Roulette Tuesday" or "What should I watch in Movie Roulette Tuesday?" and it offers to spin the wheel instead, since picks aren't available on Apple TV. It never spins on its own. There is no in-app Pick for Me button, and no natural-language search, on Apple TV.
- **Apple TV Top Shelf** — latest episode. Select opens `mrt://episode/<guid>` in the TV app. The static shelf and layered app icon are the final brand art from approved mockup 14 (teal gradient, peach film reel, pointer highlight). See [MovieRouletteTuesdayTopShelf/TOPSHELF.md](MovieRouletteTuesdayTopShelf/TOPSHELF.md).

## Project layout

- `MovieRouletteTuesday/` — app (SwiftUI, iOS 17+, no third-party deps). Shared code lives in the local package `MRTKit/`: `MRTCore` (pure logic, Foundation only, also compiles on Linux for unit tests) and `MRTShared` (stores, wheel drawing, spin audio and the Roulette view model, shared with the tvOS app).
- `MovieRouletteTuesdayWidget/` — WidgetKit extension (App Group).
- `MovieRouletteTuesdayTV/` — Apple TV app (tvOS 17+, scheme `MovieRouletteTuesdayTV`): Roulette, Episodes, Movies, Search, Stats, Settings. Writes the latest episode into the App Group for Top Shelf.
- `MovieRouletteTuesdayTopShelf/` — tvOS Top Shelf extension (`com.movieroulettetuesday.app.topshelf`). Dynamic latest-episode banner; static shelf images in the TV asset catalog are the brand-art fallback.
- `MovieRouletteTuesdayTests/` — XCTest (imports `MRTCore` / `MRTShared`).
- `CloudKit/` — `.ckdb` schema + `SCHEMA.md`.
- Project files: add new source files through Xcode (File → New / Add Files) so they join the right targets (app, widget, tests).

## Simulate without iCloud

Scheme → Run → Arguments → add `-MRTMockCommunity`. Uses an in-memory community store (also what SwiftUI previews use).

## Replacing an existing copy with a new zip
Quit Xcode, replace the whole folder, reopen, then **Product ▸ Clean Build Folder** (⇧⌘K) once before building.
New zips are stamped with their build time so Xcode notices the changes, but a clean build is the safest way to avoid stale objects in DerivedData.
