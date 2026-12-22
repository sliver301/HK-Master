; =============================================================================
;  HK-Master  -  AutoHotkey v2
;  Settings window: Ctrl+Alt+H, or double-click the tray icon.
;  All edits are saved to %APPDATA%\HK Master\HK-Master.ini.
;  The compiled exe, run from anywhere else, offers to install itself into %APPDATA%\HK Master.
; =============================================================================
#Requires AutoHotkey v2.0
; Icons for the compiled exe: the app icon, plus the tray icons embedded as resources 300/301
; (302/303: a big red microphone, while the microphone is off; 304/305: red headphones, while a
; call is deafened; both with a small mouse in the corner).
;@Ahk2Exe-SetName HK-Master
;@Ahk2Exe-SetDescription HK-Master
;@Ahk2Exe-SetVersion 2.2.7
;@Ahk2Exe-ExeName HK-Master
;@Ahk2Exe-SetMainIcon icons\app.ico
;@Ahk2Exe-AddResource icons\tray-white.ico, 300
;@Ahk2Exe-AddResource icons\tray-black.ico, 301
;@Ahk2Exe-AddResource icons\tray-white-mic.ico, 302
;@Ahk2Exe-AddResource icons\tray-black-mic.ico, 303
;@Ahk2Exe-AddResource icons\tray-white-deaf.ico, 304
;@Ahk2Exe-AddResource icons\tray-black-deaf.ico, 305
; The release notes, shown in the app (Settings > General > Release notes).
;@Ahk2Exe-AddResource CHANGELOG.md, CHANGELOG
#SingleInstance Force
SendMode "Input"
SetWorkingDir A_ScriptDir
; Wheel hotkeys fire very fast (free-spin wheels); turn off AHK's "too many hotkeys" warning.
A_HotkeyInterval := 0
A_MaxHotkeysPerInterval := 99000000

; Settings (and the installed exe) live in the user's AppData, so nothing needs admin rights.
; Settings from the old names (KS-Master, My Collective HotKeys) are copied over once.
global APP_NAME := "HK-Master"
global INSTALL_DIR := A_AppData "\HK Master"
global INSTALL_EXE := INSTALL_DIR "\HK-Master.exe"
global DATA_DIR := INSTALL_DIR
global INI := DATA_DIR "\HK-Master.ini"
global RUN_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Run"
global UNINSTALL_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\" APP_NAME
global APP_VERSION := "2.2.7"                 ; keep equal to ;@Ahk2Exe-SetVersion and the GitHub release tag
; Updates come from the GitHub releases of the public repo (the release needs an attached HK-Master*.exe).
global REPO_URL := "https://github.com/sliver301/HK-Master"
global RELEASES_URL := "https://github.com/sliver301/HK-Master/releases/latest"
global UPDATE_API := "https://api.github.com/repos/sliver301/HK-Master/releases/latest"
global UPD_BUSY := false
global UPD_TRIED := ""                         ; the 9:00 / 21:00 time the last automatic check was made for
global UPD_WAKE := 0                           ; A_TickCount when the PC last woke from sleep / hibernation
OnMessage(0x218, PowerWake)                    ; WM_POWERBROADCAST: the PC woke up -> check if a check was missed
global SLGLIDE := {h: 0, v: 0.0, pos: 0.0}  ; settings slider glide (SliderGlide)
global UPD_LABEL := 0                          ; the "Version / last checked" text in Settings
; Second step of an update: the new exe (downloaded to Temp) was started as
;   new.exe /update "<path of the old exe>"
; It waits until the old one has exited, copies itself over it, starts it and quits.
if A_IsCompiled && A_Args.Length >= 2 && A_Args[1] = "/update" {
    ok := false
    Loop 50 {                                  ; up to 10 s for the old copy to close
        try {
            FileCopy(A_ScriptFullPath, A_Args[2], 1)
            ok := true
            break
        }
        Sleep 200
    }
    if ok
        Run('"' A_Args[2] '" /updated')
    else
        MsgBox("Could not update " A_Args[2] ".`nPlease download it again from GitHub.", "HK-Master", "Icon!")
    ExitApp
}
; Update helper: the running copy, when the user presses Update, copies itself to Temp, starts
; that copy as
;   helper.exe /download "<url>" "<version>" "<exe to replace>" <expected size> <old pid>
; and quits at once. So the old copy's keyboard and mouse hooks are gone before anything is
; downloaded (a busy download used to stall them and lag the whole PC, scrolling most of all).
; The helper shows a progress window, downloads, swaps the exe and starts the new version.
if A_IsCompiled && A_Args.Length >= 6 && A_Args[1] = "/download" {
    try Suspend(true)                          ; no hotkeys / hooks in the helper
    try Hotkey("^!h", "Off")
    UpdateHelper(A_Args[2], A_Args[3], A_Args[4], Integer("0" A_Args[5]), Integer("0" A_Args[6]))
    ExitApp
}
global UPDATED := false                        ; just updated: tray only, say so
; Started by Windows at logon (the Run entry adds /startup): stay in the tray, no window.
global STARTUP_MODE := false
for arg in A_Args {
    if arg = "/startup"
        STARTUP_MODE := true
    if arg = "/updated"
        UPDATED := true
}
Loop Files A_Temp "\HK-Master-*.exe"            ; leftover update downloads
    try FileDelete(A_LoopFileFullPath)
; "Uninstall" in Windows Settings > Apps starts the installed exe with /uninstall.
if A_IsCompiled && A_Args.Length && A_Args[1] = "/uninstall" {
    UninstallApp(true)
    ExitApp
}
DirCreate(DATA_DIR)
OnError(AppError)
if !FileExist(INI) {
    for old in [A_AppData "\KS Master\KS-Master.ini", A_AppData "\My Collective HotKeys\My Collective HotKeys.ini"
              , A_ScriptDir "\My Collective HotKeys.ini"]
        if FileExist(old) {
            try FileCopy(old, INI)
            break
        }
}
try RegDelete(RUN_KEY, "KS-Master")        ; the previous name's startup entry
try {                                       ; an older startup entry without /startup would open the window at logon
    startVal := RegRead(RUN_KEY, APP_NAME)
    if startVal != "" && !InStr(startVal, "/startup")
        RegWrite(startVal " /startup", "REG_SZ", RUN_KEY, APP_NAME)
}
global cfg := LoadConfig()
global fs := {v: 0, acc: 0, last: 0, running: false, t0: 0, gen: 0, lastFwd: 0, real: false, probe: 0}   ; fast-scroll state
global FS_LASTUNDER := Map()        ; exe -> window class last fast-scrolled over (for bug reports)
FS_LASTUNDER.CaseSense := false
; Globals the message handlers below read: set before any handler is registered, or a message
; that arrives in between (a window moving at logon) hits an unset variable (UnsetError).
global SCROLLS := Map()             ; our scroll bars (ScrollOverlay): hwnd -> control
global POPUPS := Map()              ; our frameless pop-ups (release notes): hwnd -> 1
global TITLED := Map()              ; windows with our own title bar (TitleBar): hwnd -> {resize, btns, text, icon}
global TB_H := 32                   ; its height (96-dpi units)
global SET_H := 746                 ; the settings window's height (title bar included) its pages are laid out for
global GLASS_WINS := Map()          ; windows that have the frosted-glass backdrop on (hwnd -> 1)
global CHECKS := Map()              ; check boxes we draw ourselves in the accent colour (hwnd -> 1), see CheckDraw
global LAYERED := Map()             ; light glass: controls made layered (hwnd -> 1), see GlassLayer
global APPDLGS := Map()             ; open AppDialog windows (hwnd -> Gui), recoloured on a theme switch
global PICBMP := Map()              ; our drawn pictures (buttons, cards...): control hwnd -> 32-bit bitmap with alpha
global PICFIELD := Map()     ; drawn pictures that sit on a text box's colour, not the window's
OnMessage(0x2B, PicDrawItem)        ; WM_DRAWITEM: paints them. Set before any window opens (install / update box)
OnMessage(0x201, ScrollDown)        ; WM_LBUTTONDOWN on one of them: drag / jump
OnMessage(0x201, LayeredClick)      ; light glass: a click through a label's see-through part still clicks it
OnMessage(0x231, GlassMoveStart)     ; WM_ENTERSIZEMOVE: light glass goes plain while the window is dragged
OnMessage(0x232, GlassMoveEnd)       ; WM_EXITSIZEMOVE: and frosted again when it is let go
OnMessage(0x47, GlassShown)          ; WM_WINDOWPOSCHANGED: light glass labels paint at once when a window opens
OnMessage(0x20A, ScrollWheel)       ; WM_MOUSEWHEEL over one of them: scroll its box
OnMessage(0x83, TitledNcCalc)       ; WM_NCCALCSIZE: no Windows frame on those windows
OnMessage(0x84, TitledHitTest)      ; WM_NCHITTEST: our title bar drags, the edges resize
OnMessage(0x4E, CheckDraw)          ; WM_NOTIFY: NM_CUSTOMDRAW from those check boxes
; Debug (set in the .ini under [General]): Debug=1 writes fastscroll-log.txt,
; DebugHoldMs=2000 pretends Shift is held that long after a glide starts (for testing).
global FS_DEBUG := IniRead(INI, "General", "Debug", 0) = 1
global FS_HOLDMS := NumOr(IniRead(INI, "General", "DebugHoldMs", 0), 0)
global FS_LOGBUF := []
global chordTick := 0                                    ; side-button chord
global sbCur := 0                                        ; side-button keys for the app under the mouse
global KEYBOX_VALUES := Map()                            ; settings window: key box hwnd -> keys
global SettingsGui := 0
global ANCH := Map()          ; settings window: control hwnd -> how it follows a resize
global BTN := Map()          ; hwnd -> button control
global BTN_HOT := 0          ; the button currently highlighted
global SLIDERS := Map()      ; settings window: slider hwnd -> {slider, value text, range}
global SLIDER_OF := Map()    ; a slider's number box and its pill -> the slider hwnd (wheel over them)
global PENDING := 0          ; settings kept while the window is rebuilt for a new theme
global REOPEN := 0           ; page / position / size to restore after that
global BASE_SIG := ""        ; settings window: the saved settings, to tell when something changed
global GUIDE := {hwnd: 0, pos: 0, total: 0, page: 0}     ; settings window: scrollable Shortcuts page
global WIN_OFF := false        ; Start key (left Win) switched off (StartKeyToggle); on again at every start
global MIC_MUTED := false      ; the microphone is off (Windows' mute): the tray icon shows a red microphone
global CHORDS := []            ; shortcuts in any order (ChordAdd): {keys, fn, hks: [[condition, hotkey], ...]}
global CHORD_KEY := ""         ; the key that last fired one of them, until it is let go (no repeats)
global CHORD_WAIT := 0         ; a shortcut waiting for a key to be let go: a longer one may still follow
global CALL_DEAF := ""         ; the app whose call is deafened (its sound and the microphones muted), e.g. "WhatsApp.Root.exe"
global DEAF_MICS := []         ; microphones muted by deafen (device ids), on again after undeafen (DeafMicsBack), kept in the INI
global CALL_MIC := ""          ; the app whose call microphone alone is muted (Microphone: "Only the call")
global CALL_FIX := Map()       ; apps still to unmute (exe -> "0" sound / "1" microphone / "01"), kept in the INI
global EGG := {hwnd: 0, ctrl: 0, p: 0, last: 0, dt: 40, cols: [], drawn: false}   ; the portal easter egg (EggTick)
; Numpad buttons (SetupPad)
global PAD_DOWN := Map()     ; key id -> {held, last} while the key is down
global GUARD_SEEN := []      ; the last 10 dashboard key presses as the Misclick Guard saw them (ReportGuard)
global GUARD_LAST := ""      ; what PadTyping saw on this press: the control type and class of the focus
global PAD_TOG := Map()      ; toggle keys: id -> true when the next tap runs the second list
global PAD_WEBWIN := Map()   ; keys whose websites close again: id -> the browser window they opened
global PAD_RUN := Map()      ; id -> run number of a list with waits still running (pressing again stops it)
global PAD_GEN := 0
global GUIDE_TIPS := Map()   ; Shortcuts page: numpad cell hwnd -> its full text, shown as a tooltip on hover
global PAD_UI := 0           ; the Numpad settings page while it is open: {shown, pick(id), lock()}
; Remote desktop / VM windows: a scroll message sent to them never reaches the remote PC
; (they only forward real input), so Shift + wheel is passed through untouched. Run the
; script on the remote PC as well to get fast scroll there.
global REMOTE_APPS := Map()
REMOTE_APPS.CaseSense := false
for remoteExe in ["mstsc.exe", "msrdc.exe", "vmconnect.exe", "AnyDesk.exe", "TeamViewer.exe"
          , "vncviewer.exe", "parsecd.exe", "RDCMan.exe"]
    REMOTE_APPS[remoteExe] := true

if !FileExist(INI) || IniRead(INI, "General", "ConfigVersion", 1) < 3
    SaveConfig(cfg)

; A reload (after Save, Import or tray Reload) must not ask to install again.
global RELOADED := UPDATED || IniRead(INI, "State", "Reloaded", 0) = 1 || IniRead(INI, "State", "JustSaved", 0) = 1
if RELOADED
    try IniDelete(INI, "State", "Reloaded")
try IniDelete(INI, "State", "Reopen")       ; left by an older version
if InstalledHere()
    RegisterUninstall()                      ; (re)create the Windows Settings > Apps entry
if A_IsCompiled && !InstalledHere() && !RELOADED && !STARTUP_MODE
    OfferInstall()
ApplyAppMode()

SetupChords()
SetupCapsLock()
SetupStartKey()
CallRestore()
SetupMic()
SetupPad()
SetupTray()
OnMessage(0x20A, SliderWheel)          ; WM_MOUSEWHEEL
RegisterHotstrings()

if IniRead(INI, "State", "JustSaved", 0) = 1 {
    try IniDelete(INI, "State", "JustSaved")
    TrayTip("Settings saved and applied.", APP_NAME, "Iconi Mute")
}

if UPDATED
    TrayTip("Updated to version " APP_VERSION ".", APP_NAME, "Iconi Mute")
; Look for a new version at 9 AM and 9 PM. A check missed while the PC was off, asleep or
; hibernating is done soon after it is back on (see AutoUpdateCheck). Quiet unless there is
; a new version.
SetTimer(AutoUpdateCheck, -30000)
SetTimer(AutoUpdateCheck, 60000)

; Opened by the user: show the settings window. Opened by Windows at logon (or restarted): tray only.
if !STARTUP_MODE && !RELOADED
    SetTimer(ShowSettings, -100)

; =============================================================================
;  Hotkeys
; =============================================================================
#SuspendExempt
^!h::ShowSettings()
#SuspendExempt False

; ---- CapsLock layer: registered in SetupCapsLock() only when enabled ---------

; ---- Mouse side buttons (undo / redo in the listed apps) ---------------------
; Off in any dialog / file browser, so Back/Forward keep their normal meaning there
; and Ctrl+Z can never undo a file move or delete in an embedded Explorer view.
#HotIf SideButtonsActive()
XButton2::SideButton("XButton2", "XButton1", "fwd")
XButton1::SideButton("XButton1", "XButton2", "back")
; In a file dialog (Open, Save, Link, Browse...) of a listed app, the side buttons navigate the folders.
#HotIf SideFileDialogActive()
XButton1::FileDlgNav(-1)      ; Back
XButton2::FileDlgNav(1)       ; Forward
; Shift + Back = up one folder, in any app's file dialog and in File Explorer windows.
#HotIf FolderUpTarget()
+XButton1::FolderUp()
#HotIf

; ---- Fast scroll (Shift + wheel) --------------------------------------------
; Ctrl + Shift + wheel = horizontal scroll at normal speed, in any app. Checked first and on the
; keys really held, so adding Ctrl while Shift is still down from a fast scroll (even mid-glide)
; always scrolls sideways instead of letting the app see Ctrl + wheel (zoom).
#HotIf cfg.fs.hscroll && GetKeyState("Ctrl", "P") && GetKeyState("Shift", "P")
*WheelUp::HScroll(-1)
*WheelDown::HScroll(1)
; Shift + wheel over a slider in the settings window: the slider glides, like fast scroll.
#HotIf OverSlider()
+WheelUp::SliderGlide(1)
+WheelDown::SliderGlide(-1)
#HotIf !fs.running && FastScrollAllowed()
+WheelUp::FS_Start(1)
+WheelDown::FS_Start(-1)
#HotIf fs.running
*WheelUp::FS_Notch(1)
*WheelDown::FS_Notch(-1)
*LShift::return          ; swallow Shift auto-repeat so the app keeps seeing plain vertical scrolling
*RShift::return
~*LButton::
~*RButton::
~*MButton::FS_Stop()
#HotIf

; ---- Start key (left Win) switched off --------------------------------------------
; The key does nothing, alone or with other keys (no Start menu, no Win + E...), except with
; the on / off or the "once" key held (checked here too, whichever hotkey Windows reports first).
#HotIf WIN_OFF && cfg.win.enabled
*LWin::StartKeyBlocked()
*LWin up::return
; Start key on: Win works as usual (~), and is watched for the on / off key pressed after it
; (Win + Shift switches too, not only Shift + Win).
#HotIf !WIN_OFF && cfg.win.enabled
~LWin::StartKeyWatch()
#HotIf

; =============================================================================
;  Text shortcuts
; =============================================================================
RegisterHotstrings() {
    for s in cfg.snippets
        try Hotstring(":*TC1:" s.trigger, s.text, "On")
}

; Apply: switch off what the old settings registered, then register the new ones.
; Side buttons and fast scroll read cfg each time, so they follow on their own.
ReapplySettings(old) {
    for s in old.snippets
        try Hotstring(":*TC1:" s.trigger, , "Off")
    if old.caps.shiftToggle {
        SetCapsLockState "Off"                   ; also lifts AlwaysOff
    }
    if old.caps.enabled
        for key in ["WheelUp", "WheelDown", "MButton", "XButton2", "XButton1"]
            try Hotkey(old.caps.trigger " & " key, "Off")
    if old.win.enabled {
        try Hotkey(StartKeyHotkey(old.win.toggle), "Off")
        try Hotkey(StartKeyHotkey(old.win.once), "Off")
    }
    SetupChords()                                ; (also switches off the old shortcuts)
    SetupCapsLock()
    SetupStartKey()
    SetupMic()
    RegisterHotstrings()
}

; =============================================================================
;  Shortcuts in any order
; =============================================================================
; A shortcut is a set of keys: Ctrl + Caps Lock is Ctrl and CapsLock. It fires when the last of
; them goes down while the others are held, whatever the order. Each key of the set gets a
; hotkey that is only on while all the other keys of the set are held. A normal key that
; completes the set is swallowed (Space doesn't type, Caps Lock doesn't switch); Ctrl, Shift,
; Alt and Win go through as usual. A key pressed first still does its own thing (a letter types).
SETTINGS_KEYS() => ["Ctrl", "Alt", "h"]

; Everything that can change with the settings is registered again on Apply.
SetupChords() {
    ChordsOff()
    ChordAdd(SETTINGS_KEYS(), (*) => ShowSettings(), "h")    ; Ctrl + Alt + H itself: the hotkey at the top
}

; "^{CapsLock}" -> ["Ctrl", "CapsLock"], "{CapsLock}{Space}" -> ["CapsLock", "Space"]. [] when it
; can't be a shortcut: only modifiers, more than two other keys, or a key twice.
ChordKeys(keys) {
    out := [], pos := 1, n := 0
    while pos <= StrLen(keys) {
        if !RegExMatch(keys, "([\^+!#]*)\{([^{}]+)\}", &m, pos) || m.Pos != pos
            return []
        for c, name in Map("^", "Ctrl", "+", "Shift", "!", "Alt", "#", "Win")
            if InStr(m[1], c) && !ChordHas(out, name)
                out.Push(name)
        if ChordHas(out, m[2])
            return []
        out.Push(m[2]), n += 1
        pos += m.Len
    }
    return n && n <= 2 ? out : []
}

ChordHas(list, key) {
    for k in list
        if k = key
            return true
    return false
}

ChordSame(a, b) {
    if a.Length != b.Length
        return false
    for k in a
        if !ChordHas(b, k)
            return false
    return true
}

ChordAdd(keys, fn, skip := "") {
    ch := {keys: keys, fn: fn, hks: []}
    for k in keys {
        if k = skip
            continue
        cond := ChordOthersDown.Bind(ch, k)
        HotIf(cond)
        for hk in ChordHotkeys(k)
            try {
                Hotkey(hk, ChordHit.Bind(ch, k), "On")
                ch.hks.Push([cond, hk])
            }
    }
    HotIf()
    CHORDS.Push(ch)
}

ChordsOff() {
    for ch in CHORDS
        for h in ch.hks {
            HotIf(h[1])
            try Hotkey(h[2], "Off")
        }
    HotIf()
    CHORDS.Length := 0
}

; Left Win belongs to the Start key option while that is on: its own hotkeys ask ChordWin.
ChordHotkeys(k) => k = "Ctrl" ? ["~*LCtrl", "~*RCtrl"] : k = "Shift" ? ["~*LShift", "~*RShift"]
                 : k = "Alt" ? ["~*LAlt", "~*RAlt"] : k = "Win" ? (cfg.win.enabled ? ["~*RWin"] : ["~*LWin", "~*RWin"])
                 : ["*" k]

ChordIsDown(k) => k = "Win" ? GetKeyState("LWin", "P") || GetKeyState("RWin", "P") : GetKeyState(k, "P")

; The other keys of the shortcut are held, and no other Ctrl / Shift / Alt / Win: Ctrl + Shift +
; Caps Lock is not also Shift + Caps Lock.
ChordOthersDown(ch, key, *) {
    for k in ch.keys
        if k != key && !ChordIsDown(k)
            return false
    for m in ["Ctrl", "Shift", "Alt", "Win"]
        if m != key && !ChordHas(ch.keys, m) && ChordIsDown(m)
            return false
    return true
}

; Another shortcut has all of this one's keys and more (Ctrl + Caps Lock -> Ctrl + Shift + Caps Lock).
ChordBigger(ch) {
    for o in CHORDS
        if o != ch && o.keys.Length > ch.keys.Length {
            all := true
            for k in ch.keys
                if !ChordHas(o.keys, k)
                    all := false
            if all
                return true
        }
    return false
}

ChordHit(ch, key, *) {
    global CHORD_KEY, CHORD_WAIT
    if CHORD_KEY = key                          ; still held since it fired (auto-repeat)
        return
    CHORD_KEY := key
    SetTimer(ChordUp, 30)
    if ChordHas(ch.keys, "Alt") || ChordHas(ch.keys, "Win")
        Send("{Blind}{vkE8}")                   ; letting go of Alt / Win won't open a menu or Start
    if key != "CapsLock" && ChordHas(ch.keys, "CapsLock") && !cfg.caps.shiftToggle
        CapsUndo()
    ; Part of a longer shortcut (Ctrl + Caps Lock, Shift may follow): it fires when a key is let
    ; go, unless the longer one fired first.
    if ChordBigger(ch) {
        CHORD_WAIT := ch
        SetTimer(ChordWaitUp, 20)
        return
    }
    CHORD_WAIT := 0
    ch.fn.Call()
}

ChordWaitUp() {
    global CHORD_WAIT
    if !CHORD_WAIT {
        SetTimer(, 0)
        return
    }
    for k in CHORD_WAIT.keys
        if !ChordIsDown(k) {
            ch := CHORD_WAIT, CHORD_WAIT := 0
            SetTimer(, 0)
            ch.fn.Call()
            return
        }
}

ChordUp() {
    global CHORD_KEY
    if CHORD_KEY != "" && ChordIsDown(CHORD_KEY)
        return
    CHORD_KEY := ""
    SetTimer(, 0)
}

; Left Win pressed last while the Start key option is on (called by its hotkeys). True if it
; completed a shortcut.
ChordWin() {
    for ch in CHORDS
        if ChordHas(ch.keys, "Win") && ChordOthersDown(ch, "Win") {
            ChordHit(ch, "Win")
            return true
        }
    return false
}

; Caps Lock was pressed first, so it switched on / off: put it back. As a prefix key (Media
; Control or Start key with Caps Lock) it switches when let go instead, so wait for that.
CapsUndo() {
    if (cfg.caps.enabled && cfg.caps.trigger = "CapsLock")
    || (cfg.win.enabled && (cfg.win.toggle = "CapsLock" || cfg.win.once = "CapsLock")) {
        was := GetKeyState("CapsLock", "T")
        SetTimer(Restore, 30)
    } else
        SetCapsLockState(GetKeyState("CapsLock", "T") ? "Off" : "On")

    Restore() {
        if GetKeyState("CapsLock", "P")
            return
        SetTimer(, 0)
        SetTimer(() => SetCapsLockState(was ? "On" : "Off"), -60)
    }
}

; =============================================================================
;  Microphone on / off
; =============================================================================
; One shortcut (default Ctrl + Caps Lock) mutes every microphone in Windows at once, whatever
; app is using it, and unmutes them again. The default microphone decides which way: muted ->
; all on, else all off. Uses Windows' own mute (Core Audio, IAudioEndpointVolume), the same
; switch as in Sound settings.
SetupMic() {
    if cfg.mic.enabled && MicUsable(cfg.mic.keys)
        ChordAdd(ChordKeys(cfg.mic.keys), MicToggle)
    if cfg.mic.enabled && DeafUsable()
        ChordAdd(ChordKeys(cfg.mic.deafKeys), DeafToggle)
    if !cfg.mic.enabled && (CALL_DEAF != "" || CALL_MIC != "")
        CallUnmuteAll()                         ; switched off: give the call its sound / microphone back
    ; The tray icon follows the mute, also when it is changed elsewhere (Sound settings...).
    SetTimer(MicWatch, cfg.mic.enabled || CALL_FIX.Count ? 2000 : 0)
    MicWatch()
}

MicWatch() {
    global MIC_MUTED
    static miss := 0, deaf := ""
    if CALL_FIX.Count
        CallFixTry()
    ; A call that ended while deafened / its microphone muted (no microphone stream for 4 s):
    ; give the app its sound and microphone back, as Windows would keep them muted next time.
    if CALL_DEAF != "" || CALL_MIC != "" {
        on := CallMicApps()
        miss := (CALL_DEAF != "" && !on.Has(CALL_DEAF)) || (CALL_MIC != "" && !on.Has(CALL_MIC)) ? miss + 1 : 0
        if miss >= 2 {
            miss := 0
            CallEnded(on)
        }
    }
    now := cfg.mic.enabled && (CALL_MIC != "" || MicMuted())
    if now != MIC_MUTED {
        MIC_MUTED := now
        UpdateTrayIcon()
    }
    if deaf != CALL_DEAF {
        deaf := CALL_DEAF
        UpdateTrayIcon()
    }
}

; The default microphone is muted (Windows' own mute). False when there is none.
MicMuted() {
    try {
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "wstr", "{5CDF2C82-841E-4546-9722-0CF74078229A}", "ptr", iid)
        de := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")
        dev := 0
        ComCall(4, de, "int", 1, "int", 0, "ptr*", &dev)        ; GetDefaultAudioEndpoint(eCapture, eConsole)
        muted := 0
        ComCall(15, MicVolume(dev, iid), "int*", &muted)          ; GetMute
        return muted != 0
    }
    return false
}

; A recorded shortcut that can be used: one or two keys with any of Ctrl / Shift / Alt / Win,
; pressed in any order (see ChordKeys), and not Ctrl + Alt + H (settings).
MicUsable(keys) => (k := ChordKeys(keys)).Length && !ChordSame(k, SETTINGS_KEYS())

; The deafen shortcut can be used: not empty, not the settings one, not the same as mute.
DeafUsable() => MicUsable(cfg.mic.deafKeys) && !ChordSame(ChordKeys(cfg.mic.deafKeys), ChordKeys(cfg.mic.keys))

MicToggle(*) {
    global CALL_MIC
    if CALL_DEAF != "" {                        ; deafened: unmuting undeafens (as in Discord)
        DeafToggle()
        return
    }
    if CALL_MIC != "" {                         ; the call's microphone is off: on again
        exe := CALL_MIC, CALL_MIC := ""
        CallUnmute(exe, "1")
        MicOsd(false, "Microphone on: " AppName(exe))
        MicWatch()
        return
    }
    ; "Only the call": mute the microphone of the app in a call; no call -> every microphone.
    if cfg.mic.mode = "call" && !MicMuted() && (exe := CallFind()) != "" {
        CallMute(exe, "1")
        CALL_MIC := exe
        CallSave()
        MicOsd(true, "Microphone off: " AppName(exe))
        MicWatch()
        return
    }
    try {
        vols := MicVolumes()
        if !vols.Length {
            MicOsd(true, "No microphone found")
            return
        }
        muted := 0
        ComCall(15, vols[1], "int*", &muted)                     ; GetMute (the default microphone)
        for v in vols
            ComCall(14, v, "int", !muted, "ptr", 0)              ; SetMute
        MicOsd(!muted, muted ? "Microphone on" : "Microphone off")
        MicWatch()                                               ; tray icon
    } catch as e
        MicOsd(true, "Microphone: " e.Message)
}

; Windows' own icon font: Segoe Fluent Icons (Windows 11), else Segoe MDL2 Assets (Windows 10).
MicIconFont() {
    static name := ""
    if name = "" {
        fam := 0
        Gp_Start()
        name := DllCall("gdiplus\GdipCreateFontFamilyFromName", "str", "Segoe Fluent Icons", "ptr", 0, "ptr*", &fam) = 0
              ? "Segoe Fluent Icons" : "Segoe MDL2 Assets"
        if fam
            DllCall("gdiplus\GdipDeleteFontFamily", "ptr", fam)
    }
    return name
}

; A small notice near the bottom of the screen: the icon on a soft accent tile (E720
; microphone; E7F6 headphones for deafen; crossed out when off) and the words. In the app's own
; look: frosted glass when glass is on (the same acrylic as Settings; it doesn't need the focus),
; solid otherwise, with the thin outline and round corners. As wide as its words. It fades in
; quickly, stays 1.5 s after the last one and fades out. Doesn't take the focus or the mouse.
; One window is kept and redrawn in place, so pressing again quickly only changes the words
; (no flicker). It sits above Windows' own volume / media flyout, never on top of it.
MicOsd(off, text, glyph := 0xE720) {
    static osd := 0, pic := 0, gen := 0, alpha := 0, look := "", W := 0
    static H := 68, TILE := 44, FONT := 15
    wasCritical := A_IsCritical
    Critical                                        ; a fade-out timer must not destroy it mid-draw
    me := ++gen                                     ; (and any fade-out that is waiting stops now)
    t := ThemeColors()
    glass := t.HasOwnProp("glass")
    dk := t.dark
    bg := glass ? "000000" : t.bg                   ; glass: black is clear glass (PicDrawItem fills it)
    fg := t.fg
    edge := t.HasOwnProp("edge") ? t.edge : t.line
    acc := AccentHex()
    if dk && Luma(acc) < 0.35                       ; a deep accent on dark: lighter, so it shows
        acc := MixHex(acc, "FFFFFF", 0.35)
    chip := glass ? MixHex(dk ? "1E1F27" : "F7F7F9", acc, dk ? 0.30 : 0.16) : MixHex(bg, acc, dk ? 0.20 : 0.13)
    k := A_ScreenDPI / 96
    ; As wide as the words: tile, gaps, text, right margin (min 200, max 520).
    nw := Max(200, Min(520, Ceil(16 + TILE + 14 + Gp_TextWidth(text, FONT) + 22)))
    now := dk "|" glass "|" acc
    fresh := !(osd && DllCall("IsWindow", "ptr", osd.Hwnd)) || now != look
    resized := !fresh && nw != W                    ; shown, other words: resize in place (no flicker)
    if resized {
        W := nw
        pic.Move(, , Round(W * k))                  ; (control sizes are real pixels)
    }
    if fresh {
        try osd.Destroy()
        W := nw, look := now
        osd := Gui("-Caption +ToolWindow +AlwaysOnTop +E0x08000020" (VerCompare(A_OSVersion, "10.0.22000") < 0 ? " +Border" : ""))
        osd.MarginX := 0, osd.MarginY := 0
        osd.BackColor := bg
        pic := osd.AddText("x0 y0 w" W " h" H " +0xD", "")
        if glass                                    ; the app's frosted glass (acrylic on 11, blur on 10)
            SetAccent(osd.Hwnd, VerCompare(A_OSVersion, "10.0.22000") >= 0 ? 4 : 3, 2, GlassTint())
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", osd.Hwnd, "int", 33, "int*", 2, "int", 4)   ; Windows 11: round corners
        e := Integer("0x" edge)
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", osd.Hwnd, "int", 34, "uint*", ((e & 0xFF) << 16) | (e & 0xFF00) | (e >> 16), "int", 4)   ; its thin border
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", osd.Hwnd, "int", 3, "int*", 1, "int", 4)    ; no Windows show/hide animation (we fade)
        alpha := 0
        WinSetTransparent(0, osd)
    }
    pic.GetPos(, , &pw, &ph)
    cv := Gp_Canvas(pw, ph, bg, true)
    if !glass
        Gp_Rect(cv, 0, 0, W, H, bg)                 ; solid: drawn pictures otherwise sit on the window colour
    ty := (H - TILE) / 2
    Gp_Round(cv, 16, ty, TILE, TILE, 11, chip)      ; the icon on a soft accent tile, like the app's keys
    Gp_Text(cv, Chr(glyph), 16, ty, TILE, TILE, acc, 20, false, 1, 4, MicIconFont())
    if off {                                        ; crossed out: a gap in the tile colour, then the line
        Gp_Line(cv, 16 + 10, ty + 10, 16 + TILE - 10, ty + TILE - 10, chip, 5)
        Gp_Line(cv, 16 + 10, ty + 10, 16 + TILE - 10, ty + TILE - 10, acc, 2)
    }
    Gp_Text(cv, text, 16 + TILE + 14, 0, W - (16 + TILE + 14) - 16, H, fg, FONT, false, 0, glass ? 4 : 5)
    SetBitmap(pic, Gp_Done(cv))
    if fresh || resized {
        MonitorGetWorkArea(MonitorFromPt(A_ScreenWidth // 2, A_ScreenHeight // 2), &ml, &mt, &mr, &mb)
        osd.Show("NA x" Round((ml + mr) / 2 - W * k / 2) " y" Round(mb - H * k - 150 * k) " w" W " h" H)
    }
    SetTimer(Fade.Bind(me, 255, 120), -1)                         ; in (or stay in)
    SetTimer(() => (gen = me ? Fade(me, 0, 180) : 0), -1500)     ; out, 1.5 s after the last one
    Critical(wasCritical)                                        ; the caller's thread goes on as before

    ; Steps the window's see-through level to `to` over `ms` (vsync-paced), then destroys it
    ; when it has faded out. A newer notice (gen) stops an older fade.
    Fade(id, to, ms) {
        from := alpha, t0 := A_TickCount
        if from = to
            return
        loop {
            if gen != id || !osd
                return
            f := Min(1, (A_TickCount - t0) / ms)
            f := f * f * (3 - 2 * f)                                 ; smoothstep
            alpha := Round(from + (to - from) * f)
            try WinSetTransparent(alpha, osd)
            if f >= 1
                break
            DllCall("dwmapi\DwmFlush")
        }
        Critical                                                     ; no new notice between check and destroy
        if to = 0 && gen = id {
            try osd.Destroy()
            osd := 0
        }
    }
}

; Width of a line of text in Segoe UI (unscaled pixels, like the Gp_ sizes).
Gp_TextWidth(text, px, bold := false, family := "Segoe UI") {
    Gp_Start()
    k := A_ScreenDPI / 96
    bmp := 0, gr := 0, fam := 0, font := 0, fmt := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", 1, "int", 1, "int", 0, "int", 0x26200A, "ptr", 0, "ptr*", &bmp)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", bmp, "ptr*", &gr)
    DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", gr, "int", 4)
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "str", family, "ptr", 0, "ptr*", &fam)
    DllCall("gdiplus\GdipCreateFont", "ptr", fam, "float", px * k, "int", bold ? 1 : 0, "int", 2, "ptr*", &font)
    DllCall("gdiplus\GdipCreateStringFormat", "int", 0x1000, "int", 0, "ptr*", &fmt)   ; no wrapping
    lay := Buffer(16, 0), NumPut("float", 0, "float", 0, "float", 4000, "float", 400, lay)
    box := Buffer(16, 0)
    DllCall("gdiplus\GdipMeasureString", "ptr", gr, "str", text, "int", -1, "ptr", font, "ptr", lay, "ptr", fmt, "ptr", box, "ptr", 0, "ptr", 0)
    w := NumGet(box, 8, "float") / k
    DllCall("gdiplus\GdipDeleteStringFormat", "ptr", fmt)
    DllCall("gdiplus\GdipDeleteFont", "ptr", font)
    DllCall("gdiplus\GdipDeleteFontFamily", "ptr", fam)
    DllCall("gdiplus\GdipDeleteGraphics", "ptr", gr)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bmp)
    return w
}

; The volume control (IAudioEndpointVolume) of every working microphone; the default one first.
MicVolumes() {
    iid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{5CDF2C82-841E-4546-9722-0CF74078229A}", "ptr", iid)
    de := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")   ; IMMDeviceEnumerator
    vols := []
    dev := 0
    try ComCall(4, de, "int", 1, "int", 0, "ptr*", &dev)        ; GetDefaultAudioEndpoint(eCapture, eConsole)
    if dev
        vols.Push(MicVolume(dev, iid))
    col := 0, n := 0
    ComCall(3, de, "int", 1, "uint", 1, "ptr*", &col)            ; EnumAudioEndpoints(eCapture, ACTIVE)
    ComCall(3, col, "uint*", &n)                                 ; GetCount
    Loop n {
        dev := 0
        ComCall(4, col, "uint", A_Index - 1, "ptr*", &dev)       ; Item
        vols.Push(MicVolume(dev, iid))
    }
    ObjRelease(col)
    return vols
}

; Activates the volume control of a device (and lets go of the device).
MicVolume(dev, iid) {
    vol := 0
    try ComCall(3, dev, "ptr", iid, "uint", 23, "ptr", 0, "ptr*", &vol)   ; Activate(CLSCTX_ALL)
    ObjRelease(dev)
    if !vol
        throw Error("could not open the microphone")
    return ComValue(13, vol)                                     ; (released when no longer used)
}

; =============================================================================
;  Calls: deafen, and the microphone of the call only
; =============================================================================
; Works with any app, no list of apps: an app that is using a microphone and playing sound at
; the same time is in a call (Windows keeps a separate sound stream per app, IAudioSessionManager2;
; the same switch as an app's mute in the Volume mixer). If two apps are, the one in front wins.
; Windows remembers these per-app mutes, so whatever is muted here is written in the INI and
; undone when the call ends, when switched back, or at the next start (CALL_FIX).

; Deafen: the call's sound off (other apps keep theirs) and the microphones off, or back on.
; The microphones are muted with Windows' own mute (as the mic shortcut does), not the call app's
; microphone stream: Teams answers a muted stream by switching its own Mute button on, and keeps
; it on after the stream is back. A Windows mute it follows both ways, as long as its sound is
; back first; so undeafen gives back the sound, then the microphones 1 s later (tested in Teams).
DeafToggle(*) {
    global CALL_DEAF
    if CALL_DEAF != "" {
        exe := CALL_DEAF, CALL_DEAF := ""
        CallUnmute(exe, "0")
        DeafMicsLater()
        MicOsd(false, "Sound on: " AppName(exe), 0xE7F6)
        MicWatch()
        return
    }
    exe := CallFind()
    if exe = "" {
        MicOsd(true, "No call found", 0xE7F6)
        return
    }
    CallMute(exe, "0")
    DeafMicsOff()
    CALL_DEAF := exe
    CallSave()
    MicOsd(true, "Deafened: " AppName(exe), 0xE7F6)
    MicWatch()
}

; Every working microphone that is on now: muted, and kept in DEAF_MICS (with those still waiting
; to come back from the last undeafen).
DeafMicsOff() {
    global DEAF_MICS
    SetTimer(DeafMicsBack, 0)                   ; (a pending "back on" would undo this)
    try {
        de := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "wstr", "{5CDF2C82-841E-4546-9722-0CF74078229A}", "ptr", iid)   ; IAudioEndpointVolume
        col := 0, n := 0
        ComCall(3, de, "int", 1, "uint", 1, "ptr*", &col)        ; EnumAudioEndpoints(eCapture, ACTIVE)
        ComCall(3, col, "uint*", &n)
        Loop n {
            dev := 0, pid := 0
            ComCall(4, col, "uint", A_Index - 1, "ptr*", &dev)
            try {
                ComCall(5, dev, "ptr*", &pid)                    ; GetId
                id := StrGet(pid)
                DllCall("ole32\CoTaskMemFree", "ptr", pid)
                ObjAddRef(dev)                                   ; (MicVolume lets go of it)
                vol := MicVolume(dev, iid), m := 0
                ComCall(15, vol, "int*", &m)                     ; GetMute
                if !m {
                    ComCall(14, vol, "int", 1, "ptr", 0)         ; SetMute(true)
                    DEAF_MICS.Push(id)
                }
            }
            ObjRelease(dev)
        }
        ObjRelease(col)
    }
    CallSave()
}

; The microphones deafen muted: on again in 1 s (after the call's sound, see DeafToggle).
DeafMicsLater() {
    if DEAF_MICS.Length
        SetTimer(DeafMicsBack, -1000)
}

DeafMicsBack() {
    global DEAF_MICS
    ids := DEAF_MICS, DEAF_MICS := []
    try {
        de := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "wstr", "{5CDF2C82-841E-4546-9722-0CF74078229A}", "ptr", iid)
        for id in ids {
            dev := 0
            try {
                ComCall(5, de, "wstr", id, "ptr*", &dev)         ; GetDevice (unplugged: skipped)
                ComCall(14, MicVolume(dev, iid), "int", 0, "ptr", 0)   ; SetMute(false)
            }
        }
    }
    CallSave()
    MicWatch()
}

; "WhatsApp.Root.exe" -> "WhatsApp"
AppName(exe) => RegExReplace(exe, "i)(\.root)?\.exe$")

; Every app sound stream on every working speaker (flow 0) and microphone (flow 1), except
; Windows' own sounds and this app: [{exe, flow, active, vol}] (vol: ISimpleAudioVolume).
AudioSessions() {
    out := []
    me := DllCall("GetCurrentProcessId")
    try {
        de := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "wstr", "{77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F}", "ptr", iid)   ; IAudioSessionManager2
        for flow in [0, 1] {
            col := 0, n := 0
            ComCall(3, de, "int", flow, "uint", 1, "ptr*", &col)        ; EnumAudioEndpoints(ACTIVE)
            ComCall(3, col, "uint*", &n)
            Loop n {
                dev := 0, mgr := 0, en := 0, cnt := 0
                ComCall(4, col, "uint", A_Index - 1, "ptr*", &dev)
                try ComCall(3, dev, "ptr", iid, "uint", 23, "ptr", 0, "ptr*", &mgr)   ; Activate
                if mgr {
                    try {
                        ComCall(5, mgr, "ptr*", &en)                    ; GetSessionEnumerator
                        ComCall(3, en, "int*", &cnt)
                        Loop cnt {
                            ctl := 0
                            ComCall(4, en, "int", A_Index - 1, "ptr*", &ctl)
                            try {
                                st := 0, pid := 0
                                ComCall(3, ctl, "int*", &st)            ; GetState: 1 = active
                                c2 := ComObjQuery(ctl, "{BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D}")   ; IAudioSessionControl2
                                if ComCall(15, c2) != 0 {               ; IsSystemSoundsSession: S_FALSE = an app
                                    try ComCall(14, c2, "uint*", &pid)  ; GetProcessId
                                    if pid && pid != me
                                        out.Push({exe: ProcessGetName(pid), flow: flow, active: st = 1
                                            , vol: ComObjQuery(ctl, "{87CE5498-68D6-44E5-9215-6DA47EF883D8}")})
                                }
                            }
                            ObjRelease(ctl)
                        }
                    }
                    if en
                        ObjRelease(en)
                    ObjRelease(mgr)
                }
                ObjRelease(dev)
            }
            ObjRelease(col)
        }
    }
    return out
}

; Apps using a microphone right now (exe -> true).
CallMicApps() {
    on := Map(), on.CaseSense := false
    for a in AudioSessions()
        if a.flow = 1 && a.active
            on[a.exe] := true
    return on
}

; The app in a call (using a microphone and playing sound now), the one in front first; "" if none.
CallFind() {
    mic := Map(), mic.CaseSense := false
    spk := Map(), spk.CaseSense := false
    for a in AudioSessions()
        if a.active {
            if a.flow
                mic[a.exe] := true
            else
                spk[a.exe] := true
        }
    fg := ""
    try fg := WinGetProcessName("A")
    found := ""
    for exe in mic
        if spk.Has(exe) {
            if exe = fg
                return exe
            if found = ""
                found := exe
        }
    return found
}

; Mute / unmute one app's streams. flows: "0" sound, "1" microphone, "01" both. Returns how many.
AppMute(exe, flows, mute) {
    n := 0
    for a in AudioSessions()
        if a.exe = exe && InStr(flows, a.flow)
            try {
                ComCall(5, a.vol, "int", mute ? 1 : 0, "ptr", 0)      ; SetMute
                n += 1
            }
    return n
}

CallMute(exe, flows) {
    if CALL_FIX.Has(exe)                        ; (a pending unmute would undo this)
        CALL_FIX.Delete(exe)
    AppMute(exe, flows, true)
}

; Unmute now; an app that has no such stream right now (closed) is done when it comes back.
CallUnmute(exe, flows) {
    left := ""
    for f in StrSplit(flows)
        if !AppMute(exe, f, false)
            left .= f
    if left != ""
        CALL_FIX[exe] := (CALL_FIX.Has(exe) ? CALL_FIX[exe] : "") left
    CallSave()
    if CALL_FIX.Count
        SetTimer(MicWatch, 2000)
}

CallFixTry() {
    for exe, flows in CALL_FIX.Clone() {
        left := ""
        for f in StrSplit(flows)
            if !InStr(left, f) && !AppMute(exe, f, false)
                left .= f
        if left = ""
            CALL_FIX.Delete(exe)
        else
            CALL_FIX[exe] := left
    }
    CallSave()
}

; The call ended (the app no longer uses a microphone): its sound and the microphones back on.
CallEnded(on) {
    global CALL_DEAF, CALL_MIC
    if CALL_DEAF != "" && !on.Has(CALL_DEAF) {
        exe := CALL_DEAF, CALL_DEAF := ""
        CallUnmute(exe, "0")
        DeafMicsLater()
        if CALL_MIC = exe
            CALL_MIC := ""
        MicOsd(false, "Call ended: sound back on", 0xE7F6)
    }
    if CALL_MIC != "" && !on.Has(CALL_MIC) {
        exe := CALL_MIC, CALL_MIC := ""
        CallUnmute(exe, "1")
        MicOsd(false, "Call ended: microphone on")
    }
    CallSave()
}

; Everything muted here back on (the Microphone option was switched off).
CallUnmuteAll() {
    global CALL_DEAF, CALL_MIC
    d := CALL_DEAF, m := CALL_MIC
    CALL_DEAF := "", CALL_MIC := ""
    if d != ""
        CallUnmute(d, "0")
    if m != ""
        CallUnmute(m, "1")
    DeafMicsLater()
    CallSave()
}

; [State] CallMuted = "WhatsApp.Root.exe:0|Teams.exe:1": what is muted now or still to unmute;
; [State] DeafMics: the microphones deafen muted (device ids).
CallSave() {
    all := Map(), all.CaseSense := false
    for exe, flows in CALL_FIX
        all[exe] := flows
    if CALL_DEAF != ""
        all[CALL_DEAF] := (all.Has(CALL_DEAF) ? all[CALL_DEAF] : "") "0"
    if CALL_MIC != ""
        all[CALL_MIC] := (all.Has(CALL_MIC) ? all[CALL_MIC] : "") "1"
    s := ""
    for exe, flows in all
        s .= (s = "" ? "" : "|") exe ":" flows
    try {
        if s = ""
            IniDelete(INI, "State", "CallMuted")
        else
            IniWrite(s, INI, "State", "CallMuted")
        ids := ""
        for id in DEAF_MICS
            ids .= (ids = "" ? "" : "|") id
        if ids = ""
            IniDelete(INI, "State", "DeafMics")
        else
            IniWrite(ids, INI, "State", "DeafMics")
    }
}

; At start: whatever the last run left muted (closed while deafened...) is unmuted.
CallRestore() {
    for item in StrSplit(IniRead(INI, "State", "CallMuted", ""), "|")
        if RegExMatch(item, "^(.+):([01]+)$", &m)
            CALL_FIX[m[1]] := m[2]
    if CALL_FIX.Count
        CallFixTry()
    for id in StrSplit(IniRead(INI, "State", "DeafMics", ""), "|")
        if id != ""
            DEAF_MICS.Push(id)
    if DEAF_MICS.Length
        DeafMicsBack()
}

; =============================================================================
;  Start key (left Win)
; =============================================================================
; Two shortcuts, each a key + the left Win key, in either order (keys chosen on the Hotkeys page):
;  - on / off (default Shift + Win or Win + Shift): switches the Start key off and on again.
;    It starts on.
;  - once (default Caps Lock + Win or Win + Caps Lock): while it is off, the Win key works for
;    that one press.
; Both pass the Win key on while it is held, so Win + Shift + S and other Win shortcuts still
; work when they start with that key; only Win pressed and let go alone switches.
START_MODS() => [["Shift", "Shift"], ["Ctrl", "Ctrl"], ["Alt", "Alt"], ["CapsLock", "Caps Lock"]]

StartModName(key) {
    for m in START_MODS()
        if m[1] = key
            return m[2]
    return key
}

StartKeyHotkey(mod) => mod = "Shift" ? "+LWin" : mod = "Ctrl" ? "^LWin" : mod = "Alt" ? "!LWin" : "CapsLock & LWin"

SetupStartKey() {
    global WIN_OFF
    if !cfg.win.enabled {
        WIN_OFF := false
        return
    }
    try Hotkey(StartKeyHotkey(cfg.win.toggle), StartKeyToggle, "On")
    try Hotkey(StartKeyHotkey(cfg.win.once), StartKeyOnce, "On")
}

; On / off: Win is passed on while held. Let go with no other key pressed meanwhile: switch
; (and vkE8, a key that does nothing, stops the Start menu from opening for that press).
StartKeyToggle(*) {
    global WIN_OFF
    Send("{Blind}{LWin down}")
    KeyWait("LWin")
    if A_PriorKey = "LWin" {
        Send("{Blind}{vkE8}{LWin up}")
        StartKeySwitch()
    } else
        Send("{Blind}{LWin up}")
}

StartKeySwitch() {
    global WIN_OFF
    WIN_OFF := !WIN_OFF
    ToolTip(WIN_OFF ? "Start key off" : "Start key on")
    SetTimer(() => ToolTip(), -1200)
}

; The last key pressed (A_PriorKey, real keys only) was the given Shift / Ctrl / Alt / Caps Lock.
StartModIsPrior(mod) {
    k := A_PriorKey
    return mod = "Shift" ? (k = "LShift" || k = "RShift") : mod = "Ctrl" ? (k = "LControl" || k = "RControl")
         : mod = "Alt" ? (k = "LAlt" || k = "RAlt") : k = mod
}

; Win pressed alone while the Start key is on (it already went through). If the on / off key
; is pressed while Win is held, vkE8 (a key that does nothing) keeps the Start menu shut; let go
; with that key as the last one pressed: off. Anything else (Win + Shift + S...) is left alone.
StartKeyWatch() {
    if ChordWin()
        return
    mask := false
    while GetKeyState("LWin", "P") {
        if !mask && GetKeyState(cfg.win.toggle, "P")
            Send("{Blind}{vkE8}"), mask := true
        Sleep(15)
    }
    if mask && StartModIsPrior(cfg.win.toggle)
        StartKeySwitch()
}

; Win pressed while the Start key is off: only the on / off and "once" shortcuts get through,
; in either order. Win first: the "once" key pressed while Win is held lets Win through from
; then on; let go with the on / off key as the last one pressed: on again.
StartKeyBlocked() {
    if ChordWin()
        return
    if GetKeyState(cfg.win.toggle, "P")             ; (Shift / Ctrl / Alt: either side; CapsLock)
        return StartKeyToggle()
    if GetKeyState(cfg.win.once, "P")
        return StartKeyOnce()
    sent := false
    while GetKeyState("LWin", "P") {
        if !sent && GetKeyState(cfg.win.once, "P")
            Send("{Blind}{LWin down}"), sent := true
        Sleep(15)
    }
    if sent
        Send("{Blind}{LWin up}")
    else if StartModIsPrior(cfg.win.toggle)
        StartKeySwitch()
}

; Once: the Win key works as usual for this press, even while it is switched off.
StartKeyOnce(*) {
    Send("{Blind}{LWin down}")
    KeyWait("LWin")
    Send("{Blind}{LWin up}")
}

; =============================================================================
;  CapsLock layer
; =============================================================================
; Two separate options:
;  - Shift toggle: Caps Lock alone does nothing, Shift + Caps Lock turns it on / off.
;  - Media Control: hold the trigger key (Caps Lock, Right Alt...) + a mouse button.
; With both off nothing is registered, so Caps Lock works normally.
SetupCapsLock() {
    if cfg.caps.shiftToggle {
        SetCapsLockState "AlwaysOff"
        ChordAdd(["Shift", "CapsLock"], (*) => SetCapsLockState(GetKeyState("CapsLock", "T") ? "AlwaysOff" : "AlwaysOn"))
    }
    if !cfg.caps.enabled
        return
    for k, key in Map("wheelUp", "WheelUp", "wheelDown", "WheelDown", "mButton", "MButton"
                    , "xButton2", "XButton2", "xButton1", "XButton1")
        if cfg.caps.%k% != ""
            try Hotkey(cfg.caps.trigger " & " key, SendCaps.Bind(cfg.caps.%k%), "On")
}

; Keys that can hold the Media Control layer: [AutoHotkey name, shown name].
; Alt and Ctrl keep their normal use (Alt + Tab, Ctrl + C...) when held as the trigger; only
; their combinations with the mouse buttons below are taken. No Shift (Shift + wheel is
; fast scroll) and no Win key (releasing it could open the Start menu). With Left Ctrl as the
; trigger, Ctrl + wheel (zoom) and Ctrl + Shift + wheel (side scroll) may be taken by the Media Control
; layer while the left Ctrl is held; the right Ctrl still does them.
TRIGGERS() => [["CapsLock", "Caps Lock"], ["LAlt", "Left Alt"], ["RAlt", "Right Alt"]
             , ["LCtrl", "Left Ctrl"], ["RCtrl", "Right Ctrl"], ["AppsKey", "Menu key"]
             , ["ScrollLock", "Scroll Lock"], ["Insert", "Insert"], ["Pause", "Pause"]]

TriggerName(key) {
    for t in TRIGGERS()
        if t[1] = key
            return t[2]
    return key
}

SendCaps(keys, *) => Send(keys)

; =============================================================================
;  Mouse side buttons
; =============================================================================
; Active when the active window AND the window under the mouse belong to a listed app,
; and neither is a dialog or contains a file browser.
SideButtonsActive() {
    global sbCur
    if !cfg.side.enabled
        return false
    try {
        active := WinExist("A")
        if !active || IsDialogOrBrowser(active)
            return false
        exe := WinGetProcessName(active)
        if exe = "explorer.exe" || !cfg.side.apps.Has(exe)
            return false
        MouseGetPos(, , &under)
        if !under || WinGetProcessName(under) != exe || IsDialogOrBrowser(under)
            return false
        sbCur := cfg.side.apps[exe]
        return true
    }
    return false
}

IsDialogOrBrowser(hwnd) {
    if WinGetClass(hwnd) = "#32770"            ; Open / Save / Browse / any standard dialog
        return true
    return HasExplorerView(hwnd)
}

HasExplorerView(hwnd) {
    for cls in ["SHELLDLL_DefView1", "Breadcrumb Parent1", "DirectUIHWND1"] {   ; embedded Explorer view
        try {
            ControlGetHwnd(cls, hwnd)
            return true
        }
    }
    return false
}

SideFileDialogActive() {
    if !cfg.side.enabled
        return false
    try {
        active := WinExist("A")
        if !active || !cfg.side.apps.Has(WinGetProcessName(active))
            return false
        return HasExplorerView(active)
    }
    return false
}

; Modern (Vista+) file dialogs have Back / Forward / Up on Alt+Left / Alt+Right / Alt+Up.
; Old-style ones (Revit's and AutoCAD's Open dialogs: SHELLDLL_DefView but no DirectUIHWND)
; have Autodesk toolbar buttons instead: Back = Alt+1, Up one level = Alt+2, and no Forward.
IsOldFileDlg(hwnd) {
    try {
        ControlGetHwnd("DirectUIHWND1", hwnd)
        return false
    }
    return true
}

FileDlgNav(dir) {
    active := WinExist("A")
    if !IsOldFileDlg(active) {
        SideLog("dialog: modern, " (dir < 0 ? "Alt+Left" : "Alt+Right"))
        Send(dir < 0 ? "!{Left}" : "!{Right}")
    } else if dir < 0 {
        SideLog("dialog: old-style, Back (Alt+1)")
        Send("!1")
    }                                          ; old-style dialogs have no Forward
}

FolderUpTarget() {
    try {
        active := WinExist("A")
        cls := WinGetClass(active)
        if cls = "CabinetWClass" || cls = "ExploreWClass"     ; File Explorer window
            return true
        return cls = "#32770" && HasExplorerView(active)       ; a file dialog in any app
    }
    return false
}

FolderUp() {
    active := WinExist("A")
    cls := WinGetClass(active)
    if cls = "#32770" && IsOldFileDlg(active) {
        ; Alt+2 is "Up one level" only on Autodesk's toolbar; other old dialogs are left alone.
        exe := WinGetProcessName(active)
        if exe = "Revit.exe" || exe = "acad.exe" || exe = "acadlt.exe" {
            SideLog("up: old-style dialog, Alt+2")
            Send("!2")
        }
        return
    }
    SideLog("up: Alt+Up")
    Send("!{Up}")
}

; Debug only (Debug=1): writes sidebuttons-log.txt in the settings folder, with the
; dialog's window class and its controls, to see why a file dialog is not recognised.
SideLog(msg) {
    if FS_DEBUG
        try FileAppend(FormatTime(, "HH:mm:ss") "  " msg "`n", DATA_DIR "\sidebuttons-log.txt", "UTF-8")
}


; Fires on release; pressing both buttons sends the "both" action instead.
SideButton(thisBtn, otherBtn, key) {
    global chordTick
    keys := sbCur
    pressTick := A_TickCount
    if GetKeyState(otherBtn, "P") {
        chordTick := A_TickCount
        if keys.both != ""
            Send keys.both
        KeyWait thisBtn
        return
    }
    KeyWait thisBtn
    if chordTick >= pressTick
        return
    if keys.%key% != ""
        Send keys.%key%
}

; =============================================================================
;  Fast scroll
; =============================================================================
; Fast scroll works everywhere except over a drawing canvas: the drawing area of Revit,
; AutoCAD and similar CAD apps (detected, so their panels and dialogs still glide), and
; apps listed as canvas apps (Photoshop, Blender...), where Shift + wheel is left alone.
; Only IsCadApp() apps get the drawing-area check: other MFC apps (Foxit PDF...) use the same
; window classes for normal documents, which then could not fast scroll.
IsCadApp(exe) {
    static apps := ""
    if !apps {
        apps := Map(), apps.CaseSense := "Off"
        for e in ["Revit.exe", "acad.exe", "bricscad.exe", "zwcad.exe", "gcad.exe", "DraftSight.exe", "ARCHICAD.exe"]
            apps[e] := 1
    }
    return apps.Has(exe)
}

FastScrollAllowed() {
    if !cfg.fs.enabled
        return false
    try {
        MouseGetPos(, , &win, &ctl, 2)
        if ctl && SliderAt(ctl)         ; our own sliders: Shift + wheel moves them like the plain wheel (SliderWheel)
            return false
        return !OverCanvas(win, ctl)
    }
    return false
}

OverCanvas(win, ctl) {
    exe := WinGetProcessName(win)
    return cfg.fs.canvasMap.Has(exe) || REMOTE_APPS.Has(exe)
        || (IsCadApp(exe) && IsCadCanvas(ctl ? ctl : win))
}

; The window that should get scroll messages. Chromium/Electron apps (Chrome, Edge, VS Code,
; Teams, Claude...) put a transparent "Intermediate D3D Window" over their content that
; ignores them; their "Chrome_WidgetWin" window handles the wheel instead. In Chrome that is the
; top-level window; in WebView2 apps (WhatsApp, new Outlook...) it is a child inside the app.
WheelTarget(win, ctl) {
    if !ctl
        return win
    buf := Buffer(512)
    h := ctl
    while h {
        DllCall("GetClassName", "Ptr", h, "Ptr", buf, "Int", 256)
        if InStr(StrGet(buf), "Chrome_WidgetWin") = 1
            return h
        if h = win
            break
        h := DllCall("GetParent", "Ptr", h, "Ptr")
    }
    DllCall("GetClassName", "Ptr", ctl, "Ptr", buf, "Int", 256)    ; never throws (the window may be gone)
    if StrGet(buf) = "Intermediate D3D Window"
        return win
    return ctl
}

; A CAD drawing area is an MFC view window (class "AfxFrameOrView140u" in Revit 2024, seen in
; the debug log), or anything inside an MDIClient area (AutoCAD's drawing tabs).
; Uses raw API calls because #HotIf runs this on every Shift+wheel event.
IsCadCanvas(hwnd) {
    buf := Buffer(512)
    while hwnd {
        DllCall("GetClassName", "Ptr", hwnd, "Ptr", buf, "Int", 256)
        cls := StrGet(buf)
        if cls = "MDIClient" || InStr(cls, "AfxFrameOrView") = 1
            return true
        hwnd := DllCall("GetParent", "Ptr", hwnd, "Ptr")
    }
    return false
}

; Scrolls by posting a wheel message straight to the window under the mouse.
; It never passes through the mouse input stream, so it can't re-trigger this script's
; own wheel hotkeys (the earlier input-injection version did, which flooded the mouse
; queue: frozen cursor, no scrolling). Sub-notch steps keep it smooth.
FS_Wheel(delta) {
    CoordMode "Mouse", "Screen"
    MouseGetPos(&x, &y, &win, &ctl, 2)
    target := WheelTarget(win, ctl)
    if !target || !DllCall("IsWindow", "ptr", target) {     ; window closed mid-glide
        FS_Stop()
        return
    }
    ; A glide that started over a panel stops when the mouse moves onto a canvas.
    try {
        if OverCanvas(win, ctl) {
            FS_Log("stop: mouse moved onto a canvas")
            FS_Stop()
            return
        }
    }
    if fs.real || NeedsRealWheel(ctl ? ctl : win) {
        RealWheel(delta, "WheelUp", "WheelDown")
        if fs.real
            FS_Probe(Abs(delta))
        return
    }
    wp := (delta & 0xFFFF) << 16              ; high word = wheel delta, low word = no Shift/Ctrl
    lp := ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    ; Wait (max 60 ms) for the app to finish this step before the next one, so a slow app is
    ; never buried under queued scroll messages. If it can't keep up, stop gliding.
    r := 0
    ok := DllCall("SendMessageTimeout", "Ptr", target, "UInt", 0x020A, "UPtr", wp, "Ptr", lp
        , "UInt", 0x2, "UInt", 60, "UPtr*", &r)   ; 0x2 = SMTO_ABORTIFHUNG
    if !ok
        FS_Stop()
    else
        FS_Probe(Abs(delta))
}

; WinUI 3 apps (WhatsApp desktop, seen in the debug log as WhatsApp.Root.exe with
; "Microsoft.UI.Content.DesktopChildSiteBridge" under the mouse) read the wheel from the real
; input stream, so a posted wheel message does nothing there. They get real wheel input instead.
; Foxit PDF (BCGSoft toolkit, "BCGPTabWnd" under the mouse in the debug log) also ignores posted
; wheel messages: the glide ran but the page never moved.
NeedsRealWheel(hwnd) {
    try {
        if InStr(WinGetClass(hwnd), "Microsoft.UI.Content.") = 1
            return true
        exe := WinGetProcessName(hwnd)
        return InStr(exe, "Foxit") = 1 || cfg.fs.realMap.Has(exe)
    }
    return false
}

; ---- Apps that ignore posted wheel messages are found automatically ------------
; At the start of a glide, a small strip of the screen around the mouse is fingerprinted.
; If ~3 notches later nothing there has changed, the rest of the glide switches to real wheel
; input. If the strip then moves, the app is remembered in [FastScroll] realWheelApps.
; If neither moves (end of the page, a blank area), nothing is remembered.
FS_ProbeStart() {
    fs.real := false
    fs.probe := 0
    try {
        MouseGetPos(&x, &y, &win, &ctl, 2)
        exe := WinGetProcessName(win)
        FS_LASTUNDER[exe] := ctl ? WinGetClass(ctl) : WinGetClass(win)
        if NeedsRealWheel(ctl ? ctl : win)
            return
        fs.probe := {x: x, y: y, exe: exe, crc: RegionCrc(x, y), sent: 0, t: FS_Now(), stage: 1}
    }
}

FS_Probe(sent) {
    p := fs.probe
    if !p
        return
    p.sent += sent
    if p.sent < 360 || FS_Now() - p.t < 0.15        ; give the app ~3 notches and time to repaint
        return
    c := RegionCrc(p.x, p.y)
    if p.stage = 1 {
        if c != p.crc {                              ; it scrolls: all good
            fs.probe := 0
            return
        }
        FS_Log("probe: nothing moved, trying real wheel")
        fs.real := true
        p.stage := 2, p.crc := c, p.sent := 0, p.t := FS_Now()
        return
    }
    fs.probe := 0
    if c != p.crc {
        FS_Log("probe: real wheel works, remembering " p.exe)
        AddRealWheelApp(p.exe)
    } else
        FS_Log("probe: nothing moved either way")
}

; CRC of a 160 x 300 px screen area centred on (x, y).
RegionCrc(x, y) {
    w := 160, h := 300
    sdc := DllCall("GetDC", "ptr", 0, "ptr")
    mdc := DllCall("CreateCompatibleDC", "ptr", sdc, "ptr")
    bmp := DllCall("CreateCompatibleBitmap", "ptr", sdc, "int", w, "int", h, "ptr")
    old := DllCall("SelectObject", "ptr", mdc, "ptr", bmp, "ptr")
    DllCall("BitBlt", "ptr", mdc, "int", 0, "int", 0, "int", w, "int", h
        , "ptr", sdc, "int", x - w // 2, "int", y - h // 2, "uint", 0x00CC0020)   ; SRCCOPY
    DllCall("SelectObject", "ptr", mdc, "ptr", old, "ptr")
    bi := Buffer(40, 0)
    NumPut("uint", 40, bi, 0), NumPut("int", w, bi, 4), NumPut("int", -h, bi, 8)
    NumPut("ushort", 1, bi, 12), NumPut("ushort", 32, bi, 14)
    px := Buffer(w * h * 4, 0)
    DllCall("GetDIBits", "ptr", mdc, "ptr", bmp, "uint", 0, "uint", h, "ptr", px, "ptr", bi, "uint", 0)
    crc := DllCall("ntdll\RtlComputeCrc32", "uint", 0, "ptr", px, "uint", px.Size, "uint")
    DllCall("DeleteObject", "ptr", bmp)
    DllCall("DeleteDC", "ptr", mdc)
    DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
    return crc
}

; The real-wheel list is written straight to the .ini (never by SaveConfig), so an open
; settings window can't overwrite what was learned while it was open.
AddRealWheelApp(exe) {
    if exe = "" || cfg.fs.realMap.Has(exe)
        return
    cfg.fs.real.Push(exe), cfg.fs.realMap[exe] := true
    SaveRealWheelApps()
}

RemoveRealWheelApp(exe) {
    for i, e in cfg.fs.real
        if e = exe {
            cfg.fs.real.RemoveAt(i)
            break
        }
    try cfg.fs.realMap.Delete(exe)
    SaveRealWheelApps()
}

SaveRealWheelApps() {
    list := ""
    for e in cfg.fs.real
        list .= (list = "" ? "" : ",") e
    IniWrite(list, INI, "FastScroll", "realWheelApps")
}

; Real wheel input, whole notches only (sub-notch steps are saved up until they make a notch).
; AutoHotkey's own Send is used on purpose: its input is ignored by this script's hotkeys (so the
; glide can't feed itself, the old freeze), and it lifts the held Shift around the wheel so the
; app scrolls vertically instead of sideways.
RealWheel(delta, upKey, downKey) {
    static acc := 0
    acc += delta
    n := Integer(acc / 120)
    if !n
        return
    acc -= n * 120
    SendLevel 0
    Send "{" (n > 0 ? upKey : downKey) " " Abs(n) "}"
}

; Horizontal scroll by one notch (Ctrl + Shift + wheel).
; - Classic controls with their own horizontal scroll bar (lists, text boxes, a parent panel):
;   3 "line left / right" steps (WM_HSCROLL). Many of them ignore sideways-wheel input.
; - Everything else: real sideways-wheel input (like a tilt wheel / touchpad), which works in
;   apps that ignore posted messages. Send (not {Blind}) lifts the held Ctrl and Shift around it,
;   so the app sees a plain sideways scroll, not a zoom.
HScroll(dir) {
    if fs.running
        FS_Stop()                                 ; Ctrl added during a fast scroll: stop the glide
    CoordMode "Mouse", "Screen"
    MouseGetPos(, , &win, &ctl, 2)
    remote := false
    try remote := REMOTE_APPS.Has(WinGetProcessName(win))
    h := remote ? 0 : (ctl ? ctl : win)            ; remote desktop: only real input reaches the other PC
    while h {
        if DllCall("GetWindowLong", "Ptr", h, "Int", -16, "Int") & 0x100000 {   ; WS_HSCROLL
            Loop 3
                PostMessage(0x114, dir > 0 ? 1 : 0, 0, h)    ; WM_HSCROLL: SB_LINERIGHT / SB_LINELEFT
            return
        }
        if h = win
            break
        h := DllCall("GetParent", "Ptr", h, "Ptr")
    }
    SendLevel 0
    Send "{" (dir > 0 ? "WheelRight" : "WheelLeft") "}"
}

FS_Now() {
    static freq := 0
    if !freq
        DllCall("QueryPerformanceFrequency", "Int64*", &freq)
    t := 0
    DllCall("QueryPerformanceCounter", "Int64*", &t)
    return t / freq
}

FS_ShiftHeld() => GetKeyState("Shift", "P") || (FS_HOLDMS && (FS_Now() - fs.t0) * 1000 < FS_HOLDMS)

FS_UnderMouse() {
    MouseGetPos(, , &win, &ctl, 2)
    try return WinGetProcessName(win) " " (ctl ? WinGetClass(ctl) : WinGetClass(win))
    return "?"
}

FS_Log(msg) {
    if FS_DEBUG
        FS_LOGBUF.Push(Format("{:.4f}`t{}", FS_Now() - fs.t0, msg))
}

FS_Start(dir) {
    fs.t0 := FS_Now()
    FS_LOGBUF.Length := 0
    FS_Log("start dir=" dir " shiftP=" GetKeyState("Shift", "P") " under=" FS_UnderMouse())
    fs.gen += 1
    fs.v := dir * cfg.fs.boost
    fs.acc := 0
    fs.lastFwd := fs.t0
    fs.running := true
    FS_ProbeStart()
    Send "{Blind}{LShift up}{RShift up}"     ; app sees plain vertical wheel while gliding
    FS_Wheel(dir * 120)                       ; first notch lands immediately
    SetTimer FS_Loop, -1                      ; start the glide loop in its own thread
}

FS_Notch(dir) {
    now := FS_Now()
    if (fs.v > 0) != (dir > 0) {
        ; Free-spin / high-res wheels "bounce" backwards for a moment when they slow down.
        ; Only a reverse that comes clearly after the last forward movement stops the glide.
        FS_Log("reverse gap=" Round((now - fs.lastFwd) * 1000) "ms")
        if now - fs.lastFwd > 0.15
            FS_Stop()
        return
    }
    gap := now - fs.lastFwd
    fs.lastFwd := now
    if FS_ShiftHeld() {
        ; High-res wheels send many tiny events per notch: weight each by the time since the
        ; previous one, so speed follows how hard you flick, not how many events the mouse sends.
        w := Max(0.15, Min(1, gap / 0.03))
        fs.v += dir * cfg.fs.boost * w
        if Abs(fs.v) > cfg.fs.max
            fs.v := dir * cfg.fs.max
        FS_Log("boost w=" Round(w, 2) " v=" Round(fs.v, 1))
    } else
        FS_Wheel(dir * 120)
}

; Runs the glide at ~120 Hz. AHK's Sleep only manages ~15.6 ms steps (seen in the log),
; so each frame waits with 1 ms system sleeps until 8 ms have passed, and Sleep -1 lets
; the wheel/click hotkeys interrupt between frames.
; Each frame sends whatever has built up in small sub-notch amounts (12 = 1/10 notch), so
; apps with smooth/high-res scrolling (browsers, Office, WPF) glide instead of jumping by lines.
; Classic list/tree controls still move whole lines; that is how those controls scroll.
FS_Loop() {
    myGen := fs.gen
    DllCall("winmm\timeBeginPeriod", "UInt", 1)
    fs.last := FS_Now()
    while fs.running && fs.gen = myGen {
        while FS_Now() - fs.last < 0.008
            DllCall("Sleep", "UInt", 1)
        Sleep -1
        if !fs.running || fs.gen != myGen
            break
        if FS_Now() - fs.t0 > 8 {             ; safety: no glide lasts more than 8 s
            FS_Stop()
            break
        }
        now := FS_Now()
        dt := Min(now - fs.last, 0.1)
        fs.last := now
        keep := FS_ShiftHeld() ? cfg.fs.glideHeld : cfg.fs.glideRelease
        fs.v *= (keep / 100) ** dt
        if Abs(fs.v) < 1 {
            FS_Stop()
            break
        }
        fs.acc += fs.v * 120 * dt             ; 120 = one wheel notch
        if Abs(fs.acc) >= 12 {
            d := Integer(fs.acc / 12) * 12
            fs.acc -= d
            FS_Wheel(Max(-4800, Min(4800, d)))
            FS_Log("tick dt=" Round(dt * 1000, 1) "ms v=" Round(fs.v, 1) " send=" d)
        }
    }
    DllCall("winmm\timeEndPeriod", "UInt", 1)
}

FS_Stop(*) {
    if !fs.running
        return
    fs.v := 0, fs.acc := 0, fs.running := false
    ; Never press Shift for you: if you're still holding it, its own auto-repeat brings it
    ; back. If you're not, make sure it isn't left stuck down.
    if !GetKeyState("LShift", "P")
        Send "{Blind}{LShift up}"
    if !GetKeyState("RShift", "P")
        Send "{Blind}{RShift up}"
    FS_Log("stop")
    if FS_DEBUG {
        out := ""
        for line in FS_LOGBUF
            out .= line "`n"
        try FileDelete(DATA_DIR "\fastscroll-log.txt")
        FileAppend(out, DATA_DIR "\fastscroll-log.txt", "UTF-8")
    }
}

; =============================================================================
;  Config (INI)
; =============================================================================
Rd(sec, key, def) => IniRead(INI, sec, key, def)
NumOr(v, def) => IsNumber(v) ? Number(v) : def
Esc(s) => StrReplace(StrReplace(StrReplace(StrReplace(s, "\", "\\"), "`r`n", "`n"), "`r", "`n"), "`n", "\n")
Unesc(s) => StrReplace(StrReplace(StrReplace(s, "\\", Chr(1)), "\n", "`n"), Chr(1), "\")

LoadConfig() {
    c := {snippets: [], caps: {}, side: {}, fs: {}, win: {}, mic: {}}

    n := Rd("Snippets", "Count", "")
    if IsInteger(n) {
        Loop Integer(n) {
            t := Unesc(Rd("Snippets", A_Index "_Trigger", ""))
            if t != ""
                c.snippets.Push({trigger: t, text: Unesc(Rd("Snippets", A_Index "_Text", ""))})
        }
    } else {
        ; First run: two examples to edit in Settings.
        c.snippets.Push({trigger: "@@", text: "your.email@mail.com"})
        c.snippets.Push({trigger: "!!", text: "010xxxxxxxxxx"})
    }

    c.theme := Rd("General", "Theme", "auto")        ; auto / light / dark
    c.glass := Rd("General", "Glass", 1) = 1           ; frosted glass background, light or dark (on unless turned off)
    if c.theme = "glass"                               ; a short-lived test build had Glass as a 4th theme
        c.theme := "dark"
    c.accent := StrUpper(Rd("General", "Accent", "0090FF"))   ; accent colour: RRGGBB, or "windows" = Windows' own
    if c.accent = "WINDOWS"
        c.accent := "windows"
    else if !RegExMatch(c.accent, "^[0-9A-F]{6}$")             ; (also the colour names of a 2.2.0 test build)
        c.accent := "0090FF"
    c.mic.enabled := Rd("Mic", "Enabled", 1) = 1
    c.mic.keys := Rd("Mic", "Keys", "^{CapsLock}")
    if c.mic.keys = "^!{m}"                          ; the first test build's default (Ctrl + Alt + M)
        c.mic.keys := "^{CapsLock}"
    c.mic.mode := Rd("Mic", "Mode", "all") = "call" ? "call" : "all"   ; all microphones / only the call's
    c.mic.deafKeys := Rd("Mic", "DeafenKeys", "^+{CapsLock}")
    c.win.enabled := Rd("StartKey", "Enabled", 1) = 1
    c.win.toggle := "Shift", c.win.once := "CapsLock"
    for m in START_MODS() {
        if m[1] = Rd("StartKey", "Toggle", "Shift")
            c.win.toggle := m[1]
        if m[1] = Rd("StartKey", "Once", "CapsLock")
            c.win.once := m[1]
    }
    if c.win.toggle = c.win.once                     ; one key can't do both
        c.win.toggle := "Shift", c.win.once := "CapsLock"
    c.caps.enabled   := Rd("CapsLock", "Enabled", 1) = 1
    c.caps.shiftToggle := Rd("CapsLock", "ShiftToggle", 1) = 1
    c.caps.trigger   := "CapsLock"
    tr := Rd("CapsLock", "Trigger", "CapsLock")
    for t in TRIGGERS()
        if t[1] = tr
            c.caps.trigger := t[1]
    c.caps.wheelUp   := Rd("CapsLock", "wheelUp", "{Volume_Up}")
    c.caps.wheelDown := Rd("CapsLock", "wheelDown", "{Volume_Down}")
    c.caps.mButton   := Rd("CapsLock", "mButton", "{Media_Play_Pause}")
    c.caps.xButton2  := Rd("CapsLock", "xButton2", "{Media_Next}")
    c.caps.xButton1  := Rd("CapsLock", "xButton1", "{Media_Prev}")

    ; Side buttons: one row per app (back = undo, forward = redo, both = extra key).
    c.side.enabled := Rd("SideButtons", "Enabled", Rd("RevitButtons", "Enabled", 1)) = 1
    c.side.list := []
    n := Rd("SideButtons", "Count", "")
    if IsInteger(n) {
        Loop Integer(n) {
            a := Trim(Rd("SideButtons", A_Index "_App", ""))
            if a != ""
                c.side.list.Push({app: a, back: Rd("SideButtons", A_Index "_Back", "")
                    , fwd: Rd("SideButtons", A_Index "_Fwd", ""), both: Rd("SideButtons", A_Index "_Both", "")})
        }
    } else {
        for d in DefaultSideApps() {
            if d.app = "Revit.exe" {        ; keep keys set in the old Revit-only settings
                d.back := Rd("RevitButtons", "back", d.back)
                d.fwd  := Rd("RevitButtons", "fwd", d.fwd)
                d.both := Rd("RevitButtons", "both", d.both)
            }
            c.side.list.Push(d)
        }
    }
    c.side.apps := SideAppMap(c.side.list)

    c.fs.enabled      := Rd("FastScroll", "Enabled", 1) = 1
    fresh := Rd("General", "ConfigVersion", 1) < 3     ; older file -> take the new speed defaults
    c.fs.boost        := fresh ? 30  : NumOr(Rd("FastScroll", "boost", 30), 30)
    c.fs.max          := fresh ? 400 : NumOr(Rd("FastScroll", "max", 400), 400)
    c.fs.glideHeld    := fresh ? 60  : NumOr(Rd("FastScroll", "glideHeld", 60), 60)
    c.fs.glideRelease := fresh ? 3   : NumOr(Rd("FastScroll", "glideRelease", 3), 3)
    c.fs.hscroll      := Rd("FastScroll", "hscroll", 1) = 1
    ; Apps that are all canvas: fast scroll is off anywhere in them. (Replaces the old
    ; "exclude" list of apps where Shift + wheel scrolled sideways; Ctrl + Shift + wheel does that now.)
    defCanvas := "Photoshop.exe,Illustrator.exe,InDesign.exe,AfterFX.exe,Adobe Premiere Pro.exe,"
               . "blender.exe,3dsmax.exe,SketchUp.exe,Rhino.exe,Roamer.exe,Lumion.exe,Twinmotion.exe"
    c.fs.canvas := []
    c.fs.canvasMap := Map()
    c.fs.canvasMap.CaseSense := false
    for e in StrSplit(Rd("FastScroll", "canvasApps", defCanvas), ",") {
        e := Trim(e)
        if e != "" && !c.fs.canvasMap.Has(e) {
            c.fs.canvas.Push(e)
            c.fs.canvasMap[e] := true
        }
    }
    ; Apps that only scroll with real wheel input (learned automatically, see FS_Probe).
    c.fs.real := []
    c.fs.realMap := Map()
    c.fs.realMap.CaseSense := false
    for e in StrSplit(Rd("FastScroll", "realWheelApps", ""), ",") {
        e := Trim(e)
        if e != "" && !c.fs.realMap.Has(e) {
            c.fs.real.Push(e)
            c.fs.realMap[e] := true
        }
    }
    c.pad := PadLoad()                                 ; Numpad buttons
    return c
}

; Apps where undo / redo on the side buttons is useful. Adobe apps redo with Ctrl+Shift+Z
; (Ctrl+Y does something else there).
DefaultSideApps() {
    list := []
    for row in [["Revit.exe", "^{z}", "^{y}", "{Enter}"], ["acad.exe", "^{z}", "^{y}", "{Enter}"]
              , ["acadlt.exe", "^{z}", "^{y}", "{Enter}"], ["Rhino.exe", "^{z}", "^{y}", "{Enter}"]
              , ["SketchUp.exe", "^{z}", "^{y}", ""], ["3dsmax.exe", "^{z}", "^{y}", ""]
              , ["Roamer.exe", "^{z}", "^{y}", ""], ["Revu.exe", "^{z}", "^{y}", ""]
              , ["EXCEL.EXE", "^{z}", "^{y}", ""], ["WINWORD.EXE", "^{z}", "^{y}", ""]
              , ["POWERPNT.EXE", "^{z}", "^{y}", ""], ["ONENOTE.EXE", "^{z}", "^{y}", ""]
              , ["Photoshop.exe", "^{z}", "^+{z}", ""], ["Illustrator.exe", "^{z}", "^+{z}", ""]
              , ["InDesign.exe", "^{z}", "^+{z}", ""], ["mspaint.exe", "^{z}", "^{y}", ""]]
        list.Push({app: row[1], back: row[2], fwd: row[3], both: row[4]})
    return list
}

SideAppMap(list) {
    m := Map()
    m.CaseSense := false
    for e in list
        if e.app != "explorer.exe"         ; never in Explorer: Ctrl+Z there can undo file moves / deletes
            m[e.app] := e
    return m
}

SaveConfig(c) {
    if !FileExist(INI)
        FileAppend("[General]`n", INI, "UTF-16")   ; UTF-16 so any language saves correctly

    IniWrite(3, INI, "General", "ConfigVersion")
    IniWrite(c.theme, INI, "General", "Theme")
    IniWrite(c.glass ? 1 : 0, INI, "General", "Glass")
    IniWrite(c.accent, INI, "General", "Accent")
    try IniDelete(INI, "Snippets")
    IniWrite(c.snippets.Length, INI, "Snippets", "Count")
    for i, s in c.snippets {
        IniWrite(Esc(s.trigger), INI, "Snippets", i "_Trigger")
        IniWrite(Esc(s.text), INI, "Snippets", i "_Text")
    }

    IniWrite(c.mic.enabled ? 1 : 0, INI, "Mic", "Enabled")
    IniWrite(c.mic.keys, INI, "Mic", "Keys")
    IniWrite(c.mic.mode, INI, "Mic", "Mode")
    IniWrite(c.mic.deafKeys, INI, "Mic", "DeafenKeys")
    IniWrite(c.win.enabled ? 1 : 0, INI, "StartKey", "Enabled")
    IniWrite(c.win.toggle, INI, "StartKey", "Toggle")
    IniWrite(c.win.once, INI, "StartKey", "Once")
    IniWrite(c.caps.enabled ? 1 : 0, INI, "CapsLock", "Enabled")
    IniWrite(c.caps.shiftToggle ? 1 : 0, INI, "CapsLock", "ShiftToggle")
    IniWrite(c.caps.trigger, INI, "CapsLock", "Trigger")
    for k in ["wheelUp", "wheelDown", "mButton", "xButton2", "xButton1"]
        IniWrite(c.caps.%k%, INI, "CapsLock", k)

    try IniDelete(INI, "RevitButtons")      ; replaced by [SideButtons]
    try IniDelete(INI, "RevitCommand")      ; old setting (the Revit pk command was removed)
    try IniDelete(INI, "SideButtons")
    IniWrite(c.side.enabled ? 1 : 0, INI, "SideButtons", "Enabled")
    IniWrite(c.side.list.Length, INI, "SideButtons", "Count")
    for i, e in c.side.list {
        IniWrite(e.app, INI, "SideButtons", i "_App")
        IniWrite(e.back, INI, "SideButtons", i "_Back")
        IniWrite(e.fwd, INI, "SideButtons", i "_Fwd")
        IniWrite(e.both, INI, "SideButtons", i "_Both")
    }

    IniWrite(c.fs.enabled ? 1 : 0, INI, "FastScroll", "Enabled")
    for k in ["boost", "max", "glideHeld", "glideRelease"]
        IniWrite(c.fs.%k%, INI, "FastScroll", k)
    IniWrite(c.fs.hscroll ? 1 : 0, INI, "FastScroll", "hscroll")
    list := ""
    for e in c.fs.canvas
        list .= (list = "" ? "" : ",") e
    IniWrite(list, INI, "FastScroll", "canvasApps")
    try IniDelete(INI, "FastScroll", "exclude")
    PadSave(c.pad)
}

; =============================================================================
;  Numpad buttons (a Stream Deck on the numpad)
; =============================================================================
; With Num Lock off, Windows sends the numpad keys under their own names (NumpadEnd, NumpadClear,
; NumpadUp...), apart from the normal End, arrows and Home, so they can be taken without touching
; those. / * - + and Enter type the same with Num Lock on or off; they too are only taken while
; Num Lock is off. A key with nothing to do keeps its normal job (it is not taken at all).
; Each key has a tap list and a hold list of steps (PadStep), run top to bottom; a "toggle" key
; runs its tap list and its second list in turn. Settings > Numpad draws the pad (PadPage).

; id, hotkey, cap (drawn on the key), what it does with Num Lock off, column, row, width, height
PAD_KEYS() {
    static keys := 0
    if keys
        return keys
    keys := []
    for r in [["NumLock", "NumLock", "Num Lock", "", 1, 1, 1, 1]
            , ["Div", "NumpadDiv", "/", "Types /", 2, 1, 1, 1], ["Mult", "NumpadMult", "*", "Types *", 3, 1, 1, 1]
            , ["Sub", "NumpadSub", "-", "Types -", 4, 1, 1, 1]
            , ["7", "NumpadHome", "7", "Home", 1, 2, 1, 1], ["8", "NumpadUp", "8", "Up", 2, 2, 1, 1]
            , ["9", "NumpadPgUp", "9", "Page Up", 3, 2, 1, 1], ["Add", "NumpadAdd", "+", "Types +", 4, 2, 1, 2]
            , ["4", "NumpadLeft", "4", "Left", 1, 3, 1, 1], ["5", "NumpadClear", "5", "Nothing", 2, 3, 1, 1]
            , ["6", "NumpadRight", "6", "Right", 3, 3, 1, 1]
            , ["1", "NumpadEnd", "1", "End", 1, 4, 1, 1], ["2", "NumpadDown", "2", "Down", 2, 4, 1, 1]
            , ["3", "NumpadPgDn", "3", "Page Down", 3, 4, 1, 1], ["Enter", "NumpadEnter", "Enter", "Enter", 4, 4, 1, 2]
            , ["0", "NumpadIns", "0", "Insert", 1, 5, 2, 1], ["Dot", "NumpadDel", ".", "Delete", 3, 5, 1, 1]]
        keys.Push({id: r[1], hk: r[2], cap: r[3], normal: r[4], c: r[5], r: r[6], cw: r[7], rh: r[8]})
    return keys
}

PadKeyDef(id) {
    for kd in PAD_KEYS()
        if kd.id = id
            return kd
    return 0
}

PadKeyTitle(id) => "Numpad " PadKeyDef(id).cap

; Hotkey name ("NumpadEnd" or "NumpadEnd up") -> key id.
PadIdOf(name) {
    static ids := 0
    if !ids {
        ids := Map()
        for kd in PAD_KEYS()
            ids[kd.hk] := kd.id
    }
    name := RegExReplace(name, "i) up$")
    return ids.Has(name) ? ids[name] : ""
}

PadNewKey() => ({name: "", color: "", icon: 0, toggle: 0, tap: [], hold: [], tap2: []})

; A key read from the settings file (or cloned): every property there, of the right kind.
PadKeyFix(o) {
    if !IsObject(o) || o is Array
        return 0
    n := PadNewKey()
    for p in ["name", "color"]
        if o.HasOwnProp(p) && !IsObject(o.%p%)
            n.%p% := String(o.%p%)
    if !RegExMatch(n.color, "^[0-9A-Fa-f]{6}$")
        n.color := ""
    n.icon := o.HasOwnProp("icon") && IsNumber(o.icon) ? Integer(o.icon) : 0
    n.toggle := o.HasOwnProp("toggle") && o.toggle ? 1 : 0
    for p in ["tap", "hold", "tap2"]
        if o.HasOwnProp(p) && o.%p% is Array
            for s in o.%p%
                if IsObject(s) && !(s is Array) && s.HasOwnProp("k")
                    n.%p%.Push(s)
    return n
}

PadKeyUsed(key) => key && (key.tap.Length || key.hold.Length || (key.toggle && key.tap2.Length))

PadKeyClone(key) => PadKeyFix(PadParse(PadJson(key)))

; An "Open" step on the tap list set to close again ("tap2": the next press, "hold": holding the
; key). That takes the key's Second tap / When held. "" when none is.
PadCloseMode(key) {
    if !key
        return ""
    for s in key.tap
        if PadStepCloses(s)
            return PadField(s, "closeBy")
    return ""
}

; A step that opens something (an app, file or folder; websites; Switch to an app; a Windows
; Settings page; HK-Master settings) and is set to close it again.
PadStepCloses(s) {
    if PadField(s, "closeBy", "") = ""
        return false
    switch s.k {
        case "app", "web": return true
        case "window": return PadField(s, "what", "switch") = "switch"
        case "system": return PadField(s, "what", "lock") = "settings"
        case "hk": return PadField(s, "what", "settings") = "settings"
    }
    return false
}

; The windows of everything the key opens and closes again (empty when none is open).
PadClosable(key, id) {
    out := []
    for s in key.tap {
        if !PadStepCloses(s)
            continue
        switch s.k {
            case "app", "window":                      ; the file / folder / app's windows
                if (path := PadExpand(PadField(s, "path"))) != ""
                    for w in PadOpenWindows(path)
                        out.Push(w)
            case "web":                                  ; the browser window this key opened
                if PAD_WEBWIN.Has(id) && WinExist("ahk_id " PAD_WEBWIN[id])
                    out.Push(PAD_WEBWIN[id])
            case "system":                               ; Windows Settings
                for hw in WinGetList("Settings ahk_exe ApplicationFrameHost.exe")
                    try if WinGetStyle(hw) & 0x10000000
                        out.Push(hw)
                for hw in WinGetList("ahk_exe SystemSettings.exe")
                    try if WinGetTitle(hw) != "" && (WinGetStyle(hw) & 0x10000000)
                        out.Push(hw)
            case "hk":                                   ; our Settings: closed like its own X
                if SettingsGui
                    try out.Push(SettingsGui.Hwnd)
        }
    }
    return out
}

PadCloseKey(id, key) {
    if !(open := PadClosable(key, id)).Length
        return false
    if cfg.pad.notice
        PadNotice("Close: " PadKeyLabel(id, key), 0xE8BB)
    PadCloseAll(open, () => PadClosable(key, id))
    return true
}

; Closes everything in the list, then looks again until nothing is left: Explorer closes only
; one tab of a window at a time, so two tabs of the same folder need two rounds.
; Closes everything in the list, then looks again until nothing is left. Explorer closes a tab
; only while it is its window's tab in front (Quit on any other tab does nothing), so a window
; showing this folder in a tab that isn't in front is stepped to its next tab (Ctrl+Tab) and
; looked at again. Other tabs are never closed.
PadCloseAll(list, again) {
    loop 24 {
        n := list.Length
        back := PadCloseWindows(list)
        Sleep(400)
        if !(list := again()).Length
            return
        if !back.Count && list.Length >= n && !PadHasTabs(list)   ; an app asking to save: leave it be
            return
        for hw in back {                               ; this folder is open in a tab behind another
            try {
                WinActivate(hw)
                if WinWaitActive(hw, , 1)
                    Send("^{Tab}")
            }
        }
        if back.Count {
            Sleep(400)
            list := again()
            if !list.Length
                return
        }
    }
}

PadClone(p) {
    c := {enabled: p.enabled, guard: p.guard, typeApps: p.typeApps.Clone(), notice: p.notice, lockNotice: p.lockNotice, leds: p.leds, start: p.start, holdMs: p.holdMs, keys: Map()}
    for id, key in p.keys
        c.keys[id] := PadKeyClone(key)
    return c
}

PadLoad() {
    p := {keys: Map()}
    p.enabled := Rd("Numpad", "Enabled", 1) = 1
    p.guard := Rd("Numpad", "Guard", 1) = 1           ; Misclick Guard, on unless turned off
    p.typeApps := []                                    ; apps where the keys always type numbers
    for e in StrSplit(Rd("Numpad", "TypeApps", ""), "|")
        if Trim(e) != ""
            p.typeApps.Push(Trim(e))
    p.notice := Rd("Numpad", "Notice", 1) = 1
    p.lockNotice := Rd("Numpad", "LockNotice", 1) = 1
    p.leds := Rd("Numpad", "Leds", 1) = 1
    p.start := Rd("Numpad", "Start", "keep")
    if p.start != "numbers" && p.start != "buttons"
        p.start := "keep"
    p.holdMs := Min(2000, Max(200, NumOr(Rd("Numpad", "HoldMs", 400), 400)))
    if Rd("Numpad", "Saved", 0) != 1 {                ; first time: a few harmless examples
        PadStarter(p)
        return p
    }
    for kd in PAD_KEYS() {
        v := Rd("Numpad", "Key_" kd.id, "")
        if v != "" && kd.id != "NumLock" && (key := PadKeyFix(PadParse(v)))
            p.keys[kd.id] := key
    }
    return p
}

; The example layout of a fresh install: media on 7 8 9 / 4 5 6, Settings on /.
PadStarter(p) {
    for r in [["7", "Previous", "prev"], ["8", "Play / Pause", "play"], ["9", "Next", "next"]
            , ["4", "Volume -", "down"], ["5", "Mute", "mute"], ["6", "Volume +", "up"]] {
        key := PadNewKey()
        key.name := r[2]
        key.tap.Push({k: "media", what: r[3]})
        p.keys[r[1]] := key
    }
    key := PadNewKey()
    key.name := "HK-Master"
    key.tap.Push({k: "hk", what: "settings"})
    p.keys["Div"] := key
}

PadSave(p) {
    try IniDelete(INI, "Numpad")
    IniWrite(1, INI, "Numpad", "Saved")
    IniWrite(p.enabled ? 1 : 0, INI, "Numpad", "Enabled")
    IniWrite(p.guard ? 1 : 0, INI, "Numpad", "Guard")
    if p.typeApps.Length
        IniWrite(PadTypeAppsStr(p), INI, "Numpad", "TypeApps")
    IniWrite(p.notice ? 1 : 0, INI, "Numpad", "Notice")
    IniWrite(p.lockNotice ? 1 : 0, INI, "Numpad", "LockNotice")
    IniWrite(p.leds ? 1 : 0, INI, "Numpad", "Leds")
    IniWrite(p.start, INI, "Numpad", "Start")
    IniWrite(Round(p.holdMs), INI, "Numpad", "HoldMs")
    for id, key in p.keys
        if PadKeyUsed(key) || key.name != "" || key.color != "" || key.icon
            IniWrite(PadJson(key), INI, "Numpad", "Key_" id)
}

; The app a window belongs to. Store apps (Calculator, Photos, Settings...) are drawn inside a
; frame owned by ApplicationFrameHost.exe; the app's own process owns the frame's CoreWindow.
WinAppExe(hw) {
    exe := WinGetProcessName(hw)
    if exe = "ApplicationFrameHost.exe"
        for c in WinGetControlsHwnd(hw)
            try if WinGetClass(c) = "Windows.UI.Core.CoreWindow"
                return WinGetProcessName(c)
    return exe
}

PadTypeAppsStr(p) {
    s := ""
    for e in p.typeApps
        s .= (s = "" ? "" : "|") e
    return s
}

; The app in front is in the "Always type numbers" list.
PadTypeApp() {
    try {
        exe := WinAppExe(WinExist("A"))
        for e in cfg.pad.typeApps
            if e = exe
                return true
    }
    return false
}

PadSig(p) {
    s := p.enabled "|" p.guard "|" PadTypeAppsStr(p) "|" p.notice "|" p.lockNotice "|" p.leds "|" p.start "|" Round(p.holdMs)
    for id, key in p.keys
        if PadKeyUsed(key) || key.name != "" || key.color != "" || key.icon
            s .= "`n" id "=" PadJson(key)
    return s
}

; ---- A little JSON, for one key per line in the settings file -----------------
PadJson(v) {
    if v is Array {
        s := ""
        for x in v
            s .= (s = "" ? "" : ",") PadJson(x)
        return "[" s "]"
    }
    if IsObject(v) {
        s := ""
        for name, x in v.OwnProps()
            s .= (s = "" ? "" : ",") PadJsonStr(name) ":" PadJson(x)
        return "{" s "}"
    }
    if v is Number
        return String(v)
    return PadJsonStr(v)
}

PadJsonStr(s) {
    s := StrReplace(StrReplace(String(s), "\", "\\"), '"', '\"')
    s := StrReplace(StrReplace(StrReplace(s, "`r", "\r"), "`n", "\n"), "`t", "\t")
    return '"' s '"'
}

; Returns "" when the text isn't valid.
PadParse(s) {
    pos := 1, n := StrLen(s)
    try {
        v := Val()
        return v
    }
    return ""

    Val() {
        Ws()
        ch := SubStr(s, pos, 1)
        if ch = "{" {
            o := {}
            pos++, Ws()
            if SubStr(s, pos, 1) = "}" {
                pos++
                return o
            }
            Loop {
                Ws()
                name := Str()
                Ws()
                if SubStr(s, pos, 1) != ":"
                    throw Error("json")
                pos++
                o.%name% := Val()
                Ws()
                ch := SubStr(s, pos, 1), pos++
                if ch = "}"
                    return o
                if ch != ","
                    throw Error("json")
            }
        }
        if ch = "[" {
            a := []
            pos++, Ws()
            if SubStr(s, pos, 1) = "]" {
                pos++
                return a
            }
            Loop {
                a.Push(Val())
                Ws()
                ch := SubStr(s, pos, 1), pos++
                if ch = "]"
                    return a
                if ch != ","
                    throw Error("json")
            }
        }
        if ch = '"'
            return Str()
        if RegExMatch(s, "-?\d+(\.\d+)?", &m, pos) && m.Pos = pos {
            pos += m.Len
            return Number(m[0])
        }
        throw Error("json")
    }
    Str() {
        if SubStr(s, pos, 1) != '"'
            throw Error("json")
        pos++
        out := ""
        Loop {
            if pos > n
                throw Error("json")
            ch := SubStr(s, pos, 1), pos++
            if ch = '"'
                return out
            if ch = "\" {
                e := SubStr(s, pos, 1), pos++
                out .= e = "n" ? "`n" : e = "r" ? "`r" : e = "t" ? "`t" : e
            } else
                out .= ch
        }
    }
    Ws() {
        while pos <= n && InStr(" `t`r`n", SubStr(s, pos, 1))
            pos++
    }
}

; ---- Hotkeys -------------------------------------------------------------------
; (their globals, PAD_DOWN ... PAD_UI, are at the top of the script)

; Registered once; whether a key is taken is decided each time it is pressed (PadHot).
; S: they also work while the app is paused, but only on keys that can resume it (PadHot).
SetupPad() {
    HotIf(PadHot)
    for kd in PAD_KEYS() {
        if kd.id = "NumLock"
            continue
        Hotkey(kd.hk, PadDown.Bind(kd.id), "S")
        Hotkey(kd.hk " up", PadUp.Bind(kd.id), "S")
    }
    HotIf((*) => PAD_RUN.Count > 0)
    Hotkey("~Esc", (*) => PAD_RUN.Clear())                 ; Esc stops a list that is still waiting
    HotIf((*) => cfg.pad.enabled)
    Hotkey("~NumLock", (*) => SetTimer(PadLockShow, -80))
    HotIf()
    if cfg.pad.start = "numbers"
        SetNumLockState("On")
    else if cfg.pad.start = "buttons"
        SetNumLockState("Off")
}

PadHot(name) {
    if !cfg.pad.enabled || GetKeyState("NumLock", "T")
        return false
    id := PadIdOf(name)
    if A_IsSuspended                                        ; paused: only a key that can resume
        return cfg.pad.keys.Has(id) && PadHasPause(cfg.pad.keys[id])
    if PadEditing()
        return true
    if cfg.pad.typeApps.Length && PadTypeApp()             ; an "Always type numbers" app: every key types
        return true
    if cfg.pad.keys.Has(id) && PadKeyUsed(cfg.pad.keys[id])
        return true
    return cfg.pad.guard                                    ; no button: caught only so the Misclick Guard can type
}

PadHasPause(key) {
    for lst in [key.tap, key.hold, key.tap2]
        for s in lst
            if s.k = "hk" && s.HasOwnProp("what") && s.what = "pause"
                return true
    return false
}

; ---- Misclick Guard -------------------------------------------------------------
; With Num Lock off, a numpad key pressed while you are typing (the keyboard focus is in a text
; box, a document or a spreadsheet cell) is most likely a number you meant to type, so it types
; that number instead of running the button. On by default ([Numpad] Guard).
PadTyping() {
    static UIA := 0, focusCond := 0, slowHosts := Map()
    gti := Buffer(A_PtrSize = 8 ? 72 : 48, 0)
    NumPut("uint", gti.Size, gti)
    if !DllCall("GetGUIThreadInfo", "uint", 0, "ptr", gti)
        return false
    if NumGet(gti, 4, "uint") & 0x14                            ; a menu is open
        return false
    if NumGet(gti, A_PtrSize = 8 ? 48 : 28, "ptr") {            ; 1. a Windows text caret: classic boxes, Word...
        global GUARD_LAST := "a text caret"
        return true
    }
    fg := DllCall("GetForegroundWindow", "ptr")
    if !fg || DllCall("IsHungAppWindow", "ptr", fg) || WinGetPID(fg) = DllCall("GetCurrentProcessId")
        return false                                            ; (UI Automation on our own window could hang)
    hf := NumGet(gti, A_PtrSize = 8 ? 16 : 12, "ptr")           ; the window with the keyboard focus
    ; 2. Ask UI Automation which element really has the keyboard focus. Apps built on WPF (Revit),
    ;    WinUI or WebView2 (WhatsApp) only name their own panel, so look inside it for the element
    ;    that has the focus. Typing = that element takes text; lists, buttons, links, read-only
    ;    pages and drawing areas don't.
    el := 0, inner := 0
    try {
        if !UIA {
            UIA := ComObject("{e22ad333-b25f-460c-83d0-0581107395c9}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")
            v := Buffer(24, 0), NumPut("ushort", 11, v, 0), NumPut("short", -1, v, 8)   ; VARIANT_TRUE
            ComCall(23, UIA, "int", 30008, "ptr", v, "ptr*", &focusCond)               ; HasKeyboardFocus = true
        }
        ; Chromium (Chrome, Edge, WebView2, Electron) and Firefox switch their accessibility on only
        ; when first asked, and until then show just the window: ask again a moment later.
        lazy := RegExMatch(WinGetClass(fg), "^(Chrome_WidgetWin|MozillaWindowClass)")
            || (hf && RegExMatch(PadClassOf(hf), "^(Chrome_|MozillaWindowClass)"))
        loop lazy ? 6 : 1 {
            if el
                ObjRelease(el), el := 0
            ComCall(8, UIA, "ptr*", &el)                        ; IUIAutomation::GetFocusedElement
            if !el
                return false
            if !PadUiaProp(el, 30008) && focusCond && !slowHosts.Has(hf) {   ; only names the panel: find the focus inside
                inner := 0, t0 := A_TickCount
                ComCall(5, el, "int", 4, "ptr", focusCond, "ptr*", &inner)   ; FindFirst(descendants)
                if A_TickCount - t0 > 250                       ; a huge panel: don't search it again
                    slowHosts[hf] := true
                if inner
                    ObjRelease(el), el := inner, inner := 0
                else if !lazy && PadOpaqueBrowser(UIA, el) {     ; a web view that shows nothing inside
                    global GUARD_LAST := "a web view with nothing readable inside"
                    ; (not in Chromium windows: there an empty answer means its accessibility is still waking up)
                    ObjRelease(el), el := 0
                    return true
                }
            }
            ct := PadUiaProp(el, 30003)                         ; ControlType
            if ct != 50033                                      ; more than just a panel: done
                break
            if A_Index < 6
                Sleep(60)
        }
        global GUARD_LAST := "type " ct " " PadUiaProp(el, 30012) " (" PadUiaProp(el, 30024) ")"
        hasVal := PadUiaProp(el, 30043)                         ; the Value pattern is there
        ro := hasVal ? PadUiaProp(el, 30046) : ""               ; ... and is read-only
        edits := PadUiaProp(el, 30149)                          ; the TextEdit pattern: an editable text
        ObjRelease(el), el := 0
        if ct = 50004                                           ; Edit
            return !(hasVal && ro)
        if edits = 1 && !(hasVal && ro)
            return true
        if ct = 50030 || ct = 50029 || ct = 50003               ; Document, a spreadsheet cell, a combo box
            return hasVal && !ro
        ; 3. An app whose job is taking digits (a calculator, a dial pad): it has a button for
        ;    every digit 0 to 9, and reads the keys without any text box. (Not when a panel has the
        ;    focus: a drawing area such as Revit's, in a window too big to look through quickly.)
        if ct != 50033 && PadKeypad(UIA, fg) {
            global GUARD_LAST := "a keypad app (buttons for every digit)"
            return true
        }
    } catch {
        if el
            try ObjRelease(el)
    }
    return false
}

; The window has a button for each digit 0 to 9 (named "0".."9" or "Zero".."Nine", or with an
; automation id like Calculator's num7Button). Looks at most at 800 elements or 200 ms, and
; remembers the answer per window (yes: 1 minute, no: 10 minutes, too big to look through: for good).
PadKeypad(UIA, fg) {
    static seen := Map(), walker := 0, words := 0
    if !words {
        words := Map(), words.CaseSense := false
        for i, w in ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
            words[w] := i - 1
    }
    now := A_TickCount
    if seen.Has(fg) && now - seen[fg].t < seen[fg].keep
        return seen[fg].v
    if seen.Count > 40
        seen := Map()
    if !walker
        ComCall(14, UIA, "ptr*", &walker)                       ; ControlViewWalker (kept)
    root := 0
    ComCall(6, UIA, "ptr", fg, "ptr*", &root)                   ; ElementFromHandle
    found := Map(), stack := [], nodes := 0, slow := false
    if root
        stack.Push(root)
    while stack.Length {
        el := stack.Pop()
        if found.Count < 10 && !slow {
            if ++nodes > 800 || A_TickCount - now > 200
                slow := true
            else {
                try {
                    if PadUiaProp(el, 30003) = 50000 {          ; a button
                        nm := Trim(PadUiaProp(el, 30005))
                        if RegExMatch(nm, "^\d$")
                            found[Integer(nm)] := 1
                        else if words.Has(nm)
                            found[words[nm]] := 1
                        else if RegExMatch(PadUiaProp(el, 30011), "i)^(?:num|digit|key|btn|button)_?(\d)(?:_?button|btn)?$", &m)
                            found[Integer(m[1])] := 1
                    } else {
                        ch := 0
                        ComCall(4, walker, "ptr", el, "ptr*", &ch)      ; first child
                        kids := []
                        while ch {
                            kids.Push(ch), nx := 0
                            ComCall(6, walker, "ptr", ch, "ptr*", &nx)  ; next sibling
                            ch := nx
                        }
                        i := kids.Length                        ; keep the tree order
                        while i >= 1
                            stack.Push(kids[i--])
                    }
                }
            }
        }
        ObjRelease(el)
    }
    v := found.Count = 10
    seen[fg] := {v: v, t: now, keep: v ? 60000 : slow ? 0x7FFFFFFF : 600000}
    return v
}

PadClassOf(hw) {
    try return WinGetClass("ahk_id " hw)
    return ""
}

; A panel whose focus can't be seen because its content is a web view drawn without any
; accessibility (Revit's search panel is one): count it as typing. Looks only two levels down
; and only in small hosts, so a big window can't slow the key. Easy to drop: remove the one
; call in PadTyping.
PadOpaqueBrowser(UIA, el, depth := 2) {
    static tc := 0
    if !tc
        ComCall(21, UIA, "ptr*", &tc)                           ; CreateTrueCondition (kept)
    all := 0, n := 0, hit := false
    try {
        ComCall(6, el, "int", 2, "ptr", tc, "ptr*", &all)       ; FindAll(children)
        if all
            ComCall(3, all, "int*", &n)                         ; get_Length
        if n <= 8 {                                             ; a small host, not a whole window
            loop n {
                it := 0
                ComCall(4, all, "int", A_Index - 1, "ptr*", &it)
                if !it
                    continue
                if RegExMatch(PadUiaProp(it, 30012), "i)WebBrowser|WebView")
                    hit := true
                else if depth > 1 && PadOpaqueBrowser(UIA, it, depth - 1)
                    hit := true
                ObjRelease(it)
                if hit
                    break
            }
        }
    }
    if all
        ObjRelease(all)
    return hit
}

; One UI Automation property of an element (a number, true / false or text).
PadUiaProp(el, id) {
    v := Buffer(24, 0)
    ComCall(10, el, "int", id, "ptr", v)                        ; GetCurrentPropertyValue
    vt := NumGet(v, 0, "ushort")
    r := vt = 3 ? NumGet(v, 8, "int") : vt = 11 ? NumGet(v, 8, "short") != 0 : vt = 8 ? StrGet(NumGet(v, 8, "ptr")) : ""
    DllCall("oleaut32\VariantClear", "ptr", v)
    return r
}

; Remembers this press for "Report a wrong guess": no window titles, nothing typed.
PadGuardSeen(typing) {
    e := {time: FormatTime(, "HH:mm:ss"), exe: "?", win: "", focus: "", saw: GUARD_LAST, typed: typing}
    try {
        fg := WinExist("A")
        e.exe := WinAppExe(fg), e.win := WinGetClass(fg)
        if (hf := ControlGetFocus(fg))
            e.focus := WinGetClass(hf)
    }
    GUARD_SEEN.Push(e)
    if GUARD_SEEN.Length > 10
        GUARD_SEEN.RemoveAt(1)
}

; Types what the key has on it, as if Num Lock were on.
PadTypeKey(id) {
    static chars := Map("Div", "/", "Mult", "*", "Sub", "-", "Add", "+", "Dot", ".")
    if id = "Enter"
        Send("{Enter}")
    else
        SendText(chars.Has(id) ? chars[id] : id)
}
; Settings is in front on the Numpad page: a numpad key picks that key in the editor.
PadEditing() => IsObject(PAD_UI) && PAD_UI.shown && SettingsGui && WinActive("ahk_id " SettingsGui.Hwnd)

PadDown(id, *) {
    if PAD_DOWN.Has(id) {                                   ; auto-repeat while it is held
        st := PAD_DOWN[id]
        if A_TickCount - st.last < 1100 {
            st.last := A_TickCount
            return
        }
        PAD_DOWN.Delete(id)                                 ; its "up" was missed: a new press
    }
    st := {held: false, last: A_TickCount}
    PAD_DOWN[id] := st
    if PadEditing() {
        st.held := true
        PAD_UI.pick.Call(id)
        return
    }
    always := PadTypeApp()                                  ; an "Always type numbers" app
    if always || cfg.pad.guard {                            ; Misclick Guard: typing, so type the number
        wasCritical := A_IsCritical                         ; (the check can wait a moment for a browser: the
        Critical                                            ;  key's release waits until it is done)
        global GUARD_LAST := always ? "always-type list" : ""
        typing := always || PadTyping()
        PadGuardSeen(typing)
        if typing {
            st.held := true
            if PAD_DOWN.Has(id) && PAD_DOWN[id] = st
                PAD_DOWN.Delete(id)                         ; (so a held key repeats like a normal one)
        }
        Critical(wasCritical)                               ; (only now: the release may run at once and must
        if typing {                                         ;  find this press already settled)
            PadTypeKey(id)
            return
        }
    }
    if !cfg.pad.keys.Has(id) || !PadKeyUsed(cfg.pad.keys[id]) {   ; no button (caught for the guard): its normal job
        st.held := true
        if PAD_DOWN.Has(id) && PAD_DOWN[id] = st
            PAD_DOWN.Delete(id)
        Send("{Blind}{" PadKeyDef(id).hk "}")
        return
    }
    key := cfg.pad.keys[id]
    if PAD_RUN.Has(id) {                                    ; still running: this press stops it
        PAD_RUN.Delete(id)
        st.held := true
        PadNotice("Stopped: " PadKeyLabel(id, key), 0xE71A)
        return
    }
    if (rs := PadRepeatStep(key)) {                          ; volume up / down that keeps going while held
        st.held := true
        PadMedia(rs)
        SetTimer(PadRepeatTick.Bind(id, st, rs), -350)
        return
    }
    if !key.hold.Length && PadCloseMode(key) != "hold" {    ; nothing on hold: run at once
        st.held := true
        PadTap(id, key)
        return
    }
    SetTimer(PadHoldCheck.Bind(id, st), -cfg.pad.holdMs)
}

; A key whose press is one "Volume up / down" step set to keep going: that step, else 0.
PadRepeatStep(key) {
    if key.tap.Length != 1 || (key.toggle && key.tap2.Length)
        return 0
    s := key.tap[1]
    w := PadField(s, "what", "")
    return s.k = "media" && (w = "up" || w = "down") && PadField(s, "repeat", 0) ? s : 0
}

; Every 50 ms while the key is still down (after a first 0.35 s, like a keyboard's own repeat).
PadRepeatTick(id, st, s) {
    if !PAD_DOWN.Has(id) || PAD_DOWN[id] != st
        return
    PadMedia(s)
    SetTimer(PadRepeatTick.Bind(id, st, s), -50)
}

PadHoldCheck(id, st) {
    if !PAD_DOWN.Has(id) || PAD_DOWN[id] != st || st.held || !cfg.pad.keys.Has(id)
        return
    st.held := true
    key := cfg.pad.keys[id]
    if PadCloseMode(key) = "hold" {                         ; holding closes what the key opened
        PadCloseKey(id, key)
        return
    }
    PadStart(id, key.hold, PadKeyLabel(id, key) " (hold)", PadKeyGlyph(key, key.hold))
}

PadUp(id, *) {
    if !PAD_DOWN.Has(id)
        return
    st := PAD_DOWN[id]
    PAD_DOWN.Delete(id)
    if !st.held && cfg.pad.keys.Has(id)
        PadTap(id, cfg.pad.keys[id])
}

; A tap: the tap list; on a toggle key, every second tap runs the second list.
PadTap(id, key) {
    steps := key.tap
    if PadCloseMode(key) = "tap2" {                         ; open: this press closes it
        if !PadCloseKey(id, key)
            PadStart(id, steps, PadKeyLabel(id, key), PadKeyGlyph(key, steps))
        return
    }
    if key.toggle && key.tap2.Length {
        second := PAD_TOG.Has(id) && PAD_TOG[id]
        PAD_TOG[id] := !second
        if second
            steps := key.tap2
    }
    PadStart(id, steps, PadKeyLabel(id, key), PadKeyGlyph(key, steps))
}

; Runs the steps in their own thread, so the hotkey is free at once.
PadStart(id, steps, label, glyph := 0xE80A, notice := true) {
    if !steps.Length
        return
    if notice && cfg.pad.notice && !PadOwnNotice(steps)
        PadNotice(label, glyph)
    SetTimer(PadRunSteps.Bind(id, steps), -1)
}

PadRunSteps(id, steps) {
    global PAD_GEN
    run := ++PAD_GEN
    waits := false
    for s in steps
        if s.k = "wait"
            waits := true
    if waits
        PAD_RUN[id] := run
    for s in steps {
        if waits && !(PAD_RUN.Has(id) && PAD_RUN[id] = run)
            break                                           ; stopped (Esc or the key again)
        try PadStep(s, id, run)
        catch as e
            PadNotice("Couldn't: " PadStepText(s), 0xE783)
    }
    if PAD_RUN.Has(id) && PAD_RUN[id] = run
        PAD_RUN.Delete(id)
}

PadNotice(text, glyph := 0xE80A) => MicOsd(false, text, glyph)

; Steps that already show something themselves: media and volume keys (Windows' own volume /
; media flyout), the microphone and deafen notices, HK-Master's own. No second notice for them.
PadOwnNotice(steps) {
    for st in steps
        if st.k != "media" && st.k != "hk"
            return false
    return true
}

; The key's name, else what its first step does.
PadKeyLabel(id, key) {
    if key.name != ""
        return key.name
    for lst in [key.tap, key.hold]
        if lst.Length
            return PadStepText(lst[1])
    return PadKeyTitle(id)
}

; ---- Steps -----------------------------------------------------------------------
; kind, name in the Add step menu, icon (Windows' icon font)
PAD_KINDS() => [["web", "Open websites", 0xE774], ["app", "Open an app, file or folder", 0xE8E5]
    , ["close", "Close an app, file or folder", 0xE8BB], ["keys", "Press a shortcut", 0xE765], ["text", "Type text", 0xE8D2]
    , ["media", "Media and volume", 0xE768], ["sound", "Play a sound", 0xE8D6]
    , ["say", "Say something out loud", 0xE7F5], ["window", "Window", 0xE8A7]
    , ["system", "System", 0xE7E8], ["cmd", "Run a command", 0xE756]
    , ["wait", "Wait", 0xE916], ["hk", "HK-Master", 0xE713]]

PadKindName(kind) {
    for kd in PAD_KINDS()
        if kd[1] = kind
            return kd[2]
    return kind
}

; The fields of each kind of step (the step dialog is built from these).
; type: line, multi, path, num, drop (items / vals), check, keys. when: [field, value] = shown
; only while that drop-down has that value.
PadFields(kind) {
    switch kind {
        case "web":
            return [{f: "urls", type: "multi", label: "Links, one per line", h: 100, def: ""}
                , {f: "browser", type: "drop", label: "Browser", def: "default"
                    , items: ["Default browser", "Chrome", "Edge", "Firefox"], vals: ["default", "chrome", "edge", "firefox"]}
                , {f: "newWin", type: "check", label: "All in a new window", def: 0}
                , {f: "closeBy", type: "drop", label: "Close it again by", def: ""
                    , items: ["Not closing it (just open)", "Pressing the key again", "Holding the key"], vals: ["", "tap2", "hold"]
                    , note: "Opens them in their own window so it can be closed."}]
        case "app":
            return [{f: "path", type: "path", label: "App, file or folder", def: "", mode: "any"}
                , {f: "args", type: "line", label: "Arguments (optional)", def: ""}
                , {f: "show", type: "drop", label: "Window", def: "normal"
                    , items: ["Normal", "Minimised", "Maximised"], vals: ["normal", "min", "max"]}
                , {f: "again", type: "drop", label: "If it's already open", def: "front"
                    , items: ["Bring it to the front", "Open another one"], vals: ["front", "new"]}
                , {f: "admin", type: "check", label: "Run as administrator", def: 0}
                , {f: "closeBy", type: "drop", label: "Close it again by", def: ""
                    , items: ["Not closing it (just open)", "Pressing the key again", "Holding the key"], vals: ["", "tap2", "hold"]
                    , note: "This takes the key's Second tap or When held."}]
        case "close":
            return [{f: "path", type: "path", label: "App, file or folder", def: "", mode: "any"
                , note: "Closes that app's windows, that folder's Explorer window or tab, or the window with that file."}]
        case "keys":
            return [{f: "keys", type: "keys", label: "Shortcut", def: "", note: "Click the box and press the keys. Sent to the window in front."}]
        case "text":
            return [{f: "text", type: "multi", label: "Text", h: 120, def: "", note: "Fill-ins: {date}  {time}  {clipboard}"}]
        case "media":
            return [{f: "what", type: "drop", label: "Action", def: "play"
                    , items: ["Play / pause", "Next track", "Previous track", "Stop", "Volume up", "Volume down"
                        , "Mute / unmute", "Set the volume", "Microphone on / off", "Deafen the call"]
                    , vals: ["play", "next", "prev", "stop", "up", "down", "mute", "set", "mic", "deafen"]}
                , {f: "vol", type: "num", label: "Volume (%)", def: 50, when: ["what", "set"]}
                , {f: "repeat", type: "check", label: "Holding the key keeps changing the volume", def: 1, when: ["what", ["up", "down"]]
                    , note: "Then the key's When held list isn't used."}]
        case "sound":
            return [{f: "path", type: "path", label: "Sound file", def: "", mode: "sound"}
                , {f: "vol", type: "num", label: "Volume (%)", def: 100}
                , {f: "stop", type: "check", label: "Pressing the key again stops it", def: 1}]
        case "say":
            return [{f: "text", type: "multi", label: "Words to say", h: 80, def: "", note: "Read out by Windows' own voice."}]
        case "window":
            return [{f: "what", type: "drop", label: "Action", def: "switch"
                    , items: ["Switch to an app", "Minimise", "Maximise / restore", "Keep on top (on / off)", "Move to the next screen", "Close"]
                    , vals: ["switch", "min", "max", "top", "next", "close"]}
                , {f: "path", type: "path", label: "App", def: "", mode: "exe", when: ["what", "switch"]
                    , note: "Starts it if it isn't open. The others act on the window in front."}
                , {f: "closeBy", type: "drop", label: "Close it again by", def: ""
                    , items: ["Not closing it (just open)", "Pressing the key again", "Holding the key"], vals: ["", "tap2", "hold"], when: ["what", "switch"]
                    , note: "This takes the key's Second tap or When held."}]
        case "system":
            return [{f: "what", type: "drop", label: "Action", def: "lock"
                    , items: ["Lock the PC", "Sleep", "Screenshot (snip)", "Show the desktop", "Open a Windows Settings page", "Empty the Recycle Bin"]
                    , vals: ["lock", "sleep", "snip", "desktop", "settings", "bin"]}
                , {f: "page", type: "drop", label: "Settings page", def: "sound", when: ["what", "settings"]
                    , items: ["Sound", "Display", "Bluetooth & devices", "Wi-Fi", "Apps", "Default apps", "Mouse", "Power", "Personalisation", "Windows Update"]
                    , vals: ["sound", "display", "bluetooth", "network-wifi", "appsfeatures", "defaultapps", "mousetouchpad", "powersleep", "personalization", "windowsupdate"]}
                , {f: "closeBy", type: "drop", label: "Close it again by", def: ""
                    , items: ["Not closing it (just open)", "Pressing the key again", "Holding the key"], vals: ["", "tap2", "hold"], when: ["what", "settings"]
                    , note: "This takes the key's Second tap or When held."}]
        case "cmd":
            return [{f: "line", type: "multi", label: "Command", h: 80, def: ""}
                , {f: "shell", type: "drop", label: "Run it in", def: "cmd", items: ["Command Prompt", "PowerShell"], vals: ["cmd", "ps"]}
                , {f: "hidden", type: "check", label: "Hidden (no window)", def: 1}]
        case "wait":
            return [{f: "sec", type: "num", label: "Seconds", def: 1, note: "Esc, or the same key again, stops the rest."}]
        case "hk":
            return [{f: "what", type: "drop", label: "Action", def: "settings"
                    , items: ["Open HK-Master settings", "Pause / resume all shortcuts", "Fast scroll on / off", "Start key on / off"]
                    , vals: ["settings", "pause", "fastscroll", "startkey"]}
                , {f: "closeBy", type: "drop", label: "Close it again by", def: ""
                    , items: ["Not closing it (just open)", "Pressing the key again", "Holding the key"], vals: ["", "tap2", "hold"], when: ["what", "settings"]
                    , note: "This takes the key's Second tap or When held."}]
    }
    return []
}

; The name a drop-down shows for a step's value.
PadItem(kind, f, val) {
    for fd in PadFields(kind)
        if fd.f = f && fd.HasOwnProp("vals")
            for i, v in fd.vals
                if v = val
                    return fd.items[i]
    return val
}

PadField(s, f, def := "") => s.HasOwnProp(f) ? s.%f% : def

; One line per step, in plain words ("Open Revit", "Wait 3 s"), and how it closes again.
PadStepText(s) {
    c := PadStepCloses(s) ? PadField(s, "closeBy", "") : ""
    return PadStepWords(s) (c = "tap2" ? ", press again to close" : c = "hold" ? ", hold to close" : "")
}

PadStepWords(s) {
    switch s.k {
        case "web":
            urls := PadUrls(PadField(s, "urls"))
            if !urls.Length
                return "Open websites"
            host := RegExReplace(urls[1], "i)^[a-z][a-z0-9+.-]*://(www\.)?")
            host := RegExReplace(host, "[/?#].*$")
            return "Open " host (urls.Length > 1 ? " + " (urls.Length - 1) " more" : "")
        case "app":
            return "Open " PadFileName(PadField(s, "path")) (PadField(s, "admin", 0) ? " (as admin)" : "")
        case "close":
            return "Close " PadFileName(PadField(s, "path"))
        case "keys":
            return "Press " PrettyKeys(PadField(s, "keys"))
        case "text":
            return "Type " PadQuote(PadField(s, "text"))
        case "media":
            w := PadField(s, "what", "play")
            return w = "set" ? "Volume " Round(NumOr(PadField(s, "vol"), 50)) "%"
                : PadItem("media", "what", w) ((w = "up" || w = "down") && PadField(s, "repeat", 0) ? " (hold: keeps going)" : "")
        case "sound":
            return "Play " PadFileName(PadField(s, "path"))
        case "say":
            return "Say " PadQuote(PadField(s, "text"))
        case "window":
            w := PadField(s, "what", "switch")
            return w = "switch" ? "Switch to " PadFileName(PadField(s, "path")) : PadItem("window", "what", w)
        case "system":
            w := PadField(s, "what", "lock")
            return w = "settings" ? "Settings: " PadItem("system", "page", PadField(s, "page", "sound")) : PadItem("system", "what", w)
        case "cmd":
            return "Run " PadQuote(PadField(s, "line"))
        case "wait":
            return "Wait " PadField(s, "sec", 1) " s"
        case "hk":
            return PadItem("hk", "what", PadField(s, "what", "settings"))
    }
    return s.k
}

PadQuote(t) {
    t := Trim(RegExReplace(t, "\s+", " "))
    return '"' (StrLen(t) > 28 ? SubStr(t, 1, 27) "…" : t) '"'
}

PadFileName(p) {
    p := RTrim(p, "\/")
    SplitPath(p, , , , &stem)
    return stem != "" ? stem : p
}

PadUrls(text) {
    out := []
    for u in StrSplit(text, "`n", "`r") {
        u := Trim(u)
        if u = ""
            continue
        if !RegExMatch(u, "i)^[a-z][a-z0-9+.-]*:")
            u := "https://" u
        out.Push(u)
    }
    return out
}

; The icon a key shows: its own, else one for its first step.
PadKeyGlyph(key, steps := 0) {
    if key && key.icon
        return key.icon
    if !steps
        steps := key && key.tap.Length ? key.tap : (key ? key.hold : [])
    return steps.Length ? PadStepGlyph(steps[1]) : 0xE80A
}

PadStepGlyph(s) {
    static media := Map("play", 0xE768, "next", 0xE893, "prev", 0xE892, "stop", 0xE71A, "up", 0xE995, "down", 0xE993
        , "mute", 0xE74F, "set", 0xE767, "mic", 0xE720, "deafen", 0xE7F6)
    static sys := Map("lock", 0xE72E, "sleep", 0xE708, "snip", 0xE722, "desktop", 0xE7F4, "settings", 0xE713, "bin", 0xE74D)
    static win := Map("switch", 0xE8A7, "min", 0xE921, "max", 0xE922, "top", 0xE718, "next", 0xE7F4, "close", 0xE8BB)
    static hk := Map("settings", 0xE713, "pause", 0xE769, "fastscroll", 0xE8CB, "startkey", 0xE765)
    w := PadField(s, "what", "")
    switch s.k {
        case "media":
            if media.Has(w)
                return media[w]
        case "system":
            if sys.Has(w)
                return sys[w]
        case "window":
            if win.Has(w)
                return win[w]
        case "hk":
            if hk.Has(w)
                return hk[w]
    }
    for kd in PAD_KINDS()
        if kd[1] = s.k
            return kd[3]
    return 0xE80A
}

; The icons a key can be given by hand (Settings > Numpad > Icon).
PAD_ICONS() => [["Automatic", 0], ["Star", 0xE734], ["Heart", 0xEB51], ["Home", 0xE80F], ["Mail", 0xE715]
    , ["Folder", 0xE8B7], ["Globe", 0xE774], ["Music", 0xE8D6], ["Video", 0xE714], ["Camera", 0xE722]
    , ["Calendar", 0xE787], ["Phone", 0xE717], ["Chat", 0xE8BD], ["Code", 0xE943], ["Game", 0xE7FC]
    , ["Light bulb", 0xEA80], ["Flag", 0xE7C1], ["Pin", 0xE718], ["Cloud", 0xE753], ["Lock", 0xE72E]
    , ["Power", 0xE7E8], ["Settings", 0xE713], ["Keyboard", 0xE765], ["Microphone", 0xE720]]

; Runs one step. id / run: to stop a wait when the key is pressed again or Esc.
PadStep(s, id, gen) {
    switch s.k {
        case "web":
            if PadStepCloses(s)
                PadWebOwn(s, id)
            else
                PadWeb(s)
        case "app":
            path := PadExpand(PadField(s, "path"))
            if path = ""
                throw Error("no path")
            if PadAgain(s) = "front" && (open := PadOpenWindows(path)).Length {
                PadFront(open[1])
                return
            }
            target := (InStr(path, " ") ? '"' path '"' : path) (PadField(s, "args") != "" ? " " PadField(s, "args") : "")
            if PadField(s, "admin", 0)
                target := "*RunAs " target
            SplitPath(path, , &dir)
            sh := PadField(s, "show", "normal")
            Run(target, DirExist(dir) ? dir : "", sh = "min" ? "Min" : sh = "max" ? "Max" : "")
        case "close":
            path := PadExpand(PadField(s, "path"))
            if path = ""
                throw Error("no path")
            PadCloseAll(PadOpenWindows(path), () => PadOpenWindows(path))   ; not open: nothing to do
        case "keys":
            if PadField(s, "keys") = ""
                throw Error("no keys")
            Send(PadField(s, "keys"))
        case "text":
            PadType(PadFill(PadField(s, "text")))
        case "media":
            PadMedia(s)
        case "sound":
            PadSound(s, id)
        case "say":
            PadSay(PadFill(PadField(s, "text")))
        case "window":
            PadWindow(s)
        case "system":
            switch PadField(s, "what", "lock") {
                case "lock": DllCall("LockWorkStation")
                case "sleep": DllCall("PowrProf\SetSuspendState", "int", 0, "int", 0, "int", 0)
                case "snip": Send("#+s")
                case "desktop": Send("#d")
                case "settings": Run("ms-settings:" PadField(s, "page", "sound"))
                case "bin": DllCall("shell32\SHEmptyRecycleBinW", "ptr", 0, "ptr", 0, "uint", 0)   ; Windows asks first
            }
        case "cmd":
            line := PadField(s, "line")
            if Trim(line) = ""
                throw Error("no command")
            hide := PadField(s, "hidden", 1)
            home := EnvGet("USERPROFILE")
            if PadField(s, "shell", "cmd") = "ps"
                Run("powershell.exe -NoProfile -ExecutionPolicy Bypass " (hide ? "" : "-NoExit ") "-EncodedCommand " PadB64(line), home, hide ? "Hide" : "")
            else
                Run(A_ComSpec (hide ? " /c " : " /k ") '"' StrReplace(line, "`n", " & ") '"', home, hide ? "Hide" : "")
        case "wait":
            ends := A_TickCount + Round(NumOr(PadField(s, "sec", 1), 1) * 1000)
            while A_TickCount < ends {
                if !(PAD_RUN.Has(id) && PAD_RUN[id] = gen)
                    return
                Sleep(Min(50, ends - A_TickCount))
            }
        case "hk":
            switch PadField(s, "what", "settings") {
                case "settings": ShowSettings()
                case "pause":
                    Suspend(-1)
                    try A_TrayMenu.ToggleCheck("Pause all shortcuts")
                    FS_Stop()
                    PadNotice(A_IsSuspended ? "All shortcuts paused" : "Shortcuts on again", A_IsSuspended ? 0xE769 : 0xE768)
                case "fastscroll":
                    cfg.fs.enabled := !cfg.fs.enabled
                    IniWrite(cfg.fs.enabled ? 1 : 0, INI, "FastScroll", "Enabled")
                    PadNotice(cfg.fs.enabled ? "Fast scroll on" : "Fast scroll off", 0xE8CB)
                case "startkey":
                    if cfg.win.enabled
                        StartKeySwitch()
            }
    }
}

; An "open" step whose app, folder or file is already open: close it (default), bring it to
; the front, or open another one. Steps from before this choice had "focus" (front / new).
PadAgain(s) {
    a := PadField(s, "again", "")
    if a = "front" || a = "new"
        return a
    if a = "close"                                     ; a short-lived test build: close is its own step now
        return "front"
    return PadField(s, "focus", 1) ? "front" : "new"
}

; A folder or file path in its full, long form (C:\Users\ENG-KA~1\.. -> C:\Users\Eng-Karim Osama\..),
; so two spellings of the same place compare equal. A mapped network drive becomes its share
; (S:\x -> \\server\share\x): Explorer shows folders opened through S: by their share path.
; Unchanged if Windows can't resolve it.
PadLongPath(p) {
    buf := Buffer(4096 * 2)
    if DllCall("GetFullPathNameW", "str", p, "uint", 4096, "ptr", buf, "ptr", 0, "uint")
        p := StrGet(buf)
    if DllCall("GetLongPathNameW", "str", p, "ptr", buf, "uint", 4096, "uint")
        p := StrGet(buf)
    if RegExMatch(p, "^([A-Za-z]:)(.*)$", &m) {
        n := 4096
        if DllCall("mpr\WNetGetConnectionW", "str", m[1], "ptr", buf, "uint*", &n, "uint") = 0
            p := RTrim(StrGet(buf), "\") m[2]
    }
    return RTrim(p, "\")
}

; The windows showing this app (.exe), folder (an Explorer window or tab: its Shell object, so
; only that tab closes) or file (a window whose title has the file's name). [] when none.
PadOpenWindows(path) {
    out := []
    path := RTrim(path, "\")
    if DirExist(path) {
        want := StrLower(PadLongPath(path))            ; %TEMP% can be C:\Users\ENG-KA~1\...: Explorer shows the long form
        try for w in ComObject("Shell.Application").Windows {
            try {
                if StrLower(PadLongPath(RTrim(w.Document.Folder.Self.Path, "\"))) = want
                    out.Push(w)
            }
        }
        return out
    }
    SplitPath(path, &name, , &ext, &stem)
    me := DllCall("GetCurrentProcessId")
    isExe := ext = "exe"
    if !isExe && StrLen(stem) < 3                      ; too short to find by title
        return out
    for hw in WinGetList(isExe ? "ahk_exe " name : "") {
        try {
            if WinGetPID(hw) = me || !(WinGetStyle(hw) & 0x10000000) || (WinGetExStyle(hw) & 0x80)   ; hidden / tool windows
                || DllCall("GetWindow", "ptr", hw, "uint", 4, "ptr")      ; owned: a dialog ("Save changes?") stays
                continue
            t := WinGetTitle(hw)
            if t = "" || (!isExe && !InStr(t, stem))
                continue
            out.Push(hw)
        }
    }
    return out
}

; Closes the windows in the list. Explorer gives one Shell object per tab: a window showing only
; this folder is closed (WinClose); in a window with more tabs, Quit does nothing, so the tab is
; closed with Ctrl+W while it is the window's tab in front (one per window per call). Windows
; where this folder is only in tabs behind others are given back (hwnd -> 1) for PadCloseAll to
; step through. Other tabs are never closed.
PadCloseWindows(list) {
    back := Map(), seen := Map(), tabs := Map()
    try for x in ComObject("Shell.Application").Windows   ; how many tabs each window has
        try tabs[x.HWND] := (tabs.Has(x.HWND) ? tabs[x.HWND] : 0) + 1
    for w in list {
        if !IsObject(w) {
            try WinClose(w)
            continue
        }
        hw := 0
        try hw := w.HWND
        if !hw || seen.Has(hw)
            continue
        seen[hw] := 1
        if !tabs.Has(hw) || tabs[hw] <= 1 {            ; a window with just this folder (Quit can fail
            try WinClose(hw)                           ; once a window has had tabs)
            continue
        }
        front := 0                                     ; this window's tab in front (its top tab window)
        try front := ControlGetHwnd("ShellTabWindowClass1", "ahk_id " hw)
        hit := false
        for v in list
            try if IsObject(v) && v.HWND = hw && front && PadTabHwnd(v) = front
                hit := true
        if !hit {
            back[hw] := 1
            continue
        }
        try {
            WinActivate(hw)
            if WinWaitActive(hw, , 1) && ControlGetHwnd("ShellTabWindowClass1", "ahk_id " hw) = front
                Send("^w")                             ; closes the tab in front
        }
    }
    return back
}

PadHasTabs(list) {
    for w in list
        if IsObject(w)
            return true
    return false
}

; The window of one Explorer tab (its ShellTabWindowClass), from its Shell object, or 0.
PadTabHwnd(w) {
    static IID := "{000214E2-0000-0000-C000-000000000046}"   ; IShellBrowser
    th := 0
    try {
        sb := ComObjQuery(w, IID, IID)
        ComCall(3, sb, "ptr*", &th)                    ; IOleWindow::GetWindow
    }
    return th
}

PadFront(w) {
    if IsObject(w)
        try w := w.HWND
    try {
        if WinGetMinMax(w) = -1
            WinRestore(w)
        WinActivate(w)
    }
}

; Environment variables in a path (%USERPROFILE%\...).
PadExpand(p) {
    p := Trim(p, " `t`"")
    if !InStr(p, "%")
        return p
    buf := Buffer(4096 * 2)
    DllCall("ExpandEnvironmentStringsW", "str", p, "ptr", buf, "uint", 4096)
    return StrGet(buf)
}

; A window of that app is open: bring it to the front (restored if minimised). False if none.
PadFocusExe(path) {
    SplitPath(path, &exe)
    for hw in WinGetList("ahk_exe " exe) {
        try {
            if WinGetTitle(hw) = "" || !(WinGetStyle(hw) & 0x10000000)     ; WS_VISIBLE
                continue
            if WinGetMinMax(hw) = -1
                WinRestore(hw)
            WinActivate(hw)
            return true
        }
    }
    return false
}

; Websites that close again: in a new window of the browser, and that window is remembered
; for the key (the first new window of that browser within 6 s).
PadWebOwn(s, id) {
    br := PadField(s, "browser", "default")
    exe := br = "chrome" ? "chrome.exe" : br = "edge" ? "msedge.exe" : br = "firefox" ? "firefox.exe" : PadDefaultBrowser()
    SplitPath(exe, &bexe)
    if !PadIsBrowser(bexe) {                           ; the default is a link router or unknown: a running
        exe := "msedge.exe"                            ; browser opens it (else Edge, always there)
        for b in ["chrome.exe", "firefox.exe", "brave.exe", "vivaldi.exe", "opera.exe", "msedge.exe"]
            if ProcessExist(b) {
                exe := b
                break
            }
        bexe := exe
    }
    seen := Map()
    for hw in WinGetList("ahk_exe " bexe)
        seen[hw] := 1
    PadWeb(s, exe)
    ends := A_TickCount + 6000
    while A_TickCount < ends {
        Sleep(150)
        for hw in WinGetList("ahk_exe " bexe) {
            try {
                if seen.Has(hw) || WinGetTitle(hw) = "" || !(WinGetStyle(hw) & 0x10000000) || (WinGetExStyle(hw) & 0x80)
                    continue
                PAD_WEBWIN[id] := hw
                return
            }
        }
    }
}

; A browser's exe name (not a link router or other handler).
PadIsBrowser(name) => RegExMatch(name, "i)^(chrome|msedge|firefox|brave|vivaldi|opera|librewolf|waterfox|floorp|zen|chromium|thorium|arc)\.exe$")

; own: the browser to open them in, in a new window (websites that close again).
PadWeb(s, own := "") {
    urls := PadUrls(PadField(s, "urls"))
    if !urls.Length
        throw Error("no links")
    br := PadField(s, "browser", "default")
    newWin := own != "" || PadField(s, "newWin", 0)
    if br = "default" && !newWin {                     ; Windows opens each in the default browser
        for u in urls
            Run(u)
        return
    }
    exe := own != "" ? own : br = "chrome" ? "chrome.exe" : br = "edge" ? "msedge.exe" : br = "firefox" ? "firefox.exe" : PadDefaultBrowser()
    SplitPath(exe, &name)
    q := ""
    for u in urls
        q .= ' "' u '"'
    if RegExMatch(name, "i)^(firefox|librewolf|waterfox|floorp|zen)\.exe$") {
        if newWin {
            Run('"' exe '" -new-window "' urls[1] '"')
            if urls.Length > 1 {
                Sleep(700)
                q := ""
                Loop urls.Length - 1
                    q .= ' "' urls[A_Index + 1] '"'
                Run('"' exe '"' q)
            }
        } else
            Run('"' exe '"' q)
    } else if exe != ""                                ; Chrome, Edge, Brave, Vivaldi, Opera...
        Run('"' exe '"' (newWin ? " --new-window" : "") q)
    else
        for u in urls
            Run(u)
}

; The default browser's exe (from the https handler), or "".
PadDefaultBrowser() {
    try {
        prog := RegRead("HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice", "ProgId")
        cmd := RegRead("HKCR\" prog "\shell\open\command")
        if RegExMatch(cmd, '^\s*"([^"]+)"', &m) || RegExMatch(cmd, "^\s*(\S+)", &m)
            return m[1]
    }
    return ""
}

; {date} {time} {clipboard} in a text.
PadFill(t) {
    if !InStr(t, "{")
        return t
    t := StrReplace(t, "{date}", FormatTime(, "ShortDate"))
    t := StrReplace(t, "{time}", FormatTime(, "Time"))
    if InStr(t, "{clipboard}")
        t := StrReplace(t, "{clipboard}", A_Clipboard)
    return t
}

; Short text is typed; long or multi-line text is pasted (faster, and line breaks stay as they are).
PadType(t) {
    if t = ""
        throw Error("no text")
    if StrLen(t) < 120 && !InStr(t, "`n") {
        SendText(t)
        return
    }
    saved := ClipboardAll()
    A_Clipboard := ""
    A_Clipboard := t
    if ClipWait(1)
        Send("^v")
    Sleep(300)
    A_Clipboard := saved
}

PadMedia(s) {
    switch PadField(s, "what", "play") {
        case "play": Send("{Media_Play_Pause}")
        case "next": Send("{Media_Next}")
        case "prev": Send("{Media_Prev}")
        case "stop": Send("{Media_Stop}")
        case "up": Send("{Volume_Up}")
        case "down": Send("{Volume_Down}")
        case "mute": Send("{Volume_Mute}")
        case "set":
            v := Min(100, Max(0, NumOr(PadField(s, "vol", 50), 50)))
            SoundSetVolume(v)
            SoundSetMute(false)
            PadNotice("Volume " Round(v) "%", 0xE767)
        case "mic": MicToggle()
        case "deafen": DeafToggle()
    }
}

; Plays an mp3 / wav (Windows' MCI, which also sets its volume). One sound per key: pressed
; again while it plays, it stops (if "stop" is on) or starts over.
PadSound(s, id) {
    path := PadExpand(PadField(s, "path"))
    if !FileExist(path)
        throw Error("no file")
    alias := "hkpad" RegExReplace(id, "\W")
    if PadField(s, "stop", 1) && PadMci("status " alias " mode") = "playing" {
        PadMci("close " alias)
        return
    }
    PadMci("close " alias)
    if PadMci('open "' path '" type mpegvideo alias ' alias) = "ERR"
        throw Error("can't open")
    PadMci("setaudio " alias " volume to " Round(Min(100, Max(0, NumOr(PadField(s, "vol", 100), 100))) * 10))
    PadMci("play " alias)
}

PadMci(cmd) {
    buf := Buffer(512, 0)
    if DllCall("winmm\mciSendStringW", "str", cmd, "ptr", buf, "uint", 256, "ptr", 0)
        return "ERR"
    return StrGet(buf)
}

PadSay(t) {
    static voice := 0
    if Trim(t) = ""
        throw Error("no text")
    if !voice
        voice := ComObject("SAPI.SpVoice")
    voice.Speak(t, 3)                                  ; async, and cuts off what it was saying
}

PadWindow(s) {
    w := PadField(s, "what", "switch")
    if w = "switch" {
        path := PadExpand(PadField(s, "path"))
        if path = ""
            throw Error("no app")
        if !PadFocusExe(path) {
            SplitPath(path, , &dir)
            Run(InStr(path, " ") ? '"' path '"' : path, DirExist(dir) ? dir : "")
        }
        return
    }
    hw := WinExist("A")
    if !hw
        return
    switch w {
        case "min": WinMinimize(hw)
        case "max": WinGetMinMax(hw) = 1 ? WinRestore(hw) : WinMaximize(hw)
        case "top":
            WinSetAlwaysOnTop(-1, hw)
            PadNotice(WinGetExStyle(hw) & 0x8 ? "Kept on top" : "Not on top any more", 0xE718)
        case "close": WinClose(hw)
        case "next":
            n := MonitorGetCount()
            if n < 2
                return
            mx := WinGetMinMax(hw)
            if mx = 1
                WinRestore(hw)
            WinGetPos(&x, &y, &ww, &wh, hw)
            cur := MonitorFromPt(x + ww // 2, y + wh // 2)
            nxt := Mod(cur, n) + 1
            MonitorGetWorkArea(cur, &l1, &t1, &r1, &b1)
            MonitorGetWorkArea(nxt, &l2, &t2, &r2, &b2)
            nx := l2 + (x - l1) * (r2 - l2) / Max(1, r1 - l1)
            ny := t2 + (y - t1) * (b2 - t2) / Max(1, b1 - t1)
            ww := Min(ww, r2 - l2), wh := Min(wh, b2 - t2)
            nx := Max(l2, Min(nx, r2 - ww)), ny := Max(t2, Min(ny, b2 - wh))
            WinMove(Round(nx), Round(ny), ww, wh, hw)
            if mx = 1
                WinMaximize(hw)
    }
}

; PowerShell's -EncodedCommand: the command as UTF-16 in base 64 (no quoting problems).
PadB64(str) {
    bytes := StrLen(str) * 2
    bin := Buffer(bytes + 2, 0)
    StrPut(str, bin, StrLen(str) + 1, "UTF-16")
    size := 0
    DllCall("crypt32\CryptBinaryToStringW", "ptr", bin, "uint", bytes, "uint", 0x40000001, "ptr", 0, "uint*", &size)
    out := Buffer(size * 2, 0)
    DllCall("crypt32\CryptBinaryToStringW", "ptr", bin, "uint", bytes, "uint", 0x40000001, "ptr", out, "uint*", &size)
    return StrGet(out)
}

; Num Lock was pressed: say which way the numpad works now, and update the drawn pad.
PadLockShow() {
    on := GetKeyState("NumLock", "T")
    if IsObject(PAD_UI)
        try PAD_UI.lock.Call()
    used := false
    for id, key in cfg.pad.keys
        if PadKeyUsed(key)
            used := true
    if !used
        return
    if cfg.pad.lockNotice
        PadNotice(on ? "Numpad: numbers" : "Numpad Dashboard", on ? 0xE8EF : 0xE80A)
    if cfg.pad.leds
        PadLedWave(!on)
}

; The keyboard's lights as a little wave: all off, then on one by one (left to right when the
; buttons turn on, right to left when they turn off), then back to what the locks really are.
; A newer wave stops an older one. Only the lights change, never the lock states.
PadLedWave(buttons) {
    static gen := 0
    me := ++gen
    ; Lights left to right on most keyboards: Num Lock (2), Caps Lock (4), Scroll Lock (1)
    frames := buttons ? [0, 2, 6, 7] : [0, 1, 5, 7]
    for m in frames {
        if gen != me
            return
        PadLeds(m)
        Sleep(90)
    }
    if gen = me
        PadLeds((GetKeyState("NumLock", "T") ? 2 : 0) | (GetKeyState("CapsLock", "T") ? 4 : 0)
            | (GetKeyState("ScrollLock", "T") ? 1 : 0))
}

; Sets the keyboard lights (Scroll 1, Num 2, Caps 4) on every keyboard, without changing the
; locks (IOCTL_KEYBOARD_SET_INDICATORS). Quietly does nothing where Windows doesn't allow it.
PadLeds(mask) {
    static devs := 0
    if !devs {
        devs := []
        loop 4 {
            name := "HkKbd" (A_Index - 1)
            if !DllCall("DefineDosDevice", "uint", 1, "str", name, "str", "\Device\KeyboardClass" (A_Index - 1))
                continue
            h := DllCall("CreateFile", "str", "\\.\" name, "uint", 0, "uint", 3, "ptr", 0, "uint", 3, "uint", 0, "ptr", 0, "ptr")
            DllCall("DefineDosDevice", "uint", 3, "str", name, "str", "\Device\KeyboardClass" (A_Index - 1))
            if h != -1 && h != 0
                devs.Push(h)
        }
    }
    buf := Buffer(4, 0)
    NumPut("ushort", 0, "ushort", mask, buf)
    for h in devs
        DllCall("DeviceIoControl", "ptr", h, "uint", 0xB0008, "ptr", buf, "uint", 4, "ptr", 0, "uint", 0, "uint*", 0, "ptr", 0)
}

; =============================================================================
;  Settings > Numpad: the drawn numpad and the key editor
; =============================================================================
; Left: the numpad, one drawn picture per key (PadKeyDraw): lighter and sunk a little under the
; mouse, pressed down when clicked; a click (or that real key, while this page is in front)
; picks the key. Right: the picked key's name, colour, icon and its step lists.
; Works on a copy of the settings (pad); get() hands it to BuildConfig.
PadPage(g, src) {
    global PAD_UI
    pad := PadClone(src)
    sel := "", lst := "tap", loading := false
    for kd in PAD_KEYS()                               ; start on the first key that has a job
        if sel = "" && pad.keys.Has(kd.id) && PadKeyUsed(pad.keys[kd.id])
            sel := kd.id
    if sel = ""
        sel := "7"
    pics := Map()

    ; ---- Left: the switch, the pad, the options ----
    mk := PanelMark(g)
    SecHeader(g, "x20 y58 w150", "Numpad Dashboard")
    en := AddCheck(g, 175, 59, pad.enabled, "", 1, () => (pad.enabled := en.Value, PanelState(pAll, en.Value), ShowSegs()))
    g.SetFont("s9 bold")                                ; Misclick Guard: up top, where it is seen
    guardCb := AddCheck(g, 20, 84, pad.guard, "Misclick Guard", 200, () => (pad.guard := guardCb.Value))
    g.SetFont("s9 norm")
    AddBtn(g, "x240 y80 w66 h24", "Report").OnEvent("Click", (*) => ReportGuard(g, (exe) => AddTypeApp(exe)))
    g.AddText("x20 y110 w120", "Always type in:")
    typeSum := g.AddText("x140 y110 w95", "")
    typeSum.role := "muted"
    AddBtn(g, "x240 y106 w66 h24", "Apps").OnEvent("Click", (*) => TypeAppsMenu())
    ShowTypeApps()
    for kd in PAD_KEYS() {
        x := 20 + (kd.c - 1) * 70, y := 136 + (kd.r - 1) * 70
        w := kd.cw * 62 + (kd.cw - 1) * 8, h := kd.rh * 62 + (kd.rh - 1) * 8
        pic := g.AddText("x" x " y" y " w" w " h" h " +0xD +0x100", "")
        pic.GetPos(, , &pw, &ph)
        pic.px := pw, pic.py := ph, pic.dis := false, pic.kd := kd, pic.pressed := false
        pic.drawFn := KeyDraw
        BTN[pic.Hwnd] := pic                           ; lighter and sunk under the mouse (BtnHoverTick)
        pic.OnEvent("Click", KeyClick)
        pic.OnEvent("DoubleClick", KeyClick)
        pics[kd.id] := pic
    }
    SetTimer(BtnHoverTick, 40)

    g.AddText("x20 y500 w90", "Hold for")
    holdVals := [300, 400, 500, 700, 1000]
    holdSel := 2
    for i, v in holdVals
        if v = pad.holdMs
            holdSel := i
    holdDd := DropBtn(g, "x110 y494 w180", ["0.3 seconds", "0.4 seconds", "0.5 seconds", "0.7 seconds", "1 second"], holdSel)
    holdDd.onPick := (b, *) => (pad.holdMs := holdVals[b.sel], Hint())
    g.AddText("x20 y532 w90", "At startup")
    startVals := ["keep", "numbers", "buttons"]
    startSel := pad.start = "numbers" ? 2 : pad.start = "buttons" ? 3 : 1
    startDd := DropBtn(g, "x110 y526 w180", ["Leave Num Lock as it is", "Numbers (Num Lock on)", "Buttons (Num Lock off)"], startSel)
    startDd.onPick := (b, *) => (pad.start := startVals[b.sel])
    noteCb := AddCheck(g, 20, 564, pad.notice, "Show the button's name when it runs", 290, () => (pad.notice := noteCb.Value))
    lockCb := AddCheck(g, 20, 588, pad.lockNotice, "Show when Num Lock switches", 290, () => (pad.lockNotice := lockCb.Value))
    ledCb := AddCheck(g, 20, 612, pad.leds, "Keyboard lights wave when Num Lock switches", 290, () => (pad.leds := ledCb.Value))
    Muted(g.AddText("x20 y640 w290", "Keys with nothing to do keep their normal job."))

    ; "Always type numbers" apps: the line shows them, the Apps menu adds and removes.
    ShowTypeApps() {
        n := pad.typeApps.Length
        typeSum.Value := n = 0 ? "no apps" : n = 1 ? pad.typeApps[1] : pad.typeApps[1] " +" (n - 1)
    }
    TypeAppsMenu() {
        m := Menu()
        m.Add("Keys always type numbers in:", (*) => 0)
        m.Disable("Keys always type numbers in:")
        for e in pad.typeApps {
            m.Add(e, RemoveTypeApp)
            m.Check(e)
        }
        if !pad.typeApps.Length {
            m.Add("(none yet)", (*) => 0)
            m.Disable("(none yet)")
        }
        m.Add()
        m.Add("Add an app...", (*) => ChooseApp(g, AddTypeApp))
        m.Show()
    }
    RemoveTypeApp(exe, *) {
        for i, e in pad.typeApps
            if e = exe {
                pad.typeApps.RemoveAt(i)
                break
            }
        ShowTypeApps()
    }
    AddTypeApp(exe) {
        for e in pad.typeApps
            if e = exe
                return
        pad.typeApps.Push(exe)
        ShowTypeApps()
    }

    ; ---- Right: the editor ----
    edSep := g.AddText("x310 y58 w1 h600"), edSep.role := "line"
    g.SetFont("s10 bold")
    title := g.AddText("x330 y58 w300", "")
    g.SetFont("s9 norm")
    normalTxt := Muted(g.AddText("x330 y84 w500", ""))

    g.AddText("x330 y116 w60", "Name")
    nameFr := BoxFrame(g, 390, 110, 240, 28)
    nameEd := g.AddEdit("x400 y114 w220 r1 -E0x200 Limit40", "")
    FitInFrame(g, nameEd, nameFr, 10)
    nameEd.OnEvent("Change", NameChanged)
    colBtn := g.AddText("x640 y110 w190 h28 +0xD +0x100", "")
    colBtn.GetPos(, , &cpw, &cph)
    colBtn.px := cpw, colBtn.py := cph, colBtn.dis := false
    colBtn.drawFn := ColDraw
    BTN[colBtn.Hwnd] := colBtn
    colBtn.OnEvent("Click", (*) => AccentPicker(colBtn, PickColour
        , {title: "Key colour", cur: KeyGet() ? KeyGet().color : "", first: ["No colour", ""]}))

    g.AddText("x330 y152 w60", "Icon")
    iconNames := []
    for ic in PAD_ICONS()
        iconNames.Push(ic[1])
    iconDd := DropBtn(g, "x390 y146 w240", iconNames, 1)
    iconDd.onPick := (b, *) => (KeyGet(true).icon := PAD_ICONS()[b.sel][2], RedrawKey(sel))

    segs := []
    for i, sg in [["tap", "When tapped"], ["hold", "When held"], ["tap2", "Second tap"]] {
        b := AddBtn(g, "x" (330 + (i - 1) * 128) " y192 w122", sg[2])
        b.lst := sg[1]
        b.OnEvent("Click", SegClick)
        segs.Push(b)
    }
    togCb := AddCheck(g, 330, 230, false, "Toggle: every second tap runs the Second tap list", 480, TogChanged)

    stepLv := NewList(g, "x330 y258 w500 h236", ["Step"], "")
    stepLv.off := false                                ; (true while the page is switched off)
    stepLv.OnEvent("DoubleClick", (ctrl, row) => (row && !ctrl.off ? EditStep() : 0))
    stepAdd := AddBtn(g, "x330 y504 w110", "Add step...", true)
    stepAdd.OnEvent("Click", AddStepMenu)
    AddBtn(g, "x+8 w80", "Edit...").OnEvent("Click", (*) => EditStep())
    AddBtn(g, "x+8 w80", "Delete").OnEvent("Click", (*) => DelStep())
    AddBtn(g, "x+8 w36", "↑").OnEvent("Click", (*) => MoveStep(-1))
    AddBtn(g, "x+8 w36", "↓").OnEvent("Click", (*) => MoveStep(1))
    hintTxt := Muted(g.AddText("x330 y542 w500 h20", ""))

    testBtn := AddBtn(g, "x330 y612 w90", "Test")
    testBtn.OnEvent("Click", TestClick)
    copyBtn := AddBtn(g, "x+8 w110", "Copy to...")
    copyBtn.OnEvent("Click", CopyMenu)
    AddBtn(g, "x+8 w100", "Clear key").OnEvent("Click", ClearKey)
    pAll := PanelSince(g, mk)

    PAD_UI := {shown: false, pick: PickFromKeyboard, lock: () => RedrawKey("NumLock")}
    LoadKey()
    return {get: () => pad, lv: stepLv, panels: () => (PanelState(pAll, en.Value), ShowSegs()), close: Close}

    ; ---- helpers ----
    KeyGet(create := false) {
        if pad.keys.Has(sel)
            return pad.keys[sel]
        if !create
            return 0
        return pad.keys[sel] := PadNewKey()
    }

    CurSteps(create := false) {
        key := KeyGet(create)
        return key ? key.%lst% : []
    }

    KeyDraw(b, hot := false) {
        id := b.kd.id
        PadKeyDraw(b, hot, id = "NumLock" ? 0 : (pad.keys.Has(id) ? pad.keys[id] : 0), id = sel)
    }

    RedrawKey(id) {
        if pics.Has(id)
            KeyDraw(pics[id], BTN_HOT = pics[id].Hwnd)
    }

    KeyClick(ctrl, *) {
        if ctrl.dis
            return
        if ctrl.kd.id = "NumLock" {                    ; the Num Lock key switches the real one
            SetNumLockState(GetKeyState("NumLock", "T") ? "Off" : "On")
            Press(ctrl)
            return
        }
        Press(ctrl)
        Pick(ctrl.kd.id)
    }

    Press(ctrl) {
        ctrl.pressed := true
        KeyDraw(ctrl, true)
        SetTimer(() => (DllCall("IsWindow", "ptr", ctrl.Hwnd) ? (ctrl.pressed := false, KeyDraw(ctrl, BTN_HOT = ctrl.Hwnd)) : 0), -150)
    }

    PickFromKeyboard(id) {
        if !pics.Has(id) || !en.Value
            return
        Press(pics[id])
        Pick(id)
    }

    Pick(id) {
        if id = sel
            return
        old := sel
        sel := id
        if lst = "tap2" && !(KeyGet() && KeyGet().toggle)
            lst := "tap"
        RedrawKey(old)
        LoadKey()
    }

    LoadKey() {
        loading := true
        kd := PadKeyDef(sel)
        key := KeyGet()
        title.Text := PadKeyTitle(sel)
        normalTxt.Text := kd.normal = "Nothing" ? "With Num Lock off it normally does nothing." : "With Num Lock off it is normally " kd.normal "."
        nameEd.Value := key ? key.name : ""
        isel := 1
        for i, ic in PAD_ICONS()
            if key && ic[2] = key.icon
                isel := i
        iconDd.sel := isel, iconDd.Text := iconDd.items[isel]
        togCb.Value := key && key.toggle ? 1 : 0
        ColDraw(colBtn)
        loading := false
        ShowSegs()
        RedrawKey(sel)
    }

    ShowSegs() => Refresh()

    SegStates() {
        cm := PadCloseMode(KeyGet())                   ; an Open step closing again takes a list
        tog := KeyGet() && KeyGet().toggle && cm != "tap2"
        if (lst = "tap2" && !tog) || (lst = "hold" && cm = "hold")
            lst := "tap"
        for b in segs {
            b.primary := b.lst = lst
            ok := en.Value && (b.lst = "tap2" ? tog : b.lst = "hold" ? cm != "hold" : true)
            b.Enabled := ok, b.dis := !ok
            BtnRender(b, false)
        }
        ok := en.Value && cm != "tap2"
        togCb.Enabled := ok                            ; greyed by colour: a disabled label is drawn etched
        tc := ThemeColors()
        togCb.lbl.SetFont("c" (ok ? tc.fg : tc.dark ? "5C5F6B" : "B4B4B4"))
    }

    SegClick(ctrl, *) {
        lst := ctrl.lst
        ShowSegs()
    }

    Refresh(selRow := 0) {
        SegStates()                                    ; (an Open step may now take a list)
        stepLv.Delete()
        for i, s in CurSteps()
            stepLv.Add(, i ".   " PadStepText(s))
        if selRow
            stepLv.Modify(selRow, "Select Focus Vis")
        Hint()
        RedrawKey(sel)
    }

    Hint() {
        if !CurSteps().Length
            hintTxt.Text := "Nothing yet. Add step... gives this key a job."
        else if lst = "tap" && (cm := PadCloseMode(KeyGet())) != ""
            hintTxt.Text := "Runs on a quick press. " (cm = "tap2" ? "Pressing again closes what it opened." : "Holding the key closes what it opened.")
        else if lst = "tap"
            hintTxt.Text := "Runs on a quick press, top to bottom." (KeyGet().toggle ? " Every second press runs the Second tap list." : "")
        else if lst = "hold"
            hintTxt.Text := "Runs when the key is held for " Round(pad.holdMs / 1000, 1) " s. The tap list then waits for you to let go."
        else
            hintTxt.Text := "Runs on every second press, in turn with When tapped."
    }

    NameChanged(*) {
        if loading
            return
        KeyGet(true).name := Trim(nameEd.Value)
        RedrawKey(sel)
    }

    TogChanged(*) {
        KeyGet(true).toggle := togCb.Value
        if !togCb.Value && lst = "tap2"
            lst := "tap"
        ShowSegs()
    }

    PickColour(v) {
        KeyGet(true).color := v
        ColDraw(colBtn)
        RedrawKey(sel)
    }

    ColDraw(b, hot := false) {
        t := ThemeColors()
        k := A_ScreenDPI / 96
        w := b.px / k, h := b.py / k
        c := KeyGet() ? KeyGet().color : ""
        cv := Gp_Canvas(b.px, b.py, t.bg, true)
        fill := b.dis ? (t.HasOwnProp("dis") ? t.dis : t.btn) : hot ? t.btnHot : t.btn
        if t.HasOwnProp("glass") {
            bw := Round(cv.k) / cv.k
            Gp_Round(cv, 0, 0, w, h, 8, t.edge)
            Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 8 - bw, fill)
        } else
            Gp_Round(cv, 0, 0, w, h, 8, fill)
        Gp_Round(cv, 10, h / 2 - 7, 14, 14, 7, t.line)
        Gp_Round(cv, 11, h / 2 - 6, 12, 12, 6, c != "" ? c : fill)
        if c = ""                                      ; no colour: a slash through the dot
            Gp_Line(cv, 13, h / 2 + 4, 21, h / 2 - 4, t.muted, 1.2)
        Gp_Text(cv, c = "" ? "Colour: none" : "Colour", 32, 0, w - 58, h, b.dis ? t.muted : t.fg, 12, false, 0, 5)
        Gp_Line(cv, w - 22, h / 2 - 2, w - 18, h / 2 + 2, t.fg, 1.5)
        Gp_Line(cv, w - 18, h / 2 + 2, w - 14, h / 2 - 2, t.fg, 1.5)
        SetBitmap(b, Gp_Done(cv))
    }

    AddStepMenu(*) {
        items := []
        for kd in PAD_KINDS()
            items.Push({text: kd[2], fn: AddKind.Bind(kd[1])})
        rc := Buffer(16)
        DllCall("GetWindowRect", "ptr", stepAdd.Hwnd, "ptr", rc)
        PopMenu(stepAdd, items, NumGet(rc, 0, "int"), NumGet(rc, 12, "int") + Round(4 * A_ScreenDPI / 96))
    }

    AddKind(kind, *) {
        s := PadStepDialog(g, kind)
        if !s
            return
        steps := CurSteps(true)
        row := stepLv.GetNext()
        if row && row < steps.Length {                 ; after the picked step
            steps.InsertAt(row + 1, s)
            Refresh(row + 1)
        } else {
            steps.Push(s)
            Refresh(steps.Length)
        }
    }

    EditStep() {
        row := stepLv.GetNext()
        steps := CurSteps()
        if !row || row > steps.Length
            return
        s := PadStepDialog(g, steps[row].k, steps[row])
        if !s
            return
        steps[row] := s
        Refresh(row)
    }

    DelStep() {
        row := stepLv.GetNext()
        steps := CurSteps()
        if !row || row > steps.Length
            return
        steps.RemoveAt(row)
        Refresh(Min(row, steps.Length))
    }

    MoveStep(dir) {
        row := stepLv.GetNext()
        steps := CurSteps()
        to := row + dir
        if !row || to < 1 || to > steps.Length
            return
        s := steps.RemoveAt(row)
        steps.InsertAt(to, s)
        Refresh(to)
    }

    TestClick(*) {
        steps := CurSteps()
        if !steps.Length
            return
        key := KeyGet()
        ; Runs a copy, so editing meanwhile changes nothing; the steps go to the settings window.
        PadStart("test", PadKeyClone({tap: steps}).tap, "Test: " PadKeyLabel(sel, key), PadKeyGlyph(key, steps), true)
    }

    CopyMenu(*) {
        key := KeyGet()
        if !PadKeyUsed(key) && !(key && key.name != "")
            return
        items := []
        for kd in PAD_KEYS() {
            if kd.id = "NumLock" || kd.id = sel
                continue
            other := pad.keys.Has(kd.id) ? pad.keys[kd.id] : 0
            items.Push({text: PadKeyTitle(kd.id) (PadKeyUsed(other) ? "  (replaces " PadKeyLabel(kd.id, other) ")" : ""), fn: CopyTo.Bind(kd.id)})
        }
        rc := Buffer(16)                               ; below the button (PopMenu keeps it on the screen)
        DllCall("GetWindowRect", "ptr", copyBtn.Hwnd, "ptr", rc)
        PopMenu(copyBtn, items, NumGet(rc, 0, "int"), NumGet(rc, 12, "int") + Round(4 * A_ScreenDPI / 96))
    }

    CopyTo(id, *) {
        pad.keys[id] := PadKeyClone(KeyGet())
        RedrawKey(id)
        Press(pics[id])
    }

    ClearKey(*) {
        if !pad.keys.Has(sel)
            return
        pad.keys.Delete(sel)
        if lst = "tap2"
            lst := "tap"
        LoadKey()
    }

    Close() {
        global PAD_UI
        PAD_UI := 0
    }
}

; One key of the drawn numpad. A keycap: a darker side below the face; under the mouse the face
; takes some of the accent colour and sinks 2 px, pressed it sinks all the way (the side is gone).
; key: its settings (0 = nothing to do); sel: the key being edited (accent ring).
PadKeyDraw(b, hot, key, sel) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k
    D := 5                                             ; the side's height
    isLock := b.kd.id = "NumLock"
    used := PadKeyUsed(key)
    base := key && key.color != "" ? key.color : t.btn
    if b.dis
        base := t.HasOwnProp("dis") ? t.dis : t.btn
    face := hot && !b.dis ? MixHex(base, AccentHex(), 0.28) : base
    if hot && !b.dis && key && key.color != ""
        face := MixHex(base, t.dark ? "FFFFFF" : "000000", 0.12)
    side := MixHex(base, "000000", t.dark ? 0.5 : 0.22)
    sink := b.pressed ? D : hot && !b.dis ? 2 : 0
    fh := h - D, fy := sink
    custom := key && key.color != "" && !b.dis
    fg := b.dis ? t.muted : custom ? (Luma(face) > 0.6 ? "1B1B1B" : "FFFFFF") : t.fg
    sub := b.dis ? t.muted : custom ? fg : t.muted
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    Gp_Round(cv, 0, D, w, fh, 10, side)                 ; the side, showing below the face
    if sel && !b.dis {                                  ; the key being edited: an accent ring
        rw := Round(2 * cv.k) / cv.k
        Gp_Round(cv, 0, fy, w, fh, 10, AccentHex())
        Gp_Round(cv, rw, fy + rw, w - 2 * rw, fh - 2 * rw, 10 - rw, face)
    } else if t.HasOwnProp("glass") {
        bw := Round(cv.k) / cv.k
        Gp_Round(cv, 0, fy, w, fh, 10, t.edge)
        Gp_Round(cv, bw, fy + bw, w - 2 * bw, fh - 2 * bw, 10 - bw, face)
    } else
        Gp_Round(cv, 0, fy, w, fh, 10, face)
    if isLock {                                         ; a light: on = numbers, off = buttons
        on := GetKeyState("NumLock", "T")
        Gp_Text(cv, "Num Lock", 4, fy + 4, w - 8, 18, fg, 10, true, 1, 5)
        Gp_Round(cv, w / 2 - 5, fy + 26, 10, 10, 5, on ? "3CCB6B" : MixHex(base, "000000", 0.3))
        Gp_Text(cv, on ? "Numbers" : "Buttons", 2, fy + fh - 20, w - 4, 16, sub, 9.5, false, 1, 5)
    } else if used || (key && key.name != "") {
        Gp_Text(cv, b.kd.cap, 7, fy + 3, 40, 16, sub, b.kd.cap = "." ? 16 : 9.5, true, 0, 5)   ; (a lone dot needs to be bigger to be seen)
        if key.hold.Length                              ; a dot: something on hold too
            Gp_Round(cv, w - 12, fy + 7, 5, 5, 2.5, sub)
        cy := fy + (fh - 18) / 2 - 1
        Gp_Text(cv, Chr(PadKeyGlyph(key)), 0, cy - 10, w, 24, fg, 17, false, 1, 4, MicIconFont())
        Gp_Text(cv, PadKeyLabel(b.kd.id, key), 3, fy + fh - 20, w - 6, 16, fg, 9.5, false, 1, 5)
    } else {                                            ; nothing to do: the number, and its normal job
        Gp_Text(cv, b.kd.cap, 0, fy + 2, w, fh - 18, b.dis ? t.muted : t.fg, b.kd.cap = "Enter" ? 12 : 18, false, 1, 5)
        Gp_Text(cv, b.kd.normal, 2, fy + fh - 20, w - 4, 16, t.muted, 9, false, 1, 5)
    }
    SetBitmap(b, Gp_Done(cv))
}

; Adds or edits one step: a small dialog built from the kind's fields (PadFields).
; Returns the step, or "" when cancelled.
PadStepDialog(owner, kind, s := 0) {
    res := {val: ""}
    name := PadKindName(kind)
    d := Gui("+Owner" owner.Hwnd " +ToolWindow", name)
    d.SetFont("s9", "Segoe UI")
    rows := [], ctl := Map(), sbs := []
    y := 12
    for fd in PadFields(kind) {
        v := s && s.HasOwnProp(fd.f) ? s.%fd.f% : fd.def
        row := {fd: fd, ctrls: []}
        if fd.type != "check"
            row.ctrls.Push(d.AddText("x12 y" (y + 6) " w140", fd.label))
        switch fd.type {
            case "line", "num", "path":
                fr := BoxFrame(d, 160, y, 300, 28)
                e := d.AddEdit("x170 y" (y + 4) " w280 r1 -E0x200", v)
                FitInFrame(d, e, fr, 10)
                row.ctrls.Push(fr, e), ctl[fd.f] := e
                y += 34
                if fd.type = "path" {
                    b1 := AddBtn(d, "x160 y" y " w96", "Browse...")
                    b1.OnEvent("Click", Browse.Bind(e, fd.mode))
                    row.ctrls.Push(b1)
                    if fd.mode = "any" {
                        b2 := AddBtn(d, "x+6 w96", "Folder...")
                        b2.OnEvent("Click", BrowseDir.Bind(e))
                        row.ctrls.Push(b2)
                    }
                    if fd.mode = "any" || fd.mode = "exe" {
                        b3 := AddBtn(d, "x+6 w96", "Open app...")
                        b3.OnEvent("Click", RunningPick.Bind(e, b3))
                        row.ctrls.Push(b3)
                    }
                    y += 34
                }
            case "multi":
                fr := BoxFrame(d, 160, y, 300, fd.h)
                e := d.AddEdit("x168 y" (y + 6) " w284 h" (fd.h - 12) " Multi WantReturn VScroll -E0x200", StrReplace(v, "`n", "`r`n"))
                sb := ScrollOverlay(d, e, true)
                FitInFrame(d, e, fr, 8, 6)
                row.ctrls.Push(fr, e, sb), ctl[fd.f] := e, sbs.Push(sb)
                y += fd.h + 6
            case "drop":
                dsel := 1
                for i, dv in fd.vals
                    if dv = v
                        dsel := i
                b := DropBtn(d, "x160 y" y " w300", fd.items, dsel)
                b.onPick := (*) => Whens()
                row.ctrls.Push(b), ctl[fd.f] := b
                y += 34
            case "check":
                cb := AddCheck(d, 160, y + 4, v, fd.label, 300)
                row.ctrls.Push(cb, cb.lbl), ctl[fd.f] := cb
                y += 30
            case "keys":
                kb := KeyBox(d, "x160 y" y " w272", v)
                row.ctrls.Push(kb, kb.clr), ctl[fd.f] := kb
                y += 34
        }
        if fd.HasOwnProp("note") {
            n := Muted(d.AddText("x160 y" (y - 2) " w300", fd.note))
            row.ctrls.Push(n)
            y += 22
        }
        rows.Push(row)
    }
    y += 8
    AddBtn(d, "x12 y" y " w80", "OK", true).OnEvent("Click", OkClick)
    AddBtn(d, "x+8 w80", "Cancel").OnEvent("Click", (*) => EndModal(d, owner))
    d.OnEvent("Escape", (*) => EndModal(d, owner))
    d.OnEvent("Close", (*) => EndModal(d, owner))
    hw := d.Hwnd
    TitleBar(d, name)
    ApplyTheme(d)
    Whens()
    owner.Opt("+Disabled")
    ShowTitled(d)
    for sb in sbs
        ScrollPlace(sb)
    Whens()
    WinWaitClose(hw)
    owner.Opt("-Disabled")
    WinActivate(owner.Hwnd)
    return res.val

    ; Fields that only matter for one choice of a drop-down are shown only then.
    Whens() {
        for row in rows {
            if !row.fd.HasOwnProp("when")
                continue
            dd := ctl[row.fd.when[1]]
            dfd := 0
            for r2 in rows
                if r2.fd.f = row.fd.when[1]
                    dfd := r2.fd
            want := row.fd.when[2], got := dfd ? dfd.vals[dd.sel] : ""
            on := false
            for wv in (want is Array ? want : [want])      ; one value, or a list of values
                if got = wv
                    on := true
            for c in row.ctrls
                try c.Visible := on
        }
    }

    Browse(e, mode, *) {
        d.Opt("+OwnDialogs")
        start := e.Value != "" ? e.Value : (mode = "sound" ? A_WinDir "\Media" : A_ProgramFiles)
        filter := mode = "sound" ? "Sounds (*.mp3; *.wav; *.wma; *.m4a)" : mode = "exe" ? "Programs (*.exe)" : ""
        p := FileSelect(3, start, mode = "sound" ? "Choose a sound" : "Choose a file or app", filter)
        if p != ""
            e.Value := p
    }

    BrowseDir(e, *) {
        d.Opt("+OwnDialogs")
        p := DirSelect("*" (DirExist(e.Value) ? e.Value : A_MyDocuments), 3, "Choose a folder")
        if p != ""
            e.Value := p
    }

    ; The apps that have a window open, with their full paths.
    RunningPick(e, anchor, *) {
        items := []
        seen := Map()
        seen.CaseSense := false
        me := DllCall("GetCurrentProcessId")
        for whw in WinGetList() {
            try {
                if WinGetPID(whw) = me || WinGetTitle(whw) = "" || !(WinGetStyle(whw) & 0x10000000)
                    continue
                p := WinGetProcessPath(whw)
                SplitPath(p, &exe)
                if seen.Has(p) || exe = "explorer.exe" || exe = "ApplicationFrameHost.exe" || exe = "TextInputHost.exe"
                    continue
                seen[p] := true
                items.Push({text: RegExReplace(exe, "i)\.exe$"), fn: SetPath.Bind(e, p)})
            }
        }
        if !items.Length
            return
        rc := Buffer(16)
        DllCall("GetWindowRect", "ptr", anchor.Hwnd, "ptr", rc)
        PopMenu(anchor, items, NumGet(rc, 0, "int"), NumGet(rc, 12, "int") + Round(4 * A_ScreenDPI / 96))
    }

    SetPath(e, p, *) {
        e.Value := p
    }

    OkClick(*) {
        out := {k: kind}
        for row in rows {
            fd := row.fd, c := ctl[fd.f]
            switch fd.type {
                case "line", "path": out.%fd.f% := Trim(c.Value)
                case "multi": out.%fd.f% := StrReplace(c.Value, "`r`n", "`n")
                case "num":
                    v := Trim(c.Value)
                    if !IsNumber(v) || v < 0 {
                        MsgBox(fd.label ": please type a number.", name, "Icon! Owner" hw)
                        return
                    }
                    out.%fd.f% := Number(v)
                case "drop": out.%fd.f% := fd.vals[c.sel]
                case "check": out.%fd.f% := c.Value ? 1 : 0
                case "keys": out.%fd.f% := KeyBoxValue(c)
            }
        }
        if (msg := PadStepProblem(out)) != "" {
            MsgBox(msg, name, "Icon! Owner" hw)
            return
        }
        res.val := out
        EndModal(d, owner)
    }
}

; What is missing in a step, or "".
PadStepProblem(s) {
    switch s.k {
        case "web": return PadUrls(s.urls).Length ? "" : "Please type at least one link."
        case "app", "close": return s.path != "" ? "" : "Please choose an app, a file or a folder."
        case "keys": return s.keys != "" ? "" : "Please click the box and press the keys."
        case "text", "say": return Trim(s.text) != "" ? "" : "Please type the text."
        case "sound": return s.path != "" ? (s.vol <= 100 ? "" : "The volume goes up to 100.") : "Please choose a sound file."
        case "media": return s.what != "set" || s.vol <= 100 ? "" : "The volume goes up to 100."
        case "window": return s.what != "switch" || s.path != "" ? "" : "Please choose the app to switch to."
        case "cmd": return Trim(s.line) != "" ? "" : "Please type the command."
        case "wait": return s.sec > 0 && s.sec <= 600 ? "" : "Wait between 0.1 and 600 seconds."
    }
    return ""
}

; ---- The numpad on the Shortcuts page -----------------------------------------------
; A small drawn numpad in the guide's column: each key shows its icon, number, what a press
; does and what holding it does. Text that doesn't fit ends with "..."; hovering such a key
; (or one with several steps) shows everything in a tooltip (PadGuideTipTick).
PadGuideGrid(sg, c) {
    CW := 92, CH := 92, G := 4                      ; square keys, like the Numpad page
    for kd in PAD_KEYS() {
        x := c.x + (kd.c - 1) * (CW + G), y := c.y + (kd.r - 1) * (CH + G)
        w := kd.cw * CW + (kd.cw - 1) * G, h := kd.rh * CH + (kd.rh - 1) * G
        pic := sg.AddText("x" x " y" y " w" w " h" h " +0xD +0x100", "")
        pic.GetPos(, , &pw, &ph)
        pic.px := pw, pic.py := ph, pic.kd := kd, pic.dis := false
        pic.drawFn := PadGuideCellDraw
        PadGuideCellDraw(pic)
    }
    c.y += 5 * (CH + G) + 8
    SetTimer(PadGuideTipTick, 100)
}

PadGuideCellDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k
    id := b.kd.id
    key := id != "NumLock" && cfg.pad.keys.Has(id) ? cfg.pad.keys[id] : 0
    used := PadKeyUsed(key)
    custom := used && key.color != ""
    fill := custom ? key.color : t.btn
    fg := custom ? (Luma(fill) > 0.6 ? "1B1B1B" : "FFFFFF") : t.fg
    sub := custom ? fg : t.muted
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    if used || id = "NumLock"
        Gp_Round(cv, 0, 0, w, h, 8, fill)
    else {                                         ; nothing set: just an outline, so set keys stand out (light too)
        bw := Round(cv.k) / cv.k
        Gp_Round(cv, 0, 0, w, h, 8, t.line)
        Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 8 - bw, t.field)
    }
    try GUIDE_TIPS.Delete(b.Hwnd)
    if id = "NumLock" {
        Gp_Text(cv, "Num Lock", 0, 26, w, 18, t.muted, 10, true, 1, 5)
        Gp_Text(cv, "off: buttons", 0, 46, w, 18, t.muted, 9.5, false, 1, 5)
    } else if !used {
        Gp_Text(cv, b.kd.cap, 0, 0, w, h, t.muted, b.kd.cap = "Enter" ? 11 : 14, false, 1, 5)
    } else {
        ; Like the Numpad page's keys: the number in the corner, the icon in the middle, the
        ; words under it (a tall or wide key keeps them in its middle).
        oy := (h - 92) / 2
        Gp_Text(cv, b.kd.cap, 8, 4, 40, 18, sub, b.kd.cap = "." ? 15 : 10, true, 0, 5)
        press := key.tap.Length ? (key.name != "" ? key.name : PadStepText(key.tap[1])) : ""
        cm := PadCloseMode(key)
        hold := cm = "hold" ? "Close it" : key.hold.Length ? PadStepText(key.hold[1]) : ""
        Gp_Text(cv, Chr(PadKeyGlyph(key)), 0, oy + 18, w, 28, fg, 19, false, 1, 4, MicIconFont())
        if press != ""
            Gp_Text(cv, press, 5, oy + 50, w - 10, 16, fg, 10.5, false, 1, 5)
        if hold != ""
            Gp_Text(cv, "Hold: " hold, 5, oy + (press != "" ? 68 : 50), w - 10, 16, sub, 9.5, false, 1, 5)
        ; Everything, for the tooltip: shown when the key's text is cut short or there is more to it.
        tog := key.toggle && key.tap2.Length && cm != "tap2"
        more := key.tap.Length > 1 || (cm != "hold" && key.hold.Length > 1) || tog
        long := StrLen(press) * 6.2 > w - 10 || StrLen("Hold: " hold) * 5.6 > w - 10
        if more || long {
            full := PadKeyTitle(id) (key.name != "" ? ": " key.name : "")
            full .= PadGuideList(tog ? "Press (1st, 3rd...)" : "Press", key.tap)
            if tog
                full .= PadGuideList("Press (2nd, 4th...)", key.tap2)
            if cm = "hold"
                full .= "`nHold: closes what it opened"
            else
                full .= PadGuideList("Hold", key.hold)
            GUIDE_TIPS[b.Hwnd] := full
        }
    }
    SetBitmap(b, Gp_Done(cv))
}

PadGuideList(title, steps) {
    if !steps.Length
        return ""
    if steps.Length = 1
        return "`n" title ": " PadStepText(steps[1])
    out := "`n" title ":"
    for i, st in steps
        out .= "`n    " i ". " PadStepText(st)
    return out
}

; The Shortcuts page's tooltips: after the mouse rests 0.4 s on a numpad key that has one.
PadGuideTipTick() {
    static cur := 0, since := 0, shown := false
    if !GUIDE.hwnd || !DllCall("IsWindow", "ptr", GUIDE.hwnd) || !DllCall("IsWindowVisible", "ptr", GUIDE.hwnd) {
        if shown
            ToolTip(, , , 19)
        cur := 0, shown := false
        if !GUIDE.hwnd || !DllCall("IsWindow", "ptr", GUIDE.hwnd)
            SetTimer(PadGuideTipTick, 0)
        return
    }
    MouseGetPos(, , , &h, 2)
    if !GUIDE_TIPS.Has(h)
        h := 0
    if h != cur {
        cur := h, since := A_TickCount
        if shown
            ToolTip(, , , 19), shown := false
        return
    }
    if h && !shown && A_TickCount - since >= 400 {
        ToolTip(GUIDE_TIPS[h], , , 19)
        shown := true
    }
}

PadAnyUsed() {
    for id, key in cfg.pad.keys
        if PadKeyUsed(key)
            return true
    return false
}

; =============================================================================
;  Tray
; =============================================================================
SetupTray() {
    A_IconTip := APP_NAME " " APP_VERSION
    m := A_TrayMenu
    m.Delete()
    m.Add("Settings...`tCtrl+Alt+H", ShowSettings)
    m.Add("Pause all shortcuts", TogglePause)
    m.Add("Check for updates", (*) => CheckForUpdates(true))
    m.Add("Report a problem...", (*) => ReportProblem())
    m.Add()
    m.Add("Restart app", AppReload)
    m.Add("Exit", (*) => ExitApp())
    m.Default := "Settings...`tCtrl+Alt+H"
    m.ClickCount := 2
    UpdateTrayIcon()
    OnMessage(0x1A, (*) => (SetTimer(UpdateTrayIcon, -500), SetTimer(ApplyAppMode, -500)))   ; WM_SETTINGCHANGE: Windows theme may have changed
}

; White icon on a dark taskbar, black icon on a light one. While a call is deafened: big red
; headphones with a small solid mouse in the corner; while the microphone is off: the same with
; a red microphone.
UpdateTrayIcon() {
    light := 0
    try light := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme")
    ; Braces needed: a "try" without them would swallow the "else" (v2's try has its own else).
    if A_IsCompiled {
        try TraySetIcon(A_ScriptFullPath, -(light ? 301 : 300) - (CALL_DEAF != "" ? 4 : MIC_MUTED ? 2 : 0), true)   ; (true: kept while suspended)
    } else {
        try TraySetIcon(A_ScriptDir "\icons\tray-" (light ? "black" : "white") (CALL_DEAF != "" ? "-deaf" : MIC_MUTED ? "-mic" : "") ".ico", , true)
    }
    A_IconTip := APP_NAME " " APP_VERSION (CALL_DEAF != "" ? " (deafened: " AppName(CALL_DEAF) ")" : MIC_MUTED ? " (microphone off)" : "")
    TrayPin(CALL_DEAF != "" || MIC_MUTED)
}

; Windows 11 tucks tray icons away behind the ^ arrow. While the microphone is off or a call is
; deafened, HK-Master's icon is put on the taskbar itself (IsPromoted = 1 in its entry under
; NotifyIconSettings: the switch in Settings > Personalization > Taskbar > Other system tray
; icons), and put back as it was afterwards. What was changed is kept in the INI ([State]
; TrayPinned), so a restart puts it back too. Windows 10 has no such entries: nothing happens.
TrayPin(on) {
    static base := "HKCU\Control Panel\NotifyIconSettings"
    saved := ""
    try saved := IniRead(INI, "State", "TrayPinned", "")
    if on {
        if saved != ""                          ; (already done)
            return
        SplitPath(A_IsCompiled ? A_ScriptFullPath : A_AhkPath, &me)
        try Loop Reg, base, "K" {
            key := base "\" A_LoopRegName
            path := "", tip := "", was := ""
            try path := RegRead(key, "ExecutablePath")
            SplitPath(path, &fn)
            if fn != me
                continue
            try tip := RegRead(key, "InitialTooltip")
            if !A_IsCompiled && !InStr(tip, APP_NAME)        ; (other AutoHotkey scripts share the exe)
                continue
            try was := RegRead(key, "IsPromoted")
            if was = 1                          ; already on the taskbar: leave it
                continue
            RegWrite(1, "REG_DWORD", key, "IsPromoted")
            saved .= A_LoopRegName ":" was "|"
        }
        try IniWrite(saved = "" ? "-" : saved, INI, "State", "TrayPinned")
        return
    }
    if saved = ""
        return
    for item in StrSplit(saved, "|")
        if RegExMatch(item, "^(.+):(\d*)$", &m) {
            key := base "\" m[1], now := ""
            try now := RegRead(key, "IsPromoted")
            if now != 1                         ; changed by hand meanwhile: leave it
                continue
            ; (braces: v2's "try" has its own "else")
            if m[2] = "" {
                try RegDelete(key, "IsPromoted")
            } else {
                try RegWrite(m[2], "REG_DWORD", key, "IsPromoted")
            }
        }
    try IniDelete(INI, "State", "TrayPinned")
}

TogglePause(name, pos, menu) {
    Suspend -1
    menu.ToggleCheck(name)
    FS_Stop()
}

; =============================================================================
;  Settings window
; =============================================================================
ShowSettings(*) {
    global SettingsGui, PENDING, REOPEN, BTN, BTN_HOT, SLIDERS, SLIDER_OF, UPD_LABEL
    if SettingsGui {                                   ; already open: bring it back (not Show(): it would re-size it)
        if DllCall("IsIconic", "ptr", SettingsGui.Hwnd)
            DllCall("ShowWindow", "ptr", SettingsGui.Hwnd, "int", 9)    ; SW_RESTORE
        try WinActivate("ahk_id " SettingsGui.Hwnd)
        return
    }
    u := PENDING ? PENDING : cfg          ; unsaved choices survive a theme change (see ThemeChanged)
    rebuilt := PENDING ? true : false
    PENDING := 0
    ro := REOPEN
    REOPEN := 0
    BTN := Map(), BTN_HOT := 0, SLIDERS := Map(), SLIDER_OF := Map()

    snips := []
    for s in u.snippets
        snips.Push({trigger: s.trigger, text: s.text})
    excl := []
    for e in u.fs.canvas
        excl.Push(e)

    global ANCH := Map()
    g := Gui("+MinimizeBox +Resize", AppTitle())
    SettingsGui := g
    g.SetFont("s9", "Segoe UI")
    SetWindowIcons(g)

    ; ---- Tab bar ----------------------------------------------------------------
    ; Our own tabs (plain text + an accent bar) instead of a Windows tab control, because
    ; the Windows one can't be drawn dark. Each page's controls are shown / hidden by ShowPage.
    tabs := [], pages := [], known := Map(), curPage := 1
    g.SetFont("s10")
    for i, name in ["Shortcuts", "Text shortcuts", "Hotkeys", "Numpad Dashboard", "Scrolling", "General"] {
        t := g.AddText("x" (10 + (i - 1) * 134) " y10 w130 h28 Center +0x200", name)   ; 0x200 = centred vertically
        t.role := "tab"
        t.OnEvent("Click", ShowPage.Bind(i))
        tabs.Push(t), pages.Push([])
    }
    g.SetFont("s9")
    bar := g.AddText("x10 y38 w130 h3"), bar.role := "bar"
    sep := Anchor(g.AddText("x10 y41 w830 h1"), "w"), sep.role := "line"
    for hwnd, ctrl in g
        known[hwnd] := true

    ; ---- Page 1: the illustrated guide (its own scrollable child window) --------
    guideWin := ShortcutGuide(g)
    guideSb := ScrollOverlay(g, "guide")                      ; our scroll bar, shown with page 1
    pages[1].Push(guideSb), known[guideSb.Hwnd] := true

    ; ---- Page 2: text shortcuts -------------------------------------------------
    SecHeader(g, "x20 y56 w810", "Type a short code, get the full text")
    LvHeader(g, 20, 86, 810, [["You type", 160], ["You get", 600]])
    lv := NewList(g, "x20 y112 w810 h502", ["You type", "You get"], "wh")
    tBtn1 := AddBtn(g, "x20 y624 w90", "Add...")
    tBtn2 := AddBtn(g, "x+8 w90", "Edit...")
    tBtn3 := AddBtn(g, "x+8 w90", "Delete")
    tBtn1.OnEvent("Click", (*) => AddSnip()), tBtn2.OnEvent("Click", (*) => EditSnip()), tBtn3.OnEvent("Click", (*) => DelSnip())
    Anchor(tBtn1, "y"), Anchor(tBtn2, "y"), Anchor(tBtn3, "y")
    lv.OnEvent("DoubleClick", (ctrl, row) => (row ? EditSnip() : 0))
    RefreshLV()
    EndPage(2)

    ; ---- Page 3: mouse & keys ---------------------------------------------------
    mk := PanelMark(g)
    SecHeader(g, "x20 y58 w110", "Caps Lock")
    ; Each section's switch sits beside its header; unticked, the section (its header too) is
    ; greyed out and doesn't respond (PanelState). PanelMark / PanelSince collect its controls;
    ; the switch itself stays as it is.
    shiftEn := AddCheck(g, 135, 59, u.caps.shiftToggle, "", 1, () => PanelState(pShift, shiftEn.Value))
    Muted(g.AddText("x20 y84 w300", "Shift + Caps Lock turns it on / off."))
    Muted(g.AddText("x20 y102 w300", "Caps Lock alone does nothing."))
    pShift := PanelSince(g, mk)

    ; Start key (left Win): the key held with Win to switch it off / on, and to use it once
    ; while it is off. The two can't be the same key: picking the other's key swaps them.
    mk := PanelMark(g)
    SecHeader(g, "x20 y144 w110", "Start key")
    winEn := AddCheck(g, 135, 145, u.win.enabled, "", 1, () => PanelState(pWin, winEn.Value))
    modNames := []
    for m in START_MODS()
        modNames.Push(m[2])
    winTogSel := 1, winOnceSel := 4
    for i, m in START_MODS() {
        if m[1] = u.win.toggle
            winTogSel := i
        if m[1] = u.win.once
            winOnceSel := i
    }
    g.AddText("x20 y182 w110", "Off / on")
    winTog := DropBtn(g, "x135 y176 w120", modNames, winTogSel)
    Muted(g.AddText("x263 y182 w60", "+ Win"))
    g.AddText("x20 y216 w110", "Once, while off")
    winOnce := DropBtn(g, "x135 y210 w120", modNames, winOnceSel)
    Muted(g.AddText("x263 y216 w60", "+ Win"))
    winTog.onPick := (b, old) => (winOnce.sel = b.sel ? (winOnce.sel := old, winOnce.Text := winOnce.items[old]) : 0)
    winOnce.onPick := (b, old) => (winTog.sel = b.sel ? (winTog.sel := old, winTog.Text := winTog.items[old]) : 0)
    pWin := PanelSince(g, mk)

    ; Microphone: one shortcut mutes / unmutes every microphone (MicToggle). One key with
    ; Ctrl / Alt / Shift / Win (Ctrl + Caps Lock), or two keys held together (Caps Lock + Space);
    ; any order works (see ChordKeys); three or more keys besides the modifiers are not used.
    ; What it mutes: every microphone, or only the call's (CallFind; no call: every one). Deafen:
    ; the call's sound and microphone (DeafToggle); its box emptied = no deafen shortcut.
    ; A band across the page: mute on the left, deafen on the right (like Media Control's rows).
    micSep := Anchor(g.AddText("x20 y298 w810 h1"), "w"), micSep.role := "line"
    mk := PanelMark(g)
    SecHeader(g, "x20 y314 w110", "Microphone")
    micEn := AddCheck(g, 135, 315, u.mic.enabled, "", 1, () => PanelState(pMic, micEn.Value))
    g.AddText("x20 y352 w110", "Mute / unmute")
    micKb := KeyBox(g, "x135 y346 w162", u.mic.keys)            ; (its × ends at 323)
    g.AddText("x20 y386 w110", "What it mutes")
    micMode := DropBtn(g, "x135 y380 w190", ["All microphones", "Only the call"], u.mic.mode = "call" ? 2 : 1)
    deafLbl := g.AddText("x345 y352", "Deafen the call")
    deafKb := Anchor(KeyBox(g, "x460 y346 w342", u.mic.deafKeys), "x")   ; × ends at 830
    Anchor(deafKb.clr, "x")
    LeaderLine(g, deafLbl, 460)
    Anchor(Muted(g.AddText("x460 y386 w370", "Mutes the call app's sound and the microphone.")), "x")
    pMic := PanelSince(g, mk)

    ; Media Control on the right. Its boxes sit at the page's right edge and follow it when the
    ; window is made wider; a thin line joins each label to its box (its menus open below the boxes).
    mk := PanelMark(g)
    SecHeader(g, "x345 y58 w110", "Media Control")
    capsEn := AddCheck(g, 460, 59, u.caps.enabled, "", 1, () => PanelState(pMedia, capsEn.Value))
    holdLbl := g.AddText("x345 y88", "Hold")
    trigNames := []
    for t in TRIGGERS()
        trigNames.Push(t[2])
    trigSel := 1
    for i, t in TRIGGERS()
        if t[1] = u.caps.trigger
            trigSel := i
    trigDd := Anchor(DropBtn(g, "x460 y82 w370", trigNames, trigSel), "x")
    LeaderLine(g, holdLbl, 460)
    capsEd := Map()
    for i, row in [["wheelUp", "Wheel up"], ["wheelDown", "Wheel down"], ["mButton", "Middle click"]
                 , ["xButton2", "Forward button"], ["xButton1", "Back button"]] {
        y := 116 + (i - 1) * 34
        rowLbl := g.AddText("x345 y" (y + 4), row[2])
        kb := capsEd[row[1]] := KeyBox(g, "x460 y" y " w342", u.caps.%row[1]%, true)   ; × ends at 830
        Anchor(kb, "x"), Anchor(kb.clr, "x")
        LeaderLine(g, rowLbl, 460)
    }
    pMedia := PanelSince(g, mk)

    ; A line across the page; Side buttons below it: the mouse on the left, the apps on the right.
    sepMk := Anchor(g.AddText("x20 y426 w810 h1"), "w"), sepMk.role := "line"
    mk := PanelMark(g)
    SecHeader(g, "x20 y442 w110", "Side buttons")
    sideEn := AddCheck(g, 135, 443, u.side.enabled, "", 1, () => PanelState(pSide, sideEn.Value))
    Muted(g.AddText("x20 y468 w300", "Not in dialogs or File Explorer."))
    MouseArt(g, 20, 488)

    sides := []
    for e in u.side.list
        sides.Push({app: e.app, back: e.back, fwd: e.fwd, both: e.both})
    LvHeader(g, 345, 442, 485, [["App", 150], ["Back", 110], ["Forward", 120], ["Both", 100]])
    sideLv := NewList(g, "x345 y468 w485 h134", ["App", "Back", "Forward", "Both"], "wh")
    sideLv.off := false                                        ; true while Side buttons is switched off
    sBtn1 := AddBtn(g, "x345 y612 w90", "Add...")
    sBtn2 := AddBtn(g, "x+8 w90", "Edit...")
    sBtn3 := AddBtn(g, "x+8 w90", "Delete")
    sBtn1.OnEvent("Click", (*) => AddSide()), sBtn2.OnEvent("Click", (*) => EditSide()), sBtn3.OnEvent("Click", (*) => DelSide())
    Anchor(sBtn1, "y"), Anchor(sBtn2, "y"), Anchor(sBtn3, "y")
    sideLv.OnEvent("DoubleClick", (ctrl, row) => (row && !ctrl.off ? EditSide() : 0))
    RefreshSides()
    pSide := PanelSince(g, mk)
    EndPage(3)

    ; ---- Page 4: numpad buttons (see PadPage) -----------------------------------
    padPg := PadPage(g, u.pad)
    EndPage(4)

    ; ---- Page 5: fast scroll ----------------------------------------------------
    mk := PanelMark(g)
    fsEn := AddCheck(g, 20, 58, u.fs.enabled, "Fast scroll  (Shift + wheel)", 360, () => PanelState(pFast, fsEn.Value))
    SecHeader(g, "x20 y102 w400", "Speed")
    fsBoost := AddSlideRow("Kick per flick",        136, u.fs.boost, 5, 100)
    fsMax   := AddSlideRow("Top speed",             168, u.fs.max, 50, 800)
    fsHeld  := AddSlideRow("Glide: Shift held",     200, u.fs.glideHeld, 0, 100)
    fsRel   := AddSlideRow("Glide: Shift released", 232, u.fs.glideRelease, 0, 100)
    fsReset := Anchor(AddBtn(g, "x740 y96 w90", "Reset"), "x")   ; back to the default speeds
    fsReset.OnEvent("Click", (*) => (SetSlide(fsBoost, 30), SetSlide(fsMax, 400), SetSlide(fsHeld, 60), SetSlide(fsRel, 3)))
    SecHeader(g, "x20 y288 w400", "Excluded apps")
    ; The list takes the extra width when the window is made wider; the buttons and notes keep
    ; their size and stay at the right edge.
    exLv := NewList(g, "x20 y318 w470 h324", ["App"], "wh")
    aBtn1 := Anchor(AddBtn(g, "x506 y318 w130", "Add app..."), "x")
    aBtn2 := Anchor(AddBtn(g, "x506 y354 w130", "Remove"), "x")
    aBtn1.OnEvent("Click", (*) => ChooseApp(g, AddExclude)), aBtn2.OnEvent("Click", (*) => DelExclude())
    Anchor(Muted(g.AddText("x506 y398 w300", "No fast scroll in these apps.")), "x")
    Anchor(Muted(g.AddText("x506 y420 w300", "Revit and CAD canvases are skipped automatically.")), "x")
    RefreshEx()
    pFast := PanelSince(g, mk)
    ; Side scroll: its own switch on the top line (on even with fast scroll off); stays at the
    ; right edge when the window is made wider.
    fsH := AddCheck(g, 460, 58, u.fs.hscroll, "Side scroll  (Ctrl + Shift + wheel)", 340)
    Anchor(fsH, "x"), Anchor(fsH.lbl, "x")
    EndPage(5)

    ; ---- Page 6: general --------------------------------------------------------
    SecHeader(g, "x20 y58 w400", "Look")
    themeCards := []
    for i, tc in [["auto", "Auto"], ["light", "Light"], ["dark", "Dark"]]
        themeCards.Push(ThemeCard(g, 20 + (i - 1) * 108, 88, tc[1], tc[2], PickTheme))
    glassSw := ToggleSwitch(g, 20, 198, () => cfg.glass, () => GlassSupported()
        , "Frosted glass", "Frosted glass (needs newer Windows)", PickGlass)
    glassSw.lbl.Move(, , 200)                            ; room for the accent colour on the same line
    ; Accent colour, at the end of the Frosted glass line: a button with the colour and its name
    ; that opens the swatch picker (AccentPicker).
    Muted(g.AddText("x226 y200 w58 Right", "Accent"))
    AccentButton(g, 292, 194, 128, PickAccent)

    SecHeader(g, "x20 y262 w400", "Startup")
    startEn := AddCheck(g, 20, 292, InstalledHere() ? (u.HasOwnProp("start") ? u.start : StartupOn()) : false
        , "Start with Windows", 400, (*) => SetStartup(startEn.Value))   ; takes effect at once
    if !InstalledHere() {                                ; a portable copy can't start with Windows
        startEn.Enabled := false
        Muted(g.AddText("x70 y315 w352", "Install the app to use this."))
    }

    SecHeader(g, "x20 y370 w400", "Install")
    g.AddText("x20 y402 w400", InstalledHere() ? "✔  Installed" : (A_IsCompiled ? "Portable copy (not installed)" : "Running as a script"))
    instBtn := AddBtn(g, "x20 y428 w150", InstalledHere() ? "Uninstall..." : (FileExist(INSTALL_EXE) ? "Update..." : "Install..."))
    instBtn.OnEvent("Click", (*) => (InstalledHere() ? UninstallApp() : InstallFlow()))
    if !A_IsCompiled
        BtnDisable(instBtn)
    Muted(g.AddText("x182 y434 w250", InstalledHere() ? "Also in Windows Settings > Apps." : "Copies to AppData, starts with Windows."))

    SecHeader(g, "x20 y520 w400", "Backup")
    AddBtn(g, "x20 y550 w120", "Export...").OnEvent("Click", (*) => ExportSettings(g))
    AddBtn(g, "x+8 w120", "Import...").OnEvent("Click", (*) => ImportSettings(g))
    Muted(g.AddText("x272 y556 w170", "All your settings."))

    ; The right column (Updates ... Help) keeps its size and stays at the right edge when the
    ; window is made wider (all its controls are anchored "x" below).
    rightMk := PanelMark(g)
    SecHeader(g, "x460 y58 w370", "Updates")
    UPD_LABEL := g.AddText("x460 y92 w370", UpdateStatusText())
    autoUpd := AddCheck(g, 460, 120, IniRead(INI, "General", "AutoUpdate", 1) = 1, "Check for updates automatically", 340
        , (*) => IniWrite(autoUpd.Value ? 1 : 0, INI, "General", "AutoUpdate"))      ; takes effect at once
    updBtn := AddBtn(g, "x460 y152 w116", "Check now")
    updBtn.OnEvent("Click", (*) => CheckForUpdates(true))
    AddBtn(g, "x+8 w116", "Release notes").OnEvent("Click", (*) => ShowNotes(g))
    AddBtn(g, "x+8 w116", "GitHub repo").OnEvent("Click", (*) => Run(REPO_URL))

    SecHeader(g, "x460 y250 w370", "Notifications")
    trayNote := AddCheck(g, 460, 280, IniRead(INI, "General", "HideTrayNotice", 0) != 1
        , "Tell me when the app keeps running in the tray", 360
        , (*) => IniWrite(trayNote.Value ? 0 : 1, INI, "General", "HideTrayNotice"))   ; takes effect at once

    SecHeader(g, "x460 y370 w370", "Settings file")
    Muted(g.AddText("x460 y402 w370 h34", INI))
    AddBtn(g, "x460 y440 w140", "Open folder").OnEvent("Click", (*) => Run('"' DATA_DIR '"'))

    SecHeader(g, "x460 y520 w370", "Help")
    AddBtn(g, "x460 y550 w170", "Report a problem...").OnEvent("Click", (*) => ReportProblem(DropExclude))
    Muted(g.AddText("x642 y556 w190", "Fixes it or tells us."))
    for rcol in PanelSince(g, rightMk)
        Anchor(rcol, "x")
    EggAdd(g)                                            ; (a surprise in the gap when the window is wide)
    EndPage(6)

    ; ---- Bottom buttons (all pages) ---------------------------------------------
    sep2 := Anchor(g.AddText("x10 y664 w830 h1"), "wy"), sep2.role := "line"
    applyBtn := Anchor(AddBtn(g, "x636 y676 w100", "Apply", true), "xy")
    applyBtn.OnEvent("Click", ApplyClick)
    closeBtn := Anchor(AddBtn(g, "x+8 w100", "Close"), "xy")
    closeBtn.danger := true                        ; red, both as Close and as Cancel
    BtnRender(closeBtn, false)
    closeBtn.OnEvent("Click", CloseGui)
    g.OnEvent("Close", CloseGui)
    g.OnEvent("Escape", CloseGui)
    TitleBar(g, AppTitle(), ["min", "max", "close"], 850)    ; 850 = the width the page layout is made for
    ApplyTheme(g)
    if !InstalledHere()
        startEn.lbl.SetFont("c" ThemeColors().muted)          ; greyed out
    Panels()
    ShowPage(ro ? ro.page : 1)
    ; 850 x SET_H (smaller only on a screen too short for it: then the bottom of a page may be cut).
    MonitorGetWorkArea(MonitorGetPrimary(), , &wt, , &wb)
    sc := A_ScreenDPI / 96
    fitH := Min(SET_H, Floor((wb - wt) / sc))
    ShowTitled(g, ro ? "x" ro.x " y" ro.y : "", ro ? ro.w : 850, ro ? ro.h : fitH)
    g.Opt("+MinSize" Round(850 * sc) "x" Round(fitH * sc))
    g.OnEvent("Size", GuiSize)
    g.GetClientPos(, , &cw, &ch)
    GuiSize(g, 0, cw, ch)

    ; Apply is greyed out and the button says Close until something is changed;
    ; then Apply lights up and Close becomes Cancel (closes without saving).
    global BASE_SIG
    if !rebuilt
        BASE_SIG := ConfigSig(BuildConfig())
    dirty := -1
    SetTimer(DirtyTick, 250)
    DirtyTick()

    ; ---- helpers -----------------------------------------------------------
    ; Window resized: stretch / move the anchored controls, the guide and the list columns.
    GuiSize(gg, minMax, w, h) {
        if minMax = -1
            return
        k := A_ScreenDPI / 96
        dw := Round(w / k) - 850, dh := Round(h / k) - SET_H         ; (laid out for 850 x SET_H, title bar included)
        SendMessage(0x0B, 0, 0, gg)                     ; WM_SETREDRAW off: move everything, then paint once (no flashing)
        for hw, a in ANCH {
            if !DllCall("IsWindow", "ptr", hw)
                continue
            DllCall("SetWindowPos", "ptr", hw, "ptr", 0
                , "int", Round((a.x + (InStr(a.f, "x") ? dw : 0)) * k), "int", Round((a.y + (InStr(a.f, "y") ? dh : 0)) * k)
                , "int", InStr(a.f, "g") && dw <= 0 ? 0 : Round((a.w + (InStr(a.f, "w") ? dw : 0)) * k)   ; g: only once wider
                , "int", Round((a.h + (InStr(a.f, "h") ? dh : 0)) * k)
                , "uint", 0x14)                         ; NOZORDER | NOACTIVATE
        }
        PlaceGuide(guideWin, 10, 48 + TB_H, 830 + dw, 612 + dh)
        EggCheck()
        ScrollPlace(guideSb)
        if TITLED.Has(gg.Hwnd)                          ; maximise / restore picture
            for tbtn in TITLED[gg.Hwnd].btns
                TitleBtnDraw(tbtn)
        if curPage != 1
            DllCall("ShowWindow", "ptr", guideWin.Hwnd, "int", 0)
        GuideScroll(0)
        FitList(lv, [160])
        FitList(sideLv, [150, 110, 120])
        FitList(exLv, [])
        FitList(padPg.lv, [])
        SendMessage(0x0B, 1, 0, gg)                     ; WM_SETREDRAW on
        DllCall("RedrawWindow", "ptr", gg.Hwnd, "ptr", 0, "ptr", 0, "uint", 0x185)   ; repaint everything
    }

    ; Give the last column all the width that is left.
    FitList(list, fixed) {
        k := A_ScreenDPI / 96
        list.GetPos(, , &lw)
        used := 0
        for i, f in fixed {
            list.ModifyCol(i, Round(f * k))
            used += Round(f * k)
        }
        last := Max(60, lw - used - Round(24 * k))
        list.ModifyCol(fixed.Length + 1, last)
        ; Round corners, like the buttons (a window region: Windows owns it once set).
        wr := Buffer(16)
        DllCall("GetWindowRect", "ptr", list.Hwnd, "ptr", wr)
        rw := NumGet(wr, 8, "int") - NumGet(wr, 0, "int"), rh := NumGet(wr, 12, "int") - NumGet(wr, 4, "int")
        d := Round(14 * k)
        DllCall("SetWindowRgn", "ptr", list.Hwnd, "ptr", DllCall("CreateRoundRectRgn", "int", 0, "int", 0, "int", rw + 1, "int", rh + 1, "int", d, "int", d, "ptr"), "int", 1)
        if list.HasOwnProp("sb")
            ScrollPlace(list.sb)                               ; (narrows that region by the scroll bar)
        ; Column separators: a 1 px line at each column edge, the list's full height, on top.
        if !list.HasOwnProp("seps") || !list.seps.Length
            return
        rc := Buffer(16)
        DllCall("GetWindowRect", "ptr", list.Hwnd, "ptr", rc)
        DllCall("MapWindowPoints", "ptr", 0, "ptr", g.Hwnd, "ptr", rc, "uint", 2)
        lx := NumGet(rc, 0, "int"), ly := NumGet(rc, 4, "int"), lh := NumGet(rc, 12, "int") - ly
        x := 0
        dark := ThemeColors().dark            ; the dark list theme draws its own column lines: ours get 0 width
        for i, sp in list.seps {
            endLine := i > fixed.Length                ; the line after the last column
            x += endLine ? last : Round(fixed[i] * k)
            DllCall("SetWindowPos", "ptr", sp.Hwnd, "ptr", 0, "int", lx + x - Round((endLine ? 1 : 4) * k), "int", ly
                , "int", dark ? 0 : Max(1, Round(k)), "int", lh, "uint", 0x10)     ; HWND_TOP, NOACTIVATE
        }
    }

    ; Every control created since the last call belongs to page n.
    EndPage(n) {
        for hwnd, ctrl in g
            if !known.Has(hwnd) {
                pages[n].Push(ctrl)
                known[hwnd] := true
            }
    }

    ShowPage(n, *) {
        curPage := n
        if IsObject(PAD_UI)                             ; numpad keys pick keys while page 4 is in front
            PAD_UI.shown := n = 4
        for i, list in pages
            for ctrl in list
                if i != n
                    ctrl.Visible := false
        for ctrl in pages[n] {                          ; light glass: a layered control shown for the first
            ctrl.Visible := true                        ; time is black until it paints, so paint it right away
            if LAYERED.Has(ctrl.Hwnd)
                DllCall("RedrawWindow", "ptr", ctrl.Hwnd, "ptr", 0, "ptr", 0, "uint", 0x0585)
        }
        if GUIDE.page                                   ; the guide is placed once the window is shown
            DllCall("ShowWindow", "ptr", guideWin.Hwnd, "int", n = 1 ? 8 : 0)
        t := ThemeColors()
        for i, tc in tabs
            tc.SetFont(i = n ? "bold c" t.fg : "norm c" t.muted)
        bar.Move(10 + (n - 1) * 134)
        if t.HasOwnProp("key")                          ; light glass: controls just shown paint again
            SetTimer(RepaintLayered.Bind(g.Hwnd), -30)
    }

    ; A slider with its number: label, bar, value. The bar fills the row; the number sits at the
    ; right edge, and both follow the window when it is made wider.
    AddSlideRow(label, y, value, lo, hi) {
        g.AddText("x20 y" (y + 4) " w200", label)
        sl := Anchor(g.AddSlider("x225 y" y " w535 h28 Range" lo "-" hi " ToolTip NoTicks", Min(hi, Max(lo, Round(value)))), "w")
        vt := PillBox(g, 770, y + 2, 60, 24, sl.Value)            ; type a value
        Anchor(vt.pill, "x"), Anchor(vt, "x")
        sl.OnEvent("Change", (c, *) => (vt.Text != c.Value ? vt.Text := c.Value : 0))
        vt.OnEvent("Change", (e, *) => SlideTyped(sl, e, lo, hi, false))
        vt.OnEvent("LoseFocus", (e, *) => SlideTyped(sl, e, lo, hi, true))
        SLIDERS[sl.Hwnd] := {sl: sl, vt: vt, lo: lo, hi: hi}
        SLIDER_OF[vt.Hwnd] := sl.Hwnd, SLIDER_OF[vt.pill.Hwnd] := sl.Hwnd   ; the wheel over the box moves it too
        sl.OnNotify(-12, SliderThumbDraw)              ; NM_CUSTOMDRAW: our own pill-shaped thumb
        return sl
    }

    ; The theme is applied the moment it is picked: save it, then rebuild this window in the
    ; new colours with everything the user has typed so far kept.
    DirtyTick() {
        if !DllCall("IsWindow", "ptr", g.Hwnd) {
            SetTimer(DirtyTick, 0)
            return
        }
        d := ConfigSig(BuildConfig()) != BASE_SIG
        if d = dirty
            return
        dirty := d
        applyBtn.Enabled := d, applyBtn.dis := !d
        BtnRender(applyBtn, false)
        closeBtn.Text := d ? "Cancel" : "Close"
    }

    ; Where the window is, to rebuild it in the same place.
    WinState() {
        WinGetPos(&wx, &wy, , , g.Hwnd)
        g.GetClientPos(, , &cw2, &ch2)
        k2 := A_ScreenDPI / 96
        return {page: curPage, x: wx, y: wy, w: Round(cw2 / k2), h: Round(ch2 / k2)}
    }

    ; A theme card was clicked: switch at once, recolouring this window in place.
    PickTheme(key) {
        if cfg.theme = key
            return
        cfg.theme := key
        IniWrite(key, INI, "General", "Theme")
        FadeRetheme()
    }

    ; An accent colour was picked: same in-place recolour as a theme change.
    PickAccent(v) {
        if cfg.accent = v
            return
        cfg.accent := v
        IniWrite(v, INI, "General", "Accent")
        FadeRetheme()
    }

    ; The frosted-glass switch was flipped: same in-place recolour as a theme change.
    PickGlass(on) {
        cfg.glass := on
        IniWrite(on ? 1 : 0, INI, "General", "Glass")
        FadeRetheme()
    }

    FadeRetheme() {
        covers := [FadeCover(g)]                      ; the old look stays on top while we recolour
        for hd, dlg in APPDLGS
            covers.Push(FadeCover(dlg))
        ApplyAppMode()
        Retheme()
        FadeAway(covers)
    }

    ; Each section greyed out or not, by its switch.
    Panels() {
        PanelState(pShift, shiftEn.Value), PanelState(pMedia, capsEn.Value), PanelState(pWin, winEn.Value), PanelState(pMic, micEn.Value)
        PanelState(pSide, sideEn.Value), PanelState(pFast, fsEn.Value)
        padPg.panels.Call()
    }

    Retheme() {
        t := ThemeColors()
        ApplyTheme(g)
        SetWindowIcons(g)
        for hd, dlg in APPDLGS {                          ; open messages follow the theme too
            try {
                ApplyTheme(dlg)
                for hc, c in dlg
                    if c.HasOwnProp("drawFn") && !BTN.Has(hc)
                        c.drawFn.Call(c, false)
                DllCall("SetWindowPos", "ptr", hd, "ptr", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x37)
                DllCall("RedrawWindow", "ptr", hd, "ptr", 0, "ptr", 0, "uint", 0x0185)
            }
        }
        for hw, b in BTN
            try BtnRender(b, false)
        for hw, ctrl in g
            if ctrl.HasOwnProp("drawFn") && !BTN.Has(hw)
                try ctrl.drawFn.Call(ctrl, false)
        for hs in SLIDERS
            RefreshSlider(hs)
        ApplyTheme(guideWin)
        for hw, ctrl in guideWin                          ; its drawn pictures (the numpad grid)
            if ctrl.HasOwnProp("drawFn")
                try ctrl.drawFn.Call(ctrl, false)
        DllCall("uxtheme\SetWindowTheme", "ptr", guideWin.Hwnd, t.dark ? "str" : "ptr", t.dark ? "DarkMode_Explorer" : 0, "ptr", 0)
        if !InstalledHere()
            startEn.lbl.SetFont("c" t.muted)
        Panels()                                          ; greyed-out sections stay greyed out
        ShowPage(curPage)                                 ; tab colours
        DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x37)  ; repaint the title bar
        g.GetClientPos(, , &cw4, &ch4)
        GuiSize(g, 0, cw4, ch4)                           ; repaints everything
        ; Finish all painting now (under the fade cover), so the fade never shows half-drawn frames.
        for wh in [g.Hwnd, guideWin.Hwnd]
            DllCall("RedrawWindow", "ptr", wh, "ptr", 0, "ptr", 0, "uint", 0x0185)   ; INVALIDATE|ERASE|ALLCHILDREN|UPDATENOW
    }

    RefreshSides() {
        sideLv.Delete()
        for e in sides
            sideLv.Add(, e.app, PrettyKeys(e.back), PrettyKeys(e.fwd), PrettyKeys(e.both))
    }

    AddSide() {
        r := SideAppDialog(g)
        if !r
            return
        for i, e in sides
            if e.app = r.app {
                sides[i] := r
                RefreshSides()
                return
            }
        sides.Push(r)
        RefreshSides()
    }

    EditSide() {
        row := sideLv.GetNext()
        if !row
            return
        r := SideAppDialog(g, sides[row])
        if !r
            return
        sides[row] := r
        RefreshSides()
        sideLv.Modify(row, "Select Focus")
    }

    DelSide() {
        row := sideLv.GetNext()
        if !row
            return
        sides.RemoveAt(row)
        RefreshSides()
    }

    RefreshLV() {
        lv.Delete()
        for s in snips
            lv.Add(, s.trigger, StrReplace(s.text, "`n", "  |  "))
    }

    FindSnip(t, skip := 0) {
        for i, s in snips
            if i != skip && s.trigger = t
                return i
        return 0
    }

    AddSnip() {
        r := SnippetDialog(g)
        if !r
            return
        if FindSnip(r.trigger) {
            MsgBox("The trigger '" r.trigger "' already exists.", "Text shortcut", "Icon! Owner" g.Hwnd)
            return
        }
        snips.Push(r)
        RefreshLV()
    }

    EditSnip() {
        row := lv.GetNext()
        if !row
            return
        r := SnippetDialog(g, snips[row].trigger, snips[row].text)
        if !r
            return
        if FindSnip(r.trigger, row) {
            MsgBox("The trigger '" r.trigger "' already exists.", "Text shortcut", "Icon! Owner" g.Hwnd)
            return
        }
        snips[row] := r
        RefreshLV()
        lv.Modify(row, "Select Focus")
    }

    DelSnip() {
        row := lv.GetNext()
        if !row
            return
        snips.RemoveAt(row)
        RefreshLV()
    }

    RefreshEx() {
        exLv.Delete()
        for e in excl
            exLv.Add(, e)
    }

    AddExclude(exe) {
        for e in excl
            if e = exe
                return
        excl.Push(exe)
        RefreshEx()
    }

    DropExclude(exe) {                     ; the report flow removed exe from the canvas list
        for i, e in excl
            if e = exe {
                excl.RemoveAt(i)
                break
            }
        RefreshEx()
    }

    DelExclude() {
        row := exLv.GetNext()
        if !row
            return
        excl.RemoveAt(row)
        RefreshEx()
    }

    ; Everything currently shown in the window, as a settings object (nothing is saved here).
    BuildConfig() {
        c := {snippets: snips, caps: {}, side: {}, fs: {}, win: {}, mic: {}}
        c.theme := cfg.theme
        c.glass := cfg.glass
        c.accent := cfg.accent
        c.start := startEn.Value
        c.mic.enabled := micEn.Value
        c.mic.keys := KeyBoxValue(micKb)
        c.mic.mode := micMode.sel = 2 ? "call" : "all"
        c.mic.deafKeys := KeyBoxValue(deafKb)
        c.win.enabled := winEn.Value
        c.win.toggle := START_MODS()[Max(1, winTog.sel)][1]
        c.win.once := START_MODS()[Max(1, winOnce.sel)][1]
        c.caps.enabled := capsEn.Value
        c.caps.shiftToggle := shiftEn.Value
        c.caps.trigger := TRIGGERS()[Max(1, trigDd.sel)][1]
        for k, b in capsEd
            c.caps.%k% := KeyBoxValue(b)
        c.side.enabled := sideEn.Value
        c.side.list := sides
        c.fs.enabled      := fsEn.Value
        c.fs.boost        := Max(1, NumOr(fsBoost.Value, 30))
        c.fs.max          := Max(1, NumOr(fsMax.Value, 400))
        c.fs.glideHeld    := Min(100, Max(0, NumOr(fsHeld.Value, 60)))
        c.fs.glideRelease := Min(100, Max(0, NumOr(fsRel.Value, 3)))
        c.fs.hscroll      := fsH.Value
        c.fs.canvas := excl
        c.pad := padPg.get.Call()
        return c
    }

    ; Save and switch the new settings on right away; the window stays open.
    ApplyClick(*) {
        global cfg, BASE_SIG
        if dirty != 1
            return
        SaveConfig(BuildConfig())
        old := cfg
        cfg := LoadConfig()
        ReapplySettings(old)
        BASE_SIG := ConfigSig(BuildConfig())
        ; The Shortcuts page shows the new settings.
        guideWin.Destroy()
        guideWin := ShortcutGuide(g)
        g.GetClientPos(, , &cw3, &ch3)
        GuiSize(g, 0, cw3, ch3)
        DirtyTick()
    }

    CloseGui(*) {
        global SettingsGui
        SetTimer(DirtyTick, 0)
        FS_Stop()                                  ; no glide may outlive the window it scrolls
        SetTimer(SliderGlideTick, 0), SLIDERS.Clear(), SLIDER_OF.Clear()
        SettingsGui := 0
        GUIDE.hwnd := 0
        padPg.close.Call()
        g.Destroy()
        ShowTrayNotice()
    }
}

; Everything Apply saves, as one string (theme and Start with Windows apply at once, so they
; are left out). Two equal strings = nothing changed.
ConfigSig(c) {
    s := c.caps.enabled "|" c.caps.shiftToggle "|" c.caps.trigger "|" c.win.enabled "|" c.win.toggle "|" c.win.once "|" c.mic.enabled "|" c.mic.keys "|" c.mic.mode "|" c.mic.deafKeys
    for k in ["wheelUp", "wheelDown", "mButton", "xButton2", "xButton1"]
        s .= "|" c.caps.%k%
    for x in c.snippets
        s .= "`nS" x.trigger "`t" x.text
    s .= "`nside" c.side.enabled
    for e in c.side.list
        s .= "`n" e.app "`t" e.back "`t" e.fwd "`t" e.both
    s .= "`nfs" c.fs.enabled "|" c.fs.hscroll "|" Round(c.fs.boost) "|" Round(c.fs.max) "|" Round(c.fs.glideHeld) "|" Round(c.fs.glideRelease)
    for e in c.fs.canvas
        s .= "|" e
    s .= "`npad" PadSig(c.pad)
    return s
}

; The Shortcuts page: a plain guide for everyday users, two columns of "icon  keys  what it
; does" lines. Only features that are switched on are shown. It is built in a child window
; with its own scrollbar, so it scrolls when there are more lines than fit.
ShortcutGuide(g) {
    GUIDE_TIPS.Clear()
    sg := Gui("-Caption +Parent" g.Hwnd " +0x200000")   ; 0x200000 = WS_VSCROLL
    sg.MarginX := 0, sg.MarginY := 0
    col := [{x: 15, y: 12}, {x: 415, y: 12}]
    c := col[1]
    if cfg.caps.enabled {
        Header(c, "Media Control")
        tn := TriggerName(cfg.caps.trigger)
        Tip(c, "🔊", tn " + wheel", PrettyKeys(cfg.caps.wheelUp) " / " PrettyKeys(cfg.caps.wheelDown))
        Tip(c, "⏯️", tn " + middle click", PrettyKeys(cfg.caps.mButton))
        Tip(c, "⏭️", tn " + side buttons", PrettyKeys(cfg.caps.xButton2) " / " PrettyKeys(cfg.caps.xButton1))
    }
    if cfg.side.enabled {
        Header(c, "Mouse side buttons")
        Tip(c, "🖱️", "Back button", "Undo")
        Tip(c, "🖱️", "Forward button", "Redo")
        Tip(c, "🖱️", "Both buttons", "Enter")
    }
    Header(c, "Folders")
    Tip(c, "📂", "Shift + Back button", "Up one folder")
    if cfg.fs.enabled || cfg.fs.hscroll
        Header(c, "Scrolling")
    if cfg.fs.enabled
        Tip(c, "⚡", "Shift + wheel", "Fast scroll")
    if cfg.fs.hscroll
        Tip(c, "↔️", "Ctrl + Shift + wheel", "Scroll sideways")
    Header(c, "General")
    if cfg.caps.shiftToggle
        Tip(c, "🔠", "Shift + Caps Lock", "Caps Lock on / off")
    if cfg.win.enabled {
        Tip(c, "🔒", StartModName(cfg.win.toggle) " + Win", "Start key off / on")
        Tip(c, "🔓", StartModName(cfg.win.once) " + Win", "Start key once, while off")
    }
    if cfg.mic.enabled && MicUsable(cfg.mic.keys)
        Tip(c, Chr(0xE720), PrettyKeys(cfg.mic.keys), cfg.mic.mode = "call" ? "Microphone on / off (the call's)" : "Microphone on / off", MicIconFont())
    if cfg.mic.enabled && DeafUsable()
        Tip(c, Chr(0xE7F6), PrettyKeys(cfg.mic.deafKeys), "Deafen the call", MicIconFont())
    Tip(c, "⚙️", "Ctrl + Alt + H", "Open settings")

    c := col[2]
    rightMk := PanelMark(sg)                           ; the right column follows the right edge (PlaceGuide)
    if cfg.pad.enabled && PadAnyUsed() {
        Header(c, "Numpad Dashboard  (Num Lock off)")
        PadGuideGrid(sg, c)
    }
    Header(c, "Text shortcuts")
    for snip in cfg.snippets    ; one line each: "@@   your.email@mail.com"
        Tip(c, "⌨️", snip.trigger, StrReplace(StrReplace(snip.text, "`r"), "`n", " "))
    GUIDE.right := []                                  ; [hwnd, x in pixels at the original width]
    for gctl in PanelSince(sg, rightMk) {
        gctl.GetPos(&gx)
        GUIDE.right.Push([gctl.Hwnd, gx])
    }

    ; Content height in screen pixels (controls are placed in 96-dpi units and scaled).
    GUIDE.total := Round((Max(col[1].y, col[2].y) + 4) * A_ScreenDPI / 96)
    GUIDE.pos := 0, GUIDE.page := 0
    GUIDE.hwnd := sg.Hwnd
    ApplyTheme(sg)
    if ThemeColors().dark
        DllCall("uxtheme\SetWindowTheme", "ptr", sg.Hwnd, "str", "DarkMode_Explorer", "ptr", 0)  ; dark scrollbar
    return sg

    Header(c, title) {
        sg.SetFont("s10 bold", "Segoe UI")
        sg.AddText("x" c.x " y" c.y " w380 BackgroundTrans", title)
        sg.SetFont("s9 norm", "Segoe UI")
        c.y += 26
    }

    ; One row: icon, keys, what it does. Each piece is placed so the middle of what is actually
    ; drawn (measured with InkMid, not the font's line box) sits on the row's centre line.
    ; Never wraps; text that does not fit ends with "..." (0x4000); & is shown as is (0x80).
    Tip(c, icon, keys, what, font := "Segoe UI Emoji") {
        k := 96 / A_ScreenDPI
        mid := c.y + 14
        sz := font = "Segoe UI Emoji" ? 14 : 13         ; (Windows' icon font: a little smaller)
        sg.SetFont("s" sz, font)
        sg.AddText("x" (c.x + 2) " y" Round(mid - InkMid(font, sz, false, icon) * k) " w32 h40 BackgroundTrans Center", icon)
        sg.SetFont("s9 bold", "Segoe UI")
        sg.AddText("x" (c.x + 40) " y" Round(mid - InkMid("Segoe UI", 9, true, "H") * k) " w170 h22 BackgroundTrans +0x4000 +0x80", keys)
        sg.SetFont("s9 norm", "Segoe UI")
        sg.AddText("x" (c.x + 214) " y" Round(mid - InkMid("Segoe UI", 9, false, "H") * k) " w170 h22 BackgroundTrans +0x4000 +0x80", what)
        c.y += 30
    }
}

; How far down (in pixels, from the top of a text control) the middle of the drawn glyphs is.
; "H" gives the middle of capital letters for normal text; an emoji is measured as itself.
; Draws the sample once in black on white in memory and finds the first and last inked rows.
InkMid(font, size, bold, sample) {
    static cache := Map()
    key := font "|" size "|" bold "|" sample
    if cache.Has(key)
        return cache[key]
    W := 80, H := 120
    hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    bi := Buffer(40, 0)
    NumPut("uint", 40, bi, 0), NumPut("int", W, bi, 4), NumPut("int", -H, bi, 8)
    NumPut("ushort", 1, bi, 12), NumPut("ushort", 32, bi, 14)
    bits := 0
    hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits, "ptr", 0, "uint", 0, "ptr")
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    DllCall("PatBlt", "ptr", hdc, "int", 0, "int", 0, "int", W, "int", H, "uint", 0x00FF0062)   ; WHITENESS
    hf := DllCall("CreateFont", "int", -Round(size * A_ScreenDPI / 72), "int", 0, "int", 0, "int", 0
        , "int", bold ? 700 : 400, "uint", 0, "uint", 0, "uint", 0, "uint", 1, "uint", 0, "uint", 0
        , "uint", 3, "uint", 0, "str", font, "ptr")              ; 3 = no anti-aliasing: clean edges
    ofn := DllCall("SelectObject", "ptr", hdc, "ptr", hf, "ptr")
    DllCall("SetBkMode", "ptr", hdc, "int", 1)
    DllCall("SetTextColor", "ptr", hdc, "uint", 0)
    DllCall("TextOut", "ptr", hdc, "int", 4, "int", 0, "str", sample, "int", StrLen(sample))
    DllCall("GdiFlush")
    top := -1, bot := -1
    Loop H {
        y := A_Index - 1, row := bits + y * W * 4
        Loop W
            if (NumGet(row, (A_Index - 1) * 4, "uint") & 0xFFFFFF) != 0xFFFFFF {
                if top < 0
                    top := y
                bot := y
                break
            }
    }
    DllCall("SelectObject", "ptr", hdc, "ptr", ofn), DllCall("DeleteObject", "ptr", hf)
    DllCall("SelectObject", "ptr", hdc, "ptr", obm), DllCall("DeleteObject", "ptr", hbm)
    DllCall("DeleteDC", "ptr", hdc)
    m := top < 0 ? size * A_ScreenDPI / 72 * 0.7 : (top + bot + 1) / 2
    cache[key] := m
    return m
}

; Put the guide window at x, y, w, h (96-dpi units, inside the settings window) and set up its scrollbar.
PlaceGuide(sg, x, y, w, h) {
    s := A_ScreenDPI / 96
    DllCall("SetWindowPos", "ptr", sg.Hwnd, "ptr", 0, "int", Round(x * s), "int", Round(y * s)
        , "int", Round(w * s), "int", Round(h * s), "uint", 0x10)   ; on top, NOACTIVATE
    DllCall("ShowWindow", "ptr", sg.Hwnd, "int", 8)    ; SW_SHOWNA
    GUIDE.page := Round(h * s)
    ; The right column moves right by however much wider than 830 the guide is (kept at its
    ; scrolled height).
    if GUIDE.HasOwnProp("right") {
        dx := Round(Max(0, w - 830) * s)
        rc := Buffer(16)
        for r in GUIDE.right {
            DllCall("GetWindowRect", "ptr", r[1], "ptr", rc)
            DllCall("MapWindowPoints", "ptr", 0, "ptr", sg.Hwnd, "ptr", rc, "uint", 2)
            DllCall("SetWindowPos", "ptr", r[1], "ptr", 0, "int", r[2] + dx, "int", NumGet(rc, 4, "int")
                , "int", 0, "int", 0, "uint", 0x15)    ; NOSIZE | NOZORDER | NOACTIVATE
        }
    }
    GuideScrollBar()
    static hooked := false
    if !hooked {
        OnMessage(0x115, GuideMsg)                     ; WM_VSCROLL
        OnMessage(0x20A, GuideMsg)                     ; WM_MOUSEWHEEL
        hooked := true
    }
}

; Mouse wheel over a slider: wheel up = more (Windows does the opposite by default).
SliderWheel(wParam, lParam, msg, hwnd) {
    if !OverSlider()
        return
    delta := (wParam >> 16) & 0xFFFF
    delta := delta >= 0x8000 ? delta - 0x10000 : delta
    SliderStep(delta > 0 ? 1 : -1)
    return 0
}

; The slider a control belongs to (the slider itself, its number box or the box's pill), or 0.
SliderAt(h) {
    s := !h ? 0 : SLIDERS.Has(h) ? h : SLIDER_OF.Has(h) ? SLIDER_OF[h] : 0
    return s && DllCall("IsWindowEnabled", "ptr", s) ? s : 0      ; a greyed-out slider doesn't move
}

; The mouse is over one of the settings window's sliders (or its number box).
OverSlider() {
    if !SLIDERS.Count
        return false
    try {
        MouseGetPos(, , , &h, 2)
        h := SliderAt(h)
        return h && DllCall("IsWindowVisible", "ptr", h)
    }
    return false
}

; Fast scroll for the settings sliders: each Shift + wheel notch pushes the slider, it keeps
; gliding and slows down (faster when Shift is let go), then lands on a multiple of 5.
SliderGlide(dir) {
    MouseGetPos(, , , &h, 2)
    if !(h := SliderAt(h))
        return
    e := SLIDERS[h]
    if SLGLIDE.h != h || SLGLIDE.v * dir < 0                 ; new slider or reversed: start fresh
        SLGLIDE.h := h, SLGLIDE.v := 0.0, SLGLIDE.pos := e.sl.Value
    SLGLIDE.v += dir * (e.hi - e.lo) / 40               ; one notch glides about a quarter of the range
    SetTimer(SliderGlideTick, 16)
}

SliderGlideTick() {
    if !SLGLIDE.h || !SLIDERS.Has(SLGLIDE.h) || !DllCall("IsWindow", "ptr", SLGLIDE.h) {
        SetTimer(SliderGlideTick, 0)
        SLGLIDE.h := 0
        return
    }
    e := SLIDERS[SLGLIDE.h]
    SLGLIDE.pos := Min(e.hi, Max(e.lo, SLGLIDE.pos + SLGLIDE.v))
    e.sl.Value := Round(SLGLIDE.pos)
    e.vt.Text := Round(SLGLIDE.pos)
    SLGLIDE.v *= GetKeyState("Shift", "P") ? 0.9 : 0.75
    if Abs(SLGLIDE.v) < 0.3 || SLGLIDE.pos <= e.lo || SLGLIDE.pos >= e.hi {
        SetTimer(SliderGlideTick, 0)
        v := Min(e.hi, Max(e.lo, Round(SLGLIDE.pos / 5) * 5))
        e.sl.Value := v
        e.vt.Text := v
        SLGLIDE.h := 0
    }
}

; The slider thumb is drawn by us as a smooth vertical pill: accent colour, and under the
; mouse (or while dragged) black in the light theme, white in the dark one (Windows' own
; hover thumb is black, invisible on a dark window).
; A slider keeps its old background after a theme change (it caches the parent's brush and only
; reloads it when resized), so nudge its size and redraw it.
RefreshSlider(h) {
    try {
        ctrl := GuiCtrlFromHwnd(h)
        ctrl.GetPos(, , &w)
        ctrl.Move(, , w + 1), ctrl.Move(, , w)
        SendMessage(0x408, 1, SendMessage(0x402, 0, 0, h), h)       ; TBM_SETRANGEMAX (same max), redraw
        DllCall("RedrawWindow", "ptr", h, "ptr", 0, "ptr", 0, "uint", 0x0505)  ; INVALIDATE | ERASE | UPDATENOW | FRAME
    }
}

; Theme switch cross-fade: a screenshot of the window covers it while it is recoloured
; underneath, then fades away. Click-through, so it never gets in the way.
FadeCover(win) {
    try {
        if WinGetMinMax(win.Hwnd) = -1 || !DllCall("IsWindowVisible", "ptr", win.Hwnd)
            return 0
        WinGetPos(&x, &y, &w, &h, win.Hwnd)
        ; WinGetPos includes the invisible resize border (and the shadow under it) on Windows 10/11.
        ; Copy only the visible frame, or that strip shows up as a grey box while fading.
        rc := Buffer(16, 0)
        if !DllCall("dwmapi\DwmGetWindowAttribute", "ptr", win.Hwnd, "uint", 9, "ptr", rc, "uint", 16) {   ; DWMWA_EXTENDED_FRAME_BOUNDS
            vx := NumGet(rc, 0, "int"), vy := NumGet(rc, 4, "int")
            vw := NumGet(rc, 8, "int") - vx, vh := NumGet(rc, 12, "int") - vy
            if vx >= x && vy >= y && vw > 0 && vh > 0 && vx + vw <= x + w && vy + vh <= y + h
                x := vx, y := vy, w := vw, h := vh
        }
        sdc := DllCall("GetDC", "ptr", 0, "ptr")
        mdc := DllCall("CreateCompatibleDC", "ptr", sdc, "ptr")
        bmp := DllCall("CreateCompatibleBitmap", "ptr", sdc, "int", w, "int", h, "ptr")
        old := DllCall("SelectObject", "ptr", mdc, "ptr", bmp, "ptr")
        DllCall("BitBlt", "ptr", mdc, "int", 0, "int", 0, "int", w, "int", h
            , "ptr", sdc, "int", x, "int", y, "uint", 0x00CC0020)            ; SRCCOPY
        DllCall("SelectObject", "ptr", mdc, "ptr", old, "ptr")
        DllCall("DeleteDC", "ptr", mdc)
        DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
        c := Gui("-Caption +ToolWindow -DPIScale +E0x20 +Owner" win.Hwnd)   ; E0x20 = clicks pass through
        c.MarginX := 0, c.MarginY := 0
        c.AddPicture("x0 y0 w" w " h" h, "HBITMAP:" bmp)
        WinSetTransparent(255, c.Hwnd)
        pref := 2                                      ; Windows 11: same rounded corners as the window
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", c.Hwnd, "uint", 33, "int*", &pref, "uint", 4)
        c.Show("x" x " y" y " w" w " h" h " NA")
        DllCall("UpdateWindow", "ptr", c.Hwnd)
        DllCall("dwmapi\DwmFlush")                     ; the cover is really on screen before anything changes
        return c
    }
    return 0
}

; Fades the covers out like a dimmer: one step per screen refresh (DwmFlush waits for the next
; frame), eased in and out (smoothstep) so it starts and ends gently.
FadeAway(covers, ms := 450) {
    list := []
    for c in covers
        if c
            list.Push(c)
    if !list.Length
        return
    DllCall("dwmapi\DwmFlush")
    t0 := A_TickCount
    loop {
        f := Min(1, (A_TickCount - t0) / ms)
        a := Round(255 * (1 - f * f * (3 - 2 * f)))
        for c in list
            try WinSetTransparent(Max(a, 1), c.Hwnd)
        if f >= 1
            break
        if DllCall("dwmapi\DwmFlush") != 0                  ; composition off: fall back to a short sleep
            Sleep(10)
    }
    for c in list
        try c.Destroy()
}

SliderThumbDraw(ctrl, lp) {
    P := A_PtrSize
    stage := NumGet(lp, 3 * P, "uint")
    if stage = 1                                   ; CDDS_PREPAINT
        return 0x20                                ; CDRF_NOTIFYITEMDRAW
    part := NumGet(lp, 5 * P + 16, "uptr")
    if stage != 0x10001 || (part != 2 && part != 3)    ; only the thumb (TBCD_THUMB) and the track (TBCD_CHANNEL)
        return 0
    hdc := NumGet(lp, 4 * P, "ptr")
    l := NumGet(lp, 5 * P, "int"), t := NumGet(lp, 5 * P + 4, "int")
    r := NumGet(lp, 5 * P + 8, "int"), b := NumGet(lp, 5 * P + 12, "int")
    if part = 3
        return SliderTrackDraw(ctrl, hdc, l, t, r, b)
    state := NumGet(lp, 6 * P + 16, "uint")
    pt := Buffer(8)
    DllCall("GetCursorPos", "ptr", pt)
    DllCall("ScreenToClient", "ptr", ctrl.Hwnd, "ptr", pt)
    mx := NumGet(pt, 0, "int"), my := NumGet(pt, 4, "int")
    hot := (mx >= l && mx < r && my >= t && my < b) || (state & 0x41)    ; under the mouse / pressed / hot
    th := ThemeColors()
    c := hot ? (th.dark ? "FFFFFF" : "1B1B1B") : th.accent
    if !DllCall("IsWindowEnabled", "ptr", ctrl.Hwnd)              ; greyed-out section
        c := th.dark ? "4A4D58" : "C2C2C2"
    ; Smooth (anti-aliased) pill with GDI+, straight onto the slider's drawing surface.
    Gp_Start()
    w := r - l, h := b - t
    pw := Max(6, Round(w * 0.8)), x := l + (w - pw) / 2      ; a little slimmer than Windows' thumb
    gr := 0, path := 0, brush := 0
    DllCall("gdiplus\GdipCreateFromHDC", "ptr", hdc, "ptr*", &gr)
    DllCall("gdiplus\GdipSetSmoothingMode", "ptr", gr, "int", 4)            ; anti-alias
    DllCall("gdiplus\GdipCreatePath", "int", 0, "ptr*", &path)
    d := pw                                                                  ; round ends = full width
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x, "float", t, "float", d, "float", d, "float", 180, "float", 180)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x, "float", b - d - 1, "float", d, "float", d, "float", 0, "float", 180)
    DllCall("gdiplus\GdipClosePathFigure", "ptr", path)
    DllCall("gdiplus\GdipCreateSolidFill", "uint", 0xFF000000 | Integer("0x" c), "ptr*", &brush)
    DllCall("gdiplus\GdipFillPath", "ptr", gr, "ptr", brush, "ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", brush)
    DllCall("gdiplus\GdipDeletePath", "ptr", path)
    DllCall("gdiplus\GdipDeleteGraphics", "ptr", gr)
    return 4                                       ; CDRF_SKIPDEFAULT
}

; The slider's track, drawn by us: Windows' own track is almost white, so it vanished on the
; light theme. One plain colour on purpose: Windows repaints only the strips around the old and
; new thumb, so a track filled up to the thumb left stripes.
SliderTrackDraw(ctrl, hdc, l, t, r, b) {
    ; A thin line in the separator colour, painted the same way as the separators (plain GDI),
    ; so it looks just like the line under the tabs.
    c := Integer("0x" ThemeColors().line)
    h := Max(1, Round(A_ScreenDPI / 96)), y := (t + b) // 2
    rc := Buffer(16)
    NumPut("int", l, "int", y, "int", r, "int", y + h, rc)
    br := DllCall("CreateSolidBrush", "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "ptr")
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", br)
    DllCall("DeleteObject", "ptr", br)
    return 4                                       ; CDRF_SKIPDEFAULT
}

; A horizontal bar with round ends, filled with one colour.
GpPill(gr, x, y, w, h, hex) {
    d := Min(h, w), path := 0, br := 0
    DllCall("gdiplus\GdipCreatePath", "int", 0, "ptr*", &path)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x, "float", y, "float", d, "float", h, "float", 90, "float", 180)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x + w - d, "float", y, "float", d, "float", h, "float", 270, "float", 180)
    DllCall("gdiplus\GdipClosePathFigure", "ptr", path)
    DllCall("gdiplus\GdipCreateSolidFill", "uint", Gp_Argb(hex), "ptr*", &br)
    DllCall("gdiplus\GdipFillPath", "ptr", gr, "ptr", br, "ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeletePath", "ptr", path)
}

; A value typed in a slider's number box moves the slider. A number above the maximum
; (typing 2500 or 1111 for a slider that ends at 800) moves the slider to the end at once and,
; half a second after the last key, turns the box into the maximum too. Leaving the box puts
; the real value back in it.
SlideTyped(sl, e, lo, hi, final) {
    if e.HasOwnProp("capFn")
        SetTimer(e.capFn, 0)                      ; a new key press restarts the wait
    txt := Trim(e.Text)
    if !IsInteger(txt) {
        if final
            e.Text := sl.Value
        return
    }
    n := Integer(txt)
    v := Min(hi, Max(lo, n))
    if sl.Value != v
        sl.Value := v
    if !final && n > hi {
        h := e.Hwnd
        e.capFn := () => DllCall("IsWindow", "ptr", h) ? SlideTyped(sl, e, lo, hi, true) : 0
        SetTimer(e.capFn, -500)
    }
    if final && txt !== String(v) {
        e.Text := v
        SendMessage(0xB1, StrLen(v), StrLen(v), e)   ; EM_SETSEL: cursor after the number
    }
}

; Sets a slider and its number box.
SetSlide(sl, v) {
    sl.Value := v
    if SLIDERS.Has(sl.Hwnd)
        SLIDERS[sl.Hwnd].vt.Text := v
}

; Move the slider under the mouse to the next multiple of 5 up (dir 1) or down (-1): 33 -> 35 / 30.
SliderStep(dir) {
    MouseGetPos(, , , &h, 2)
    if !(h := SliderAt(h))
        return
    e := SLIDERS[h]
    cur := e.sl.Value
    v := dir > 0 ? (Floor(cur / 5) + 1) * 5 : (Ceil(cur / 5) - 1) * 5
    v := Min(e.hi, Max(e.lo, v))
    e.sl.Value := v
    e.vt.Text := v
}

GuideScrollBar() {
    si := Buffer(28, 0)
    NumPut("uint", 28, "uint", 0x7, "int", 0, "int", GUIDE.total - 1, "uint", GUIDE.page, "int", GUIDE.pos, si)
    DllCall("SetScrollInfo", "ptr", GUIDE.hwnd, "int", 1, "ptr", si, "int", 1)  ; SB_VERT; hides itself when all fits
}

GuideScroll(dy) {
    newPos := Round(Min(Max(GUIDE.pos + dy, 0), Max(0, GUIDE.total - GUIDE.page)))
    if newPos = GUIDE.pos
        return
    DllCall("ScrollWindow", "ptr", GUIDE.hwnd, "int", 0, "int", GUIDE.pos - newPos, "ptr", 0, "ptr", 0)
    GUIDE.pos := newPos
    GuideScrollBar()
    DllCall("UpdateWindow", "ptr", GUIDE.hwnd)
}

; Scrollbar clicks/drags and the mouse wheel over the guide.
GuideMsg(wParam, lParam, msg, hwnd) {
    if !GUIDE.hwnd || !DllCall("IsWindowVisible", "ptr", GUIDE.hwnd)
        return
    line := Round(20 * A_ScreenDPI / 96)
    if msg = 0x20A {
        ; The wheel message goes to the focused or hovered window, so check what is under the mouse.
        x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
        x := x >= 0x8000 ? x - 0x10000 : x, y := y >= 0x8000 ? y - 0x10000 : y
        over := DllCall("WindowFromPoint", "int64", (y << 32) | (x & 0xFFFFFFFF), "ptr")
        if over != GUIDE.hwnd && !DllCall("IsChild", "ptr", GUIDE.hwnd, "ptr", over)
            return
        delta := (wParam >> 16) & 0xFFFF
        delta := delta >= 0x8000 ? delta - 0x10000 : delta
        GuideScroll(-delta / 120 * line * 3)
        return 0
    }
    if hwnd != GUIDE.hwnd
        return
    switch wParam & 0xFFFF {
        case 0: GuideScroll(-line)                      ; arrow up
        case 1: GuideScroll(line)                       ; arrow down
        case 2: GuideScroll(-GUIDE.page)                ; page up
        case 3: GuideScroll(GUIDE.page)                 ; page down
        case 6: GuideScroll(-GUIDE.total)               ; top
        case 7: GuideScroll(GUIDE.total)                ; bottom
        case 4, 5:                                      ; dragging the thumb
            si := Buffer(28, 0)
            NumPut("uint", 28, "uint", 0x10, si)        ; SIF_TRACKPOS
            DllCall("GetScrollInfo", "ptr", hwnd, "int", 1, "ptr", si)
            GuideScroll(NumGet(si, 24, "int") - GUIDE.pos)
    }
    return 0
}

; Export copies the saved settings file (unsaved changes in the window are not included).
ExportSettings(owner) {
    owner.Opt("+OwnDialogs")
    path := FileSelect("S16", A_MyDocuments "\HK-Master settings.ini", "Export settings", "Settings (*.ini)")
    if path = ""
        return
    if !RegExMatch(path, "i)\.ini$")
        path .= ".ini"
    try {
        FileCopy(INI, path, 1)
        MsgBox("Settings exported to:`n" path, "Export settings", "Iconi Owner" owner.Hwnd)
    } catch as e
        MsgBox("Could not export:`n" e.Message, "Export settings", "Icon! Owner" owner.Hwnd)
}

; Import replaces the current settings with the chosen file, then reloads.
ImportSettings(owner) {
    owner.Opt("+OwnDialogs")
    path := FileSelect(1, A_MyDocuments, "Import settings", "Settings (*.ini)")
    if path = ""
        return
    if IniRead(path, "Snippets", "Count", "") = "" && IniRead(path, "General", "ConfigVersion", "") = "" {
        MsgBox("That file doesn't look like " APP_NAME " settings.", "Import settings", "Icon! Owner" owner.Hwnd)
        return
    }
    if MsgBox("Replace your current settings with this file?", "Import settings", "YesNo Icon? Owner" owner.Hwnd) != "Yes"
        return
    try {
        FileCopy(path, INI, 1)
    } catch as e {
        MsgBox("Could not import:`n" e.Message, "Import settings", "Icon! Owner" owner.Hwnd)
        return
    }
    IniWrite(1, INI, "State", "JustSaved")
    AppReload()
}

; =============================================================================
;  Theme (Settings > General > Theme: Auto / Light / Dark)
; =============================================================================
IsDarkTheme() {
    if cfg.theme = "dark"
        return true
    if cfg.theme = "light"
        return false
    light := 1
    try light := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme")
    return !light
}

; The colours of the current look, with the chosen accent colour (AccentOver) on top.
ThemeColors() => AccentOver(BaseColors())

BaseColors() {
    ; Light frosted glass. Windows' own controls are made "layered" here (GlassLayer), so they
    ; show as solid pixels instead of being added to the glass: text and check boxes sit on
    ; key, a colour that turns see-through; text boxes and lists are solid white.
    if GlassOn() && !IsDarkTheme()
        return {dark: false, glass: true, bg: "000000", key: "E9EAEE", fg: "1B1B1B", muted: "5F6270", field: "FFFFFF", line: "C9CBD3"
            , btn: "F7F7F9", btnHot: "FFFFFF", edge: "CDD0D8", track: "E3E4E9", accent: "0067C0"
            , pri: "0067C0", priHot: "1A7FD0", priEdge: "0A5BAA", priText: "FFFFFF"
            , danger: "C42B1C", dangerHot: "D63A2B", dangerEdge: "A82618", dis: "ECEDF1"}
    ; Frosted glass, dark: the same recipe as Islam's "Claude Dual Logins" app.
    ; Windows ADDS every colour we paint to the tinted blur behind the window: pure black (bg)
    ; is clear glass, very dark colours are soft tints, and text has to be light. So these are
    ; much darker than the solid Dark colours on purpose. edge = outline of drawn buttons.
    if GlassOn()
        return {dark: true, glass: true, bg: "000000", fg: "F3F4F8", muted: "A3A6B2", field: "101116", line: "2C2E38"
            , btn: "1E1F27", btnHot: "30323D", edge: "424450", track: "16171C", accent: "4CC2FF"
            , pri: "2254C4", priHot: "3865CB", priEdge: "4972CE", priText: "F3F4F8"
            , danger: "C83C34", dangerHot: "CD4F48", dangerEdge: "D15F58", dis: "24252D"}
    return IsDarkTheme()
        ? {dark: true,  bg: "202020", fg: "E8E8E8", muted: "A0A0A0", field: "2B2B2B", line: "3C3C3C", btn: "3A3A3A", btnHot: "505050", accent: "4CC2FF", pri: "4CC2FF", priHot: "7AD3FF", priText: "00131F"}
        : {dark: false, bg: "F9F9F9", fg: "1B1B1B", muted: "6B6B6B", field: "FFFFFF", line: "D5D5D5", btn: "E3E3E3", btnHot: "CFCFCF", accent: "0067C0", pri: "0067C0", priHot: "1A7FD0", priText: "FFFFFF"}
}

; ---- Accent colour (Settings > General > Look) ----
; One colour for everything that shows the accent: tabs, buttons, switches, check boxes, sliders,
; the chosen theme card. cfg.accent is RRGGBB, or "windows" = the accent colour set in Windows
; (Settings > Personalization > Colors).

; The picker's colours: 11 hues (the solid colours of the Radix palette, made to work on light
; and dark backgrounds) in three rows: light, as is, deep.
ACCENT_HUES() => [["Red", "E5484D"], ["Orange", "F76B15"], ["Amber", "FFC53D"], ["Green", "30A46C"]
    , ["Teal", "12A594"], ["Cyan", "00A2C7"], ["Blue", "0090FF"], ["Indigo", "3E63DD"]
    , ["Violet", "6E56CF"], ["Pink", "D6409F"], ["Grey", "8B8D98"]]

AccentPalette() {                                              ; [[RRGGBB, name], ...] row by row
    static pal := 0
    if pal
        return pal
    pal := []
    for tone in [["Light ", "FFFFFF", 0.35], ["", "", 0], ["Deep ", "000000", 0.3]]
        for hu in ACCENT_HUES()
            pal.Push([tone[3] ? MixHex(hu[2], tone[2], tone[3]) : hu[2], tone[1] = "" ? hu[1] : (tone[1] StrLower(hu[1]))])
    return pal
}

; The accent colour now in use, as RRGGBB.
AccentHex() {
    a := cfg.HasOwnProp("accent") ? cfg.accent : "0090FF"
    if a != "windows"
        return a
    try {
        c := RegRead("HKCU\Software\Microsoft\Windows\DWM", "AccentColor")     ; 0xAABBGGRR
        return Format("{:02X}{:02X}{:02X}", c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF)
    }
    return "0078D4"                                            ; not set: Windows' default blue
}

AccentName() {
    if cfg.accent = "windows"
        return "Windows"
    for p in AccentPalette()
        if p[1] = cfg.accent
            return p[2]
    return "Custom"
}

; Two colours mixed: f = 0 gives a, 1 gives b (RRGGBB each).
MixHex(a, b, f) {
    a := Integer("0x" a), b := Integer("0x" b), out := 0
    for s in [16, 8, 0] {
        ca := (a >> s) & 0xFF, cb := (b >> s) & 0xFF
        out |= Round(ca + (cb - ca) * f) << s
    }
    return Format("{:06X}", out)
}

; How light a colour looks, 0 (black) to 1 (white).
Luma(hex) {
    v := Integer("0x" hex)
    return (0.2126 * ((v >> 16) & 0xFF) + 0.7152 * ((v >> 8) & 0xFF) + 0.0722 * (v & 0xFF)) / 255
}

; Puts the accent colour into a look's colours: the same colour for lines, text and filled
; buttons, in every look. Text on it is dark for light colours (amber, light tones), else white.
AccentOver(t) {
    c := AccentHex()
    light := Luma(c) > 0.6
    t.accent := t.pri := c
    t.priText := light ? "1B1B1B" : "FFFFFF"
    t.priHot := light ? MixHex(c, "000000", 0.08) : MixHex(c, "FFFFFF", 0.14)
    if t.HasOwnProp("priEdge")                                 ; glass: the outline of filled buttons
        t.priEdge := MixHex(c, t.dark ? "FFFFFF" : "000000", 0.22)
    return t
}

; The accent button (General page): like a drop-down, the colour as a dot, its name and a ˅.
AccentButton(win, x, y, w, onPick) {
    b := win.AddText("x" x " y" y " w" w " h28 +0xD +0x100", "")
    b.GetPos(, , &pw, &ph)
    b.px := pw, b.py := ph, b.dis := false
    b.drawFn := AccentButtonDraw
    BTN[b.Hwnd] := b                                           ; lighter under the mouse
    SetTimer(BtnHoverTick, 40)
    b.OnEvent("Click", (*) => AccentPicker(b, onPick))
    AccentButtonDraw(b)
    return b
}

AccentButtonDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k
    fill := hot ? t.btnHot : t.btn
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    if t.HasOwnProp("glass") {                                 ; glass: a 1-pixel outline, like the buttons
        bw := Round(cv.k) / cv.k
        Gp_Round(cv, 0, 0, w, h, 8, t.edge)
        Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 8 - bw, fill)
    } else
        Gp_Round(cv, 0, 0, w, h, 8, fill)
    Gp_Round(cv, 10, h / 2 - 7, 14, 14, 7, t.line)              ; a thin ring, so any colour shows
    Gp_Round(cv, 11, h / 2 - 6, 12, 12, 6, AccentHex())
    Gp_Text(cv, AccentName(), 32, 0, w - 58, h, t.fg, 12, false, 0, 5)
    Gp_Line(cv, w - 22, h / 2 - 2, w - 18, h / 2 + 2, t.fg, 1.5)
    Gp_Line(cv, w - 18, h / 2 + 2, w - 14, h / 2 - 2, t.fg, 1.5)
    SetBitmap(b, Gp_Done(cv))
}

; The swatch picker: a pop-up under the accent button (like our menus) with the palette, then
; "Windows accent" and "Custom colour..." (Windows' colour dialog, any colour).
; opts (another colour than the accent, e.g. a numpad key's): {title, cur, first: [label, value]}.
AccentPicker(anchor, onPick, opts := 0) {   ; (not "btn": names ignore case, and BTN is our buttons map)
    k := A_ScreenDPI / 96
    owner := DllCall("GetAncestor", "ptr", anchor.Hwnd, "uint", 2, "ptr")       ; GA_ROOT
    m := Gui("-Caption +ToolWindow +AlwaysOnTop +Owner" owner (VerCompare(A_OSVersion, "10.0.22000") < 0 ? " +Border" : ""))
    m.MarginX := 0, m.MarginY := 0
    mh := m.Hwnd                                                ; kept: m.Hwnd can't be read once it's closed
    POPUPS[mh] := 1
    cols := ACCENT_HUES().Length, S := 22, G := 6, PAD := 14
    W := PAD * 2 + cols * (S + G) - G
    cur := opts ? opts.cur : cfg.accent
    first := opts ? opts.first : ["Windows accent", "windows"]
    Muted(m.AddText("x" PAD " y12 w" (W - 2 * PAD) " h18", opts ? opts.title : "Accent colour"))
    pal := AccentPalette()
    Loop pal.Length {
        n := A_Index - 1
        sw := m.AddText("x" (PAD + Mod(n, cols) * (S + G)) " y" (38 + (n // cols) * (S + G)) " w" S " h" S " +0xD +0x100", "")
        sw.GetPos(, , &sx, &sy)
        sw.px := sx, sw.py := sy, sw.dis := false, sw.col := pal[A_Index][1], sw.cur := cur
        sw.drawFn := SwatchDraw
        BTN[sw.Hwnd] := sw                                      ; ring under the mouse
        sw.OnEvent("Click", SwatchClick)
        SwatchDraw(sw)
    }
    y := 38 + 3 * (S + G) + 4
    sp := m.AddText("x" PAD " y" y " w" (W - 2 * PAD) " h1"), sp.role := "line"
    y += 12
    bw := (W - 2 * PAD - 8) // 2
    inPal := false
    for pp in pal
        if pp[1] = cur
            inPal := true
    isCustom := cur != first[2] && !inPal
    AddBtn(m, "x" PAD " y" y " w" bw, first[1], cur = first[2]).OnEvent("Click", (*) => Pick(first[2]))
    AddBtn(m, "x" (PAD + bw + 8) " y" y " w" bw, "Custom colour...", isCustom).OnEvent("Click", Custom)
    H := y + 28 + PAD
    m.OnEvent("Escape", (*) => Close())
    ApplyTheme(m)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", m.Hwnd, "int", 33, "int*", 2, "int", 4)   ; Windows 11: round corners
    rc := Buffer(16)
    DllCall("GetWindowRect", "ptr", anchor.Hwnd, "ptr", rc)
    x := NumGet(rc, 0, "int"), y := NumGet(rc, 12, "int") + Round(4 * k)                  ; under the button
    MonitorGetWorkArea(MonitorFromPt(x, y), &ml, &mt, &mr, &mb)  ; stay on the screen
    if y + Round(H * k) > mb
        y := NumGet(rc, 4, "int") - Round((H + 4) * k)          ; no room below: above it
    x := Max(ml, Min(x, mr - Round(W * k))), y := Max(mt, y)
    m.Show("x" x " y" y " w" W " h" H)
    SetTimer(BtnHoverTick, 40)
    SetTimer(Watch, 60)

    Watch() {                                                   ; another window took over: close
        if !DllCall("IsWindow", "ptr", mh) {
            SetTimer(Watch, 0)
            return
        }
        if DllCall("GetForegroundWindow", "ptr") != mh
            Close()
    }
    SwatchClick(ctrl, *) {
        Pick(ctrl.col)
    }
    Pick(v) {
        Close()
        onPick(v)
    }
    Custom(*) {
        Close()
        c := PickCustomColour(owner)
        if c != ""
            onPick(c)
    }
    Close() {                                                   ; forget its controls, then close
        SetTimer(Watch, 0)
        if !DllCall("IsWindow", "ptr", mh)
            return
        for hw, c in m
            try BTN.Delete(hw)
        try POPUPS.Delete(mh)
        try m.Destroy()
    }
}

; One round swatch of the picker: a ring in the text colour (with a tick) when it is the colour
; in use, a muted ring under the mouse.
SwatchDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k, cx := w / 2, cy := h / 2
    sel := (b.HasOwnProp("cur") ? b.cur : cfg.accent) = b.col
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    if sel || hot
        Gp_Round(cv, 0, 0, w, h, w / 2, sel ? t.fg : t.muted)
    Gp_Round(cv, 2.5, 2.5, w - 5, h - 5, (w - 5) / 2, b.col)
    if sel {
        tc := Luma(b.col) > 0.6 ? "1B1B1B" : "FFFFFF"
        Gp_Line(cv, cx - 4.5, cy + 0.5, cx - 1.5, cy + 3.5, tc, 1.8)
        Gp_Line(cv, cx - 1.5, cy + 3.5, cx + 4.5, cy - 3, tc, 1.8)
    }
    SetBitmap(b, Gp_Done(cv))
}

; Windows' colour dialog, opened on the accent colour now in use. Returns RRGGBB, or "" if
; cancelled. The 16 "custom colours" boxes are kept while the app runs.
PickCustomColour(owner) {
    static cust := 0
    if !cust {
        cust := Buffer(64)
        Loop 16
            NumPut("uint", 0xFFFFFF, cust, (A_Index - 1) * 4)
    }
    P := A_PtrSize
    cc := Buffer(9 * P, 0)                                      ; CHOOSECOLOR
    NumPut("uint", 9 * P, cc, 0)
    NumPut("ptr", owner, cc, P)
    cur := Integer("0x" AccentHex())
    NumPut("uint", ((cur & 0xFF) << 16) | (cur & 0xFF00) | (cur >> 16), cc, 3 * P)   ; COLORREF 0x00BBGGRR
    NumPut("ptr", cust.Ptr, cc, 4 * P)
    NumPut("uint", 0x103, cc, 5 * P)                            ; CC_RGBINIT | CC_FULLOPEN | CC_ANYCOLOR
    if !DllCall("comdlg32\ChooseColorW", "ptr", cc)
        return ""
    c := NumGet(cc, 3 * P, "uint")
    return Format("{:02X}{:02X}{:02X}", c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF)
}

; Frosted glass (Settings > General > Look, on by default), dark or light. On glass every
; colour Windows' controls paint is added to the blur, so on light glass the controls are made
; layered (GlassLayer) to show as solid pixels. Needs Windows 10 1803 or newer.
GlassOn() => cfg.glass && GlassSupported()
GlassSupported() => VerCompare(A_OSVersion, "10.0.17134") >= 0

; Turns the frosted backdrop on or off for a top-level window (child windows, like the
; Shortcuts page, are part of their parent's picture and follow it). An unnamed Windows
; function (SetWindowCompositionAttribute, WCA_ACCENT_POLICY = 19) puts a blur behind the
; window with our tint over it (flag 2). Windows 11: acrylic (4), tint 0xD8140F0C (AABBGGRR,
; a blue-black at 85%), exactly as in the Claude Dual Logins app. Windows 10: the plain blur
; (3) with the same tint, because acrylic lags there when the window is dragged.
SetGlass(win, on) {
    h := win.Hwnd
    if !on && !GLASS_WINS.Has(h)                       ; never had it: leave Windows' default alone
        return
    if DllCall("GetWindowLong", "ptr", h, "int", -16, "int") & 0x40000000   ; WS_CHILD
        return
    ap := Buffer(16, 0)
    ; Acrylic on Windows 11, blur on 10. (Plain blur on Windows 11 showed solid black, tested
    ; 2026-11-17; acrylic keeps a milky layer of its own, so light uses almost no tint.)
    NumPut("int", on ? (VerCompare(A_OSVersion, "10.0.22000") >= 0 ? 4 : 3) : 0, ap, 0)
    NumPut("int", on ? 2 : 0, ap, 4)
    NumPut("uint", on ? GlassTint() : 0, ap, 8)                                     ; tint AABBGGRR
    wd := Buffer(A_PtrSize * 3, 0)
    NumPut("int", 19, wd, 0)
    NumPut("ptr", ap.Ptr, wd, A_PtrSize)
    NumPut("uptr", ap.Size, wd, A_PtrSize * 2)
    try DllCall("user32\SetWindowCompositionAttribute", "ptr", h, "ptr", wd)
    ; Windows drops the frosted backdrop during the minimize / restore animation, so the window
    ; showed see-through for a moment. With glass on, those animations are turned off
    ; (DWMWA_TRANSITIONS_FORCEDISABLED = 3): it just disappears and comes back.
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", h, "int", 3, "int*", on ? 1 : 0, "int", 4)
    if on
        GLASS_WINS[h] := 1
    else
        GLASS_WINS.Delete(h)
}

; Light glass: dragging the window lagged behind the mouse (many layered labels on acrylic are
; heavy for Windows to redraw on every step). While it is dragged or resized the glass is a
; plain light colour; let go, it is frosted again. Dark glass doesn't need it.
GlassMoveStart(wParam, lParam, msg, hwnd) {
    if !GLASS_WINS.Has(hwnd) || IsDarkTheme()
        return
    SetAccent(hwnd, 1, 2, 0xFFF0EFEE)                          ; ACCENT_ENABLE_GRADIENT: plain colour
}

GlassMoveEnd(wParam, lParam, msg, hwnd) {
    if !GLASS_WINS.Has(hwnd) || IsDarkTheme()
        return
    SetAccent(hwnd, VerCompare(A_OSVersion, "10.0.22000") >= 0 ? 4 : 3, 2, GlassTint())
}

; The glass tint (AABBGGRR). Dark: a blue-black at 85%. Light on Windows 11: almost none, as
; acrylic brings a milky layer of its own. Light on Windows 10: its plain blur has no such layer,
; so the same tint left the glass nearly clear (dark wallpaper behind dark text, with light
; fringes around the letters); a 75% light grey stands in for the acrylic layer.
GlassTint() {
    if IsDarkTheme()
        return 0xD8140F0C
    return VerCompare(A_OSVersion, "10.0.22000") >= 0 ? 0x10F3F3F3 : 0xC0F3F3F3
}

SetAccent(h, state, flags, tint) {
    ap := Buffer(16, 0)
    NumPut("int", state, ap, 0), NumPut("int", flags, ap, 4), NumPut("uint", tint, ap, 8)
    wd := Buffer(A_PtrSize * 3, 0)
    NumPut("int", 19, wd, 0), NumPut("ptr", ap.Ptr, wd, A_PtrSize), NumPut("uptr", ap.Size, wd, A_PtrSize * 2)
    try DllCall("user32\SetWindowCompositionAttribute", "ptr", h, "ptr", wd)
}

; Dark or light menus (tray menu, pop-up menus) for the whole app. Uses two unnamed Windows
; functions (uxtheme #135 SetPreferredAppMode, #136 FlushMenuThemes); ignored on old Windows.
ApplyAppMode() {
    try {
        ux := DllCall("LoadLibrary", "str", "uxtheme", "ptr")
        DllCall(DllCall("GetProcAddress", "ptr", ux, "ptr", 135, "ptr"), "int", IsDarkTheme() ? 2 : 3)
        DllCall(DllCall("GetProcAddress", "ptr", ux, "ptr", 136, "ptr"))
    }
}

; Colours a window and its controls. Controls can carry a "role": muted (grey hint text),
; tab, bar (accent line), line (separator).
ApplyTheme(win) {
    t := ThemeColors()
    win.BackColor := t.bg
    SetGlass(win, t.HasOwnProp("glass"))
    if TITLED.Has(win.Hwnd) || POPUPS.Has(win.Hwnd) {
        ; Windows 11: the thin window border in our outline colour (34 = DWMWA_BORDER_COLOR, BBGGRR).
        c := Integer("0x" (t.HasOwnProp("edge") ? t.edge : t.line))
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", win.Hwnd, "int", 34, "uint*", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "int", 4)
    }
    if TITLED.Has(win.Hwnd) && TITLED[win.Hwnd].icon {          ; the title bar icon follows the theme
        hi := LoadAppIcon(t.dark ? "white" : "black", Round(16 * A_ScreenDPI / 96))
        if hi
            try TITLED[win.Hwnd].icon.Value := "HICON:" hi
    }
    try {                                                                       ; dark or light title bar
        if DllCall("dwmapi\DwmSetWindowAttribute", "ptr", win.Hwnd, "int", 20, "int*", t.dark ? 1 : 0, "int", 4) != 0
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", win.Hwnd, "int", 19, "int*", t.dark ? 1 : 0, "int", 4)  ; Windows 10 before 20H1
    }
    lg := t.HasOwnProp("key")                                   ; light glass
    for hwnd, ctrl in win {
        role := ctrl.HasOwnProp("role") ? ctrl.role : ""
        try {
          ; Light glass: text-like controls on the see-through key colour, boxes solid.
          ; Our drawn pictures (SS_OWNERDRAW) stay as they are: their pixels carry their own alpha.
          pic := ctrl.Type = "Text" && (DllCall("GetWindowLong", "ptr", hwnd, "int", -16, "int") & 0x1F) = 0xD
          pic := pic || CHECKS.Has(hwnd)                ; our drawn check boxes are pictures too
          if !pic {
              switch ctrl.Type {
                case "Text", "Pic", "Checkbox", "Radio", "Slider":
                    own := role != "bar" && role != "line" && ctrl.Type != "Slider"   ; (those set their own colour below)
                    if lg {
                        if own
                            ctrl.Opt("+Background" t.key), ctrl.glassBg := true
                        GlassLayer(hwnd, "key", t.key)
                    } else {
                        ; Once light glass gave it its own background, it follows the window colour
                        ; from then on, in every look ("Default" would be Windows' grey, not ours).
                        if own && ctrl.HasOwnProp("glassBg")
                            ctrl.Opt("+Background" t.bg)
                        if LAYERED.Has(hwnd)
                            GlassLayer(hwnd, "")
                    }
                case "Edit", "DDL", "ComboBox", "ListBox", "ListView", "Button":
                    GlassLayer(hwnd, lg ? "solid" : "")
              }
          }
          switch ctrl.Type {
            case "Text":
                if role = "bar"
                    ctrl.Opt("+Background" t.accent)
                else if role = "head" {
                    ctrl.SetFont("bold c" t.muted)
                }
                else if role = "line"
                    ctrl.Opt("+Background" t.line)
                else
                    ctrl.SetFont("c" (role = "muted" ? t.muted : t.fg))
            case "Edit", "DDL", "ComboBox", "ListBox":
                ctrl.Opt("+Background" t.field)
                ctrl.SetFont("c" t.fg)
                SetTheme(hwnd, t.dark ? "DarkMode_CFD" : "")
            case "ListView":
                ctrl.Opt("+Background" t.field)
                ctrl.SetFont("c" t.fg)
                SetTheme(hwnd, t.dark ? "DarkMode_Explorer" : "")
            case "Slider":
                ctrl.Opt("+Background" (lg ? t.key : t.bg))
            case "Checkbox", "Radio":
                SetTheme(hwnd, t.dark ? "DarkMode_Explorer" : "")
          }
        }
    }
    if lg {                                                     ; layered controls paint again once shown
        SetTimer(RepaintLayered.Bind(win.Hwnd), -60)
        SetTimer(RepaintLayered.Bind(win.Hwnd), -400)
    }
    ; "" = back to the normal Windows look (used when switching from dark to light).
    SetTheme(h, name) => name = "" ? DllCall("uxtheme\SetWindowTheme", "ptr", h, "ptr", 0, "ptr", 0)
                                   : DllCall("uxtheme\SetWindowTheme", "ptr", h, "str", name, "ptr", 0)
}

; Light glass: a control made a "layered" child window, which Windows draws as solid pixels on
; the glass instead of adding its colours to it (dark text would vanish). mode: "key" = the
; key colour (the control's background) turns see-through, the rest is solid (text, check
; boxes, sliders); "solid" = the whole control (text boxes, lists); "" = back to normal.
GlassLayer(h, mode, key := "") {
    ex := DllCall("GetWindowLong", "ptr", h, "int", -20, "int")
    if mode = "" {
        if ex & 0x80000 {
            DllCall("SetWindowLong", "ptr", h, "int", -20, "int", ex & ~0x80000)
            DllCall("RedrawWindow", "ptr", h, "ptr", 0, "ptr", 0, "uint", 0x0585)
        }
        if LAYERED.Has(h)                                       ; (Delete throws for a missing key)
            LAYERED.Delete(h)
        return
    }
    fresh := !(ex & 0x80000)
    if fresh
        DllCall("SetWindowLong", "ptr", h, "int", -20, "int", ex | 0x80000)                       ; WS_EX_LAYERED
    if mode = "key" {
        c := Integer("0x" key)
        DllCall("SetLayeredWindowAttributes", "ptr", h, "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "uchar", 0, "uint", 1)   ; LWA_COLORKEY
    } else
        DllCall("SetLayeredWindowAttributes", "ptr", h, "uint", 0, "uchar", 255, "uint", 2)    ; LWA_ALPHA, fully solid
    LAYERED[h] := 1
    ; A control already on screen when it becomes layered (switching to light glass) could stay
    ; black (a list did): hiding and showing it again gives it a fresh surface.
    if fresh && DllCall("IsWindowVisible", "ptr", h) {
        DllCall("ShowWindow", "ptr", h, "int", 0)
        DllCall("ShowWindow", "ptr", h, "int", 8)                                               ; SW_SHOWNA
        DllCall("RedrawWindow", "ptr", h, "ptr", 0, "ptr", 0, "uint", 0x0585)
    }
}

; Light glass: Windows lets clicks on a label's see-through (key colour) part fall through to
; the window behind it, so tabs and labels needed several clicks. The window gets that click
; here and passes it on to the label (or check box) under the mouse.
LayeredClick(wParam, lParam, msg, hwnd) {
    if !LAYERED.Count || LAYERED.Has(hwnd)
        return
    pt := Buffer(8)
    DllCall("GetCursorPos", "ptr", pt)
    px := NumGet(pt, 0, "int"), py := NumGet(pt, 4, "int")
    rc := Buffer(16), cls := Buffer(64)
    for h in LAYERED {
        if DllCall("GetParent", "ptr", h, "ptr") != hwnd || !DllCall("IsWindowVisible", "ptr", h) || !DllCall("IsWindowEnabled", "ptr", h)
            continue
        DllCall("GetWindowRect", "ptr", h, "ptr", rc)
        if px < NumGet(rc, 0, "int") || px >= NumGet(rc, 8, "int") || py < NumGet(rc, 4, "int") || py >= NumGet(rc, 12, "int")
            continue
        DllCall("GetClassName", "ptr", h, "ptr", cls, "int", 32)
        c := StrGet(cls)
        if c = "Static" && (DllCall("GetWindowLong", "ptr", h, "int", -16, "int") & 0x100) {       ; SS_NOTIFY: has a Click
            PostMessage(0x111, DllCall("GetDlgCtrlID", "ptr", h, "int"), h, , "ahk_id " hwnd)   ; WM_COMMAND, STN_CLICKED
            return 0
        }
        if c = "Button" {
            PostMessage(0xF5, 0, 0, , "ahk_id " h)                                              ; BM_CLICK
            return 0
        }
    }
}

; Layered controls stay black until they paint again after being shown (tested 2026-11-17),
; so every layered control in that window repaints.
; A window with light glass labels was just shown (SWP_SHOWWINDOW): paint them before Windows
; puts the window on screen, so they don't flash black (the install prompt did).
GlassShown(wParam, lParam, msg, hwnd) {
    if !LAYERED.Count || !(NumGet(lParam, 2 * A_PtrSize + 16, "uint") & 0x40)
        return
    RepaintLayered(hwnd)
}

RepaintLayered(winHwnd) {
    root := DllCall("GetAncestor", "ptr", winHwnd, "uint", 2, "ptr")                          ; GA_ROOT
    for h in LAYERED.Clone() {
        if !DllCall("IsWindow", "ptr", h) {
            LAYERED.Delete(h)
            continue
        }
        if DllCall("GetAncestor", "ptr", h, "uint", 2, "ptr") = root && DllCall("IsWindowVisible", "ptr", h)
            DllCall("RedrawWindow", "ptr", h, "ptr", 0, "ptr", 0, "uint", 0x0585)
    }
}

; =============================================================================
;  Easter egg: the portal
; =============================================================================
; Make the settings window wide enough and, on the General page, a line of light grows in the
; gap between the two columns, splits in two and opens like a portal. Behind it falls code rain
; in Claude orange, with Claude Code's little mascot dancing and "Made by Claude with love"
; under it. Narrow the window again and the portal closes.
EGG_MIN_W() => 220                                       ; how wide the gap must be (96-dpi units)

; The portal's picture, in the gap between the General page's columns (no width until the
; window is wider than at the start).
EggAdd(g) {
    c := g.AddText("x430 y58 w20 h594 +0xD", "")
    EGG.hwnd := c.Hwnd, EGG.ctrl := c, EGG.p := 0, EGG.last := 0, EGG.cols := []
    EggClear(true)
    return Anchor(c, "whg")
}

; Window resized: start the portal once the gap is wide enough (EggTick stops itself).
EggCheck() {
    if EGG.hwnd && EggWide()
        SetTimer(EggTick, 40)
}

EggWide() {
    try {
        if !DllCall("IsWindow", "ptr", EGG.hwnd)
            return false
        EGG.ctrl.GetPos(, , &w)
        return w / (A_ScreenDPI / 96) >= EGG_MIN_W()
    }
    return false
}

; Nothing drawn: a clear 1 x 1 picture (the page colour shows through).
EggClear(force := false) {
    if !force && !EGG.drawn
        return
    try SetBitmap(EGG.ctrl, Gp_Done(Gp_Canvas(1, 1, "000000", true)))
    EGG.drawn := false
}

EggTick() {
    if !EGG.hwnd || !DllCall("IsWindow", "ptr", EGG.hwnd) {      ; the settings window closed
        SetTimer(EggTick, 0)
        EGG.hwnd := 0, EGG.ctrl := 0, EGG.last := 0
        return
    }
    wide := EggWide()
    root := DllCall("GetAncestor", "ptr", EGG.hwnd, "uint", 2, "ptr")
    if !DllCall("IsWindowVisible", "ptr", EGG.hwnd) || DllCall("IsIconic", "ptr", root) {
        if EGG.p > 0                                    ; another page: it opens again on return
            EGG.p := 0, EggClear()
        EGG.last := 0
        if !wide
            SetTimer(EggTick, 0)
        return
    }
    now := A_TickCount
    EGG.dt := EGG.last ? Min(100, now - EGG.last) : 40
    EGG.last := now
    EGG.p := wide ? Min(1, EGG.p + EGG.dt / 1400) : Max(0, EGG.p - EGG.dt / 450)
    if EGG.p <= 0 {
        EggClear()
        SetTimer(EggTick, 0), EGG.last := 0
        return
    }
    try EggDraw(now)
}

EggDraw(now) {
    c := EGG.ctrl, k := A_ScreenDPI / 96
    c.GetPos(, , &pw, &ph)
    if pw < 2 || ph < 2
        return
    W := pw / k, H := ph / k
    cv := Gp_Canvas(pw, ph, "000000", true)
    p := EGG.p
    grow := Min(1, p / 0.25)                            ; 1: a line grows from the middle
    open := p <= 0.25 ? 0 : 1 - (1 - (p - 0.25) / 0.75) ** 3     ; 2: it splits and opens (eased)
    mid := W / 2, half := (W / 2 - 6) * open
    lx := mid - half, rx := mid + half
    if open > 0 {
        DllCall("gdiplus\GdipSetClipRect", "ptr", cv.gr, "float", lx * k, "float", 0, "float", (rx - lx) * k, "float", ph, "int", 0)
        EggFill(cv, lx, 0, rx - lx, H, 0xFF0D0907)
        EggRain(cv, W, H)
        EggMascot(cv, W, H, now)
        DllCall("gdiplus\GdipResetClip", "ptr", cv.gr)
    }
    lh := H * grow, ly := (H - lh) / 2                  ; the edges of the opening glow
    for x in (open > 0 ? [lx, rx] : [mid]) {
        EggFill(cv, x - 5, ly, 10, lh, 0x28D97757)
        EggFill(cv, x - 2.5, ly, 5, lh, 0x60D97757)
        EggFill(cv, x - 1, ly, 2, lh, 0xFFFFE1D2)
    }
    EggPaint(c.Hwnd, Gp_Done(cv), pw, ph)
    EGG.drawn := true
}

; Shows a frame without flicker. SetBitmap repaints through PicDrawItem, which fills the
; window colour on screen and then blends the picture on top: two steps, so every frame
; flashed. Here both steps happen in memory and the result is copied to the screen at once.
; The picture is still kept in PICBMP, for when Windows repaints the control itself.
EggPaint(h, hbm, pw, ph) {
    if PICBMP.Has(h)
        DllCall("DeleteObject", "ptr", PICBMP[h])
    PICBMP[h] := hbm
    c := Integer("0x" ThemeColors().bg)
    hdc := DllCall("GetDC", "ptr", h, "ptr")
    mdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    buf := DllCall("CreateCompatibleBitmap", "ptr", hdc, "int", pw, "int", ph, "ptr")
    ob := DllCall("SelectObject", "ptr", mdc, "ptr", buf, "ptr")
    rc := Buffer(16, 0), NumPut("int", pw, rc, 8), NumPut("int", ph, rc, 12)
    br := DllCall("CreateSolidBrush", "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "ptr")
    DllCall("FillRect", "ptr", mdc, "ptr", rc, "ptr", br)
    DllCall("DeleteObject", "ptr", br)
    sdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    os := DllCall("SelectObject", "ptr", sdc, "ptr", hbm, "ptr")
    DllCall("msimg32\AlphaBlend", "ptr", mdc, "int", 0, "int", 0, "int", pw, "int", ph
        , "ptr", sdc, "int", 0, "int", 0, "int", pw, "int", ph, "uint", 0x01FF0000)    ; AC_SRC_ALPHA
    DllCall("SelectObject", "ptr", sdc, "ptr", os), DllCall("DeleteDC", "ptr", sdc)
    DllCall("BitBlt", "ptr", hdc, "int", 0, "int", 0, "int", pw, "int", ph, "ptr", mdc, "int", 0, "int", 0, "uint", 0x00CC0020)   ; SRCCOPY
    DllCall("SelectObject", "ptr", mdc, "ptr", ob), DllCall("DeleteObject", "ptr", buf), DllCall("DeleteDC", "ptr", mdc)
    DllCall("ReleaseDC", "ptr", h, "ptr", hdc)
}

; A filled rectangle in an ARGB colour (96-dpi units).
EggFill(cv, x, y, w, h, argb) {
    k := cv.k, br := 0
    DllCall("gdiplus\GdipCreateSolidFill", "uint", argb, "ptr*", &br)
    DllCall("gdiplus\GdipFillRectangle", "ptr", cv.gr, "ptr", br, "float", x * k, "float", y * k, "float", w * k, "float", h * k)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
}

; Code rain: columns of characters falling at their own speed, a bright head and an orange
; tail that fades out; now and then a character changes.
EggRain(cv, W, H) {
    static glyphs := "0123456789ABCDEF<>{}[]/\=+*:;$#%&@"
    k := cv.k, cw := 14, chH := 16
    n := Max(1, Floor(W / cw))
    if EGG.cols.Length != n {
        EGG.cols := []
        Loop n {
            ch := []
            Loop 24
                ch.Push(SubStr(glyphs, Random(1, StrLen(glyphs)), 1))
            EGG.cols.Push({y: Random(-H, H), v: Random(6, 14) / 10, len: Random(8, 18), ch: ch})
        }
    }
    fam := 0, font := 0, fmt := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "str", "Consolas", "ptr", 0, "ptr*", &fam)
    DllCall("gdiplus\GdipCreateFont", "ptr", fam, "float", 13 * k, "int", 1, "int", 2, "ptr*", &font)
    DllCall("gdiplus\GdipCreateStringFormat", "int", 0, "int", 0, "ptr*", &fmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "ptr", fmt, "int", 1)
    DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", cv.gr, "int", 4)
    brs := []
    for argb in [0xFFFFE9DE, 0xF0E8896A, 0xC8D97757, 0x96D97757, 0x64D97757, 0x3CD97757, 0x1ED97757] {
        br := 0
        DllCall("gdiplus\GdipCreateSolidFill", "uint", argb, "ptr*", &br)
        brs.Push(br)
    }
    rc := Buffer(16, 0)
    x0 := (W - n * cw) / 2
    for i, col in EGG.cols {
        col.y += col.v * EGG.dt * 0.12
        if col.y - col.len * chH > H
            col.y := Random(-80, 0), col.v := Random(6, 14) / 10, col.len := Random(8, 18)
        if Random(1, 5) = 1
            col.ch[Random(1, col.ch.Length)] := SubStr(glyphs, Random(1, StrLen(glyphs)), 1)
        head := Floor(col.y / chH)
        Loop col.len {
            j := A_Index - 1, row := head - j, y := row * chH
            if y < -chH || y > H
                continue
            lvl := j = 0 ? 1 : Min(brs.Length, 2 + Floor((j - 1) * (brs.Length - 1) / col.len))
            NumPut("float", (x0 + (i - 1) * cw) * k, "float", y * k, "float", cw * k, "float", chH * k, rc)
            DllCall("gdiplus\GdipDrawString", "ptr", cv.gr, "str", col.ch[Mod(Mod(row, 24) + 24, 24) + 1], "int", 1
                , "ptr", font, "ptr", rc, "ptr", fmt, "ptr", brs[lvl])
        }
    }
    for br in brs
        DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeleteStringFormat", "ptr", fmt)
    DllCall("gdiplus\GdipDeleteFont", "ptr", font)
    DllCall("gdiplus\GdipDeleteFontFamily", "ptr", fam)
}

; Claude Code's mascot in pixels, on a dark plate: it hops, sways, steps and waves, and blinks
; now and then. Under it: "Made by Claude with love".
EggMascot(cv, W, H, now) {
    static body := ["000111111111111000"                ; 1 = orange; the gaps in row 2 are its eyes
                  , "000110111111011000"
                  , "000111111111111000"
                  , "000111111111111000"]
    t := now / 1000, px := 8, py := 12, org := "D97757"
    pw := Min(W - 24, 260), pH := 4 * py + 2 * py + 64
    plX := (W - pw) / 2, plY := H / 2 - pH / 2 - 10
    Gp_Round(cv, plX, plY, pw, pH, 14, "0D0907")
    sway := Sin(t * 3) * Min(16, (pw - 18 * px) / 2 - 4)
    hop := -Abs(Sin(t * 6)) * 8
    x0 := (W - 18 * px) / 2 + sway, y0 := plY + 18 + hop
    blink := Mod(now, 3400) < 150
    for r, line in body
        Loop Parse line
            if A_LoopField = "1" || (blink && r = 2 && (A_Index = 6 || A_Index = 13))
                Gp_Rect(cv, x0 + (A_Index - 1) * px, y0 + (r - 1) * py, px + 0.5, py + 0.5, org)
    wave := Mod(Floor(t * 4), 2)                        ; arms: one up, one down, then swap
    Gp_Rect(cv, x0 + 1 * px, y0 + (2 - (wave ? 0.5 : 0)) * py, 2 * px + 0.5, py * 0.5 + 0.5, org)
    Gp_Rect(cv, x0 + 15 * px, y0 + (2 - (wave ? 0 : 0.5)) * py, 2 * px + 0.5, py * 0.5 + 0.5, org)
    step := Mod(Floor(t * 6), 2)                        ; legs: the pairs step in turn
    for i, col in [4, 6, 11, 13] {
        lift := (i = 1 || i = 3) = (step = 1) ? 0.35 : 0
        Gp_Rect(cv, x0 + col * px, y0 + 4 * py, px + 0.5, py * (0.6 - lift) + 0.5, org)
    }
    Gp_Text(cv, "Made by Claude with love", plX, plY + pH - 46, pw, 22, "F2B9A0", 14, true)
}

; A thin line from the end of a label's text to the box it belongs to (x2: the box's left edge,
; 96-dpi units). Only shown once the window is made wider than its original size ("g": no width
; until then); it grows as the box moves right.
LeaderLine(win, lbl, x2) {
    k := A_ScreenDPI / 96
    lbl.GetPos(&lx, &ly, &lw, &lh)
    x1 := Round((lx + lw) / k) + 8, y := Round((ly + lh / 2) / k)
    ln := Anchor(win.AddText("x" x1 " y" y " w" Max(1, x2 - 8 - x1) " h1"), "wg")
    ln.role := "line"
    return ln
}

; Remember a control's start position and how it follows a window resize
; (flags: x / y = move, w / h = grow, g = no width until the window is wider than at the start).
Anchor(ctrl, flags) {
    ctrl.GetPos(&x, &y, &w, &h)
    k := A_ScreenDPI / 96
    ANCH[ctrl.Hwnd] := {x: x / k, y: y / k, w: w / k, h: h / k, f: flags}
    return ctrl
}

; =============================================================================
;  Drawing (GDI+): smooth rounded buttons and the mouse picture
; =============================================================================
; A canvas is a bitmap we draw on; Gp_Done turns it into an HBITMAP for a picture control.
; Coordinates are in 96-dpi units; the canvas scales them to the screen.
Gp_Start() {
    static token := 0
    if token
        return
    DllCall("LoadLibrary", "str", "gdiplus")
    si := Buffer(24, 0)
    NumPut("uint", 1, si)                                   ; GdiplusVersion = 1
    DllCall("gdiplus\GdiplusStartup", "ptr*", &token, "ptr", si, "ptr", 0)
}

Gp_Argb(hex) => 0xFF000000 | Integer("0x" hex)

; px = true: w and h are already screen pixels (drawing coordinates stay in 96-dpi units).
Gp_Canvas(w, h, bgHex, px := false) {
    Gp_Start()
    k := A_ScreenDPI / 96
    bmp := 0, gr := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", px ? w : Round(w * k), "int", px ? h : Round(h * k), "int", 0
        , "int", 0x26200A, "ptr", 0, "ptr*", &bmp)         ; 32-bit ARGB
    DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", bmp, "ptr*", &gr)
    DllCall("gdiplus\GdipSetSmoothingMode", "ptr", gr, "int", 4)        ; anti-aliased edges
    DllCall("gdiplus\GdipSetPixelOffsetMode", "ptr", gr, "int", 4)      ; Half: shapes sit on the pixel grid, edges even on all sides
    DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", gr, "int", 4)    ; anti-aliased text
    DllCall("gdiplus\GdipGraphicsClear", "ptr", gr, "uint", 0)  ; transparent: PicDrawItem paints bgHex under it
    return {bmp: bmp, gr: gr, k: k, w: px ? w : Round(w * k), h: px ? h : Round(h * k)}
}

; The canvas as a 32-bit bitmap with premultiplied alpha (what AlphaBlend wants): see-through
; around the shapes, so on glass the corners are clear glass instead of black.
; additive: on glass, the picture is mixed into the glass the way Windows paints text boxes and
; lists (colour added, alpha 0) instead of covering it, so the two look the same.
Gp_Done(cv, additive := false) {
    w := cv.w, h := cv.h
    bi := Buffer(40, 0)                                      ; BITMAPINFOHEADER, 32 bits, top-down
    NumPut("uint", 40, bi, 0), NumPut("int", w, bi, 4), NumPut("int", -h, bi, 8)
    NumPut("ushort", 1, bi, 12), NumPut("ushort", 32, bi, 14)
    bits := 0
    hbm := DllCall("CreateDIBSection", "ptr", 0, "ptr", bi, "uint", 0, "ptr*", &bits, "ptr", 0, "uint", 0, "ptr")
    if hbm {
        rc := Buffer(16, 0), NumPut("int", w, rc, 8), NumPut("int", h, rc, 12)
        bd := Buffer(16 + 2 * A_PtrSize, 0)                  ; BitmapData
        if DllCall("gdiplus\GdipBitmapLockBits", "ptr", cv.bmp, "ptr", rc, "uint", 1, "int", 0xE200B, "ptr", bd) = 0 {   ; read, 32bppPARGB
            stride := NumGet(bd, 8, "int"), scan := NumGet(bd, 16, "ptr")
            if stride = w * 4
                DllCall("RtlMoveMemory", "ptr", bits, "ptr", scan, "uptr", w * 4 * h)
            else
                Loop h
                    DllCall("RtlMoveMemory", "ptr", bits + (A_Index - 1) * w * 4, "ptr", scan + (A_Index - 1) * stride, "uptr", w * 4)
            DllCall("gdiplus\GdipBitmapUnlockBits", "ptr", cv.bmp, "ptr", bd)
            if additive
                Loop w * h
                    NumPut("uchar", 0, bits, A_Index * 4 - 1)
        }
    }
    DllCall("gdiplus\GdipDeleteGraphics", "ptr", cv.gr)
    DllCall("gdiplus\GdipDisposeImage", "ptr", cv.bmp)
    return hbm
}

; Filled rectangle.
Gp_Rect(cv, x, y, w, h, hex) {
    k := cv.k, br := 0
    DllCall("gdiplus\GdipCreateSolidFill", "uint", Gp_Argb(hex), "ptr*", &br)
    DllCall("gdiplus\GdipFillRectangle", "ptr", cv.gr, "ptr", br, "float", x * k, "float", y * k, "float", w * k, "float", h * k)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
}

; Filled rounded rectangle (r = corner radius).
Gp_Round(cv, x, y, w, h, r, hex) {
    k := cv.k
    x *= k, y *= k, w *= k, h *= k
    r := Min(r * k, w / 2, h / 2), d := r * 2
    path := 0, br := 0
    DllCall("gdiplus\GdipCreatePath", "int", 0, "ptr*", &path)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x, "float", y, "float", d, "float", d, "float", 180, "float", 90)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x + w - d, "float", y, "float", d, "float", d, "float", 270, "float", 90)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x + w - d, "float", y + h - d, "float", d, "float", d, "float", 0, "float", 90)
    DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", x, "float", y + h - d, "float", d, "float", d, "float", 90, "float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "ptr", path)
    DllCall("gdiplus\GdipCreateSolidFill", "uint", Gp_Argb(hex), "ptr*", &br)
    DllCall("gdiplus\GdipFillPath", "ptr", cv.gr, "ptr", br, "ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeletePath", "ptr", path)
}

Gp_Line(cv, x1, y1, x2, y2, hex, width := 1) {
    k := cv.k
    pen := 0
    DllCall("gdiplus\GdipCreatePen1", "uint", Gp_Argb(hex), "float", width * k, "int", 2, "ptr*", &pen)
    DllCall("gdiplus\GdipDrawLine", "ptr", cv.gr, "ptr", pen, "float", x1 * k, "float", y1 * k, "float", x2 * k, "float", y2 * k)
    DllCall("gdiplus\GdipDeletePen", "ptr", pen)
}

; Text inside the box x, y, w, h, centred vertically. align: 0 left, 1 centre, 2 right. px = text height in pixels.
; hint: 3 = smoothed and snapped to the pixel grid (any background), 5 = ClearType (only on a
; solid fill, like a button's).
Gp_Text(cv, text, x, y, w, h, hex, px := 12, bold := false, align := 1, hint := 3, family := "Segoe UI") {
    k := cv.k
    fam := 0, font := 0, fmt := 0, br := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "str", family, "ptr", 0, "ptr*", &fam)
    DllCall("gdiplus\GdipCreateFont", "ptr", fam, "float", px * k, "int", bold ? 1 : 0, "int", 2, "ptr*", &font)
    DllCall("gdiplus\GdipCreateStringFormat", "int", 0, "int", 0, "ptr*", &fmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "ptr", fmt, "int", align)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "ptr", fmt, "int", 1)
    DllCall("gdiplus\GdipSetStringFormatFlags", "ptr", fmt, "int", 0x1000)       ; no wrapping
    DllCall("gdiplus\GdipSetStringFormatTrimming", "ptr", fmt, "int", 3)         ; "..." when too long
    DllCall("gdiplus\GdipCreateSolidFill", "uint", Gp_Argb(hex), "ptr*", &br)
    rc := Buffer(16, 0)                                        ; whole pixels: no half-pixel blur
    NumPut("float", Round(x * k), "float", Round(y * k), "float", Round(w * k), "float", Round(h * k), rc)
    ; Text was soft: the canvas draws shapes half a pixel offset (PixelOffsetMode Half) and with
    ; plain smoothing, which blurs small letters. Text gets no offset and a grid-fitted hint.
    DllCall("gdiplus\GdipSetPixelOffsetMode", "ptr", cv.gr, "int", 0)
    DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", cv.gr, "int", hint)
    DllCall("gdiplus\GdipDrawString", "ptr", cv.gr, "str", text, "int", -1, "ptr", font, "ptr", rc, "ptr", fmt, "ptr", br)
    DllCall("gdiplus\GdipSetPixelOffsetMode", "ptr", cv.gr, "int", 4)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeleteStringFormat", "ptr", fmt)
    DllCall("gdiplus\GdipDeleteFont", "ptr", font)
    DllCall("gdiplus\GdipDeleteFontFamily", "ptr", fam)
}

; ---- Buttons ---------------------------------------------------------------------
; A button is a picture we redraw: smooth rounded corners, lighter when the mouse is over it.
; primary = the main action (accent colour). Its text can be changed with .Text like a normal button.
AddBtn(win, opts, text, primary := false) {
    w := RegExMatch(opts, "i)(?:^|\s)w(\d+)", &mw) ? Integer(mw[1]) : 90
    h := RegExMatch(opts, "i)(?:^|\s)h(\d+)", &mh) ? Integer(mh[1]) : 28
    opts := RegExReplace(opts, "i)(^|\s)[wh]\d+", "")          ; the size is passed separately
    ; A text control we paint ourselves (SS_OWNERDRAW, see PicDrawItem): the bitmap 1:1.
    b := win.AddText(opts " w" w " h" h " +0xD +0x100", "")
    b.GetPos(, , &pw, &ph)                                     ; real size in pixels
    b.role := "btn", b.btnText := text, b.px := pw, b.py := ph, b.primary := primary, b.dis := false
    b.DefineProp("Text", {get: (self) => self.btnText, set: (self, v) => (self.btnText := v, BtnRender(self, false))})
    BTN[b.Hwnd] := b
    BtnRender(b, false)
    SetTimer(BtnHoverTick, 40)
    return b
}

; Show a bitmap in one of our drawn pictures (an owner-drawn text control, SS_OWNERDRAW) and
; free the one it showed before. It is painted at once by PicDrawItem.
SetBitmap(ctrl, hbm) {
    try h := ctrl.Hwnd
    catch {                                         ; its window closed meanwhile: just free the picture
        DllCall("DeleteObject", "ptr", hbm)
        return
    }
    if PICBMP.Has(h)
        DllCall("DeleteObject", "ptr", PICBMP[h])
    PICBMP[h] := hbm
    if PICBMP.Count > 300                                      ; forget pictures of closed windows
        for hw, bm in PICBMP.Clone()
            if !DllCall("IsWindow", "ptr", hw)
                DllCall("DeleteObject", "ptr", bm), PICBMP.Delete(hw)
    DllCall("RedrawWindow", "ptr", h, "ptr", 0, "ptr", 0, "uint", 0x101)   ; INVALIDATE | UPDATENOW
}

; WM_DRAWITEM for our drawn pictures: the window colour first (black = clear glass), then the
; picture blended on top with its own transparency (AlphaBlend), so round corners and soft
; edges sit on whatever is behind them.
PicDrawItem(wParam, lParam, msg, hwnd) {
    P := A_PtrSize
    if NumGet(lParam, 0, "uint") != 5                         ; ODT_STATIC
        return
    h := NumGet(lParam, P = 8 ? 24 : 20, "ptr")
    if !PICBMP.Has(h)
        return
    hdc := NumGet(lParam, P = 8 ? 32 : 24, "ptr")
    rc := lParam + (P = 8 ? 40 : 28)
    t := ThemeColors()
    c := Integer("0x" (PICFIELD.Has(h) ? t.field : t.bg))
    br := DllCall("CreateSolidBrush", "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "ptr")
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", br)
    DllCall("DeleteObject", "ptr", br)
    bm := Buffer(P = 8 ? 32 : 24, 0)
    DllCall("GetObject", "ptr", PICBMP[h], "int", bm.Size, "ptr", bm)
    bw := NumGet(bm, 4, "int"), bh := NumGet(bm, 8, "int")
    mdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    old := DllCall("SelectObject", "ptr", mdc, "ptr", PICBMP[h], "ptr")
    DllCall("msimg32\AlphaBlend", "ptr", hdc, "int", NumGet(rc, 0, "int"), "int", NumGet(rc, 4, "int"), "int", bw, "int", bh
        , "ptr", mdc, "int", 0, "int", 0, "int", bw, "int", bh, "uint", 0x01FF0000)   ; AC_SRC_ALPHA, opacity 255
    DllCall("SelectObject", "ptr", mdc, "ptr", old)
    DllCall("DeleteDC", "ptr", mdc)
    return 1
}

; Our check boxes (AddCheck): Windows still runs them (click, keyboard, .Value), but we paint
; them as toggle switches in the accent colour (CheckBitmap). NM_CUSTOMDRAW, before Windows
; paints: window colour, then our picture blended on top (as PicDrawItem), and tell Windows to
; skip its own drawing (CDRF_SKIPDEFAULT).
CheckDraw(wParam, lParam, msg, hwnd) {
    P := A_PtrSize
    if NumGet(lParam, 2 * P, "int") != -12                     ; NM_CUSTOMDRAW
        return
    h := NumGet(lParam, 0, "ptr")
    if !CHECKS.Has(h) || NumGet(lParam, 3 * P, "uint") != 1    ; only ours, at CDDS_PREPAINT
        return
    hdc := NumGet(lParam, 4 * P, "ptr")
    rc := lParam + 5 * P
    state := NumGet(lParam, 6 * P + 16, "uint")                ; uItemState
    w := NumGet(rc, 8, "int") - NumGet(rc, 0, "int"), hh := NumGet(rc, 12, "int") - NumGet(rc, 4, "int")
    on := SendMessage(0xF0, 0, 0, h) = 1                       ; BM_GETCHECK
    dis := (state & 4) || !DllCall("IsWindowEnabled", "ptr", h)
    bmp := CheckBitmap(w, hh, on, state & 0x40, dis)          ; 0x40 = CDIS_HOT
    t := ThemeColors()
    c := Integer("0x" t.bg)
    br := DllCall("CreateSolidBrush", "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16), "ptr")
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", br)
    DllCall("DeleteObject", "ptr", br)
    mdc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
    old := DllCall("SelectObject", "ptr", mdc, "ptr", bmp, "ptr")
    DllCall("msimg32\AlphaBlend", "ptr", hdc, "int", NumGet(rc, 0, "int"), "int", NumGet(rc, 4, "int"), "int", w, "int", hh
        , "ptr", mdc, "int", 0, "int", 0, "int", w, "int", hh, "uint", 0x01FF0000)   ; AC_SRC_ALPHA, opacity 255
    DllCall("SelectObject", "ptr", mdc, "ptr", old)
    DllCall("DeleteDC", "ptr", mdc)
    DllCall("DeleteObject", "ptr", bmp)
    return 4                                                    ; CDRF_SKIPDEFAULT
}

; A toggle switch (a pill with a knob), the same picture as ToggleSwitch: on = accent pill with
; the knob on the right, off = outlined pill with the knob on the left (text colour under the
; mouse), greyed out = line colour.
CheckBitmap(pw, ph, on, hot, dis) {
    t := ThemeColors()
    cv := Gp_Canvas(pw, ph, t.bg, true)
    SwitchPaint(cv, pw / cv.k, ph / cv.k, on, hot, dis)
    return Gp_Done(cv)
}

SwitchPaint(cv, w, h, on, hot, dis) {
    t := ThemeColors()
    if on {
        Gp_Round(cv, 0, 0, w, h, h / 2, dis ? t.line : (hot ? t.priHot : t.pri))
        Gp_Round(cv, w - h + 4, 4, h - 8, h - 8, (h - 8) / 2, dis ? t.muted : t.priText)
    } else {
        edge := dis ? t.line : (hot ? t.fg : t.muted)
        Gp_Round(cv, 0, 0, w, h, h / 2, edge)
        Gp_Round(cv, 1.5, 1.5, w - 3, h - 3, h / 2 - 1.5, t.field)
        Gp_Round(cv, 5, 5, h - 10, h - 10, (h - 10) / 2, edge)
    }
}

BtnBitmap(pw, ph, text, hot, dis, primary, chevron := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := pw / k, h := ph / k                                   ; drawing units
    ; primary: "danger" = red (Cancel). A disabled button is plain grey, never coloured.
    glass := t.HasOwnProp("glass")
    edge := ""
    if dis
        fill := glass ? t.dis : t.btn, textColor := t.muted
    else if primary = "danger"
        fill := glass ? (hot ? t.dangerHot : t.danger) : (hot ? "E0453A" : "C42B1C"), textColor := "FFFFFF", edge := glass ? t.dangerEdge : ""
    else if primary
        fill := hot ? t.priHot : t.pri, textColor := t.priText, edge := glass ? t.priEdge : ""
    else
        fill := hot ? t.btnHot : t.btn, textColor := t.fg, edge := glass ? t.edge : ""
    cv := Gp_Canvas(pw, ph, t.bg, true)
    if edge != "" {                                            ; glass: a 1-pixel outline, like the Python app
        bw := Round(cv.k) / cv.k
        Gp_Round(cv, 0, 0, w, h, 8, edge)
        Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 8 - bw, fill)
    } else
        Gp_Round(cv, 0, 0, w, h, 8, fill)
    if chevron {                                               ; a drop-down: text on the left, a ˅ on the right
        Gp_Text(cv, text, 12, 0, w - 40, h, textColor, 12, primary, 0, 5)
        Gp_Line(cv, w - 22, h / 2 - 2, w - 18, h / 2 + 2, textColor, 1.5)
        Gp_Line(cv, w - 18, h / 2 + 2, w - 14, h / 2 - 2, textColor, 1.5)
    } else
        Gp_Text(cv, text, 4, 0, w - 8, h, textColor, 12, primary, 1, 5)
    return Gp_Done(cv)
}

BtnRender(b, hot) {
    if b.HasOwnProp("drawFn")
        return b.drawFn.Call(b, hot)
    SetBitmap(b, BtnBitmap(b.px, b.py, b.btnText, hot, b.dis, b.HasOwnProp("danger") && b.danger ? "danger" : b.primary, b.HasOwnProp("items")))
}

; ---- Our own title bar --------------------------------------------------------------------
; The Windows title bar can't match the glass or our buttons, so windows get our own: the app
; icon, the title and minimise / maximise / close buttons drawn like the rest of the app.
; Call TitleBar after all controls are added (it moves them down to make room), then
; ShowTitled instead of Show. The Windows frame is removed (TitledNcCalc) but the window keeps
; its title-bar style, so dragging, snapping, double-click to maximise, the minimise animation
; and (baseW: resizable windows, laid out for that width) resizing at the edges still work
; (TitledHitTest).
TitleBar(win, title, kinds := ["close"], baseW := 0) {
    for hw in TITLED.Clone()                                    ; forget closed windows
        if !DllCall("IsWindow", "ptr", hw)
            TITLED.Delete(hw)
    k := A_ScreenDPI / 96, dy := Round(TB_H * k)
    for hwnd, c in win {                                        ; everything moves down
        c.GetPos(&cx, &cy)
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", cx, "int", cy + dy, "int", 0, "int", 0, "uint", 0x15)
        if ANCH.Has(hwnd)
            ANCH[hwnd].y += TB_H
    }
    t := ThemeColors()
    ico := 0
    hi := LoadAppIcon(t.dark ? "white" : "black", Round(16 * k))
    if hi
        try ico := win.AddPicture("x12 y8 w16 h16", "HICON:" hi)
    win.SetFont("s9 norm", "Segoe UI")
    txt := win.AddText("x" (ico ? 38 : 14) " y0 w" (baseW ? 400 : 150) " h" TB_H " +0x200", title)   ; 0x200 = centred vertically
    btns := []
    for i, kind in kinds {
        b := win.AddText("x" (baseW ? baseW - (kinds.Length - i + 1) * 46 : 0) " y0 w46 h" TB_H " +0xD +0x100", "")
        b.GetPos(, , &pw, &ph)
        b.px := pw, b.py := ph, b.kind := kind, b.dis := false, b.win := win.Hwnd
        b.drawFn := TitleBtnDraw
        BTN[b.Hwnd] := b                                        ; lighter under the mouse
        b.OnEvent("Click", TitleBtnClick)
        if baseW
            Anchor(b, "x")                                      ; stays at the right edge
        TitleBtnDraw(b)
        btns.Push(b)
    }
    SetTimer(BtnHoverTick, 40)
    TITLED[win.Hwnd] := {resize: baseW > 0, btns: btns, text: txt, icon: ico}
    DllCall("SetWindowPos", "ptr", win.Hwnd, "ptr", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x37)   ; FRAMECHANGED: frame off now
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", win.Hwnd, "int", 33, "int*", 2, "int", 4)   ; Windows 11: round corners
    if VerCompare(A_OSVersion, "10.0.22000") < 0 {               ; Windows 10: a 1-pixel frame strip keeps the shadow
        m := Buffer(16, 0)
        NumPut("int", 1, m, 8)                                  ; MARGINS.cyTopHeight
        try DllCall("dwmapi\DwmExtendFrameIntoClientArea", "ptr", win.Hwnd, "ptr", m)
    }
}

; Show a TitleBar window. pos = "x.. y.." or "" (centred); cw / ch = its size (96-dpi units),
; or 0 = fit the controls. AHK sizes windows as if they had the Windows frame, so the size is
; set here, then the title bar buttons go to the right edge.
ShowTitled(win, pos := "", cw := 0, ch := 0) {
    k := A_ScreenDPI / 96
    win.Show(Trim(pos " Hide " (cw ? "w" cw " h" ch : "AutoSize")))
    if cw
        nw := Round(cw * k), nh := Round(ch * k)
    else
        TitledFit(win, &nw, &nh)
    rc := Buffer(16)
    DllCall("GetWindowRect", "ptr", win.Hwnd, "ptr", rc)
    wx := NumGet(rc, 0, "int"), wy := NumGet(rc, 4, "int")
    if pos = "" {                                               ; AHK centred its own size: centre ours
        wx += (NumGet(rc, 8, "int") - wx - nw) // 2
        wy += (NumGet(rc, 12, "int") - wy - nh) // 2
    }
    TitlePlace(win, nw)
    ; Size, place and show in one step. (win.Show() here would size the window again as if it
    ; had the Windows frame: that left empty space at the bottom and right.)
    DllCall("SetWindowPos", "ptr", win.Hwnd, "ptr", 0, "int", wx, "int", wy, "int", nw, "int", nh, "uint", 0x44)   ; NOZORDER | SHOWWINDOW
    DllCall("SetForegroundWindow", "ptr", win.Hwnd)
}

; Fit a TitleBar window to its controls again (a box was shown or hidden), keeping its place.
SizeTitled(win) {
    TitledFit(win, &nw, &nh)
    DllCall("SetWindowPos", "ptr", win.Hwnd, "ptr", 0, "int", 0, "int", 0, "int", nw, "int", nh, "uint", 0x16)
    TitlePlace(win, nw)
}

; The size that fits the visible controls, with the left margin on the right and at the bottom.
TitledFit(win, &nw, &nh) {
    tb := TITLED.Has(win.Hwnd) ? TITLED[win.Hwnd] : 0
    skip := Map()
    if tb {
        for b in tb.btns
            skip[b.Hwnd] := 1
        skip[tb.text.Hwnd] := 1
        if tb.icon
            skip[tb.icon.Hwnd] := 1
    }
    minX := 99999, maxR := 0, maxB := 0
    for hwnd, c in win {
        if skip.Has(hwnd) || SCROLLS.Has(hwnd) || !(DllCall("GetWindowLong", "ptr", hwnd, "int", -16, "int") & 0x10000000)   ; WS_VISIBLE
            continue
        c.GetPos(&cx, &cy, &cw, &ch)
        minX := Min(minX, cx), maxR := Max(maxR, cx + cw), maxB := Max(maxB, cy + ch)
    }
    pad := minX = 99999 ? 0 : minX
    nw := maxR + pad, nh := maxB + pad
}

; Fixed-size windows: the title bar buttons at the right edge, the title up to them.
TitlePlace(win, nw) {
    if !TITLED.Has(win.Hwnd) || TITLED[win.Hwnd].resize
        return
    tb := TITLED[win.Hwnd]
    k := A_ScreenDPI / 96, bw := Round(46 * k)
    for i, b in tb.btns
        DllCall("SetWindowPos", "ptr", b.Hwnd, "ptr", 0, "int", nw - (tb.btns.Length - i + 1) * bw, "int", 0, "int", 0, "int", 0, "uint", 0x15)
    tb.text.GetPos(&tx)
    DllCall("SetWindowPos", "ptr", tb.text.Hwnd, "ptr", 0, "int", 0, "int", 0, "int", Max(10, nw - tx - tb.btns.Length * bw - Round(8 * k)), "int", Round(TB_H * k), "uint", 0x16)
}

TitleBtnDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k, cx := Round(w / 2), cy := Round(h / 2)
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    close := b.kind = "close"
    if hot
        Gp_Rect(cv, 0, 0, w, h, close ? "C42B1C" : t.btnHot)
    ic := hot && close ? "FFFFFF" : t.fg
    switch b.kind {
        case "min":
            Gp_Line(cv, cx - 5, cy, cx + 5, cy, ic, 1)
        case "max":
            if DllCall("IsZoomed", "ptr", b.win) {             ; maximised: two windows = restore
                GpBox(cv, cx - 5, cy - 3, 8, 8, ic)
                Gp_Line(cv, cx - 3, cy - 5, cx + 5, cy - 5, ic, 1)
                Gp_Line(cv, cx + 5, cy - 5, cx + 5, cy + 3, ic, 1)
            } else
                GpBox(cv, cx - 5, cy - 5, 10, 10, ic)
        default:
            Gp_Line(cv, cx - 5, cy - 5, cx + 5, cy + 5, ic, 1)
            Gp_Line(cv, cx + 5, cy - 5, cx - 5, cy + 5, ic, 1)
    }
    SetBitmap(b, Gp_Done(cv))
}

GpBox(cv, x, y, w, h, hex) {
    Gp_Line(cv, x, y, x + w, y, hex, 1), Gp_Line(cv, x + w, y, x + w, y + h, hex, 1)
    Gp_Line(cv, x + w, y + h, x, y + h, hex, 1), Gp_Line(cv, x, y + h, x, y, hex, 1)
}

; The title bar buttons do what Windows' own do (WM_SYSCOMMAND), so the window's Close event runs.
TitleBtnClick(b, *) {
    h := b.win
    switch b.kind {
        case "min": PostMessage(0x112, 0xF020, 0, , "ahk_id " h)                                    ; SC_MINIMIZE
        case "max": PostMessage(0x112, DllCall("IsZoomed", "ptr", h) ? 0xF120 : 0xF030, 0, , "ahk_id " h)   ; SC_RESTORE / SC_MAXIMIZE
        default:    PostMessage(0x112, 0xF060, 0, , "ahk_id " h)                                    ; SC_CLOSE
    }
}

; WM_NCCALCSIZE: the whole window is ours (no Windows frame or title bar). Maximised, Windows
; puts the frame edges off screen, so the content is pulled in by that much.
TitledNcCalc(wParam, lParam, msg, hwnd) {
    if !wParam || !TITLED.Has(hwnd)
        return
    if DllCall("IsZoomed", "ptr", hwnd) {
        pad := DllCall("GetSystemMetrics", "int", 92)          ; SM_CXPADDEDBORDER
        fx := DllCall("GetSystemMetrics", "int", 32) + pad, fy := DllCall("GetSystemMetrics", "int", 33) + pad
        NumPut("int", NumGet(lParam, 0, "int") + fx, "int", NumGet(lParam, 4, "int") + fy
             , "int", NumGet(lParam, 8, "int") - fx, "int", NumGet(lParam, 12, "int") - fy, lParam)
    }
    return 0
}

; WM_NCHITTEST: our title bar acts as Windows' title bar; the edges resize (resizable windows).
TitledHitTest(wParam, lParam, msg, hwnd) {
    if !TITLED.Has(hwnd)
        return
    x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
    x := x > 32767 ? x - 65536 : x, y := y > 32767 ? y - 65536 : y
    rc := Buffer(16)
    DllCall("GetWindowRect", "ptr", hwnd, "ptr", rc)
    rx := x - NumGet(rc, 0, "int"), ry := y - NumGet(rc, 4, "int")
    ww := NumGet(rc, 8, "int") - NumGet(rc, 0, "int"), wh := NumGet(rc, 12, "int") - NumGet(rc, 4, "int")
    k := A_ScreenDPI / 96
    if TITLED[hwnd].resize && !DllCall("IsZoomed", "ptr", hwnd) {
        e := Round(6 * k)
        l := rx < e, r := rx >= ww - e, t := ry < e, bt := ry >= wh - e
        if t && l
            return 13                                            ; HTTOPLEFT
        if t && r
            return 14                                            ; HTTOPRIGHT
        if bt && l
            return 16                                            ; HTBOTTOMLEFT
        if bt && r
            return 17                                            ; HTBOTTOMRIGHT
        if l
            return 10                                            ; HTLEFT
        if r
            return 11                                            ; HTRIGHT
        if t
            return 12                                            ; HTTOP
        if bt
            return 15                                            ; HTBOTTOM
    }
    if ry < Round(TB_H * k)
        return 2                                                 ; HTCAPTION
}

; A number box shaped like a pill: our drawn pill with a borderless one-line box in its middle.
; Clicking the pill's ends puts the cursor in the box.
PillBox(win, x, y, w, h, value) {
    pill := BoxFrame(win, x, y, w, h, "pill")
    e := win.AddEdit("x" (x + 10) " y" y " w" (w - 20) " r1 Number Center Limit9 -E0x200", value)
    e.pill := pill
    FitInFrame(win, e, pill, h / 2)
    return e
}

; A rounded box drawn behind a borderless text box: a 1 px outline and the text-box colour.
; r: corner radius, or "pill" for fully round ends. On glass it is mixed into the glass the
; way Windows paints the text box itself, so both are the same colour.
BoxFrame(win, x, y, w, h, r := 8) {
    f := win.AddText("x" x " y" y " w" w " h" h " +0xD +0x100", "")
    f.GetPos(, , &pw, &ph)
    f.px := pw, f.py := ph, f.r := r
    f.drawFn := BoxFrameDraw
    BoxFrameDraw(f)
    return f
}

BoxFrameDraw(f, hot := false) {
    t := ThemeColors()
    cv := Gp_Canvas(f.px, f.py, t.bg, true)
    k := cv.k, w := f.px / k, h := f.py / k
    bw := Round(k) / k                                          ; 1 pixel
    r := f.r = "pill" ? h / 2 : f.r
    Gp_Round(cv, 0, 0, w, h, r, t.HasOwnProp("edge") ? t.edge : t.line)
    Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, r - bw, t.field)
    SetBitmap(f, Gp_Done(cv, GlassOn() && t.dark))              ; (light glass: solid, like the layered box)
}

; Puts a text box inside its frame, padX (96-dpi units) in from the sides. padY < 0: one line of
; text high, in the middle (measured from the real font); otherwise padY in from top and bottom.
; Clicking the frame puts the cursor in the box.
FitInFrame(win, e, f, padX, padY := -1) {
    k := A_ScreenDPI / 96
    rc := Buffer(16)
    DllCall("GetWindowRect", "ptr", f.Hwnd, "ptr", rc)
    DllCall("MapWindowPoints", "ptr", 0, "ptr", win.Hwnd, "ptr", rc, "uint", 2)
    l := NumGet(rc, 0, "int"), t := NumGet(rc, 4, "int"), r := NumGet(rc, 8, "int"), b := NumGet(rc, 12, "int")
    px := Round(padX * k)
    if padY < 0 {
        dc := DllCall("GetDC", "ptr", e.Hwnd, "ptr")
        old := DllCall("SelectObject", "ptr", dc, "ptr", SendMessage(0x31, 0, 0, e), "ptr")    ; WM_GETFONT
        tm := Buffer(64, 0)
        DllCall("GetTextMetrics", "ptr", dc, "ptr", tm)
        lh := NumGet(tm, 0, "int")                               ; tmHeight
        DllCall("SelectObject", "ptr", dc, "ptr", old)
        DllCall("ReleaseDC", "ptr", e.Hwnd, "ptr", dc)
        ey := t + (b - t - lh) // 2
    } else
        ey := t + Round(padY * k), lh := b - t - 2 * Round(padY * k)
    DllCall("MoveWindow", "ptr", e.Hwnd, "int", l + px, "int", ey, "int", r - l - 2 * px, "int", lh, "int", 1)
    f.OnEvent("Click", (*) => e.Focus())
}

; Closes a dialog that disabled its owner. The owner is enabled first, so Windows hands the focus
; straight back to it (closing first made Windows briefly activate another window: a flash).
EndModal(d, owner) {
    try owner.Opt("-Disabled")
    try d.Destroy()
}

; ---- Our own scroll bars ------------------------------------------------------------------
; Windows' scroll bars can't be coloured or rounded, so every scrolling box gets ours: a thin
; rounded thumb in a rounded track, in the theme's colours. The box keeps its own scroll bar
; (wheel, keys and positions stay Windows'), cut off with a window region, and ours sits in
; that strip. A timer keeps ours in step; dragging it or clicking its track scrolls the box.
; target: a list or text box, or "guide" (the Shortcuts page).
ScrollOverlay(win, target, onField := false) {
    sb := win.AddText("x0 y0 w1 h1 +0xD +0x100", "")
    if onField                                                  ; inside one of our box frames
        PICFIELD[sb.Hwnd] := 1
    sb.target := target, sb.kind := IsObject(target) ? target.Type : "guide"
    sb.info := "", sb.hot := false, sb.px := 1, sb.py := 1
    SCROLLS[sb.Hwnd] := sb
    SetTimer(ScrollTick, 50)
    return sb
}

ScrollTarget(sb) => sb.kind = "guide" ? GUIDE.hwnd : sb.target.Hwnd

; Put the scroll bar over the right edge of its box, and cut the box's own one off.
ScrollPlace(sb) {
    h := ScrollTarget(sb)
    if !h || !DllCall("IsWindow", "ptr", h)
        return
    rc := Buffer(16)
    DllCall("GetWindowRect", "ptr", h, "ptr", rc)
    DllCall("MapWindowPoints", "ptr", 0, "ptr", DllCall("GetParent", "ptr", sb.Hwnd, "ptr"), "ptr", rc, "uint", 2)
    l := NumGet(rc, 0, "int"), t := NumGet(rc, 4, "int"), r := NumGet(rc, 8, "int"), b := NumGet(rc, 12, "int")
    w := DllCall("GetSystemMetrics", "int", 2)                  ; SM_CXVSCROLL: the width of Windows' bar
    DllCall("SetWindowPos", "ptr", sb.Hwnd, "ptr", 0, "int", r - w, "int", t, "int", w, "int", b - t, "uint", 0x10)   ; on top
    d := Round(14 * A_ScreenDPI / 96)                           ; round corners, like the buttons
    DllCall("SetWindowRgn", "ptr", h, "ptr", DllCall("CreateRoundRectRgn", "int", 0, "int", 0, "int", r - l - w + 1, "int", b - t + 1
        , "int", d, "int", d, "ptr"), "int", 1)
    sb.px := w, sb.py := b - t, sb.info := ""
    ScrollDraw(sb)
}

; Where the box is scrolled: {ok, mn, mx, pg, pos}. ok = there is something to scroll.
ScrollState(h) {
    si := Buffer(28, 0)
    NumPut("uint", 28, "uint", 0x17, si)                        ; SIF_ALL
    got := h && DllCall("GetScrollInfo", "ptr", h, "int", 1, "ptr", si)
    s := {mn: NumGet(si, 8, "int"), mx: NumGet(si, 12, "int"), pg: NumGet(si, 16, "uint"), pos: NumGet(si, 20, "int")}
    s.ok := got && s.pg > 0 && s.mx - s.mn + 1 > s.pg
    return s
}

; The thumb in pixels: top, height, track top and track length.
ScrollGeom(sb, s) {
    k := A_ScreenDPI / 96, pad := Round(2 * k)
    len := sb.py - 2 * pad, rng := s.mx - s.mn + 1
    th := Max(Round(24 * k), Round(len * s.pg / rng))
    ty := pad + Round((len - th) * (s.pos - s.mn) / Max(1, rng - s.pg))
    return {ty: ty, th: th, pad: pad, len: len}
}

ScrollDraw(sb) {
    s := ScrollState(ScrollTarget(sb))
    t := ThemeColors()
    key := s.ok "|" s.mn "|" s.mx "|" s.pg "|" s.pos "|" sb.hot "|" sb.px "x" sb.py "|" t.bg t.field
    if key = sb.info
        return
    sb.info := key
    k := A_ScreenDPI / 96
    cv := Gp_Canvas(sb.px, sb.py, t.bg, true)
    if PICFIELD.Has(sb.Hwnd) && t.HasOwnProp("key")             ; light glass, inside a box: solid like the box
        Gp_Rect(cv, 0, 0, sb.px / k, sb.py / k, t.field)
    if s.ok {
        gm := ScrollGeom(sb, s)
        bw := 6, x := (sb.px / k - bw) / 2
        Gp_Round(cv, x, gm.pad / k, bw, gm.len / k, bw / 2, t.dark ? t.field : "E6E6E6")             ; track
        thumb := t.dark ? (sb.hot ? "9A9DAA" : "6A6D7A") : (sb.hot ? "6E6E6E" : "A6A6A6")
        Gp_Round(cv, x, gm.ty / k, bw, gm.th / k, bw / 2, thumb)                                       ; thumb
    }
    SetBitmap(sb, Gp_Done(cv))
}

; Keeps every visible scroll bar in step with its box (and lighter under the mouse).
ScrollTick() {
    if !SCROLLS.Count {
        SetTimer(ScrollTick, 0)
        return
    }
    MouseGetPos(, , , &over, 2)
    for hw, sb in SCROLLS.Clone() {
        if !DllCall("IsWindow", "ptr", hw) {
            SCROLLS.Delete(hw)
            continue
        }
        if !DllCall("IsWindowVisible", "ptr", hw)
            continue
        sb.hot := over = hw
        ScrollDraw(sb)
    }
}

; Mouse down on one of our scroll bars: drag the thumb (or, on the track, jump there and drag).
ScrollDown(wParam, lParam, msg, hwnd) {
    if !SCROLLS.Has(hwnd)
        return
    sb := SCROLLS[hwnd], h := ScrollTarget(sb)
    s := ScrollState(h)
    if !s.ok
        return 0
    gm := ScrollGeom(sb, s)
    my := (lParam >> 16) & 0xFFFF
    grab := my >= gm.ty && my < gm.ty + gm.th ? my - gm.ty : gm.th // 2
    pt := Buffer(8)
    while GetKeyState("LButton", "P") {
        DllCall("GetCursorPos", "ptr", pt)
        DllCall("ScreenToClient", "ptr", hwnd, "ptr", pt)
        frac := Min(1, Max(0, (NumGet(pt, 4, "int") - grab - gm.pad) / Max(1, gm.len - gm.th)))
        ScrollTo(sb, h, s.mn + Round(frac * (s.mx - s.mn + 1 - s.pg)))
        sb.hot := true
        ScrollDraw(sb)
        Sleep 10
    }
    return 0
}

; The wheel over one of our scroll bars scrolls its box (Windows sends it to the bar itself).
ScrollWheel(wParam, lParam, msg, hwnd) {
    if !SCROLLS.Count
        return
    x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
    x := x >= 0x8000 ? x - 0x10000 : x, y := y >= 0x8000 ? y - 0x10000 : y
    over := DllCall("WindowFromPoint", "int64", (y << 32) | (x & 0xFFFFFFFF), "ptr")
    if !SCROLLS.Has(over)
        return
    sb := SCROLLS[over]
    if sb.kind = "guide" {
        delta := (wParam >> 16) & 0xFFFF
        delta := delta >= 0x8000 ? delta - 0x10000 : delta
        GuideScroll(-delta / 120 * Round(20 * A_ScreenDPI / 96) * 3)
    } else
        PostMessage(0x20A, wParam, lParam, , "ahk_id " ScrollTarget(sb))
    sb.info := ""                                               ; redraw at the new place
    return 0
}

ScrollTo(sb, h, newPos) {
    cur := ScrollState(h).pos
    if newPos = cur
        return
    switch sb.kind {
        case "guide":
            GuideScroll(newPos - GUIDE.pos)
        case "ListView":                                        ; scrolled in pixels: rows x row height
            rc := Buffer(16, 0)
            SendMessage(0x100E, 0, rc.Ptr, h)                   ; LVM_GETITEMRECT (row 0, LVIR_BOUNDS)
            ih := NumGet(rc, 12, "int") - NumGet(rc, 4, "int")
            if ih > 0
                SendMessage(0x1014, 0, (newPos - cur) * ih, h)  ; LVM_SCROLL
        default:                                                ; a text box: lines
            SendMessage(0xB6, 0, newPos - cur, h)               ; EM_LINESCROLL
    }
}

; ---- Release notes: a pop-up over the settings window, no title bar, Close or Esc ----------
ShowNotes(owner) {
    md := ChangelogText()
    text := md = "" ? "The release notes aren't included in this copy of the app.`nThey are on GitHub (GitHub repo button)."
                    : StrReplace(NotesText(RegExReplace(md, "^\s*#\s+Changelog\s*")), Chr(96))   ; no `code` marks
    k := A_ScreenDPI / 96
    d := Gui("-Caption +Owner" owner.Hwnd (VerCompare(A_OSVersion, "10.0.22000") < 0 ? " +Border" : ""))
    hw := d.Hwnd
    POPUPS[hw] := 1
    d.SetFont("s12 bold", "Segoe UI")
    d.AddText("x24 y20 w512", "What's new")
    d.SetFont("s9 norm", "Segoe UI")
    ed := d.AddEdit("x24 y56 w512 h336 ReadOnly Multi VScroll -E0x200", text)
    edSb := ScrollOverlay(d, ed)
    SendMessage(0xD3, 3, Round(10 * k) | (Round(10 * k) << 16), ed)   ; EM_SETMARGINS: room at the left and right
    AddBtn(d, "x436 y410 w100 h30", "Close").OnEvent("Click", (*) => EndModal(d, owner))
    d.OnEvent("Escape", (*) => EndModal(d, owner))
    ApplyTheme(d)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hw, "int", 33, "int*", 2, "int", 4)   ; Windows 11: round corners
    rc := Buffer(16)                                            ; centred on the settings window
    DllCall("GetWindowRect", "ptr", owner.Hwnd, "ptr", rc)
    x := (NumGet(rc, 0, "int") + NumGet(rc, 8, "int") - Round(560 * k)) // 2
    y := (NumGet(rc, 4, "int") + NumGet(rc, 12, "int") - Round(462 * k)) // 2
    owner.Opt("+Disabled")                                      ; stays put over the app until closed
    d.Show("x" x " y" y " w560 h462")
    ScrollPlace(edSb)                                           ; our scroll bar; rounds the box too
    SendMessage(0xB1, 0, 0, ed)                                 ; EM_SETSEL: nothing selected
    WinWaitClose("ahk_id " hw)
    owner.Opt("-Disabled")
    try POPUPS.Delete(hw)
}

; CHANGELOG.md: embedded in the exe (resource CHANGELOG), next to the script otherwise.
ChangelogText() {
    if !A_IsCompiled
        return FileExist(A_ScriptDir "\CHANGELOG.md") ? FileRead(A_ScriptDir "\CHANGELOG.md", "UTF-8") : ""
    try {
        hr := DllCall("FindResource", "ptr", 0, "str", "CHANGELOG", "ptr", 10, "ptr")   ; RT_RCDATA
        if !hr
            return ""
        sz := DllCall("SizeofResource", "ptr", 0, "ptr", hr, "uint")
        p := DllCall("LockResource", "ptr", DllCall("LoadResource", "ptr", 0, "ptr", hr, "ptr"), "ptr")
        return p ? StrGet(p, sz, "UTF-8") : ""
    }
    return ""
}

; A drop-down drawn like our buttons: the chosen item and a ˅; a click opens a menu of the items.
; .sel = the chosen item's number.
DropBtn(win, opts, items, sel) {
    b := AddBtn(win, opts, items[sel])
    b.items := items, b.sel := sel
    BtnRender(b, false)                                        ; again, now with the ˅
    b.OnEvent("Click", DropBtnMenu)
    return b
}

DropBtnMenu(b, *) {
    items := []
    for i, name in b.items
        items.Push({text: name, fn: DropBtnPick.Bind(b, i), check: i = b.sel})
    rc := Buffer(16)                                           ; opens below the drop-down, at its right end
    DllCall("GetWindowRect", "ptr", b.Hwnd, "ptr", rc)
    PopMenu(b, items, NumGet(rc, 8, "int") - Round(PopMenuW(items) * A_ScreenDPI / 96), NumGet(rc, 12, "int") + Round(4 * A_ScreenDPI / 96))
}

; A menu in the app's own style (Windows' menus can't be rounded or coloured to match): a small
; frameless window with the items drawn like our buttons, on glass when the glass is on.
; Closes on a pick, Esc, or a click anywhere else. items: {text, fn, check} or "-" for a line.
PopMenu(ctrl, items, x, y) {
    k := A_ScreenDPI / 96
    owner := DllCall("GetAncestor", "ptr", ctrl.Hwnd, "uint", 2, "ptr")       ; GA_ROOT
    m := Gui("-Caption +ToolWindow +AlwaysOnTop +Owner" owner (VerCompare(A_OSVersion, "10.0.22000") < 0 ? " +Border" : ""))
    m.MarginX := 0, m.MarginY := 0
    mh := m.Hwnd                                                ; kept: m.Hwnd can't be read once it's closed
    POPUPS[mh] := 1
    W := PopMenuW(items), iy := 6
    for it in items {
        if !IsObject(it) {                                      ; "-": a thin line
            sp := m.AddText("x12 y" (iy + 3) " w" (W - 24) " h1"), sp.role := "line"
            iy += 8
            continue
        }
        b := m.AddText("x6 y" iy " w" (W - 12) " h26 +0xD +0x100", "")
        b.GetPos(, , &pw, &ph)
        b.px := pw, b.py := ph, b.dis := false, b.itemText := it.text, b.check := it.HasOwnProp("check") && it.check
        b.drawFn := MenuItemDraw
        BTN[b.Hwnd] := b                                        ; lighter under the mouse
        b.OnEvent("Click", Pick.Bind(it.fn))
        MenuItemDraw(b)
        iy += 27
    }
    H := iy + 5
    m.OnEvent("Escape", (*) => Close())
    ApplyTheme(m)
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", m.Hwnd, "int", 33, "int*", 2, "int", 4)   ; Windows 11: round corners
    MonitorGetWorkArea(MonitorFromPt(x, y), &ml, &mt, &mr, &mb)  ; stay on the screen
    x := Max(ml, Min(x, mr - Round(W * k))), y := Max(mt, Min(y, mb - Round(H * k)))
    m.Show("x" x " y" y " w" W " h" H)
    SetTimer(BtnHoverTick, 40)
    SetTimer(Watch, 60)

    Watch() {                                                   ; another window took over: close
        if !DllCall("IsWindow", "ptr", mh) {
            SetTimer(Watch, 0)
            return
        }
        if DllCall("GetForegroundWindow", "ptr") != mh
            Close()
    }
    Pick(fn, *) {
        Close()
        fn.Call()
    }
    Close() {                                                   ; forget its items, then close
        SetTimer(Watch, 0)
        if !DllCall("IsWindow", "ptr", mh)
            return
        for hw, c in m
            try BTN.Delete(hw)
        try POPUPS.Delete(mh)
        try m.Destroy()
    }
}

; A menu's width: 176, or wider so the longest item isn't cut short (at most 480).
PopMenuW(items) {
    W := 176
    for it in items
        if IsObject(it)
            W := Max(W, Ceil(Gp_TextWidth(it.text, 12)) + 30 + 12 + 16)
    return Min(W, 480)
}

; The monitor number at a screen point (for MonitorGetWorkArea).
MonitorFromPt(x, y) {
    Loop MonitorGetCount() {
        MonitorGet(A_Index, &l, &t, &r, &b)
        if x >= l && x < r && y >= t && y < b
            return A_Index
    }
    return MonitorGetPrimary()
}

MenuItemDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    if hot
        Gp_Round(cv, 0, 0, w, h, 6, t.btnHot)
    if b.check {                                               ; ✓ for the chosen item
        Gp_Line(cv, 10, h / 2, 14, h / 2 + 4, t.accent, 1.6)
        Gp_Line(cv, 14, h / 2 + 4, 21, h / 2 - 4, t.accent, 1.6)
    }
    Gp_Text(cv, b.itemText, 30, 0, w - 36, h, t.fg, 12, false, 0, hot ? 5 : 3)
    SetBitmap(b, Gp_Done(cv))
}

DropBtnPick(b, i, *) {
    old := b.sel
    b.sel := i
    b.Text := b.items[i]
    if b.HasOwnProp("onPick")                                  ; (old: the item chosen before)
        b.onPick.Call(b, old)
}

BtnDisable(b) {
    b.Enabled := false
    b.dis := true
    BtnRender(b, false)
}

; The button under the mouse is drawn lighter.
BtnHoverTick() {
    global BTN_HOT
    MouseGetPos(, , , &h, 2)
    if !h || !BTN.Has(h) || !DllCall("IsWindowEnabled", "ptr", h)
        h := 0
    if h = BTN_HOT
        return
    if BTN_HOT && BTN.Has(BTN_HOT)
        try BtnRender(BTN[BTN_HOT], false)
    BTN_HOT := h
    if h
        try BtnRender(BTN[h], true)
}

; The mouse with its side buttons, drawn for the Hotkeys page. The whole picture
; (labels + mouse) is centred in its 300-wide box.
MouseArt(win, x, y) {
    pic := win.AddText("x" x " y" y " w300 h162 +0xD", "")
    pic.GetPos(, , &pw, &ph)
    pic.px := pw, pic.py := ph
    pic.drawFn := MouseArtDraw
    MouseArtDraw(pic)
    return pic
}

MouseArtDraw(pic, hot := false) {
    t := ThemeColors()
    cv := Gp_Canvas(pic.px, pic.py, t.bg, true)
    ac := t.accent, fg := t.fg, mu := t.muted
    if pic.HasOwnProp("dis") && pic.dis                        ; section switched off: greyed
        ac := t.dark ? "4A4D58" : "C2C2C2", fg := mu := t.dark ? "5C5F6B" : "B4B4B4"
    mx := 174                                                  ; left edge of the mouse body
    Gp_Round(cv, mx - 1, 7, 94, 152, 47, t.line)               ; body (with a thin edge)
    Gp_Round(cv, mx, 8, 92, 150, 46, t.btn)
    gap := t.HasOwnProp("key") ? t.line : t.bg                 ; (light glass: bg is black = clear glass)
    Gp_Line(cv, mx + 46, 8, mx + 46, 74, gap, 2)               ; gap between the two main buttons
    Gp_Line(cv, mx + 2, 74, mx + 90, 74, gap, 2)
    Gp_Round(cv, mx + 39, 24, 14, 28, 7, ac)             ; wheel
    Gp_Round(cv, mx - 7, 84, 10, 26, 4, ac)              ; forward button
    Gp_Round(cv, mx - 7, 116, 10, 26, 4, ac)             ; back button
    Gp_Line(cv, mx - 20, 97, mx - 9, 97, ac, 1.5)
    Gp_Line(cv, mx - 20, 129, mx - 9, 129, ac, 1.5)
    Gp_Text(cv, "Forward  ›  Redo", mx - 142, 85, 120, 24, fg, 12, true, 2)
    Gp_Text(cv, "Back  ›  Undo", mx - 142, 117, 120, 24, fg, 12, true, 2)
    Gp_Text(cv, "Both together  ›  Enter", mx - 172, 143, 150, 20, mu, 12, false, 2)
    SetBitmap(pic, Gp_Done(cv))
}

; ---- Theme cards (Settings > General): a rounded square with an icon, the name under it ----
ThemeCard(win, x, y, key, label, onPick) {
    pic := win.AddText("x" x " y" y " w96 h80 +0xD +0x100", "")
    pic.GetPos(, , &pw, &ph)
    pic.px := pw, pic.py := ph, pic.key := key, pic.dis := false
    pic.drawFn := ThemeCardDraw
    BTN[pic.Hwnd] := pic                                       ; lighter under the mouse, like buttons
    SetTimer(BtnHoverTick, 40)
    pic.OnEvent("Click", (*) => onPick(key))
    win.AddText("x" x " y" (y + 84) " w96 Center", label)
    ThemeCardDraw(pic)
    return pic
}

ThemeCardDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k, cx := w / 2, cy := h / 2
    sel := cfg.theme = b.key
    fill := hot ? t.btnHot : t.btn
    ic := sel ? t.accent : t.fg
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    if sel {                                                   ; chosen: accent frame
        bw := Round(2 * cv.k) / cv.k                          ; frame = whole pixels, same on every side
        Gp_Round(cv, 0, 0, w, h, 12, t.accent)
        Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 12 - bw, fill)
    } else if t.HasOwnProp("glass") {                          ; glass: thin outline
        bw := Round(cv.k) / cv.k
        Gp_Round(cv, 0, 0, w, h, 12, t.edge)
        Gp_Round(cv, bw, bw, w - 2 * bw, h - 2 * bw, 12 - bw, fill)
    } else
        Gp_Round(cv, 0, 0, w, h, 12, fill)
    switch b.key {
        case "light":                                          ; sun
            Gp_Round(cv, cx - 9, cy - 9, 18, 18, 9, ic)
            Loop 8 {
                a := (A_Index - 1) * 3.14159265 / 4
                Gp_Line(cv, cx + 13 * Cos(a), cy + 13 * Sin(a), cx + 19 * Cos(a), cy + 19 * Sin(a), ic, 2.2)
            }
        case "dark":                                           ; crescent moon
            Gp_Round(cv, cx - 14, cy - 14, 28, 28, 14, ic)
            Gp_Round(cv, cx - 6, cy - 19, 28, 28, 14, fill)
        default:                                               ; auto: a screen, half light half dark
            Gp_Round(cv, cx - 22, cy - 17, 44, 30, 5, ic)
            Gp_Round(cv, cx - 19, cy - 14, 38, 24, 3, fill)
            Gp_Round(cv, cx - 19, cy - 14, 19, 24, 3, ic)
            Gp_Line(cv, cx, cy + 13, cx, cy + 19, ic, 2.5)
            Gp_Line(cv, cx - 10, cy + 20, cx + 10, cy + 20, ic, 2.5)
    }
    SetBitmap(b, Gp_Done(cv))
}

; ---- A toggle switch (a pill with a knob) and its label; the label clicks it too ----
; getOn() / canUse() are asked every time it is drawn; when canUse() is false it is grey,
; shows labelOff and ignores clicks (Frosted glass on the light theme).
ToggleSwitch(win, x, y, getOn, canUse, label, labelOff, onFlip) {
    pic := win.AddText("x" x " y" y " w40 h20 +0xD +0x100", "")
    pic.GetPos(, , &pw, &ph)
    pic.px := pw, pic.py := ph, pic.dis := false
    pic.getOn := getOn, pic.canUse := canUse, pic.label := label, pic.labelOff := labelOff
    pic.lbl := win.AddText("x" (x + 50) " y" (y + 2) " w340 +0x100", label)
    pic.drawFn := ToggleSwitchDraw
    BTN[pic.Hwnd] := pic                                       ; lighter under the mouse, like buttons
    SetTimer(BtnHoverTick, 40)
    flip := (*) => canUse() ? (onFlip(!getOn()), ToggleSwitchDraw(pic)) : 0
    pic.OnEvent("Click", flip)
    pic.lbl.OnEvent("Click", flip)
    ToggleSwitchDraw(pic)
    return pic
}

ToggleSwitchDraw(b, hot := false) {
    t := ThemeColors()
    k := A_ScreenDPI / 96
    w := b.px / k, h := b.py / k
    use := b.canUse.Call()
    on := use && b.getOn.Call()
    cv := Gp_Canvas(b.px, b.py, t.bg, true)
    SwitchPaint(cv, w, h, on, hot, !use)
    SetBitmap(b, Gp_Done(cv))
    try {
        b.lbl.Text := use ? b.label : b.labelOff
        b.lbl.role := use ? "" : "muted"                       ; ApplyTheme keeps this colour
        b.lbl.SetFont("c" (use ? t.fg : t.muted))
    }
}

; The settings window's own icons: the small one (title bar) follows the app theme, the big one
; (taskbar) follows the Windows theme.
SetWindowIcons(win) {
    sysLight := 1
    try sysLight := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme")
    small := LoadAppIcon(IsDarkTheme() ? "white" : "black", DllCall("GetSystemMetrics", "int", 49))
    big := LoadAppIcon(sysLight ? "black" : "white", DllCall("GetSystemMetrics", "int", 11))
    if small
        SendMessage(0x80, 0, small, win.Hwnd)                ; WM_SETICON, ICON_SMALL
    if big
        SendMessage(0x80, 1, big, win.Hwnd)                  ; ICON_BIG
}

LoadAppIcon(shade, size) {
    if A_IsCompiled {                                          ; embedded resources 300 (white) / 301 (black)
        hm := DllCall("LoadLibraryEx", "str", A_ScriptFullPath, "ptr", 0, "uint", 0x2, "ptr")
        if !hm
            return 0
        ico := DllCall("LoadImage", "ptr", hm, "ptr", shade = "white" ? 300 : 301, "uint", 1, "int", size, "int", size, "uint", 0, "ptr")
        DllCall("FreeLibrary", "ptr", hm)
        return ico
    }
    return DllCall("LoadImage", "ptr", 0, "str", A_ScriptDir "\icons\tray-" shade ".ico", "uint", 1, "int", size, "int", size, "uint", 0x10, "ptr")
}

; A list with no frame, no grid lines and no header (we draw the header ourselves).
NewList(win, opts, cols, anchorFlags) {
    lv := win.AddListView(opts " -Multi -Hdr -E0x200 +0x4000000", cols)   ; 0x4000000 = WS_CLIPSIBLINGS
    SendMessage(0x1036, 0x1, 0, lv)                            ; LVM_SETEXTENDEDLISTVIEWSTYLE: grid lines off
    ; Thin lines between the columns and at the end of the last one, like the dark list theme
    ; draws (Windows' own grid lines can't be coloured). FitList puts them in place; the list
    ; never paints over them (WS_CLIPSIBLINGS).
    lv.seps := []
    Loop cols.Length {
        sp := win.AddText("x0 y0 w1 h1")
        sp.role := "line"
        lv.seps.Push(sp)
    }
    lv.sb := ScrollOverlay(win, lv)                            ; our scroll bar (FitList places it)
    return Anchor(lv, anchorFlags)
}

; Column titles drawn above a list (the list's own header can't be made dark).
; cols = [[title, width], ...]; the first column starts 6 px in, like the list's text.
LvHeader(win, x, y, w, cols) {
    cx := x + 6
    for c in cols {
        t := win.AddText("x" cx " y" y " w" (c[2] - 6) " h20 +0x200", c[1])
        t.role := "head"
        cx += c[2]
    }
    l := Anchor(win.AddText("x" x " y" (y + 21) " w" w " h1"), "w")
    l.role := "line"
}

; The controls a window has now; PanelSince(win, mark) = the ones added after it (one section).
PanelMark(win) {
    m := Map()
    for hw, c in win                                           ; (two variables: one alone gets the control, not its hwnd)
        m[hw] := 1
    return m
}

PanelSince(win, mark) {
    a := []
    for hw, c in win
        if !mark.Has(hw)
            a.Push(c)
    return a
}

; A section switched off (on = false): its text greyed, its buttons, key boxes, sliders and
; number boxes greyed and not responding, its list greyed (double-click does nothing).
; Switched on: back to normal.
PanelState(ctrls, on) {
    t := ThemeColors()
    dim := t.dark ? "5C5F6B" : "B4B4B4"
    for c in ctrls {
        hw := c.Hwnd
        if SCROLLS.Has(hw)
            continue
        if BTN.Has(hw) {                                       ; our buttons, drop-downs, key boxes, ×
            c.Enabled := on, c.dis := !on
            BtnRender(c, false)
            continue
        }
        role := c.HasOwnProp("role") ? c.role : ""
        switch c.Type {
            case "Text":
                if c.HasOwnProp("drawFn") {                    ; drawn pictures (the mouse)
                    c.dis := !on
                    c.drawFn.Call(c, false)
                } else if role != "line"
                    c.SetFont("c" (on ? (role = "muted" || role = "head" ? t.muted : t.fg) : dim))
            case "Edit":                                       ; number boxes: can't be typed in
                SendMessage(0xCF, on ? 0 : 1, 0, c)            ; EM_SETREADONLY
                c.SetFont("c" (on ? t.fg : dim))
            case "Slider":
                c.Enabled := on
                RefreshSlider(hw)
            case "ListView":
                c.off := !on
                c.SetFont("c" (on ? t.fg : dim))
                DllCall("RedrawWindow", "ptr", hw, "ptr", 0, "ptr", 0, "uint", 0x0185)
        }
    }
}

; Grey hint text.
Muted(ctrl) {
    ctrl.role := "muted"
    return ctrl
}

SecHeader(win, opts, text) {
    win.SetFont("s10 bold")
    win.AddText(opts, text)
    win.SetFont("s9 norm")
}

; An on / off switch: a real check box (so clicks, the keyboard and .Value work as before) that
; we paint as a pill-shaped toggle switch (CheckDraw). Its label is a separate text, because
; themed check boxes ignore the text colour (black text on a dark window). Clicking the label
; flips it. x, y, w are where a 16 px tick box and its label used to be: the switch is centred on
; the same line and the label keeps its right edge (wider only if its words need it).
AddCheck(win, x, y, checked, label, w := 400, onChange := 0) {
    cb := win.AddCheckbox("x" x " y" (y - 1) " w40 h20 Checked" (checked ? 1 : 0))
    CHECKS[cb.Hwnd] := 1                                ; drawn by us (CheckDraw), as a switch
    lw := w - 28
    if label != ""
        lw := Max(lw, Ceil(Gp_TextWidth(label, 12)) + 4)
    lbl := win.AddText("x" (x + 50) " y" y " w" Max(lw, 1), label)
    lbl.OnEvent("Click", (*) => (cb.Enabled ? (cb.Value := !cb.Value, onChange ? onChange() : 0) : 0))   ; not while greyed
    if onChange
        cb.OnEvent("Click", (*) => onChange())
    cb.lbl := lbl                                       ; so callers can grey the label out
    return cb
}

; =============================================================================
;  Install / start with Windows (all per-user, no admin rights)
; =============================================================================
InstalledHere() => A_IsCompiled && A_ScriptFullPath = INSTALL_EXE

StartupCmd() => (A_IsCompiled ? '"' A_ScriptFullPath '"' : '"' A_AhkPath '" "' A_ScriptFullPath '"') " /startup"

StartupOn() {
    try return RegRead(RUN_KEY, APP_NAME) != ""
    return false
}

SetStartup(on, cmd := StartupCmd()) {
    if on
        RegWrite(cmd, "REG_SZ", RUN_KEY, APP_NAME)
    else
        try RegDelete(RUN_KEY, APP_NAME)
}

; Process ids of the installed copy that are running (not this one).
InstalledRunning() {
    pids := []
    try {
        for p in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, ExecutablePath from Win32_Process Where Name = '" APP_NAME ".exe'")
            if p.ProcessId != DllCall("GetCurrentProcessId") && p.ExecutablePath = INSTALL_EXE
                pids.Push(p.ProcessId)
    }
    return pids
}

; Each time the portable exe is opened, offer to install (or update) it. "Portable" just runs it.
OfferInstall() {
    r := InstallPrompt(FileExist(INSTALL_EXE))
    if r.cancel
        ExitApp
    if r.install
        return InstallApp(r.startup)
    ; Portable: don't run twice next to the installed copy (every shortcut would fire twice).
    if InstalledRunning().Length {
        MsgBox(APP_NAME " is already running.`nThis copy will close.", APP_NAME, "Iconi")
        ExitApp
    }
}

; Install from the settings window: ask first, so the startup choice is made there.
InstallFlow() {
    r := InstallPrompt(FileExist(INSTALL_EXE))
    if r.install
        InstallApp(r.startup)
}

; The Install / Portable question. Returns {install, startup}: install is true for Install (or
; Update); startup is the state of the "Start with Windows" box.
InstallPrompt(updating) {
    if updating
        return UpdatePrompt()
    res := {install: false, startup: true, cancel: false}
    d := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", APP_NAME)
    d.MarginX := 24, d.MarginY := 20
    d.SetFont("s11 bold", "Segoe UI")
    d.AddText("x24 y20 w330", updating ? "Update the installed " APP_NAME "?" : "Install " APP_NAME "?")
    d.SetFont("s9 norm", "Segoe UI")
    cb := AddCheck(d, 24, 60, updating ? StartupOn() : true, "Start with Windows", 300)
    Muted(d.AddText("x24 y90 w330", updating ? "Portable: run this copy without updating." : "Portable: run without installing."))
    b1 := AddBtn(d, "x24 y122 w130 h32", updating ? "Update" : "Install", true)
    b2 := AddBtn(d, "x+8 w130 h32", "Portable")
    b1.OnEvent("Click", (*) => (res.install := true, res.startup := cb.Value, d.Destroy()))
    b2.OnEvent("Click", (*) => d.Destroy())
    d.OnEvent("Close", (*) => (res.cancel := true, d.Destroy()))      ; the X: quit without starting
    d.OnEvent("Escape", (*) => (res.cancel := true, d.Destroy()))
    ApplyTheme(d)
    d.Show("AutoSize")
    ; While the mouse is on "Portable", "Start with Windows" is unticked and greyed out
    ; (a portable copy can't start with Windows); moving away restores it.
    st := {saved: 0, over: false}
    hb2 := b2.Hwnd
    hw := d.Hwnd                                         ; keep it: a destroyed Gui has no Hwnd any more
    SetTimer(Hover, 40)
    WinWaitClose("ahk_id " hw)
    SetTimer(Hover, 0)
    return res

    Hover() {
        if !WinExist("ahk_id " hw) {
            SetTimer(Hover, 0)
            return
        }
        MouseGetPos(, , , &h, 2)
        over := (h = hb2)
        if over = st.over
            return
        st.over := over
        t := ThemeColors()
        if over {
            st.saved := cb.Value
            cb.Value := 0
            cb.Enabled := false
            cb.lbl.SetFont("c" t.muted)
        } else {
            cb.Value := st.saved
            cb.Enabled := true
            cb.lbl.SetFont("c" t.fg)
        }
    }
}

; Already installed: Update (newer) / Re-install (same) / Replace (older), Uninstall or Cancel.
; No "Start with Windows" box here: the installed copy keeps its current setting.
UpdatePrompt() {
    res := {install: false, startup: StartupOn(), cancel: true}
    inst := ""
    try inst := RegRead(UNINSTALL_KEY, "DisplayVersion")
    if inst = ""
        try inst := FileGetVersion(INSTALL_EXE)
    c := 1
    try c := VerCompare(APP_VERSION, inst)
    if inst = ""
        q := "Update the installed " APP_NAME " to " APP_VERSION "?", main := "Update"
    else if c > 0
        q := "Update " APP_NAME " " inst " to " APP_VERSION "?", main := "Update"
    else if c = 0
        q := APP_NAME " " APP_VERSION " is already installed.", main := "Re-install"
    else
        q := "This is an older version (" APP_VERSION ").`nThe installed " APP_NAME " is newer (" inst ").`nDowngrade to " APP_VERSION "?", main := "Downgrade"
    r := AppDialog(q, [main, "Uninstall", "Cancel"])
    if r = main
        res.install := true, res.cancel := false
    else if r = "Uninstall"
        try Run('"' INSTALL_EXE '" /uninstall')
    return res
}

; Desktop + Start menu shortcuts: asked only if neither exists yet and the question was never
; answered with Yes or "Don't ask again" (so updates don't ask every time).
OfferShortcuts() {
    lnks := [A_Desktop "\" APP_NAME ".lnk", A_Programs "\" APP_NAME ".lnk"]
    if FileExist(lnks[1]) || FileExist(lnks[2]) || IniRead(INI, "State", "ShortcutsAsked", 0) = 1
        return
    st := {never: false}
    r := AppDialog("Add shortcuts to the Desktop and Start menu?", ["Yes", "No"], ""
        , {check: {label: "Don't ask again", value: false, onChange: (v) => st.never := v}})
    if r = "Yes" {
        try FileCreateShortcut(INSTALL_EXE, lnks[1], INSTALL_DIR, , APP_NAME)
        try FileCreateShortcut(INSTALL_EXE, lnks[2], INSTALL_DIR, , APP_NAME)
    }
    if r = "Yes" || st.never
        IniWrite(1, INI, "State", "ShortcutsAsked")
}

; Copy this exe to %APPDATA%\HK Master, start it with Windows, offer shortcuts, then switch to it.
InstallApp(startup := true) {
    if !A_IsCompiled || InstalledHere()
        return
    for pid in InstalledRunning()                    ; free the old exe so it can be replaced
        try ProcessClose(pid)
    DirCreate(INSTALL_DIR)
    ok := false
    Loop 10 {
        try {
            FileCopy(A_ScriptFullPath, INSTALL_EXE, 1)
            ok := true
            break
        }
        Sleep 300
    }
    if !ok {
        MsgBox("Could not install.`n" INSTALL_EXE, APP_NAME, "Icon!")
        return
    }
    SetStartup(startup, '"' INSTALL_EXE '" /startup')
    RegisterUninstall()
    OfferShortcuts()
    Run('"' INSTALL_EXE '"', INSTALL_DIR)
    ExitApp
}

; A message box in the app's own style (theme colours, rounded buttons, rounded corners).
; buttons: labels left to right; the first is the main (blue) one. Returns the label clicked,
; or "" when closed with X / Esc.
; opts (optional): check = {label, value, onChange(value)} adds a check box above the buttons;
; keepOpen = Map(label, fn): those buttons run fn and leave the dialog open.
AppDialog(text, buttons := ["OK"], title := "", opts := 0) {
    res := ""
    d := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", title = "" ? APP_NAME : title)
    d.MarginX := 24, d.MarginY := 20
    n := buttons.Length
    bw := 110
    W := Max(340, n * bw + (n - 1) * 8)
    d.SetFont("s10", "Segoe UI")
    lines := StrSplit(text, "`n").Length
    d.AddText("x24 y20 w" W " h" (lines * 20), text)
    d.SetFont("s9", "Segoe UI")
    y := 20 + lines * 20 + 18
    if opts && opts.HasOwnProp("check") {
        ck := opts.check
        cb := AddCheck(d, 24, y, ck.value, ck.label, W - 30, (*) => ck.onChange.Call(cb.Value))
        y += 34
    }
    x := 24 + W - n * bw - (n - 1) * 8                 ; right-aligned
    for i, label in buttons {
        b := AddBtn(d, (i = 1 ? "x" x " y" y : "x+8 yp") " w" bw " h30", label, i = 1)
        b.OnEvent("Click", Pick.Bind(label))
    }
    ; details = {label, text}: that button opens the text in a box under the buttons (the window grows).
    det := 0, detSb := 0
    if opts && opts.HasOwnProp("details") && opts.details.text != "" {
        det := d.AddEdit("x24 y" (y + 44) " w" W " h240 ReadOnly Multi VScroll -E0x200 Hidden", opts.details.text)
        detSb := ScrollOverlay(d, det)
        detSb.Visible := false
    }
    d.OnEvent("Close", (*) => d.Destroy())
    d.OnEvent("Escape", (*) => d.Destroy())
    TitleBar(d, title = "" ? APP_NAME : title)
    ApplyTheme(d)
    SetWindowIcons(d)
    ShowTitled(d)
    ; Rounded corners on Windows 11. Windows 10 keeps its square frame: clipping a window that has
    ; a title bar to a rounded shape showed its invisible resize border as a thick white rim.
    try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", d.Hwnd, "int", 33, "int*", 2, "int", 4)
    hw := d.Hwnd
    APPDLGS[hw] := d
    WinWaitClose("ahk_id " hw)
    try APPDLGS.Delete(hw)
    return res

    Pick(label, *) {
        if det && label = opts.details.label {            ; show / hide the details box
            det.Visible := !det.Visible
            detSb.Visible := det.Visible
            SizeTitled(d)
            if det.Visible
                ScrollPlace(detSb)
            return
        }
        if opts && opts.HasOwnProp("keepOpen") && opts.keepOpen.Has(label)
            return opts.keepOpen[label].Call()
        res := label
        d.Destroy()
    }
}

; Any unexpected error: write it to error-log.txt and show it once, instead of Windows' error
; box. A repeating error (from a timer or a mouse hotkey) would otherwise open a new box on every
; tick or wheel notch. The same error is shown only once per run; it is still logged (up to 50 times).
AppError(e, mode) {
    static seen := Map(), busy := false, logged := 0
    msg := "", where := ""
    try msg := Type(e) ": " e.Message (e.Extra != "" ? "  [" e.Extra "]" : "")
    try where := "line " e.Line (e.What != "" ? ", in " e.What : "")
    if logged < 50 {
        logged++
        try FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " APP_NAME " " APP_VERSION "  " msg "  (" where ")`n"
            , DATA_DIR "\error-log.txt", "UTF-8")
    }
    key := msg "|" where
    if busy || seen.Has(key)
        return 1                                   ; already shown: skip quietly
    seen[key] := true
    busy := true
    try {
        if MsgBox(APP_NAME " hit an error and skipped it:`n`n" msg "`n(" where ")`n`nIt was saved to error-log.txt in the settings folder.`nReport it on GitHub?"
            , APP_NAME " error", "YesNo Icon! 0x40000") = "Yes"          ; 0x40000 = always on top
            OpenIssue(, "Error: " msg " (" where ")")
    }
    busy := false
    return 1                                       ; no Windows error box
}

; =============================================================================
;  Report a problem
; =============================================================================
; Fast scroll first tries the usual fixes (canvas list, real wheel input), then opens a
; prefilled GitHub issue in the browser. Nothing is sent without the user pressing Submit there.
ReportProblem(onCanvasRemoved := 0) {
    r := AppDialog("What isn't working?", ["Fast scroll", "Something else", "Cancel"], "Report a problem")
    if r = "Something else"
        return OpenIssue()
    if r != "Fast scroll"
        return
    m := Menu()
    m.Add("Which app doesn't fast scroll?", (*) => 0)
    m.Disable("Which app doesn't fast scroll?")
    m.Add()
    for exe in RunningApps()
        m.Add(exe, (name, *) => ReportScroll(name, onCanvasRemoved))
    m.Show()
}

ReportScroll(exe, onCanvasRemoved := 0) {
    tryMsg := "Try Shift + scroll in " exe " now."
    if IsCadApp(exe) {
        if AppDialog("Fast scroll is off over the drawing area`nof " exe " on purpose.`nIts panels and dialogs still glide."
            , ["Report anyway", "OK"]) = "Report anyway"
            OpenIssue(exe)
        return
    }
    if cfg.fs.canvasMap.Has(exe) {
        if AppDialog(exe ' is in your "No fast scroll" list.', ["Remove it", "Keep it"]) != "Remove it"
            return
        for i, e in cfg.fs.canvas
            if e = exe {
                cfg.fs.canvas.RemoveAt(i)
                break
            }
        cfg.fs.canvasMap.Delete(exe)
        list := ""
        for e in cfg.fs.canvas
            list .= (list = "" ? "" : ",") e
        IniWrite(list, INI, "FastScroll", "canvasApps")
        if onCanvasRemoved
            onCanvasRemoved.Call(exe)
        if AppDialog("✔  Removed.`n" tryMsg, ["It works", "Still not working"]) != "Still not working"
            return
    }
    added := false
    if !NeedsRealWheelExe(exe) {
        AddRealWheelApp(exe), added := true
        if AppDialog("Switched " exe "`nto real wheel scrolling.`n" tryMsg, ["It works", "Still not working"]) != "Still not working"
            return
        RemoveRealWheelApp(exe)                            ; didn't help: back to how it was
    }
    if AppDialog("Sorry, that didn't fix it.`nSend a bug report? It opens on GitHub`nin your browser, filled in for you to check."
        , ["Open report", "Cancel"]) = "Open report"
        OpenIssue(exe, added ? "Real wheel input tried: no change." : (NeedsRealWheelExe(exe) ? "Already uses real wheel input." : ""))
}

; Like NeedsRealWheel, for an exe name (no window needed).
NeedsRealWheelExe(exe) => InStr(exe, "Foxit") = 1 || cfg.fs.realMap.Has(exe) || exe = "WhatsApp.Root.exe"

; "Report a wrong guess" (Numpad Dashboard page): the last numpad presses as the Misclick Guard saw
; them; pick the wrong one, say what it should have done, and a GitHub issue opens filled in.
; onAlways(exe) adds the app to the page's "Always type numbers" list.
ReportGuard(owner, onAlways := 0) {
    if !GUARD_SEEN.Length {
        AppDialog("No numpad presses yet.`nPress the key in the app where it guessed`nwrong, then come back and press Report.", ["OK"], "Report a wrong guess")
        return
    }
    m := Menu()
    m.Add("Which press was wrong?", (*) => 0)
    m.Disable("Which press was wrong?")
    m.Add()
    i := GUARD_SEEN.Length
    while i >= 1 {
        e := GUARD_SEEN[i]
        m.Add("&" (GUARD_SEEN.Length - i + 1) "   " e.time "   " e.exe "   " (e.typed ? "typed the number" : "ran the button"), ReportGuardPick.Bind(e))   ; numbered: two presses in one second stay two items
        i--
    }
    m.Show()

    ReportGuardPick(e, *) {
        should := e.typed ? "run the button" : "type the number"
        r := AppDialog("In " e.exe " it " (e.typed ? "typed the number." : "ran the button.") "`nShould it have " (e.typed ? "run the button" : "typed the number") " instead?", ["Yes", "Cancel"], "Report a wrong guess")
        if r != "Yes"
            return
        btns := ["Open report", "Cancel"]
        keep := Map()
        if !e.typed && onAlways {
            btns.InsertAt(2, "Always type")
            keep["Always type"] := () => (onAlways.Call(e.exe)
                , AppDialog("✔  " e.exe " is in the list.`nPress Apply to keep it.", ["OK"], "Report a wrong guess"))
        }
        r := AppDialog("Send a report? It opens on GitHub`nin your browser, filled in for you to check."
            . (!e.typed && onAlways ? "`nOr always type numbers in " e.exe "." : ""), btns, "Report a wrong guess", {keepOpen: keep})
        if r != "Open report"
            return
        info := "- HK-Master: " APP_VERSION (A_IsCompiled ? "" : " (script)") "`n- Windows: " A_OSVersion
            . "`n- App: " e.exe "`n- Window: " e.win "`n- Focus window: " e.focus "`n- The guard saw: " e.saw
            . "`n- It " (e.typed ? "typed the number" : "ran the button") "; it should have " should "."
        body := "Where was the cursor (a text box, a list, a drawing area...)?`n`n`n---`n" info
        Run("https://github.com/sliver301/HK-Master/issues/new?title=" UriEncode("Misclick Guard: " e.exe) "&body=" UriEncode(body))
    }
}

OpenIssue(exe := "", note := "") {
    info := "- HK-Master: " APP_VERSION (A_IsCompiled ? "" : " (script)") "`n- Windows: " A_OSVersion
    if exe != "" {
        info .= "`n- App: " exe
        if FS_LASTUNDER.Has(exe)
            info .= "`n- Window under the mouse: " FS_LASTUNDER[exe]
    }
    if note != ""
        info .= "`n- " note
    title := exe != "" ? "Fast scroll doesn't work in " exe : ""
    body := (exe != "" ? "Shift + wheel doesn't scroll in this app.`n`nAnything else that helps (what you were scrolling, steps):`n`n" : "What happened, and what did you expect?`n`n")
        . "`n`n---`n" info
    Run("https://github.com/sliver301/HK-Master/issues/new?title=" UriEncode(title) "&body=" UriEncode(body))
}

UriEncode(str) {
    buf := Buffer(StrPut(str, "UTF-8"))
    StrPut(str, buf, "UTF-8")
    out := ""
    loop buf.Size - 1 {
        b := NumGet(buf, A_Index - 1, "UChar")
        out .= (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
            || b = 0x2D || b = 0x2E || b = 0x5F || b = 0x7E ? Chr(b) : Format("%{:02X}", b)
    }
    return out
}

; =============================================================================
;  Updates (GitHub releases)
; =============================================================================
; "Last checked" line on the General page (if the settings window is open).
UpdateStatusText() {
    global UPD_LABEL
    last := IniRead(INI, "State", "LastUpdateCheck", "")
    txt := "Version " APP_VERSION "   ·   last checked: " (last = "" ? "never" : FormatTime(last, "d MMM yyyy, HH:mm"))
    if UPD_LABEL
        try UPD_LABEL.Text := txt
    return txt
}

; Automatic check (on unless [General] AutoUpdate=0), twice a day at 9:00 and 21:00. Runs every
; minute but only asks GitHub when the last successful check ([State] LastUpdateCheck) is older
; than the latest 9:00 / 21:00 that has passed, so a time missed while the PC was off, asleep or
; hibernating is caught up once it is back on: one check, however many were missed. Only one
; try per time: if it fails (offline), it waits for the next 9:00 / 21:00 instead of retrying,
; since a PC that is offline is probably meant to be. Just after waking it waits 30 s for the
; network to come back.
AutoUpdateCheck() {
    global UPD_TRIED
    if IniRead(INI, "General", "AutoUpdate", 1) != 1
        return
    if UPD_WAKE && A_TickCount - UPD_WAKE < 30000
        return
    slot := UpdateSlot()
    last := IniRead(INI, "State", "LastUpdateCheck", "")
    if last != "" && last >= slot
        return
    if UPD_TRIED = slot                                ; already tried for this time (and failed)
        return
    UPD_TRIED := slot
    CheckForUpdates(false)
}

; The latest 9:00 or 21:00 that has already passed, as YYYYMMDDHH24MISS.
UpdateSlot() {
    today := FormatTime(A_Now, "yyyyMMdd")
    if today "210000" <= A_Now
        return today "210000"
    if today "090000" <= A_Now
        return today "090000"
    return FormatTime(DateAdd(today "210000", -1, "Days"), "yyyyMMddHHmmss")   ; yesterday 21:00
}

; WM_POWERBROADCAST: back from sleep / hibernation (PBT_APMRESUMESUSPEND 7, PBT_APMRESUMEAUTOMATIC 18).
PowerWake(wParam, lParam, msg, hwnd) {
    global UPD_WAKE
    if wParam = 7 || wParam = 18 {
        UPD_WAKE := A_TickCount
        SetTimer(AutoUpdateCheck, -31000)
    }
}

; Asks GitHub for the latest release without freezing the shortcuts (the request runs in the
; background and a timer waits for it). manual: also say "up to date" / "could not check".
CheckForUpdates(manual := false) {
    global UPD_BUSY
    if UPD_BUSY
        return
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.SetTimeouts(5000, 5000, 5000, 10000)      ; resolve, connect, send, receive (ms)
        whr.Open("GET", UPDATE_API, true)
        whr.SetRequestHeader("User-Agent", APP_NAME)
        whr.SetRequestHeader("Accept", "application/vnd.github+json")
        whr.Send()
    } catch {
        if manual
            AppDialog("Could not check for updates.`nAre you online?")
        return
    }
    UPD_BUSY := true
    t0 := A_TickCount
    SetTimer(Poll, 250)

    Poll() {
        global UPD_BUSY
        done := false, failed := false
        try done := whr.WaitForResponse(0)
        catch
            failed := true                            ; offline / DNS failure: no need to wait it out
        if !done {
            if !failed && A_TickCount - t0 < 12000
                return
            SetTimer(Poll, 0)
            UPD_BUSY := false
            if manual
                AppDialog("Could not reach GitHub.`nAre you online?")
            return
        }
        SetTimer(Poll, 0)
        UPD_BUSY := false
        st := 0, body := ""
        try {
            st := whr.Status
            body := whr.ResponseText
        }
        if st != 200 || !RegExMatch(body, '"tag_name"\s*:\s*"v?([^"]+)"', &m) {
            if manual
                AppDialog("Could not check for updates (GitHub answered " st ").")
            return
        }
        IniWrite(A_Now, INI, "State", "LastUpdateCheck")
        UpdateStatusText()
        latest := m[1]
        newer := false
        try newer := VerCompare(latest, APP_VERSION) > 0
        if !newer {
            if manual
                AppDialog("✔  You have the latest version (" APP_VERSION ").")
            return
        }
        if !manual && IniRead(INI, "State", "SkipVersion", "") = latest
            return                                          ; the user chose "Skip Version"
        url := RegExMatch(body, '"browser_download_url"\s*:\s*"([^"]*/HK-Master[^"/]*\.exe)"', &u) ? u[1] : ""
        size := url != "" && RegExMatch(body, '"size"\s*:\s*(\d+)[^{}]*?"browser_download_url"\s*:\s*"\Q' url '\E"', &z) ? Integer(z[1]) : 0     ; for the progress bar
        notes := RegExMatch(body, '"body"\s*:\s*"((?:[^"\\]++|\\.)*+)"', &nb) ? NotesText(JsonUnescape(nb[1])) : ""
        OfferUpdate(latest, url, notes, size)
    }
}

OfferUpdate(latest, url, notesText := "", size := 0) {
    page := "https://github.com/sliver301/HK-Master/releases/tag/v" latest
    r := AppDialog("A new version is available: " latest "`nYou have " APP_VERSION "."
        , ["Update", "What's New", "Not Now", "Skip Version"], APP_NAME " update"
        , {check: {label: "Check for updates automatically", value: IniRead(INI, "General", "AutoUpdate", 1) = 1
                 , onChange: (v) => IniWrite(v ? 1 : 0, INI, "General", "AutoUpdate")}
         , details: {label: "What's New", text: notesText}           ; shown inside the window
         , keepOpen: Map("What's New", () => Run(page))})            ; no notes downloaded: open the page
    if r = "Skip Version"
        IniWrite(latest, INI, "State", "SkipVersion")       ; not offered again (Check now still shows it)
    if r != "Update"
        return                                              ; Not Now: asked again tomorrow
    if !A_IsCompiled || url = "" {                          ; running as a script: get it from the page
        Run(RELEASES_URL)
        return
    }
    DoUpdate(url, latest, size)
}

; A JSON string's escapes (\n, \", \u00e9...) turned back into text.
JsonUnescape(s) {
    out := "", i := 1, n := StrLen(s)
    while i <= n {
        c := SubStr(s, i, 1)
        if c != "\" || i = n {
            out .= c, i++
            continue
        }
        e := SubStr(s, i + 1, 1)
        switch e, true {
            case "n": out .= "`n"
            case "r": out .= ""
            case "t": out .= "`t"
            case "u":
                out .= Chr(Integer("0x" SubStr(s, i + 2, 4))), i += 4
            default: out .= e                      ; \" \\ \/
        }
        i += 2
    }
    return out
}

; Release notes (Markdown) as plain text for the update window: no ** or ## marks, bullets as •.
NotesText(md) {
    t := ""
    for line in StrSplit(md, "`n", "`r") {
        line := StrReplace(line, "**")
        line := RegExReplace(line, "^#+\s*")
        line := RegExReplace(line, "^\s*[-*]\s+", "•  ")
        t .= line "`r`n"
    }
    return Trim(t, "`r`n")
}

; Hand the update to a helper copy of this exe in Temp (see "/download" at the top of the
; script and UpdateHelper) and quit at once: the helper shows a progress window, downloads,
; replaces this exe and starts the new version.
DoUpdate(url, ver, size := 0) {
    helper := A_Temp "\HK-Master-updater.exe"
    try {
        FileCopy(A_ScriptFullPath, helper, 1)
    } catch {
        if AppDialog("Could not start the update.", ["Open download page", "Close"]) = "Open download page"
            Run(RELEASES_URL)
        return
    }
    FS_Stop()
    Run('"' helper '" /download "' url '" "' ver '" "' A_ScriptFullPath '" ' size ' ' DllCall("GetCurrentProcessId"))
    ExitApp
}

; The update helper (see "/download" at the top of the script). Runs in its own process with no
; hotkeys. Waits for the old copy to quit, downloads with a progress bar, replaces the exe and
; starts it. On failure or Cancel it starts the old version again.
UpdateHelper(url, ver, target, size, oldPid) {
    tmp := A_Temp "\HK-Master-" ver ".exe"
    try FileDelete(tmp)
    cancelled := false
    g := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "HK-Master update")
    g.MarginX := 24, g.MarginY := 20
    g.SetFont("s10", "Segoe UI")
    g.AddText("w340", "Downloading HK-Master " ver "...")
    bar := g.AddProgress("w340 h14 Range0-1000")
    g.SetFont("s9", "Segoe UI")
    info := g.AddText("w340 cGray", "Starting...")
    btn := g.AddButton("x264 w100 h30", "Cancel")
    btn.OnEvent("Click", (*) => cancelled := true)
    g.OnEvent("Close", (*) => cancelled := true)
    g.OnEvent("Escape", (*) => cancelled := true)
    g.Show()
    if size <= 0                                   ; size unknown: a bar that just moves
        bar.Opt("+0x8"), SendMessage(0x40A, 1, 30, bar)   ; PBS_MARQUEE, PBM_SETMARQUEE
    Status(t) => (info.Value := t)
    Mb(n) => Format("{:.1f}", n / 1048576)

    ; 1) The old copy is closing (it quit right after starting this helper).
    if oldPid
        ProcessWaitClose(oldPid, 10)

    ; 2) Download. curl.exe (in Windows 10 1803 and later) first: it runs in its own process and
    ;    the bar follows the file as it grows. Then AutoHotkey's Download(), which goes through
    ;    Windows' Internet settings (a proxy set there). WinHttp only when there is no curl.
    ;    Short connect timeouts: a network that blocks GitHub gets the "download it yourself" box
    ;    in about half a minute, not after minutes of waiting.
    ok := false
    curl := A_WinDir "\System32\curl.exe"
    hasCurl := FileExist(curl)
    if hasCurl && !cancelled {
        pid := 0
        try Run('"' curl '" -L -f -s -S --connect-timeout 10 -o "' tmp '" "' url '"', A_Temp, "Hide", &pid)
        hp := pid ? DllCall("OpenProcess", "uint", 0x1000, "int", 0, "uint", pid, "ptr") : 0   ; to read its exit code
        if pid {
            while ProcessExist(pid) && !cancelled {
                got := 0
                try got := FileGetSize(tmp)
                Progress(got)
                Sleep 100
            }
            if cancelled
                try ProcessClose(pid)
            ok := !cancelled && GoodExe(tmp)
            code := -1
            if hp
                DllCall("GetExitCodeProcess", "ptr", hp, "uint*", &code), DllCall("CloseHandle", "ptr", hp)
            if !ok && !cancelled
                ULog("curl exit code " code ", " FileInfo())     ; codes: curl.se/libcurl/c/libcurl-errors.html
        }
    } else if !hasCurl
        ULog("no curl.exe")
    if !ok && !cancelled && !hasCurl {
        Status("Trying another way...")
        ok := WinHttpGet()
    }
    if !ok && !cancelled {
        Status("Trying another way...")
        try Download(url, tmp)                    ; blocks this window a moment; no hooks here to lag
        catch as e
            ULog("Download(): " e.Message " " e.Extra)
        ok := !cancelled && GoodExe(tmp)
        if !ok && !cancelled
            ULog("Download(): " FileInfo())
    }
    if cancelled || !ok {
        try FileDelete(tmp)
        g.Destroy()
        StartTarget("")
        if !cancelled && MsgBox("The download of HK-Master " ver " failed.`n`nOpen the download page to get it yourself?"
            , "HK-Master update", "YesNo Icon! 0x40000") = "Yes"
            Run(RELEASES_URL)
        return
    }

    ; 3) Replace the old exe (it may take a moment to unlock) and start the new version.
    bar.Opt("-0x8"), bar.Value := 1000
    Status("Installing...")
    btn.Enabled := false
    copied := false
    Loop 50 {
        try {
            FileCopy(tmp, target, 1)
            copied := true
            break
        }
        Sleep 200
    }
    try FileDelete(tmp)
    g.Destroy()
    if copied
        StartTarget("/updated")
    else {
        StartTarget("")
        if MsgBox("Could not replace " target ".`n`nOpen the download page to get it yourself?"
            , "HK-Master update", "YesNo Icon! 0x40000") = "Yes"
            Run(RELEASES_URL)
    }
    return

    ; Why a download failed, in error-log.txt (the settings folder), so it can be looked into.
    ULog(msg) {
        try FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  HK-Master " APP_VERSION "  update to " ver ": " msg
            . "  [" A_OSVersion "]`n", DATA_DIR "\error-log.txt", "UTF-8")
    }
    FileInfo() {                                    ; what landed in Temp (an antivirus may have removed it)
        if !FileExist(tmp)
            return "no file in Temp"
        info := "file " FileGetSize(tmp) " bytes (expected " size ")"
        try {
            f := FileOpen(tmp, "r"), info .= f.ReadUShort() = 0x5A4D ? ", is a program" : ", not a program", f.Close()
        } catch as e
            info .= ", can't open it: " e.Message
        return info
    }
    Progress(got) {
        if size > 0 {
            bar.Value := Min(1000, Round(got * 1000 / size))
            Status(Mb(got) " of " Mb(size) " MB")
        } else
            Status(Mb(got) " MB")
    }
    StartTarget(arg) {
        try Run('"' target '"' (arg != "" ? " " arg : ""))
    }
    GoodExe(path) {                                 ; a whole Windows program ("MZ"), not an error page
        try {
            f := FileOpen(path, "r")
            good := f.Length > 300000 && (size <= 0 || f.Length = size) && f.ReadUShort() = 0x5A4D
            f.Close()
            return good
        }
        return false
    }
    WinHttpGet() {                                  ; async, so the window keeps answering
        try {
            whr := ComObject("WinHttp.WinHttpRequest.5.1")
            try whr.Option[9] := 0x2A00             ; TLS 1.2 + 1.3 (older Windows 10: 1.2 only)
            catch
                try whr.Option[9] := 0x0A00
            whr.SetTimeouts(10000, 10000, 15000, 60000)
            whr.Open("GET", url, true)
            whr.SetRequestHeader("User-Agent", "HK-Master")
            whr.Send()
            while !whr.WaitForResponse(0) {
                if cancelled
                    return false
                Sleep 100
            }
            if whr.Status != 200 {
                ULog("WinHttp status " whr.Status)
                return false
            }
            body := whr.ResponseBody                ; a byte array (SAFEARRAY of VT_UI1)
            n := body.MaxIndex() + 1
            p := NumGet(ComObjValue(body), 8 + A_PtrSize, "ptr")   ; SAFEARRAY.pvData
            f := FileOpen(tmp, "w")
            f.RawWrite(p, n)
            f.Close()
            Progress(n)
            if GoodExe(tmp)
                return true
            ULog("WinHttp: " FileInfo())
            return false
        } catch as e
            ULog("WinHttp: " e.Message)
        return false
    }
}

; Adds HK-Master to Windows Settings > Apps (this user only), with an Uninstall button.
RegisterUninstall() {
    try {
        RegWrite(APP_NAME, "REG_SZ", UNINSTALL_KEY, "DisplayName")
        RegWrite(APP_VERSION, "REG_SZ", UNINSTALL_KEY, "DisplayVersion")
        RegWrite(APP_NAME, "REG_SZ", UNINSTALL_KEY, "Publisher")
        RegWrite('"' INSTALL_EXE '"', "REG_SZ", UNINSTALL_KEY, "DisplayIcon")
        RegWrite(INSTALL_DIR, "REG_SZ", UNINSTALL_KEY, "InstallLocation")
        RegWrite('"' INSTALL_EXE '" /uninstall', "REG_SZ", UNINSTALL_KEY, "UninstallString")
        RegWrite(1, "REG_DWORD", UNINSTALL_KEY, "NoModify")
        RegWrite(1, "REG_DWORD", UNINSTALL_KEY, "NoRepair")
        RegWrite(FormatTime(, "yyyyMMdd"), "REG_SZ", UNINSTALL_KEY, "InstallDate")
        RegWrite(Round(FileGetSize(INSTALL_EXE) / 1024), "REG_DWORD", UNINSTALL_KEY, "EstimatedSize")
    }
}

; Removes the installed copy: startup entry, shortcuts, Apps entry and the exe (the settings
; too, if asked). The exe can't delete itself while running, so a hidden command does it after we exit.
UninstallApp(fromWindows := false) {
    if !fromWindows && MsgBox("Uninstall " APP_NAME "?", APP_NAME, "YesNo Icon?") != "Yes"
        return
    wipe := MsgBox("Also delete your settings?", APP_NAME, "YesNo Icon? Default2") = "Yes"
    for pid in InstalledRunning()
        try ProcessClose(pid)
    try RegDelete(RUN_KEY, APP_NAME)
    try RegDelete(UNINSTALL_KEY)
    for f in [A_Desktop "\" APP_NAME ".lnk", A_Programs "\" APP_NAME ".lnk"]
        try FileDelete(f)
    cmd := wipe ? 'rmdir /s /q "' INSTALL_DIR '"' : 'del /f /q "' INSTALL_EXE '"'
    Run(A_ComSpec ' /c ping 127.0.0.1 -n 3 >nul & ' cmd, , "Hide")
    ExitApp
}

; The small "still running" note shown when the settings window is closed.
ShowTrayNotice() {
    if IniRead(INI, "General", "HideTrayNotice", 0) = 1
        return
    d := Gui("+AlwaysOnTop +ToolWindow -Caption +Border")
    d.SetFont("s9", "Segoe UI")
    d.AddText("x16 y14 w280", APP_NAME " is still running in the tray.")
    cb := AddCheck(d, 16, 46, false, "Don't show again", 180)   ; label must end before the OK button (x228)
    ok := AddBtn(d, "x228 y40 w70 h28", "OK", true)
    Done(*) {
        if cb.Value
            IniWrite(1, INI, "General", "HideTrayNotice")
        SetTimer(FadeOut, 0)
        d.Destroy()
    }
    FadeOut(*) {                                          ; after 5 s: fade away on its own
        if cb.Value
            IniWrite(1, INI, "General", "HideTrayNotice")
        try DllCall("AnimateWindow", "ptr", d.Hwnd, "uint", 500, "uint", 0x90000)    ; AW_HIDE | AW_BLEND
        d.Destroy()
    }
    ok.OnEvent("Click", Done)
    ApplyTheme(d)
    k := A_ScreenDPI / 96
    MonitorGetWorkArea(, &wl, &wt, &wr, &wb)
    d.Show("NA w314 h80 x" (wr - Round(314 * k) - 12) " y" (wb - Round(80 * k) - 12))
    ; Round corners: Windows 11 does it itself; on Windows 10 clip the window to a rounded shape.
    if DllCall("dwmapi\DwmSetWindowAttribute", "ptr", d.Hwnd, "int", 33, "int*", 2, "int", 4) != 0 {
        d.GetPos(, , &pw, &ph)
        DllCall("SetWindowRgn", "ptr", d.Hwnd, "ptr", DllCall("CreateRoundRectRgn", "int", 0, "int", 0
            , "int", pw + 1, "int", ph + 1, "int", 24, "int", 24, "ptr"), "int", true)
    }
    SetTimer(FadeOut, -5000)
}

; The window title: the name, plus (portable) when this copy is not the installed one.
AppTitle() => APP_NAME (InstalledHere() ? "" : " (portable)")

; Reload without asking to install again.
AppReload(*) {
    IniWrite(1, INI, "State", "Reloaded")
    Reload()
}

; =============================================================================
;  Key recorder
; =============================================================================
; A key box is a button that shows a shortcut ("Ctrl + Shift + Z"); a small × button next
; to it clears it. Clicking it records keys, or with withMenu also offers ready-made media /
; common keys (for keys the keyboard may not have). The value is kept in AutoHotkey Send
; syntax ("^+{z}", or a sequence like "+{m}+{f}").
KeyBox(owner, opts, value, withMenu := false) {
    b := AddBtn(owner, opts, PrettyKeys(value))
    KEYBOX_VALUES[b.Hwnd] := value
    b.OnEvent("Click", withMenu ? KeyBoxMenu : RecordKeys)
    b.clr := AddBtn(owner, "x+2 yp w26", "×")
    b.clr.OnEvent("Click", (*) => SetKeyBox(b, ""))
    return b
}

KeyBoxValue(b) => KEYBOX_VALUES.Has(b.Hwnd) ? KEYBOX_VALUES[b.Hwnd] : ""

SetKeyBox(b, value) {
    KEYBOX_VALUES[b.Hwnd] := value
    b.Text := PrettyKeys(value)
}

KeyBoxMenu(b, *) {
    cur := KeyBoxValue(b)
    items := [{text: "Record keys...", fn: (*) => RecordKeys(b)}, "-"]
    for group in [["{Volume_Up}", "{Volume_Down}", "{Volume_Mute}"]
                , ["{Media_Play_Pause}", "{Media_Next}", "{Media_Prev}", "{Media_Stop}"]
                , ["{Enter}", "{Escape}", "{Delete}", "^{z}", "^{y}", "^+{z}"]] {
        for keys in group
            items.Push({text: PrettyKeys(keys), fn: KeyBoxSetter(b, keys), check: keys = cur})
        items.Push("-")
    }
    items.Push({text: "(none)", fn: KeyBoxSetter(b, ""), check: cur = ""})
    rc := Buffer(16)                                           ; below the box, at its right end (by the ×)
    DllCall("GetWindowRect", "ptr", b.Hwnd, "ptr", rc)
    PopMenu(b, items, NumGet(rc, 8, "int") - Round(PopMenuW(items) * A_ScreenDPI / 96), NumGet(rc, 12, "int") + Round(4 * A_ScreenDPI / 96))
}

KeyBoxSetter(b, keys) => (*) => SetKeyBox(b, keys)

; Records a key or a sequence of keys (e.g. Shift + M + F): it keeps listening until no new
; key comes for 1 second (8 s for the first key). Modifiers alone are not keys; Esc as the
; first key cancels. Held keys are counted once (auto-repeat is ignored).
RecordKeys(b, *) {
    hw := b.Hwnd                                ; (b can't be read once its window is closed)
    st := {groups: [], down: Map()}
    ; The app's own shortcuts are paused meanwhile, else Ctrl + Caps Lock, Shift + Caps Lock...
    ; would be caught by them and never reach the recorder. Caps Lock's "always off" (the
    ; Shift + Caps Lock option) is lifted too: it swallows Caps Lock before the recorder sees it.
    wasSuspended := A_IsSuspended
    Suspend(true)
    capsOn := GetKeyState("CapsLock", "T")
    if cfg.caps.shiftToggle
        SetCapsLockState(capsOn ? "On" : "Off")
    b.Text := "Press keys..."
    ih := InputHook("L0 T8")
    ih.KeyOpt("{All}", "NS")
    ; Ctrl, Shift, Alt and Win work as usual (not swallowed), but are noted, so that a
    ; modifier pressed after the key still counts: Caps Lock then Ctrl = Ctrl + Caps Lock.
    ih.KeyOpt("{LCtrl}{RCtrl}{LShift}{RShift}{LAlt}{RAlt}{LWin}{RWin}", "N-S")
    ih.OnKeyDown := KeyDown
    ih.OnKeyUp := (hook, vk, sc) => (st.down.Has(vk) && st.down.Delete(vk))
    ih.Start()
    ih.Wait()
    if cfg.caps.shiftToggle
        SetCapsLockState(capsOn ? "AlwaysOn" : "AlwaysOff")
    Suspend(wasSuspended)
    if !DllCall("IsWindow", "ptr", hw)          ; the settings window was closed meanwhile
        return
    if st.groups.Length
        SetKeyBox(b, Seq())
    else
        b.Text := PrettyKeys(KeyBoxValue(b))

    Seq() {
        out := ""
        for gr in st.groups
            out .= gr.mods "{" gr.key "}"
        return out
    }

    KeyDown(hook, vk, sc) {
        static MODVK := Map(0xA2, "^", 0xA3, "^", 0x11, "^", 0xA0, "+", 0xA1, "+", 0x10, "+"
                          , 0xA4, "!", 0xA5, "!", 0x12, "!", 0x5B, "#", 0x5C, "#")
        if !DllCall("IsWindow", "ptr", hw) {
            hook.Stop()
            return
        }
        if st.down.Has(vk)                      ; held down (auto-repeat)
            return
        st.down[vk] := true
        if MODVK.Has(vk) {                      ; a modifier after the key, while it is still held
            if st.groups.Length && st.down.Has(st.groups[-1].vk) {
                gr := st.groups[-1], m := MODVK[vk]
                if !InStr(gr.mods, m) {
                    mods := ""
                    for c in ["^", "+", "!", "#"]
                        if InStr(gr.mods m, c)
                            mods .= c
                    gr.mods := mods
                    b.Text := PrettyKeys(Seq()) " ..."
                    hook.Timeout := 1
                }
            }
            return
        }
        name := GetKeyName(Format("vk{:x}sc{:x}", vk, sc))
        mods := (GetKeyState("Ctrl") ? "^" : "") (GetKeyState("Shift") ? "+" : "")
              . (GetKeyState("Alt") ? "!" : "") (GetKeyState("LWin") || GetKeyState("RWin") ? "#" : "")
        if name = "Escape" && mods = "" && !st.groups.Length {
            hook.Stop()
            return
        }
        st.groups.Push({mods: mods, key: StrLen(name) = 1 ? StrLower(name) : name, vk: vk})
        b.Text := PrettyKeys(Seq()) " ..."
        hook.Timeout := 1                       ; restart: stop 1 s after the last key
    }
}

; "^+{z}" -> "Ctrl + Shift + Z", "+{m}+{f}" -> "Shift + M + F", "{Volume_Up}" -> "Volume Up".
; Keys in a row with the same modifiers are joined; a change of modifiers starts a new group.
PrettyKeys(keys) {
    if keys = ""
        return "(none)"
    static names := Map("Media_Play_Pause", "Play / Pause", "Media_Next", "Next track"
        , "Media_Prev", "Previous track", "Media_Stop", "Stop media", "Escape", "Esc"
        , "Volume_Up", "Volume Up", "Volume_Down", "Volume Down", "Volume_Mute", "Mute", "CapsLock", "Caps Lock")
    groups := []
    lastMods := Chr(1)
    pos := 1
    while pos := RegExMatch(keys, "([\^!+#<>]*)(\{[^}]+\}|.)", &m, pos) {
        pos += m.Len
        k := m[2]
        if RegExMatch(k, "^\{(.+)\}$", &n)
            k := n[1]
        if names.Has(k)
            k := names[k]
        else if StrLen(k) = 1
            k := StrUpper(k)
        else
            k := StrReplace(k, "_", " ")
        mods := RegExReplace(m[1], "[<>]")
        if mods == lastMods {
            groups[groups.Length] .= " + " k
            continue
        }
        lastMods := mods
        label := ""
        for pair in [["^", "Ctrl"], ["+", "Shift"], ["!", "Alt"], ["#", "Win"]]
            if InStr(mods, pair[1])
                label .= pair[2] " + "
        groups.Push(label k)
    }
    out := ""
    for grp in groups
        out .= (out = "" ? "" : ", ") grp
    return out
}

; =============================================================================
;  App picker
; =============================================================================
; Pops up a menu of the apps that have a window open, plus "Browse for an .exe...".
; onPick receives the chosen exe name (e.g. "acad.exe").
ChooseApp(owner, onPick) {
    m := Menu()
    for exe in RunningApps()
        m.Add(exe, (name, *) => onPick(name))
    m.Add()
    m.Add("Browse for an .exe...", (*) => BrowseExe(owner, onPick))
    m.Show()
}

BrowseExe(owner, onPick) {
    owner.Opt("+OwnDialogs")
    path := FileSelect(3, A_ProgramFiles, "Choose the app's .exe", "Programs (*.exe)")
    if path = ""
        return
    SplitPath(path, &name)
    onPick(name)
}

; Exe names of visible, titled windows (this script and the Windows shell left out), sorted.
RunningApps() {
    seen := Map()
    seen.CaseSense := false
    me := DllCall("GetCurrentProcessId")
    for hwnd in WinGetList() {
        try {
            if WinGetPID(hwnd) = me || WinGetTitle(hwnd) = ""
                continue
            exe := WinAppExe(hwnd)                              ; a Store app's own exe, not its frame's
            if exe != "explorer.exe" && exe != "ApplicationFrameHost.exe" && exe != "TextInputHost.exe"
                seen[exe] := true
        }
    }
    out := ""
    for exe in seen
        out .= (out = "" ? "" : "`n") exe
    return out = "" ? [] : StrSplit(Sort(out, "C0"), "`n")
}

; Modal dialog for adding / editing one side-button app.
SideAppDialog(owner, e := 0) {
    res := {val: ""}
    d := Gui("+Owner" owner.Hwnd " +ToolWindow", "Side buttons for an app")
    d.SetFont("s9", "Segoe UI")
    d.AddText("x10 y14 w110", "App:")
    fApp := BoxFrame(d, 120, 10, 160, 28)                       ; rounded, in the theme colours
    eApp := d.AddEdit("x130 y14 w140 r1 -E0x200", e ? e.app : "")
    FitInFrame(d, eApp, fApp, 10)
    AddBtn(d, "x286 y10 w150", "Pick app...").OnEvent("Click", (*) => ChooseApp(d, (exe) => eApp.Value := exe))
    boxes := Map()
    for i, row in [["back", "Back"], ["fwd", "Forward"], ["both", "Both"]] {
        y := 46 + (i - 1) * 32
        d.AddText("x10 y" (y + 4) " w110", row[2])
        boxes[row[1]] := KeyBox(d, "x120 y" y " w160", e ? e.%row[1]% : "")
    }
    Muted(d.AddText("x10 y146 w430", "Click a box, press the keys. × clears."))
    AddBtn(d, "x10 y172 w80", "OK").OnEvent("Click", OkClick)
    AddBtn(d, "x+8 w80", "Cancel").OnEvent("Click", (*) => EndModal(d, owner))
    d.OnEvent("Escape", (*) => EndModal(d, owner))
    d.OnEvent("Close", (*) => EndModal(d, owner))
    hw := d.Hwnd
    TitleBar(d, "Side buttons for an app")
    ApplyTheme(d)
    owner.Opt("+Disabled")
    ShowTitled(d)
    WinWaitClose(hw)
    owner.Opt("-Disabled")
    WinActivate(owner.Hwnd)
    return res.val

    OkClick(*) {
        a := Trim(eApp.Value)
        if a = "" {
            MsgBox("Please enter the app's .exe name, or use Choose app.", "Side buttons", "Icon! Owner" hw)
            return
        }
        if a = "explorer.exe" {
            MsgBox("File Explorer can't be added: Ctrl+Z there can undo file moves and deletes.", "Side buttons", "Icon! Owner" hw)
            return
        }
        res.val := {app: a, back: KeyBoxValue(boxes["back"]), fwd: KeyBoxValue(boxes["fwd"]), both: KeyBoxValue(boxes["both"])}
        EndModal(d, owner)
    }
}

; Small modal dialog for adding / editing one text shortcut.
SnippetDialog(owner, trig := "", txt := "") {
    res := {val: ""}
    d := Gui("+Owner" owner.Hwnd " +ToolWindow", "Text shortcut")
    d.SetFont("s9", "Segoe UI")
    ; Rounded boxes in the theme colours (no Windows frame), with our scroll bar on the big one.
    d.AddText("x12 y10 w340", "You type:")
    fT := BoxFrame(d, 12, 30, 340, 30)
    eT := d.AddEdit("x22 y34 w320 r1 -E0x200", trig)
    d.AddText("x12 y72 w340", "You get:")
    fX := BoxFrame(d, 12, 92, 340, 112)
    eX := d.AddEdit("x20 y98 w324 h100 Multi WantReturn VScroll -E0x200", txt)
    eXSb := ScrollOverlay(d, eX, true)
    AddBtn(d, "x12 y218 w80", "OK").OnEvent("Click", OkClick)
    AddBtn(d, "x+8 w80", "Cancel").OnEvent("Click", (*) => EndModal(d, owner))
    d.OnEvent("Escape", (*) => EndModal(d, owner))
    d.OnEvent("Close", (*) => EndModal(d, owner))
    hw := d.Hwnd
    FitInFrame(d, eT, fT, 10)
    FitInFrame(d, eX, fX, 8, 6)
    TitleBar(d, "Text shortcut")
    ApplyTheme(d)
    owner.Opt("+Disabled")
    ShowTitled(d)
    ScrollPlace(eXSb)
    WinWaitClose(hw)
    owner.Opt("-Disabled")
    WinActivate(owner.Hwnd)
    return res.val

    OkClick(*) {
        t := Trim(eT.Value)
        if t = "" {
            MsgBox("Please enter a trigger.", "Text shortcut", "Icon! Owner" hw)
            return
        }
        res.val := {trigger: t, text: StrReplace(eX.Value, "`r`n", "`n")}
        EndModal(d, owner)
    }
}
