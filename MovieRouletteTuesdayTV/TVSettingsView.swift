import SwiftUI
import MRTCore
import MRTShared

/// Settings, pushed from Stats (mockup 10). No fifth tab.
/// Spin sound, Apple Podcasts, Spotify, and Suggest. Appearance follows the system.
struct TVSettingsView: View {
    var onSuggest: () -> Void
    var onMail: () -> Void = {}
    var onPersonalization: () -> Void = {}
    var onBack: () -> Void

    @AppStorage(AppSettings.tickSound) private var tickSound = true
    @AppStorage(HolidaySettings.theme) private var holidayThemeOn = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(CommunityService.self) private var community
    @FocusState private var soundFocused: Bool
    @State private var openNote: String?
    @State private var confirmsDeleteCommunity = false
    @State private var communityNote: String?
    @State private var deletingCommunity = false

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var show: ShowInfo { .mrt }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            TVBackHeader(title: "Stats", action: onBack)
            HStack(alignment: .top, spacing: 72) {
                brand
                    .frame(width: 420)
                ScrollView { form.padding(.vertical, DS.Space.m) }
            }
            Spacer(minLength: 0)
            Text("MENU Back to Stats")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.xxl)
        .padding(.bottom, DS.Space.xl)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.settings")
        .defaultFocus($soundFocused, true)
        .onExitCommand(perform: onBack)
    }

    private var brand: some View {
        VStack(spacing: DS.Space.xl) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 360, height: 360)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
                .accessibilityHidden(true)
            Text("Movie Roulette Tuesday")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
            Text("Version \(marketingVersion)")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, DS.Space.xl)
    }

    private var marketingVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            Text("Settings")
                .font(.system(size: 76, weight: .bold))
                .foregroundStyle(theme.text)
            sectionLabel("SPIN")
            Button { tickSound.toggle() } label: {
                HStack {
                    Text("Spin sound")
                        .font(.system(size: 36, weight: .semibold))
                    Spacer()
                    TVSwitch(on: tickSound)
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .focused($soundFocused)
            .accessibilityIdentifier("tv.settings.spinSound")
            .accessibilityValue(tickSound ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
            Text("A tick plays as each slice passes the pointer.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
            sectionLabel("HOLIDAYS")
            Button { holidayThemeOn.toggle() } label: {
                HStack {
                    Text("Holiday theme")
                        .font(.system(size: 36, weight: .semibold))
                    Spacer()
                    TVSwitch(on: holidayThemeOn)
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.settings.holidayTheme")
            .accessibilityValue(holidayThemeOn ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
            Text("Lights and snow on the wheel, Dec 1 to Dec 30.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
            sectionLabel("FOR YOU")
            Button(action: onPersonalization) {
                HStack {
                    Text("Personalization")
                        .font(.system(size: 36, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 23, weight: .bold))
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.settings.personalization")
            sectionLabel("FOLLOW THE SHOW")
            linkRow("Apple Podcasts", symbol: "apple.logo", tint: Color(hex: "#9B4DE0"), url: PodcastLinks.appleShow(show: show), id: "tv.settings.apple")
            linkRow("Spotify", symbol: "waveform", tint: Color(hex: "#1DB954"), url: PodcastLinks.spotifyShow(show: show), id: "tv.settings.spotify")
            sectionLabel("SUGGEST")
            Button(action: onSuggest) {
                HStack {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 28, weight: .bold))
                    Text("Suggest a movie")
                        .font(.system(size: 34, weight: .semibold))
                    Spacer()
                    Text("QR code")
                        .font(.system(size: 28, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 23, weight: .bold))
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.settings.suggest")
            Button(action: onMail) {
                HStack {
                    Image(systemName: "envelope")
                        .font(.system(size: 28, weight: .bold))
                    Text("Write to the Show")
                        .font(.system(size: 34, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 23, weight: .bold))
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.settings.mail")
            if let openNote {
                Text(openNote)
                    .font(.system(size: 26))
                    .foregroundStyle(.orange)
            }
            sectionLabel("COMMUNITY")
            Text("Votes, listener ratings, suggestions, and listener mail are stored anonymously on the show’s server. This Apple TV keeps a private install identity that never syncs to iCloud.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
                .accessibilityIdentifier("tv.settings.communityPrivacy")
            Button {
                confirmsDeleteCommunity = true
            } label: {
                HStack {
                    Text(deletingCommunity ? "Deleting…" : "Delete My Community Data")
                        .font(.system(size: 34, weight: .semibold))
                    Spacer()
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .disabled(deletingCommunity)
            .accessibilityIdentifier("tv.settings.deleteCommunityData")
            if let communityNote {
                Text(communityNote)
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.settings.communityNote")
            }
            sectionLabel("CREDITS")
            // TMDB attribution (TMDB API terms): posters and streaming availability.
            VStack(alignment: .leading, spacing: DS.Space.m) {
                HStack(spacing: DS.Space.l) {
                    Text("TMDB")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: "#90CEA1"), Color(hex: "#01B4E4")],
                                                        startPoint: .leading, endPoint: .trailing))
                        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
                        .background(Color(hex: "#0D253F"), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                        .accessibilityLabel("TMDB logo")
                    Text("The Movie Database (TMDB)")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(theme.text)
                }
                Text(StreamingCatalog.tmdbNotice + " " + StreamingCatalog.attribution + ".")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.settings.tmdbNotice")
            }
            .accessibilityElement(children: .combine)
            // CC BY 4.0 attribution for the roulette ball-drop sound effect.
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Sound Effects")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text("Roulette ball-drop audio adapted from “Ruletti / Roulette, a few rolls, close sound” by YleArkisto (Yle, Finnish Broadcasting Company), trimmed and edited for the roulette wheel drop cue. Licensed under CC BY 4.0 (creativecommons.org/licenses/by/4.0/). Source: freesound.org/people/YleArkisto/sounds/280200/")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.settings.soundAttribution")
            }
            .accessibilityElement(children: .combine)
            .padding(.top, DS.Space.s)
            Text("Appearance follows your Apple TV’s Light/Dark setting.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
                .padding(.top, DS.Space.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { TVFocus.soon { soundFocused = true } }
        .confirmationDialog(
            "Delete My Community Data?",
            isPresented: $confirmsDeleteCommunity,
            titleVisibility: .visible
        ) {
            Button("Delete My Community Data", role: .destructive) {
                Task { await deleteCommunityData() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes your votes, listener ratings, suggestions, and listener mail from the show’s server and clears this Apple TV’s community identity.")
        }
    }

    private func deleteCommunityData() async {
        deletingCommunity = true
        defer { deletingCommunity = false }
        if let error = await community.deleteMyCommunityData() {
            communityNote = error
        } else {
            communityNote = "Your community data was deleted from the show’s server."
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 23, weight: .bold))
            .foregroundStyle(theme.secondary)
            .padding(.top, DS.Space.s)
    }

    @ViewBuilder
    private func linkRow(_ title: String, symbol: String, tint: Color, url: URL?, id: String) -> some View {
        Button {
            guard let url else { openNote = "\(title) isn’t available."; return }
            openNote = nil
            TVOpen.first(of: [url], with: openURL, failure: "Couldn’t open \(title).") { openNote = $0 }
        } label: {
            HStack(spacing: DS.Space.l) {
                Image(systemName: symbol)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous).fill(tint))
                Text(title)
                    .font(.system(size: 34, weight: .semibold))
                Spacer()
                Text("Open")
                    .font(.system(size: 28, weight: .medium))
                Image(systemName: "chevron.right")
                    .font(.system(size: 23, weight: .bold))
            }
        }
        .buttonStyle(TVRowButtonStyle())
        .accessibilityIdentifier(id)
        .accessibilityHint("Opens outside the app")
    }
}

private struct TVSwitch: View {
    var on: Bool
    var body: some View {
        Capsule()
            .fill(on ? Brand.teal : Color(hex: "#5C6B6E"))
            .frame(width: 84, height: 48)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 38, height: 38)
                    .padding(5)
            }
            .accessibilityHidden(true)
    }
}
