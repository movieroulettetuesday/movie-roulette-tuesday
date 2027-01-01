import SwiftUI
import MRTCore
import MRTShared

/// 1.3 Spin options on Apple TV. Same stored options, copy and rules as iPhone
/// (MRTCore `SpinOptions` / `SpinPlanner`, key `spinOptions.v1`), shown as a
/// focus-driven full-screen panel: each row is a button that flips its switch,
/// Menu or Done goes back to the wheel.
enum TVSpinOptions {
    /// The options as stored on this Apple TV.
    static func stored(_ defaults: UserDefaults = .standard) -> SpinOptions {
        SpinOptions(serialized: defaults.string(forKey: SpinOptions.storageKey) ?? "")
    }

    /// What applies to the next spin (Personalize and My Services gating, as on iPhone).
    @MainActor
    static func effective(defaults: UserDefaults = .standard, personalize: Bool? = nil) -> SpinOptions.Effective {
        let services = MyServices(serialized: defaults.string(forKey: MyServices.storageKey) ?? "")
        return stored(defaults).effective(personalize: personalize ?? TasteStore.shared.local.personalize,
                                          hasServices: !services.isEmpty)
    }

    /// Titles of the options that are on, for the Roulette screen's indicator.
    static func activeLabels(_ options: SpinOptions.Effective) -> [String] {
        [options.spinForMe ? SpinOptions.Copy.spinForMe : nil,
         options.includeRewatches ? SpinOptions.Copy.includeRewatches : nil,
         options.onlyMyServices ? SpinOptions.Copy.onlyMyServices : nil].compactMap { $0 }
    }

    /// The spin context the shared view model reads at the start of each spin
    /// (same inputs as iPhone `RouletteView.installSpinContext`). Classic when every option is off.
    @MainActor
    static func context(model: RouletteViewModel?, ratings: PersonalRatings,
                        defaults: UserDefaults = .standard, now: Date = Date()) -> RouletteViewModel.SpinContext {
        let services = MyServices(serialized: defaults.string(forKey: MyServices.storageKey) ?? "")
        let local = TasteStore.shared.local
        let options = stored(defaults).effective(personalize: local.personalize, hasServices: !services.isEmpty)
        guard !options.isClassic, let catalog = model?.catalog else { return .classic }
        var context = RouletteViewModel.SpinContext(options: options, services: services)
        if options.spinForMe {
            context.taste = TasteInputs.state(local: local, ratings: ratings, recentSpins: model?.history.results ?? [],
                                              serviceNames: TasteInputs.serviceNames(services, catalog: catalog), now: now)
            context.nowDay = TasteInputs.dayNumber(now)
            context.halfStars = Dictionary(ratings.entries.compactMap { k, v in v.halfStars.map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
            context.watched = Set(ratings.entries.keys.filter { ratings.status(for: $0) == .watched })
        }
        return context
    }

    /// UI tests share the simulator's UserDefaults: start from the defaults (all off),
    /// or from `-MRTSpinOptions <serialized>` when given. Real launches keep the user's choice.
    static func resetForUITests(arguments: [String] = ProcessInfo.processInfo.arguments,
                                defaults: UserDefaults = .standard) {
        guard arguments.contains("-MRTUITest") else { return }
        defaults.removeObject(forKey: SpinOptions.storageKey)
        if let i = arguments.firstIndex(of: "-MRTSpinOptions"), i + 1 < arguments.count {
            defaults.set(arguments[i + 1], forKey: SpinOptions.storageKey)
        }
    }
}

struct TVSpinOptionsView: View {
    let personalize: Bool
    let hasServices: Bool
    var onDone: () -> Void

    @AppStorage(SpinOptions.storageKey) private var raw = ""
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Row?

    private enum Row: Hashable { case spinForMe, rewatches, services, done }

    private var theme: TVTheme { TVTheme(scheme: scheme) }
    private var options: SpinOptions { SpinOptions(serialized: raw) }

    private func flip(_ key: WritableKeyPath<SpinOptions, Bool>) {
        var o = options
        o[keyPath: key] = !o[keyPath: key]
        raw = o.serialized
    }

    var body: some View {
        ZStack {
            TVBackground()
            // 1.4: dark Liquid Glass panel behind the options (tvOS 26+); rows stay opaque.
            tvGlassPanel
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                Text(SpinOptions.Copy.title)
                    .font(.system(size: 76, weight: .bold))
                    .foregroundStyle(theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, DS.Space.l)
                if personalize {
                    row(SpinOptions.Copy.spinForMe, SpinOptions.Copy.spinForMeSubtitle,
                        on: options.spinForMe, enabled: true, id: "tv.spinOptions.spinForMe", row: .spinForMe) {
                        flip(\.spinForMe)
                    }
                    row(SpinOptions.Copy.includeRewatches, SpinOptions.Copy.includeRewatchesSubtitle,
                        on: options.spinForMe && options.includeRewatches, enabled: options.spinForMe,
                        id: "tv.spinOptions.rewatches", row: .rewatches) {
                        flip(\.includeRewatches)
                    }
                } else {
                    Text(SpinOptions.Copy.personalizeOff)
                        .font(.system(size: 32))
                        .foregroundStyle(theme.secondary)
                        .padding(.vertical, DS.Space.l)
                        .accessibilityIdentifier("tv.spinOptions.personalizeOff")
                }
                if hasServices {
                    row(SpinOptions.Copy.onlyMyServices, SpinOptions.Copy.onlyMyServicesSubtitle,
                        on: options.onlyMyServices, enabled: true, id: "tv.spinOptions.services", row: .services) {
                        flip(\.onlyMyServices)
                    }
                } else {
                    row(SpinOptions.Copy.onlyMyServices, "Pick your services in Settings › Personalization first",
                        on: false, enabled: false, id: "tv.spinOptions.services", row: .services) {}
                }
                Text(SpinOptions.Copy.footer)
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondary)
                    .padding(.top, DS.Space.l)
                    .accessibilityIdentifier("tv.spinOptions.footer")
                Button(action: onDone) { Text(SpinOptions.Copy.done) }
                    .buttonStyle(TVPillButtonStyle(width: 360, height: 104, fontSize: 36))
                    .focused($focus, equals: .done)
                    .accessibilityIdentifier("tv.spinOptions.done")
                    .padding(.top, DS.Space.xxl)
            }
            .frame(width: 1240, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv.spinOptions")
        .defaultFocus($focus, personalize ? Row.spinForMe : (hasServices ? Row.services : Row.done))
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                if focus == nil { focus = personalize ? .spinForMe : (hasServices ? .services : .done) }
            }
        }
        .onExitCommand(perform: onDone)
    }

    @ViewBuilder
    private var tvGlassPanel: some View {
        if #available(tvOS 26.0, *) {
            Color.clear
                .glassEffect(.regular.tint(Color.black.opacity(0.3)),
                             in: RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
                .frame(width: 1400)
                .padding(.vertical, 60)
                .accessibilityHidden(true)
        }
    }

    private func row(_ title: String, _ subtitle: String, on: Bool, enabled: Bool,
                     id: String, row: Row, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(title).font(.system(size: 40, weight: .semibold))
                    Text(subtitle).font(.system(size: 28)).opacity(0.75)
                }
                Spacer()
                TVToggleMark(on: on)
            }
            .opacity(enabled ? 1 : 0.72)
        }
        .buttonStyle(TVRowButtonStyle())
        .disabled(!enabled)
        .focused($focus, equals: row)
        .accessibilityIdentifier(id)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}
