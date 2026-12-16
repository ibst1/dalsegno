;===============================================================================
; DalSegnoPower - small helper for DalSegno Window Manager.
; Tells which screens are turned off although Windows still counts them.
;
; A DisplayPort screen turned off with its power button usually stays in the
; Windows layout: no WM_DISPLAYCHANGE, the windows on it stay there, and when it
; is the primary screen the taskbar and every new window go there too. The only
; one who knows is the screen itself: over DDC/CI (VCP code D6, power mode) it
; answers 1 when on and 4 or 5 when off. Every DDC question takes 50 ms to
; seconds - here, in a process of its own, as DalSegnoProbe does for UI
; Automation, since the main script's thread also serves the keyboard and
; mouse hooks.
;
; A screen counts as off after two answers in a row (about 5 s) saying so:
;   - it answers "off" (D6 = 2..5), or
;   - it is on but shows another input (VCP 60, input source) than this PC's:
;     the screen is switched to another computer, while it stays in this PC's
;     layout with the cable in and the power on (2026-12-16). Which input is
;     this PC's is learned: the input the screen shows while someone works on
;     it - the cursor and the active window on it and the mouse or keyboard
;     in use, two polls in a row (power.ini, [Input]). Until one is known the
;     input is not looked at, or
;   - it has answered "on" before (remembered in power.ini, also from earlier
;     runs) and now does not answer at all, or
;   - it never answers (no DDC, as some screens) while every screen that does
;     answer is off: screens are turned off together, leaving the desk.
; A screen with a fullscreen window on it (a slideshow, a video) is on
; whatever it answers - and stays on until it leaves the layout: projectors
; and the AV boxes in front of them answer DDC as they please (a lecture-hall
; projector at LU reported "off" the moment it was plugged in, 2026-12-04,
; and the slideshow was pulled back to the laptop).
; The built-in screen of a laptop is never off (no DDC there; the lid takes it
; out of the layout). While Windows has the displays off itself (idle, sleep)
; and for 20 s after they come back, nothing is asked: every screen says off.
;
; Protocol, a registered message posted to the main script's hidden window
; every poll:
;   DALSEGNO_POWER  wParam = bit n-1 set: \\.\DISPLAYn is off
;                   lParam = bit n-1 set: \\.\DISPLAYn is the built-in screen
; (while nothing is asked the last report is repeated - the main script takes
; silence for "every screen on")
; Started by the main script; exits by itself when the main script is gone.
; Argument /debug: write every poll to DalSegnoPower.log beside the script.
;===============================================================================
#Requires AutoHotkey v2.0
#SingleInstance Force
#NoTrayIcon
Persistent

DllCall("SetWindowText", "ptr", A_ScriptHwnd, "str", "DalSegnoPower")

powerMsg := DllCall("RegisterWindowMessage", "str", "DALSEGNO_POWER", "uint")
debug := A_Args.Length && A_Args[1] = "/debug"
state := Map()          ; device -> { offRuns, seenOn, id, mine, activeRuns, activeInput }
inUse := Map()          ; "device|id" -> true: had a fullscreen window - on until it leaves the layout
displayOn := true, displayOnSince := 0
lastOff := "", lastInt := 0   ; the last report sent; "" before the first

; GUID_CONSOLE_DISPLAY_STATE: the displays Windows itself turned off (0) / on (1) / dimmed (2)
guid := Buffer(16)
DllCall("ole32\CLSIDFromString", "wstr", "{6FE69556-704A-47A0-8F24-C28D936FDA47}", "ptr", guid, "hresult")
DllCall("RegisterPowerSettingNotification", "ptr", A_ScriptHwnd, "ptr", guid, "uint", 0, "ptr")
OnMessage(0x218, OnPowerBroadcast)   ; WM_POWERBROADCAST

SetTimer(Poll, 2500)
SetTimer(WatchMain, 3000)
Poll()

OnPowerBroadcast(wParam, lParam, *) {
    global displayOn, displayOnSince, state
    if (wParam != 0x8013)   ; PBT_POWERSETTINGCHANGE
        return
    on := NumGet(lParam, 20, "UInt") != 0
    if (on && !displayOn) {
        displayOnSince := A_TickCount
        for , s in state
            s.offRuns := 0   ; screens waking up answer "off" for a while
    }
    displayOn := on
    Log("console display " (on ? "on" : "off"))
}

Poll() {
    global displayOn, displayOnSince, state, lastOff, lastInt, inUse
    if (!displayOn || (displayOnSince && A_TickCount - displayOnSince < 20000)) {
        ; nothing is asked, but the last answer is repeated: the main script
        ; forgets the screens that are off when it stops hearing from here
        if (lastOff != "")
            Report(lastOff, lastInt)
        return
    }
    internal := InternalScreens()
    cursorMon := CursorMonitor()
    active := A_TimeIdle < 2500   ; mouse or keyboard used since the last poll
    mons := []
    all := Monitors()
    full := FullscreenMonitors()
    ; a screen that left the layout is forgotten as in use
    for k in [inUse*]
        if !all.Has(StrSplit(k, "|")[1])
            inUse.Delete(k)
    for dev, h in all {
        n := DisplayNumber(dev)
        if (n < 1 || n > 32)
            continue
        if !state.Has(dev)
            state[dev] := { offRuns: 0, seenOn: false, id: MonitorId(dev), mine: "", activeRuns: 0, activeInput: -1 }
        s := state[dev]
        if (s.mine = "" && s.id != "")
            s.mine := MyInputs(s.id)
        if (!s.seenOn && s.id != "")
            s.seenOn := SeenOn(s.id)
        if internal.Has(dev) {
            mons.Push({ dev: dev, n: n, internal: true, answer: "on", s: s })
            continue
        }
        key := dev "|" s.id
        if (!inUse.Has(key) && full.Has(h)) {
            inUse[key] := true
            Log("in use (fullscreen window): " dev " " s.id)
        }
        if inUse.Has(key) {
            s.offRuns := 0
            mons.Push({ dev: dev, n: n, internal: false, answer: "on", s: s, inUse: true })
            continue
        }
        t0 := A_TickCount
        p := PowerMode(h, &input)     ; 1 on, 2..5 off, -1 no answer; input: VCP 60, -1 unknown
        answer := (p = 1) ? "on" : (p >= 2 && p <= 5) ? "off" : "none"
        if (answer = "on") {
            if (!s.seenOn && s.id != "")
                try IniWrite(1, PowerIni(), "SeenOn", s.id)
            s.seenOn := true
            LearnInput(s, h, input, cursorMon, active)
            if (input >= 0 && s.mine != "" && !InStr("," s.mine ",", "," Format("{:02X}", input) ","))
                answer := "away"     ; on, but showing another computer
        }
        if (answer = "on")
            s.offRuns := 0
        else if (answer = "off" || answer = "away" || s.seenOn)
            s.offRuns++
        mons.Push({ dev: dev, n: n, internal: false, answer: answer, s: s, ms: A_TickCount - t0
            , p: p "/" (input >= 0 ? Format("{:02X}", input) : "-") })
    }
    ; screens without DDC follow the ones with: off when every answering one is
    ; off - turned off, not switched to another computer (no sign of leaving
    ; the desk)
    answering := 0, answeringOff := 0
    for m in mons
        if (!m.internal && (m.answer != "none" || m.s.seenOn))
            answering++, answeringOff += (m.s.offRuns >= 2 && m.answer != "away")
    offMask := 0, intMask := 0, line := ""
    for m in mons {
        off := false
        if m.internal
            intMask |= 1 << (m.n - 1)
        else if (m.answer != "none" || m.s.seenOn)
            off := m.s.offRuns >= 2
        else
            off := answering > 0 && answeringOff = answering
        if off
            offMask |= 1 << (m.n - 1)
        line .= " " m.n (m.internal ? "=int" : m.HasProp("inUse") ? "=inuse" : "=" m.answer (m.HasProp("p") ? "(" m.p "," m.ms "ms)" : "")) (off ? "*OFF*" : "")
    }
    Log("poll" line)
    lastOff := offMask, lastInt := intMask
    Report(offMask, intMask)
}

; To every DalSegno there is, not the first one found: with a second copy
; running (another folder, the compiled one) the one left out kept the
; screens that were off when it started off for good.
Report(offMask, intMask) {
    global powerMsg
    DetectHiddenWindows true
    SetTitleMatchMode "RegEx"
    for hwnd in WinGetList("i)\\DalSegno\.(ahk|exe)\b ahk_class ^AutoHotkey$")
        try PostMessage(powerMsg, offMask, intMask, , hwnd)
}

; HMONITOR -> true for every screen a visible window covers entirely: a
; slideshow, a fullscreen video. Not maximized windows, not the desktop and shell, not click-through
; overlays (WS_EX_TRANSPARENT), tool or no-activate windows, nor cloaked ones
; (other virtual desktops). Per-monitor aware, so window and screen rectangles
; are both in physical pixels whatever the scaling.
FullscreenMonitors() {
    out := Map()
    prevHidden := A_DetectHiddenWindows
    DetectHiddenWindows false
    prev := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")   ; PER_MONITOR_AWARE_V2
    try {
        rc := Buffer(16), mi := Buffer(40, 0)
        NumPut("UInt", 40, mi, 0)
        for hwnd in WinGetList() {
            try {
                if (WinGetExStyle(hwnd) & 0x080000A0)   ; NOACTIVATE | TOOLWINDOW | TRANSPARENT
                    continue
                ; minimized ones are nowhere; maximized ones overhang their
                ; screen by the frame on a screen without a taskbar - not fullscreen
                if (WinGetMinMax(hwnd) != 0)
                    continue
                if (WinGetClass(hwnd) ~= "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 14, "uint*", &cloaked, "uint", 4)
                if cloaked
                    continue
                hMon := DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 0, "ptr")   ; DEFAULTTONULL
                if (!hMon || out.Has(hMon))
                    continue
                if !DllCall("GetWindowRect", "ptr", hwnd, "ptr", rc)
                    || !DllCall("GetMonitorInfoW", "ptr", hMon, "ptr", mi)
                    continue
                if (NumGet(rc, 0, "Int") <= NumGet(mi, 4, "Int") && NumGet(rc, 4, "Int") <= NumGet(mi, 8, "Int")
                    && NumGet(rc, 8, "Int") >= NumGet(mi, 12, "Int") && NumGet(rc, 12, "Int") >= NumGet(mi, 16, "Int"))
                    out[hMon] := true
            }
        }
    } finally {
        if prev
            DllCall("SetThreadDpiAwarenessContext", "ptr", prev, "ptr")
        DetectHiddenWindows prevHidden
    }
    return out
}

; device name -> HMONITOR, for every screen in the layout
Monitors() {
    static cb := CallbackCreate(EnumProc, "F", 4)
    global g_enum
    g_enum := Map()
    DllCall("EnumDisplayMonitors", "ptr", 0, "ptr", 0, "ptr", cb, "ptr", 0)
    return g_enum
}

EnumProc(hMon, hdc, pRect, data) {
    global g_enum
    mi := Buffer(104, 0)
    NumPut("UInt", 104, mi, 0)
    if DllCall("GetMonitorInfoW", "ptr", hMon, "ptr", mi)
        g_enum[StrGet(mi.Ptr + 40, 32, "UTF-16")] := hMon
    return true
}

; the screen's device id (MONITOR\<model>\{class}\<n>), which stays with the
; screen while the DISPLAYn names can shift
MonitorId(dev) {
    dd := Buffer(840, 0)
    NumPut("UInt", 840, dd, 0)
    if !DllCall("EnumDisplayDevicesW", "wstr", dev, "uint", 0, "ptr", dd, "uint", 0)
        return ""
    return StrGet(dd.Ptr + 328, 128, "UTF-16")
}

; a screen that answers DDC only while on is silent when off, so whether it
; ever answered "on" is kept between runs: a helper started while the screen
; was off would otherwise take it for one without DDC and let it follow the rest
PowerIni() => A_AppData "\DalSegno\power.ini"

SeenOn(id) {
    try return IniRead(PowerIni(), "SeenOn", id, 0) = 1
    return false
}

DisplayNumber(dev) {
    return RegExMatch(dev, "i)DISPLAY(\d+)$", &m) ? Integer(m[1]) : 0
}

; VCP D6 of the screen's first physical monitor; -1 when it does not answer.
; When it answers "on", input is its VCP 60 (input source): the low byte, the
; MCCS value - 0F DisplayPort 1, 11 HDMI 1, 1B a Dell's USB-C (a Dell puts
; something of its own in the high byte); else -1.
PowerMode(hMon, &input := -1) {
    input := -1
    if !DllCall("dxva2\GetNumberOfPhysicalMonitorsFromHMONITOR", "ptr", hMon, "uint*", &n := 0) || n < 1
        return -1
    arr := Buffer(n * (A_PtrSize + 256), 0)
    if !DllCall("dxva2\GetPhysicalMonitorsFromHMONITOR", "ptr", hMon, "uint", n, "ptr", arr)
        return -1
    h := NumGet(arr, 0, "ptr")
    cur := 0, mx := 0, src := 0
    ok := DllCall("dxva2\GetVCPFeatureAndVCPFeatureReply", "ptr", h, "uchar", 0xD6, "ptr", 0, "uint*", &cur, "uint*", &mx)
    if (ok && cur = 1 && DllCall("dxva2\GetVCPFeatureAndVCPFeatureReply", "ptr", h, "uchar", 0x60, "ptr", 0, "uint*", &src, "uint*", &mx))
        input := src & 0xFF
    DllCall("dxva2\DestroyPhysicalMonitors", "uint", n, "ptr", arr)
    return ok ? cur : -1
}

; The inputs that show this PC on the screen with that id, "1B,0F" (hex), from
; power.ini; "" while none is known yet.
MyInputs(id) {
    try return IniRead(PowerIni(), "Input", id, "")
    return ""
}

; Someone works on the screen - the cursor and the active window on it, the
; mouse or keyboard in use, two polls in a row on the same input - so it shows
; this PC: that input is this PC's. (Not the cursor alone: it wanders onto a
; screen showing another computer, the active window does not follow it.)
; Not while it counts as off (the cursor is kept off it then).
LearnInput(s, hMon, input, cursorMon, active) {
    if (input < 0 || s.id = "" || s.offRuns >= 2 || cursorMon != hMon || !active
        || DllCall("MonitorFromWindow", "ptr", DllCall("GetForegroundWindow", "ptr"), "uint", 0, "ptr") != hMon) {
        s.activeRuns := 0
        return
    }
    s.activeRuns := (s.activeInput = input) ? s.activeRuns + 1 : 1
    s.activeInput := input
    hex := Format("{:02X}", input)
    if (s.activeRuns < 2 || InStr("," s.mine ",", "," hex ","))
        return
    s.mine := (s.mine = "") ? hex : s.mine "," hex
    try IniWrite(s.mine, PowerIni(), "Input", s.id)
    Log("this PC's input on " s.id ": " s.mine)
}

; The HMONITOR under the cursor, 0 if none
CursorMonitor() {
    prev := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")   ; PER_MONITOR_AWARE_V2
    try {
        DllCall("GetCursorPos", "int64*", &pt := 0)
        return DllCall("MonitorFromPoint", "int64", pt, "uint", 0, "ptr")   ; DEFAULTTONULL
    } finally {
        if prev
            DllCall("SetThreadDpiAwarenessContext", "ptr", prev, "ptr")
    }
}

; the device names of the built-in screens (laptop panel), from the display
; configuration: output technology INTERNAL, LVDS or embedded DisplayPort/UDI
InternalScreens() {
    out := Map()
    if DllCall("GetDisplayConfigBufferSizes", "uint", 2, "uint*", &np := 0, "uint*", &nm := 0)
        return out
    paths := Buffer(np * 72, 0), modes := Buffer(nm * 64, 0)
    if DllCall("QueryDisplayConfig", "uint", 2, "uint*", &np, "ptr", paths, "uint*", &nm, "ptr", modes, "ptr", 0)
        return out
    loop np {
        o := (A_Index - 1) * 72
        tech := NumGet(paths, o + 36, "UInt")
        if !(tech = 0x80000000 || tech = 6 || tech = 11 || tech = 13)
            continue
        req := Buffer(84, 0)
        NumPut("UInt", 1, "UInt", 84, req, 0)                          ; GET_SOURCE_NAME
        NumPut("Int64", NumGet(paths, o, "Int64"), req, 8)             ; adapterId
        NumPut("UInt", NumGet(paths, o + 8, "UInt"), req, 16)          ; source id
        if !DllCall("DisplayConfigGetDeviceInfo", "ptr", req)
            out[StrGet(req.Ptr + 20, 32, "UTF-16")] := true
    }
    return out
}

Log(msg) {
    global debug
    if debug
        try FileAppend(FormatTime(, "HH:mm:ss") "  " msg "`n", A_ScriptDir "\DalSegnoPower.log", "UTF-8")
}

MainWindow() {
    DetectHiddenWindows true
    SetTitleMatchMode 2
    hwnd := WinExist("DalSegno.ahk ahk_class AutoHotkey")
    return hwnd ? hwnd : WinExist("DalSegno.exe ahk_class AutoHotkey")
}

; without the main script there is no one to tell - vanish after ~9 s (three
; misses, so a restart of the main script does not tear the helper down)
WatchMain() {
    global debug
    static missing := 0
    missing := MainWindow() ? 0 : missing + 1
    if (missing >= 3 && !debug)
        ExitApp()
}
