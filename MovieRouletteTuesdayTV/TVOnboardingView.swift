import SwiftUI
import MRTCore
import MRTShared

/// 1.2 onboarding on Apple TV (approved mockup onboarding.png, adapted to focus and the remote;
/// tvOS mockup mockups/1.2/tvos/tv-onboarding.png). New installs see it once, full screen, on first
/// launch; existing users get a dismissible card on Movies that opens steps 1 and 2 only.
/// Skip is always there, and Menu skips too. Step 1 is a focus grid of posters (no typing on TV).
struct TVOnboardingView: View {
    let catalog: MovieCatalog?
    var startAtPicks = false
    var finish: (_ showForYou: Bool) -> Void

    enum Step { case welcome, picks, services }
    @State private var step: Step = .welcome
    @State private var picked: [String] = []
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @State private var taste = TasteStore.shared
    @Environment(\.colorScheme) private var scheme

    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        ZStack {
            TVBackground()
            switch step {
            case .welcome: welcome
            case .picks: picks
            case .services: services
            }
        }
        .onAppear { if startAtPicks { step = .picks } }
        .onExitCommand { done(personalized: step == .services) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.onboarding")
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(spacing: DS.Space.xxl) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 140, weight: .light))
                .foregroundStyle(DS.brass)
                .accessibilityHidden(true)
            Text("Movie Roulette Tuesday")
                .font(.system(size: 76, weight: .bold))
                .foregroundStyle(theme.text)
            Text("Spin the wheel, get a movie the show has covered.")
                .font(.system(size: 36))
                .foregroundStyle(theme.secondary)
            Label("Every pick comes with the episode we discussed it in.", systemImage: "headphones")
                .font(.system(size: 28))
                .foregroundStyle(theme.secondary)
            Spacer()
            HStack(spacing: DS.Space.xxxl) {
                Button { done(personalized: false) } label: { Text("Spin the Wheel") }
                    .buttonStyle(TVPillButtonStyle(primary: true, width: 560, height: 110, fontSize: 36))
                    .accessibilityIdentifier("tv.onboarding.spin")
                Button { step = .picks } label: { Text("Personalize in 30 Seconds") }
                    .buttonStyle(TVPillButtonStyle(primary: false, width: 640, height: 110, fontSize: 36))
                    .accessibilityIdentifier("tv.onboarding.personalize")
            }
            .padding(.bottom, 80)
        }
    }

    // MARK: Step 1

    private var picks: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            header("Step 1 of 2")
            Text("Pick 3 Movies You Love")
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(theme.text)
            HStack {
                Text("From the show’s catalog. They tune For You, and we won’t suggest them back.")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
                Spacer()
                Button { step = .services } label: {
                    Text(picked.count >= 3 ? "Next" : "\(picked.count) of 3 Picked")
                }
                .buttonStyle(TVPillButtonStyle(primary: true, width: 360, height: 90, fontSize: 32))
                .disabled(picked.count < 3)
                .accessibilityIdentifier("tv.onboarding.next")
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(200), spacing: DS.Space.xxxl), count: 7), spacing: DS.Space.xxxl) {
                    ForEach(TasteInputs.onboardingOrder(catalog?.movies ?? [])) { movie in pickTile(movie) }
                }
                .padding(.vertical, DS.Space.xxl)
            }
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.xxxl)
    }

    private func pickTile(_ movie: Movie) -> some View {
        let on = picked.contains(movie.id)
        return Button {
            if let i = picked.firstIndex(of: movie.id) { picked.remove(at: i) }
            else if picked.count < 3 { picked.append(movie.id) }
        } label: {
            TVPosterTile(movie: movie, colorHex: colorHex(movie), caption: nil, width: 200)
                .overlay(alignment: .topTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white, DS.primaryStrong)
                            .padding(DS.Space.m)
                    }
                }
                .overlay(alignment: .top) {
                    if on {
                        RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
                            .strokeBorder(DS.primaryStrong, lineWidth: 6)
                            .frame(width: 200, height: 200 / CGFloat(DesignSpec.posterAspect))
                    }
                }
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel("\(movie.title), \(String(movie.year))")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("tv.onboarding.pick.\(movie.id)")
    }

    // MARK: Step 2

    private var services: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            header("Step 2 of 2")
            Text("Where Do You Watch?")
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(theme.text)
            Text("We’ll put movies you can stream right now first. Change it any time in Settings › Personalization.")
                .font(.system(size: 28))
                .foregroundStyle(theme.secondary)
            let mine = MyServices(serialized: myServicesRaw)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.xxl), count: 4), spacing: DS.Space.xxl) {
                    ForEach(StreamingCatalog.services(in: catalog?.movies ?? []), id: \.id) { p in
                        let on = mine.contains(p.id)
                        Button {
                            var s = MyServices(serialized: myServicesRaw); s.toggle(p.id); myServicesRaw = s.serialized
                        } label: {
                            HStack(spacing: DS.Space.l) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 30))
                                Text(p.name).font(.system(size: 30, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(TVRowButtonStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("tv.onboarding.service.\(p.id)")
                    }
                }
                .padding(.vertical, DS.Space.xl)
            }
            HStack {
                Label("Your picks stay on this Apple TV. Free services like Kanopy and Tubi count too.", systemImage: "info.circle")
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                Spacer()
                Button { done(personalized: true) } label: { Text("Show My Picks") }
                    .buttonStyle(TVPillButtonStyle(primary: true, width: 420, height: 100, fontSize: 34))
                    .accessibilityIdentifier("tv.onboarding.done")
            }
            .padding(.bottom, DS.Space.xxxl)
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.xxxl)
    }

    private func header(_ text: String) -> some View {
        HStack {
            Text(text).font(.system(size: 28, weight: .semibold)).foregroundStyle(theme.secondary)
            Spacer()
            Button("Skip") { done(personalized: step == .services) }
                .accessibilityIdentifier("tv.onboarding.skip")
        }
    }

    private func done(personalized: Bool) {
        let loved = picked
        taste.edit { s in
            if !loved.isEmpty { s.lovedMovies = loved }
            if personalized || !loved.isEmpty { s.onboarded = true } else { s.onboardingDismissed = true }
        }
        finish(personalized || !loved.isEmpty)
    }

    private func colorHex(_ movie: Movie) -> String {
        movie.categories.lazy.compactMap { id in catalog?.category(withId: id)?.displayHex }.first ?? "#26343A"
    }
}

/// Existing users: a dismissible "Personalize for Me" card above For You (never interrupts).
struct TVPersonalizeCard: View {
    var open: () -> Void
    var dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = TVTheme(scheme: scheme)
        HStack(spacing: DS.Space.xxl) {
            Image(systemName: "sparkles").font(.system(size: 48)).foregroundStyle(DS.brass)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Personalize for Me").font(.system(size: 34, weight: .bold)).foregroundStyle(theme.text)
                Text("Pick 3 movies you love and where you watch, and For You tunes to you. It stays on this Apple TV.")
                    .font(.system(size: 24)).foregroundStyle(theme.secondary)
            }
            Spacer()
            Button("Personalize", action: open)
                .accessibilityIdentifier("tv.personalizeCard.open")
            Button("Not Now", action: dismiss)
                .accessibilityIdentifier("tv.personalizeCard.dismiss")
        }
        .padding(DS.Space.xxl)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.personalizeCard")
    }
}
