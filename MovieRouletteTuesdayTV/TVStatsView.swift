import SwiftUI
import MRTCore
import MRTShared

/// Stats for this Apple TV (mockup 09). Only the last 100 spins are kept.
/// Settings is a button here, not a fifth tab.
struct TVStatsView: View {
    let history: SpinHistoryStore
    let catalog: MovieCatalog?
    var onOpenMovie: (Movie) -> Void
    var onSettings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalRatingsStore.self) private var personal
    @FocusState private var settingsFocused: Bool

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var snap: StatsCalculator.Snapshot {
        StatsCalculator.snapshot(history: history.results, catalog: catalog, archive: history.archive, recentLimit: 8)
    }
    private var mine: PersonalRatingsSummary {
        PersonalRatingsSummary(ratings: personal.ratings, catalog: catalog)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    TVScreenTitle(text: "Stats")
                    Text("This Apple TV · last \(SpinHistoryStore.tvDetailLimit) spins")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.secondary)
                }
                Spacer()
                Button(action: onSettings) {
                    Label("Settings", systemImage: "gearshape.fill")
                        .font(.system(size: 32, weight: .semibold))
                }
                .buttonStyle(TVPillButtonStyle(primary: false, width: 320, height: 84, fontSize: 32))
                .focused($settingsFocused)
                .accessibilityIdentifier("tv.stats.settings")
            }
            if snap.totalSpins == 0 && mine.ratedCount == 0 && mine.watchlistCount == 0 {
                TVStatusView(
                    title: "No Stats Yet",
                    systemImage: "chart.bar",
                    message: "Spin the wheel or rate a movie. Only the last \(SpinHistoryStore.tvDetailLimit) spins are kept on this Apple TV."
                )
                .accessibilityIdentifier("tv.stats.empty")
            } else {
                HStack(alignment: .top, spacing: DS.Space.xxxl) {
                    left
                    recent
                        .frame(width: 640)
                }
                .padding(.top, DS.Space.l)
            }
            Spacer(minLength: 0)
            Text("Only the last \(SpinHistoryStore.tvDetailLimit) spins are kept on Apple TV.")
                .font(.system(size: 24))
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 80)
        .padding(.top, DS.Space.m)
        .padding(.bottom, DS.Space.l)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.stats")
        .defaultFocus($settingsFocused, true)
        .onAppear { TVFocus.soon { settingsFocused = true } }
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxl) {
            HStack(spacing: DS.Space.l) {
                statCard(value: "\(snap.totalSpins)", caption: snap.totalSpins == 1 ? "spin" : "spins")
                    .accessibilityIdentifier("tv.stats.spins")
                statCard(
                    value: snap.mostSpunCategory.flatMap { catalog?.category(withId: $0.id)?.name } ?? "—",
                    caption: snap.mostSpunCategory.map { "top category  ×\($0.count)" } ?? "top category"
                )
                statCard(
                    value: mine.averageStars.map { String(format: "%.1f", $0) } ?? "—",
                    caption: "your average",
                    star: mine.averageStars != nil
                )
                .accessibilityIdentifier("tv.stats.average")
            }
            if !snap.categoryBreakdown.isEmpty {
                Text("Spins by category")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(theme.text)
                VStack(spacing: DS.Space.m) {
                    let maxCount = snap.categoryBreakdown.first?.count ?? 1
                    ForEach(snap.categoryBreakdown, id: \.id) { row in
                        categoryRow(row, maxCount: maxCount)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statCard(value: String, caption: String, star: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(value)
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if star {
                    Image(systemName: "star.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Brand.jackpotGold)
                }
            }
            Text(caption)
                .font(.system(size: 24))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
    }

    private func categoryRow(_ row: CountedID, maxCount: Int) -> some View {
        let category = catalog?.category(withId: row.id)
        let width = max(24, CGFloat(row.count) / CGFloat(max(maxCount, 1)) * 520)
        return HStack(spacing: DS.Space.l) {
            Text(category?.name ?? row.id)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(theme.text)
                .frame(width: 200, alignment: .leading)
                .lineLimit(1)
            Capsule()
                .fill(Color(hex: category?.displayHex ?? "#8E8E93"))
                .frame(width: width, height: 18)
            Spacer(minLength: DS.Space.s)
            Text("\(row.count)")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Recent spins")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(theme.text)
            if snap.recent.isEmpty {
                Text("No spins yet")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
            } else {
                ScrollView {
                    VStack(spacing: DS.Space.m) {
                        ForEach(snap.recent) { spin in
                            if let movie = catalog?.movie(withId: spin.movieId) {
                                Button { onOpenMovie(movie) } label: { recentRow(spin, movie: movie) }
                                    .buttonStyle(TVRowButtonStyle())
                                    .accessibilityIdentifier("tv.stats.spin.\(movie.id)")
                            }
                        }
                    }
                }
            }
        }
    }

    private func recentRow(_ spin: SpinResult, movie: Movie) -> some View {
        let category = catalog?.category(withId: spin.categoryId)
        return HStack(spacing: DS.Space.l) {
            Circle()
                .fill(Color(hex: category?.displayHex ?? "#8E8E93"))
                .frame(width: 16, height: 16)
            Text(movie.title)
                .font(.system(size: 30, weight: .bold))
                .lineLimit(1)
            Spacer(minLength: DS.Space.s)
            Text("\(category?.name ?? spin.categoryId) · \(TVFormat.spinWhen(spin.timestamp))")
                .font(.system(size: 24))
                .lineLimit(1)
        }
    }
}
