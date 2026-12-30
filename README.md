<img src="Resources/icon.png" width="128" alt="">

# Cadenza

A typing speed meter for the Mac menu bar. It runs in the background, counts while you type in any app, and leaves out the time you spend thinking.

No account, no ads, no network access. One small file on your Mac holds the numbers.

## Install

Needs macOS 13 or later and Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/5i1vi3/cadenza.git
cd cadenza
./build.sh install
```

macOS then asks for **Input Monitoring**. Turn on Cadenza in System Settings, Privacy & Security, Input Monitoring, and press Relaunch in the app.

The app is not notarized by Apple, so a copy you download instead of building needs System Settings, Privacy & Security, Open Anyway on first launch. After an update macOS asks for Input Monitoring again, because the permission belongs to one exact build.

## How speed is measured

The daily figure is **raw** speed. Cadenza hears that a key went down but not whether it was the right one, so typos you leave in count as typing. The share of presses that were delete is shown beside it, as a hint of how much you corrected. Accuracy needs a known text, which is what the typing test is for.

1. Typing is split into **segments**. A pause longer than the limit ends one. The pause itself is never counted.
2. Speed is all the characters in the segments, divided by five, over all their minutes. Long segments weigh more than short ones.
3. A deleted character is subtracted and its time stays in. Shortcuts, arrow keys, tab and held keys end the segment.
4. A run above 300 wpm is a text expander, and is dropped.

### The pause limit

It starts at 0.5 seconds, the threshold [Chukharev-Hudilainen (2014)](https://doi.org/10.17239/jowr-2014.06.01.3) derived from the keystrokes of people chatting.

Then it learns, separately for each language. Cadenza keeps a histogram of the gaps between your keys and sets the limit two standard deviations above your median gap, on a log scale. The deviation is taken from the short side, because thinking pauses only stretch the long side. The starting value counts as 1,000 gaps, so the limit moves gradually, and it stays between 0.25 and 1.2 seconds. This rule is a design choice of this project, not a published method.

You can fix the limit yourself in Settings, or count only segments longer than 1 to 30 seconds. The segment setting applies to your past as well.

### Typing test

15, 30 or 60 seconds, from the toolbar, the menu bar menu or ⌘T. The text is drawn at random each time, and recent sentences wait their turn. Texts exist in English, German, Spanish, French and Traditional Chinese.

It reports wpm, accuracy, raw wpm, characters, consistency and a second-by-second graph. Wpm counts only correctly typed words, raw wpm counts all of them, and accuracy is the share of presses that were right, including ones you fixed. Chinese has no spaces between words, so there wpm is raw speed times the share of characters that were right.

Options, with a line at the top you can type in to try them:

| | |
|---|---|
| Text | sentences or words; common words, less common ones, or both; repeats; share of capitals, punctuation and numbers |
| Cursor | block, box, line or underline; smooth or jumping |
| Letters | sans-serif, serif, mono or pixel; spaces shown as nothing, a bullet or a bar |
| Sound | off, errors, keys or both; felt, woodblock or glass; volume |

### Starting point

Enter a speed you know, or take a 30 or 60 second test. The test uses the same pause rule as daily typing, so the two compare. A speed measured with pauses included reads lower.

### Languages

The language comes from the current input source, or you can choose one. Each keeps its own history. For input methods such as Zhuyin, five keystrokes count as a word, so the figure is keystroke speed and not characters per minute.

### Themes

Facade (light), Office (dark) and Signature (midnight) switch from the top of the window. The mark beside the title shows what Cadenza is doing: a downbeat while it counts, a caesura when paused, a swing during a test. Settings adds Match the system, and Custom colors for the background, text, main number and graph. Each theme has one light of its own, in the ring of the theme switch and on the glass: gold for Facade, violet for Office, mint for Signature, where the rims stay clear.

The numerals are set in Noto Serif Condensed Italic. The typing test can also use Sofia Sans Semi Condensed, Spline Sans Mono and Departure Mono. All four are included under the [SIL Open Font License](Resources/Fonts/OFL.txt).

On macOS 26 and later the toolbar is Liquid Glass. Earlier versions get their own standard toolbar. The controls inside the window are drawn as clear glass by the page itself, on every version, and turn solid under Reduce Transparency.

## What it can see

Input Monitoring is a serious permission, so here is all of it. Cadenza asks for a listen-only event tap. For each key press it reads the key code once, sorts it into *text*, *delete* or *other*, and drops it. That happens in [`Keyboard.swift`](Sources/Cadenza/Keyboard.swift), in `kind(of:)`. macOS hides password fields from such taps.

Saved in `~/Library/Application Support/Cadenza/record.json`: characters, seconds and segment counts per day (per half hour for the current day), the gap histogram, your starting points and your settings. Never which keys, what text, or which app.

Everything works offline. The app has no networking code, and the page in its window is blocked from loading anything but its own files. The record is saved within about 20 seconds of typing, and before the Mac sleeps or the app quits.

## Energy

There is no repeating timer. A key press schedules at most one short tick, and when you stop typing Cadenza has nothing left to do. The window is a web view that exists only while it is open.

## Code

| Path | |
|---|---|
| `Sources/CadenzaCore` | segments, learning and totals, with tests |
| `Sources/Cadenza` | the Mac app: key tap, menu bar, window |
| `Resources/index.html` | the interface; opened in a browser it runs on its own |

`swift test` runs the tests.

## License

Copyright (C) 2026 5i1vi3

Cadenza is free software under the [GNU General Public License, version 3](LICENSE) only. You may use, study, change and share it. If you distribute a changed version, its source must be available under the same license. It comes with no warranty.

The fonts keep their own [SIL Open Font License](Resources/Fonts/OFL.txt). Versions published before this change remain available under the MIT license.
