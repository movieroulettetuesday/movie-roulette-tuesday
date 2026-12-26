import SwiftUI
import MRTCore
import MRTShared

/// Write to the Show on Apple TV. Send posts listener mail to the show’s
/// server (`POST /v1/mail`).
struct TVListenerMailView: View {
    var onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(CommunityService.self) private var community
    @FocusState private var focused: Field?
    @State private var draft = InAppListenerMail()
    @State private var sending = false
    @State private var sent = false
    @State private var errorMessage: String?

    private enum Field: Hashable { case subject, message, credit, send, done }

    private var theme: TVTheme { TVTheme(scheme: scheme) }

    var body: some View {
        ZStack {
            Color.black.opacity(scheme == .dark ? 0.45 : 0.25).ignoresSafeArea()
            copy
                .padding(56)
                .background(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous).fill(theme.card))
                .padding(.horizontal, 160)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.screen.mail")
        .defaultFocus($focused, .subject)
        .onAppear { TVFocus.soon { focused = .subject } }
        .onExitCommand(perform: onClose)
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text("Write to the Show")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(theme.text)
            Text("Messages are sent to the show’s server.")
                .font(.system(size: 26))
                .foregroundStyle(theme.secondary)
                .accessibilityIdentifier("tv.mail.privacy")
            TextField("Subject (optional)", text: $draft.subject)
                .focused($focused, equals: .subject)
                .accessibilityIdentifier("tv.mail.subject")
                .onChange(of: draft.subject) { _, value in
                    let capped = InAppListenerMail.capped(value, to: InAppListenerMail.subjectLimit)
                    if capped != value { draft.subject = capped }
                }
            TextField("Message", text: $draft.message, axis: .vertical)
                .lineLimit(4...8)
                .focused($focused, equals: .message)
                .accessibilityIdentifier("tv.mail.message")
                .onChange(of: draft.message) { _, value in
                    let capped = InAppListenerMail.capped(value, to: InAppListenerMail.messageLimit)
                    if capped != value { draft.message = capped }
                }
            Text(messageCounter)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(draft.trimmedMessage.count > InAppListenerMail.messageLimit ? Color.orange : theme.secondary)
                .accessibilityIdentifier("tv.mail.counter")
            TextField("Your Name / Credit (optional)", text: $draft.creditName)
                .focused($focused, equals: .credit)
                .accessibilityIdentifier("tv.mail.credit")
                .onChange(of: draft.creditName) { _, value in
                    let capped = InAppListenerMail.capped(value, to: InAppListenerMail.nameLimit)
                    if capped != value { draft.creditName = capped }
                }
            if sent {
                Text("Thanks — your message is on the show’s server.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.teal)
                    .accessibilityIdentifier("tv.mail.sent")
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 26))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("tv.mail.error")
            } else if draft.trimmedMessage.isEmpty {
                Text("A message is required.")
                    .font(.system(size: 26))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("tv.mail.validation")
            }
            HStack {
                Spacer()
                Button(sending ? "Sending…" : "Send") {
                    Task { await send() }
                }
                .buttonStyle(TVPillButtonStyle(width: 200, height: 84, fontSize: 34))
                .focused($focused, equals: .send)
                .disabled(sending || sent)
                .accessibilityIdentifier("tv.mail.send")
                Button("Done", action: onClose)
                    .buttonStyle(TVPillButtonStyle(width: 200, height: 84, fontSize: 34))
                    .focused($focused, equals: .done)
                    .accessibilityIdentifier("tv.mail.done")
            }
            .padding(.top, DS.Space.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var messageCounter: String {
        "\(draft.message.count.formatted()) / \(InAppListenerMail.messageLimit.formatted())"
    }

    private func send() async {
        errorMessage = nil
        sending = true
        defer { sending = false }
        if let error = await community.submitMail(draft) {
            errorMessage = error
        } else {
            sent = true
        }
    }
}
