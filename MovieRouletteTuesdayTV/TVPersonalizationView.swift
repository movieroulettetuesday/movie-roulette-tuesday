import SwiftUI
import MRTCore
import MRTShared

/// Settings › Personalization on Apple TV (approved mockup not-for-me.png, adapted to focus):
/// the shared "Personalize for Me" switch, My Services, the Not for Me list with Show Again,
/// and Reset My Taste with a confirm. Everything stays on this Apple TV.
struct TVPersonalizationView: View {
    let catalog: MovieCatalog?
    var onBack: () -> Void

    @Environment(\.colorScheme) private var scheme
    @AppStorage(MyServices.storageKey) private var servicesRaw = ""
    @State private var taste = TasteStore.shared
    @State private var confirmsReset = false
    @FocusState private var switchFocused: Bool

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var movies: [Movie] { catalog?.movies ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            TVBackHeader(title: "Settings", action: onBack)
            Text("Personalization")
                .font(.system(size: 76, weight: .bold))
                .foregroundStyle(theme.text)
            HStack(alignment: .top, spacing: 72) {
                ScrollView { left.padding(.vertical, DS.Space.m) }
                    .frame(width: 820)
                ScrollView { notForMe.padding(.vertical, DS.Space.m) }
            }
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.xxl)
        .padding(.bottom, DS.Space.xl)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.personalization")
        .defaultFocus($switchFocused, true)
        .onExitCommand(perform: onBack)
        .confirmationDialog("Reset your taste?", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset My Taste", role: .destructive) { taste.edit { $0.resetTaste() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears loved picks, kept spins and Not for Me. Your ratings, watchlist and spin history stay.")
        }
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            Button { taste.edit { $0.personalize.toggle() } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("Personalize for Me")
                            .font(.system(size: 36, weight: .semibold))
                        Text("Off shows the show’s own order")
                            .font(.system(size: 24))
                            .opacity(0.75)
                    }
                    Spacer()
                    TVToggleMark(on: taste.local.personalize)
                }
            }
            .buttonStyle(TVRowButtonStyle())
            .focused($switchFocused)
            .accessibilityIdentifier("tv.personalize.switch")
            .accessibilityValue(taste.local.personalize ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
            label("MY SERVICES")
            let providers = StreamingCatalog.services(in: movies)
            if providers.isEmpty {
                Text("Streaming info isn’t available yet.")
                    .font(.system(size: 26)).foregroundStyle(theme.secondary)
            }
            ForEach(providers, id: \.id) { p in
                let on = MyServices(serialized: servicesRaw).contains(p.id)
                Button {
                    var s = MyServices(serialized: servicesRaw); s.toggle(p.id); servicesRaw = s.serialized
                } label: {
                    HStack {
                        Text(p.name).font(.system(size: 32, weight: .semibold))
                        Spacer()
                        if on { Image(systemName: "checkmark").font(.system(size: 28, weight: .bold)) }
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .accessibilityIdentifier("tv.service.\(p.id)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Button(role: .destructive) { confirmsReset = true } label: {
                Text("Reset My Taste").font(.system(size: 32, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TVRowButtonStyle())
            .accessibilityIdentifier("tv.personalize.reset")
            .padding(.top, DS.Space.m)
            Text("Recommendations are worked out on your Apple TV from your ratings, watchlist and spins. Nothing is sent. Resetting clears loved picks and Not for Me; your ratings stay.")
                .font(.system(size: 24))
                .foregroundStyle(theme.secondary)
        }
        .focusSection()
    }

    private var notForMe: some View {
        let hidden = taste.local.notForMe.compactMap { id in movies.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: DS.Space.l) {
            label(hidden.isEmpty ? "NOT FOR ME" : "NOT FOR ME · \(hidden.count) \(hidden.count == 1 ? "MOVIE" : "MOVIES")")
            if hidden.isEmpty {
                Text("Movies you mark Not for Me appear here. Long-press a For You poster to hide one.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.notforme.empty")
            }
            ForEach(hidden) { movie in
                Button { taste.toggleNotForMe(movie.id) } label: {
                    HStack(spacing: DS.Space.xl) {
                        MoviePoster(movie: movie, colorHex: colorHex(movie), width: 56)
                        VStack(alignment: .leading, spacing: DS.Space.xs) {
                            Text(movie.title).font(.system(size: 30, weight: .semibold)).lineLimit(1)
                            Text(String(movie.year)).font(.system(size: 23)).opacity(0.75)
                        }
                        Spacer()
                        Text("Show Again").font(.system(size: 26, weight: .semibold))
                    }
                }
                .buttonStyle(TVRowButtonStyle())
                .accessibilityLabel("Show \(movie.title) again")
                .accessibilityIdentifier("tv.notforme.\(movie.id)")
            }
        }
        .focusSection()
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 23, weight: .bold)).foregroundStyle(theme.secondary).padding(.top, DS.Space.s)
    }

    private func colorHex(_ movie: Movie) -> String {
        movie.categories.lazy.compactMap { id in catalog?.category(withId: id)?.displayHex }.first ?? "#26343A"
    }
}

/// On/off capsule for focus rows (brass when on, theme A).
struct TVToggleMark: View {
    var on: Bool
    var body: some View {
        Capsule()
            .fill(on ? DS.brass : Color(hex: "#5C6B6E"))
            .frame(width: 84, height: 48)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(Color.white).frame(width: 38, height: 38).padding(5)
            }
            .accessibilityHidden(true)
    }
}
