<p align="center">
  <img src="docs/grably-icon.png" width="128" alt="Grably icon">
</p>

<h1 align="center">Grably</h1>

<p align="center">Screenshots, screen recordings and audio recordings from the macOS menu bar, sized to share.</p>

## Features

- **Screenshots** of a display, window, app or area (⌘⇧1, ⌘⇧2), with a quick menu to copy, save, edit, pin or copy the text in them
- **Markup editor**: arrows, boxes, highlights, text, and redaction that pixelates sensitive details beyond recognition
- **Scrolling screenshots** (⌘⇧9): select an area and scroll, and Grably joins it into one tall image
- **Pin to screen**: keep a screenshot floating above your windows for a minute
- **Text from the screen** (⌘⇧7): select an area and its text goes to the clipboard, recognized on your Mac
- **Screen recording** with ProRes, HEVC or H.264, alpha channel and HDR, optional click highlights and keyboard shortcut overlay
- **Audio-only recording** (⌘⇧8) to FLAC, WAV or M4A, from every app or just one, plus your microphone
- **Transcripts**: recordings with speech get a `.txt` with timestamps beside them, made on your Mac. Music and other recordings without speech are skipped. Needs macOS 26 or later.
- **Size limit**: recordings over a size you choose (30 MB by default) get a compressed copy, or are split into full-quality parts. The original is kept.
- **Menu bar status**: progress as the icon's frame fills in, a checkmark when done, and the latest capture in the menu, ready to drag into a chat or email
- **Private**: no tracking, no analytics, everything stays on your Mac

## Installation

Download `Grably.zip` from [Releases](https://github.com/Kolbi007/Grably/releases/latest), unzip it and move `Grably.app` to Applications.

Grably is not notarized by Apple yet, so macOS blocks it the first time it opens. To allow it:

1. Open Grably and click **Done** in the warning.
2. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Grably.

Grably then asks for **Screen Recording** permission, and **Microphone** permission if you record your microphone.

**Requirements**: macOS 15.2 (Sequoia) or later

### Build from source

With Xcode installed:

```bash
git clone https://github.com/Kolbi007/Grably.git
cd Grably
scripts/build-local.sh
```

See the top of `scripts/build-local.sh` for how to keep permissions across rebuilds.

## Automation

### Command line

Grably includes a `grably` command for scripts and AI agents. Turn on **Allow Command-Line Control** in Settings → Command Line first.

```bash
grably displays                                  # list displays, also: windows, apps
grably record --app com.apple.Safari --duration 30s --wait
grably record --area 0,0,1280,720 --name intro  # x,y,width,height in points
grably status                                    # recordings in progress and recently ended
grably stop intro                                # by ID or name; prints the saved file's path
grably stop --all
```

Several recordings can run at once. Each gets an ID, and optionally a name, that `stop`, `pause`, `resume`, `wait` and `status` accept. Recordings started from the command line are separate from the one controlled in the menu bar.

Every command accepts `--json`. Run `grably --help` for all commands and exit codes, and `grably skill show` for a guide written for AI agents.

Grably links it at `~/.local/bin/grably`; Settings → Command Line shows whether your shell can find it. Shell completions: `grably --generate-completion-script zsh` (or `bash`, `fish`).

### URL scheme

Grably supports a custom URL scheme for external tools (Raycast, Shortcuts, Alfred):

| URL | Action |
|---|---|
| `grably://toggle` | Stop recording if active; otherwise open content selection (Pick Content or Select Area) before recording |
| `grably://toggle-copy` | Same as `toggle`, but copies the saved recording to the clipboard when stopping |
| `grably://open-recordings` | Open the output folder in Finder |

Example:

```bash
open "grably://toggle"
```

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/Kolbi007/Grably/issues). See [CONTRIBUTING.md](CONTRIBUTING.md).

## Acknowledgments

Grably is built on [**BetterCapture**](https://github.com/jsattler/BetterCapture) by Joshua Sattler, which provides the recording engine, codecs, content filters, presenter overlay and command line. Thanks also to the projects that inspired it:

- [**QuickRecorder**](https://github.com/lihaoyun6/QuickRecorder)
- [**Azayaka**](https://github.com/Mnpn/Azayaka)
- [**Ghostty**](https://github.com/ghostty-org/ghostty)

## License

Grably's own code is licensed under the [Functional Source License 1.1 (FSL-1.1-MIT)](LICENSES/FSL-1.1-MIT.md): free to use, change and share for anything except a competing commercial product, and each version becomes MIT licensed two years after release. The code from BetterCapture remains under the [MIT license](LICENSES/MIT-BetterCapture.txt). See [LICENSE.md](LICENSE.md) for details and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the libraries Grably uses.
