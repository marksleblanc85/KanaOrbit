# Kana Orbit for Mac

An early test version. It needs macOS 14 or later, on Apple silicon or Intel.

## Install

1. Download [`KanaOrbit-mac.zip`](https://github.com/marksleblanc85/KanaOrbit/raw/mac-build/KanaOrbit-mac.zip) and open it.
2. Drag **Kana Orbit** into Applications, then open it from there.
3. macOS says it cannot check the app, because it is not signed with a paid Apple developer account. Choose **Done**, then open **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.
4. Allow **Accessibility** when asked. Kana Orbit needs it to find your text cursor, notice keys while the wheel is open, and type.

There is no Dock icon. Look for the small ring in the menu bar.

After updating to a newer test build, macOS may ask for Accessibility again. If the switch is already on but the wheel does not open, remove Kana Orbit from that list with the minus button, then open it again.

## Keys

| | |
|---|---|
| Hiragana | <kbd>Control</kbd>+<kbd>Option</kbd>+<kbd>H</kbd> |
| Katakana | <kbd>Control</kbd>+<kbd>Option</kbd>+<kbd>K</kbd> |
| Read highlighted text aloud | <kbd>Control</kbd>+<kbd>Option</kbd>+<kbd>R</kbd> |
| Close | <kbd>Esc</kbd> |

Change them under **Shortcuts** in the menu. Everything else works as in the [Windows version](../README.md): scroll or use the arrows to change row, click or press Return to type, right-click to erase, hold a letter to hear it, or type romaji.

The keyboard is watched only while the wheel is open, and nothing is stored or sent.

## Build

Run `mac/build.sh` on a Mac with Xcode or its command line tools. GitHub also builds and tests each change to this branch.
