import AppKit
import Combine
import MayhemDomainCore
import MayhemLiveCore
import MayhemSubscriptionAI
import RiftCore

@MainActor final class MayhemLiveStore: ObservableObject {
    // Each producer owns its task. Only this store publishes changes to SwiftUI.
    let gamePoller = MayhemGamePoller()
    let capture = MayhemCaptureCoordinator()
    let lobbyPoller = MayhemChampSelectPoller()

    let journal = Journal()
    let draftState = DraftState()
    let tactics = TacticalState()
    let picker = PickerState()
    let selection = HeldState()
    let planCache = PlanCache()
    let matchState = MatchState()
    let pairings = PairingState()
    let offers = OfferCache()
    let coaching = CoachingState()
    let reviewState = ReviewState()

    let sessionLogger: MayhemSessionLogger

    let debriefArchive: MayhemDebriefArchive?
    let postRequest: PostRequest
    var debriefTask: Task<Void, Never>?
    @Published var debriefRevision = 0
    @Published var debriefSaveFailed = false
    @Published var automaticDebrief = true {
        didSet {
            preferences?.set(automaticDebrief, forKey: AstraPreference.debrief)
            if !automaticDebrief { debriefTask?.cancel() }
        }
    }

    let data: MayhemDataStore

    typealias LiveRequest = @Sendable (SubscriptionLiveCoachInput, String) async throws -> SubscriptionLiveTip
    typealias PostRequest = @Sendable (SubscriptionDebriefInput, String) async throws -> SubscriptionDebrief
    typealias Review = @MainActor (SubscriptionReviewInput, String) async throws -> SubscriptionReview
    typealias FetchPairings = @Sendable (String) async throws -> MayhemPairingGuide
    let tierReports: ARAMTierReports
    let metaPriors: MayhemMetaPriors
    let itemGuide: MayhemAugmentItemGuide
    var matchStats: MayhemLocalMatchStats? { didSet { offers.invalidate() } }

    typealias ActivePlan = MayhemActivePlan

    var clickMonitor: AnyCancellable?
    var shortcutMonitors: [AnyCancellable] = []
    var started = false
    var workspaceObservers: [NSObjectProtocol] = []

    @Published var showingTierImport = false
    private var reportObserver: AnyCancellable?
    init(data: MayhemDataStore? = nil, tierReports: ARAMTierReports? = nil, matchStats: MayhemLocalMatchStats? = nil,
         itemGuide: MayhemAugmentItemGuide = .bundled, metaPriors: MayhemMetaPriors = .bundled,
         sessionLogger: MayhemSessionLogger = .disabled,
         defaults: UserDefaults? = nil, provider: ChatGPTSubscriptionClient = ChatGPTSubscriptionClient(),
         liveRequest: LiveRequest? = nil, debriefArchive: MayhemDebriefArchive? = nil, postRequest: PostRequest? = nil,
         fetchPairings: @escaping FetchPairings = { try await MayhemPairingGuide.fetch(championID: $0) }, review: Review? = nil) {
        self.sessionLogger = sessionLogger
        self.debriefArchive = debriefArchive
        self.postRequest = postRequest ?? { try await provider.debrief(input: $0, model: $1) }
        automaticDebrief = defaults?.object(forKey: AstraPreference.debrief) as? Bool ?? true
        self.data = data ?? MayhemDataStore()
        self.tierReports = tierReports ?? ARAMTierReports()
        self.matchStats = matchStats
        self.metaPriors = metaPriors
        self.itemGuide = itemGuide
        self.fetchPairings = fetchPairings
        self.defaults = defaults
        self.provider = provider
        fightClockAudioEnabled = defaults?.bool(forKey: Self.clockAudioKey) ?? false
        healthVisionEnabled = defaults?.object(forKey: Self.healthVisionKey) as? Bool ?? true
        personalDraftEnabled = defaults?.bool(forKey: AstraPreference.personalDraft) ?? false
        overlayEnabled = defaults?.object(forKey: OverlayPreference.enabled) as? Bool ?? true
        showRecommendedItems = defaults?.object(forKey: OverlayPreference.showItems) as? Bool ?? true
        champSelectEnabled = defaults?.object(forKey: OverlayPreference.champSelect) as? Bool ?? true
        overlayLeft = defaults?.object(forKey: OverlayPreference.dockLeft) as? Bool ?? true
        if let savedOpacity = defaults?.object(forKey: OverlayPreference.opacity) as? Double, savedOpacity.isFinite {
            overlayOpacity = min(1.0, max(0.55, savedOpacity))
        }
        if let savedScale = defaults?.object(forKey: OverlayPreference.scale) as? Double, savedScale.isFinite {
            overlayScale = min(1.35, max(0.80, savedScale))
        }
        coachSnapshot = liveRequest ?? { try await provider.liveCoach(input: $0, model: $1) }
        reviewSnapshot = review ?? { try await provider.review(input: $0, model: $1) }
        dataObserver = self.data.objectWillChange.sink { [weak self] in
            self?.offers.invalidate()
            self?.objectWillChange.send()
        }
        reportObserver = self.tierReports.$revision.dropFirst().sink { [weak self] _ in
            self?.offers.invalidate()
            // @Published emits before the new rows can be read.
            Task { @MainActor in self?.reanalyze() }
        }
    }

    let guide = GuideStore(itemsOnly: true)
    enum AstraPreference {
        static let tips = "aegis.astra.liveCoachEnabled.v1"
        static let legacyReview = "aegis.astra.automaticAI.v1"
        static let model = "aegis.astra.selectedModel.v1"
        static let personalDraft = "aegis.draft.localComfort.v1"
        static let debrief = "aegis.astra.postGame.v1"
    }
    enum OverlayPreference {
        static let enabled = "aegis.overlay.enabled.v1"
        static let showItems = "aegis.overlay.showItems.v1"
        static let champSelect = "aegis.overlay.champSelect.v1"
        static let dockLeft = "aegis.overlay.dockLeft.v1"
        static let opacity = "aegis.overlay.opacity.v1"
        static let scale = "aegis.overlay.scale.v1"
    }
    private let defaults: UserDefaults?
    var preferences: UserDefaults? { isPreview ? nil : defaults }
    let provider: ChatGPTSubscriptionClient

    var waitingForChatGPT: Bool { coaching.nextRestoreRetry != nil }
    let reviewSnapshot: Review
    let fetchPairings: FetchPairings

    @Published var pairingGuide: MayhemPairingGuide? { didSet { offers.invalidate() } }
    @Published var context: MayhemContext? {
        didSet {
            offers.invalidate()
            if !isPreview, let context {
                matchState.lastChampion = context.championKey
                if sessionLogger.isEnabled && !journal.loggingMatch { beginMatchLog(context) }
            }
        }
    }
    @Published var analysis: MayhemAnalysis? { didSet { offers.invalidate() } }
    @Published var aiReview: SubscriptionReview? { didSet { offers.invalidate() } }
    @Published var aiComparisonIncomplete = false { didSet { offers.invalidate() } }
    @Published var status = "Waiting for ARAM Mayhem"
    @Published var aiStatus = "Connect ChatGPT to add AI reasoning"
    @Published var account: SubscriptionAccount?
    @Published var models: [SubscriptionModel] = []
    let coachSnapshot: LiveRequest

    var schedule = LiveCoachSchedule()

    @Published var liveTip: SubscriptionLiveTip?

    @Published var liveTipHistory: [LiveCoachFeedEntry] = []
    @Published var askingLiveTip = false
    @Published var connecting = false
    @Published var liveCoachEnabled = false {
        didSet {
            preferences?.set(liveCoachEnabled, forKey: AstraPreference.tips)
            if !liveCoachEnabled { cancelLiveTip(clear: true) }
        }
    }
    @Published var selectedModel = "" {
        didSet {
            guard oldValue != selectedModel else { return }
            debriefTask?.cancel()
            if !selectedModel.isEmpty { preferences?.set(selectedModel, forKey: AstraPreference.model) }
            reviewState.requestedOffers.removeAll()
            invalidateAI()
            cancelLiveTip(clear: true)
        }
    }
    // Internal review exercises can opt in for this instance only. Live
    // recommendations stay local, including on upgrades from older builds.
    var automaticAI = false {
        didSet {
            invalidateAI()
            requestAutomaticReview()
        }
    }
    @Published var augmentOnlyAI = false { didSet { invalidateAI(); requestAutomaticReview() } }
    static let clockAudioKey = "aegis.overlay.clockAudio.v1"
    static let healthVisionKey = "aegis.overlay.healthVision.v1"
    @Published var healthVisionEnabled = true {
        didSet {
            preferences?.set(healthVisionEnabled, forKey: Self.healthVisionKey)
            if !healthVisionEnabled && !isPreview { observeSquadVision(nil) }
        }
    }

    @Published var fightClockAudioEnabled = false {
        didSet { preferences?.set(fightClockAudioEnabled, forKey: Self.clockAudioKey) }
    }

    var clockWindow: MayhemClockWindow?

    @Published var overlayEnabled = true {
        didSet { preferences?.set(overlayEnabled, forKey: OverlayPreference.enabled) }
    }
    @Published var showRecommendedItems = true {
        didSet {
            preferences?.set(showRecommendedItems, forKey: OverlayPreference.showItems)
            offers.invalidate()
        }
    }

    @Published var personalHistory = MayhemPersonalHistory()
    @Published var personalDraftEnabled = false {
        didSet {
            guard personalDraftEnabled != oldValue else { return }
            preferences?.set(personalDraftEnabled, forKey: AstraPreference.personalDraft)
            refreshPersonalHistory()
        }
    }

    @Published var champSelectEnabled = true {
        didSet {
            guard champSelectEnabled != oldValue else { return }
            preferences?.set(champSelectEnabled, forKey: OverlayPreference.champSelect)
            lobbyPoller.invalidate()
            syncLiveWatchers()
        }
    }
    @Published var overlayLeft = true {
        didSet { preferences?.set(overlayLeft, forKey: OverlayPreference.dockLeft) }
    }
    @Published var overlayOpacity = 0.94 {
        didSet { preferences?.set(overlayOpacity, forKey: OverlayPreference.opacity) }
    }
    @Published var overlayScale = 1.0 {
        didSet { preferences?.set(overlayScale, forKey: OverlayPreference.scale) }
    }
    // The lobby disappears before the first game poll. Consume its declaration
    // once, even on a mismatch. Never save either selection to preferences.
    @Published var draftIntent: MayhemBuildIntent = .auto

    var previewingDraft = false

    @Published var champSelectSession: MayhemChampSelectSession? {
        didSet {
            if champSelectSession == nil, oldValue != nil { draftState.draftLaunchDeadline = Date().addingTimeInterval(300) }
            if champSelectSession != nil, oldValue == nil {
                draftState.draftLaunchDeadline = nil
                draftState.draftGamePID = nil
                draftState.draftChampion = nil
                draftIntent = .auto
            }
            if champSelectSession == nil, journal.loggedLobby != nil {
                journal.loggedLobby = nil
                if !isPreview { sessionLogger.endSession() }
            }
        }
    }
    @Published var champSelectAdvice: MayhemChampSelectRecommendation?
    // An idle LCU poll clears the live session. Keep the offline comparison independent.
    @Published var manualDraft: MayhemChampSelectSession?

    @Published var permission = CGPreflightScreenCaptureAccess()
    @Published var offeredIDs: [Int] = [] { didSet { offers.invalidate() } }
    @Published var recentOfferIDs: [Int] = []
    @Published var heldIDs: [Int] = [] { didSet { offers.invalidate() } }
    @Published var heldConfirmed = false { didSet { offers.invalidate() } }
    @Published var cards: [RecognizedCard] = [] { didSet { offers.invalidate() } }
    @Published var augmentSearch = ""
    @Published var dataStatus = "Loading game mechanics…"
    @Published var isPreview = false { didSet { offers.invalidate() } }

    var matchLaneCount = 3

    @Published var shardCards: [ScannedShard] = []
    @Published var shardAdvice: [MayhemShardAdvice] = []
    @Published var pivots = MayhemPivots()
    @Published var spike: String?
    @Published var fightClock: MayhemFightClock?

    @Published var manualOffers = false { didSet { offers.invalidate() } }

    var matchGeneration = UUID()
    lazy var selectedTracker = MayhemSelectedAugmentTracker(epoch: matchGeneration)
    @Published var heldDetectionStatus = "Waiting for visible selected augment icons"

    private var dataObserver: AnyCancellable?
    var catalogAvailabilityObserver: AnyCancellable?
    var guideObserver: AnyCancellable?

    var isLive: Bool { !isPreview && context.map { (-5..<5).contains(Date().timeIntervalSince($0.capturedAt)) } == true }
    var canAskAI: Bool { account?.planUsageEnabled == true && !selectedModel.isEmpty && (isPreview || isLive) && context != nil && data.loaded }
    var matchingAugments: [MayhemAugment] {
        data.catalog.augments.values.filter {
            !isIgnoredSkillEmpowermentAugment($0.id) && (augmentSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(augmentSearch))
        }.sorted { $0.name < $1.name }
    }

    func isIgnoredSkillEmpowermentAugment(_ id: Int) -> Bool {
        MayhemAugmentSemantics.isSkillEmpowerment(id, name: data.catalog.augments[id]?.name)
    }
    func name(_ itemID: Int) -> String { data.catalog.items[itemID]?.name ?? "Item \(itemID)" }
    func augmentName(_ id: Int) -> String { data.catalog.augments[id]?.name ?? "Augment \(id)" }
    func championName(_ key: String) -> String { data.catalog.champions[key]?.name ?? key }
}
