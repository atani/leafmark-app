import Foundation
import FirebaseAnalytics
import FirebaseCore
import StoreKit

/// Where the paywall was opened from. The values are listed in ADR-0009.
enum PaywallSource: String, CaseIterable {
    /// The single free Markdown export is spent and the reader tried again.
    case exportLimit = "export_limit"
    /// The "Leafmark Pro" item of the library menu.
    case libraryMenu = "library_menu"
    /// "Export All Highlights", which is Pro only.
    case bulkExport = "bulk_export"
    /// The reader hit the free highlight limit while reading.
    case highlightLimit = "highlight_limit"
    /// The "Upgrade" button of the free-plan footer in the highlight list.
    case highlightsUpgrade = "highlights_upgrade"
    /// Reading statistics, which are Pro only.
    case statistics
    /// The offer shown inside the export screen right after the free export succeeded.
    case postFreeExport = "post_free_export"
}

/// A secondary button of the paywall (`paywall_action`).
enum PaywallAction: String, CaseIterable {
    /// "Export these 3 highlights free" on the highlight-limit paywall.
    case exportFirst = "export_first"
    case restore
}

/// How a StoreKit purchase ended when it did not complete (`purchase_result`).
enum PurchaseOutcome: String, CaseIterable {
    case cancelled
    /// Ask to Buy or extra authentication; approval may arrive later.
    case pending
    /// StoreKit threw, or returned a transaction that failed verification.
    case failed
}

/// What earned the review prompt (`review_prompt_requested`). Reading
/// milestones are deliberately folded into `other`.
enum ReviewPromptTrigger: String, CaseIterable {
    case purchase
    case other
}

/// The `plan` user property.
enum UserPlan: String, CaseIterable {
    case free
    case pro

    init(isPro: Bool) { self = isPro ? .pro : .free }

    static let propertyName = "plan"
}

extension PaywallContext {
    /// The default source for a context. The free-plan footer overrides it
    /// with `.highlightsUpgrade`, because it can open either highlight context.
    var funnelSource: PaywallSource {
        switch self {
        case .general: return .libraryMenu
        case .highlightLimit: return .highlightLimit
        case .highlights: return .highlightsUpgrade
        case .export: return .exportLimit
        case .exportAll: return .bulkExport
        case .statistics: return .statistics
        }
    }
}

/// The only custom events Leafmark sends (ADR-0009).
///
/// Names and parameter values are fixed here. No case carries a free string,
/// so a book title, author, file name, passage or note can never reach
/// Analytics through this type.
enum FunnelEvent: Equatable {
    case paywallShown(PaywallSource)
    case freeExportUsed
    case purchaseTapped(PaywallSource)
    /// A new verified StoreKit purchase. Restores and re-purchases of an
    /// already-owned Pro are not counted. The source is nil when the purchase
    /// did not start from a paywall on this device.
    case purchaseCompleted(PaywallSource?)
    /// The paywall (or the post-export offer) closed while still on the free plan.
    case paywallDismissed(PaywallSource, afterTap: Bool)
    case paywallAction(PaywallSource, PaywallAction)
    /// A purchase that ended without completing. The source is nil when the
    /// purchase did not start from a paywall.
    case purchaseResult(PaywallSource?, PurchaseOutcome)
    /// Sent right before `requestReview()`.
    case reviewPromptRequested(ReviewPromptTrigger)

    var name: String {
        switch self {
        case .paywallShown: return "paywall_shown"
        case .freeExportUsed: return "free_export_used"
        case .purchaseTapped: return "purchase_tapped"
        case .purchaseCompleted: return "purchase_completed"
        case .paywallDismissed: return "paywall_dismissed"
        case .paywallAction: return "paywall_action"
        case .purchaseResult: return "purchase_result"
        case .reviewPromptRequested: return "review_prompt_requested"
        }
    }

    var parameters: [String: String] {
        switch self {
        case .paywallShown(let source), .purchaseTapped(let source):
            return ["source": source.rawValue]
        case .purchaseCompleted(let source):
            return source.map { ["source": $0.rawValue] } ?? [:]
        case .freeExportUsed:
            return [:]
        case .paywallDismissed(let source, let afterTap):
            return ["source": source.rawValue, "after_tap": afterTap ? "yes" : "no"]
        case .paywallAction(let source, let action):
            return ["source": source.rawValue, "action": action.rawValue]
        case .purchaseResult(let source, let outcome):
            var parameters = ["result": outcome.rawValue]
            parameters["source"] = source?.rawValue
            return parameters
        case .reviewPromptRequested(let trigger):
            return ["trigger": trigger.rawValue]
        }
    }
}

/// Reads the bundled `GoogleService-Info.plist`. Why the file is not
/// committed: ADR-0009.
struct FunnelAnalyticsConfiguration: Equatable {
    let optionsPath: String?

    static var bundled: Self {
        .init(optionsPath: Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"))
    }

    /// True when the file exists and names a Firebase app and API key.
    var isUsable: Bool {
        guard let optionsPath,
              let values = NSDictionary(contentsOfFile: optionsPath) as? [String: Any] else { return false }
        return ["GOOGLE_APP_ID", "API_KEY"].allSatisfy { key in
            guard let value = values[key] as? String else { return false }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && !trimmed.hasPrefix("$(")
        }
    }
}

@MainActor
protocol FunnelAnalyticsTransport {
    func configure(optionsPath: String) -> Bool
    func log(name: String, parameters: [String: String])
    func setUserProperty(_ value: String, forName name: String)
}

@MainActor
private struct LiveFunnelAnalyticsTransport: FunnelAnalyticsTransport {
    func setUserProperty(_ value: String, forName name: String) {
        Analytics.setUserProperty(value, forName: name)
    }

    func configure(optionsPath: String) -> Bool {
        // Re-check the real process, not the injected context, so tests never start Firebase.
        // FirebaseApp.configure raises when called twice.
        guard AppExecutionContext.current.allowsAnalytics, FirebaseApp.app() == nil,
              let options = FirebaseOptions(contentsOfFile: optionsPath) else { return false }
        FirebaseApp.configure(options: options)
        return true
    }

    func log(name: String, parameters: [String: String]) {
        Analytics.logEvent(name, parameters: parameters.isEmpty ? nil : parameters)
    }
}

/// Sends the purchase-funnel events of ADR-0009 to Firebase Analytics.
///
/// Nothing is configured or sent unless the build is Release, the process is
/// the shipping app, a usable `GoogleService-Info.plist` is bundled, and the
/// App Store reports the production environment. TestFlight and App Review
/// run in the Sandbox environment, so their purchases never mix into the
/// conversion rate. When the environment cannot be read, nothing is sent.
@MainActor
final class FunnelAnalytics {
    static let shared = FunnelAnalytics()

    /// Events recorded while the store environment is still being checked.
    /// The paywall can open before `AppTransaction` answers on first launch.
    static let pendingLimit = 20

    private enum State { case idle, checking, configured, disabled }

    private let configuration: FunnelAnalyticsConfiguration
    private let context: AppExecutionContext
    private let transport: any FunnelAnalyticsTransport
    private let isProductionStore: () async -> Bool
    private var state = State.idle
    private var pending: [FunnelEvent] = []
    /// The latest plan reported while the store environment is still being
    /// checked. Only the newest value matters, so it is not queued.
    private var pendingPlan: UserPlan?

    var isConfigured: Bool { state == .configured }

    init(configuration: FunnelAnalyticsConfiguration? = nil,
         context: AppExecutionContext = .current,
         transport: (any FunnelAnalyticsTransport)? = nil,
         isProductionStore: (() async -> Bool)? = nil) {
        self.configuration = configuration ?? .bundled
        self.context = context
        self.transport = transport ?? LiveFunnelAnalyticsTransport()
        self.isProductionStore = isProductionStore ?? { await Self.liveIsProductionStore() }
    }

    /// Starts the one-time check at launch. Returns nil when the build or the
    /// configuration already rules analytics out; tests await the task.
    @discardableResult
    func start() -> Task<Void, Never>? {
        guard state == .idle else { return nil }
        guard context.allowsAnalytics, configuration.isUsable,
              let path = configuration.optionsPath else {
            state = .disabled
            return nil
        }
        state = .checking
        return Task {
            let production = await isProductionStore()
            if production && transport.configure(optionsPath: path) {
                state = .configured
                if let pendingPlan { send(pendingPlan) }
                pending.forEach(log)
            } else {
                state = .disabled
            }
            pending.removeAll()
            pendingPlan = nil
        }
    }

    /// Sets the `plan` user property. Call at launch and when a purchase or
    /// restore finishes.
    func setPlan(_ plan: UserPlan) {
        switch state {
        case .configured:
            send(plan)
        case .checking:
            pendingPlan = plan
        case .idle, .disabled:
            break
        }
    }

    private func send(_ plan: UserPlan) {
        transport.setUserProperty(plan.rawValue, forName: UserPlan.propertyName)
    }

    func record(_ event: FunnelEvent) {
        switch state {
        case .configured:
            log(event)
        case .checking:
            if pending.count < Self.pendingLimit { pending.append(event) }
        case .idle, .disabled:
            break
        }
    }

    private func log(_ event: FunnelEvent) {
        transport.log(name: event.name, parameters: event.parameters)
    }

    /// Production only when the App Store signs an app transaction for the
    /// production environment. Sandbox (TestFlight, App Review), Xcode and
    /// any failure count as not production.
    private static func liveIsProductionStore() async -> Bool {
        guard let result = try? await AppTransaction.shared,
              case .verified(let transaction) = result else { return false }
        return transaction.environment == .production
    }
}
