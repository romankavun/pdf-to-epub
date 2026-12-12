# Corrections: fixing the document in review

In [review](review.md) the user can change what the pipeline got wrong.
Nothing is overwritten: each correction is recorded on its own and applied
on top of the recognized document, so it can be undone, and it survives
[converting the document again](projects.md).

## Usage

Click a block (on the scan or in the list); buttons appear under its card.

- **Type** (paragraphs and headings): *Paragraph*, *Heading 1-3*, *Ignore*,
  or *Reset to Recognized Type*. A level 1 heading starts a new chapter in
  the EPUB, so the chapters change with it.
- **Ignore** leaves the block out of the document (a page decoration, a stray
  scan). It stays in the review, greyed and marked *Ignored*, with
  *Bring Back* to put it in again. A figure can only be ignored.
- **Quick fix**: clicking a flagged word in the review replaces it with a
  suggestion; this is recorded as an ordinary text edit (see
  [review](review.md#quick-fixes)).
- **Ignore This Word**, in the same row, stops flagging the word everywhere
  without changing the text. It is one correction and one step of undo.
- **Edit Text** (paragraphs, headings, notes) and **Edit Caption**
  (figures) open the text in an editor; *Save Text* is ⌘Return, *Cancel* is
  Esc. A note reference is shown as its label in `⟦ ⟧` brackets: keep the
  brackets to keep the note, delete them to drop the reference.
- **Undo** (⌘Z, toolbar) takes back the last correction, one step at a time,
  and **Redo** (⇧⌘Z) brings it back. The steps are saved in the
  [project](projects.md), so a correction can be undone after the project was
  closed; both [go to the block that changed](review.md#undo-and-redo). Giving a block the type you already gave it is not a step.

### Merging and splitting blocks

- **Merge with Next** (paragraphs and headings) joins the next block into
  the selected one: one block with both texts, a space between, and the type
  of the selected block. Use it for a paragraph that the pipeline cut in two
  (a page break it did not recognize, a stray line gap). The next block has
  to be a paragraph or heading too. Edits made to either block are kept.
- **Split at Cursor** (in the editor of a paragraph or heading): put the
  cursor where the block should be cut and press it. The spaces at the cut
  go, each part keeps its emphasis and note references, and each part can
  then get its own type. The text has to be unchanged in the editor, and
  the block must not have been edited or touched by *Replace Everywhere*,
  because the cursor position is read in the recognized text. Save or undo
  the edit first.
- **Splitting a note text** works the same way (a note's *Edit Text* has
  *Split at Cursor*). The first part stays the note; the rest becomes a
  paragraph of the document, placed among the blocks by where it lies on the
  page, so it can be made a heading. Use it when the end of the notes ran
  into the text that follows them.
- Both are steps of undo. A merged block is shown on all the pages it
  covers; the review marks it as continued like a paragraph across pages.
  To take back a merge later, split the block where the join is.

### Applying a correction to similar blocks

After a paragraph becomes a heading (or the other way round, or the level
changes), the bar below the review offers the same type for blocks that
look like it: *Apply to All*, *Choose…* (a list with a switch per block, with
page and the start of the text), or *Not Now*. One step of undo takes the
whole group back. Blocks the user already decided about are never offered.

"Looks like" is judged from the page only: the same height (within 25 %)
and the same left edge or centre line (within 2 % of the page width), among
blocks of the type the changed block had. Text is not compared. Ignoring is
never offered to other blocks, because a wrong match would drop text.

After a text edit that fixed exactly one word, and that word stands
elsewhere, the bar offers *Replace Everywhere*: every whole word (no letter,
digit or apostrophe against it) in blocks, captions and notes. It is
recorded as one rule and applies to the whole document, including text read
later if the document is converted again.

### Changing a whole style

*Change to…* in a selected [style](styles.md)'s header (styles sidebar of
the [review](review.md#the-styles-sidebar)) gives every block of the style
one type: Paragraph, Heading 1–3 or Ignore, the types a single block can be
changed to; a figure style can only be ignored, and note texts and page
furniture cannot be changed. It is the mechanism of *Apply to All* above,
with the style choosing the blocks instead of `SimilarBlocks`: one ordinary
`retype` per block, as one step of undo. There is no new correction kind
and the project format does not change.

- Blocks you already gave a type (or ignored) are left as they are, as
  proposals never offer them.
- Blocks a merge or split changed are left as they are too: they no longer
  stand as recognized, and the merged block may hold another style's text.
- The header says how many blocks changed and how many were left as they
  are. The report goes when the project or the selected style changes.
- The style stays in the list, since styles come from recognition, and
  counts its blocks as corrected. A later change to one block is a later
  correction and wins. A [probably-wrong](styles.md#probably-wrong) mark
  stays too.

`ReviewModel.typeChoices(for:)` and `changeType(of:to:)` (`AppModel`) hold
the logic; `ProjectModel.setType(_:for:)` records the anchors as one step.

## How it is built

- `Corrections` module (pure, no UI): `CorrectionSet` holds the user's
  decisions as values (`retype`, `edit`, `replaceWord`, `merge`, `split`,
  `ignoreWord`) and applies them to
  a `Conversion`, giving the document to export, the ignored blocks and the
  corrections that found nothing to act on. `SimilarBlocks` finds
  candidates; `WordReplacement` recognizes a one-word fix.
- `merge` and `split` are applied first, in the
  order they were made ([ADR 0008](../adr/0008-merge-and-split-corrections.md));
  edits and types then see the blocks as they are after them.
- `ignoreWord` changes no text and always counts as applied: the set answers
  which words are ignored, and the [quality report](review.md#how-it-is-built)
  leaves them out ([ADR 0014](../adr/0014-ignored-word-is-a-correction.md)).
- A correction finds its block by where it lies on the scan (`BlockAnchor`,
  [ADR 0005](../adr/0005-corrections-apart-from-recognition.md)).
- An edit stores the recognized text it was made against and the new text.
  Applying it replaces only the stretch between the common start and end of
  the two, so emphasis in the rest of the block and note references outside
  the change stay as they were.
- `CorrectionHistory` (`Corrections`) holds the set as it is now with the steps
  that can be undone and redone, each as the difference between two
  neighbouring sets ([ADR 0015](../adr/0015-undo-history-saved-as-differences.md)).
  It is what a project saves.
- `ProjectModel` (`AppModel`) keeps the base conversion and the history, derives
  the corrected conversion after every change, saves
  and then tells its listeners. `ReviewModel` exposes the actions and the
  proposals to the views.
- Everything shown about a project follows its listeners
  (`ProjectModel.tell(_:_:)`): the review rebuilds its pages and
  `ConversionModel` counts the [summary](app-conversion.md) again, so neither
  depends on who made the change. Listeners are called on the main actor before
  the change returns. The project holds them weakly: a review that closed, or a
  window that moved on to another project, is not told any more.

## Known limits

- Editing flattens nothing, but it cannot add formatting: new text takes the
  style of the text it replaces.
- A note reference typed in the editor has nothing to point to and is
  dropped; a deleted one is gone until the text is edited back.
- A note that loses its last reference (the block was ignored or edited) is
  left out of the EPUB.
- No redrawing of a block's region, no
  changing a note's type, no figure to paragraph. Page numbers and running
  headers still have to be ignored one by one (or are left in).
- Chapters follow level 1 headings only; there is no way yet to start a
  chapter elsewhere or merge two.
- Where a block is cut on the scan is estimated: each area of the block is
  given the characters it could hold (lines times width) and the shorter
  part's text is laid out from its own end. An area of a line or two (a
  heading) is never cut, and a cut near the edge of an area is moved to
  it. The outline of a part can still be a little off; undo and redo the
  split at a slightly different place if it matters.
