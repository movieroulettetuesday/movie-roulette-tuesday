import SwiftUI
import MRTCore

/// 1.3 Spin options sheet (approved mockup rewatch.png frame 2; copy and rules
/// match Android #40, plan-1.3/spin-options-spec.md). Stored on this device only,
/// outside the taste state, so Reset My Taste keeps them.
struct SpinOptionsSheet: View {
    let personalize: Bool
    let hasServices: Bool
    @AppStorage(SpinOptions.storageKey) private var raw = ""
    @Environment(\.dismiss) private var dismiss

    private var options: SpinOptions { SpinOptions(serialized: raw) }

    private func binding(_ key: WritableKeyPath<SpinOptions, Bool>) -> Binding<Bool> {
        Binding(get: { options[keyPath: key] },
                set: { var o = options; o[keyPath: key] = $0; raw = o.serialized })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if personalize {
                        row(SpinOptions.Copy.spinForMe, SpinOptions.Copy.spinForMeSubtitle,
                            isOn: binding(\.spinForMe), id: "spin-options-spin-for-me")
                        row(SpinOptions.Copy.includeRewatches, SpinOptions.Copy.includeRewatchesSubtitle,
                            isOn: binding(\.includeRewatches), id: "spin-options-rewatches")
                            .disabled(!options.spinForMe)
                    } else {
                        Text(SpinOptions.Copy.personalizeOff)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("spin-options-personalize-off")
                    }
                    if hasServices {
                        row(SpinOptions.Copy.onlyMyServices, SpinOptions.Copy.onlyMyServicesSubtitle,
                            isOn: binding(\.onlyMyServices), id: "spin-options-services")
                    } else {
                        row(SpinOptions.Copy.onlyMyServices, SpinOptions.Copy.onlyMyServicesNoServices,
                            isOn: .constant(false), id: "spin-options-services")
                            .disabled(true)
                    }
                } footer: {
                    Text(SpinOptions.Copy.footer)
                }
            }
            .lgSheetChrome()
            .navigationTitle(SpinOptions.Copy.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(SpinOptions.Copy.done) { dismiss() }
                        .accessibilityIdentifier("spin-options-done")
                }
            }
        }
    }

    private func row(_ title: String, _ subtitle: String, isOn: Binding<Bool>, id: String) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier(id)
    }
}

@MainActor
enum SpinOptionsStorage {
    private static var didReset = false
    /// UI tests start from the defaults (all off); real launches keep what the user chose.
    static func resetForUITestsOnce() {
        guard !didReset else { return }
        didReset = true
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-MRTUITest") else { return }
        UserDefaults.standard.removeObject(forKey: SpinOptions.storageKey)
        if let i = args.firstIndex(of: "-MRTSpinOptions"), i + 1 < args.count {
            UserDefaults.standard.set(args[i + 1], forKey: SpinOptions.storageKey)
        }
    }
}
