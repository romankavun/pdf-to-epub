# ADR 0015: The undo history is saved with the corrections, as differences

- Status: accepted
- Date: 2026-12-12
- Builds on: [ADR 0005](0005-corrections-apart-from-recognition.md),
  [ADR 0014](0014-ignored-word-is-a-correction.md)

## Context

Undo kept a full copy of the corrections for every step, in memory only. A
project is reviewed over several sessions, so a mistake noticed after opening
it again could not be taken back.

## Decision

1. One value, `CorrectionHistory`, owns the corrections as they are now, the
   steps that led to them and the steps taken back. Its callers record a new
   state, undo and redo; they never see how a step is kept.
2. A step is the difference between two neighbouring states
   (`CollectionDifference`), which can be applied in both directions.
3. The history is part of `corrections.json`: the corrections and their steps
   are one value, written in one atomic write, so they cannot disagree.
4. Steps that cannot be read, or that do not lead to the corrections they are
   saved with (a file changed by hand), are all dropped when the project
   opens. The corrections are kept.
5. The project format becomes version 5. Earlier versions are not read and
   nothing is carried over.

Rejected:

- *Saving a copy of the corrections for every step.* The file is written again
  after every correction, and it would grow with the square of their number.
- *A file of its own for the history.* Two files cannot be replaced in one
  atomic write, so after a crash the steps might belong to other corrections.
- *A limit on the number of steps.* A difference is about as large as the
  correction it records, so there is nothing to save by forgetting steps.

## Consequences

- A project made before format 5 does not open. The user opens its source and
  chooses *Start over*; that project's corrections are lost.
- The file grows with every change, undone decisions included, and never
  shrinks on its own; only a change made after an undo drops the steps that
  could have been redone.
- *Undo* can take back a change made long ago on a page far from the one being
  viewed, so the review goes to the block that changed
  ([review](../features/review.md#undo-and-redo)).
