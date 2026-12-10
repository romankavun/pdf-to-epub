# ADR 0012: A block travels with its place and style as one located block

- Status: accepted
- Date: 2026-12-10
- Builds on: [ADR 0005](0005-corrections-apart-from-recognition.md),
  [ADR 0008](0008-merge-and-split-corrections.md),
  [ADR 0011](0011-no-convert-again.md)

## Context

A block, its block source and its block style were kept in three parallel
lists (blocks, `blockSources`, `styles.blocks`, and the same three for notes),
held together only by their order. Nothing owned that alignment:

- About ten call sites checked that the lists had the same length and
  silently did nothing when they did not.
- Merges and splits rebuilt blocks and sources but copied the block styles
  through unchanged, so after a merge the styles no longer matched the blocks.
- Finding a block by its place used three hand-written rules in three files:
  the correction rule (same place), "starts here" after a split shrinks the
  first part, and "covers here" after a merge absorbs the next block.
- Layout analysis kept the lists in step with a deferred check when a note
  text left the flow of blocks.

## Decision

1. A block and its block source are one value, a **located block**; a note
   and the block source of its note text are a **located note**. A block
   cannot be made without its block source. Lists of them are what layout
   analysis produces, what a conversion stores, and what corrections change;
   the `Document` (chapters) is built from them for the review and the EPUB.
2. Block styles describe recognition only. A located block carries its block
   style as recognition produced it; a block that a merge or split made has
   none. Page furniture is not a block and stays a list of its own.
3. Finding a block by its place is done by the located blocks only, through
   three named lookups: same place (a block anchor's rule), starts at, and
   covers. Callers do not write their own predicate over block sources.
4. Block anchors stay the identity of a block for corrections (ADR 0005,
   ADR 0011); positions in the list are not.
5. The project file stores located blocks and notes directly, as format
   version 3. Versions 1 and 2 are no longer read.

Rejected: keeping the parallel lists and joining them once after layout
analysis (the deferred check would stay where the lists are born, and the
join itself could meet lists of different lengths); keeping block styles
aligned through merges and splits (a merged block has no recognized style);
an optional block source (it brings back every "is there a source?" check).

## Consequences

- A project made before format 3 does not open. The user opens its source
  and chooses *Start over*; that project's corrections are lost. This was
  accepted because no existing project had corrections worth keeping.
- A damaged project file can no longer hold mismatched lists; it fails to
  decode and is reported as a damaged project.
- Tests that need blocks but not places build them with a helper that gives
  each block a made-up block source.
