import SwiftUI
import ReadiumShared

/// Decides when the library shows the card that leads to the free Markdown
/// export. Pure so the rule is unit-testable without the on-disk library.
enum FirstExportPrompt {
    /// AppStorage key. Once set, the card never returns.
    static let dismissedKey = "library.firstExportCardDismissed"

    /// The book the card opens, or nil when the card must stay hidden.
    ///
    /// `hasCheckedEntitlements` keeps the card away from Pro owners at launch,
    /// when `isPro` is still false because StoreKit has not answered yet.
    static func sampleToOpen(
        in books: [Book],
        isPro: Bool,
        hasUsedFreeExport: Bool,
        hasCheckedEntitlements: Bool,
        isDismissed: Bool
    ) -> Book? {
        guard hasCheckedEntitlements, !isDismissed,
              StoreManager.exportSpendsFreeAllowance(isPro: isPro, hasUsedFreeExport: hasUsedFreeExport)
        else { return nil }
        return books.first { $0.contentKey == LibraryStore.frankensteinSampleContentKey }
    }

    /// Where the sample's story begins: the first page worth highlighting.
    static let storyStartHref = "epub/text/letter-1.xhtml"
    /// Pages before any prose. The introduction is not one of them: a reader
    /// who stopped there is already reading.
    static let frontMatterHrefs = ["epub/text/titlepage.xhtml", "epub/text/imprint.xhtml"]

    /// The sample as the card opens it: at the start of the story when it is
    /// unread or still on its front matter, otherwise where the reader left it.
    static func positionedForHighlighting(_ sample: Book) -> Book {
        if let current = sample.locatorJSON.flatMap(LocatorJSON.parse),
           !frontMatterHrefs.contains(current.href.string) {
            return sample
        }
        var book = sample
        book.locatorJSON = #"{"href":"\#(storyStartHref)","type":"application/xhtml+xml"}"#
        return book
    }
}

/// Points free readers at their one free export, using the bundled sample.
struct FirstExportCard: View {
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text("Your highlights, as Markdown")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    // The close button sits higher, so it would be read first.
                    .accessibilitySortPriority(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }

            Text("Highlight a line in the sample. In the book, tap ••• → Highlights to export it free.")
                // VoiceOver would spell out the symbols; the button is named More.
                .accessibilityLabel("Highlight a line in the sample. In the book, tap More, then Highlights, to export it free.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.trailing, 16)

            Button(action: onOpen) {
                Text("Open the Sample")
                    .frame(minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .frame(maxWidth: 560, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
