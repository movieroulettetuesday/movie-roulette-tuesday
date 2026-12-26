import SwiftUI
import MRTCore

/// "Write to the Show": one sheet. Send posts listener mail to the show's server.
struct ListenerMailSheet: View {
    var onSent: () -> Void = {}
    /// True when Settings pushes this form instead of presenting a sheet.
    var embedsInParentNavigation = false
    @Environment(\.dismiss) private var dismiss
    @Environment(CommunityService.self) private var community

    @State private var draft = ListenerMail()
    @State private var sending = false
    @State private var errorMessage: String?
    @State private var sent = false

    private var communityUnavailable: Bool {
        switch community.accountStatus {
        case .noAccount, .unavailable: return true
        case .unknown, .available: return false
        }
    }

    private var canSend: Bool { draft.isValid && !sending }

    var body: some View {
        Group {
            if embedsInParentNavigation {
                form
            } else {
                NavigationStack { form }
                    .dsResizableSheet()
            }
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField("Subject", text: $draft.subject, prompt: Text("Optional"))
                    .accessibilityIdentifier("mail-subject")
            } header: {
                Text("Subject (optional)")
            } footer: {
                counter(
                    count: draft.subjectCount,
                    limit: ListenerMail.subjectLimit,
                    approaching: draft.subjectCount >= ListenerMail.subjectLimit - 20 && draft.subjectCount <= ListenerMail.subjectLimit,
                    over: draft.subjectCount > ListenerMail.subjectLimit || draft.trimmedSubject.count > ListenerMail.subjectLimit
                )
                .accessibilityIdentifier("mail-subject-counter")
            }

            Section {
                TextField("Your message", text: $draft.message, prompt: Text("What should the hosts hear?"), axis: .vertical)
                    .lineLimit(6...12)
                    .accessibilityIdentifier("mail-message")
            } header: {
                Text("Message")
            } footer: {
                counter(
                    count: draft.messageCount,
                    limit: ListenerMail.messageLimit,
                    approaching: draft.isApproachingMessageLimit,
                    over: draft.isOverMessageLimit
                )
                .accessibilityIdentifier("mail-message-counter")
            }

            Section {
                TextField("Your name / credit", text: $draft.creditName, prompt: Text("e.g. “Laura from Ohio”"))
                    .accessibilityIdentifier("mail-credit")
            } header: {
                Text("Your Name / Credit (optional)")
            } footer: {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("How you’d like to be credited if this is read on the show.")
                    counter(
                        count: draft.creditNameCount,
                        limit: ListenerMail.nameLimit,
                        approaching: draft.creditNameCount >= ListenerMail.nameLimit - 10 && draft.creditNameCount <= ListenerMail.nameLimit,
                        over: draft.creditNameCount > ListenerMail.nameLimit || draft.trimmedCreditName.count > ListenerMail.nameLimit
                    )
                    .accessibilityIdentifier("mail-credit-counter")
                }
            }

            if sent {
                Section {
                    Label("Thanks! Your message was sent.", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("mail-success")
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: communityUnavailable ? "wifi.slash" : "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("mail-error")
                }
            }

            Section {
                Text("Messages are sent to the show’s server. Only what you type here is sent.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mail-privacy")
            }
        }
        .cleanProSheetScreen()
        .navigationTitle("Write to the Show")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if sent, !embedsInParentNavigation {
                ToolbarItem(placement: .cancellationAction) {
                    SheetDoneButton { dismiss() }
                }
            } else if !embedsInParentNavigation {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Cancel", systemImage: "xmark")
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: send) {
                    Label(sending ? "Sending" : "Send", systemImage: "paperplane.fill")
                }
                .fontWeight(.semibold)
                .disabled(!canSend)
                .accessibilityIdentifier("mail-send")
            }
        }
        .task {
            await community.refreshAccountStatus()
            if communityUnavailable, errorMessage == nil {
                errorMessage = "Couldn’t reach the show’s server. Try again later."
            }
        }
    }

    private func counter(count: Int, limit: Int, approaching: Bool, over: Bool) -> some View {
        Text("\(count.formatted()) / \(limit.formatted())")
            .monospacedDigit()
            .foregroundStyle(over ? Color.red : (approaching ? Color.orange : Color.secondary))
            .fontWeight(over || approaching ? .semibold : .regular)
    }

    private func send() {
        guard canSend else { return }
        sending = true
        errorMessage = nil
        sent = false
        let mail = draft
        Task {
            let error = await community.submitMail(mail)
            sending = false
            if let error {
                errorMessage = error
            } else {
                draft = ListenerMail()
                sent = true
                onSent()
            }
        }
    }
}

/// Movies-tab entry, matching `SuggestMovieRow`.
struct ListenerMailRow: View {
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        Button(action: action) {
            let icon = Image(systemName: "envelope.open")
                .font(.title2).foregroundStyle(Brand.teal)
            let texts = VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("Write to the Show").font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text("Send listener mail the hosts can read on air").font(.caption).foregroundStyle(.secondary)
            }
            let chevron = Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: DS.Space.s) {
                        VStack(alignment: .leading, spacing: DS.Space.s) { icon; texts }
                        Spacer(minLength: 0)
                        chevron
                    }
                } else {
                    HStack(spacing: DS.Space.l) {
                        icon.frame(width: 40)
                        texts
                        Spacer()
                        chevron
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Write to the Show")
        .accessibilityHint("Send listener mail the hosts can read on air")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("listener-mail-row")
    }
}

#Preview {
    ListenerMailSheet()
        .environment(CommunityService.preview())
}
