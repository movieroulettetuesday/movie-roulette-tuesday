import SwiftUI
import MRTCore
import MRTShared

/// Settings > Personalization (approved mockup not-for-me.png): the shared "Personalize for Me" switch,
/// My Services, the Not for Me list with Show Again, and Reset My Taste (with a confirm).
struct PersonalizationView: View {
    var movies: [Movie]
    var categories: [RouletteCategory]
    @State private var taste = TasteStore.shared
    @State private var confirmsReset = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { taste.local.personalize }, set: { v in taste.edit { $0.personalize = v } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Personalize for Me")
                        Text("Off shows the show’s own order").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settings-personalize")
                NavigationLink {
                    MyServicesView(providers: StreamingCatalog.services(in: movies))
                } label: {
                    Text("My Services")
                }
            }
            Section {
                let hidden = taste.local.notForMe.compactMap { id in movies.first { $0.id == id } }
                if hidden.isEmpty {
                    Text("Movies you mark Not for Me appear here.").foregroundStyle(.secondary)
                }
                ForEach(hidden) { movie in
                    HStack(spacing: DS.Space.m) {
                        MoviePoster(movie: movie, colorHex: colorHex(movie), width: 32)
                        VStack(alignment: .leading) {
                            Text(movie.title)
                            Text(String(movie.year)).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Show Again") { taste.toggleNotForMe(movie.id) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Show \(movie.title) again")
                    }
                }
            } header: {
                let n = taste.local.notForMe.count
                Text(n == 0 ? "Not for me" : "Not for me · \(n) \(n == 1 ? "movie" : "movies")")
            }
            Section {
                Button("Reset My Taste", role: .destructive) { confirmsReset = true }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("settings-reset-taste")
            } footer: {
                Text("Recommendations are worked out on your device from your ratings, watchlist and spins. Nothing is sent. Resetting clears loved picks and Not for Me; your ratings stay.")
            }
        }
        .navigationTitle("Personalization")
        .confirmationDialog("Reset your taste?", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset My Taste", role: .destructive) { taste.edit { $0.resetTaste() } }
        } message: {
            Text("This clears loved picks, kept spins and Not for Me. Your ratings, watchlist and spin history stay.")
        }
    }

    private func colorHex(_ movie: Movie) -> String {
        movie.categories.lazy.compactMap { id in categories.first { $0.id == id }?.displayHex }.first ?? "#26343A"
    }
}
