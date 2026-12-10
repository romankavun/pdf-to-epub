import DocumentModel
import Foundation
import LayoutAnalysis
import OCR
import Preprocessing

/// The outcome of converting a document: its located blocks and notes and
/// what could not be resolved on the way, for the user to review.
///
/// The ``document`` is built from the located blocks and notes; nothing
/// keeps blocks and their places in separate lists (ADR 0012).
public struct Conversion: Sendable, Equatable {
    public var metadata: DocumentMetadata
    /// Headings, paragraphs and figures in reading order, each with its block
    /// source and, as recognition produced it, its block style.
    /// ``LayoutAnalysis/BlockSource/page`` indexes ``pageURLs``.
    public var locatedBlocks: [LocatedBlock]
    /// The notes that text refers to, each with the block source and block
    /// style of its note text.
    public var locatedNotes: [LocatedNote]
    /// The lines left out of the document as page furniture, kept so the
    /// style overview can show them.
    public var pageFurniture: [PageFurniture]
    /// Image files used by figures and the cover.
    public var images: [ImageResource]
    /// The image of ``images`` used as the cover, if any.
    public var coverImageID: ImageResource.ID?
    /// The page images the document was converted from, in reading order.
    public var pageURLs: [URL]
    /// Note references left in the text as plain labels because no note
    /// could be matched to them.
    public var unlinkedReferences: Int
    /// Note texts left in the body as paragraphs because nothing refers to
    /// them.
    public var unlinkedNotes: Int

    public init(
        metadata: DocumentMetadata,
        locatedBlocks: [LocatedBlock],
        locatedNotes: [LocatedNote] = [],
        pageFurniture: [PageFurniture] = [],
        images: [ImageResource] = [],
        coverImageID: ImageResource.ID? = nil,
        pageURLs: [URL] = [],
        unlinkedReferences: Int = 0,
        unlinkedNotes: Int = 0
    ) {
        self.metadata = metadata
        self.locatedBlocks = locatedBlocks
        self.locatedNotes = locatedNotes
        self.pageFurniture = pageFurniture
        self.images = images
        self.coverImageID = coverImageID
        self.pageURLs = pageURLs
        self.unlinkedReferences = unlinkedReferences
        self.unlinkedNotes = unlinkedNotes
    }

    /// The document for the review and the EPUB: the blocks cut into
    /// chapters (``DocumentModel/Chapter/chapters(from:fallbackTitle:)``),
    /// the notes, the images.
    public var document: Document {
        Document(
            metadata: metadata,
            chapters: Chapter.chapters(from: blocks, fallbackTitle: metadata.title),
            notes: notes,
            images: images,
            coverImageID: coverImageID
        )
    }

    /// The blocks of ``locatedBlocks`` alone, in reading order.
    public var blocks: [Block] {
        locatedBlocks.map(\.block)
    }

    /// The notes of ``locatedNotes`` alone.
    public var notes: [Note] {
        locatedNotes.map(\.note)
    }
}

/// Runs the whole pipeline from page images to a ``Document``.
public struct DocumentConverter: Sendable {
    /// A picture on the first page at least this tall, as a fraction of the
    /// page height, is taken to be the document's cover.
    static let coverHeight = 0.5

    private let engine: any OCREngine
    private let pictureExtractor: any PictureExtractor
    private let markerLocator: any NoteMarkerLocator
    private let inkMeasurer: any LineInkMeasurer
    private let analyzer: LayoutAnalyzer
    private let preparer: (any PagePreparing)?

    /// - Parameter preparer: Prepares each page image before anything reads
    ///   it, for scanned pages; `nil` reads the pages as they are.
    public init(
        engine: any OCREngine,
        pictureExtractor: any PictureExtractor = ImagePictureExtractor(),
        markerLocator: any NoteMarkerLocator = ImageNoteMarkerLocator(),
        inkMeasurer: any LineInkMeasurer = ImageLineInkMeasurer(),
        analyzer: LayoutAnalyzer = LayoutAnalyzer(),
        preparer: (any PagePreparing)? = nil
    ) {
        self.preparer = preparer
        self.engine = engine
        self.pictureExtractor = pictureExtractor
        self.markerLocator = markerLocator
        self.inkMeasurer = inkMeasurer
        self.analyzer = analyzer
    }

    /// Converts the pages at `pageURLs` and returns the document alone; see
    /// ``analyze(pageURLs:metadata:progress:)``.
    public func convert(
        pageURLs: [URL],
        metadata: DocumentMetadata,
        progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async throws -> Document {
        try await analyze(pageURLs: pageURLs, metadata: metadata, progress: progress).document
    }

    /// Converts the pages at `pageURLs`, given in reading order.
    ///
    /// With a preparer, the document's ``InputProfile`` is decided first, then
    /// each page is prepared before anything reads it, and every stage reads
    /// the prepared image; the result's ``Conversion/pageURLs`` are the
    /// prepared images, so block boxes refer to what the review shows. A document
    /// of scanned pages is laid out as print
    /// (``LayoutAnalysis/LayoutAnalyzer/forScannedPages``): running lines may
    /// drift between pages and line-end hyphens are the typesetter's.
    ///
    /// Pages are processed one after another. The call honours task
    /// cancellation between pages.
    ///
    /// Illustrations are embedded as `figure-NNN.png`, numbered in reading
    /// order. When the first page is mostly one picture, that picture
    /// becomes the cover and the page contributes nothing else: the text on
    /// a cover repeats the title page.
    ///
    /// Note markers are located by colour and erased before recognition, so
    /// they do not corrupt the words next to them; their labels are read
    /// separately and the references are linked to the note texts.
    ///
    /// - Parameter progress: Called after each page with the number of pages
    ///   done and the total.
    public func analyze(
        pageURLs: [URL],
        metadata: DocumentMetadata,
        progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async throws -> Conversion {
        var pages: [PageContent] = []
        pages.reserveCapacity(pageURLs.count)
        var images: [ImageResource] = []
        var coverImageID: ImageResource.ID?
        var preparedURLs: [URL] = []
        preparedURLs.reserveCapacity(pageURLs.count)
        let profile = try preparer?.profile(ofDocumentWith: pageURLs)

        for original in pageURLs {
            try Task.checkCancellation()
            let url = try profile.flatMap { try preparer?.prepare(pageAt: original, as: $0) } ?? original
            preparedURLs.append(url)
            let (lines, markers) = try await recognize(pageAt: url)
            let lineInk = try inkMeasurer.ink(inImageAt: url, lines: lines)
            let extracted = try pictureExtractor.pictures(inImageAt: url, lines: lines)
                .sorted { $0.box.minY < $1.box.minY }

            let cover = pages.isEmpty
                ? extracted.max { $0.box.height < $1.box.height }
                .flatMap { Double($0.box.height) >= Self.coverHeight ? $0 : nil }
                : nil
            if let cover {
                let image = Self.image(id: "cover", data: cover.pngData)
                images.append(image)
                coverImageID = image.id
                pages.append(PageContent(lines: []))
            } else {
                var pictures: [PagePicture] = []
                for picture in extracted {
                    let number = String(images.count(where: { $0.id != coverImageID }) + 1)
                    let id = "figure-" + String(repeating: "0", count: max(0, 3 - number.count)) + number
                    images.append(Self.image(id: id, data: picture.pngData))
                    pictures.append(PagePicture(imageID: id, box: picture.box))
                }
                pages.append(PageContent(lines: lines, pictures: pictures, markers: markers, lineInk: lineInk))
            }
            progress(pages.count, pageURLs.count)
        }
        let layout = (profile == .scannedPage ? analyzer.forScannedPages : analyzer).layout(of: pages)
        return Conversion(
            metadata: metadata, locatedBlocks: layout.locatedBlocks, locatedNotes: layout.locatedNotes,
            pageFurniture: layout.pageFurniture, images: images, coverImageID: coverImageID, pageURLs: preparedURLs,
            unlinkedReferences: layout.unlinkedReferences, unlinkedNotes: layout.unlinkedNotes
        )
    }

    /// The text lines of a page and its note markers with their labels.
    private func recognize(pageAt url: URL) async throws -> (lines: [TextLine], markers: [NoteMarker]) {
        let markerBoxes = try markerLocator.markers(inImageAt: url)
        let lines = try await engine.recognize(imageAt: url, erasing: markerBoxes).lines
        let labels = markerBoxes.isEmpty ? [] : try await engine.readLabels(inImageAt: url, regions: markerBoxes)
        let markers = markerBoxes.enumerated().map { index, box in
            NoteMarker(box: box, label: index < labels.count ? labels[index] : "")
        }
        return (lines, markers)
    }

    private static func image(id: ImageResource.ID, data: Data) -> ImageResource {
        ImageResource(id: id, filename: id + ".png", mediaType: "image/png", data: data)
    }
}
