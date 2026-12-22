# Changelog

## 2.2.7

**Fixed**
- Windows Calculator: with Num Lock off, the numpad keys now type into Calculator instead of running their buttons. The Misclick Guard now also counts any app with a button for every digit 0 to 9 (calculators, dial pads) as a place you type numbers, even though it has no text box.
- Store apps (Calculator, Photos, Settings and others) now show under their own name in the **Apps** list's app picker and in **Report**, so you can add them to the Always type list. Before, they were hidden behind the Windows frame that hosts them (ApplicationFrameHost.exe).
- Numpad keys with no button set up (like 0 or 3 on a fresh setup) now also type their numbers in a text box when the Misclick Guard is on, for example when renaming a file or folder in Explorer. Before, they did their Num Lock off job (Insert, Page Down...) there. Outside a text box they still do that job.

## 2.2.6

**New**
- **Misclick Guard** (on by default): when the text cursor is in something you type into (a text box, a document, a browser field, a spreadsheet cell), the numpad keys type their numbers instead of running their buttons, even with Num Lock off. Turn it off at the top of the Numpad Dashboard tab. It works the same in every app, including WhatsApp and other apps built on web views: a web page or chat list with no text box selected still runs the buttons. In Revit, the whole Project Browser counts as a text box (Revit hides where the cursor is inside it); the drawing area runs the buttons.
- **Always type in**: next to the Misclick Guard switch, the **Apps** button keeps a list of apps where the numpad always types numbers and never runs a button, even with the guard off.
- **Report a wrong guess**: the **Report** button next to the switch lists your last numpad presses (time, app, and whether it typed or ran the button). Pick the one it got wrong and a GitHub issue opens, filled in with what the guard saw (no window titles or typed text), for you to check and send. When it ran a button where you were typing, it can also add that app to the Always type list.

**Changed**
- The numpad buttons are now called the **Numpad Dashboard** (Settings tab, Shortcuts page and the Num Lock notice).
- Every on / off option is now a pill-shaped toggle switch instead of a tick box, like the Frosted glass switch: in Settings (section switches, Fast scroll, Side scroll, Start with Windows, updates, notifications, the numpad options and the step editor), the install window and the small "still running in the tray" note.
- Updating no longer lags the PC. When you press **Update**, HK-Master closes itself first, so its keyboard and mouse hooks are gone, and a small window downloads the new version with a progress bar and a **Cancel** button. When it's done, the new version starts by itself.
- The download uses Windows' own curl first, then Windows' Internet settings (a proxy set there), and gives up within about half a minute when the network can't reach GitHub, then asks you to download it yourself. If it fails or you cancel, your current version starts again. No more chain of error boxes.
- If the download fails, the reason (curl's error code, whether the file arrived, or whether something such as an antivirus removed it) is written to `error-log.txt` in the settings folder.
- These changes take effect from the next update after 2.2.6, because the version you already have does the update to 2.2.6.
- The tray icon's tooltip shows the version (like "HK-Master 2.2.6").
- A quick numpad press could sometimes run its button and lose the first digit; fixed.
- Fixed an occasional "This global variable has not been assigned a value [LAYERED]" error right after HK-Master started (a window message arrived before the app was ready for it).

## 2.2.5

**New**
- Numpad buttons, like a Stream Deck: turn **Num Lock off** and every numpad key (0 to 9, the dot, and / * - + Enter) can be a button you set up yourself. With Num Lock on, the numpad types numbers as always, and a key you leave empty keeps its normal job.
- A button runs a list of steps from top to bottom. There are 12 kinds: open websites (in the default browser, Chrome, Edge or Firefox, optionally all in a new window), open an app, file or folder (minimised, maximised, as administrator; if it is already open, bring it to the front or open another), close an app, file or folder, press a shortcut, type text (with {date}, {time} and {clipboard}), media and volume (including the microphone mute and deafen), play a sound with its own volume, say something out loud, window actions (switch to an app, minimise, maximise, keep on top, move to the next screen, close), system actions (lock, sleep, snip, show the desktop, a Windows Settings page, empty the Recycle Bin), run a command in Command Prompt or PowerShell, wait, and HK-Master's own actions.
- Each key has a **tap** list and a **hold** list (hold time adjustable), and can be a **toggle** that runs a second list on every second press. Esc, or the same key again, stops a list that is still waiting.
- New **Numpad** tab in Settings with a drawn numpad: keys light up and sink a little under the mouse and press down when clicked; clicking one (or pressing that real key while the tab is in front) opens it in the editor, with its name, colour, icon and steps. **Test** runs it at once; **Copy to...** copies it to another key.
- **Close an app, file or folder** is a step of its own: it closes that app's windows, that folder's Explorer window or tab, or the window with that file. Put it on a toggle key's second press to open with one press and close with the next.
- Every step that opens something (an app, file or folder, websites, Switch to an app, a Windows Settings page, HK-Master settings) can close it again by itself: choose "Pressing the key again" (a press closes it if it's open, else opens it) or "Holding the key". The key's Second tap or When held list is then greyed out, since that press is taken. Websites then open in a window of their own, so that window can be closed.
- **Volume up / down** steps can keep going while the key is held (on by default; the key's hold list is then not used).
- A small notice names the button that ran, and another says "Numpad: buttons" or "Numpad: numbers" when Num Lock is pressed (both can be turned off). Num Lock can also be set to numbers or buttons every time the app starts. Volume, media and microphone keys show no second notice (Windows or the app already shows one).
- When Num Lock switches, the keyboard's lights do a quick wave: all off, then on one by one, left to right when the buttons turn on and right to left when they turn off, then back to how they were. It only changes the lights, never the locks (can be turned off).
- The first time it runs, the numpad starts with a few examples to change or clear: media on 7 8 9 and 4 5 6, and Settings on /. The Shortcuts page shows the numpad buttons that are set up as a small numpad (Media Control moves to the top of the left column, square keys like the Numpad page): each key with what a press and a hold do; resting the mouse on a key whose text is cut short (or that has several steps) shows all of it.

**Changed**
- Open and Close recognise a folder that is already open however its path is written: a mapped drive (S:\...) and its network share (\\server\share\...) count as the same folder, and so do short forms like %TEMP%.
- Close (and closing again from an Open step) closes every copy: separate windows and Explorer tabs of the same folder all close, and other tabs in that window are left alone. It never closes an app's own "Save changes?" box.
- Fixed an occasional "The control is destroyed" error when a notice was fading out just as a new one appeared.
- Drop-down menus are as wide as their longest item, so no words are cut off.
- The microphone, deafen and numpad notices now match the app: frosted glass when glass is on (the theme's own colours otherwise), the icon on an accent tile, a bit bigger, as wide as the words, and a quick fade in and out. They sit a little higher so they never cover Windows' own volume pop-up, and pressing again quickly changes the words in place instead of making the notice flicker.

## 2.2.4

**New**
- Deafen the call, like Discord: **Ctrl + Shift + Caps Lock** (changeable) mutes the sound of the app you are in a call with, and only that app, so you can still play a voice note in another app, and mutes the microphone. Press it again (or the mic shortcut) to undo. The microphone is muted with Windows' own mute, because Teams answers a muted app microphone by turning on its own Mute button and keeping it on. It works with any app: one that is using the microphone and playing sound at the same time counts as the call. With no call, a notice says "No call found". While deafened, the tray icon becomes big red headphones with a small mouse in the corner.
- Microphone (Settings > Hotkeys): a new "What it mutes" choice. "All microphones" works as before; "Only the call" mutes just the call app's microphone (with no call, every microphone).
- While the microphone is off, the tray icon is now a big red microphone with a small mouse in the corner. While muted or deafened, Windows 11 shows the icon on the taskbar even if it is normally hidden behind the ^ arrow; afterwards it goes back.
- When a call ends while it is deafened or muted, its sound and microphone come back on by themselves (Windows would otherwise keep that app muted next time).

**Changed**
- A shortcut that is part of a longer one (Ctrl + Caps Lock inside Ctrl + Shift + Caps Lock) now fires when you let go, so the longer one can still be pressed.
- Settings window: a little taller (746 px), laid out on an even grid. The Hotkeys page has three bands (Caps Lock / Start key beside Media Control; Microphone with mute on the left and deafen on the right; Side buttons), and the General page's sections are spread out evenly.
- Settings pages renamed: "Keyboard & mouse" is now **Hotkeys**, and "Fast scroll" is now **Scrolling** (it has side scroll too).

## 2.2.3

**New**
- Microphone on / off (Settings > Keyboard & mouse): one shortcut, **Ctrl + Caps Lock** by default, mutes every microphone in Windows at once, whatever app is using it, and unmutes them again. It is the same mute as in Windows' Sound settings, so it works in Teams, Zoom, Discord, the browser and the rest. A small Windows 11 style notice with the microphone icon shows "Microphone off / on". The shortcut can be changed (for example to Caps Lock + Space) or switched off.
- While the microphone is off, the tray icon shows a small red microphone in place of the gear (also when it was muted in Windows' Sound settings).

**Changed**
- The "Mouse & keys" settings page is now called "Keyboard & mouse".
- Side scroll (Ctrl + Shift + wheel) moved to the Fast scroll page.
- Keyboard shortcuts work in any order: Caps Lock + Ctrl is the same as Ctrl + Caps Lock, and so on for the microphone, Shift + Caps Lock and Ctrl + Alt + H. (The Start key ones already did.)

**Fixed**
- Recording a shortcut now picks up Ctrl, Shift and Caps Lock, in any order (the app's own shortcuts, and the Shift + Caps Lock option, caught them first).
- Closing the settings window while a shortcut was being recorded showed an error ("The control is destroyed").

## 2.2.2

**New**
- Start key (Mouse & keys): **Shift + Win** switches the left Win key off and on again, for games or to stop the Start menu popping up. While it is off, **Caps Lock + Win** works as a normal Win press for that one time. Either order works (Win + Shift, Win + Caps Lock too). Both keys can be changed (Shift, Ctrl, Alt or Caps Lock), and the whole thing can be switched off. The Win key is on every time the app starts.

## 2.2.1

**New**
- Media Control: more keys to hold, now Left Alt, Left Ctrl, Insert and Pause as well as Caps Lock, Right Alt, Right Ctrl, the Menu key and Scroll Lock. Alt and Ctrl keep working as usual (Alt + Tab, Ctrl + C...); only their combinations with the mouse buttons you set are taken.

**Changed**
- Mouse & keys: the Media Control boxes now reach the right edge of the page and move with it when the window is made wider, with a thin line joining each label to its box (shown only once the window is wider than its original size). Their menus open below the box instead of beside it.
- Shortcuts and General: when the window is made wider, the right-hand column moves to the right edge.
- Fast scroll: the speed sliders fill the row, with the numbers and Reset at the right edge. When the window is made wider, the sliders and the Excluded apps list get longer, while the list's buttons and notes keep their size at the right edge.

## 2.2.0

**New**
- Accent colour (Settings > General > Look, next to Frosted glass): a colour button opens a swatch picker with 33 colours (11 hues in light, normal and deep), Windows' own accent colour, or any colour from Windows' colour dialog. The one colour is used for the tabs, buttons, switches, check boxes, sliders and the chosen theme card, in every look. Check boxes are now rounded, in the same style as the switches.

**Fixed**
- Windows 10: light frosted glass was almost clear, so text was hard to read and had light edges around the letters. It is now a frosted light grey, like on Windows 11.

## 2.1.9

**New**
- Frosted glass for the light look too (Settings > General > Look). Text, check boxes and sliders sit right on the glass; text boxes and lists are solid white.

**Improvements**
- The update check now runs twice a day, at 9 AM and 9 PM. If the PC was off, asleep or hibernating at that time, it checks once soon after it's back on, however many times it missed. If you're offline it doesn't keep retrying; it waits for the next 9 AM or 9 PM. (Before, it only checked at most once a day, which a PC that sleeps instead of shutting down could miss for days.)

**Fixed**
- With frosted glass on, the window no longer turns see-through for a moment when you minimize it.

## 2.1.8

**New**
- Frosted glass for the dark look, on by default: a tinted, blurred see-through background with soft panels and outlined buttons. Turn it off with the switch under the theme cards (Settings > General > Look).
- Our own title bar on the settings window and the app's message boxes, in the same style as the rest (drag, double-click to maximise, snap and resize still work).
- "Release notes" opens the notes right in the app, over the settings window (Close or Esc).
- "GitHub repo" button (Settings > General > Updates) opens the project page.

**Improvements**
- Buttons, cards and the mouse picture have smooth see-through corners; lists and text boxes have rounded corners and our own thin rounded scroll bars in the theme colours; the Caps Lock "Hold" choice is a drop-down drawn like the other buttons; sliders are a thin line like the separators, without tick marks.
- Drop-down and key menus are our own rounded menus in the app's colours, opening to the side; the slider number boxes are pills; the wheel over our scroll bars scrolls; Mouse & keys has a new layout (Caps Lock, Side scroll and Media Control on top, Side buttons below a line); the Side scroll switch moved there from Fast scroll. Each section's switch sits beside its header, and switching it off greys the section out.

**Fixes**
- Sideways scroll works again where 2.1.7 broke it: classic lists and text boxes get their own scroll-bar steps, other apps get real sideways-wheel input, and over Remote Desktop the other PC gets real sideways-wheel input.
- Adding Ctrl while Shift is still held from a fast scroll now scrolls sideways (it zoomed before), and stops the glide.

**Coming soon**
- Frosted glass for the light look.

## 2.1.7

**Improvements**
- Sideways scroll (Ctrl + Shift + wheel) now sends real sideways-wheel input, so it works in every app that can scroll sideways.

## 2.1.6

**Improvements**
- "What's New" in the update window shows the release notes right there (the window grows) instead of opening GitHub.
- Slider number boxes: typing a number above the maximum (like 2500, or 1111111) sets the maximum half a second after you stop typing.
- An unexpected error is shown once, saved to `error-log.txt` in the settings folder, and can be reported on GitHub in one click. It no longer opens a new error box over and over.

**Fixes**
- Windows 10: message windows had a thick white rim around them, and the title bar stayed light in the dark theme on older Windows 10.
- The slider track left stripes behind when the slider moved.

## 2.1.5

**Improvements**
- Fast scroll speeds: each slider has a number box to type a value, and a **Reset** button restores the default speeds (#4).

**Fixes**
- Lists in the light theme were missing the line at the end of the last column that the dark theme shows (#4).
- The slider track is drawn in the theme colours (accent up to the thumb), so it is clear in the light theme too.

## 2.1.4

**Improvements**
- Switching between light and dark now fades smoothly, like dimming a light.
- "Check now" says you're offline within seconds instead of waiting 20.
- Installing over an existing copy asks **Update / Re-install / Downgrade, Uninstall, Cancel** (and warns when the exe is older) and keeps your "Start with Windows" choice.
- The Desktop / Start menu shortcuts question is asked only once (with "Don't ask again"), never on updates.

**Fixes**
- Sliders kept the old theme's background after switching themes.
- A message that was open during a theme switch kept a mix of both themes.
- The frame around the chosen theme card was thicker on some sides.

## 2.1.3

**Improvements**
- Fast scroll now works in Foxit PDF.
- Apps that ignore smooth scrolling are found automatically and switched to real wheel scrolling.
- **Report a problem...** in *General › Help* and the tray menu: it tries the usual fixes first, then opens a ready-filled bug report on GitHub.

## 2.1.2

**New look for themes** 🎨
Pick **Auto**, **Light** or **Dark** from three picture cards in *General*. The window switches instantly, without closing.

**Improvements**
- When a new version is found: **Update**, **What's New**, **Not Now** or **Skip Version**, plus a switch for automatic checks.
- Messages from the app now match its look (theme colours, rounded corners).
- *General › Updates* shows the version and when it last checked.
- *General › Notifications*: turn the "still running in the tray" message back on.
- Fast-scroll settings: Shift + scroll makes a slider glide. Slider handles are rounded pills, white on hover in dark mode.
- Dark mode lists show a single line between columns.

**Fixes**
- Closing the settings window while something was still gliding showed an error.

## 2.1.1

**New: automatic updates** 🔄
HK-Master now checks GitHub once a day and offers to update itself in one click. You can also check by hand in *General › Updates* or from the tray menu.

**Improvements**
- **Apply** saves without closing the settings window. **Close** turns into **Cancel** when you have unsaved changes.
- Caps Lock options are separate: the *Shift + Caps Lock* guard and *Media Control*, with a choice of hold key (Caps Lock, Right Alt, Right Ctrl, Menu key, Scroll Lock).
- Fast scroll support for WhatsApp desktop and other new-style (WinUI 3) apps.
- Shift + scroll over a settings slider moves it the right way.
- Fast-scroll sliders move in steps of 5 when you scroll over them.
- Lists show lines between their columns.
- Shortcuts guide: icons and text sit on one line, and there's a new "General" group.
- The tray menu says "Restart app" instead of "Reload".
- Removed the old Revit 2022 "pk" shortcut.

**Download:** HK-Master.exe below. If you have 2.1.0, download this one by hand once. From now on, updates are automatic.

## 2.1.0

First public release.
