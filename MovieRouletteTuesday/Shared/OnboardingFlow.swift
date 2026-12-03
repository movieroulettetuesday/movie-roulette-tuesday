import SwiftUI
import MRTCore
import MRTShared

/// 1.2 onboarding (approved mockup onboarding.png). New users see it once, full screen, on first launch;
/// existing users get a dismissible card on Movies that opens steps 1 and 2 only. Skip is always there.
struct OnboardingFlow: View {
    let catalog: MovieCatalog?
    /// false: start at the welcome (new users). true: start at step 1 (the Movies card).
    var startAtPicks = false
    var finish: (_ showForYou: Bool) -> Void

    enum Step { case welcome, picks, services }
    @State private var step: Step = .welcome
    @State private var picked: [String] = []
    @State private var query = ""
    @AppStorage(MyServices.storageKey) private var myServicesRaw = ""
    @State private var taste = TasteStore.shared

    var body: some View {
        Group {
            switch step {
            case .welcome: welcome
            case .picks: picks
            case .services: services
            }
        }
        .onAppear { if startAtPicks { step = .picks } }
        .tint(DS.primary)
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(spacing: DS.Space.l) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 88, weight: .light))
                .foregroundStyle(DS.brass)
                .accessibilityHidden(true)
            Text("Movie Roulette Tuesday").font(.title.weight(.bold)).multilineTextAlignment(.center)
            Text("Spin the wheel, get a movie the show has covered.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Label("Every pick comes with the episode we discussed it in.", systemImage: "headphones")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button { done(personalized: false) } label: { Text("Spin the Wheel").frame(maxWidth: .infinity) }
                .dsPrimaryButton()
                .controlSize(.large)
                .accessibilityIdentifier("onboarding-spin")
            Button { withAnimation(DS.spring) { step = .picks } } label: { Text("Personalize in 30 Seconds").frame(maxWidth: .infinity) }
                .dsSecondaryButton()
                .controlSize(.large)
                .accessibilityIdentifier("onboarding-personalize")
        }
        .padding(DS.Space.xl)
    }

    // MARK: Step 1

    private var gridMovies: [Movie] {
        let all = TasteInputs.onboardingOrder(catalog?.movies ?? [])
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    private var picks: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            stepHeader("Step 1 of 2")
            Text("Pick 3 Movies You Love").font(.title2.weight(.bold))
            Text("From the show’s catalog. They tune For You, and we won’t suggest them back.")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("Search \(catalog?.movies.count ?? 0) movies", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("onboarding-search")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: DS.Space.m)], spacing: DS.Space.m) {
                    ForEach(gridMovies) { movie in pickTile(movie) }
                }
                .padding(.bottom, 80)
            }
            .overlay(alignment: .bottom) {
                Button { withAnimation(DS.spring) { step = .services } } label: {
                    Text(picked.count >= 3 ? "Next" : "\(picked.count) of 3 Picked").frame(maxWidth: .infinity)
                }
                .dsPrimaryButton()
                .controlSize(.large)
                .disabled(picked.count < 3)
                .accessibilityIdentifier("onboarding-next")
            }
        }
        .padding(.horizontal, DS.Space.l)
    }

    private func pickTile(_ movie: Movie) -> some View {
        let on = picked.contains(movie.id)
        return Button {
            if let i = picked.firstIndex(of: movie.id) { picked.remove(at: i) }
            else if picked.count < 3 { picked.append(movie.id) }
        } label: {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                GeometryReader { g in
                    MoviePoster(movie: movie, colorHex: colorHex(movie), width: g.size.width)
                }
                .aspectRatio(CGFloat(DesignSpec.posterAspect), contentMode: .fit)
                .overlay {
                    if on { RoundedRectangle(cornerRadius: DS.Radius.medium).stroke(DS.primary, lineWidth: 3) }
                }
                .overlay(alignment: .topTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, DS.primary).padding(DS.Space.xs)
                    }
                }
                Text(movie.title).font(.caption).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(movie.title), \(String(movie.year))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Step 2

    private var services: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            stepHeader("Step 2 of 2")
            Text("Where Do You Watch?").font(.title2.weight(.bold))
            Text("We’ll put movies you can stream right now first. Change it any time in Settings.")
                .font(.subheadline).foregroundStyle(.secondary)
            ScrollView {
                let mine = MyServices(serialized: myServicesRaw)
                FlowChips(items: StreamingCatalog.services(in: catalog?.movies ?? []).map { ($0.id, $0.name) },
                          isOn: { mine.contains($0) }) { id in
                    var s = MyServices(serialized: myServicesRaw); s.toggle(id); myServicesRaw = s.serialized
                }
                Label("Your picks stay on this device. Free services like Kanopy and Tubi count too.", systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(DS.Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.surfaceHigh, in: RoundedRectangle(cornerRadius: DS.Radius.medium))
                    .padding(.top, DS.Space.l)
            }
            Button { done(personalized: true) } label: { Text("Show My Picks").frame(maxWidth: .infinity) }
                .dsPrimaryButton()
                .controlSize(.large)
                .accessibilityIdentifier("onboarding-done")
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.bottom, DS.Space.l)
    }

    private func stepHeader(_ text: String) -> some View {
        HStack {
            Text(text).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button("Skip") { done(personalized: step == .services) }
                .accessibilityIdentifier("onboarding-skip")
        }
        .padding(.top, DS.Space.l)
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
        movie.categories.lazy.compactMap { id in catalog?.categories.first { $0.id == id }?.displayHex }.first ?? "#26343A"
    }
}

/// Wrapping chips for the service picker.
private struct FlowChips: View {
    let items: [(Int, String)]
    var isOn: (Int) -> Bool
    var toggle: (Int) -> Void

    var body: some View {
        WrapLayout(spacing: DS.Space.s) {
            ForEach(items, id: \.0) { id, name in
                let on = isOn(id)
                Button { toggle(id) } label: {
                    HStack(spacing: 4) {
                        if on { Image(systemName: "checkmark").accessibilityHidden(true) }
                        Text(name)
                    }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
                        .background(on ? DS.primary.opacity(0.22) : DS.surfaceHigh, in: Capsule())
                        .overlay { if on { Capsule().stroke(DS.primary, lineWidth: 1) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Minimal wrapping layout (rows left to right).
private struct WrapLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}
