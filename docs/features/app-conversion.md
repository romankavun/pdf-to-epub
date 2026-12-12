# App: convert a folder or PDF and save the EPUB

The app's main window takes a folder of page images, or a PDF, through the same
pipeline as [`pagescan`](pagescan-cli.md) and saves the result as an EPUB.
The result can be [reviewed](review.md) against the scans before saving,
but not edited yet: what the pipeline produces is what gets saved.

## Usage

1. **Open a folder or PDF**: press *Choose Folder or PDF…* (⌘O) or drop it
   on the window. A folder must hold one image per page directly inside it.
   A PDF that cannot be read, is password-protected or has no pages is
   reported; see [PDF import](pdf-import.md).
2. **Check the metadata**: the title is preset to the folder's name or the
   PDF's name without `.pdf`; the
   author is optional; the language is Ukrainian or English. English is
   always recognized as a second language.
3. **Convert**: for a PDF the pages are first drawn as images (*Drawing the
   pages…*, with a progress bar). Then the window shows the scan of the page being recognized,
   and how many pages are done. Only the scan is shown, not what was
   recognized on it. After the last page the progress bar reads
   *Assembling the document…* while layout analysis runs. The first page takes
   about a minute while Vision loads its model. *Cancel* returns to the
   metadata form.
4. **Review the numbers**: chapters, headings, paragraphs, illustrations,
   notes and whether a cover was found, for the document with its
   corrections applied. *Needs attention* appears when note
   references or note texts could not be linked; see [notes](notes.md).
   Suspicious words are counted in the background and counted again after
   every change in the review, undo and redo included.
   [Ignored words](review.md#quick-fixes) are left out.
5. **Review…** (⌘R): see [review](review.md).
6. **Save EPUB…** (⌘S): the save panel suggests `<name>.epub` next to the
   folder or PDF. After saving, *Show in Finder* reveals the file. The document can be
   saved more than once.

The interface is in English, with a Ukrainian localization
(`App/PDFToEPUB/Localizable.xcstrings`).

## How it is built

`ConversionModel` (`AppModel` module in `ScanCore`) holds the window's state
as one `phase`: empty, ready, converting, finished or failed. It talks to
the rest of the package through the `ConversionPipeline` protocol, so its
tests run against a fake with no files or Vision involved. `LivePipeline` is
the real one. The SwiftUI views in `App/` only render the phase and forward
button presses.

The model also owns the numbers on the summary screen: `summary` counts the
structure of the corrected document, and `countedSummary` adds suspicious
words, counted off the main actor. Both take what looks wrong from the
`QualityReport` the review is built from ([review](review.md#how-it-is-built)). `ProjectModel` reports each
change of its corrections to the model, which counts again and drops a count that a newer change overtook. So the view decides nothing about
when to count, and the tests check the counts through `ConversionModel`.

The page being recognized (`pageInProgress`) is derived from the count of
pages done, not reported by the pipeline: pages are recognized one after
another, so page N + 1 starts as soon as page N is reported done. The view
loads a scaled-down copy of the scan off the main actor and keeps the
previous scan on screen until the next one is ready.

`AppModel` imports Observation, not SwiftUI or AppKit, so the rule that
`ScanCore` has no UI imports still holds.

## Known limits

- *Ignore This Word* does not start a new count by itself: the number of
  suspicious words drops with the next correction or when the project is opened
  again ([#41](https://github.com/romankavun/pdf-to-epub/issues/41)).
- Cancelling takes effect in the window at once, but Vision finishes the
  page it is on in the background before the pipeline stops.
- A finished conversion is saved as a [project](projects.md) beside the
  folder. Opening another folder or project closes the current one.
- Pages are shown as they come, about one a second; none is held on screen
  longer so it can be read.
- A failed conversion can only be retried from the first page.
- Errors other than a bad folder and a recognition timeout are shown with
  their technical description, in English.
- One language per document in the picker; other BCP 47 tags are available only
  from `pagescan`.
