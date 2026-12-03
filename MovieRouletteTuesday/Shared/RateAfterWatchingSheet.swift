import SwiftUI
import MRTCore
import MRTShared

/// "How was it?" after marking a movie watched (1.2). Saved on this device; Not Now just closes.
struct RateAfterWatchingSheet: View {
    let movie: Movie
    var save: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var halfStars: Int?

    var body: some View {
        VStack(spacing: DS.Space.l) {
            Text("How Was \(movie.title)?").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text("Your rating tunes For You. It stays on this device.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            StarRatingView(halfStars: halfStars, font: .largeTitle, tint: .orange) { halfStars = $0 }
                .accessibilityIdentifier("rate-after-stars")
            HStack {
                Button("Not Now") { dismiss() }.dsSecondaryButton()
                    .accessibilityIdentifier("rate-after-not-now")
                Button("Save") { if let h = halfStars { save(h) }; dismiss() }
                    .dsPrimaryButton()
                    .disabled(halfStars == nil)
                    .accessibilityIdentifier("rate-after-save")
            }
        }
        .padding(DS.Space.xl)
        .presentationDetents([.height(300)])
    }
}
