; BBC Master hardware / MOS constants shared by the spikes.

OSFILE		= $ffdd
OSWRCH		= $ffee
OSBYTE		= $fff4
OSASCI		= $ffe3

IRQ1V		= $0204
ROMSEL_CP	= $f4			; MOS RAM copy of ROMSEL
ROMSEL		= $fe30
ACCCON		= $fe34
ACC_D		= $01			; display shadow
ACC_E		= $02			; code in $C000-$DFFF sees shadow
ACC_X		= $04			; CPU $3000-$7FFF = shadow
ACC_Y		= $08			; HAZEL at $C000-$DFFF
ACC_IRR		= $80			; writing 1 raises IRQ

SV_ORB		= $fe40
SV_DDRA		= $fe43
SV_T1CL		= $fe44
SV_IFR		= $fe4d
SV_IER		= $fe4e
SV_ORA_NH	= $fe4f
UV_T1CL		= $fe64
UV_T1CH		= $fe65
UV_T1LL		= $fe66
UV_T1LH		= $fe67
UV_ACR		= $fe6b
UV_IFR		= $fe6d
UV_IER		= $fe6e

CRTC_A		= $fe00
CRTC_D		= $fe01
ULA_CTL		= $fe20
ULA_PAL		= $fe21
