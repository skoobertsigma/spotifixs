# Settings search harness

`Settings/SGSettingsIndex.m` and `Settings/SGSettingsSearch.m` run against pages of plain `SGModRow` rows.
The harness builds and exits nonzero on failure.
Only the fonts and plan-label harnesses use `search-attach-stub.m`; this harness links the real search field.

```sh
sh harness/settings-search/build.sh
```

Mac Catalyst's UIKit, no simulator, no network, no phone. The build products stay in `build/` (gitignored), and
`CFFIXED_USER_HOME` points inside it, so the recents the check writes never touch the real defaults domain.

## What it covers

- **Search tint.** Native and Redesigned launches check default and custom accents at attachment, then preference
  and page theme changes on cached and active search bars, their text fields and the recents Clear button.
- **Search work.** A recent destination shared by two rows opens one of 32 page factories. A typed query
  promotes the index to full search. Later, better matches displace lower ranks without mutating the
  previous table snapshot. Hidden and moved places, stale callbacks and mixed Hangul queries are covered.
  The host pauses refresh while results cover it, and 120 unchanged footer layouts reuse one measurement.
  Each visible value is read once per tick. Changing a value preserves the info button and disabled state.

- **Incremental indexing.** A full query reads the searched page itself and builds no page under it on entry;
  the first pass builds one page and the second the one after it; a query typed between passes matches the rows read
  already and is matched again as each pass adds to them; a stopped build is not continued by a pass already
  requested, and an old build's pass leaves a new build alone; the results are told once per pass that read a page and
  once when the pages end. Depth three and the 60-result cap hold. One case drives the **real run loop**: after
  `scheduleStep` nothing else calls the index, and every page within reach is read and `running` ends.
- **Keywords (candidate 4).** A word only `SGModRow.searchKeywords` holds is found; a row whose title holds the word
  lands over one that only its keywords or its trail hold (both ways round); the trail's page and the row's subtitle
  are found too; full-width text, diacritics and Korean initials all still match. A row `SGModRow.visible` hides is
  left out, and a switch that shows it needs the pages read again.
- **What a hit picks (both).** A row that opens a page is found as that page; a row of a page opens the page it sits
  on; a choice row is the row, not its list.
- **Recents (candidate 6).** Newest first, once each, six at most; a place is the **names** of the settings led
  through (`SGModRow.searchIdentifier`, else the row's key), never a title and never the typed query; a place the
  current look no longer has is skipped; a place written outside the search is read back, and Clear removes what was
  stored. A switch row is named by its key with nothing set; a row (or a row under a page row) with no name has no
  place and is never stored.
- **A look switch.** Two rows of one title, named per look, are two places: after the look changes, the other look's
  place resolves to nothing and the title's other row is a place of its own.
- **A language switch.** The same place finds its row after its title is translated.
- **A title two pages share.** Each row's own name tells them apart, so a recent opens the row it was.

## What it does not cover

Real `App/Pages.m` page builders and their cost, or pixel rendering of the caret and results on iPhone.
