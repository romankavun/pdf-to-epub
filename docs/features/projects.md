# Projects: keeping a document and its corrections

A converted document is saved as a project so that a long document can be reviewed
over several sessions.

## Usage

- When a conversion finishes, the app writes `<folder or PDF name>.scanproject`
  next to the folder of scans or the PDF (`<name> 2.scanproject` if that is
  taken by something else). The
  summary shows its name and *Show in Finder*. Nothing is asked.
- Words ignored in the review's quick fixes are corrections too
  ([ADR 0014](../adr/0014-ignored-word-is-a-correction.md)): they are saved
  with the others, count in *Corrections* on the summary, and undo takes them
  back.
- Every correction is written as soon as it is made. There is no save
  button, and quitting loses nothing.
- What can be undone and redone is saved with the corrections
  ([ADR 0015](../adr/0015-undo-history-saved-as-differences.md)): after
  opening the project again, *Undo* goes on from the last correction, however
  long ago it was made. The number of steps is not limited.
- Open a project with *Choose Folder…* (⌘O) or by dropping it on the window:
  the app tells a project from a folder of scans. The document opens on the
  summary, with title, author and language restored, ready for *Review…* and
  *Save EPUB…* (exported with the corrections applied).
- A project is never converted again under its corrections
  ([ADR 0011](../adr/0011-no-convert-again.md)). Opening a folder or PDF
  that already has `<name>.scanproject` beside it shows *Already converted*
  with **Open Project**, and **Start Over…** in place of *Convert*. Start
  over asks first, converts the document into a new project, and only then
  moves the old one, with its corrections, to the Trash; a cancelled or
  failed run leaves it alone. If the old project cannot be moved, the
  summary says so and the new one is saved as `<name> 2.scanproject`.
- If the project cannot be written (a read-only disk, say), the summary says
  so; the document and the corrections stay usable until the window is closed.

## What is in the folder

```
Name.scanproject/
  project.json       the conversion: the located blocks and located notes (each
                     with its place on the page and its style), the page furniture,
                     the paths of the scans (relative for `pages/`), the metadata (no image bytes)
  images/            one file per figure and the cover
  pages/             page images drawn from a PDF or prepared from scanned pages
                     (absent for a folder of clean pages)
  corrections.json   the user's decisions, ignored words included, and the steps
                     that *Undo* and *Redo* go through
```

Both JSON files carry `formatVersion`: 5 for `project.json`, 2 for
`corrections.json`. Each block is stored with its place and its
[style](styles.md) in one entry ([ADR 0012](../adr/0012-located-blocks.md));
chapters are cut from the blocks when the project opens. Only version 5, the
first to keep the undo history, is
read. A project of an older version (1 to 4) does not open: the app says it
is from an earlier version and to open its PDF or folder and choose
*Start Over*, which converts the document again into a new project (the
old corrections are not carried over). A newer version than the app knows
is refused too. Corrections have a file of their
own because they change after every edit and are small. In it, `history` holds
the list of `corrections` and, under `undo` and `redo`, the steps: each is
the difference between the corrections before and after one change, what was
removed and what was inserted at which place in the list. The corrections and
their steps are written together in one atomic write. If the file was changed
by hand so that the steps do not fit the corrections any more, the project
opens with the corrections and an empty undo history. A project is never
converted again ([ADR 0011](../adr/0011-no-convert-again.md)), so
`project.json` is written once.
The folder is written beside the destination and moved into place, so a
crash while creating it leaves no half-written project.

## Known limits

- Scans in a folder are not copied into the project; their paths are stored.
  If the folder is moved or renamed, the review shows no page images (the
  document and EPUB export still work). Pages drawn from a PDF, and pages of a
  scanned page prepared for recognition ([scan preprocessing](scan-preprocessing.md)),
  are different: they are moved into the project's `pages/` folder and stored relative to
  it, so the project works after the PDF is moved or deleted and after the
  project itself is moved. They cost disk space (about the size of the
  document's clean pages as PNG).
- Replacing the conversion of an existing project is not atomic: a crash in
  the middle leaves a project that reports itself as damaged.
- A project cannot be moved to another name from inside the app; moving the
  folder in Finder is fine.
- One window, one document: opening another project or folder closes the
  current one.
