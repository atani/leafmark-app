import Foundation
import CryptoKit
import UIKit
import ReadiumShared

/// Owns the on-disk library: EPUB files, cover thumbnails and the catalog.
///
/// Layout:
/// - Documents/Books/<uuid>.epub   — imported books (backed up by iCloud)
/// - Library/Application Support/Covers/<uuid>.png
/// - Library/Application Support/library.json
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var importError: String?

    /// Books present in the synced catalog but not on this device — restore
    /// hints surfaced in `LibraryView` under "On your other devices"
    /// (ADR-0007 addendum). Empty when nothing is missing.
    @Published private(set) var missingBooks: [MissingBook] = []

    /// In-memory copy of the sidecar sync catalog (see `syncedCatalogURL`):
    /// the last merged view of remote-only records and deletion tombstones.
    private var syncedCatalog = LibraryCatalog()

    private let fileManager = FileManager.default

    /// Installed in reverse order so the first item below appears first in
    /// the library, whose default sort is newest-first.
    private static let bundledSamples: [(resourceName: String, fileName: String)] = [
        ("sample-frankenstein", "sample-frankenstein.epub"),
        ("sample-meditations", "sample-meditations.epub"),
        ("sample-benjamin-franklin", "sample-benjamin-franklin.epub"),
    ]

    /// `Book.contentKey` of the bundled Frankenstein. An installed sample keeps
    /// neither its bundled file name nor a marker, so its bytes identify it.
    nonisolated static let frankensteinSampleContentKey =
        "7be342e288497b37b0ec191d1ecdef99050c1b4828675ea5af450a0e62e43649"

    private var documentsDir: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var booksDir: URL {
        documentsDir.appendingPathComponent("Books", isDirectory: true)
    }

    private var supportDir: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private var coversDir: URL {
        supportDir.appendingPathComponent("Covers", isDirectory: true)
    }

    private var catalogURL: URL {
        supportDir.appendingPathComponent("library.json")
    }

    /// Sidecar holding the last merged sync catalog. Kept separate from
    /// `library.json` so remote-only records and deletion tombstones never
    /// pollute the list of books actually present on this device.
    private var syncedCatalogURL: URL {
        supportDir.appendingPathComponent("SyncedCatalog.json")
    }

    init() {
        try? fileManager.createDirectory(at: booksDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: coversDir, withIntermediateDirectories: true)
        loadCatalog()
        loadSyncedCatalog()
        recomputeMissingBooks()
    }

    // MARK: - Catalog persistence

    private func loadCatalog() {
        guard let decoded = JSONFileStorage.load([Book].self, from: catalogURL) else { return }
        var migrated = decoded
        var didMigrate = false
        for index in migrated.indices where migrated[index].contentKey == nil {
            let storedURL = booksDir.appendingPathComponent(migrated[index].fileName)
            guard let key = try? Self.contentKey(forFileAt: storedURL) else { continue }
            migrated[index].contentKey = key
            didMigrate = true
        }
        books = migrated.sorted(by: Self.librarySort)
        if didMigrate { saveCatalog() }
    }

    private func saveCatalog() {
        JSONFileStorage.save(books, to: catalogURL)
    }

    /// Most-recently-opened-first order (falling back to most-recently-added
    /// for books that have never been opened). This is not just the default
    /// display order: `SyncEngine.canonicalBooksByContentKey()` relies on
    /// `books` being in this order to pick a representative when the same
    /// EPUB was imported more than once. Display-only reordering belongs in
    /// `LibrarySortOrder`; don't change this predicate for presentation
    /// reasons.
    private static func librarySort(_ a: Book, _ b: Book) -> Bool {
        switch (a.lastOpenedAt, b.lastOpenedAt) {
        case let (la?, lb?): return la > lb
        case (.some, nil): return true
        case (nil, .some): return false
        case (nil, nil): return a.addedAt > b.addedAt
        }
    }

    // MARK: - Files

    func fileURL(for book: Book) -> URL {
        booksDir.appendingPathComponent(book.fileName)
    }

    func coverURL(for book: Book) -> URL {
        coversDir.appendingPathComponent("\(book.id).png")
    }

    /// Decoded covers keyed by book id. The library grid asks for covers in its
    /// body, which re-runs on every `books` change — including each page turn
    /// while the reader is open on top of it — so a cover is read and decoded
    /// from disk once instead of on every render. A cover file is written once
    /// at import, before its book is added, and removed only with the book, so
    /// an entry cannot go stale. Missing covers are not cached.
    private let coverCache = NSCache<NSString, UIImage>()

    func coverImage(for book: Book) -> UIImage? {
        if let cached = coverCache.object(forKey: book.id as NSString) {
            return cached
        }
        guard let image = UIImage(contentsOfFile: coverURL(for: book).path) else { return nil }
        coverCache.setObject(image, forKey: book.id as NSString)
        return image
    }

    nonisolated static func contentKey(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func contentKey(forFileAt url: URL) throws -> String {
        contentKey(for: try Data(contentsOf: url, options: .mappedIfSafe))
    }

    // MARK: - Import

    /// Imports an EPUB picked from the Files app or handed over via "Open in".
    func importEPUB(from url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let id = UUID().uuidString
        let destination = booksDir.appendingPathComponent("\(id).epub")
        do {
            try fileManager.copyItem(at: url, to: destination)
        } catch {
            importError = "Could not copy the file: \(error.localizedDescription)"
            return
        }

        await finishImport(id: id, destination: destination, originalName: url.lastPathComponent)
    }

    /// Copies the bundled sample EPUBs on first launch so the reviewer and new
    /// users can start reading immediately.
    func installBundledSamplesIfNeeded() async {
        let installedKey = "library.bundledSampleInstalled"
        guard !UserDefaults.standard.bool(forKey: installedKey) else { return }
        // Claim the flag up front so a re-entrant call (the .task modifier can
        // fire more than once) cannot install the sample twice; roll it back
        // on failure so the next launch retries.
        UserDefaults.standard.set(true, forKey: installedKey)

        let samples = Self.bundledSamples.compactMap { sample -> (URL, String)? in
            guard let url = Bundle.main.url(
                forResource: sample.resourceName,
                withExtension: "epub"
            ) else { return nil }
            return (url, sample.fileName)
        }
        guard samples.count == Self.bundledSamples.count else {
            UserDefaults.standard.set(false, forKey: installedKey)
            return
        }

        let pending = samples.reversed().map { sample in
            let id = UUID().uuidString
            return (
                source: sample.0,
                fileName: sample.1,
                id: id,
                destination: booksDir.appendingPathComponent("\(id).epub")
            )
        }
        do {
            for sample in pending {
                try fileManager.copyItem(at: sample.source, to: sample.destination)
            }
        } catch {
            for sample in pending {
                try? fileManager.removeItem(at: sample.destination)
            }
            UserDefaults.standard.set(false, forKey: installedKey)
            return
        }
        for sample in pending {
            await finishImport(
                id: sample.id,
                destination: sample.destination,
                originalName: sample.fileName
            )
        }
    }

    /// Imports loose EPUB files dropped into Documents (file sharing / "Save to Files").
    func scanInbox() async {
        let candidates = (try? fileManager.contentsOfDirectory(
            at: documentsDir,
            includingPropertiesForKeys: nil
        )) ?? []
        for url in candidates where url.pathExtension.lowercased() == "epub" {
            let id = UUID().uuidString
            let destination = booksDir.appendingPathComponent("\(id).epub")
            do {
                try fileManager.moveItem(at: url, to: destination)
            } catch {
                continue
            }
            await finishImport(id: id, destination: destination, originalName: url.lastPathComponent)
        }
    }

    private func finishImport(id: String, destination: URL, originalName: String) async {
        var title = (originalName as NSString).deletingPathExtension
        var author: String?

        // Best effort: parse metadata and cover with Readium. The book is
        // still added when parsing fails, so the user can see and retry it.
        if let publication = try? await ReadiumContext.openPublication(at: destination) {
            if let metaTitle = publication.metadata.title, !metaTitle.isEmpty {
                title = metaTitle
            }
            author = publication.metadata.authors.map(\.name).joined(separator: ", ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if author?.isEmpty == true { author = nil }

            if let cover = try? await publication.coverFitting(
                maxSize: CGSize(width: 300, height: 450)
            ).get(), let data = cover.pngData() {
                try? data.write(to: coversDir.appendingPathComponent("\(id).png"))
            }
        }

        // Hashing reads the whole EPUB, so it runs off the main actor.
        let contentKey = await Task.detached {
            try? Self.contentKey(forFileAt: destination)
        }.value
        let book = Book(
            id: id,
            contentKey: contentKey,
            fileName: "\(id).epub",
            title: title,
            author: author,
            addedAt: Date()
        )
        books.append(book)
        books.sort(by: Self.librarySort)
        saveCatalog()
        // A re-imported book is now local, so drop it from the restore hints;
        // the sync engine revives any tombstone on its next reconcile.
        recomputeMissingBooks()
    }

    // MARK: - Mutations

    func delete(_ book: Book) {
        try? fileManager.removeItem(at: fileURL(for: book))
        try? fileManager.removeItem(at: coverURL(for: book))
        coverCache.removeObject(forKey: book.id as NSString)
        books.removeAll { $0.id == book.id }
        saveCatalog()
        // Record a tombstone so a fresh install stops suggesting a book the
        // user intentionally deleted. Files are local-canonical, so this never
        // deletes anything on another device (ADR-0007).
        markCatalogTombstone(for: book)
        recomputeMissingBooks()
    }

    func markOpened(_ book: Book) {
        update(book.id) { $0.lastOpenedAt = Date() }
    }

    func saveProgress(bookID: String, locatorJSON: String?, progression: Double?) {
        update(bookID) {
            $0.locatorJSON = locatorJSON
            if let progression { $0.progression = progression }
            $0.positionUpdatedAt = Date()
        }
    }

    /// The reading position of a book as a sync record, or nil if it has never
    /// been opened. A position with no recorded timestamp falls back to
    /// `.distantPast` so a timestamped remote position always wins.
    func syncPosition(for book: Book) -> AnnotationSyncPosition? {
        guard let locatorJSON = book.locatorJSON else { return nil }
        return AnnotationSyncPosition(
            locatorJSON: locatorJSON,
            progression: book.progression,
            updatedAt: book.positionUpdatedAt ?? .distantPast
        )
    }

    /// Called for every book on every sync reconcile pass. When the position is
    /// stale or already applied, returns before `update`, which would otherwise
    /// re-sort, republish `books` and rewrite the catalog for no change.
    func applySyncedPosition(_ position: AnnotationSyncPosition?, bookID: String) {
        guard let position,
              Self.shouldApplySyncedPosition(position, to: books.first(where: { $0.id == bookID }))
        else { return }
        update(bookID) {
            $0.locatorJSON = position.locatorJSON
            $0.progression = position.progression
            $0.positionUpdatedAt = position.updatedAt
        }
    }

    /// True when applying `position` would change `book`: the book exists, the
    /// position is not older than the local one, and at least one of the three
    /// stored fields differs. Pure so the skip rule is unit-testable without
    /// the on-disk library.
    nonisolated static func shouldApplySyncedPosition(_ position: AnnotationSyncPosition, to book: Book?) -> Bool {
        guard let book,
              position.updatedAt >= (book.positionUpdatedAt ?? .distantPast)
        else { return false }
        return book.locatorJSON != position.locatorJSON
            || book.progression != position.progression
            || book.positionUpdatedAt != position.updatedAt
    }

    // MARK: - Library catalog sync (ADR-0007)

    /// The current local books as sync records, unioned with the sidecar so
    /// deletion tombstones and books only seen on other devices ride along in
    /// the pushed catalog. Present books use `max(addedAt, lastOpenedAt)` as
    /// their `updatedAt` and win over a stale sidecar copy via last-writer-wins.
    /// Books without a `contentKey` are skipped: it is the only cross-device
    /// identity.
    func catalogRecords() -> [CatalogRecord] {
        let local = LibraryCatalog(books: books.compactMap(Self.record(for:)))
        return CatalogSyncMerge.merge(local, syncedCatalog).books
    }

    /// Stores the merged catalog in the sidecar and republishes `missingBooks`.
    /// Writes only the sidecar (never `books`), so it does not trigger the sync
    /// engine's `library.$books` push and cannot start an echo loop.
    func applyMergedCatalog(_ catalog: LibraryCatalog) {
        if catalog != syncedCatalog {
            syncedCatalog = catalog
            saveSyncedCatalog()
        }
        recomputeMissingBooks()
    }

    /// Derives the restore-hint list: catalog records that are not tombstoned
    /// and whose `contentKey` has no matching local book. Pure and static so it
    /// is unit-testable without touching the filesystem.
    nonisolated static func missingBooks(
        from catalog: [CatalogRecord],
        localContentKeys: Set<String>
    ) -> [MissingBook] {
        catalog
            .filter { $0.deletedAt == nil && !localContentKeys.contains($0.id) }
            .map { MissingBook(contentKey: $0.id, title: $0.title, author: $0.author) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private static func record(for book: Book) -> CatalogRecord? {
        guard let contentKey = book.contentKey else { return nil }
        return CatalogRecord(
            id: contentKey,
            title: book.title,
            author: book.author,
            updatedAt: max(book.addedAt, book.lastOpenedAt ?? book.addedAt),
            deletedAt: nil
        )
    }

    private func recomputeMissingBooks() {
        let localKeys = Set(books.compactMap(\.contentKey))
        missingBooks = Self.missingBooks(from: syncedCatalog.books, localContentKeys: localKeys)
    }

    private func loadSyncedCatalog() {
        guard let decoded = JSONFileStorage.load(LibraryCatalog.self, from: syncedCatalogURL) else { return }
        syncedCatalog = decoded
    }

    private func saveSyncedCatalog() {
        JSONFileStorage.save(syncedCatalog, to: syncedCatalogURL)
    }

    /// Records a deletion tombstone for a deliberately removed book. The
    /// tombstone's `updatedAt == deletedAt == now` beats the book's prior live
    /// `updatedAt` (import/open time), so the deletion wins on merge; a later
    /// re-import revives it (updatedAt > deletedAt clears the tombstone).
    private func markCatalogTombstone(for book: Book) {
        guard let contentKey = book.contentKey else { return }
        let now = Date()
        var records = syncedCatalog.books.filter { $0.id != contentKey }
        records.append(CatalogRecord(
            id: contentKey,
            title: book.title,
            author: book.author,
            updatedAt: now,
            deletedAt: now
        ))
        // Fold through the merge so pruning and ordering match a reconcile.
        syncedCatalog = CatalogSyncMerge.merge(LibraryCatalog(books: records), LibraryCatalog(), now: now)
        saveSyncedCatalog()
    }

    private func update(_ id: String, _ mutate: (inout Book) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        mutate(&books[index])
        books.sort(by: Self.librarySort)
        saveCatalog()
    }
}
