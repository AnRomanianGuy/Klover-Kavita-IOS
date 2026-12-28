<div align="center">

# Klover

A native iOS client for [Kavita](https://www.kavitareader.com/). Read manga, comics, EPUB books and PDFs, with two-page
reading on foldables.

[![iOS 18+](https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](#building)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-and%20UIKit-0A84FF?logo=swift&logoColor=white)](#building)
[![Works with Kavita](https://img.shields.io/badge/works%20with-Kavita-1f6feb)](https://www.kavitareader.com/)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)
[![Status](https://img.shields.io/badge/status-solo%20project%2C%20in%20active%20development-orange)](#roadmap)
[![TestFlight](https://img.shields.io/badge/TestFlight-public%20beta-0A84FF?logo=apple&logoColor=white)](https://testflight.apple.com/join/Jp17dfCU)
[![ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/G8U22C9CH6)

<a href="https://testflight.apple.com/join/Jp17dfCU"><img src="https://img.shields.io/badge/Join-the%20TestFlight%20beta-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Join the TestFlight beta" height="48"></a> <a href="../../releases/latest"><img src="https://img.shields.io/badge/Download-IPA%20from%20Releases-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Download the IPA from Releases" height="48"></a>

<img src="docs/media/hero.gif" alt="Klover showing the library, a series, and a comic in the reader" width="300">

</div>

Klover is an unofficial app for people who run their own Kavita server. It opens manga, comics, webtoons, EPUB books and
PDFs, keeps your progress in sync with the server, works offline, and shows two pages on a foldable.

It is the iPhone version of my [Android app](https://github.com/AnRomanianGuy/Klover-Kavita-Android). I wanted the same
readers, the same offline reading and the same quiet little garden of clovers on an iPhone, and I wanted the rest of the
app to look like it belongs there: SwiftUI and UIKit, no third-party packages, no web views (the EPUB reader draws its
own pages), and the Liquid Glass look on iOS 26 and later, with the earlier system materials on iOS 18 to 25.

>Klover is not affiliated with Kavita. You need a Kavita server to use it, or you can try the built-in demo library.

>Klover was built with an AI coding assistant, [Claude Code](https://claude.com/claude-code). I decide what the app does,
test it and review every change, but a large share of the code was written by the assistant. See
[AI assistance](#ai-assistance).

<details open>
<summary><b>Contents</b></summary>

- [What's new in 1.0.1](#whats-new-in-101)
- [What's new in 1.0](#whats-new-in-10)
- [Screenshots](#screenshots)
- [Features](#features)
- [Privacy](#privacy)
- [Requirements](#requirements)
- [How to get it](#how-to-get-it)
- [Building](#building)
- [Roadmap](#roadmap)
- [Known issues](#known-issues)
- [AI assistance](#ai-assistance)
- [Contributing](#contributing)
- [Translating](#translating)
- [Thanks](#thanks)
- [License](#license)

</details>

## What's new in 1.0.1

A small update, with a Japanese translation and two fixes:

- **Japanese.** The whole app is translated by [KiteSilk](https://github.com/KiteSilk), a native speaker. Words that read
  better in English, such as Light, Dark and True black, are left in English on purpose. Choose it in iOS Settings, or set
  Klover's own language in *Settings > Apps > Klover*.
- **Book pages follow Light and Dark Mode.** With the page colour on *App*, an EPUB is white in Light Mode and black in
  Dark Mode, and it changes by itself when you switch while the book is open. The clock, title and buttons at the top stay
  readable on a light page, and the Theme setting still wins over the phone's. Comics and manga with *Background: Theme*
  follow it too.
- **History.** The title of the empty History screen wraps instead of being cut off, which showed up in Japanese.

## What's new in 1.0

This is the first release. What is in it:

- **Three readers.** Comics and manga, webtoons, and EPUB and PDF books, with sync to your Kavita server and offline
  downloads.
- **An EPUB reader that draws its own pages.** It reads the book's HTML and CSS and sets the text with Core Text: lists,
  tables with spanning cells, SVG, floated pictures and drop caps with the text flowing round them, generated text,
  small capitals, superscripts, and vertical text in columns from the right.
- **Foldable layouts.** Stood like a laptop, the page sits above the fold and the controls below it. Held open like a
  book, EPUBs show two pages with a spine and turn with a real page curl, and comics show two pages.
- **A demo library.** No server? Tap *Try the Demo Library* on the sign-in screen for sample comics, a webtoon, a book and
  a PDF, kept inside the app, with no network. It also has a book that exercises the EPUB reader.
- **MangaDex and AniList, off until you turn them on.** Real volume covers and chapter names from MangaDex, and progress
  tracking on AniList.
- **Chapters inside one file.** A volume that is a single file is split into its chapters from the names of its pages.
- **The garden.** A clover for every chapter you finish, badges, a weekly goal, a reading streak, a year in reading card,
  and an estimate of the time left that learns how fast you read.
- **Profiles, backup and about a hundred settings,** in English, Romanian and Japanese.

## Screenshots

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/reader-epub.gif" alt="Reading an EPUB book with the app's own text reader, with the time left and the streak" width="260"><br><sub>EPUB reader, time left and streak</sub></td>
    <td align="center" width="33%"><img src="docs/media/engine.gif" alt="A book that tests the EPUB reader: lists, a table, drop caps, SVG and vertical text" width="260"><br><sub>The EPUB reader and a book's own styles</sub></td>
    <td align="center" width="33%"><img src="docs/media/tabbar.gif" alt="The tab bar getting a little smaller as the library scrolls" width="260"><br><sub>The tab bar gives way as you scroll</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="3"><img src="docs/media/fold-book.gif" alt="A foldable held open like a book, with two pages of an EPUB turning with a page curl" width="420"><br><sub>Held open like a book, two pages turn over the spine (the hinge is simulated in this clip)</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/themes.gif" alt="Changing the accent colour and the light and dark theme in Settings" width="260"><br><sub>Themes</sub></td>
    <td align="center" width="33%"><img src="docs/media/series.jpg" alt="A series page with a wash of the cover's colour behind it" width="260"><br><sub>A series, with the colour of its cover</sub></td>
    <td align="center" width="33%"><img src="docs/media/vertical.jpg" alt="Vertical Japanese text in columns from the right" width="260"><br><sub>Vertical text, experimental</sub></td>
  </tr>
</table>

## Features

**Library**
- Home with continue reading, recently updated and recently added, and a Continue card for the chapter you were on.
- Quiet notices for new chapters on Want to read and for finished downloads, each one switch in Settings. They are made on
  the phone, with no push service.
- Library with search, sorting, filters (genre, tags, people, rating, status), unread-only, and an All, Manga, Comics or
  Books switch. A Want to read shelf synced with Kavita.
- Several profiles: sign in to more than one account or Kavita server, each with its own name, picture, downloads and
  statistics. (Showing several servers together as one library is not done yet.)
- Series page with summary, tags, progress, volumes, chapters and specials, tinted with the colour of the cover. A volume
  with several chapters opens a sheet with its chapters and what is next. Hold a cover for a quick view with open, mark
  read, download and Want to read.
- Covers drawn for books, chapters and PDFs that have none, and a placeholder while a shelf loads.

**Readers**
- Comics and manga: swipe or tap to turn pages, pinch and double-tap to zoom, left-to-right or right-to-left (remembered
  per series), single or double page. Webtoon mode for tall strips, with optional auto-scroll and a progress rail at the
  edge. Direction and webtoon mode are picked per series from its tags, language and page shapes. Trim white borders,
  auto contrast and a contrast and brightness touch-up, remembered per series.
- EPUB is laid out by the app itself, not a web view: paged columns, text size, line spacing, letter and word spacing,
  text weight, side, top and bottom margins, justification, hyphenation, four typefaces (Serif, Sans, Mono and
  OpenDyslexic) or your own font file, and the App, Paper, Sepia, Dark, Black and your own page colours, for every book or
  for one series. It follows much of the book's own CSS (alignment, indents, margins, colours, small capitals, text
  transforms, list styles, page breaks, tables with spanning cells and pictures inside them, SVG pictures, pictures
  inside a line of text, floated pictures and drop caps with the text flowing round them, and text added with `::before`,
  `::after` and `::first-letter`), with a switch to turn that off.
- Search inside an EPUB across all its sections, and highlights in four colours with notes, kept per account and in the
  backup. A highlight is stored as a place in the text and its words, so it survives a change of font or screen size.
- Bookmarks, footnotes that open in a small sheet, a contents list, selecting text to copy, look up, share or have read
  aloud, and a scrubber that moves through the whole book.
- Experimental vertical text for EPUB: columns from the right, upright Chinese, Japanese and Korean, and English as
  upright letters or on its side. Pages turn from the right. Off by default.
- Read aloud for EPUB with the system voice, in the language of the book. It highlights the sentence, follows along on the
  page, and keeps going with the screen off, with controls on the lock screen. Speed and a sleep timer included.
- PDF through PDFKit.
- Slide, fade, instant or flip page turns. Bookmarks with notes, and a history of finished chapters.
- An optional info bar with the title, progress, battery and clock, one for each kind of reader, and a warm tint that takes
  the blue light out of the reader, for reading at night.
- Progress is sent to Kavita as you read. Marks made while the server is unreachable are kept and sent later.

**Foldables**
- Held open like a book: EPUBs show two pages side by side with a spine between them and turn like the pages of a book,
  and comics show two pages.
- Stood like a laptop (tabletop): the page sits above the fold and the controls below it, with a slider, the chapter
  buttons and big Previous and Next buttons.
- Folded shut or straight: back to the normal layout, with your place kept.
- It reads the hinge with `UIHingeInteraction` (iOS 27.1 and later), counting the phone as bent under 170 degrees, like the
  Android app. The system gives only the angle, so the fold is taken to run through the middle of the long side of the
  screen. See [Known issues](#known-issues).

**Offline**
- Download a chapter, a volume, the unread chapters or a whole series. Wi-Fi-only option, one to several downloads at once,
  and optional delete after reading.
- Smart downloads fetch the next few chapters while you read.
- Downloaded files open in the normal readers with no connection, and the position is sent when the server is back.
- Downloads belong to the account that made them.

**Reading stats**
- A time-left estimate that learns how fast you read each kind of content and shows a range until it is accurate.
- A reading streak, a weekly goal, a stats screen, and a clover garden where each finished chapter grows a clover (three
  leaves common, five rare), with badges. Skimming a chapter does not count. All of it can be turned off, and incognito
  reading records nothing.
- A year in reading recap card you can share as a picture.

**Accounts and settings**
- Sign in with a password or an API key.
- Backup of stats, bookmarks, highlights and settings to one file you export yourself, restored into whichever account you
  are signed in as. The file never contains your sign-in.
- Theme (system, light, dark, true black), accent colours or a custom hue, corner shape, typeface, motion, haptics, tap
  zones, start tab, how much the tab bar shrinks as you scroll, and more.
- Optional seasonal decorations (Halloween, St. Patrick's Day, Christmas and New Year). They never change your colours,
  leave the reader alone, and have one off switch.
- A bug report you build on the phone and paste into an issue yourself. It shows you the whole text first and sends
  nothing.

Klover is in English, Romanian and Japanese. The Japanese translation is by [KiteSilk](https://github.com/KiteSilk).

## Privacy

- Your sign-in is kept in the iOS Keychain.
- No analytics, ads or crash reporting. The app talks to your Kavita server and nothing else, apart from optional lookups
  you can turn off:
  - Chapter names for single-file volumes, from MangaDex's public catalogue. Only the series title and volume number are
    sent, and only for manga, comic and light novel libraries.
  - Volume covers from MangaDex, for a volume whose own cover is missing or only a page. The series title is sent to find
    the series, and the pictures come from MangaDex's image server, which sees your IP address like any website does.
  - AniList tracking, only if you connect your account. AniList is told the series title (to find the entry) and where you
    are in it, for series you link, never in incognito.
- New chapter notices are off until you turn them on. The check is made by the phone, asks your Kavita server for the Want
  to read shelf and compares it with what it saw last time. iOS decides when a background check runs.
- Incognito reading sends no progress, keeps nothing on the device, and teaches the time-left estimate nothing.
- Data saver loads no covers from the server and shows drawn ones instead, and asks MangaDex for nothing.
- The bug report in Settings, About is made on the phone only when you tap the button, and you read it before you copy it.
  It holds versions, how the app was installed, phone and settings, and the last crash and failed requests with no
  address, query or id in them. It leaves out the server address unless you switch that on, and your username, password,
  API key, names and reading history. Klover never sends it. It can still hold something private that Klover could not
  know about, so read it before you post it in a public issue. What you share is your responsibility.
- The in-app version is in Settings, About, Privacy, and the policy is in [docs/privacy-policy.html](docs/privacy-policy.html).

## Requirements

- **iOS 18.0 or newer**, on an iPhone or an iPad. The foldable layouts need a foldable iPhone running iOS 27.1 or newer.
  The Liquid Glass look is iOS 26 and later; iOS 18 to 25 get the system's earlier materials.
- A Kavita server your phone can reach. If your Kavita version behaves oddly, open an issue with the version number.
- When you connect to a server on your home network, iOS asks once to let Klover find devices on the local network.

## How to get it

Have an Android? Check out the [Android app](https://github.com/AnRomanianGuy/Klover-Kavita-Android).

**The easiest way is TestFlight.** Open [the public beta link](https://testflight.apple.com/join/Jp17dfCU) on your iPhone or iPad, install Apple's TestFlight app
if you don't have it, and tap Install. Updates arrive on their own, and you don't sign anything yourself. Beta builds expire
after 90 days, so keep TestFlight's updates on. If the beta is full, use the IPA below.

<a href="https://testflight.apple.com/join/Jp17dfCU"><img src="https://img.shields.io/badge/Join-the%20TestFlight%20beta-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Join the TestFlight beta" height="48"></a> <a href="../../releases/latest"><img src="https://img.shields.io/badge/Download-IPA%20from%20Releases-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Download the IPA from Releases" height="48"></a>

Download `Klover-1.0.1.ipa` from the [Releases page](../../releases). The IPA is **not signed**: put it on your iPhone with a
sideloading tool that signs it with your own Apple ID, and your data stays on the phone.

- **AltStore** ([altstore.io](https://altstore.io/)) installs it and signs it again every week for you, while your
  computer is on the same Wi-Fi.
- **Sideloadly** ([sideloadly.io](https://sideloadly.io/)) installs an IPA from your computer with your Apple ID.
- **Xcode:** *Window, Devices and Simulators*, then drag the IPA onto your phone, or build it yourself (below).

A free Apple ID's apps stop opening after seven days and have to be signed again. Updates are manual: sign the new IPA
over the old one and your data stays. Release notes for every version are on the Releases page.

- **Build it yourself.** Open `Klover.xcodeproj` in Xcode, choose your team under *Signing & Capabilities*, plug in your
  phone and run. See [Building](#building).
- **TestFlight.** The [public beta](https://testflight.apple.com/join/Jp17dfCU) is open. It was approved by Apple's beta review, and it is the way to get updates
  without signing anything yourself.
- **The App Store.** Not yet.

No server? On the sign-in screen tap **Try the Demo Library**. It needs no network.

## Building

You need a recent Xcode (the project is built with Xcode 27) and an Apple ID to sign with.

```sh
git clone https://github.com/AnRomanianGuy/Klover-Kavita-IOS.git
open Klover-Kavita-IOS/Klover.xcodeproj
```

Choose your team in *Signing & Capabilities*, then run. Always run a **signed** build: the Keychain needs it, and the app
cannot keep your sign-in without it. There are no packages to fetch. From a terminal:

```sh
# a debug build for the simulator
xcodebuild -project Klover.xcodeproj -scheme Klover -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# an unsigned release build for a device, which is what the IPA is made from
xcodebuild -project Klover.xcodeproj -scheme Klover -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

To make the IPA, copy the built `Klover_Kavita.app` into a folder named `Payload` and zip it:
`mkdir Payload && cp -R Klover_Kavita.app Payload/Klover.app && zip -qry Klover-1.0.ipa Payload`.

- **AniList** uses a client id from anilist.co/settings/developer (redirect `klover://anilist-auth`), set in the
  `ANILIST_CLIENT_ID` build setting. If you build your own copy, register your own client and put its id there. Tracking
  is off without one.
- **The demo library** is `Klover/Core/Demo/DemoLibrary.swift`, a small Kavita that lives inside the app, ported from the
  fake server I use to test the Android app. It also has a style-test book (series 35) and a one-file omnibus (series 34).
- **Strings** are in `Klover/Localizable.xcstrings`. `Tools/make_localizable.py` builds the Romanian text from the Android
  app's strings, and `Tools/extra-ro.json` holds the lines that only exist here.

Built with Swift 6, SwiftUI and UIKit, Core Text and Core Graphics for the EPUB reader, PDFKit, AVFoundation and Natural
Language for read aloud, MetricKit for crash records, and CryptoKit. No third-party packages. There are no automated
tests yet: I check changes on simulators, against the demo library and a mock server.

```
Klover/App         the app and its state
Klover/Core        network, downloads, history, the demo library, MangaDex, the hinge
Klover/UI          the screens, including the readers and the EPUB engine (UI/Reader/Book/Native)
Tools              the string tools
docs               the privacy policy and the pictures in this file
```

`PORTING.md` lists what was ported from the Android app and what was not.

## Roadmap

Done so far: the three readers, offline downloads with smart downloads, foldable book and tabletop layouts, profiles,
reading stats and time-left estimates, themes, read aloud, page tools for comics, seasonal decorations, a built-in demo
library and a report you can copy when something breaks.

Next, roughly in this order. These are ideas, not promises, and there are no dates:

- [x] **First release: a downloadable IPA on GitHub Releases** (v1.0)
- [x] Publish the source code
- [x] Foldable layouts: tabletop and book
- [x] EPUB tables, SVG, floated pictures, drop caps, generated text and vertical text
- [x] Search, highlights, notes, bookmarks and footnotes in EPUB
- [x] Read aloud in the background, with lock-screen controls
- [x] Quiet notices for new chapters and finished downloads
- [x] Volume covers and chapter names from MangaDex
- [x] Tracking on AniList, off until you connect
- [x] A demo library you can try without a server
- [x] A first translation: Romanian
- [x] A Japanese translation, by [KiteSilk](https://github.com/KiteSilk)
- [ ] **More testing on real iPhones, on iOS 18 to 26, on real foldables and tablets, and against more Kavita versions**
- [x] A public TestFlight beta
- [ ] The App Store
- [ ] Home-screen widgets: continue reading and streak
- [ ] Embedded fonts in EPUB (`@font-face`)
- [ ] Menus and sheets kept off the fold on a foldable
- [ ] Several servers shown together as one library
- [ ] Other kinds of server in the same library (Komga is the next one I want to try)
- [ ] Comic guided view: panel by panel zoom
- [ ] Hand-set read marks for chapters inside one file
- [ ] PDF trimming and touch-up, and thumbnails for the files in a volume
- [ ] Vertical text that is finished: ruby, two-digit numbers standing upright, and tables
- [ ] A proper accessibility pass with VoiceOver and the largest text sizes
- [ ] Automatic backup to a folder you pick
- [ ] More languages (see Translating)
- [ ] Tracking on MyAnimeList

If something here matters to you, say so in an issue. That is how I decide what comes first.

## Known issues

- **It has not been tried on real hardware.** I built it and used it on simulators, against a mock Kavita and the demo
  library, on the newest iOS. It has not run on a physical iPhone, on iOS 18 to 26, or on a real foldable, and I have not
  yet tried it against a live Kavita server. Expect rough edges, and please open an issue with your device and iOS
  version.
- **The foldable layouts are a guess about where the fold is.** The system reports how open the hinge is, not where the
  fold lies, so Klover takes the fold to run through the middle of the long side of the screen: a window wider than it is
  tall is a book, a taller one is a tabletop. The clips above were made with a hinge simulated on a simulator. The
  app's own menus and sheets are not yet kept off the fold.
- **The EPUB reader is my own engine, not a browser.** Most books look right, but an unusual book can lay out differently
  from how a browser draws it. A book's own embedded fonts are not used yet. Text inside a table is not searched or read
  aloud, tables inside vertical text fall back to plain rows, and ruby (the small readings above Japanese words) is not
  drawn.
- **Vertical text is experimental.** Pages turn from the right, but two-digit numbers lie on their side and the
  punctuation is placed by rule, not by the font's own vertical forms.
- **Screen reader support is a first pass.** The icon-only buttons have names, but the readers' pages, the stats and the
  garden have not been checked with VoiceOver or at the largest text sizes.
- **The IPA is unsigned,** so it has to be signed by whoever installs it, and a free Apple ID's apps expire after seven
  days.
- **On iOS 18 to 25 the Liquid Glass surfaces are the system's earlier materials,** so those screens look flatter than in
  the pictures here, which were made on iOS 27.
- **Background checks run when iOS decides.** New chapter notices can arrive late, or not at all, on a phone with Low
  Power Mode on.

## AI assistance

I want to be upfront about how this was made. Klover was built with the help of an AI coding assistant, [Claude Code](https://claude.com/claude-code),
working in my project at my direction. It was **assisted, not fully generated**:

- **The ideas and the taste are mine.** What the app does, what is in and out of scope, how it should look and move, and
  what counts as done all come from me. A lot of the details exist because I used the app, found something that annoyed
  me, and asked for it to be fixed.
- **The assistant writes and checks code with me.** It reads the project, proposes and writes changes, builds them and
  tries the app on a simulator. I review what comes out and send it back when it is wrong.
- **The demo content is generated too.** The covers, comic pages and book text in the GIFs above are original, drawn and
  written by code, so nothing in them belongs to anyone else.
- **It can still be wrong.** AI-assisted code has bugs like any other, and the [known issues](#known-issues) are real.
  If you find one, please tell me.

If you are curious about the tool, or just want to know what you are installing, that is the whole story.

## Contributing

Klover is a solo project, so replies can be slow.

For a bug, open Settings, About and tap "Make a report", then paste the report into the issue and say what you were doing.
[Open an issue](https://github.com/AnRomanianGuy/Klover-Kavita-IOS/issues) for bugs and ideas. Pull requests are welcome,
and for anything bigger than a small fix please open an issue first. Keep new code in the style of the file around it, with
no third-party packages, and make sure both builds in [Building](#building) still succeed without warnings.

Translations are welcome: the steps are in [Translating](#translating) below.

## Translating

Klover is in English, Romanian and Japanese, and you can add your language without writing any code. You can do a language a piece
at a time: whatever is not translated yet is shown in English, so a half finished translation is still useful.

| Language | Translated | By |
|---|---|---|
| English | 100% (the original) | [AnRomanianGuy](https://github.com/AnRomanianGuy) |
| Romanian | 81% (577 of 708 texts) | [AnRomanianGuy](https://github.com/AnRomanianGuy) |
| Japanese | 100% (708 of 708 texts) | [KiteSilk](https://github.com/KiteSilk), reviewed by a native speaker |

1. Fork the repository and clone it. Open `Klover.xcodeproj` in Xcode.
2. Open `Klover/Localizable.xcstrings`. Xcode shows it as a table of texts with a column for each language.
3. Add your language with the **+** button at the bottom of the language list, then translate the texts in its column.
   Leave placeholders like `%@`, `%lld` and `%1$lld` as they are, and give plurals one line for each form your language
   has.
4. Check it in the app: edit the scheme, and under *Options* set *App Language* to your language, then run.
5. Open a pull request with the changed `Localizable.xcstrings`, and say who to credit.

`Tools/untranslated.txt` lists the Romanian texts that are still in English.

## Thanks

- [KiteSilk](https://github.com/KiteSilk) wrote the complete Japanese translation (all 708 texts) and reported the book page
  colour that did not follow the system appearance ([#2](https://github.com/AnRomanianGuy/Klover-Kavita-IOS/issues/2)).
  After the release, KiteSilk went through the app on a real iPhone and sent more:
  the wording refinements and a fix for real covers being swapped for a placeholder
  ([#3](https://github.com/AnRomanianGuy/Klover-Kavita-IOS/pull/3)), then the 37 setting labels that were missing from
  every language, the separate theme-picker words, the Downloads chapter count that was never translated, and a streak
  pill that was unreadable on a light page ([#4](https://github.com/AnRomanianGuy/Klover-Kavita-IOS/pull/4)).

## License

[Apache License 2.0](LICENSE).

<sub>Made by <a href="https://github.com/AnRomanianGuy">AnRomanianGuy</a>, with AI assistance. Klover is not affiliated with, endorsed by or supported by the Kavita project, MangaDex or AniList. The names are used only to say what the app works with.</sub>

<!--
GIFs in docs/media/ were recorded on the iOS simulator with demo content whose art and text are all generated for this
purpose, so they can be published freely:
  hero.gif          library -> open a series -> comic page turns
  reader-epub.gif   EPUB reader: page turns, a figure, the time-left and streak pills
  engine.gif        the style-test book: lists, a table, drop caps, SVG, vertical text
  tabbar.gif        the tab bar getting smaller as the library scrolls
  fold-book.gif     held open like a book: two pages turning with a curl (hinge simulated, on an iPad simulator)
  themes.gif        accent colours and light / dark switching live
Stills: series.jpg, vertical.jpg (and library.jpg, home.jpg, comic.jpg, book.jpg for reference)
-->
