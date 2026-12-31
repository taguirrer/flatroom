# Design

How Flatroom's interface is built and why. It shares its look with [Musita](https://github.com/taguirrer/musita), the author's dictation app, so that the two read as one family in the menu bar.

## Principles

- **Quiet while all is well.** The state is in the menu bar icon. A line of text only appears when something is out of the ordinary: no output to correct, a call, clipping, an error.
- **Daily things in the panel, the rest in the window.** The panel holds what changes from one song to the next: corrected, bypass or off, the volume, and the output's filter. What is set once lives in the window.
- **One question, one control.** *Corrected*, *Bypass* and *Off* are a single choice. They used to be two ticks, one of which only counted with the other on.
- **Colour means something.** Amber is what the filter adds and blue what it takes away: the light of the icon. States have a dot (green, orange, red). The accent colour is only for the step the user is waiting on. The rest is grey.
- **Glass is for the frame.** The window is one sheet of Liquid Glass; what has to be read sits on a nearly opaque pane set into it.

## Pieces

| Piece | File | What it is |
|---|---|---|
| Menu bar icon | `StatusIcon` | A pill with a response that swings and settles flat. Filled in bypass, faint while waiting, three dots while starting, an exclamation mark on failure, struck through when off. All the same width |
| Panel | `MenuPanel` | A click. The switch, notices, the live correction, volume, and the outputs that matter |
| Right-click menu | `AppDelegate` | The state in words, the window, Settings, on and off, Quit |
| Window | `MainWindow`, `RootView` | Home (live), Outputs, Apps, Settings |
| Volume HUD | `VolumeHUD` | Copies the system's on purpose, since the system's keys bring it up |

The app has a Dock icon and menus only while its window is open.

## Measures

They are all in `Views/Theme.swift`. Text comes in 11, 12, 13, 15 and 22 points, with 10 for glyphs beside words and the scales of the plots. Corners are 5, 8 or 10, or a capsule. Buttons and menus are 22 points tall. Secondary text is `Color.quiet` and not the system's grey, which falls to 3 to 1 on glass; it turns solid with Increase Contrast.

## The curves

- They are drawn **without the filter's headroom**, the few decibels it takes off everything so that its boosts don't clip. With it, every curve sits below zero and nothing says where the filter adds and where it cuts. The headroom is a figure of its own on Home.
- The coloured line is measured, output over input, over a few seconds. The dashed ones are the filter's own response, left and right.
- In bypass the line is plain: nothing is added or taken away.
- The audio thread copies samples for them only while the panel or Home is in sight.

## Looking at it

- `Flatroom --snapshot <folder>`, with `--light` or `--dark`, draws every screen and state to PNG files.
- `Flatroom --demo panel` (or `window:outputs`, `panel:bypass`, `window:home:new`) puts one on screen for `--seconds`, since a snapshot can't draw glass.

Both use sample data and touch neither the audio nor the settings. `scripts/make-icon.swift` draws the app icon.
