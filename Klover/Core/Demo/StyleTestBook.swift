import UIKit

// A book made to exercise the EPUB reader: CSS, SVG, tables, lists, page breaks, floats, notes and vertical text. Ported from the
// style-test book of the fake server used for the Android app, so the two readers can be compared on the same pages.
nonisolated enum StyleTestBook {
    static let titles = ["Selectors and spacing", "Pictures and SVG", "Tables", "Lists and breaks", "Poems and ruby", "Odds and ends",
                         "Generated text and spans", "Floats, fonts, pictures in lines", "Footnotes and notes", "Vertical: English", "Vertical: Japanese"]

    static let logoSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" width="240" height="140" viewBox="0 0 240 140">\
    <rect width="240" height="140" rx="14" fill="#1e5a46"/><circle cx="70" cy="70" r="40" fill="#f2d16b"/>\
    <path d="M120 110 L160 40 L200 110 Z" fill="#8fc48f"/><text x="120" y="132" font-size="14" fill="#fff" text-anchor="middle">logo.svg</text></svg>
    """

    private static let words = "The field was quiet and the light came in low across the furrows, so that every clod threw a long soft shadow. Nobody had walked there since the thaw, and the roots went on with their slow arithmetic underground. "

    static func html(cid: Int, page: Int, host: String, key: String) -> String {
        let base = "//\(host)/api/book/\(cid)/book-resources?apiKey=\(key)&file="
        let w = words
        switch page {
        case 0:
            return """
            <style>.reading-section p{margin:0;text-indent:1.5em;text-align:justify} .reading-section p.first{text-indent:0} .reading-section h1{text-align:center;font-size:1.8em;margin:.6em 0 .6em;text-indent:0} .reading-section blockquote{margin:1em 2em;font-style:italic} .reading-section blockquote p{text-indent:0} .reading-section .note{margin-left:2.5em;font-size:.9em;text-indent:0} .reading-section .chapter > p + p.tight{margin-top:0} .reading-section span.red{color:#b00020} .reading-section span.pale{color:#202020} .reading-section .upper{text-transform:uppercase} .reading-section .spaced{letter-spacing:.25em} .reading-section #special{font-weight:bold} .reading-section p[lang='fr']{font-style:italic} .reading-section .strike{text-decoration:line-through} .reading-section .right{text-align:right;text-indent:0} .reading-section .gap{margin-top:1.5em} @media print{.reading-section p{display:none}} @media screen{.reading-section .screen-only{font-weight:bold}} .reading-section .never::marker{content:'x'}</style>\
            <div class="chapter"><h1>Selectors and spacing</h1><p class="first">\(w)</p><p>\(w)</p>\
            <blockquote><p>A blockquote with a left and right margin, set in italics by the book.</p></blockquote>\
            <p class="note">A note with a left margin and a smaller size, so it sits apart from the text above it.</p>\
            <p class="gap">A paragraph with extra space above it. \(w)</p><p id="special">Selected by id: this paragraph is bold.</p>\
            <p lang="fr">Selected by an attribute: this one is in italics, like a foreign phrase.</p>\
            <p>Colour with <span class="red">a dark red word</span> and one that is <span class="pale">almost black</span>, then <span class="upper">upper case by CSS</span>, <span class="spaced">spaced letters</span> and <span class="strike">struck out</span>.</p>\
            <p class="screen-only">Inside an @media screen block: bold.</p><p class="right">Right aligned <span class="spaced">and spaced</span> by a class.</p>\
            <p class="never">A paragraph whose ::marker rule must not break anything.</p></div>
            """
        case 1:
            return """
            <style>.reading-section img.small{width:30%} .reading-section p.img{text-align:center;text-indent:0}</style>\
            <div class="chapter"><h1>Pictures and SVG</h1><p>An inline SVG made of shapes and text:</p>\
            <p class="img"><svg xmlns="http://www.w3.org/2000/svg" width="200" height="120" viewBox="0 0 200 120"><rect width="200" height="120" rx="12" fill="#3a2f6b"/><circle cx="60" cy="60" r="34" fill="#f2b84b"/><polygon points="110,95 150,25 190,95" fill="#7fd0b0"/><text x="100" y="112" font-size="12" fill="#fff" text-anchor="middle">inline svg</text></svg></p>\
            <p>A raster picture wrapped in an SVG, the way cover pages are made:</p>\
            <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100%" height="100%" viewBox="0 0 900 520" preserveAspectRatio="xMidYMid meet"><image width="900" height="520" xlink:href="\(base)fig1.png"/></svg>\
            <p>An SVG file used as a normal image:</p><p class="img"><img src="\(base)logo.svg" alt="logo"></p>\
            <p>The same picture at thirty percent of the width, set by CSS:</p><p class="img"><img class="small" src="\(base)fig2.png" alt="small figure"></p>\
            <p>And a picture with a width attribute:</p><p class="img"><img src="\(base)fig3.png" width="120" alt="narrow figure"></p></div>
            """
        case 2:
            return """
            <style>.reading-section table{border-collapse:collapse} .reading-section th{text-align:left} .reading-section td.num{text-align:right} .reading-section caption{font-style:italic}</style>\
            <div class="chapter"><h1>Tables</h1><p>A small table with a header row:</p>\
            <table><caption>Yield by field</caption><thead><tr><th>Field</th><th>Crop</th><th class="num">Tonnes</th></tr></thead>\
            <tbody><tr><td>North</td><td>Clover</td><td class="num">12.5</td></tr>\
            <tr><td>South</td><td>Barley, which has a longer name that wraps</td><td class="num">8.0</td></tr>\
            <tr><td>East</td><td>Fallow</td><td class="num">0</td></tr>\
            <tr><td colspan="2"><b>Total</b></td><td class="num"><b>20.5</b></td></tr></tbody></table>\
            <p>The text goes on after the table. \(w)</p>\
            <table><tr><td>One</td><td>Two</td><td>Three</td><td>Four</td></tr><tr><td>Five</td><td>Six</td><td>Seven</td><td>Eight</td></tr></table>\
            <p>A cell that reaches down over three rows, with a long neighbour that makes the first row tall:</p>\
            <table><tr><th rowspan="3">Season</th><td>Spring: \(w)</td></tr><tr><td>Summer</td></tr><tr><td>Autumn</td></tr><tr><th>Winter</th><td>Rest</td></tr></table>\
            <p>A table of pictures, each cell with a caption:</p>\
            <table><tr><td><img src="\(base)fig2.png" alt="one">First figure</td><td><img src="\(base)fig3.png" alt="two">Second figure</td></tr>\
            <tr><td><img src="\(base)logo.svg" alt="three">Third</td><td>Only text in this cell, beside a picture.</td></tr></table>\
            <p>A row taller than a screen, which carries on in the next one:</p>\
            <table><tr><th>Notes</th><td>\(String(repeating: w, count: 22))</td><td>Short.</td></tr><tr><td>After</td><td>The row after the long one.</td><td>Done</td></tr></table>\
            <p>The end of the tables.</p></div>
            """
        case 3:
            return """
            <style>.reading-section ul.sq{list-style-type:square} .reading-section ol.alpha{list-style-type:lower-alpha} .reading-section ol.roman{list-style-type:upper-roman} .reading-section ul.none{list-style-type:none} .reading-section h2{page-break-before:always;text-align:center}</style>\
            <div class="chapter"><h1>Lists and breaks</h1><ul class="sq"><li>Square markers</li><li>Another item</li></ul>\
            <ol class="alpha"><li>Lower alpha</li><li>Second</li><li>Third</li></ol><ol class="roman"><li>Roman</li><li>Numerals</li></ol>\
            <ul class="none"><li>No marker at all</li><li>Not even one</li></ul>\
            <ul><li>Nested<ul><li>Inner one</li><li>Inner two</li></ul></li><li>Back out</li></ul>\
            <h2>This heading starts on a new page</h2><p>\(w)</p>\
            <p style="page-break-before:always">And this paragraph asks for a new page too.</p></div>
            """
        case 4:
            return """
            <style>.reading-section .poem{white-space:pre-line;margin:1em 2em;text-indent:0} .reading-section .verse p{margin:0;text-indent:0}</style>\
            <div class="chapter"><h1>Poems and ruby</h1>\
            <p class="poem">The roots go down\nthe leaves go up\nand in between\nthe patient seasons turn.</p>\
            <div class="verse"><p>Line one of a verse</p><p>Line two, a little shorter</p><p>Line three</p></div>\
            <p>Ruby text: <ruby>漢字<rp>(</rp><rt>かんじ</rt><rp>)</rp></ruby> should read as the base text only.</p>\
            <pre>preformatted   text\n  keeps its   spaces</pre></div>
            """
        case 6:
            return """
            <style>.reading-section .lead::first-letter{font-size:3em;font-weight:bold;color:#1e5a46} .reading-section .drop::first-letter{float:left;font-size:4em;font-weight:bold;color:#1e5a46;padding-right:.1em} .reading-section h1.chap::before{content:'Chapter 7 \\2014  ';font-style:italic} .reading-section .ornament::after{content:'\\2766 \\2766 \\2766';display:block;text-align:center} .reading-section a.ext::after{content:' \\2197'} .reading-section .n::before{content:'[' attr(data-n) '] ';font-weight:bold} .reading-section table{border-collapse:collapse} .reading-section th{text-align:left}</style>\
            <div class="chapter"><h1 class="chap">Generated text, first letters, spanning cells</h1>\
            <p class="lead">“The first letter of this paragraph is big, with its opening quote.” \(w)</p>\
            <p>An external link: <a class="ext" href="https://example.com/">example.com</a> gets an arrow after it.</p>\
            <p class="n" data-n="42">This paragraph has a number taken from an attribute in front of it.</p><div class="ornament"></div>\
            <p class="lead">The same rule on a second paragraph. \(w)</p>\
            <p class="drop">Sunk into the lines below: a drop cap floated left by the book, with the first lines running short beside it. \(w)\(w)</p>\
            <p>A table with cells that reach down over two rows:</p>\
            <table><tr><th rowspan="2">Region</th><th>Q1</th><th>Q2</th></tr><tr><td>5</td><td>7</td></tr><tr><th rowspan="2">East</th><td>1</td><td>2</td></tr><tr><td>3</td><td>4</td></tr></table>\
            <p>The end.</p></div>
            """
        case 7:
            let para = w + w
            return """
            <style>.reading-section .fancy{font-family:serif;font-size:1.25em} .reading-section .woff{font-family:serif;font-size:1.25em;font-style:italic} .reading-section img.wide{float:left;width:55%;margin:0 .8em .2em 0} .reading-section img.fl{float:left;width:32%;margin:0 .8em .2em 0} .reading-section img.fr{float:right;width:30%;margin:0 0 .2em .8em}</style>\
            <div class="chapter"><h1>Floats, fonts, pictures in lines</h1>\
            <p>An icon <img class="emoji" src="\(base)logo.svg" alt="logo"> in the middle of a sentence, and a small picture <img src="\(base)fig3.png" height="22" alt="tiny"> sized by the book, both stay in their line.</p>\
            <img class="fl" src="\(base)fig2.png" alt="left figure"><p>\(para)</p><p>\(w)</p>\
            <img class="fr" src="\(base)fig3.png" alt="right figure"><p>\(para)</p>\
            <p class="fancy">This paragraph is set in a font the book brings along, whatever the reader font is.</p>\
            <p class="woff">This one is set in a second font of the book, in italics.</p>\
            <img class="wide" src="\(base)fig1.png" alt="wide figure"><p>A picture more than half the column wide, with the text narrow beside it. \(w)</p><p>\(w)</p><p>\(w)</p></div>
            """
        case 8:
            return """
            <div class="chapter"><h1>Footnotes and notes</h1>\
            <p>This sentence has a note<sup><a href="#n1" epub:type="noteref">1</a></sup> and another<a href="#n2">[2]</a> that points further down. \(w)</p>\
            <p>A link that is not a note: <a href="#contents">back to the contents</a>.</p><p>\(w)\(w)</p><p>\(w)</p>\
            <aside id="n1" epub:type="footnote"><p>1. The first note is short, so it opens in a small sheet over the page.</p></aside>\
            <p id="n2">2. The second note is a plain paragraph with an id, found the same way.</p>\
            <h2 id="contents">Contents</h2><p>The end.</p></div>
            """
        case 9:
            return """
            <style>.vtext{writing-mode:vertical-rl} .vtext p{margin:0;text-indent:1em;text-align:justify}</style>\
            <div class="chapter vtext"><h1>Vertical English</h1><p>\(w)\(w)</p>\
            <p>Numbers like 2026 and words such as Klover lie on their side, the way Latin text sits in a vertical line.</p><p>\(w)</p>\
            <p>The first column is on the right and the columns follow towards the left.</p></div>
            """
        case 10:
            return """
            <style>.vtext{writing-mode:vertical-rl} .vtext p{margin:0;text-indent:1em}</style>\
            <div class="chapter vtext"><h1>吾輩は猫である</h1>\
            <p><ruby>吾輩<rt>わがはい</rt></ruby>は猫である。名前はまだ無い。12月5日の夜、どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪な種族であったそうだ。</p>\
            <p>「この書生というのは時々我々を捕えて煮て食うという話である。」と猫は言った。2026年のKloverでも、英語の単語はこのように横になる。</p>\
            <img src="\(base)fig3.png" alt="figure" height="120"><p>小さな絵<img src="\(base)logo.svg" height="22" alt="logo">が文の中に入る。</p>\
            <p>しかしその当時は何という考もなかったから別段恐しいとも思わなかった。ただ彼の掌に載せられてスーと持ち上げられた時何だかフワフワした感じがあったばかりである。</p></div>
            """
        default:
            return """
            <style>.reading-section .sc{font-variant:small-caps} .reading-section .cap1{text-transform:capitalize} .reading-section .big{font-size:150%} .reading-section .box{margin:1em 0;padding:.5em;border:1px solid #888} .reading-section hr.dash{border:0;border-top:1px dashed #888}</style>\
            <div class="chapter"><h1>Odds and ends</h1><p class="sc">Small capitals by CSS, where the font has them.</p>\
            <p class="cap1">capitalised by css text-transform</p><p class="big">Bigger by a percentage.</p>\
            <div class="box"><p>A boxed paragraph.</p></div><hr class="dash"><p>After the rule. Footnote<sup>1</sup> and H<sub>2</sub>O.</p>\
            <p><a href="https://example.com/">An external link</a> and <a href="#local">an internal one</a>.</p>\
            <p><abbr title="Extensible">XML</abbr> &amp; <q>a short quotation</q> with a <mark>mark</mark> and <del>deleted</del> text.</p>\
            <p>Dr. Smith paid $1,250.50 on 3/14/2025 at 10:30 a.m. and wrote to https://example.com/a?b=1 about it, e.g. page 5. &#8220;Well,&#8221; she said, &#8220;it&#8217;s 5&#8217;10&#8243; and 3.5 kg&#8230; I&#8217;m not sure; King Henry VIII met Louis XIV in 1520 &#8212; or so they say.&#8221; Then the 2nd of May came, with 100% of the &#163;40 gone and No. 7 still missing.</p></div>
            """
        }
    }
}
