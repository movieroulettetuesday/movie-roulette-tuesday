# Changelog

All notable changes to Movie Roulette Tuesday are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
iPhone and iPad ship from `main`. Apple TV ships from `feature/tvos` and is tagged separately (`v1.0-tvos`, `v1.0.2-tvos`, `v1.1-tvos`, `v1.1.1-tvos`, `v1.2-tvos`, `v1.3-tvos`); iPhone and iPad tags are `v1.0.2`, `v1.1`, `v1.1.1`, `v1.2`, `v1.3` and so on.

## [Unreleased]

- Light-mode brand teal and peach are slightly darker so small text meets WCAG 4.5:1 on the light backgrounds. Dark-mode values are unchanged.
- iPad Stats no longer leaves a gap beside empty chart cards, For You titles wrap to two lines, Roulette labels with a space wrap onto two full-size lines while one-word labels stay on one line, and Episodes rows open the episode when tapped outside Play.
- iPhone and iPad community polls, listener ratings, and suggestions now use the show’s server instead of iCloud. Settings can delete this install’s community data.
- In-app Listener Mail (“Write to the Show”) on iPhone and iPad: optional subject, a message up to 2,000 characters, and an optional credit name, posted to the show’s server.
- The iOS 26/27 docked episode mini-player sits centered in the tab accessory glass with artwork, title and time, Play/Pause, and Close. Skip ±15 and the scrubber are in the full player sheet.
- Episode playback speed (1×, 1.25×, 1.5×, 2×) in the full Now Playing sheet, remembered across launches. Per-episode resume position is saved and restored; finished episodes start again from 0:00.
- Movie pages include a Play Episode button that starts or toggles the in-app player for that film’s episode.
- The iPhone and iPad Stats tab now opens with KPI tiles (total spins, show movies watched with a progress ring, your average rating, and watchlist), Swift Charts for category mix, rating spread, and decades, poster rows that open the movie page, The Show by the Numbers (including dinner facts and listener favorites), You vs. Listeners, and a shareable MRT Stats card. The tab stays available with zero spins or ratings.

## [1.3] - 2026-12-31

Apple TV, marketing version 1.3, build 20, live 2026-12-31 (from 5:14 PM ET), tip `3ee67cce` on `release/tvos-1.3-b20` (version bump on top of `fed8cd0f`), tag [`v1.3-tvos`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.3-tvos). iPhone and iPad, marketing version 1.3, build 24, live 2026-12-31 (from 5:14 PM ET), tip `b56ee88a` on `release/1.3-b24` (version bump on top of `d83e1a8e`), tag [`v1.3`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.3).

### iPhone and iPad (build 24)

#### Added

- A new walnut-and-brass wheel with a ball that drops into the winning pocket, with its own ball-drop sound. It appears starting Jan 2, 2027, after the holiday theme ends Jan 1.
- Spin options on the Roulette tab: turn on Spin for me to land on categories you like, add Include rewatches (your 4- and 5-star movies), or choose Only my services. A classic spin stays the default and stays fair. Spin for me results are marked Picked for you.
- Add a Spin control to Control Center that opens the app and spins the wheel.
- Spin of the Day widgets get the new wheel, including the Lock Screen widget.
- Share a spin as a picture card with the new wheel. The card follows light or dark mode.
- If You Like This now also shows films the show hasn't covered yet, marked "Not on the show yet". Tap one to see it, or tap Suggest it to suggest it to the show.
- Movie pages get a Synopsis, with tags you can tap to see other movies with the same tag. Episode pages show the synopsis and tags under Movie Discussed. Search also matches tags.
- Episode pages get What We Had for Dinner: the main, sides and dessert from that episode, when we have them.
- Optional Where to Watch alert in Settings > Notifications: get a heads-up when a movie on your watchlist starts streaming on one of your services, at most once a week.
- The movie catalog, synopsis and tags, dinner details, and polls refresh from read-only JSON files on GitHub, with the bundled copies as an offline fallback.

#### Changed

- The built-in movie list is up to date (188 movies).

#### Fixed

- Tapping a movie under If You Like This could open an incomplete page.
- The Spin of the Day widget could render blank or show stale data.

### Apple TV (build 20)

#### Added

- A new walnut-and-brass wheel with a ball that drops into the winning pocket, with its own ball-drop sound. It appears starting Jan 2, 2027, after the holiday theme ends Jan 1.
- Spin options on the Roulette tab: turn on Spin for me to land on categories you like, add Include rewatches (your 4- and 5-star movies), or choose Only my services. A classic spin stays the default and stays fair. Spin for me results are marked Picked for you.
- If You Like This now also shows films the show hasn't covered yet, marked "Not on the show yet".
- Movie pages get a Synopsis, with tags. Select a tag to see other movies with the same tag. Episode pages show the synopsis and tags under Movie Discussed. Search also matches tags.
- Episode pages get What We Had for Dinner: the main, sides and dessert from that episode, when we have them.
- The movie catalog, synopsis and tags, dinner details, and polls refresh from read-only JSON files on GitHub, with the bundled copies as an offline fallback.

#### Changed

- The built-in movie list is up to date (188 movies).

#### Fixed

- Tapping a movie under If You Like This could open an incomplete page.

## [1.2] - 2026-12-05

Apple TV, marketing version 1.2, build 18, live 2026-12-04 (from 3:23 PM ET), tip `3b829255` on `release/tvos-1.2-b18` (version bump on top of `96b797f5`), tag [`v1.2-tvos`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.2-tvos). iPhone and iPad, marketing version 1.2, build 22, approved 2026-12-05, tip `cae687db` on `release/1.2-b22` (version bump on top of `e69bbb59`), tag [`v1.2`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.2).

### iPhone and iPad (build 22)

#### Added

- On-device taste model (the model behind For You, Because You Liked, If You Like This, Not for Me, Reset My Taste, Letterboxd import, and Where to Watch rows with badges and no prices). It matches the shared reference with Android: all 140 shared cases pass (ranking 32, related 36, Spin for me 21, episodes 5, rows and reminders 17, reset 2, Letterboxd 2, offers 9, "why" line 16). Nothing leaves the device.
- Design base: the shared style spec's colors (light and dark), spacing, corner radii and type ramp as code, glass buttons on iOS 26, and the poster and provider fallback tiles (category color plus the title's initial).
- For You on the Movies tab: your top 10 with the first reason under each poster, then Because You Liked X. Long-press a poster for Watchlist, Not for Me (with Undo) or Why This?. Spins you keep (not re-spun) count toward your taste; worked out on your device, nothing is sent.
- Settings › Personalization: Personalize for Me (off shows the show’s own order), My Services, the Not for Me list with Show Again, and Reset My Taste with a confirm (ratings stay). Long-press a For You poster for Mark Watched too; Not for Me shows a 4-second Undo toast.
- Onboarding: new users see a welcome once on first launch (Spin the Wheel, or Personalize in 30 Seconds: pick 3 movies you love, then where you watch). Existing users are never interrupted; a dismissible Personalize for Me card on Movies opens the same two steps. Skip is always there.
- Catalog update: real TMDB posters for 185 of 186 movies (SCARLET WARNING 666 is not on TMDB, so it and any failed load use the fallback tile), precomputed "films like this" for 58 movies (TMDB recommendations refreshed 2026-12-02) (the overlap-only rule still covers every movie), and a hand-kept map of official provider pages (no tracking) for Where to Watch. All new fields are optional; older catalogs still load. Built by `tools/catalog-build/enrich-1.2.py` (TMDB token from the environment only). Credits & About includes the required TMDB notice: this product uses the TMDB API but is not endorsed or certified by TMDB.
- Catalog fixes: Talk To Me now matches the right TMDB film (1008042, it was matched to an unrelated film), and Flight of the Navigator has its TMDB match (10122); both get posters and US Where to Watch data.
- Where to Watch badges: rows now go On Your Services, Free, Stream, then Rent or Buy, one tile per brand, with Your Service / Free with Ads / Rent or Buy badges (hidden when the data has no date; an as-of date when it is over 30 days old). Your services and Free rows open the provider (Watch on X: the app, else the web); Stream rows (subscriptions you don't have) link only the provider's official offer page; Rent or Buy has no link. No prices.
- Share with episode: sharing a spin now names the episode that covered the movie and links its public page (tracking parameters removed).
- Data nits (shared with Android): one tile per brand in each Where to Watch row (one Prime tile), no double spaces in episode labels or provider names, and "Tap to spin" only until your first spin (after that the wheel shows where it last landed).
- Rate after watching: marking an unrated movie watched asks how it was (a short sheet from For You, an inline line on the movie page). Ratings stay on this device and tune For You.
- Rewatch Favorites (parity with Android): See All on the For You header opens the full For You page with New to Me (up to 40 picks) and Rewatch Favorites (movies you've watched and rated 4 stars or more, including onboarding picks you've rated that highly, with your rating and where it streams, your services first; no prices). New to Me still never suggests those onboarding picks back. On iPad the page opens in the detail column.
- If You Like This (parity with Android): up to 6 movies from the catalog on movie pages (after the ratings, before Categories) and episode pages (after Movie Discussed and the poll, before Listen), subtitle "Similar genre, era and themes". Shown with 1 or more matches; not repeated on an episode opened from a movie page.
- Letterboxd import (parity with Android, iPhone and iPad only): Settings › Personalization › Import from Letterboxd reads the export ZIP or its ratings.csv, watched.csv and watchlist.csv on the device, adds only movies on the show, never changes what you already set or anything marked Not for Me, and shows what was added and what isn't on the show yet. Re-running adds nothing; nothing is sent.

#### Changed

- Movies list filters are computed once per update instead of on every redraw.
- The widget compiles only the 18 core files it uses.
- Swift 6 readiness: `canOpenURL` stays on the main actor, and each Spotlight index await gets a fresh handle.
- The core logic moved from `MovieRouletteTuesday/RouletteCore` into the local Swift package `MRTKit` (target `MRTCore`), the same package Apple TV uses. The app and widget link it; behavior is unchanged.
- The bundled copy of `movies.json` is minified at build time (about 540 KB to about 300 KB). The readable file in git and the copy the app fetches from GitHub are unchanged.

#### Fixed

- The holiday snow and wheel lights sometimes froze and never restarted, usually after Low Power Mode changed while the app was in the background. The app now re-reads Low Power Mode and restarts the animations every time it comes to the foreground (PR #71).
- On a new December install, the holiday-icon offer no longer dismisses onboarding. The offer waits until onboarding is finished or skipped (PR #73).

#### Removed

- Dead code: `ValidatingCatalogSource`, `ratingRecordNames`, `wheelRim`.

#### Tests

- The bundled-catalog consistency test no longer asserts a 190-movie maximum (the catalog is 186 and grows weekly). The 170-movie floor stays, so a truncated catalog still fails the test (PR #75).

### Apple TV (build 18)

#### Added

- Design base and TMDB posters, matching iPhone and iPad: the shared colors, type, and fallback tiles, with real posters on movie pages and For You.
- For You: a shelf of your top 10 with the first reason under each poster, then Because You Liked X. Press and hold a poster for Watchlist, Mark Watched, Not for Me (with Undo), or Why This?. Worked out on your Apple TV; nothing is sent.
- Settings › Personalization: Personalize for Me (off shows the show’s own order), My Services, the Not for Me list with Show Again, and Reset My Taste with a confirm (ratings stay).
- Onboarding: new users see a welcome once on first launch (spin, or Personalize in 30 Seconds: pick 3 movies you love, then where you watch). Press Menu to skip. Existing users are never interrupted; a dismissible Personalize for Me card on Movies opens the same two steps.
- The same catalog update and poster fixes as iPhone and iPad (186 movies, TMDB posters, Talk To Me and Flight of the Navigator matches). Credits & About includes the required TMDB notice.
- Where to Watch badges, the same rows and official offer links as iPhone and iPad, with no prices.
- Data nits: one tile per brand in each Where to Watch row, and no double spaces in episode labels or provider names.
- Rate after watching: marking an unrated movie watched from For You asks how it was. Ratings stay on this Apple TV and tune For You.
- Rewatch Favorites: a See All button on the For You header opens the full For You page with New to Me and Rewatch Favorites, the same rules as iPhone and iPad, including onboarding picks you've rated 4 stars or more. Letterboxd import stays on iPhone and iPad.
- If You Like This: up to 6 movies on movie pages and episode pages, subtitle "Similar genre, era and themes", shown with 1 or more matches. The movie page now scrolls so the row fits below the ratings (focus moving Down scrolls it into view).

#### Fixed

- The holiday snow and wheel lights sometimes froze and never restarted. The animations now restart every time the app comes to the foreground (port of PR #71).

## [1.1.1] - 2026-11-30

Apple TV, marketing version 1.1.1, build 15, live 2026-11-29, tip `738b69a3` on `release/tvos-1.1.1-b15` (version bump on top of `holiday/tvos-1.1.1` `79629a4`), tag [`v1.1.1-tvos`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.1.1-tvos). iPhone and iPad, marketing version 1.1.1, build 18, live 2026-11-30, tip `e69dc569` on `release/1.1.1-b18` (version bump on top of `holiday/1.1.1` `98ab48e`), tag [`v1.1.1`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.1.1).

### iPhone and iPad (build 18)

#### Added

- December holiday look, on from December 1 through January 1: a string of lights with gold trim around the wheel, a red holly pointer, and light snow on the Roulette screen. Spinning and outcomes are unchanged.
- Settings > Holidays switch to turn the holiday look off at any time.
- Optional holiday app icon, offered once per season, with a prompt to switch back when the season ends.

#### Tests

- UI coverage for the holiday skin and the Holidays setting.

### Apple TV (build 15)

#### Added

- December holiday look, on from December 1 through January 1: a string of lights with gold trim around the wheel, a red holly pointer, and light snow on the Roulette screen. Spinning and outcomes are unchanged.
- Settings > Holidays switch to turn the holiday look off at any time. Apple TV has no alternate icon.

#### Tests

- UI coverage for the holiday skin and the Holidays setting.

## [1.1] - 2026-11-19

App Store release. iPhone and iPad, marketing version 1.1, build 17, live 2026-11-19, tip `3221c86d` on `release/1.1-b17` (version bump on top of `main` `8da770ff`), tag [`v1.1`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.1). Apple TV, marketing version 1.1, build 14, live 2026-11-19, tip `b89c4deb` on `release/tvos-1.1-b14` (version bump on top of `feature/tvos` `3d317819`), tag [`v1.1-tvos`](https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.1-tvos).

### iPhone and iPad (build 17)

#### Added

- Pick for Me on the Roulette tab (PR #37, replacing the “What should I watch?” button from PR #23). It chooses one movie you haven’t watched, favoring your watchlist and your services, and tells you why. It’s on purpose, not random. The short reason is made from fixed vibe lines plus facts the app writes (watchlist, ratings, where it’s streaming). It needs Apple Intelligence; the button is hidden when Apple Intelligence isn’t available or is turned off. If the model is only temporarily not ready, the button stays visible and says so. On timeout or invalid model output, the app shows its own top-ranked pick with those factual reasons, and does not spin. Siri phrases: “Pick a movie for me in …” and “What should I watch in …”. When a pick can’t be made, Siri offers Spin and never auto-spins.
- Search on Movies and Episodes by title, year, episode number (like S4E39), genre, or streaming service (PR #32). Episodes now has a search field; results are ranked. Find Movie is a Siri App Shortcut; Find Episode is a Shortcuts action only (no Siri phrase).
- Natural-language search on iOS 26+ with Apple Intelligence (PR #34): a question typed in the Movies or Episodes search field (“free 80s horror I haven’t watched”) becomes removable filter chips that combine with the toolbar filters. A question that names the other list moves the query and chips there. On-device model only; elsewhere, or when the model is unavailable, search is keyword search as before. After a list switch on iPhone, the moved query is shown in the destination search field (PR #35). Not on Apple TV.
- App Intents, Spotlight, and Siri Spin handoff (PR #22): Spin opens the app and plays that result; also Open Movie, Latest Episode, Show/Add Watchlist, Mark Watched, Where to Watch, and Open on a Provider. Alternate names “Movie Roulette Tuesday” and “Movie Roulette” are registered. Spotlight records are public catalog fields only (no ratings or watchlist).
- House Rules rewritten to explain Spin and Pick for Me, search, Siri and Shortcuts (every phrase), and the Home Screen widget (PR #37).

#### Changed

- Spin and Stop hit area is at least 44 pt on a small wheel; the visual hub size is unchanged (PR #29).
- After a spin, the result sheet scrolls only when the content does not fit, so Share and Movie page stay reachable (PR #30).
- The built-in catalog is 184 movies, including The Day of the Beast (1995, S4E40), plus a 16 November 2026 streaming refresh (`99f6d40`, `a0433b78`).

#### Fixed

- App Intents metadata no longer includes the word “Apple”, so App Store Connect accepts the build (ASC 90626, PR #36). In Siri and Shortcuts, the streaming option “Apple TV” now shows as “TV app” and the hidden intent is “Listen in Podcasts”. In-app and spoken “Apple Podcasts” text is unchanged.

#### Removed

- The unused `settings.rareOutcomes` key (PR #27). Rare outcomes were already always on; a leftover stored value is ignored. No visible change.

#### Tests

- Unit tests for offline, timeout, slow, and recovery paths for RSS, catalog, and CloudKit ratings (PR #31).

### Apple TV (build 14)

#### Added

- A Search tab for movies and episodes by title, year, episode number (like S4E39), genre, or streaming service, using the same matcher as iOS (PR #33). The Movies tab keeps its filters and sort; its custom text field is retired. Find Movie is a Siri App Shortcut; Find Episode is a Shortcuts action only.
- App Intents and Siri Spin handoff (PR #24): Spin opens the app and plays that result; also Open Movie, Latest Episode, watchlist, Where to Watch, and Open on a Provider. Intents live in the TV app, not the Top Shelf extension. No Spotlight on tvOS. Registered Spin phrases are “Spin …” and “Spin the wheel in …”.
- Siri “Pick for Me” (PR #38, behavior from PR #24): phrases “Pick a movie for me in …” and “What should I watch in …”. The intent always offers Spin and never auto-spins or calls the on-device model (“Picks aren’t available on this TV.”). There is no in-app Pick for Me button. The “What should we watch with …” Spin phrase was dropped.

#### Changed

- The built-in catalog is 184 movies, matching iPhone and iPad, including The Day of the Beast (1995, S4E40) and the 16 November 2026 streaming refresh (PR #40).
- App Intents metadata no longer includes the word “Apple” (PR #38, port of PR #36). In Siri and Shortcuts, “Apple TV” shows as “TV app” and the hidden intent is “Listen in Podcasts”. In-app and spoken “Apple Podcasts” text is unchanged.

#### Removed

- The unused `settings.rareOutcomes` key (PR #28). Rare outcomes stay always on. No visible change.


## [1.0.2] - 2026-11-12

App Store release. iPhone and iPad, marketing version 1.0.2, build 12, live 2026-11-12, tip `f0db463a` on `main`, tag `v1.0.2`. Apple TV, marketing version 1.0.2, build 13, live 2026-11-11, tip `dc7b069b` on `feature/tvos`, tag `v1.0.2-tvos`.

### iPhone and iPad (build 12)

#### Added

- Clear a star rating back to unrated, without changing watched status. The cleared rating stays cleared after a relaunch or a sync.
- iPhone Duo (foldable) support: the roulette wheel stays clear of the fold, and sheet buttons (Done, Clear, Cancel, Send) show icons.

#### Changed

- Half-star ratings are easier to tap precisely.
- The built-in catalog is 183 movies, with refreshed streaming providers.

#### Fixed

- Cancelling a Where to Watch “Open” prompt now stays in the app.

### Apple TV (build 13)

#### Added

- Clear a star rating, reachable with the remote from the star row. The cleared rating stays cleared after a relaunch or a sync.

#### Changed

- Half-star ratings are easier to pick with the remote.
- Your Rating sits directly under Where to Watch; pressing Down from the providers moves to the stars.
- The built-in catalog is 183 movies, with refreshed streaming providers.

#### Fixed

- Paramount+ no longer appears as duplicate tiles when TMDB lists several Paramount+ tiers.
- Cancelling a Where to Watch “Open” prompt now stays in the app.

## [1.0.1] - 2026-11-03

App Store release for iPhone and iPad: marketing version 1.0.1, build 11, live 2026-11-03, tip `e810568` on the 1.0.1 line (later merged into `main`), tag `v1.0.1`. This is the first live iOS App Store build; see [1.0] for the earlier candidate.

### Fixed

- Tapping a new-episode notification no longer crashes the app. The work now finishes on the main thread and opens that episode’s page.
- An empty or non-RSS feed response (HTTP 200 with no episodes) no longer overwrites the cached episode list. The saved episodes stay as they were until a good refresh.
- Movie suggestion emails no longer read “Why: From: …” when the note is left blank. The credit has its own `From:` line.
- Stats ties (`most spun` movie and category, and breakdown order) now sort by count descending, then by id or genre ascending, so the order is stable across launches.
- Long reveal-sheet titles no longer push the Share and Movie page buttons off the iPhone sheet (titles wrap to two lines on iPhone and three on iPad). A remaining tight-clearance case is tracked separately.
- The Infamous Jackpot gold banner stays brand gold in iPhone light mode, so the title stays readable.

### Changed

- The Infamous Jackpot picks from the whole catalog, weighted by listener ratings (unrated movies get a middle weight). The Infamous badge, the old flag, and the normal-spin boost are gone; a leftover catalog `isInfamous` key is ignored.
- The gold Infamous Jackpot banner is the reveal sheet’s navigation title.
- Listener ratings download in bulk at launch (CloudKit `movieId IN` queries, cached locally, refreshed at most every five minutes). No schema or privacy change.
- Where to Watch tiles open the streaming service in its app when that app is installed, or on the web otherwise.
- The built-in catalog was updated (181 movies at this release).

## [1.0] - 2026-11-03

Apple TV 1.0, build 12, live 2026-11-03, tip `033a33d` on `feature/tvos`, tag `v1.0-tvos`. iPhone and iPad 1.0, build 10 (16 October 2026), was the iOS 1.0 release candidate (tip `c7c9672`); it was not the live App Store build (see [1.0.1]). The iOS 1.0 feature set below is from that candidate and the TestFlight builds that led to it.

### Apple TV (build 12)

#### Added

- First Apple TV release of Movie Roulette Tuesday, on the same App Store record as iPhone and iPad: wheel, movies, episodes, ratings, and Where to Watch, with a Top Shelf extension.
- Plain four-digit movie years on the Movie Page (build 12).

### iPhone and iPad (build 10)

#### Added

- Official companion app for Movie Roulette Tuesday: The Podcast, with the wheel, movies, episodes, polls, ratings, a watchlist, spin history, and stats.
- Remote catalog updates, so new episode movies can appear without an app update.
- Where to Watch via TMDB, with My Services in Settings and an “On my services” filter on the Movies tab (Where to Watch is always visible from build 8).
- Half-star ratings.
- In-app Suggest a Movie form, plus send-by-email when Mail is available.
- Episodes grouped by season, year, or all.
- Selectable title and description text on the Movie Page.
- Stop a spin early from the center hub button (stopping from a wheel tap was removed in build 9).
- Polls and anonymous listener ratings (CloudKit). The Host Rating section is hidden behind a feature flag.
- Privacy details required by Apple, and a Version line in Credits & About.
- The tagline “Dinner, discussion, and the wheel.”

#### Changed

- Larger Dynamic Type sizes no longer clip the Roulette header, Episodes rows, and Movies chips.
- Suggest a Movie is one form with Send, plus “Send by email instead.”
- The Rare outcomes setting was removed; rare outcomes are always on.
- Episode About sections show the full show notes.
- The Spotify Listen button opens the podcast directly.
- After a spin, the movie page’s episode link opens that episode.

#### Fixed

- Episode totals on the Episodes and Movies tabs match.
- The category under a movie’s title matches the Categories list.
- Episode descriptions no longer start with the “Send us Fan Mail” text.
- Times Spun no longer shows 0 on the Movie Page after a spin.
- The About screen correctly identifies the official companion app from the hosts.

[Unreleased]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.3...HEAD
[1.3]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.2...v1.3
[1.2]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.1.1...v1.2
[1.1.1]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.1...v1.1.1
[1.1]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.0.2...v1.1
[1.0.2]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/compare/v1.0-rc1...v1.0.1
[1.0]: https://github.com/movieroulettetuesday/movie-roulette-tuesday/releases/tag/v1.0-tvos
