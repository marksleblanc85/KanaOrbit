# Kana Orbit

**Type hiragana and katakana anywhere in Windows, from a small wheel that opens around your text cursor.**

![Typing nihongo in romaji: the wheel follows each letter and にほんご appears in its centre](docs/romaji.gif)

Press <kbd>Insert</kbd> in any text field and the wheel appears with your text visible through its open centre. Scroll to a row, click a letter, or just type romaji. The kana goes straight into the app you were using, which never loses focus.

- **One small program.** Nothing to install, and no Japanese input method or network needed.
- **Mouse, arrow keys or romaji.** Use whichever is quickest and switch between them freely.
- **Made for learners.** Every kana shows its reading, and you can hold one to hear it.
- **Reads aloud.** Highlight Japanese text in most apps and press a key to hear it, kanji included.
- **Quiet by design.** Frosted glass in light or dark, matching Windows, with your accent colour marking the selection.

## Get started

1. Download [`KanaOrbit.exe`](KanaOrbit.exe) and run it. It waits in the tray.
2. Click in a text field.
3. Press <kbd>Insert</kbd> for hiragana or <kbd>Home</kbd> for katakana. Press it again, or <kbd>Esc</kbd>, to close. You can [change both keys](#change-the-shortcut-keys).

Requires 64-bit Windows with .NET Framework 4.x, which Windows 10 and 11 include. Tested on Windows 10.

> [!NOTE]
> The two open keys work in every app until you quit Kana Orbit from the tray, so they lose their usual function while it runs.

## Controls

| | Mouse | Keyboard |
|---|---|---|
| Change row | Scroll, or click a row | <kbd>↑</kbd> <kbd>↓</kbd> |
| Choose a letter | Point | <kbd>←</kbd> <kbd>→</kbd> |
| Type it | Click | <kbd>Enter</kbd> |
| Erase | Right-click a letter | <kbd>Delete</kbd> |
| Swap scripts | Middle-click | <kbd>Insert</kbd> / <kbd>Home</kbd> |

### Mouse

![Pointing at a column, scrolling to a row and clicking to type ねこ](docs/mouse.gif)

Point at a column, scroll to the row you want and click. The wheel holds still while you use the mouse.

- Press a row and release on a letter to type it in one movement.
- Click a row again for its other forms: か → が, は → ば → ぱ, や → ゃ.
- Hold a letter to hear it.
- Shift-drag to park the wheel. Right-click the inner ring for the menu.

### Arrow keys

![Typing いぬ with the arrow keys and Enter](docs/arrows.gif)

Enter and Delete belong to the wheel only while the arrow highlight is showing. Type romaji or move the mouse and they go back to normal.

### Romaji

Type whole words, as in the clip at the top: `sushi`, `neko`, `gakkou`, `nihongo`. Use `nn` or `n'` for a final ん, `-` for ー, and <kbd>Shift</kbd>+<kbd>1</kbd> or <kbd>Shift</kbd>+<kbd>/</kbd> for ！ and ？. A US keyboard layout is expected.

### Katakana

![Swapping from hiragana to katakana and typing ラメン](docs/katakana.gif)

Press the other open key, or middle-click, to swap. Readings are lowercase for hiragana and UPPERCASE for katakana.

## Read aloud

Highlight some Japanese text and press <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>R</kbd>. Press it again to stop.

Speech uses the Japanese voices that come with Windows, so nothing is sent online. If you do not have one, add Japanese in Windows under **Settings > Time & language > Speech**. Choose the voice, or a slower pace, from **Voice** in the tray menu. Without a Japanese voice, holding あ い う え お plays a recording instead.

Some apps do not say what is highlighted. For those, Kana Orbit copies the text and then puts your clipboard back. The copied text may still show in Windows clipboard history if you have that turned on.

## Change the shortcut keys

Right-click the tray icon, open **Shortcuts**, choose **Hiragana**, **Katakana** or **Read aloud**, and press the key you want. It works straight away and is remembered.

- Function keys and <kbd>Insert</kbd>, <kbd>Home</kbd>, <kbd>End</kbd>, <kbd>Page Up</kbd>, <kbd>Page Down</kbd>, <kbd>Pause</kbd> and <kbd>Scroll Lock</kbd> can be used alone.
- Letters, numbers and punctuation need two of Ctrl, Alt and Shift, such as <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>H</kbd>. <kbd>Ctrl</kbd>+<kbd>Space</kbd> also works.
- You are told if another program already uses the key.

You can also edit `KanaOrbit.ini` while the program is closed, for example `hiragana=Ctrl+Alt+H`.

## Settings

![The wheel in its dark and light themes](docs/themes.png)

Right-click the tray icon to change the theme, frosted glass, highlight colour, opacity, size, typeface, voice and shortcuts, or to turn readings, romaji and cursor following on or off. The theme matches Windows unless you choose Light or Dark. Choices are saved in `KanaOrbit.ini` beside the program. Animation and glass are skipped if animation or transparency is turned off in Windows.

## Limits

- Kana only. There is no kanji conversion.
- The glass is a blurred picture of the screen taken as the wheel opens, so it does not change if something moves behind it. The picture is never saved and is dropped when the wheel closes.
- Games, protected fields and apps running as administrator may not accept input.
- While the wheel is open it uses the arrow, letter, hyphen and apostrophe keys. They are released when it closes.

## Build

Run `Build.ps1` in PowerShell. It uses the C# compiler that comes with .NET Framework 4.x, so there is nothing else to install.

| File | Contents |
|---|---|
| `KanaOrbit.cs` | Window, cursor tracking, keyboard and mouse input |
| `Kana.cs` | Kana tables and romaji parsing |
| `Wheel.cs` | Geometry, drawing and motion |
| `Glass.cs` | The frosted glass backdrop |
| `Menu.cs` | Tray icon, menu and settings |
| `Speech.cs` | Speaking letters and highlighted text |
| `Shortcuts.cs` | The shortcut keys and the window for changing them |

`KanaOrbit.exe /test <folder>` runs the self-test and saves pictures of the wheel. `KanaOrbit.exe /preview` opens a copy beside one that is already running.

## Credits

Vowel recordings adapted from Hakatanoshio117117 on Wikimedia Commons, public domain, trimmed to one utterance each, converted to mono WAV and level adjusted: [あ](https://commons.wikimedia.org/wiki/File:Ja-A.oga) [い](https://commons.wikimedia.org/wiki/File:Japanese_I.ogg) [う](https://commons.wikimedia.org/wiki/File:Japanese_U.ogg) [え](https://commons.wikimedia.org/wiki/File:Ja-E.oga) [お](https://commons.wikimedia.org/wiki/File:Japanese_O.ogg)
