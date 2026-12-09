; =============================================================================
;  Glissando - the window menu, mirror identities and rules shared between PCs
; =============================================================================
; Glissando (github.com/ibst1/glissando) links two PCs: one keyboard and mouse,
; and windows mirrored from one PC to the other. DalSegno owns the window menu
; and the rules; Glissando owns the link. GlissandoCmd and the /mirror rules
; are in core.ahk; this file adds:
;
; - the window menu's "Show on the other PC" (tick = mirrored now), "Always
;   show on the other PC (rule)..." (the save/rule dialog, /mirror ticked), and
;   "Close this mirror" on a mirror shown here from the other PC;
; - mirror identities. When a window is mirrored, Glissando asks this DalSegno
;   for the window's identity (DALSEGNO_CMD 12: a global atom holding
;   "rule:<alias>" or "<exe>|<class>"), carries it over, and puts it on the
;   mirror's window as the property "DalSegno.Identity". The DalSegno there
;   gives the mirror the identity "mirror:<identity>": its own position,
;   saved with a CapsLock drag like any window, without a title rule.
; - the rules shared between the PCs. DalSegno hands Glissando its [Rules]
;   with WM_COPYDATA (dwData 0x44530001) whenever they change and when
;   Glissando asks (DALSEGNO_CMD 13, sent when the link comes up). Glissando
;   sends them over, and the other PC's Glissando hands them to its DalSegno
;   (WM_COPYDATA, dwData 0x44530002). [Sync] RulesStamp is the time of the
;   last edit by hand; the newer table wins whole, deletions included. The
;   very first exchange (no stamp yet) merges instead: every rule is kept,
;   each tied to the computer it came from (/computer:), so nothing changes
;   on either PC until a rule is widened by hand (untick "only this
;   computer"). Glissando never reads or writes DalSegno's files.

global g_rulesQuiet := 0     ; >0 while DalSegno itself rewrites rules (pruning, an import): no new stamp
global g_rulesSentStamp := "" ; the stamp last handed to Glissando, so an older peer is answered once

GLISSANDO_RULES_OUT := 0x44530001
GLISSANDO_RULES_IN := 0x44530002

GlissandoLinkInit() {
    ; DalSegno may run with UI access (EnableUIAccess) and Glissando not, or
    ; the other way round: let its messages through
    for name in ["DALSEGNO_CMD", "DESKPILOT_CMD"]
        try DllCall("ChangeWindowMessageFilterEx", "ptr", A_ScriptHwnd
            , "uint", DllCall("RegisterWindowMessage", "str", name, "uint"), "uint", 1, "ptr", 0)
    try DllCall("ChangeWindowMessageFilterEx", "ptr", A_ScriptHwnd, "uint", 0x4A, "uint", 1, "ptr", 0)
    OnMessage(0x4A, OnGlissandoCopyData)   ; WM_COPYDATA
    ; a DalSegno started while the PCs are linked tells Glissando its rules,
    ; and gets the other PC's back
    SetTimer(() => SendRulesToGlissando(true), -4000)
}

; --- the window menu ---------------------------------------------------------

; Adds the Glissando items for window win, after a separator when the menu
; already has items. False when Glissando is not running (no items).
GlissandoMenuItems(m, win, separator) {
    st := GlissandoCmd(3, win)
    if (st < 0)
        return false
    if separator
        m.Add()
    if (st & 4) {
        ; a mirror shown here from the other PC
        m.Add(Tr("menuMirrorClose"), (*) => PostMessage(0x10, 0, 0, , win))   ; WM_CLOSE: as its X
        return true
    }
    label := Tr((st & 1) || (st & 2) ? "menuMirror" : "menuMirrorNoLink")
    m.Add(label, (*) => SetTimer(TmMirrorToggle.Bind(win), -1))
    if (st & 2)
        m.Check(label)
    else if !(st & 1)
        m.Disable(label)
    ; the same as a rule: the save/rule dialog with "Show on the other PC"
    ; ticked - every window like this one goes over from now on (and this one
    ; at once, when the PCs are linked)
    m.Add(Tr("menuMirrorRule"), (*) => SetTimer(TmSaveOrRule.Bind(win, true), -1))
    return true
}

TmMirrorToggle(hwnd) {
    if !WinExist(hwnd)
        return
    st := GlissandoCmd(3, hwnd)
    if (st > 0 && (st & 2)) {
        GlissandoCmd(2, hwnd)
        Trace("menu: stop mirroring " TraceWin(hwnd))
    } else {
        Trace("menu: mirror " TraceWin(hwnd))
        MirrorNow(hwnd)
    }
}

; --- mirror identities ---------------------------------------------------------

; The identity the source PC's DalSegno gave a mirror shown here ("" for none,
; or for a window that is no Glissando mirror).
MirrorIdentityTag(hwnd) {
    atom := 0
    try atom := DllCall("GetPropW", "ptr", hwnd, "str", "DalSegno.Identity", "ptr")
    if !atom
        return ""
    buf := Buffer(520)
    n := DllCall("GlobalGetAtomNameW", "ushort", atom & 0xFFFF, "ptr", buf, "int", 260, "uint")
    return n ? StrGet(buf, n, "UTF-16") : ""
}

; DALSEGNO_CMD 12: window hwnd's identity as a global atom, 0 for none. A
; mirror of a mirror is never asked for (Glissando does not mirror its own).
IdentityAtom(hwnd) {
    key := ""
    try key := KeyFor(hwnd)
    if (key = "" || SubStr(key, 1, 7) = "mirror:")
        return 0
    return DllCall("GlobalAddAtomW", "str", key, "ushort")
}

; --- the rules shared between the PCs --------------------------------------------

RulesStamp() {
    global configIni
    return IniRead(configIni, "Sync", "RulesStamp", "")
}

; A rule was written or deleted by hand (the dialog, the list): the table is
; newer than the other PC's now. Batched: the list can write several in a row.
RulesChanged() {
    global configIni, g_rulesQuiet
    if g_rulesQuiet
        return
    try IniWrite(A_NowUTC, configIni, "Sync", "RulesStamp")
    SetTimer(SendRulesForChange, -1500)
}

SendRulesForChange() {
    SendRulesToGlissando(true)
}

; The aliases of the rules with a saved position on this PC - sent along, so
; the other PC never prunes a rule only this one has used yet.
PositionedAliases() {
    seen := Map(), list := ""
    for p in ListPositions() {
        k := p["key"]
        if (SubStr(k, 1, 5) = "rule:" && !seen.Has(SubStr(k, 6)))
            seen[SubStr(k, 6)] := true, list .= (list = "" ? "" : ",") SubStr(k, 6)
    }
    return list
}

RulesPayload() {
    text := "DalSegnoRules 1`ncomputer=" A_ComputerName "`nstamp=" RulesStamp()
        . "`npositioned=" PositionedAliases() "`n[Rules]`n"
    for line in StrSplit(ConfigSection("Rules"), "`n") {
        p := SplitConfigLine(line)
        if (p != "")
            text .= p.key "=" p.value "`n"
    }
    return text
}

; Hands this PC's rules to Glissando for the other PC. force: also when this
; stamp was handed over before (Glissando asked: the link has just come up).
SendRulesToGlissando(force := false) {
    global g_rulesSentStamp, GLISSANDO_RULES_OUT
    stamp := RulesStamp()
    if (!force && stamp = g_rulesSentStamp)
        return
    prevDetect := A_DetectHiddenWindows, prevMode := A_TitleMatchMode
    DetectHiddenWindows(true), SetTitleMatchMode(3)
    target := 0
    try target := WinExist("Glissando ahk_exe Glissando.exe")
    DetectHiddenWindows(prevDetect), SetTitleMatchMode(prevMode)
    if !target
        return
    text := RulesPayload()
    size := (StrLen(text) + 1) * 2
    data := Buffer(size)
    StrPut(text, data, "UTF-16")
    cds := Buffer(3 * A_PtrSize, 0)
    NumPut("ptr", GLISSANDO_RULES_OUT, cds, 0)
    NumPut("uint", size, cds, A_PtrSize)
    NumPut("ptr", data.Ptr, cds, 2 * A_PtrSize)
    result := 0
    ok := DllCall("SendMessageTimeoutW", "ptr", target, "uint", 0x4A, "ptr", A_ScriptHwnd, "ptr", cds.Ptr
        , "uint", 0x2, "uint", 2000, "ptr*", &result)
    ; 1 = Glissando sent them on; 0 = the other PC is not linked
    if (ok && result = 1)
        g_rulesSentStamp := stamp
    Trace("rules to Glissando: stamp " stamp ", " (ok ? (result = 1 ? "sent on" : "not linked") : "no answer"))
}

; WM_COPYDATA: the other PC's rules from Glissando. Taken in at once, worked
; on from a timer - the sender waits.
OnGlissandoCopyData(wParam, lParam, msg, hwnd) {
    global GLISSANDO_RULES_IN
    if (NumGet(lParam, 0, "ptr") != GLISSANDO_RULES_IN)
        return
    size := NumGet(lParam, A_PtrSize, "uint")
    ptr := NumGet(lParam, 2 * A_PtrSize, "ptr")
    if (!ptr || size < 2 || size > 0x100000)
        return 0
    text := StrGet(ptr, size // 2, "UTF-16")
    SetTimer(ImportPeerRules.Bind(text), -1)
    return 1
}

; Header lines and rule lines of a payload: { computer, stamp, positioned, rules: [[alias, value], ...] }.
ParseRulesPayload(text) {
    out := { computer: "", stamp: "", positioned: "", rules: [] }
    lines := StrSplit(StrReplace(text, "`r"), "`n")
    if (lines.Length < 1 || SubStr(lines[1], 1, 14) != "DalSegnoRules ")
        return ""
    inRules := false
    for line in lines {
        if (A_Index = 1 || Trim(line) = "")
            continue
        if !inRules {
            if (Trim(line) = "[Rules]") {
                inRules := true
                continue
            }
            p := StrSplit(line, "=", , 2)
            if (p.Length = 2 && out.HasProp(Trim(p[1])))
                out.%Trim(p[1])% := Trim(p[2])
            continue
        }
        p := SplitConfigLine(line)
        if (p != "")
            out.rules.Push([p.key, p.value])
    }
    return out
}

ImportPeerRules(text) {
    global configIni, titleRules, g_rulesQuiet, g_rulesSentStamp
    peer := ParseRulesPayload(text)
    if (peer = "" || peer.computer = "" || peer.computer = A_ComputerName)
        return
    try IniWrite(peer.positioned, configIni, "Sync", "PeerPositioned")
    mine := RulesStamp()
    if (mine = "") {
        MergeFirstRules(peer)
        return
    }
    if (peer.stamp = "" || peer.stamp < mine) {
        ; the other PC is behind (or has never shared): it gets ours - once
        ; for this pair of stamps, as Glissando hands its rules back each time
        ; ours go. Once even when the send fails: with the other PC away,
        ; Glissando answered every send with the old table again and the two
        ; bounced it seven times a second (LU, 2026-12-08). When the link
        ; comes up, Glissando asks for the rules anyway (DALSEGNO_CMD 13).
        static answered := ""
        if (answered = peer.stamp "|" mine)
            return
        answered := peer.stamp "|" mine
        SendRulesToGlissando(false)
        return
    }
    if (peer.stamp = mine)
        return
    ; newer there: the whole table, deletions and order included
    rules := []
    for kv in peer.rules
        if ((r := ParseRuleValue(kv[1], kv[2])) != "")
            rules.Push(r)
    g_rulesQuiet++
    try {
        WriteRulesInOrder(rules)
        IniWrite(peer.stamp, configIni, "Sync", "RulesStamp")
    } finally
        g_rulesQuiet--
    g_rulesSentStamp := peer.stamp   ; the other PC has it - nothing to send back
    LoadConfig()
    Trace("rules from " peer.computer ": " rules.Length " taken (stamp " peer.stamp ")")
    Notify(Format(Tr("rulesFromPeer"), peer.computer, rules.Length), Tr("appTitle"))
    PushStateSoon()
}

; The first exchange: both tables kept whole, each rule tied to the computer
; it came from, so nothing changes on either PC. A rule both PCs have alike
; stays shared; the same alias with different contents keeps this PC's under
; the alias (its positions here are filed under it) and the other's under
; alias-<computer>.
MergeFirstRules(peer) {
    global titleRules, g_rulesQuiet
    localVal := Map(), peerVal := Map()
    for r in titleRules
        localVal[r.alias] := RuleValue(r)
    for kv in peer.rules
        peerVal[kv[1]] := kv[2]
    merged := [], taken := Map()
    for r in titleRules {
        shared := peerVal.Has(r.alias) && peerVal[r.alias] = localVal[r.alias]
        if (!shared && RuleComputers(r) = "")
            r.computers := A_ComputerName
        merged.Push(r), taken[r.alias] := true
    }
    added := 0
    for kv in peer.rules {
        if (localVal.Has(kv[1]) && localVal[kv[1]] = kv[2])
            continue   ; alike on both PCs - kept above, shared
        r := ParseRuleValue(kv[1], kv[2])
        if (r = "")
            continue
        if taken.Has(r.alias) {
            base := r.alias "-" StrLower(RegExReplace(peer.computer, "[^\w-]"))
            alias := base, n := 1
            while taken.Has(alias)
                alias := base (++n)
            r.alias := alias
        }
        if (RuleComputers(r) = "")
            r.computers := peer.computer
        merged.Push(r), taken[r.alias] := true, added++
    }
    g_rulesQuiet++
    try WriteRulesInOrder(merged)
    finally g_rulesQuiet--
    LoadConfig()
    RulesChanged()   ; stamped now: the merged table goes back to the other PC
    Trace("rules merged with " peer.computer ": " added " added, " merged.Length " in all")
    Notify(Format(Tr("rulesMerged"), peer.computer, added), Tr("appTitle"))
    PushStateSoon()
}

; Aliases the other PC has saved positions under (sent with its rules).
PeerPositionedAliases() {
    global configIni
    m := Map()
    for a in StrSplit(IniRead(configIni, "Sync", "PeerPositioned", ""), ",")
        if (Trim(a) != "")
            m[Trim(a)] := true
    return m
}
