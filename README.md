# DalSegno Window Manager

*Dal segno (𝄋) — "from the sign": go back to the marked place. That is what
your windows do: they return to their marked place — the saved position on
the right monitor, and the right virtual desktop.*

An AutoHotkey v2 window manager for Windows 11 with two modules on one core,
each switchable on its own:

- **Positions** — move a window by hand and every window like it returns to
  that spot. Positions are kept per monitor setup and per computer;
  maximized windows come back maximized on the same monitor.
  Windows are kept on screens that are on: a window that opens off the
  screens is slid back on (Word reopens a document where a monitor used to
  be), and when a screen is turned off or unplugged, the windows left on it
  are moved onto a screen that is still on — and back again when it comes
  on.
- **Desktops** — always see which virtual desktop you are on (numbered tray
  icon, overlay on every switch, the desktop name on the taskbar), and move
  windows between desktops with hotkeys, the mouse wheel, the window menu or
  rules.

One rule table serves both: a rule matches windows by title text (or regex)
and program, and gives them a place and/or a desktop. Built for (but not
limited to) applications that keep opening popup windows in the wrong place
and on the wrong desktop.

DalSegno Window Manager is the merger of DalSegno (positions) and
[DeskPilot](https://github.com/ibst1/deskpilot) (desktops). DeskPilot's history
lives on under `legacy/deskpilot/`; the design of the merge is in
`docs/window-manager-design.md`.

## How it works

- **Identity.** Every window that may be touched gets an identity: the first
  active rule that matches it (`rule:<alias>`), else its program and window
  class — so all normal windows of an app share one position, and the last
  one you moved defines it. Programs listed as *rules only* (browsers) get no
  program-wide identity: their popups are separate windows that would
  otherwise share one position with every other window of the browser.
- **Saving** hooks the Windows event `EVENT_SYSTEM_MOVESIZEEND`, which fires
  only when *you* finish moving or resizing a window — never when the script
  moves one. By default a drag saves only while the modifier (CapsLock) is
  held at the drop, so saving is a deliberate gesture.
- **Restoring** scans for new windows about once a second. A new window whose
  identity has a saved position is moved there; a window that opens
  maximized but was saved normal is restored, one saved maximized is
  maximized on the saved monitor. Windows already open when the script
  started are left alone. New windows get a 10-second grace period to receive
  their real title.
- **Desktop rules** fire when a window is new or its title changes into
  matching — a window you drag back by hand stays there. All existing windows
  are evaluated once at start.
- **Per monitor setup and computer**: positions are keyed by monitor count +
  virtual desktop width + the monitors' arrangement + computer name, so
  laptop/docked layouts and different machines never overwrite each other,
  and a position from a docking station with the same screens arranged
  differently is never applied. A position that would put the title bar
  outside every monitor is left unused.
- **Screens turned off.** 5 seconds after a screen is turned off or
  unplugged, every window whose title bar can no longer be reached — on any
  virtual desktop, maximized and minimized ones too — is moved onto the
  nearest screen still on. A DisplayPort screen turned off with its button
  usually stays in the Windows layout, so Windows never says it is gone; the
  helper process `DalSegnoPower.ahk` asks the screens themselves over DDC/CI
  (power mode) every 2.5 s instead, and a screen without DDC follows the
  others. A screen switched to another computer's input counts as off too:
  it answers its input source over DDC/CI, and which input is this PC's is
  learned while you work on that screen. A screen that is off is treated as unplugged: left out of the
  monitor setup, its windows moved, and if it was the primary screen the
  laptop's own screen becomes primary — for the session only, the saved
  display configuration is untouched. When it is on again, the saved
  configuration comes back and every moved window returns to its place on
  it (step by step if it was moved more than once), unless you have moved
  it since.
- **New windows off the screens.** Apps reopen windows at their last
  coordinates — Word a document where a screen used to be. A new window
  whose title bar cannot be reached on a screen that is on goes onto the
  nearest one (watched for its first 10 seconds only: some programs park
  windows off-screen on purpose). The same goes for a window restored from
  the taskbar: one that was snapped (to half a screen, say) before it was
  minimized comes back to its snapped place, even on a screen that is off.
  With the above one setting,
  `[Positions] KeepOnScreen`, or the GUI's *Keep windows on screens that
  are on*.
- **Java windows never larger than their screen.** A Java window (AWT/Swing
  or JavaFX - ChAS, IGV) that is wider or taller than the work area of its
  screen can stop being drawn: it is open, focused and on the taskbar, and
  nothing of it shows. Such a window is shrunk to the work area and moved
  inside it - any time, not only when it opens, but never while you drag it,
  and at most three times a minute, so an app that insists wins.
  `[Positions] FitJavaWindows=0` turns it off.

## The window menu

Hold **CapsLock** (configurable) and right-click anywhere in a window:

| Item | Does |
| --- | --- |
| **Save window position…** / **Edit rule…** | one dialog, see below |
| Move to saved position | puts the window where its identity's position is |
| Forget saved position | removes it for the current monitor setup |
| Move to desktop ▸ / Move and follow ▸ | the desktops, current one disabled |
| ☐ Show on all desktops | pins the window (checkable) |
| ☐ Show on the other PC | mirrors the window to the other PC through [Glissando](https://github.com/ibst1/glissando) (ticked while mirrored; again stops it). **Always show on the other PC (rule)…** opens the save/rule dialog with *Show on the other PC* ticked, so every window like it goes over. On a mirror shown here: **Close this mirror**. Only while Glissando runs |

The save item's dialog settles what the position applies to. For a window
that matches no rule: *all windows of this program*, or *windows with … in
the title* — a new rule, with the stable part of the title suggested
(`Report View - 2026-09-04_run17.pdf` → `Report View`). The title
option combines with the program: *only Viewer.exe windows* (ticked by
default) makes the rule `/exe:Viewer.exe Settings` — Viewer windows called
Settings, nothing else; untick it for a title that should match in every
program. Programs marked rules-only get the title option alone. With the
Desktops module on,
the dialog also has a **Desktop** row (with *follow*): the rule's windows are
moved there from now on; picking a desktop for "all windows of the program"
creates a program rule so the decision shows up in the list. For a window
that already matches an active rule, the item reads **Edit rule…** and the
dialog shows the rule's text, regex flag, Active tick and desktop, plus
whether to save this window's current position under it (ticked).

The modifier is read as **physical key state** and never registered as a
hotkey prefix, so it can be a key another script already owns. The menu is
shown per-monitor DPI aware for as long as it is up.

## Hotkeys

Position hotkeys are complete AutoHotkey hotkeys (`>^d` = right Ctrl+D,
`^!d`, `#F10`); a config file from before 2.3 has bare keys, which are
combined with the menu modifier once on start. Desktop
hotkeys follow one principle — *Ctrl = switch, Alt = move the window,
Ctrl+Alt = move and follow*. All are configurable in the GUI.

| Hotkey | Action |
| --- | --- |
| CapsLock + D | open the DalSegno window |
| CapsLock + S | save the active window's position |
| CapsLock + A | save all open windows' positions |
| CapsLock + Backspace | forget the active window's saved position |
| CapsLock + Home | move every open window to its saved position |
| CapsLock + F10 | toggle automatic moving |
| CapsLock + F5 | restart the script |
| Win+Ctrl+←/→ | switch desktop (native Windows) |
| Win+Alt+←/→ | move the active window to the previous/next desktop |
| Win+Ctrl+Alt+←/→ | move the window and follow it |
| Win+Ctrl+1–9 / Win+Alt+1–9 / Win+Ctrl+Alt+1–9 | switch to / move to / move and follow to desktop N |
| Win+Alt+↓ | the window menu for the active window (Alt+Tab friendly) |

Mouse: scroll the wheel over the taskbar to switch desktop; left-click the
numbered tray icon or the taskbar name label for a desktop picker, whose
checked entry renames the desktop you are on; right-click
the label for the GUI; two optional tray arrow icons switch one step.

## GUI

Left-click the tray icon opens the desktop picker when Desktops is on;
*Open DalSegno…* in the tray menu or CapsLock + D opens the GUI. Three tabs:

- **Windows** — two sections, each foldable by its header.
  *Windows with rules* is what DalSegno acts on in the selected monitor
  setup: one row per rule (with its position, or *no position yet*) plus
  program rows - *all X windows* - that have a saved position; every row
  says how many open windows it applies to right now. Every rule that
  applies on the setup's computer is listed, dimmed where it has neither a
  desktop nor a position yet (it moves nothing there, but its windows are
  still its own: saving one puts the position under the rule). Rules for
  other computers stay out of the list; the status bar counts them. A rule
  just created from the list stays in view until another setup is picked.
  A position saved from a maximized window carries a *maximized* badge next
  to its height: the numbers are the rectangle it restores to, which decides
  the monitor, and a new window is maximized there. When a program has
  several rows (main window, dialogs, helper windows) each carries its
  window class, which is what tells them apart. A program row has the same
  Active tick and Desktop choice as a rule: using either turns it into a
  rule for the program and window class (`/exe:… /class:…`), positions
  included. Text, regex flag, program and desktop are edited right in the
  row and saved when you leave the field; **Active** switches a row off
  without deleting it; ▲▼ reorder rules (the first match wins; program rows
  come after every rule). Every row has *Move now*, *Forget* (the position
  in the selected setup; the row stays) and *Remove* (the row everywhere:
  a rule with its positions in every setup, a program row with its
  positions in every setup), disabled where they cannot apply; the tick
  boxes feed *Remove selected*. *+ Add rule* adds a row.
  *Windows without rules* is the here and now: every open window no row
  above covers, with its program, title, desktop (pick another to move it)
  and where it is right now; *Make a rule…* opens the window menu's dialog
  for it. The filter box in the toolbar narrows both sections (Esc clears).
- **Desktops** — the desktop hotkeys and digit prefixes, taskbar label, wheel,
  arrow icons. Hidden when the module is off.
- **Settings** — modules on/off; the window menu (modifier, button, whole
  window, excluded programs); positions behaviour (move new windows,
  autosave, modifier-only, toasts); which windows get positions (rules only,
  rules-only programs, ignore lists); position hotkeys; language; the files.

## Rules

```ini
[Rules]
; alias = [/exe:<program>] [/class:<window class>] [/computer:<name,name>] [/desktop:<n>] [/follow] [/mirror] [/off] <text or re:regex>
preview         = Preview
report          = /exe:Viewer.exe /mirror Report
history         = /exe:msedge.exe CustomerHistoryPopup
expanto         = /desktop:5 re:^Expanto$
spotify         = /exe:spotify.exe /desktop:2 /follow
notepad         = /exe:Notepad.exe /class:Notepad /desktop:3
office          = /exe:Viewer.exe /computer:DESK-01,DESK-02 Report
old             = /desktop:2 /off re:^Something$
```

- The text is matched anywhere in the title; `re:` makes it a regular
  expression (PCRE, case-sensitive — prefix `(?i)` for case-insensitive;
  AutoHotkey's `\w` is ASCII-only). It may be empty when `/exe:` is given.
- `/exe:` matches the program name, case-insensitive; `re:` for a regex.
- `/class:` narrows the rule to one window class (quote it when it has
  spaces). This is what a program row in the list becomes when it is given
  a desktop or switched off: a rule for exactly the windows the row stood
  for, with its positions.
- `/computer:` limits the rule to those computers (names as Windows reports
  them, comma-separated, case-insensitive). The config lives per machine now
  (in `%AppData%DalSegno`), so this is rarely needed; a rule without it
  applies to every window on the machine whose config holds it. It stays for
  a config you still keep in a synced folder by hand.
- `/desktop:<n>` moves matching windows there when they appear or their
  title changes into matching; `/follow` switches along. `/desktop:all`
  shows them on every desktop instead (Windows' "Show this window on all
  desktops").
- `/mirror` (written `/mirror:<computer>` by the dialog and the list: from
  that computer only, as the rules are shared with the other PC) shows
  matching windows on the other PC through
  [Glissando](https://github.com/ibst1/glissando) when they appear or their
  title changes into matching: DalSegno sends Glissando's `GLISSANDO_CMD`
  message, the window is mirrored (and hidden here, by Glissando's setting).
  Nothing happens when Glissando is not running or the other PC is not
  linked; windows open when DalSegno starts are left alone. On the other PC
  the mirror is a window `<title> - Glissando mirror` of `Glissando.exe`
  that carries its identity from here (see *Glissando* below): the DalSegno
  there files it under `mirror:rule:<alias>`, so a CapsLock drag of the
  mirror saves its position there without a rule of its own. A rule there
  that matches the mirror's title still wins. A mirror dragged over the edge from the other PC is
  left alone while it follows the pointer and stays where it is dropped.
- `/off` keeps the rule but switches it off.
- The alias is the rule's key: its saved positions are stored under
  `rule:<alias>` in the positions file. It is generated from the text when a
  rule is created (`Report View` → `reportview`) and never shown in the
  GUI — a rule is known by its text and program. Only when editing the
  config by hand does it matter; keep it when you change a rule's text, or
  the rule loses its positions. **Order matters** — the first matching rule
  wins.

## Glissando

[Glissando](https://github.com/ibst1/glissando) links two PCs (one keyboard
and mouse, windows mirrored between them). DalSegno owns the window menu and
the rules; Glissando owns the link. Everything here is in
`src/glissando.ahk` and does nothing while Glissando is not running.

- **Window menu**: *Show on the other PC* and *Close this mirror* (above).
- **Mirror identities**: when a window is mirrored (by the menu, a `/mirror`
  rule or Glissando's own tray and Win+Alt+M), Glissando asks this DalSegno
  for the window's identity (`rule:<alias>` or `<program>|<class>`) and
  carries it over; the mirror's window gets it as the property
  `DalSegno.Identity`, and the DalSegno there gives the mirror the identity
  `mirror:<identity>` - a position of its own, per monitor setup, like any
  window.
- **Shared rules**: the `[Rules]` section travels between the PCs whenever
  it is edited and whenever the PCs link. `[Sync] RulesStamp` (UTC) is the
  time of the last edit by hand; the newer table replaces the older one
  whole. The very first exchange merges the two tables instead, tying every
  rule to the computer it came from (`/computer:`), so behaviour on each PC
  is unchanged until you untick *Only on this computer* for a rule. A rule
  both PCs had alike stays shared; one alias with different contents keeps
  this PC's version under the alias and the other's under
  `<alias>-<computer>`. Rules the other PC has a position for
  (`[Sync] PeerPositioned`) are never pruned. Positions are never shared:
  each PC saves its own.

## Files

| File | Purpose |
| --- | --- |
| `DalSegno.ahk` | the entry script (AutoHotkey v2) |
| `src/core.ahk`, `src/positions.ahk`, `src/desktops.ahk`, `src/gui.ahk` | the core and the modules |
| `src/glissando.ahk` | the Glissando link: menu items, mirror identities, shared rules |
| `%AppData%\DalSegno\DalSegno config.ini` | settings and rules, per machine (UTF-16, created with defaults on first run; moved here from the script folder on first run of 2.1) |
| `%AppData%\DalSegno\DalSegno positions.ini` | saved positions, per machine (UTF-16) |
| `DalSegnoArrow.ahk` | the tray arrow helper |
| `DalSegnoProbe.ahk` | helper process: asks UI Automation what sits on the taskbar, for the desktop label |
| `DalSegnoPower.ahk` | helper process: asks the screens over DDC/CI whether they are on (`/debug` logs every poll) |
| `%LOCALAPPDATA%\DalSegno\state.ini` | screens found off, the primary screen to restore, the windows to move back |
| `ui/` | the WebView2 GUI |
| `lib/`, `ComVar.ahk`, `Promise.ahk` | WebView2 + JSON libraries |
| `icons/`, `app.ico` | tray icons: the desktop numbers, the arrows, the segno |
| `VirtualDesktopAccessor.dll`, `23H2\VirtualDesktopAccessor.dll` | not in the repository — see Requirements |

The config file can be edited by hand (then *Reload settings* in the tray
menu) or from the GUI. Edits from the GUI rewrite the sections they touch,
dropping comments inside them.

```ini
[Modules]      Positions=1  Desktops=1
[Menu]         Modifier=CapsLock  Button=RButton  Enabled=1  WholeWindow=1  Exclude=
[Positions]    MoveWindows=1  AutoSave=1  AutoSaveModifierOnly=1  Notify=1  RulesOnly=0
               KeepOnScreen=1  FitJavaWindows=1
[Desktops]     NameInTray=1  Wheel=1  ArrowIcons=0
[Hotkeys]      OpenUi=d … Reload=F5, MoveNext=!#Right … ShowName=
[Rules]        see above
[RulesOnlyExe] 1=msedge.exe          ; managed only through rules
[IgnoreExe]    1=mstsc.exe           ; never touched
[IgnoreTitles] 1=Bildfönster         ; never touched
[General]      Language=sv
[Sync]         RulesStamp=  PeerPositioned=   ; written by DalSegno (shared rules)
```

## IPC

Other scripts control the desktops by posting the registered window message
`DESKPILOT_CMD` (or `DALSEGNO_CMD`, the same interface) to the script's
hidden main window:

| wParam | Action |
|---|---|
| 1 | Switch to desktop `lParam` |
| 2 | Move the active window to desktop `lParam` |
| 3 | Move and follow to desktop `lParam` |
| 4 | Show the name OSD |
| 5 | Reload the settings |
| 6 / 7 | Next / previous desktop |
| 8 | Open the GUI |
| 9 | Open the save/rule dialog for window `lParam` |
| 10 | Query window `lParam` (SendMessage): 1 = manageable, +2 = saved position, +4 = matches a rule |
| 11 | Open the rename prompt for desktop `lParam` (1-based) |
| 12 | Identity of window `lParam` (SendMessage): a global atom holding `rule:<alias>` or `<program>\|<class>`, 0 for none (Glissando) |
| 13 | Hand Glissando the rules now (WM_COPYDATA; Glissando sends it when the PCs link) |
| 100 | Ping — writes `ping.txt` next to the script (test hook) |

## Requirements

- Windows 11 (developed on build 22631 / 23H2 and used on 24H2).
- [AutoHotkey v2](https://www.autohotkey.com/) — the Microsoft Store edition
  works on locked-down machines.
- [VirtualDesktopAccessor.dll](https://github.com/Ciantic/VirtualDesktopAccessor)
  by Jarkko Pöyry (Ciantic), MIT — required for *moving windows between
  desktops* and for *renaming* them. The dll is built against one Windows
  feature update's internal interfaces, so two builds go next to
  `DalSegno.ahk` and the running Windows build picks one:
  - `VirtualDesktopAccessor.dll` for 24H2 and later:
    **<https://github.com/Ciantic/VirtualDesktopAccessor/releases/latest/download/VirtualDesktopAccessor.dll>**
  - `23H2\VirtualDesktopAccessor.dll` for 23H2 (build 22631): the 2024-01-25
    release, in a `23H2` folder next to the script (same file name, so the
    module name the calls use is the same):
    **<https://github.com/Ciantic/VirtualDesktopAccessor/releases/download/2024-01-25-windows11/VirtualDesktopAccessor.dll>**

  With the wrong build, moving and switching still work but renaming fails.
  Without any dll everything else works; desktop switching falls back to
  sending `Ctrl+Win+arrow`.
- WebView2 runtime (preinstalled on Windows 10/11) — only for the GUI.

## Installation

**Portable zip:** download `DalSegno-x.y.z.zip` from Releases and extract it
anywhere; run `DalSegno.exe` (the unmodified official AutoHotkey v2
interpreter, renamed — it loads `DalSegno.ahk` beside it, so all application
code ships as readable text). The dll is bundled.

**Script:** clone the repository, put the dll next to `DalSegno.ahk`, run it.

Either way: *Start with Windows* in the tray menu creates the startup
shortcut. `/selftest` writes the parsed state to `selftest.txt` and exits;
`/show` shows the OSD at startup.

## Notes

- The WebView2 profile lives in `%LOCALAPPDATA%\DalSegno\WebView2`; the
  error log in `%LOCALAPPDATA%\DalSegno\error.log` (per machine, outside the
  synced folder).
- Desktops beyond 9 get a generic tray icon and no digit hotkeys.
- No named window layouts ("work", "home") to save and pick by hand: the
  positions are already kept per monitor setup and come back on their own
  when you dock. If you want such snapshots anyway — a set of apps opened
  and arranged with one click — see
  [PowerToys Workspaces](https://learn.microsoft.com/windows/powertoys/workspaces).
- `%LOCALAPPDATA%` is virtualized for the Store edition of AutoHotkey: the
  files said to be there are under
  `%LOCALAPPDATA%\Packages\...AutoHotkeyv2StoreEdition...\LocalCache\Local\DalSegno`.

## License

MIT — see [LICENSE](LICENSE). Third-party components: [THIRD-PARTY.txt](THIRD-PARTY.txt).
