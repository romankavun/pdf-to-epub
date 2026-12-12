# ADR 0013: No spell checker: only rules that need no dictionary

- Status: accepted
- Date: 2026-12-12
- Supersedes: [ADR 0007](0007-spell-checker-behind-a-protocol.md)

## Context

ADR 0007 put the system dictionaries behind a protocol. Three features grew
on them: misspelled words (a toggle, a counter and navigation of their own),
*text probably misrecognized* (a block with too many unknown words) and a
style warning for styles made mostly of such blocks.

They cost more than they gave:

- **Noise.** A dictionary cannot tell a misreading from a name, a dialect or
  archaic word, an abbreviation or a word in another language. The single-word
  rule was so noisy that it was off by default. The block rule flagged 100 of
  956 blocks of a clean-page document for its dialect quotes and Russian
  references. It made 112 of a bibliography's 170 note texts look
  misrecognized, so the style warning needed recurring words discounted to
  stay quiet there (9 left).
- **Complexity.** Two kinds of flagged words with separate counts, navigation
  and shortcuts; a filter by document language; a rule for recurring words; a
  detector passed through the app, the conversion, the review and the
  styles; a warning `pagescan` could not give.
- **Little value for the documents the app is for.** On clean pages OCR is
  good, and the rules found almost nothing that was wrong.

The block rule marked a block when at least 8 of its words were judged and
more than 20 % of those were unknown. Measured with the system dictionaries,
on blocks with at least 8 judged words:

| Sample | Blocks | Median unknown share | Blocks above 20 % |
|---|---|---|---|
| Garbled English scanned document (23 pages) | 69 | 0.23 | 40 (58 %) |
| Clean English pages | 32 | 0.03 | 0 |
| Ukrainian clean-page document, mostly modern prose | 744 | 0.03 | 4 (0.5 %) after the language filter |
| Ukrainian clean-page document with dialect quotes and Russian references | 956 | 0.04 | 100 (7 %) after the language filter |

So the rule did work on a badly read document, and only there.

## Decision

1. The app has no spell checker. Every rule that asks a dictionary is gone.
2. A **suspicious word** is found by its characters alone: letters of two
   scripts in one word, or a digit inside a word. Its quick fix swaps the
   look-alike character, which needs no dictionary either.
3. Pages that may have lost their text stay flagged: that check looks at
   where the blocks lie, not at words.

Rejected: keeping the dictionary only to judge whole blocks. It is the most
useful of the three on a poor scan, but it needs the protocol, the system
adapter, the language filter and the skips for names all the same, and on
clean pages it flags mostly quotations and references.

## Consequences

- A poor scan read as near-words ("thc", "rcady") is no longer flagged by
  anything: such a document looks clean in the summary and the review. The
  person has to notice it by reading against the scan. Accepted, because the
  source documents are clean pages; better preprocessing of scanned pages is
  the cure for the rest.
- Names, dialect and foreign quotations are no longer flagged.
- The rules are the same wherever they run, with no system service behind
  them: they carry no state and are not injected.
