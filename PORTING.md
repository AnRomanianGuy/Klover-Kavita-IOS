# Porting Klover from Android to iOS

Android source of truth: the Android app, [Klover-Kavita-Android](https://github.com/AnRomanianGuy/Klover-Kavita-Android) (Kotlin, Compose). This app is SwiftUI with UIKit where it wins
(the page pager, zoom, page curl), Core Text for EPUB, and no third-party packages.

## Ported
- Sign-in (password / API key), token refresh, several profiles (picker, editor, photo, shapes, tones, holiday border)
- Home (continue reading carousel, stats / continue card, recently updated / added), Library + Want to Read with search
  suggestions, filters, library chooser, sort; series page (header, chips, summary, volume / chapter / special tiles,
  volume sheet, mark read, download, AniList sheet); quick actions via context menu with preview
- Readers: comics/manga (paged, spreads, RTL, zoom, tap zones, page turns incl. curl, trim / auto contrast / touch-up),
  webtoon (strip, zoom, auto-scroll), PDF (PDFKit), EPUB (native: own HTML/CSS reader, Core Text pages, own selection; themes, fonts, margins, search, highlights and
  notes, bookmarks, footnotes, contents, Kavita scroll-id sync, read aloud)
- Progress/marks queues with retry, incognito, reading stats, pace and time-left (with accuracy calibration), history,
  bookmarks/flags, garden (clovers, badges, weekly goal, recap), year recap card, streak
- Offline: downloads (images, PDF, EPUB incl. resources), Wi-Fi only, parallel, smart downloads, cleanup, offline reading
- Settings (Account / Appearance / Reader, ~100 options), backup export/import, Romanian localization (generated from
  the Android strings by `Tools/make_localizable.py`), seasonal events, diagnostics report, AniList tracking, new-chapter
  notices (background refresh)

## Ported since
- MangaDex (`Core/Lookup/MangaDex.swift`): real volume covers and chapter names; inner chapters of a single-file volume come from the
  page names (`Core/Chapters/InnerChapters.swift`) first, then from MangaDex page counts. The demo has "Lantern Festival" (series 34),
  whose volumes are single files with pages named like `ch001_001.png`, like the Android mock's `--inner` option.

- Foldable iPhone (`Core/Fold/FoldState.swift`, from `UIHingeInteraction`, iOS 27.1): tabletop reader (page above, controls below), book posture
  (two pages with a spine and a mid-spine curl for EPUB, two pages for comics; the app's own screens are left as they are). The system gives only the
  hinge angle, so the fold is taken to run through the middle of the long side: a landscape window is a book, a portrait one a tabletop.
  The Duo's inner display (669 x 951 pt) is two of its outer screens (466 x 678 pt). Sheets are not yet kept off the fold.
- EPUB engine, closer to Android's: the book's `.reading-section` scope, list marker styles, page breaks, `::before`, `::after` and
  `::first-letter`, text-transform and letter-spacing, line breaks, SVG, tables, floats and drop caps with the text flowing round them,
  superscripts, vertical text (upright CJK, English letters or sideways). The demo has "Style Test (EPUB)" (series 35) for all of these.

## Not ported yet
- Home-screen widgets (needs a WidgetKit extension target + app group)
- Merged profiles / other server kinds (profiles themselves are ported)
- Guided view (panel detection), volume-button page turns, vertical text for the page of a table (tables fall back to rows)
- Hand marks for chapters inside a single file (Android keeps them on the device; here the read state follows the pages read)
- PDF touch-up / trim, per-file thumbnails in the volume sheet, Series swipe actions
- Settings that only mattered on Android were dropped on purpose: contrast levels and text size (iOS has system
  settings), navigation labels, update check (the App Store updates the app).

## Testing
No real Kavita server was available. A mock (login, libraries, series, images, EPUB sections, progress) was used in the
simulator; `Tools/` has nothing that talks to a real server. Always sign builds (the Keychain needs entitlements).
