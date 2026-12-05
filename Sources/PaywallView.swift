import SwiftUI
import StoreKit

/// Why the paywall is being shown. Drives the subtitle so the user sees the
/// value of Pro in the context of what they just tried to do.
enum PaywallContext: Identifiable {
    case general
    case highlightLimit
    case highlights
    case export
    case exportAll
    case statistics

    var id: Self { self }

    var subtitle: String {
        switch self {
        case .general:
            return "Your highlights are yours."
        case .highlightLimit:
            return "You've used all \(StoreManager.freeHighlightLimit) free highlights in this book."
        case .highlights:
            return "Keep every passage that matters, without a highlight limit."
        case .export:
            return "You've used your free export. Unlock unlimited Markdown export."
        case .exportAll:
            return "Export the highlights of every book at once, one Markdown file per book."
        case .statistics:
            return "Explore your weekly and all-time reading, streaks, and time per book."
        }
    }

    /// The purchase button names what this entry unlocks, next to the price.
    func ctaTitle(price: String) -> String {
        switch self {
        case .general:
            return "Unlock Leafmark Pro — \(price)"
        case .highlightLimit, .highlights:
            return "Unlock unlimited highlights — \(price)"
        case .export:
            return "Unlock unlimited exports — \(price)"
        case .exportAll:
            return "Unlock export of every book — \(price)"
        case .statistics:
            return "Unlock full reading statistics — \(price)"
        }
    }
}

/// The funnel events of one paywall presentation (ADR-0009). Shared by the
/// paywall sheet and the offer shown after the free export.
@MainActor
struct PaywallFunnel {
    let source: PaywallSource
    let analytics: FunnelAnalytics

    func recordShown() {
        analytics.record(.paywallShown(source))
    }

    func recordPurchaseTapped() {
        analytics.record(.purchaseTapped(source))
    }

    func recordAction(_ action: PaywallAction) {
        analytics.record(.paywallAction(source, action))
    }

    func recordDismissed(isPro: Bool, didTapPurchase: Bool, didExportFirst: Bool) {
        guard let event = Self.dismissal(source: source, isPro: isPro, didTapPurchase: didTapPurchase,
                                         didExportFirst: didExportFirst) else { return }
        analytics.record(event)
    }

    /// `paywall_dismissed` for a presentation that just closed. Nothing when
    /// Pro was unlocked, or when the reader left through "export first",
    /// which `paywall_action` already reports.
    static func dismissal(source: PaywallSource, isPro: Bool, didTapPurchase: Bool,
                          didExportFirst: Bool) -> FunnelEvent? {
        guard !isPro, !didExportFirst else { return nil }
        return .paywallDismissed(source, afterTap: didTapPurchase)
    }
}

/// The prominent purchase button with the StoreKit price, or a retry button
/// when the product could not load.
struct ProPurchaseButton: View {
    @ObservedObject var store: StoreManager
    let title: (String) -> String
    let action: () async -> Void

    var body: some View {
        if store.productLoadFailed && store.displayPrice == nil {
            Button {
                Task { await store.load() }
            } label: {
                Label("Could not load price. Tap to retry.", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibleButtonShape()
        } else {
            Button {
                Task { await action() }
            } label: {
                Group {
                    if store.purchaseInFlight {
                        ProgressView()
                    } else if let price = store.displayPrice {
                        Text(title(price))
                            .multilineTextAlignment(.center)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibleButtonShape()
            .disabled(store.displayPrice == nil || store.purchaseInFlight)
        }
    }
}

/// Keeps a full-width button a rounded rectangle at the accessibility text
/// sizes, where a multi-line label stretches the default capsule into an
/// oval. Other sizes keep the system shape.
private struct AccessibleButtonShape: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content.buttonBorderShape(dynamicTypeSize.isAccessibilitySize ? .roundedRectangle(radius: 12) : .automatic)
    }
}

extension View {
    func accessibleButtonShape() -> some View {
        modifier(AccessibleButtonShape())
    }
}

/// The advance notice of the Leafmark Pro price change (ADR-0008).
///
/// The date lives only here. The notice names no amount because the price
/// differs by storefront currency, and it disappears on the change date in
/// the device's local time zone.
enum PriceChangeNotice {
    /// A Gregorian date. `changeDate(in:)` resolves it, so devices set to the
    /// Japanese or Buddhist calendar still get 2026-11-16.
    static let effectiveDate = DateComponents(year: 2026, month: 11, day: 16)

    /// True strictly before local midnight at the start of `effectiveDate`.
    static func isVisible(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let start = changeDate(in: calendar) else { return false }
        return now < start
    }

    /// Formats the date in the given calendar and locale, so a Japanese
    /// calendar device reads it in its own era.
    static func message(calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let date = changeDate(in: calendar) else { return "" }
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        return "Price changes on \(date.formatted(style)). If you've already purchased, there's nothing more to pay."
    }

    /// Local midnight at the start of `effectiveDate`: Gregorian fields, read
    /// in the time zone of `calendar`.
    private static func changeDate(in calendar: Calendar) -> Date? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: effectiveDate)
    }
}

/// Upgrade screen for the one-time "Leafmark Pro" purchase (ADR-0005).
/// Sells ownership, not a subscription: "Your highlights are yours."
struct PaywallView: View {
    @ObservedObject var store: StoreManager
    var context: PaywallContext = .general
    /// Overrides `context.funnelSource` when one context has several entries.
    var source: PaywallSource?
    /// Injected by tests; the app uses `FunnelAnalytics.shared`.
    var analytics: FunnelAnalytics?
    /// Called when the reader picks `exportFirstTitle`. The paywall
    /// dismisses itself; the presenter opens the export afterwards.
    var onExportFirst: (() -> Void)?

    private var funnelSource: PaywallSource { source ?? context.funnelSource }
    private var funnel: PaywallFunnel { PaywallFunnel(source: funnelSource, analytics: analytics ?? .shared) }

    @State private var didTapPurchase = false
    @State private var didExportFirst = false

    /// No count: the export holds every highlight of the book, which can be
    /// more than the free limit after a refund or an iCloud merge.
    static let exportFirstTitle = "Export your highlights free"

    /// The secondary button appears only on the highlight-limit paywall
    /// opened while reading, and only while the free export is unused.
    static func showsExportFirst(source: PaywallSource, isPro: Bool, hasUsedFreeExport: Bool) -> Bool {
        source == .highlightLimit
            && StoreManager.exportSpendsFreeAllowance(isPro: isPro, hasUsedFreeExport: hasUsedFreeExport)
    }

    /// Once per presentation: the paywall pushes no screens of its own.
    func recordShown() {
        funnel.recordShown()
    }

    /// Records the tap, then buys. Returns true when Pro was unlocked.
    func purchaseTapped() async -> Bool {
        didTapPurchase = true
        funnel.recordPurchaseTapped()
        return await store.purchase(source: funnelSource)
    }
    @Environment(\.dismiss) private var dismiss

    private let perks: [(icon: String, title: String, detail: String)] = [
        ("highlighter", "Unlimited highlights", "Mark up every page, in any of four colors."),
        ("square.and.arrow.up", "Export to Markdown", "Markdown files with front matter for Obsidian. Export one book, or every book at once."),
        ("chart.bar", "Reading statistics", "Track your time, streak and progress per book."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Image(systemName: "book.closed.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.tint)
                        Text("Leafmark Pro")
                            .font(.largeTitle.bold())
                        Text(context.subtitle)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 24)

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(perks, id: \.title) { perk in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: perk.icon)
                                    .font(.title3)
                                    .foregroundStyle(.tint)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(perk.title).font(.body.weight(.semibold))
                                    Text(perk.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 4)

                    ReadingNoteExample()

                    VStack(spacing: 12) {
                        ProPurchaseButton(store: store, title: context.ctaTitle(price:)) {
                            if await purchaseTapped() { dismiss() }
                        }

                        Text("One-time purchase. No subscription.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if onExportFirst != nil,
                           Self.showsExportFirst(source: funnelSource, isPro: store.isPro,
                                                 hasUsedFreeExport: store.hasUsedFreeExport) {
                            Button {
                                didExportFirst = true
                                funnel.recordAction(.exportFirst)
                                onExportFirst?()
                                dismiss()
                            } label: {
                                Text(Self.exportFirstTitle)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .accessibleButtonShape()
                        }

                        if PriceChangeNotice.isVisible() {
                            Label(PriceChangeNotice.message(), systemImage: "calendar")
                                .font(.footnote)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }

                        Button("Restore Purchase") {
                            funnel.recordAction(.restore)
                            Task {
                                await store.restore()
                                if store.isPro { dismiss() }
                            }
                        }
                        .font(.footnote)
                    }
                }
                .padding()
            }
#if DEBUG
            // Screenshot launches open at the purchase buttons.
            .defaultScrollAnchor(DemoScreen.requested == nil ? nil : .bottom)
#endif
            // An inline title, as on Reading Notes, gives the bar a background,
            // so scrolled content stops below Done instead of running under it.
            .navigationTitle("Leafmark Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: store.isPro) { _, isPro in
                if isPro { dismiss() }
            }
        }
        .onAppear(perform: recordShown)
        // Catches Done, a swipe-down and export-first alike.
        .onDisappear {
            funnel.recordDismissed(isPro: store.isPro, didTapPurchase: didTapPurchase,
                                   didExportFirst: didExportFirst)
        }
    }
}

/// A labeled example, never presented as the reader's own data.
struct ReadingNoteExample: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your reading notes, ready to keep")
                .font(.headline)
            Text("Example Markdown export")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("---\ntitle: \"A Book I Read\"\nsource: Leafmark\n---\n\n# A Book I Read\n\n> A passage worth remembering.\n\nMy note: Try this idea tomorrow.")
                .font(.body.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Keep quotes and your own notes together in a Markdown file.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

#if DEBUG
/// Purchase screens opened directly for screenshots with
/// `-leafmarkDemoScreen <name>` (pair with `-leafmarkDemoPrice '$14.99'`,
/// and `-store.freeExportUsed YES` for the used-export state). Never compiled
/// into release.
enum DemoScreen: String, Identifiable {
    case highlightLimitPaywall = "paywall-highlight-limit"
    case postFreeExport = "post-free-export"

    var id: Self { self }

    static var requested: DemoScreen? {
        UserDefaults.standard.string(forKey: "leafmarkDemoScreen").flatMap(Self.init(rawValue:))
    }

    /// Public-domain text (J. M. Barrie, Peter and Wendy), as in the store screenshots.
    static let sampleExport = HighlightExport(text: """
        ---
        title: "Peter and Wendy"
        author: "J. M. Barrie"
        source: Leafmark
        ---

        # Peter and Wendy

        > All children, except one, grow up.

        > Second to the right, and straight on till morning.

        > To die will be an awfully big adventure.
        """, fileName: "Peter and Wendy.md")
}

private struct DemoScreenModifier: ViewModifier {
    @ObservedObject var store: StoreManager
    @State private var screen: DemoScreen?

    func body(content: Content) -> some View {
        content
            .onAppear { screen = DemoScreen.requested }
            .sheet(item: $screen) { screen in
                switch screen {
                case .highlightLimitPaywall:
                    PaywallView(store: store, context: .highlightLimit, onExportFirst: {})
                case .postFreeExport:
                    ReadingNotesExportView(makeExport: { _ in DemoScreen.sampleExport }, purchases: store,
                                           showsUpgradeOffer: true) {}
                }
            }
    }
}

extension View {
    func demoScreen(store: StoreManager) -> some View {
        modifier(DemoScreenModifier(store: store))
    }
}
#endif
