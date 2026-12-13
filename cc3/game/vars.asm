; Variables. Names are the CPC / GBC build's (tools/cc3_diff.py compares by name); words are big-endian.
; The direct page first: lwasm picks direct addressing for everything below $0100.
 SECTION "dpvars", dp
hFrame  rmb 1                       ; 60 Hz counter (VBORD interrupt)
hVBlank rmb 1
hJoy    rmb 1
hLastFrame rmb 1
hSign   rmb 1
hT0     rmb 1
hT1     rmb 1
hT2     rmb 1
hT3     rmb 1
hR      rmb 1                       ; ProjectMul: 8-bit reciprocal
hRnd    rmb 1
zShJ    rmb 2                       ; ProjectMul: entry into its shift ladder
zMv     rmb 2
wBank   rmb 1                       ; blocks mapped at W2

wCamX   rmb 2
wCamY   rmb 2
wCamZ   rmb 2
wYaw    rmb 1
wSin    rmb 1                       ; signed, then its absolute value
wSinA   rmb 1
wCos    rmb 1
wCosA   rmb 1

; renderer
zCam    rmb 2
zCount  rmb 1
wColN   rmb 1
zN      rmb 2
zD      rmb 2
zT      rmb 1                       ; Lerp: fraction, its sign
zTs     rmb 1
zBnd    rmb 2
zGuard  rmb 1
zVa     rmb 2
zVb     rmb 2
zOc     rmb 1
wPts    rmb 8                       ; x0 y0 x1 y1
zX0     rmb 1                       ; DrawLine: fat x0, y0, x1, y1
zY0     rmb 1
zX1     rmb 1
zY1     rmb 1
zLM     rmb 1                       ; major, minor, count, mask
zLm     rmb 1
zLn     rmb 1
zMask   rmb 1
zAbsL   rmb 1

; the entity being drawn
wEntOX  rmb 2
wEntOY  rmb 2
wEntOZ  rmb 2
wEntYaw rmb 1
wEntVP  rmb 2
wEntEP  rmb 2
wEntNUX rmb 1
wEntNUZ rmb 1
wEntNC  rmb 1
wEntNV  rmb 1
wEntNE  rmb 1
wEntShift rmb 1
wEntRadius rmb 1
wEntX0  rmb 2
wEntY0  rmb 2
wEntZ0  rmb 2
wEntX   rmb 2
wEntZ   rmb 2
wEntAX  rmb 2
wEntAZ  rmb 2
wEntSin rmb 1
wEntSinA rmb 1
wEntCos rmb 1
wEntCosA rmb 1
wEntLX  rmb 1
wEntLZ  rmb 1
wEntDrawn rmb 1
wEdgeN  rmb 1
wEdgePtr rmb 2

; indices are words with a zero high byte (z*, for ldx / ldu); the w* name is the low byte
zRoom   rmb 1
wRoom   rmb 1
zObjI   rmb 1
wObjI   rmb 1
zAiI    rmb 1
wAiI    rmb 1

; collision
wColX   rmb 1
wColZ   rmb 1
wBoxX   rmb 1
wBoxY   rmb 1
wBoxZ   rmb 1
wBoxSX  rmb 1
wBoxSY  rmb 1
wBoxSZ  rmb 1
wJk     rmb 1
wJf     rmb 1
wJmask  rmb 1
wVal    rmb 1
wFound  rmb 1
wFloorTmp rmb 1
wTmpY   rmb 1
wRun    rmb 1
wFrac   rmb 1
wSlYv   rmb 1
wFbProbe rmb 1
wTa     rmb 2
wTb     rmb 2
wTc     rmb 2
wTx     rmb 2
wTy     rmb 2
wDx     rmb 2
wDz     rmb 2
zS0     rmb 2                       ; scratch words of the game code (one routine at a time)
zS1     rmb 2
zS2     rmb 2
zS3     rmb 2
wMoveDt rmb 1
wDtMs   rmb 1

; A8 line_* segment test (ai.asm LineSolids): the AI's inner loop
wLnA    rmb 3
wLnB    rmb 3
wLBox   rmb 6
wLnM    rmb 3
wLnOc0  rmb 1
wLnOc1  rmb 1
wLnBit  rmb 1
wLnFace rmb 1
wLnPlane rmb 1
wLnT    rmb 1
wLnBest rmb 1
wLdSign rmb 1
wLnT0   rmb 1
wLnT1   rmb 1
wLnD    rmb 1
wLnPx   rmb 1

; interrupts
wSndCnt rmb 1
wSndDiv rmb 1
wSndAmp rmb 1
wSndDac rmb 1
wSndRng rmb 2
wJoyN   rmb 1                       ; 4 x the joystick compares to do (platform.asm JoyCmp)

 SECTION "ramvars", ram
; ---- $0100: stack, then the rest -------------------------------------------------------------------
        rmb 512
wStackTop equ *
 org (*+255)&$FF00
wVerts  rmb 256                     ; 16 records of 16 bytes
wCols   rmb 256                     ; 16 of 16: X, Z, SX, shift entry (words), reciprocal, front
wUniq   rmb 64                      ; X uniques at +0, Z uniques at +32: cos part, sin part
wSceneNUX rmb 1                     ; room mesh header (the rest stays in the level blocks)
wSceneNUZ rmb 1
wSceneNC rmb 1
wSceneNV rmb 1
wSceneNE rmb 1
wScenePtr rmb 2
wFieldPtr rmb 2*NUM_FIELDS
wMap    rmb 3936                    ; map payload (the writable copy)
wMapEnd equ *

wLevel  rmb 1
wMapHdr rmb 23

wRoomCache equ *                    ; tools/gbc_world.py room_record
wRcX    rmb 4
wRcY    rmb 4
wRcZ    rmb 4
wRcSX   rmb 4
wRcSY   rmb 4
wRcSZ   rmb 4
wRcJ    rmb 12
wCrN    rmb 1
wCrX    rmb 8
wCrY    rmb 8
wCrZ    rmb 8
wCrSX   rmb 8
wCrSY   rmb 8
wCrSZ   rmb 8
wPlN    rmb 1
wPlX    rmb 8
wPlY    rmb 8
wPlZ    rmb 8
wPlSX   rmb 8
wPlSZ   rmb 8
wSlN    rmb 1
wSlX    rmb 4
wSlY    rmb 4
wSlZ    rmb 4
wSlSX   rmb 4
wSlSY   rmb 4
wSlSZ   rmb 4
wSlAxis rmb 4
wSlDir  rmb 4
wDrN    rmb 1
wDrIdx  rmb 8
wDrX    rmb 8
wDrY    rmb 8
wDrZ    rmb 8
wDrSX   rmb 8
wDrSZ   rmb 8
wDrFace rmb 8
wDrOther rmb 8
wRoomCacheEnd equ *

wSlI    rmb 1
wFloorY rmb 1
wFloorYL rmb 1
wFloorSlope rmb 1
wFalling rmb 1
wFallVL rmb 1
wFallVH rmb 1
wFallAcc rmb 1
wFallY0 rmb 1
wAcc    rmb 1
wLedgeI rmb 1
wLedgeSaveY rmb 1
wWishX  rmb 2
wWishZ  rmb 2
wSaveX  rmb 2
wF1     rmb 1
wF2     rmb 1
wHaveKeys rmb 1
wDoorBlk rmb 1
wDoorI  rmb 1
wTdwSave rmb 4
wCrackMs rmb 2
wCrackFlags rmb 1
wCrackX rmb 2                       ; whole X, Z (by axis)
wCrackXL rmb 2
wCrackY rmb 1
wCrackFace rmb 1
wCrackRoom rmb 1
wCrackAx rmb 1
wCrackCrate rmb 1

wObjN   rmb 1
wObjPtr rmb 2
wTmpMesh rmb 2
wTmpKind rmb 1
wTmpAux rmb 1
wTmpFrame rmb 1
wItemSpin rmb 2
wCirCX  rmb 2
wCirCY  rmb 2
wCirR   rmb 1
wCirA   rmb 1
wCirB   rmb 1
wCirD   rmb 2
wThTaken rmb 32
wEnN    rmb 1
wEnX    rmb 24
wEnY    rmb 24
wEnZ    rmb 24
wEnType rmb 24
wEnRoom rmb 24
wEnRot  rmb 24
wEnState rmb 24
wEnFrame rmb 24
wEnHp   rmb 24
wEnXL   rmb 24
wEnZL   rmb 24
wEnTimer rmb 24
wEnTimerH rmb 24
wEnStep rmb 24
wEnStepH rmb 24
wEnPainI rmb 24
wEnDir  rmb 24
wEnAtk  rmb 24
wKbDp   rmb 24
wKbAny  rmb 1
wKbAcc  rmb 2
wDmgMode rmb 1
wDmgSX  rmb 1
wDmgSZ  rmb 1
wAnimAcc rmb 2
wDoomAnimPh rmb 1
wGunshotWake rmb 1
wEnSfxOld rmb 1
wEnNewFrame rmb 1
wAiTurn rmb 1
wDodgeDx rmb 1
wDodgeDz rmb 1
wDodgeI rmb 1
wAiProbe rmb 1
wPreX   rmb 1
wPreZ   rmb 1
wLnCam  rmb 4
wLnI    rmb 1
wLnH0   rmb 1
wLnH1   rmb 1
wLnRel0 rmb 1
wLnRel1 rmb 1
wOrgX   rmb 2
wOrgY   rmb 2
wOrgZ   rmb 2
wRkAcc  rmb 2
wRkNew  rmb 2
wRkOld  rmb 2
wZcSg   rmb 3
wZcAd   rmb 3
wEmuzMs rmb 1
wEmuzLod rmb 1
wEmuzCol rmb 1
wEmuzY  rmb 1
wEmuzWB rmb 1
wEmuzH  rmb 1
wEmuzOX rmb 1
wEmuzOY rmb 1

wHP     rmb 1
wArmor  rmb 1
wKills  rmb 1
wStItems rmb 1
wStMs   rmb 2
wStSec  rmb 2
wStSecrets rmb 1
wHaveWpn rmb 1
wWpnCur rmb 1
wAmmoNone rmb 1
wAmmoBul rmb 1
wAmmoShl rmb 1
wAmmoRkt rmb 1
wWpnTimer rmb 1
wWpnAnim rmb 1
wWpnAnimLen rmb 1
wFlashTimer rmb 1
wFlashSel rmb 1
wWpnSelPrev rmb 1
wWpnKey rmb 1                       ; number key held (0 none), as of the last frame
wWpnKeyWas rmb 1
wBobPhase rmb 1
wFireEvent rmb 1
wBodyFrame rmb 1
wFlashFrame rmb 1
wVbSince rmb 1
wBobX   rmb 1
wBobY   rmb 1
wKick   rmb 1
wWpnDy  rmb 1
wSawFlip rmb 1
wDec    rmb 3
wHudRows rmb 80
wMsgTmp rmb 32
wStatusMs rmb 2
wHurtMs rmb 2
wPalRoom rmb 1
wPalBorder rmb 1
wPalArm rmb 1                       ; armour kind in the palette
wPkN    rmb 1
wPkI    rmb 1
wPkIdx  rmb 1
wPkType rmb 1
wEx     rmb 1                       ; wEx / wExL and wEz / wEzL are 8.8 words
wExL    rmb 1
wEz     rmb 1
wEzL    rmb 1
wDist   rmb 2
wAng    rmb 1
wAngSw  rmb 1
wDmg    rmb 1
wShRange rmb 1
wShMin  rmb 1
wShMask rmb 1
wShSplash rmb 1
wShDmg  rmb 1
wBestF  rmb 2
wBestI  rmb 1
wTgtI   rmb 1
wTgtX   rmb 1
wTgtZ   rmb 1
wParam  rmb 2
wMvX    rmb 2
wMvZ    rmb 2
wNx     rmb 1                       ; as wEx
wNxL    rmb 1
wNz     rmb 1
wNzL    rmb 1
wDeadMs rmb 2
wHavePack rmb 1
wArmorKind rmb 1
wPuKind rmb 1
wPuMs   rmb 2
wDhChg  rmb 1
wPickupMs rmb 2
wApTy   rmb 1
wApCap  rmb 1
wApForce rmb 1
wPkX    rmb 1
wPkY    rmb 1
wPkZ    rmb 1
wLvTag  rmb 1
wLvCnt  rmb 1
wLvN    rmb 1
wLvI    rmb 1
wLvEnd  rmb 1
wLvMask rmb 1
wLvPur  rmb 1
wTrigInside rmb 1
wTrigSeen rmb 1
wKeyUseWas rmb 1
wTrigHurtMs rmb 2
wUhTag  rmb 4
wUhLo   rmb 4
wUhHi   rmb 4
wUhHide rmb 1
wNextLevelReq rmb 1
wElevY  rmb 8
wElevTgt rmb 8
wElevAcc rmb 16                     ; words
wElThr  rmb 2
wOnElev rmb 1
wPrevElev rmb 1
hElevMov rmb 1
wCullEdges rmb 24
wScanLim rmb 2
wScanAim rmb 1
wScanPel rmb 1
wScanCnt rmb 1
wScanBest rmb 1
wScanBestZ rmb 1
wShF    rmb 2
wShL    rmb 2
wShLSign rmb 1
wTgt    rmb 3
wTgtR   rmb 1
wScanId rmb 1
wBlast  rmb 3
wBlastRoom rmb 1
wFxMs   rmb 2
wBarrelCh rmb 2
wBarrelPend rmb 4
wPrOn   rmb 4
wPrFl   rmb 4
wPrOwn  rmb 4
wPrXL   rmb 4
wPrX    rmb 4
wPrYL   rmb 4
wPrY    rmb 4
wPrZL   rmb 4
wPrZ    rmb 4
wPrVXL  rmb 4
wPrVXH  rmb 4
wPrVYL  rmb 4
wPrVYH  rmb 4
wPrVZL  rmb 4
wPrVZH  rmb 4
wPrLifeL rmb 4
wPrLifeH rmb 4
wPrAcc  rmb 4
wAiT    rmb 1
wAiK    rmb 1
wAiN    rmb 1
wAiTry  rmb 5
wAiO    rmb 4
wCellFy rmb 1
wRawDt  rmb 1
wFxNew  rmb 1
wFxVx   rmb FX_N
wFxVy   rmb FX_N
wFxOrg  rmb 6                       ; three 8.8 words x, y, z
wBlastFr rmb 3
wFxA    rmb 2
wSplatMs rmb 1
wSplatFresh rmb 1
wSplatOrg rmb 6
wSplatJx rmb 1
wSplatJy rmb 1
wSplatCol rmb 1
wStampCol rmb 1
wStampY rmb 1
wStampPlane rmb 1
wStampWB rmb 1
wStampH rmb 1
wLnMode rmb 1
wLnNear rmb 1
wSgHit  rmb 1
wSgAbs  rmb 1

; hold times (order fixed: forward, back, turn right, turn left, strafe right, strafe left)
wAccF   rmb 1
wAccB   rmb 1
wAccTR  rmb 1
wAccTL  rmb 1
wAccSR  rmb 1
wAccSL  rmb 1
wHoldF  rmb 1
wHoldB  rmb 1
wHoldTR rmb 1
wHoldTL rmb 1
wHoldSR rmb 1
wHoldSL rmb 1
wPadLive rmb 1
wPadLatch rmb 1
wTurnFrac rmb 1
wAiOldY rmb 1
wAiFloorY rmb 1

wDifficulty rmb 1
wEffectsVol rmb 1
wGameDone rmb 1
