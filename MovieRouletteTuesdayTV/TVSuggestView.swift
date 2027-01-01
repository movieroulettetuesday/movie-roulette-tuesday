import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import MRTCore
import MRTShared

/// Suggest a movie on Apple TV. Send posts to the show’s server
/// (`POST /v1/suggestions`). The QR code still opens the Buzzsprout fan-mail
/// page so a phone can send the same pick.
struct TVSuggestView: View {
    var url: URL
    var onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(CommunityService.self) private var community
    @FocusState private var focused: Field?
    @State private var codeImage: UIImage?
    @State private var draft = InAppSuggestion(title: "")
    @State private var sending = false
    @State private var sent = false
    @State private var errorMessage: String?

    private enum Field: Hashable { case title, note, credit, send, done }

    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        ZStack {
            Color.black.opacity(scheme == .dark ? 0.45 : 0.25).ignoresSafeArea()
            HStack(alignment: .center, spacing: 56) {
                qr
                copy
            }
            .padding(56)
            .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
            .padding(.horizontal, 80)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.suggest")
        .defaultFocus($focused, .title)
        .onAppear {
            if codeImage == nil { codeImage = Self.code(for: url.absoluteString) }
            TVFocus.soon { focused = .title }
        }
        .onExitCommand(perform: onClose)
    }

    private var qr: some View {
        ZStack {
            if let image = codeImage {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(DS.Space.l)
            }
            Circle()
                .fill(Brand.teal)
                .frame(width: 64, height: 64)
                .overlay(Image(systemName: "film").font(.system(size: 28, weight: .bold)).foregroundStyle(.white))
        }
        .frame(width: 360, height: 360)
        .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(Color.white))
        .accessibilityLabel("QR code")
        .accessibilityIdentifier("tv.suggest.qr")
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Suggest a movie")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(theme.text)
            Text("Sends anonymously to the show’s server. You can also scan the code on your phone.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
            TextField("Movie title", text: $draft.title)
                .focused($focused, equals: .title)
                .accessibilityIdentifier("tv.suggest.title")
            TextField("Note (optional)", text: $draft.note)
                .focused($focused, equals: .note)
                .accessibilityIdentifier("tv.suggest.note")
            TextField("Credit me as (optional)", text: $draft.creditName)
                .focused($focused, equals: .credit)
                .accessibilityIdentifier("tv.suggest.credit")
            if sent {
                Text("Thanks — your suggestion is on the show’s server.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.teal)
                    .accessibilityIdentifier("tv.suggest.sent")
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 26))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("tv.suggest.error")
            }
            HStack {
                Text(displayHost)
                    .font(.system(size: 24))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .accessibilityLabel("Fan mail form, \(displayHost)")
                    .accessibilityIdentifier("tv.suggest.url")
                Spacer()
                Button(sending ? "Sending…" : "Send") {
                    Task { await send() }
                }
                .buttonStyle(TVPillButtonStyle(width: 200, height: 84, fontSize: 34))
                .focused($focused, equals: .send)
                .disabled(sending || sent)
                .accessibilityIdentifier("tv.suggest.send")
                Button("Done", action: onClose)
                    .buttonStyle(TVPillButtonStyle(width: 200, height: 84, fontSize: 34))
                    .focused($focused, equals: .done)
                    .accessibilityIdentifier("tv.suggest.done")
            }
            .padding(.top, DS.Space.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func send() async {
        errorMessage = nil
        sending = true
        defer { sending = false }
        if let error = await community.submitSuggestion(draft) {
            errorMessage = error
        } else {
            sent = true
        }
    }

    private var displayHost: String {
        let host = url.host?.replacingOccurrences(of: "www.", with: "") ?? "buzzsprout.com"
        let path = url.path
        return host + path
    }

    static let fallbackURL = URL(string: "https://www.buzzsprout.com/2117292/fan_mail")!

    static func fanMailURL(in episodes: [PodcastEpisode]) -> URL {
        episodes.compactMap(\.fanMailURL).first ?? fallbackURL
    }

    private static func code(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "Q"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 14, y: 14))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
