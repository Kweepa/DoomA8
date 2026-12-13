; C64 text screens (Credits, Controls, Read This!, Episode 1 Ending).
; MARK_TITLE ($01) prefix -> centered pink heading; ^word^ -> 8px monospace.

!zone menu_text

CREDITS_PAGES	= 3
ENDING_PAGES	= 2

credits1_text
	!scr "Doom is a trademark of id software llc/zenimax",0
	!scr "media inc.",0
	!scr " ",0
	!scr "Unofficial Commodore 64 fan port created by steve",0
	!scr "mccrea in 2026.",0
	!scr " ",0
	!scr "Not affiliated with or endorsed by id software or",0
	!scr "zenimax.",0
	!scr " ",0
	!scr "For non-commercial/fan use only.",0
	!byte 0

credits2_text
	!scr "Doom was created by john carmack, john romero,",0
	!scr "dave taylor, adrian carmack, kevin cloud, sandy",0
	!scr "petersen, jay wilbur, and shawn green, with",0
	!scr "additional support from tom hall, bobby prince,",0
	!scr "paul radek, gregor punchatz, american mcgee and",0
	!scr "donna jackson.",0
	!byte 0

credits3_text
	!scr "Design and technical direction by steve mccrea.",0
	!scr "Title screen by paul docherty.",0
	!scr "Fastloader by krill / plush.",0
	!scr "Music by mandy kane and nordischsound.",0
	!scr " ",0
	!scr "Developed using the acme assembler by marco baye.",0
	!scr "Tested using the vice emulator by andreas boose",0
	!scr "and the vice team.",0
	!scr " ",0
	!scr "Thanks y'all!",0
	!scr " ",0
!source "c64_build_date.asm"
	!byte 0

credits_lo	!byte <credits1_text, <credits2_text, <credits3_text
credits_hi	!byte >credits1_text, >credits2_text, >credits3_text

control_text
	!scr "^W/S.........^ Move",0
	!scr "^A/D.........^ Strafe",0
	!scr "^J/L.........^ Turn",0
	!scr "^Space.......^ Fire",0
	!scr "^12345.......^ Change weapon",0
	!scr "^F5 / F7.....^ Quick save / load",0
	!scr "^Joystick....^ Port 2 (Btn 2 strafes)",0
	!scr " ",0
	!scr "1351 mouse in port 1 (enable in Options):",0
	!scr "turn and shoot; joystick then strafes.",0
	!scr " ",0
	!scr "Walk into doors to open them.",0
	!scr "Walk over items to pick them up.",0
	!scr "Walk into switches to activate them.",0
	!byte 0

; Read This! pages, from readthis.txt (tools/gen_menu_text.py --c64)
!source "readthis_text.asm"

ending1_text
	!scr "Once you beat the big badasses and",0
	!scr "clean out the moon base you're supposed",0
	!scr "to win, aren't you? aren't you? where's",0
	!scr "your fat reward and ticket home? what",0
	!scr "the hell is this? it's not supposed to",0
	!scr "end this way!",0
	!byte 0

ending2_text
	!scr "It stinks like rotten meat, but looks",0
	!scr "like the lost deimos base. seems you're",0
	!scr "stuck on the shores of hell. the only",0
	!scr "way out is through.",0
	!scr " ",0
	!scr "To continue the doom experience, play",0
	!scr "the shores of hell and its amazing",0
	!scr "sequel, inferno!",0
	!byte 0

ending_lo	!byte <ending1_text, <ending2_text
ending_hi	!byte >ending1_text, >ending2_text
