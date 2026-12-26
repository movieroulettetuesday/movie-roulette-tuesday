import Foundation
import Observation
import MRTCore
import MRTShared

/// App-side state for anonymous polls + listener ratings. Talks to any
/// `CommunityStore` (CloudKit in the app, in-memory in previews), keeps a
/// small local cache of what *this device* submitted, and caches fetched
/// results briefly so tab switches don't hit iCloud every time.
@MainActor
@Observable
final class CommunityService {
    private struct LocalSubmission<V: Codable>: Codable {
        var value: V
        var recordName: String
    }

    private(set) var accountStatus: CommunityAccountStatus = .unknown
    private(set) var pollResults: [String: PollResults] = [:]
    private(set) var ratingAggregates: [String: RatingAggregate] = [:]
    /// Keys currently loading/submitting (poll ids or movie ids).
    private(set) var busy: Set<String> = []
    /// Last error per poll id / movie id.
    private(set) var errors: [String: String] = [:]

    /// Local "votedPolls" cache: pollId -> option id (+ record name).
    private var votedPolls: [String: LocalSubmission<String>] = [:]
    /// movieId -> half-stars (1...10) this device submitted to the listener average.
    private var listenerRatings: [String: LocalSubmission<Int>] = [:]
    /// A cleared listener rating. Kept until iCloud has dropped the record so a
    /// stale query or a relaunch cannot put the old stars back.
    private struct Withdrawal: Codable, Equatable {
        var recordName: String
        var deleteSucceeded: Bool
    }
    private var withdrawals: [String: Withdrawal] = [:]
    /// Bumped on submit and withdraw. An older in-flight save or delete checks
    /// this before it touches local state, and a stale delete puts a newer
    /// rating back on the server.
    private var ratingGeneration: [String: Int] = [:]

    private(set) var pollOverrides: PollOverrides?

    private let store: any CommunityStore
    private let pollsRefresher: RemoteResourceRefresher<PollOverrides>?
    @ObservationIgnored private var pollsRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastPollsRefresh: ContinuousClock.Instant?
    static let pollsRefreshMinInterval: Duration = .seconds(15)
    private let defaults: UserDefaults
    @ObservationIgnored private var pollCache = TimedCache<String, [String: String]>(ttl: 60)
    @ObservationIgnored private var ratingCache = TimedCache<String, [String: Int]>(ttl: 60)
    @ObservationIgnored private var lastAccountCheck: Date?
    /// Set after rate limiting / quota errors; while active, cached results
    /// are shown instead of calling the service (no retry loops).
    @ObservationIgnored private var backoff = CommunityBackoff()
    /// Bulk listener-ratings read (launch / episode refresh): throttle + in-flight guard.
    @ObservationIgnored private var lastBulkRatingsRefresh: Date?
    @ObservationIgnored private var bulkRatingsInFlight = false
    /// When each movie's aggregate was last published by the per-movie path;
    /// a bulk result that started earlier never overwrites it.
    @ObservationIgnored private var ratingPublishedAt: [String: Date] = [:]
    static let bulkRatingsMinInterval: TimeInterval = 5 * 60

    private static let votedPollsKey = "community.votedPolls"
    /// Whole stars (before half-stars); migrated once to `listenerHalfStarsKey`.
    private static let listenerRatingsKey = "community.listenerRatings"
    /// JSON object, movie id -> `{ "value": Int, "recordName": String }` (that key order).
    /// Half-stars are 1...10. Clear removes the movie id. It does not store 0.
    private static let listenerHalfStarsKey = "community.listenerHalfStars"
    /// JSON object, movie id -> `{ "recordName": String, "deleteSucceeded": Bool }`
    /// (that key order). Local only, until the CloudKit record is gone. Not a server field.
    private static let withdrawalsKey = "community.withdrawnListenerRatings"

    init(
        store: any CommunityStore,
        defaults: UserDefaults = .standard,
        bundle: Bundle = .main,
        pollsCache: RemoteResourceCache? = nil,
        pollsRefresher: RemoteResourceRefresher<PollOverrides>? = nil
    ) {
        self.store = store
        self.defaults = defaults
        self.pollsRefresher = pollsRefresher
        self.pollOverrides = LocalRemoteResource.loadSync(
            cache: pollsCache,
            bundle: bundle,
            resourceName: "polls",
            decode: PollOverridesValidator.decodeValidated
        )
        votedPolls = Self.load(Self.votedPollsKey, from: defaults) ?? [:]
        if let half: [String: LocalSubmission<Int>] = Self.load(Self.listenerHalfStarsKey, from: defaults) {
            listenerRatings = half
        } else {
            let legacy: [String: LocalSubmission<Int>] = Self.load(Self.listenerRatingsKey, from: defaults) ?? [:]
            listenerRatings = legacy.compactMapValues { sub in
                HalfStars.fromLegacyStars(sub.value).map { LocalSubmission(value: $0, recordName: sub.recordName) }
            }
            if !legacy.isEmpty { save(listenerRatings, Self.listenerHalfStarsKey) }
        }
        withdrawals = Self.load(Self.withdrawalsKey, from: defaults) ?? [:]
        // Last known listener aggregates, so the first spin is weighted offline.
        ratingAggregates = ListenerRatingsSnapshot.load(from: defaults)?.aggregates ?? [:]
    }

    /// Refreshes `polls.json` from GitHub (throttled, best-effort).
    /// Failures keep the current cached/bundled poll overrides.
    func refreshRemotePolls(force: Bool = false) async {
        guard let pollsRefresher else { return }
        if let pollsRefreshTask { await pollsRefreshTask.value; return }
        let now = ContinuousClock.now
        if !force, let last = lastPollsRefresh, now - last < Self.pollsRefreshMinInterval { return }
        lastPollsRefresh = now
        let task = Task { [weak self] in
            guard let fresh = try? await pollsRefresher.refresh() else { return }
            guard let self, fresh != self.pollOverrides else { return }
            self.pollOverrides = fresh
        }
        pollsRefreshTask = task
        await task.value
        pollsRefreshTask = nil
    }

    // MARK: Account

    func refreshAccountStatus(force: Bool = false) async {
        if !force, let last = lastAccountCheck, Date().timeIntervalSince(last) < 30, accountStatus != .unknown { return }
        lastAccountCheck = Date()
        accountStatus = await store.accountStatus()
    }

    var accountMessage: String? {
        switch accountStatus {
        case .unknown, .available: return nil
        case .noAccount:
            #if os(tvOS)
            return "The show’s server isn’t available right now. Results may still load."
            #else
            return "Sign in to iCloud in Settings to vote or rate."
            #endif
        case .unavailable(let message): return message
        }
    }

    // MARK: Polls

    func poll(forEpisode guid: String, show: ShowInfo) -> PollDefinition {
        PollFactory.poll(forEpisode: guid, hosts: show.hosts, overrides: pollOverrides)
    }

    func myVote(for poll: PollDefinition) -> String? { votedPolls[poll.id]?.value }

    /// Results are shown after voting, or to people who can't vote (not
    /// signed in), so they still see how listeners voted.
    func canSeeResults(_ poll: PollDefinition) -> Bool {
        if myVote(for: poll) != nil { return true }
        switch accountStatus {
        case .noAccount, .unavailable: return true
        case .available, .unknown: return false
        }
    }

    func loadPoll(_ poll: PollDefinition, force: Bool = false) async {
        await refreshAccountStatus()
        // Reinstalled / new device: recover this user's vote from iCloud.
        if accountStatus.canWrite, votedPolls[poll.id] == nil,
           let option = try? await store.myVote(pollId: poll.id) {
            votedPolls[poll.id] = LocalSubmission(
                value: option, recordName: ""  // name unknown here; merge isn't needed for an indexed vote
            )
            save(votedPolls, Self.votedPollsKey)
        }
        guard canSeeResults(poll) else { return }
        await fetchPollResults(poll, force: force)
    }

    func vote(_ poll: PollDefinition, option: PollOption) async {
        guard poll.options.contains(option), !busy.contains(poll.id) else { return }
        if let blocked = backoffMessage() { errors[poll.id] = blocked; return }
        busy.insert(poll.id)
        defer { busy.remove(poll.id) }
        await refreshAccountStatus()
        guard accountStatus.canWrite else {
            errors[poll.id] = accountMessage ?? CommunityError.notSignedIn.localizedDescription
            return
        }
        do {
            let name = try await store.submitVote(pollId: poll.id, option: option.id)
            votedPolls[poll.id] = LocalSubmission(value: option.id, recordName: name)
            save(votedPolls, Self.votedPollsKey)
            errors[poll.id] = nil
            pollCache.invalidate(poll.id)
            await fetchPollResults(poll, force: true)
        } catch {
            guard let message = handle(error) else { return }
            errors[poll.id] = message
        }
    }

    private func fetchPollResults(_ poll: PollDefinition, force: Bool) async {
        if !force, let cached = pollCache.value(for: poll.id) {
            publish(poll, votes: cached)
            return
        }
        if let blocked = backoffMessage() {
            errors[poll.id] = blocked
            if let stale = pollCache.staleValue(for: poll.id) { publish(poll, votes: stale) }
            return
        }
        busy.insert(poll.id)
        defer { busy.remove(poll.id) }
        do {
            let votes = try await store.fetchVotes(pollId: poll.id)
            pollCache.insert(votes, for: poll.id)
            errors[poll.id] = nil
            publish(poll, votes: votes)
        } catch {
            guard let message = handle(error) else { return }
            errors[poll.id] = message
            if let stale = pollCache.staleValue(for: poll.id) { publish(poll, votes: stale) }
        }
    }

    private func publish(_ poll: PollDefinition, votes: [String: String]) {
        let merged = CommunityMerge.merging(votes, own: Self.own(votedPolls[poll.id]))
        pollResults[poll.id] = PollResults.tally(poll: poll, votes: merged.values)
    }

    // MARK: Listener ratings

    /// Cached listener averages in stars (movie id -> average), for the
    /// infamous jackpot weighting. Only movies loaded this session; no fetch.
    var listenerAverages: [String: Double] { ratingAggregates.compactMapValues(\.average) }

    /// Half-stars this device shared for the movie.
    func myListenerRating(movieId: String) -> Int? { listenerRatings[movieId]?.value }

    func loadRating(movieId: String, force: Bool = false) async {
        await refreshAccountStatus()
        if listenerRatings[movieId] == nil, withdrawals[movieId] != nil {
            await retryWithdrawal(movieId: movieId)
        } else if accountStatus.canWrite, listenerRatings[movieId] == nil,
                  let half = try? await store.myRating(movieId: movieId) {
            listenerRatings[movieId] = LocalSubmission(value: half, recordName: "")
            save(listenerRatings, Self.listenerHalfStarsKey)
        }
        if !force, let cached = ratingCache.value(for: movieId) {
            publishRating(movieId, ratings: cached)
            return
        }
        if let blocked = backoffMessage() {
            errors[movieId] = blocked
            if let stale = ratingCache.staleValue(for: movieId) { publishRating(movieId, ratings: stale) }
            return
        }
        busy.insert(movieId)
        defer { busy.remove(movieId) }
        do {
            let ratings = try await store.fetchRatings(movieId: movieId)
            ratingCache.insert(ratings, for: movieId)
            // A failed withdraw keeps its message until the server record is gone.
            // A successful fetch of everyone else's ratings is not that.
            if withdrawals[movieId]?.deleteSucceeded ?? true {
                errors[movieId] = nil
            }
            publishRating(movieId, ratings: ratings)
        } catch {
            guard let message = handle(error) else { return }
            errors[movieId] = message
            if let stale = ratingCache.staleValue(for: movieId) { publishRating(movieId, ratings: stale) }
        }
    }

    func submitListenerRating(movieId: String, halfStars: Int) async {
        guard HalfStars.range.contains(halfStars), !busy.contains(movieId) else { return }
        if let blocked = backoffMessage() { errors[movieId] = blocked; return }
        busy.insert(movieId)
        await refreshAccountStatus()
        guard accountStatus.canWrite else {
            busy.remove(movieId)
            errors[movieId] = accountMessage ?? CommunityError.notSignedIn.localizedDescription
            return
        }
        let generation = bumpRatingGeneration(movieId)
        // A new rating replaces a clear. Drop the tombstone before the save
        // so a refresh doesn't strip this record.
        if withdrawals[movieId] != nil {
            withdrawals[movieId] = nil
            saveWithdrawals()
        }
        defer { busy.remove(movieId) }
        do {
            let name = try await store.submitRating(movieId: movieId, halfStars: halfStars)
            guard ratingGeneration[movieId] == generation else { return }
            listenerRatings[movieId] = LocalSubmission(value: halfStars, recordName: name)
            save(listenerRatings, Self.listenerHalfStarsKey)
            errors[movieId] = nil
            ratingCache.invalidate(movieId)
        } catch {
            if let message = handle(error) { errors[movieId] = message }
            return
        }
        guard ratingGeneration[movieId] == generation else { return }
        await loadRating(movieId: movieId, force: true)
    }

    /// Removes the shared listener rating for `movieId` and keeps it from
    /// coming back on the next launch or the next iCloud fetch. Personal
    /// watched / watchlist state is not touched here.
    func withdrawListenerRating(movieId: String) async {
        let generation = bumpRatingGeneration(movieId)
        let previous = listenerRatings[movieId]
        let hadShared = previous != nil || withdrawals[movieId] != nil
        listenerRatings[movieId] = nil
        save(listenerRatings, Self.listenerHalfStarsKey)
        var withdrawal = withdrawals[movieId] ?? Withdrawal(recordName: "", deleteSucceeded: false)
        if let known = previous?.recordName, !known.isEmpty { withdrawal.recordName = known }
        withdrawals[movieId] = withdrawal
        saveWithdrawals()
        if let cached = ratingCache.staleValue(for: movieId) {
            publishRating(movieId, ratings: cached)
        }
        await refreshAccountStatus()
        guard ratingGeneration[movieId] == generation else { return }
        guard accountStatus.canWrite else {
            if hadShared {
                errors[movieId] = accountMessage ?? CommunityError.notSignedIn.localizedDescription
            }
            return
        }
        if let blocked = backoffMessage() {
            errors[movieId] = blocked
            return
        }
        do {
            let name = try await store.deleteRating(movieId: movieId)
            guard ratingGeneration[movieId] == generation else {
                await restoreServerRatingIfNewer(movieId: movieId)
                return
            }
            withdrawals[movieId] = Withdrawal(recordName: name, deleteSucceeded: true)
            saveWithdrawals()
            errors[movieId] = nil
            ratingCache.invalidate(movieId)
        } catch {
            guard ratingGeneration[movieId] == generation else { return }
            if hadShared, let message = handle(error) { errors[movieId] = message }
            return
        }
        guard ratingGeneration[movieId] == generation else { return }
        await loadRating(movieId: movieId, force: true)
    }

    /// Finish a clear that couldn't reach iCloud last time. A successful delete
    /// plus a fetch that no longer contains the record drops the tombstone.
    private func retryWithdrawal(movieId: String) async {
        guard accountStatus.canWrite, listenerRatings[movieId] == nil, var withdrawal = withdrawals[movieId] else { return }
        if !withdrawal.deleteSucceeded {
            if let name = try? await store.deleteRating(movieId: movieId), listenerRatings[movieId] == nil {
                withdrawal.recordName = name
                withdrawal.deleteSucceeded = true
                withdrawals[movieId] = withdrawal
                saveWithdrawals()
            } else if listenerRatings[movieId] != nil {
                await restoreServerRatingIfNewer(movieId: movieId)
            }
        }
    }

    /// A delete that finished after the user rated again would wipe the new
    /// stars. Write the current rating back when that happens.
    private func restoreServerRatingIfNewer(movieId: String) async {
        guard let current = listenerRatings[movieId] else { return }
        withdrawals[movieId] = nil
        saveWithdrawals()
        if let name = try? await store.submitRating(movieId: movieId, halfStars: current.value) {
            listenerRatings[movieId] = LocalSubmission(value: current.value, recordName: name)
            save(listenerRatings, Self.listenerHalfStarsKey)
        }
    }

    private func bumpRatingGeneration(_ movieId: String) -> Int {
        let next = (ratingGeneration[movieId] ?? 0) + 1
        ratingGeneration[movieId] = next
        return next
    }

    private func saveWithdrawals() {
        save(withdrawals, Self.withdrawalsKey)
    }

    private func publishRating(_ movieId: String, ratings: [String: Int]) {
        let removed = withdrawals[movieId]?.recordName ?? ""
        let stripped = CommunityMerge.removing(ratings, recordNames: [removed])
        let merged = CommunityMerge.merging(stripped, own: Self.own(listenerRatings[movieId]))
        ratingAggregates[movieId] = RatingAggregate.from(halfStars: merged.values)
        ratingPublishedAt[movieId] = Date()
        if let withdrawal = withdrawals[movieId], withdrawal.deleteSucceeded,
           !withdrawal.recordName.isEmpty, ratings[withdrawal.recordName] == nil,
           listenerRatings[movieId] == nil {
            withdrawals[movieId] = nil
            saveWithdrawals()
        }
        saveRatingsSnapshot()
    }

    /// Reads every listener rating for `movieIds` in one bulk query (off the
    /// main actor, in the store) and updates `ratingAggregates` here on the
    /// main actor. Never blocks the UI and fails silently: on any error the
    /// cached aggregates stay as they are (the back-off window is still honoured).
    /// Throttled to once per `bulkRatingsMinInterval` unless `force`.
    func refreshAllListenerRatings(movieIds: [String], force: Bool = false, now: Date = Date()) async {
        guard !movieIds.isEmpty, !bulkRatingsInFlight, !backoff.isBlocked(now: now) else { return }
        if !force, let last = lastBulkRatingsRefresh, now.timeIntervalSince(last) < Self.bulkRatingsMinInterval { return }
        bulkRatingsInFlight = true
        defer { bulkRatingsInFlight = false }
        lastBulkRatingsRefresh = now
        let started = Date()
        var own: [String: ListenerRatingEntry] = [:]
        for (movieId, submission) in listenerRatings where !submission.recordName.isEmpty {
            own[submission.recordName] = ListenerRatingEntry(movieId: movieId, halfStars: submission.value)
        }
        let fetched: [String: RatingAggregate]?
        let removed = Set(withdrawals.values.map(\.recordName))
        do {
            fetched = try await ListenerRatingsSync.fetchAggregates(
                store: store, movieIds: movieIds, own: own, removedRecordNames: removed
            )
        } catch {
            _ = handle(error) // back-off bookkeeping only; nothing is shown
            fetched = nil
        }
        guard let fetched else { return }
        let newer = Set(ratingPublishedAt.filter { $0.value >= started }.keys)
        ratingAggregates = ListenerRatingsSync.applying(fetched, to: ratingAggregates, skipping: newer.union(busy))
        saveRatingsSnapshot()
    }

    private func saveRatingsSnapshot() {
        ListenerRatingsSnapshot(aggregates: ratingAggregates).save(to: defaults)
    }

    // MARK: Suggestions (in-app backup to email)

    /// Saves the suggestion to iCloud. Returns nil on success, else a friendly
    /// message (the form then offers the email fallbacks).
    func submitSuggestion(_ suggestion: InAppSuggestion) async -> String? {
        guard suggestion.isValid else { return "Add a movie title (note up to \(InAppSuggestion.noteLimit) characters)." }
        await refreshAccountStatus(force: true)
        guard accountStatus.canWrite else {
            #if os(tvOS)
            return "The show’s server isn’t available. Try again later, or scan the QR code to send from your phone."
            #else
            return "iCloud isn’t available. Sign in to iCloud in Settings, or use email instead."
            #endif
        }
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
            + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?") + ")"
        do {
            try await store.submitSuggestion(suggestion, appVersion: version)
            return nil
        } catch {
            if error is CancellationError { return "Cancelled." }
            if (error as? CommunityError) == .notSignedIn { accountStatus = .noAccount }
            return (error as? LocalizedError)?.errorDescription ?? "Couldn’t send. Try email instead."
        }
    }

    /// Posts listener mail to the show’s server. Returns nil on success, else a
    /// friendly message (including a 429 wait when the Worker rate-limits).
    func submitMail(_ mail: InAppListenerMail) async -> String? {
        if mail.trimmedMessage.isEmpty {
            return "Write a message (up to \(InAppListenerMail.messageLimit.formatted()) characters)."
        }
        if mail.trimmedMessage.count > InAppListenerMail.messageLimit {
            return "Messages can be up to \(InAppListenerMail.messageLimit.formatted()) characters."
        }
        if mail.trimmedSubject.count > InAppListenerMail.subjectLimit {
            return "Subject can be up to \(InAppListenerMail.subjectLimit) characters."
        }
        if mail.trimmedCreditName.count > InAppListenerMail.nameLimit {
            return "Credit name can be up to \(InAppListenerMail.nameLimit) characters."
        }
        await refreshAccountStatus(force: true)
        guard accountStatus.canWrite else {
            #if os(tvOS)
            return "The show’s server isn’t available. Try again later."
            #else
            return "Listener mail isn’t available right now. Try again later."
            #endif
        }
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
            + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?") + ")"
        do {
            try await store.submitMail(mail, appVersion: version)
            return nil
        } catch {
            if error is CancellationError { return "Cancelled." }
            if (error as? CommunityError) == .notSignedIn { accountStatus = .noAccount }
            return (error as? LocalizedError)?.errorDescription ?? "Couldn’t send. Try again later."
        }
    }

    /// `DELETE /v1/me` plus local vote/rating caches. On Apple TV this also
    /// clears the Keychain install secret so the next write registers again.
    func deleteMyCommunityData() async -> String? {
        do {
            try await store.deleteMyCommunityData()
        } catch {
            if error is CancellationError { return "Cancelled." }
            return (error as? LocalizedError)?.errorDescription ?? "Couldn’t delete community data. Try again later."
        }
        votedPolls = [:]
        listenerRatings = [:]
        withdrawals = [:]
        pollResults = [:]
        ratingAggregates = [:]
        errors = [:]
        busy = []
        defaults.removeObject(forKey: Self.votedPollsKey)
        defaults.removeObject(forKey: Self.listenerRatingsKey)
        defaults.removeObject(forKey: Self.listenerHalfStarsKey)
        defaults.removeObject(forKey: Self.withdrawalsKey)
        defaults.removeObject(forKey: ListenerRatingsSnapshot.defaultsKey)
        pollCache = TimedCache<String, [String: String]>(ttl: 60)
        ratingCache = TimedCache<String, [String: Int]>(ttl: 60)
        backoff.reset()
        accountStatus = .unknown
        lastAccountCheck = nil
        return nil
    }

    /// Friendly message for an error, or nil when it should be ignored
    /// (cancelled because the screen went away). Also updates sign-in state
    /// and the back-off window.
    private func handle(_ error: Error) -> String? {
        if error is CancellationError { return nil }
        if let url = error as? URLError, url.code == .cancelled { return nil }
        if (error as? CommunityError) == .notSignedIn { accountStatus = .noAccount }
        backoff.note(error)
        return (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again later."
    }

    private func backoffMessage() -> String? {
        guard let seconds = backoff.secondsRemaining() else { return nil }
        return CommunityError.busy(retryAfter: seconds).localizedDescription
    }

    /// This device's own record, when we know its name (i.e. we saved it this install).
    private static func own<V: Codable>(_ submission: LocalSubmission<V>?) -> (recordName: String, value: V)? {
        guard let submission, !submission.recordName.isEmpty else { return nil }
        return (recordName: submission.recordName, value: submission.value)
    }

    // MARK: Local persistence (UserDefaults; tiny)

    private static func load<T: Decodable>(_ key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}

extension CommunityService {
    /// Apple TV talks to the show’s Cloudflare server. iPhone and iPad still
    /// use CloudKit on this branch. In-memory when running SwiftUI previews,
    /// unit tests, or `-MRTMockCommunity`, so those runs never hit the network.
    static func makeDefault() -> CommunityService {
        let info = ProcessInfo.processInfo
        if info.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || info.arguments.contains("-MRTMockCommunity")
            || info.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil {
            return preview()
        }
        #if os(tvOS)
        return CommunityService(
            store: HTTPCommunityStore(),
            pollsCache: AppCatalog.pollsCache(),
            pollsRefresher: AppCatalog.pollsRefresher()
        )
        #elseif canImport(CloudKit)
        return CommunityService(
            store: CloudKitCommunityStore(),
            pollsCache: AppCatalog.pollsCache(),
            pollsRefresher: AppCatalog.pollsRefresher()
        )
        #else
        return preview()
        #endif
    }

    /// In-memory store seeded with a few fake listeners (previews/simulator).
    static func preview(signedIn: Bool = true) -> CommunityService {
        CommunityService(
            store: InMemoryCommunityStore(currentUser: signedIn ? "preview-user" : nil),
            defaults: UserDefaults(suiteName: "mrt-preview-community") ?? .standard
        )
    }
}
