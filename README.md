# displayctl

Turn an external display off and on from the command line on macOS without unplugging it.

macOS treats a disabled display as disconnected. The desktop layout reflows onto the remaining displays, windows move over, and the monitor stops receiving a signal from the Mac. Most monitors then switch to another active input on their own, so another computer or console can use the screen. This is handy for a laptop in clamshell mode driving two monitors.

## Requirements

- macOS on Apple Silicon (tested on macOS 26 with an M1 Pro)
- Xcode Command Line Tools for `swiftc`: `xcode-select --install`

## Install

```sh
git clone https://github.com/sgtpepper9907/displayctl.git
cd displayctl
make install            # builds and copies to ~/.local/bin
# or: make install PREFIX=/opt/homebrew
```

Make sure the install directory's `bin` folder is on your `PATH`.

## Usage

```sh
displayctl list                  # show displays: online, plus ones this tool turned off
displayctl off <name|id>         # turn a display off
displayctl on  <name|id|all>     # turn a display back on
displayctl toggle <name|id>      # flip its state
```

Names match case-insensitively on any part of the name, so `displayctl off mi` works for a display called "Mi Monitor".

```
$ displayctl list
3          U27P2G6B                 online  (main)
2          Mi Monitor               online
$ displayctl off mi
Disabled Mi Monitor [2]. Re-enable with: displayctl on "Mi Monitor"
$ displayctl on mi
Enabled Mi Monitor [2]
```

A display can take a few seconds to show up as online again after `on`.

## How it works

It calls `CGSConfigureDisplayEnabled`, a private CoreGraphics function. This is the same mechanism apps like BetterDisplay use for their "disconnect" feature. A disabled display disappears from the system's display list, so the tool records what it turned off in `~/.displayctl-disabled.json` and uses that list to turn displays back on.

## Caveats

- **Private API.** Apple doesn't document it, and a macOS update could break it.
- **Display IDs aren't stable.** macOS can assign a monitor a new ID after a restart or reconnect. The tool drops stale saved entries automatically. However, if you restart while a display is off and it comes back with a new ID, `on` can't find it.
- **Recovery.** If a display won't come back, unplugging and replugging it, or restarting the Mac, always restores it.
- **Safety.** The tool refuses to turn off your last active display.
