# ADR 0014: An ignored word is a correction

- Status: accepted
- Date: 2026-12-12
- Builds on: [ADR 0005](0005-corrections-apart-from-recognition.md)

## Context

The words ignored in the review were a list beside the corrections, in a file
of their own (`ignored-words.json`), because ignoring a word changes no text.
But it is a decision of the person like the others, and being apart cost it
what the others have:

- *Undo* did not take it back, and there was no other way to flag the word again.
- It had its own path through the project: its own saving, and no word to
  whoever follows the project's changes, so the summary kept counting the word.

## Decision

1. *Ignore This Word* records a sixth kind of `Correction`, `ignoreWord`,
   holding the lowercased word. A `CorrectionSet` has at most one per word and
   answers which words are ignored.
2. It is one step of undo and redo, is saved in `corrections.json`, and counts
   in the summary's *Corrections*.
3. Applying it changes no text. It always counts as applied, also when the
   document does not have the word (a later edit may have removed it): there
   is no block it could fail to find.
4. `ignored-words.json` is gone, and the project format becomes version 4.
   Earlier versions are not read and nothing is carried over.

Rejected: keeping the list beside the corrections and giving it an undo of its
own. One *Undo* command would have to order the steps of two histories, and
every new follower of the project would have to remember both.

## Consequences

- A project made before format 4 does not open. The user opens its source and
  chooses *Start over*; that project's corrections and ignored words are lost.
- A change that only ignores a word derives the whole corrected document
  again, as every correction does.
