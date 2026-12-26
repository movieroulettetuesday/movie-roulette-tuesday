import SwiftUI
import MRTCore

/// Gear in the Roulette toolbar.
struct SettingsSheet: View {
    @AppStorage(AppSettings.tickSound) private var tickSound = true
    @AppStorage(AppSettings.haptics) private var haptics = true
    @AppStorage(AppSettings.autoShareRatings) private var autoShareRatings = false
    @AppStorage(AppearancePreference.storageKey) private var appearance = AppearancePreference.default.rawValue
    @AppStorage(NewEpisodeAlerts.enabledKey) private var newEpisodeAlerts = false
    @AppStorage(WhereToWatchAlerts.enabledKey) private var whereToWatchAlerts = false
    @State private var whereToWatchNote: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// For the suggestion form's optional category picker.
    var categories: [RouletteCategory] = []
    /// Newest episodes the app already shows (baseline for alerts).
    var knownEpisodes: [PodcastEpisode] = []
    /// For My Services (providers found in the catalog).
    var movies: [Movie] = []
    @State private var showsSuggest = false
    @State private var showsMail = false
    @State private var alertNote: String?
    @Environment(CommunityService.self) private var community
    @State private var confirmDeleteCommunity = false
    @State private var deletingCommunity = false
    @State private var communityDeleteNote: String?
    @State private var communityDeleteFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.label).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your iPhone’s Light or Dark setting.")
                }

                Section {
                    Toggle(isOn: $tickSound) { SettingsRowLabel("Spin sound", symbol: "speaker.wave.2.fill") }
                    Toggle(isOn: $haptics) { SettingsRowLabel("Haptics", symbol: "iphone.radiowaves.left.and.right") }
                } header: {
                    Text("Spin")
                } footer: {
                    Text("Sound follows your Ring/Silent switch.")
                }

                HolidaySettingsSection()

                Section {
                    Toggle(isOn: alertsBinding) {
                        SettingsRowLabel("New-episode alert", symbol: "bell.badge.fill")
                    }
                    .accessibilityIdentifier("settings-new-episode-alert")
                    if let alertNote {
                        Text(alertNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings-alert-note")
                    }
                    Toggle(isOn: whereToWatchBinding) {
                        SettingsRowLabel("Where to Watch alert", symbol: "play.tv.fill")
                    }
                    .accessibilityIdentifier("settings-where-to-watch-alert")
                    if let whereToWatchNote {
                        Text(whereToWatchNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings-where-to-watch-note")
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Checks for new episodes in the background, so alerts can arrive late. Where to Watch alert: when a movie on your watchlist starts streaming on one of your services, at most once a week.")
                }

                Section {
                    NavigationLink {
                        MyServicesView(providers: StreamingCatalog.services(in: movies))
                    } label: {
                        SettingsRowLabel("My services", symbol: "play.tv.fill")
                    }
                    .accessibilityIdentifier("settings-my-services")
                    NavigationLink {
                        PersonalizationView(movies: movies, categories: categories)
                    } label: {
                        SettingsRowLabel("Personalization", symbol: "sparkles")
                    }
                    .accessibilityIdentifier("settings-personalization")
                } header: {
                    Text("Where to Watch")
                } footer: {
                    Text("Choose your streaming services to filter the Movies tab. Personalization tunes For You on your device.")
                }

                Section {
                    Toggle(isOn: $autoShareRatings) { SettingsRowLabel("Auto-share my ratings", symbol: "person.3.fill") }
                } header: {
                    Text("Listener Ratings")
                } footer: {
                    Text("Shares your star ratings anonymously with other listeners on the show’s server.")
                }

                Section {
                    ForEach(FollowTheShow.links()) { link in
                        Link(destination: link.url) {
                            HStack(spacing: 12) {
                                Image(systemName: link.symbol)
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(Color(hex: link.tileHex), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                Text(link.title).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        }
                        .tint(.primary) // mockup: primary text, not the accent tint
                        .accessibilityHint("Opens outside the app")
                    }
                } header: {
                    Text("Follow the Show")
                }

                Section {
                    Button {
                        showsSuggest = true
                    } label: {
                        HStack {
                            SettingsRowLabel("Suggest a movie for the show", symbol: "envelope.fill")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("settings-suggest")
                    Button {
                        showsMail = true
                    } label: {
                        HStack {
                            SettingsRowLabel("Write to the Show", symbol: "envelope.open.fill")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("settings-mail")
                } footer: {
                    Text("Suggest a movie for a future episode, or send listener mail the hosts can read on air.")
                }

                Section {
                    NavigationLink {
                        CreditsView()
                    } label: {
                        SettingsRowLabel("Credits & About", symbol: "info.circle.fill")
                    }
                    .accessibilityIdentifier("settings-credits")
                } header: {
                    Text("About")
                }

                Section {
                    Button(role: .destructive) {
                        confirmDeleteCommunity = true
                    } label: {
                        HStack {
                            SettingsRowLabel("Delete My Community Data", symbol: "trash.fill")
                            Spacer()
                            if deletingCommunity { ProgressView() }
                        }
                    }
                    .disabled(deletingCommunity)
                    .accessibilityIdentifier("settings-delete-community-data")
                    if let communityDeleteNote {
                        Text(communityDeleteNote)
                            .font(.footnote)
                            .foregroundStyle(communityDeleteFailed ? .orange : .secondary)
                            .accessibilityIdentifier("settings-delete-community-note")
                    }
                } header: {
                    Text("Community")
                } footer: {
                    Text("Removes your poll votes, listener ratings, suggestions, and mail from the show’s server, and clears the random install secret stored on this device.")
                }

                Section("Privacy") {
                    Text(AppSettings.privacyNote)
                        .font(.callout)
                }
            }
            .cleanProSheetScreen()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showsSuggest) {
                SuggestMovieSheet(categories: categories)
                    .presentationDetents([.fraction(0.62), .large])
            }
            .sheet(isPresented: $showsMail) {
                ListenerMailSheet()
                    .presentationDetents([.large])
            }
            .confirmationDialog(
                "Delete My Community Data?",
                isPresented: $confirmDeleteCommunity,
                titleVisibility: .visible
            ) {
                Button("Delete My Community Data", role: .destructive) {
                    deleteCommunityData()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes your poll votes, listener ratings, and suggestions from the show’s server. This can’t be undone.")
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Label("Done", systemImage: "checkmark")
                    }
                }
            }
        }
    }

    /// Same permission flow as the new-episode alert. Turning it on records what streams
    /// now as the baseline, so only later changes alert.
    private var whereToWatchBinding: Binding<Bool> {
        Binding(
            get: { whereToWatchAlerts },
            set: { on in
                whereToWatchNote = nil
                guard on else {
                    whereToWatchAlerts = false
                    WhereToWatchAlerts.cancel()
                    return
                }
                whereToWatchAlerts = true
                Task { @MainActor in
                    if await NewEpisodeAlerts.requestPermission() {
                        WhereToWatchAlerts.setBaseline(from: movies)
                        WhereToWatchAlerts.scheduleIfEnabled()
                    } else {
                        whereToWatchAlerts = false
                        whereToWatchNote = "Notifications are off for Movie Roulette Tuesday. Allow them in the Settings app (Notifications), then turn this on again."
                    }
                }
            }
        )
    }

    /// Permission is requested only when the user turns the alert on; if it's
    /// refused, the toggle goes back off and a note explains why.
    private var alertsBinding: Binding<Bool> {
        Binding(
            get: { newEpisodeAlerts },
            set: { on in
                alertNote = nil
                guard on else {
                    newEpisodeAlerts = false
                    NewEpisodeAlerts.cancel()
                    return
                }
                newEpisodeAlerts = true
                Task { @MainActor in
                    if await NewEpisodeAlerts.requestPermission() {
                        // Today's episodes are the baseline; only later ones alert.
                        // Feed not loaded yet: drop any old marker so the first
                        // check sets a fresh baseline instead of alerting on
                        // everything since the alert was last on.
                        if knownEpisodes.isEmpty { NewEpisodeAlerts.resetWatermark() }
                        NewEpisodeAlerts.markSeen(knownEpisodes)
                        NewEpisodeAlerts.scheduleIfEnabled()
                    } else {
                        newEpisodeAlerts = false
                        alertNote = "Notifications are off for Movie Roulette Tuesday. Allow them in the Settings app (Notifications), then turn this on again."
                    }
                }
            }
        )
    }

    private func deleteCommunityData() {
        guard !deletingCommunity else { return }
        deletingCommunity = true
        communityDeleteNote = nil
        communityDeleteFailed = false
        Task {
            let error = await community.deleteMyCommunityData()
            deletingCommunity = false
            if let error {
                communityDeleteFailed = true
                communityDeleteNote = error
            } else {
                communityDeleteFailed = false
                communityDeleteNote = "Your community data was deleted from the show’s server."
            }
        }
    }
}

/// Settings row label: a 28 pt teal tile with a white glyph (same size as the
/// Follow the Show tiles), so every Settings row reads the same.
struct SettingsRowLabel: View {
    let title: String
    let symbol: String
    init(_ title: String, symbol: String) { self.title = title; self.symbol = symbol }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Brand.tealDark, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

/// Settings › My Services (approved mockup 6b): multi-select of the
/// providers that appear in the catalog, saved in UserDefaults.
struct MyServicesView: View {
    let providers: [StreamingInfo.Provider]
    @AppStorage(MyServices.storageKey) private var raw = ""

    var body: some View {
        let selected = MyServices(serialized: raw)
        List {
            if providers.isEmpty {
                Text("Streaming info isn’t available yet.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(providers, id: \.id) { p in
                        Button {
                            var s = MyServices(serialized: raw)
                            s.toggle(p.id)
                            raw = s.serialized
                        } label: {
                            HStack(spacing: 12) {
                                ProviderLogo(provider: p, size: 36)
                                Text(p.name).foregroundStyle(.primary)
                                Spacer()
                                if selected.contains(p.id) {
                                    Image(systemName: "checkmark").foregroundStyle(Brand.teal)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected.contains(p.id) ? .isSelected : [])
                        .accessibilityIdentifier("service-\(p.id)")
                    }
                } footer: {
                    Text(StreamingCatalog.attribution)
                }
            }
        }
        .cleanProListScreen()
        .navigationTitle("My Services")
    }
}

/// Credits & About: TMDB attribution (required by the TMDB API terms) and CC BY 4.0 sound attribution.
struct CreditsView: View {
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    TMDBMark()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("The Movie Database (TMDB)").font(.headline)
                        Text("Streaming availability").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Text(StreamingCatalog.tmdbNotice)
                    .font(.callout)
                    .accessibilityIdentifier("tmdb-notice")
                Text(StreamingCatalog.attribution + ".")
                    .font(.callout)
                if let url = URL(string: "https://www.themoviedb.org") {
                    Link("themoviedb.org", destination: url)
                }
            } header: { Text("Streaming Data") }
            Section {
                Text("Roulette ball-drop audio adapted from “Ruletti / Roulette, a few rolls, close sound” by YleArkisto (Yle, Finnish Broadcasting Company), trimmed and edited for the roulette wheel drop cue.")
                    .font(.callout)
                    .accessibilityIdentifier("ball-sound-notice")
                Text("Licensed under CC BY 4.0.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let url = URL(string: "https://freesound.org/people/YleArkisto/sounds/280200/") {
                    Link("Freesound — YleArkisto", destination: url)
                }
                if let url = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
                    Link("Creative Commons Attribution 4.0 (CC BY 4.0)", destination: url)
                }
            } header: { Text("Sound Effects") }
            Section {
                Text("The official companion app from the hosts of Movie Roulette Tuesday: The Podcast.")
                    .font(.callout)
                Text("Version \(AppSettings.versionString)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("about-version")
            } header: { Text("About") }
        }
        .cleanProListScreen()
        .navigationTitle("Credits & About")
    }
}

/// TMDB wordmark in TMDB's brand colors (drawn, no bundled asset).
private struct TMDBMark: View {
    var body: some View {
        Text("TMDB")
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(LinearGradient(colors: [Color(hex: "#90CEA1"), Color(hex: "#01B4E4")],
                                            startPoint: .leading, endPoint: .trailing))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color(hex: "#0D253F"), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("TMDB logo")
    }
}

#Preview {
    SettingsSheet()
        .environment(CommunityService.preview())
}

/// Settings > Holidays: theme switch plus the opt-in app icon.
struct HolidaySettingsSection: View {
    @AppStorage(AppSettings.holidayTheme) private var themeOn = true
    @State private var usingHolidayIcon = false

    var body: some View {
        Section {
            Toggle(isOn: $themeOn) { SettingsRowLabel("Holiday theme", symbol: "snowflake") }
                .accessibilityIdentifier("settings-holiday-theme")
            if HolidayIcon.isSupported {
                Toggle(isOn: Binding(get: { usingHolidayIcon }, set: { on in
                    usingHolidayIcon = on
                    Task { await HolidayIcon.set(on); usingHolidayIcon = HolidayIcon.isInUse }
                })) { SettingsRowLabel("Holiday app icon", symbol: "app.gift.fill") }
                    .accessibilityIdentifier("settings-holiday-icon")
            }
        } header: {
            Text("Holidays")
        } footer: {
            Text("From Dec 1 through Dec 30 the wheel gets a string of lights and a little snow falls. It stays still when Reduce Motion or Low Power Mode is on. The holiday icon works any time of year.")
        }
        .onAppear { usingHolidayIcon = HolidayIcon.isInUse }
    }
}
