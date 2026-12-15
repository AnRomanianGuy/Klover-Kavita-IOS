<div align="center">

# Klover

A native iOS client for [Kavita](https://www.kavitareader.com/). Read manga, comics, EPUB books and PDFs, with two-page
reading on foldables.

[![iOS 18+](https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](#building)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-and%20UIKit-0A84FF?logo=swift&logoColor=white)](#building)
[![Works with Kavita](https://img.shields.io/badge/works%20with-Kavita-1f6feb)](https://www.kavitareader.com/)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)
[![Status](https://img.shields.io/badge/status-solo%20project%2C%20in%20active%20development-orange)](#not-done-yet)
[![ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/G8U22C9CH6)

<img src="docs/media/home.jpg" alt="Home" width="190"> <img src="docs/media/library.jpg" alt="Library" width="190"> <img src="docs/media/series.jpg" alt="A series" width="190"> <img src="docs/media/book.jpg" alt="An EPUB" width="190">

</div>

Klover is an unofficial app for people who run their own Kavita server. It opens manga, comics, webtoons, EPUB books and
PDFs, keeps your progress in sync with the server, works offline, and shows two pages on a foldable iPhone.

It is the iOS version of my [Android app](https://github.com/AnRomanianGuy/Klover-Kavita-Android), made to look and
feel like it belongs on an iPhone: SwiftUI and UIKit, no third-party packages, no web views, and the new Liquid Glass
look on iOS 26 and later (iOS 18 to 25 get the same screens with the system's earlier materials).

Klover is not affiliated with Kavita. You need a Kavita server to use it, or you can try the built-in demo library.

Klover was built with an AI coding assistant, [Claude Code](https://claude.com/claude-code). I decide what the app does,
test it and review every change, but a large share of the code was written by the assistant. See
[AI assistance](#ai-assistance).

## How to get it

Have an Android? Check out the [Android app](https://github.com/AnRomanianGuy/Klover-Kavita-Android).

**An IPA from Releases.** Download `Klover-<version>.ipa` from the
[Releases](../../releases) page. It is **not signed**: put it on your iPhone with a sideloading tool that signs it with
your own Apple ID, such as [AltStore](https://altstore.io/), [Sideloadly](https://sideloadly.io/) or Xcode's *Devices and
Simulators* window. A free Apple ID's apps stop opening after seven days and have to be signed again.

**Build it yourself.** Open `Klover.xcodeproj` in Xcode, choose your team under *Signing & Capabilities*, plug in your
phone and run. See [Building](#building).

**TestFlight.** Not yet. If it opens, the link will be here.

No server? On the sign-in screen tap **Try the Demo Library**. It opens a small library kept inside the app, with sample
comics, a webtoon, a book and a PDF, and needs no network.

## Screenshots

<p>
<img src="docs/media/comic.jpg" alt="The comic reader" width="190">
<img src="docs/media/vertical.jpg" alt="Vertical Japanese text in the EPUB reader" width="190">
</p>

## Features

- **Libraries.** Home with a continue-reading carousel and recent shelves, Library and Want to Read with search, filters,
  sort and a library chooser, and a series page with its volumes, chapters and specials, a summary, tags, and a soft wash
  of the cover's colour. Hold a cover for quick actions.
- **Comics and manga.** Paged reading with two-page spreads, right-to-left, zoom, tap zones, and page turns that slide,
  fade, flip like paper or are instant. Trim white borders, turn grey scans white, and touch up contrast and brightness.
- **Webtoons.** A smooth vertical strip with zoom, auto-scroll and a progress rail at the edge.
- **EPUB books, drawn by the app.** Klover has its own EPUB reader: it reads the book's HTML and CSS and sets the pages
  with Core Text, with no web view. Fonts (including your own TTF or OTF), margins, themes, hyphenation, justification, search,
  highlights and notes, bookmarks, footnotes, contents, read aloud, and a scrubber across the whole book. It handles
  the book's own styles, lists, tables with spanning cells, SVG, floated pictures and drop caps with the text flowing
  round them, text added with `::before` and `::after`, small capitals, superscripts, and vertical text in columns from
  the right (Chinese, Japanese and Korean stand upright; English can be upright or on its side).
- **PDFs** with PDFKit.
- **Sync and offline.** Your place is saved to the server as you read, and kept and sent again if the connection drops.
  Download a volume, a chapter or a whole series, over Wi-Fi only if you like, and read it without a connection.
- **Chapters inside a file.** A volume that is one file is split into its chapters from the names of its pages, or from
  MangaDex page counts when you turn that on.
- **Profiles.** Several accounts and servers, each with its own downloads and statistics, with photos and shapes.
- **A reading garden.** A clover for every chapter you finish, badges, a weekly goal, a reading streak, statistics, and a
  year in reading card you can share.
- **AniList.** Optional progress tracking.
- **MangaDex.** Optional real volume covers and chapter names; only the series title and volume number are sent.
- **Made to be adjusted.** About a hundred settings, a backup you export yourself, a diagnostic report you can copy,
  seasonal decorations you can turn off, and a tab bar that gets a little smaller as you scroll.
- **Languages.** English and Romanian.

### On a foldable iPhone

Klover reads the hinge (iOS 27.1 and later, `UIHingeInteraction`) and has two layouts, as the Android app does:

- **Tabletop.** Stood like a laptop, the page stays in the upper half and everything that would cover it (where you are,
  a slider, the chapters, big Previous and Next buttons, the info bar) is in the lower half.
- **Book.** Held open like a book, EPUBs show two pages with a spine in the middle and turn with the curl of a real
  book, and comics show two pages.

The system reports only how open the hinge is, not where the fold lies, so Klover takes the fold to run through the
middle of the long side of the screen: a window wider than it is tall is a book, a taller one is a tabletop. This has
not been tried on a real foldable. See [Known issues](#known-issues).

## Privacy

Klover has no analytics, no ads and no tracking, and sends nothing to me. Your sign-in is kept in the iOS Keychain.
Progress, history, bookmarks, highlights, notes, statistics, downloads and settings stay on your phone. It talks to the
Kavita server you give it, and, only if you turn them on, to AniList (your reading progress) and MangaDex (a series
title and a volume number). The in-app version is in Settings, About, Privacy, and the policy is in
[docs/privacy-policy.html](docs/privacy-policy.html).

## Requirements

- iOS 18.0 or later. The foldable layouts need a foldable iPhone running iOS 27.1 or later.
- A Kavita server, or the demo library.

## Building

You need a recent Xcode (the project is built with Xcode 27) and an Apple ID to sign with.

```sh
git clone https://github.com/AnRomanianGuy/Klover-Kavita-IOS.git
open Klover-Kavita-IOS/Klover.xcodeproj
```

Choose your team in *Signing & Capabilities*, then run. Always run a **signed** build: the Keychain needs it, and the app
cannot keep your sign-in without it. There are no packages to fetch.

- **AniList** needs your own client id (anilist.co/settings/developer, redirect `klover://anilist-auth`): set the
  `ANILIST_CLIENT_ID` build setting. Tracking is off without one.
- **Strings** are in `Klover/Localizable.xcstrings`. `Tools/make_localizable.py` builds the Romanian text from the Android
  app's strings, and `Tools/extra-ro.json` holds the lines that only exist here.
- **The demo library** is `Klover/Core/Demo/DemoLibrary.swift`, a small Kavita that lives inside the app, ported from the
  fake server I use to test the Android app. It also has a style-test book (series 35) that exercises the EPUB engine.

```
Klover/App         the app and its state
Klover/Core        network, downloads, history, the demo library, the EPUB parts that are not drawing
Klover/UI          the screens, including the readers and the EPUB engine (UI/Reader/Book/Native)
```

## Not done yet

What the Android app has that this one does not, yet:

- Home-screen widgets (they need a widget extension).
- Merging profiles from different servers into one library; only Kavita is supported as a server.
- Guided view (reading a comic panel by panel).
- Hand-set read marks for chapters inside one file (here the read state follows the pages you have read).
- Touch-up and trimming for PDFs, and thumbnails for the files in a volume.
- Volume-button page turns.
- The menus and sheets of the app are not yet kept off the fold on a foldable.

## Known issues

- **Not tested on real hardware or a real server.** I built and tried it on simulators, against a mock Kavita and the demo
  library, on the newest iOS. It has not run on a physical iPhone, on iOS 18 to 26, or on a real foldable, and I have not
  yet tried it against a live Kavita server. Expect rough edges, and please open an issue.
- The EPUB reader is my own engine, not a browser. Most books look right, but an unusual book can lay out differently from
  how a browser draws it. Text inside a table is not searched or read aloud, and tables inside vertical text fall back to
  plain rows. Ruby (the small readings above Japanese words) is not drawn.
- The release IPA is unsigned.

## AI assistance

Most of the code was written by an AI coding assistant, [Claude Code](https://claude.com/claude-code), working from my
direction. I decide what the app does, how it should look and what gets built, I run and review it, and I own what is
published here. There may be mistakes that a person writing every line would not have made; if you find one, tell me.

## Contributing

Bug reports and ideas are welcome in the issue tracker. Say what device and iOS version you have, what you did, and what
you expected. If you send code, keep it in the style of the file around it, with no third-party packages.

## Translating

The text is in `Klover/Localizable.xcstrings` (open it in Xcode's string catalog editor). To add a language, add it there
and translate the entries; the Romanian file shows how.

## Credits

[OpenDyslexic](https://opendyslexic.org/), a typeface made for readers with dyslexia, is included under the SIL Open Font
License 1.1 (`Klover/Resources/Licenses`).

## License

Copyright © 2026 AnRomanianGuy. Licensed under the [Apache License 2.0](LICENSE), like the Android app.
