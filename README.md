# EdgePad

A macOS menu bar app that turns your trackpad into a numpad and adds edge controls.

![How EdgePad works](Resources/screenshots/demo.svg)

**Tested on macOS 15.8.5 and 26.6.** macOS 27 and Intel Macs are untested.

## Features

- **Numpad:** hold Control, or double-tap it to lock. Tap Control or press Esc to unlock. Touch a zone to type.
### Numpad
<img src="Resources/screenshots/Numpad.png" alt="Numpad preview in light mode" width="600">

### Sliding | Corner actions
- **Sliders:** hold Option and slide along the left edge (brightness) or right edge (volume).
- **Corners:** hold Option and double-tap a corner to run an action.
<img src="Resources/screenshots/Sliding | Corners.png" alt="Sliding edges settings" width="600">

- **Window gestures:** two-finger swipe on a window's title bar to fill, halve, quarter, restore or minimize.
- **Drag dividers:** drag the border between two side-by-side windows to resize both.

Trigger keys, edge width, corner actions and more can be changed in Settings.

## Install

You need macOS 15 or later.

```
xcode-select --install
git clone https://github.com/Faraax66/EdgePad.git
cd EdgePad
./build.sh install
```

Then allow EdgePad under **System Settings → Privacy & Security**, in both
**Accessibility** and **Input Monitoring**, and reopen it.

The app is signed locally, so you may need to grant permissions again after rebuilding.

## Known limits

- Uses private Apple frameworks, so a macOS update can break features.
- The numpad types on touch, so a resting finger can type.
- Some password fields may ignore the numpad.
- External monitor brightness is not supported.

## Uninstall

Turn off **Open at login** in Settings, quit EdgePad, delete
`/Applications/EdgePad.app`, and remove EdgePad from the two permission lists.

## Credits

Trackpad touch reading adapted from [mac-numpad](https://github.com/LMGXENON/mac-numpad).
See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Edge controls and window gestures were inspired by Brink by Zerowing Studios.
EdgePad is not affiliated with it.

## License

[MIT](LICENSE)