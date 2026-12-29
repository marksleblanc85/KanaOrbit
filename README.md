# Kana Orbit

**Type hiragana and katakana anywhere in Windows, from a small wheel that opens around your text cursor.**

![The wheel choosing す, typing "ky" in romaji, and showing katakana](docs/wheel.png)

Press <kbd>Insert</kbd> in any text field and the wheel appears with your text visible through its open centre. Scroll to a row, click a letter, or just type romaji. The kana goes straight into the app you were using, which never loses focus.

- **One small program.** Nothing to install, and no Japanese input method or network needed.
- **Mouse, arrow keys or romaji.** Use whichever is quickest and switch between them freely.
- **Made for learners.** Every kana shows its reading, and you can hold a vowel to hear it.
- **Quiet by design.** Flat, semi-opaque and greyscale, with your Windows accent colour marking the selection.

## Get started

1. Download [`KanaOrbit.exe`](KanaOrbit.exe) and run it. It waits in the tray.
2. Click in a text field.
3. Press <kbd>Insert</kbd> for hiragana or <kbd>Home</kbd> for katakana. Press it again, or <kbd>Esc</kbd>, to close.

Requires 64-bit Windows with .NET Framework 4.x, which Windows 10 and 11 include. Tested on Windows 10.

> [!NOTE]
> Insert and Home open the wheel in every app until you quit Kana Orbit from the tray.

## Controls

| | Mouse | Keyboard |
|---|---|---|
| Change row | Scroll, or click a row | <kbd>↑</kbd> <kbd>↓</kbd> |
| Choose a letter | Point | <kbd>←</kbd> <kbd>→</kbd> |
| Type it | Click | <kbd>Enter</kbd> |
| Erase | Right-click a letter | <kbd>Delete</kbd> |
| Swap scripts | Middle-click | <kbd>Insert</kbd> / <kbd>Home</kbd> |

**More with the mouse**

- Press a row and release on a letter to type it in one movement.
- Click a row again for its other forms: か → が, は → ば → ぱ, や → ゃ.
- Hold あ い う え お to hear them.
- Shift-drag to park the wheel. Right-click the inner ring for the menu.

**Romaji**

Type whole words: `sushi`, `neko`, `gakkou`, `nihongo`. Use `nn` or `n'` for a final ん, `-` for ー, and <kbd>Shift</kbd>+<kbd>1</kbd> or <kbd>Shift</kbd>+<kbd>/</kbd> for ！ and ？. A US keyboard layout is expected.

Readings are lowercase for hiragana and UPPERCASE for katakana.

## Settings

The menu has typeface, size, opacity, highlight colour, readings, romaji and cursor following. Choices are saved in `KanaOrbit.ini` beside the program. Animation is skipped if it is turned off in Windows.

## Limits

- Kana only. There is no kanji conversion.
- Games, protected fields and apps running as administrator may not accept input.
- While the wheel is open it uses the arrow, letter, hyphen and apostrophe keys. They are released when it closes.

## Build

Run `Build.ps1` in PowerShell. It uses the C# compiler that comes with .NET Framework 4.x, so there is nothing else to install.

| File | Contents |
|---|---|
| `KanaOrbit.cs` | Window, cursor tracking, keyboard and mouse input |
| `Kana.cs` | Kana tables and romaji parsing |
| `Wheel.cs` | Geometry, drawing and motion |
| `Menu.cs` | Tray icon, menu and settings |

`KanaOrbit.exe /test <folder>` runs the self-test and saves pictures of the wheel. `KanaOrbit.exe /preview` opens a copy beside one that is already running.

## Credits

Vowel recordings adapted from Hakatanoshio117117 on Wikimedia Commons, public domain, converted to mono WAV and level adjusted: [あ](https://commons.wikimedia.org/wiki/File:Ja-A.oga) [い](https://commons.wikimedia.org/wiki/File:Japanese_I.ogg) [う](https://commons.wikimedia.org/wiki/File:Japanese_U.ogg) [え](https://commons.wikimedia.org/wiki/File:Ja-E.oga) [お](https://commons.wikimedia.org/wiki/File:Japanese_O.ogg)
