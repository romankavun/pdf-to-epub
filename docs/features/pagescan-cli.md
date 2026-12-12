# pagescan: convert a folder of page images or a PDF from the command line

Converts a folder holding one image per page, or a PDF, into an EPUB. It runs the same
pipeline as the [app](app-conversion.md) and exists for batch runs and for
checking results without the UI.

## Usage

```bash
swift run --package-path Packages/ScanCore -c release pagescan <folder-or-file.pdf> \
    [--output <file.epub>] [--title <title>] [--author <author>] [--language <tag>] \
    [--prepared-pages <folder>] [--styles]
```

| Option | Default |
|---|---|
| `--output` | `<name>.epub` next to the input |
| `--title` | The folder name, or the PDF's name without `.pdf` |
| `--author` | None |
| `--language` | `uk`. English is always added as a second recognition language. |
| `--prepared-pages` | None: scanned pages are prepared in a temporary folder that is deleted. With a folder, they are kept there for inspection. |
| `--styles` | Off. Prints the document's [styles](styles.md) after the summary: one line each, grouped by type, with its deciding rule, number of blocks, pages (from 1) and typical look; a [probably wrong](styles.md#probably-wrong) style has its reason on the next line. |

The first page takes up to a minute while Vision loads its model; after that
a page takes well under a second. A 380-page sample set converts in about
100 seconds.

Progress is printed every 25 pages. It ends with how many pages were
prepared as scanned pages (0 for clean pages) and a summary: chapters, headings, paragraphs, figures, whether a
cover was found, the notes linked, and the references and note texts that
could not be linked. The last line says what looks wrong, by the same rules as
the app's [review](review.md#what-counts-as-suspicious): the number of
suspicious words and of
[pages that may have lost their text](review.md#pages-that-may-have-lost-their-text).
A saved project's ignored words play no part: `pagescan` does not read projects.

## What it does

1. **Import** (`Importing`): a PDF is first drawn into PNG page images in a
   temporary folder that is deleted at the end; see [PDF import](pdf-import.md).
   For a folder, takes the `png`, `jpg`, `jpeg`, `tif`, `tiff`
   and `heic` files directly inside the folder, ordered the way Finder sorts
   names (`page_2` before `page_10`). Hidden files and subfolders are ignored.
2. **Preprocessing** (`Preprocessing`): when the document is made of scanned pages, each
   page is cropped off the scanner bed, cleaned and levelled before
   anything reads it; see [scanned pages](scan-preprocessing.md).
3. **OCR** (`OCR`): recognizes text lines with Apple Vision, on device.
4. **Pictures** (`Conversion`, `LayoutAnalysis`): illustrations are cut out
   and the cover is taken from the first page; see
   [illustrations](illustrations.md).
5. **Layout** (`LayoutAnalysis`): see [layout analysis](layout-analysis.md).
   The weight of each line's ink is measured from the page image to tell
   bold headings from text.
   Note markers are located by colour, erased before step 3 and linked to
   the note texts here; see [notes](notes.md).
6. **Chapters** (`Conversion`): a new chapter starts at every level 1
   heading. Text before the first heading becomes a chapter named after the
   document.
7. **Export**: see [EPUB export](epub-export.md).

## Known limits

- A password-protected PDF is refused; remove the password first.
- A Vision request occasionally never answers (seen about once per few
  thousand pages, with and without other conversions running). Each request
  has a 180-second limit and is started up to three times; if that fails the
  tool stops with `timedOut` and the page's path instead of hanging. Whether
  a retry recovers a stuck request has not been observed yet.
- Headings set at body size are not detected, so a document that uses them
  comes out as a single chapter.
- Notes are found only when their markers are drawn as blue links, as in
  the sample sets.
- No review step: the output is exactly what the heuristics produced. To
  look at the result against the scans, use [review](review.md) in the app.
