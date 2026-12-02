; BBC Master 128 hardware and MOS constants for the game build (see spike/bbchw.inc).
!zone bbchw

OSFILE		= $ffdd
OSBYTE		= $fff4
OSWRCH		= $ffee
OSBYTE		= $fff4
OSCLI		= $fff7

IRQ1V		= $0204
BRKV		= $0202
ROMSEL_CP	= $f4			; MOS RAM copy of ROMSEL
ROMSEL		= $fe30
ACCCON		= $fe34
ACC_D		= $01			; display shadow
ACC_X		= $04			; CPU $3000-$7FFF = shadow
ACC_Y		= $08			; HAZEL at $C000-$DFFF
ACC_PLAY	= ACC_D + ACC_Y		; play: show shadow, HAZEL paged, CPU sees main
ACC_DRAW	= ACC_PLAY + ACC_X	; leaves only: CPU writes the shadow buffers

SWR_CODE	= 4			; code bank, paged for the whole of play
SWR_DATA0	= 5			; first data bank (directory at $8000)

SV_ORB		= $fe40			; read: PB4 / PB5 joystick 1 / 2 fire (low = down)
ADC_ST		= $fe18			; Master uPD7002: write = start (ch, bit 3 = 12-bit), read = status (bit 7 = busy)
ADC_HI		= $fe19
JOY_HI		= $c0			; ADC high byte >= : stick left (ch 0) / up (ch 1)
JOY_LO		= $40			; ADC high byte <  : stick right / down
SV_DDRA		= $fe43
SV_IFR		= $fe4d
SV_IER		= $fe4e
SV_ORA_NH	= $fe4f
UV_ORB		= $fe60			; user port: AMX PB0 X dir, PB2 Y dir, PB5-7 buttons L/M/R (low = down)
UV_DDRB		= $fe62
UV_T1CL		= $fe64
UV_T1CH		= $fe65
UV_T1LL		= $fe66
UV_T1LH		= $fe67
UV_ACR		= $fe6b
UV_PCR		= $fe6c
UV_IFR		= $fe6d
UV_IER		= $fe6e

CRTC_A		= $fe00
CRTC_D		= $fe01
ULA_CTL		= $fe20
ULA_PAL		= $fe21
ULA_MODE4	= $88			; 1 MHz CRTC, 40 bytes/row, 2 colours
ULA_MODE5	= $c4			; 1 MHz CRTC, 4 colours
ULA_MODE1	= $d8			; 2 MHz CRTC, 4 colours, 320 px
ULA_MODE2	= $f4			; 2 MHz CRTC, 16 colours, 160 px

; Physical colours (palette writes store colour EOR 7).
BBC_BLACK	= 0
BBC_RED		= 1
BBC_GREEN	= 2
BBC_YELLOW	= 3
BBC_BLUE	= 4
BBC_MAGENTA	= 5
BBC_CYAN	= 6
BBC_WHITE	= 7
