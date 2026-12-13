#!/usr/bin/env python3
"""Edits tools/cpc_game.py makes to its copies of the GBC sources (gbc/ itself is untouched). Every
edit asserts how often its text occurs, so a change in gbc/ that breaks one stops the build."""


def sub(text, name, old, new, count=1):
    got = text.count(old)
    if got != count:
        raise SystemExit("cpc_patches: %s: %r found %d times, expected %d" % (name, old, got, count))
    return text.replace(old, new)


def cut(text, name, start, end, new=""):
    """Replace from `start` up to (not including) `end` with `new`. end None: to the end of the file."""
    if text.count(start) != 1:
        raise SystemExit("cpc_patches: %s: %r found %d times" % (name, start, text.count(start)))
    a = text.index(start)
    if end is None:
        return text[:a] + new
    b = text.find(end, a)
    if b < 0:
        raise SystemExit("cpc_patches: %s: %r not found after %r" % (name, end, start))
    return text[:a] + new + text[b:]


def hw(t, n):
    t = sub(t, n, "DEF VIEW_COLS   EQU 16", "DEF VIEW_COLS   EQU 28")     # 224 square coordinates / 8
    t = sub(t, n, "DEF VIEW_ROWS   EQU 14", "DEF VIEW_ROWS   EQU 20")     # 160 / 8
    t = sub(t, n, "DEF STACK_TOP   EQU $D000", "DEF STACK_TOP   EQU $C000")
    t = sub(t, n, "DEF FOCAL_HALF  EQU 40", "DEF FOCAL_HALF  EQU 58")
    return t + '\nINCLUDE "cpcconst.inc"\n'


def vars_(t, n):
    t = cut(t, n, "; Framebuffer: 16 columns", 'SECTION "benchram"')
    t = sub(t, n, "wPoseOut::   ds 704", "wPoseOut::   ds 2")
    t = sub(t, n, "wFindOut::   ds 190", "wFindOut::   ds 2")
    t = sub(t, n, "wDbgOut::    ds 160", "wDbgOut::    ds 2")
    return t


def objects(t, n):
    t = sub(t, n, "ld hl, 64\n", "ld hl, 112\n", 3)
    t = sub(t, n, "ld hl, 56\n", "ld hl, 80\n", 3)
    t = sub(t, n, "cp 128\n", "cp 224\n", 4)
    t = sub(t, n, "sub EMUZ_OX - 4", "sub SPLAT_OX - 4")
    t = sub(t, n, "cp VIEW_COLS - 3\n", "cp VIEW_COLS - SPLAT_WB\n")
    t = sub(t, n, "ld a, VIEW_COLS - 3\n", "ld a, VIEW_COLS - SPLAT_WB\n")
    t = sub(t, n, "sub EMUZ_OY\n", "sub SPLAT_OY\n")
    t = sub(t, n, "cp VIEW_ROWS * 8 - 21", "cp VIEW_ROWS * 8 - SPLAT_H")
    t = sub(t, n, "ld a, VIEW_ROWS * 8 - 21", "ld a, VIEW_ROWS * 8 - SPLAT_H")
    # StampImage is video.asm's; DrawMuzzle fell through into the GBC one
    t = cut(t, n, "; BC = image: db wb, h, ox, oy then wb columns", "; A8 splat_track", "    jp StampImage\n\n")
    t = cut(t, n, "; B = x, C = y (inside the viewport): one red pixel", "; ---- projectile circle")
    return t


def world(t, n):
    return sub(t, n, "    ld [wLevelBank], a\n    ld [rROMB0], a\n",
               "    ld [wLevelBank], a\n    call CpcLevelLoad\n    ld [rROMB0], a\n")


def level(t, n):
    # trigger doors never hid again: `add hl, bc` lost the timer's borrow (fixed in gbc/ after the pin)
    return sub(t, n, """    ld [hl], a
    ld hl, wUhHi
    add hl, bc
    ld a, [hl]
    sbc 0
    ld [hl], a
    pop hl
    jr nc, .n
""", """    ld [hl], a
    pop hl
    jr nc, .n
    push hl
    ld hl, wUhHi
    add hl, bc
    ld a, [hl]
    sub 1
    ld [hl], a
    pop hl
    jr nc, .n
""")


def wpn(t, n):
    t = cut(t, n, "    ; OBJ palettes: 0 = ink", "; ---- game-frame update", "    ret\n\n")
    t = cut(t, n, "; ---- VBlank: tile upload + OAM", None)
    return t


def combat(t, n):
    # cpc/game/cheats.asm god mode: no damage at all (A8 take_damage)
    t = sub(t, n, "PlayerDamage::\n    ld c, a\n", "PlayerDamage::\n    ld c, a\n    ld a, [wGod]\n    and a\n    ret nz\n")
    # level finished: platform.asm CpcNextLevel (snapshot, load, intermission, HUD)
    start = "IF !DEF(TEST_EXIT) && !DEF(LIVETEST)\n    push af\n    ld a, BANK(ImSnapB)"
    t = cut(t, n, start, "; ---- player shots", "    jp CpcNextLevel\n\n")
    t = cut(t, n, "; VBlank: the staged palettes, then the HUD rows", "; ---- enemy geometry helpers")
    return t


def hud(t, n):
    t = sub(t, n, 'INCLUDE "hudfont.inc"                   ; HudFontTiles, A8Pal\n', "")
    t = cut(t, n, "; LCD off. HUD font into VRAM bank 0", "; ---- per frame", """HudInitB::
    ld hl, wHudRows
    ld b, 4 * HUD_W
    xor a
.clr:
    ld [hl+], a
    dec b
    jr nz, .clr
    ld hl, wHudShadow
    ld b, 4 * HUD_W
.clrs:
    ld [hl+], a
    dec b
    jr nz, .clrs
    ld [wStatusMs], a
    ld [wStatusMs + 1], a
    ld [wHurtMs], a
    ld [wHurtMs + 1], a
    ld [wCpcHud0], a
    ld [wCpcHud1], a
    ld a, $0F
    ld [wHudDirty], a
    ld a, $FF                           ; force the first palette build
    ld [wPalBorder], a
    ld [wPalRoom], a
    jp PaletteUpdate

""")
    # the palettes are Gate Array inks, written at once (video.asm CpcPalette)
    t = cut(t, n, "    ld hl, wPalStage\n    ld a, c", "; A = ms the last game frame took",
            "    ld a, c\n    jp CpcPalette\n\n")
    return t


def frame_ms(t, n, col):
    """FRAME_MS builds: the frame time as three digits from column col of the bottom row, up to 989 ms
    (video.asm CpcFrameMs; the GBC's "ms" label does not fit and its FrameMs stops at 255)."""
    return cut(t, n, "    ld hl, wHudRows + HUD_R17 + COL_ARMOUR - 1", "ENDC\n",
               "    ld hl, wHudRows + HUD_R17 + %s\n    call CpcFrameMs\n" % col)


def cpc_hud_layout(t, n):
    """CPC only (the Spectrum lays out its own, tools/zx_game.py): ammo, health, the face, armour, keys, and
    the key cards in two columns as on the A8 (blue right, yellow left, red right). video.asm StatDelta
    places the cells."""
    t = sub(t, n, "\nMsgShow:\n", "\nMsgShow::\n")     # cpc/game/qsave.asm
    t = sub(t, n, "DEF COL_AMMO     EQU 2 ", "DEF COL_AMMO     EQU 0 ")
    t = sub(t, n, "DEF COL_HEALTH   EQU 7", "DEF COL_HEALTH   EQU 4")
    t = frame_ms(t, n, "COL_ARMOUR + 1")
    t = sub(t, n, "[wHudRows + HUD_R15 + COL_KEYS]", "[wHudRows + HUD_R15 + COL_KEYS + 1]")
    t = sub(t, n, "[wHudRows + HUD_R17 + COL_KEYS]", "[wHudRows + HUD_R17 + COL_KEYS + 1]")
    return t


def cpc_wpn_keys(t, n):
    """CPC only (the Spectrum has its own, tools/zx_game.py): keys 1-5 pick a weapon, in place of the SELECT
    cycle. 1 is the chainsaw if held, and the fist when the chainsaw is already up (Doom's slot 1); 2-5 pistol,
    shotgun, chaingun, rocket launcher. Weapons not held are ignored."""
    return cut(t, n, "    ldh a, [hJoy]\n    and JOY_SELECT\n", ".noSwitch:\n", """    ld a, [wWpnKey]                  ; platform.asm KeyScan
    and a
    jr z, .noSwitch
    ld b, a
    xor a
    ld [wWpnKey], a
    dec b
    jr nz, .slot
    ld a, [wWpnCur]                  ; key 1
    cp 5                             ; the chainsaw (WPN_*)
    ld a, 0
    jr z, .try                       ; saw up: the fist
    ld a, [wHaveWpn]
    and 1 << 5
    ld a, 5
    jr nz, .try
    xor a
    jr .try
.slot:
    ld e, b
    ld d, 0
    ld hl, .keys25 - 1
    add hl, de
    ld a, [hl]
.try:
    ld c, a                          ; C = weapon id
    ld b, a
    inc b
    ld a, $80
.bit:
    rlca
    dec b
    jr nz, .bit                      ; A = 1 << id
    ld hl, wHaveWpn
    and [hl]
    jr z, .noSwitch
    ld a, [wWpnCur]
    cp c
    jr z, .noSwitch
    ld a, c
    ld [wWpnCur], a
    xor a
    ld [wWpnTimer], a
    ld [wWpnAnim], a
    ld [wFlashTimer], a
    jr .noSwitch
.keys25:                             ; keys 2-5
    db 4, 1, 2, 3                    ; pistol, shotgun, chaingun, rocket launcher
""")


CPC_ONLY = {"hud.asm": cpc_hud_layout, "wpn.asm": cpc_wpn_keys}


AY_MUSIC_OUT = """; ---- output (AY) ----------------------------------------------------------------------------------------------

; E = register, A = value. Keeps BC, E.
MusAy:
    ld d, a
    push bc
    di
    call AyWrite
    ei
    pop bc
    ret

; C = channel -> A = 1 << C.
MusBit:
    ld a, c
    and a
    ld a, 1
    ret z
    add a
    bit 0, c
    ret nz
    add a
    ret

; Periods, noise, volumes and the mixer. A voice in noise class turns its channel into noise.
MusOut:
    ld a, $3F                       ; everything off
    ld [wMusTmp], a
    ld c, 0
.ch:
    MIDX wMusCol + 5
    ld a, [hl]
    and $30
    ld b, a                         ; class: 0 tone, $20 noise, $30 silent
    cp $30
    ld a, 0
    jr z, .vol
    MIDX wMusV
    ld a, [hl]
    push af                         ; volume 0..15
    ld a, b
    cp $20
    jr z, .noise
    call MusBit
    cpl
    ld hl, wMusTmp
    and [hl]
    ld [hl], a
    MIDX wMusCol                    ; period low
    ld a, c
    add a
    ld e, a
    ld a, [hl]
    call MusAy
    ld a, c
    cp 2
    jr z, .hi2
    ld a, [wMusCol + 3]
    bit 0, c
    jr z, .hi
    swap a
    jr .hi
.hi2:
    ld a, [wMusCol + 4]
.hi:
    and $0F
    inc e
    call MusAy
    jr .got
.noise:
    call MusBit
    add a
    add a
    add a
    cpl
    ld hl, wMusTmp
    and [hl]
    ld [hl], a
    MIDX wMusCol
    ld a, [hl]
    and $1F
    ld e, 6
    call MusAy
.got:
    pop af
.vol:
    ld e, a                         ; linear level -> AY volume
    ld d, 0
    ld hl, MusVolTab
    add hl, de
    ld a, c
    add 8
    ld e, a
    ld a, [hl]
    call MusAy
    inc c
    ld a, c
    cp 3
    jr nz, .ch
    ld a, [wMusTmp]
    ld e, 7
    call MusAy
    xor a
    ld [wMusTrig], a
    ld [wMusTrig + 1], a
    ld [wMusTrig + 2], a
    ret

"""


def music(t, n):
    t = sub(t, n, "IF !DEF(TEST_EXIT) && !DEF(LIVETEST)", "IF DEF(DISK) || DEF(SNAMENU)")
    t = cut(t, n, 'SECTION "musring"', 'SECTION "musvars"', 'DEF wMusRing EQUS "wMap"          ; 4 KB, aligned; free in the menu\n\n')
    t = sub(t, n, 'SECTION "musvars", WRAMX, BANK[1]', 'SECTION "musvars", ROMX, BANK[13]')
    t = sub(t, n, 'SECTION "music", ROMX\n', 'SECTION "music", ROMX, BANK[13]\n')
    t = sub(t, n, "    call SndInit\n    call MusSilence\n",
            "    di\n    call SndInit\n    ei\n    ld a, 1\n    ld [wMusOn], a\n    call MusSilence\n")
    t = cut(t, n, "MusStopB::", "; Ring write position", """MusStopB::
    xor a
    ld [wMusEn], a
    call MusSilence
    xor a
    ld [wMusOn], a
    ret
MusSilence:
    ld e, 8
.v:
    xor a
    call MusAy
    inc e
    ld a, e
    cp 11
    jr nz, .v
    ret

""")
    t = cut(t, n, "; ---- output ---", "; ---- stream ---", AY_MUSIC_OUT)
    t = sub(t, n, "    ld a, [hl+]\n    push af\n    ld a, l\n    ld [wMusFetch], a",
            "    call MusPeek                    ; the stream is in another page\n    inc hl\n    push af\n    ld a, l\n    ld [wMusFetch], a")
    return t


# gbc/ai.asm after the pin: a rocket explodes as a barrel does (chains barrels after BARREL_CHAIN_MS, never
# waits for the explosion in view) and blasts hurt the player.
BLAST = [
    ("""    ret z                           ; gone
    call RktDead
    jr c, .tdone                    ; pending
    jr .tick
""", """    ret z                           ; gone
    jr .tick
"""),
    ("""    PRPTR wPrFl
    ld a, [hl]
    and RKT_F_PEND
    jr z, .life
    ld a, [wFxMs]
    ld b, a
    ld a, [wFxMs + 1]
    or b
    jr nz, .life
    jp RktExplode                   ; the explosion in view is over
.life:
""", """"""),
    ("""; A8 rkt_explode: a fireball clears; with an explosion already showing the rocket waits (PEND);
; else the blast is placed at the rocket, splashes, shows for EXPLODE_MS and the rocket is gone.
RktExplode:
    PRPTR wPrFl
    ld a, [hl]
    and RKT_F_FIREBALL
    jp nz, RktClear
    ld a, [wFxMs]
    ld b, a
    ld a, [wFxMs + 1]
    or b
    jr z, .go
    PRPTR wPrFl
    ld a, [hl]
    or RKT_F_PEND
    ld [hl], a
    ret
.go:
    call RktPlace
    call RktSplash
    call StartExplosion
    ld a, SND_RXPLOD                ; A8 gex_go
    call PlaySound
    jp RktClear

""", """; A8 rkt_explode: a fireball clears; a rocket is gone and explodes as a barrel does.
RktExplode:
    PRPTR wPrFl
    ld a, [hl]
    and RKT_F_FIREBALL
    jp nz, RktClear
    call RktPlace
    call RktClear
    jp Blast

"""),
    ("""; RKT_DMG_BASE + rnd(32).
RktSplash:
    ld a, [wEnN]
    and a
    ret z
""", """; RKT_DMG_BASE + rnd(32). Then the player: 6 a cell inside RKT_RAD (A8 RKT_PL_STEP).
RktSplash:
    ld a, [wEnN]
    and a
    jr z, .player
"""),
    ("""    call AiDamageEnemyBlast
.n:
    ld hl, wObjI
    inc [hl]
    ld a, [wEnN]
    cp [hl]
    jr nz, .l
    ret
""", """    call AiDamageEnemyBlast
.n:
    ld hl, wObjI
    inc [hl]
    ld a, [wEnN]
    cp [hl]
    jr nz, .l
.player:
    ld a, [wBlastRoom]
    ld b, a
    ld a, [wRoom]
    cp b
    ret nz
    ld a, [wCamX + 1]
    ld b, a
    ld a, [wCamY + 1]
    sub EYE_HEIGHT
    ld c, a
    ld a, [wCamZ + 1]
    ld d, a
    call RktCheb3
    ld b, a
    ld a, RKT_RAD
    sub b
    ret c
    ret z
    add a
    ld b, a
    add a
    add b                           ; x 6
    jp PlayerDamage
"""),
    ("""    pop bc
    push bc
    call RktPlace
    call RktClear
    call RktSplash
    pop bc
    ld a, c
    jp BarrelExplode
""", """    pop bc
    jp RktExplode
"""),
    ("""    call BarrelPlace
    call RktSplash
""", """    call BarrelPlace
; A8 blast: at wBlast in wBlastRoom. Rockets and barrels.
Blast:
    call RktSplash
"""),
    ("""    jr z, .stop
    PRPTR wPrFl
    ld a, [hl]
    and RKT_F_PEND
    jr nz, .stop
    and a
    ret
.stop:
""", """    jr z, .stop
    and a
    ret
.stop:
"""),
]


def ai(t, n):
    for old, new in BLAST:
        t = sub(t, n, old, new)
    # melee damage: the saw bite flag overwrote the roll before it was saved (fixed in gbc/ after the pin)
    t = sub(t, n, "    ld a, 1\n    ldh [hSawBite], a\n    push af\n", "    push af\n    ld a, 1\n    ldh [hSawBite], a\n")
    # The two per-frame enemy loops: find the next enemy of the player's room with CPIR instead of
    # computing each slot's addresses in turn. Same enemies, same order, wObjI ends at wEnN.
    head = ".lp:\n    ENPTR wEnState\n    ld a, [hl]\n    cp EN_GONE\n    jr z, .next\n"
    t = sub(t, n, head + "    ld b, a\n",
            ".lp:\n    call EnNextHere\n    jp nz, .done\n" + head[len(".lp:\n"):] + "    ld b, a\n")
    t = sub(t, n, ".next:\n    ld hl, wObjI\n    inc [hl]\n    ld a, [wEnN]\n    cp [hl]\n    jr nz, .lp\n.done:\n",
            ".next:\n    ld a, [wObjI]\n    inc a\n    jp .lp\n.done:\n")
    t = sub(t, n, head + "    cp EN_DEAD\n",
            ".lp:\n    call EnNextHere\n    ret nz\n" + head[len(".lp:\n"):] + "    cp EN_DEAD\n")
    t = sub(t, n, ".next:\n    ld hl, wObjI\n    inc [hl]\n    ld a, [wEnN]\n    cp [hl]\n    jp nz, .lp\n    ret\n\n.stand:\n",
            ".next:\n    ld a, [wObjI]\n    inc a\n    jp .lp\n\n.stand:\n")
    return sub(t, n, "; A8 eu_idle.\n", """; A = first slot to test. Z: wObjI = the next enemy from there that is in the player's room. NZ: there
; is none, wObjI = wEnN. Clobbers A, BC, DE, HL.
EnNextHere:
    ld e, a
    ld d, 0
    ld a, [wEnN]
    sub e
    jr z, .none
    jr c, .none
    ld c, a
    ld b, 0
    ld hl, wEnRoom
    add hl, de
    ld a, [wRoom]
    db $ED, $B1                     ; cpir
    jr nz, .none
    dec hl
    ld a, l
    sub LOW(wEnRoom)
    ld [wObjI], a
    cp a                            ; Z
    ret
.none:
    ld a, [wEnN]
    ld [wObjI], a
    or 1                            ; NZ
    ret

; A8 eu_idle.
""")


PATCHES = {"ai.asm": ai, "hw.inc": hw, "vars.asm": vars_, "objects.asm": objects, "world.asm": world, "wpn.asm": wpn, "combat.asm": combat,
           "hud.asm": hud, "music.asm": music, "level.asm": level}
