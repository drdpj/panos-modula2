; TKRegisters - a call of Pandora that uses all the registers.
;
; This is module 5 of Panos 1.40. In 0.12 it was the procedure TKCall of the module TKCalls, which was
; written in Modula-2 with TKCALL and REGISTER. The compiler doesn't make this code from that.

        MODULE  TKRegisters

        EXPORTC _TKRegisters
        EXPORTC TKCall
        IMPORTC SYSTEM_M2HANDLER = 'SYSTEM'.'M2HANDLER'

NIL     EQU     #x80000000

        AREADEF code_frame, [CODE, READ, PIC], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE
        AREA    data_frame
        EXPORT  data
        EXPORT  Register
data
        DEFSB   data
        DCD     0
        ADDRESS data_end
        DCD     NIL
        ADDRESS Register                ; the compiler too begins with where each array is
Register
        DCD     0, 0, 0, 0
        DCD     NIL, NIL                ; as if these two were pointers
        DCD     0, 0
data_end

R0_     EQU     Register-data           ; the variable's place from SB, by register
R1_     EQU     R0_+4
R2_     EQU     R0_+8
R3_     EQU     R0_+12
R4_     EQU     R0_+16
R5_     EQU     R0_+20
R6_     EQU     R0_+24
R7_     EQU     R0_+28

        AREA    code_frame

;------------------------------------------------------------------------------
; PROCEDURE TKCall;
; Does the call that Register [0] says, and puts the results in Register. The F
; flag comes back as Register [0]: 0, or -1 for an error.
; Acorn: 00B5C
TKCall
        ENTER   [R4, R5, R6, R7], 0
        MOVD    R0_(SB), R0
        MOVD    R1_(SB), R1
        MOVD    R2_(SB), R2
        MOVD    R3_(SB), R3
        MOVD    R4_(SB), R4
        MOVD    R5_(SB), R5
        MOVD    R6_(SB), R6
        MOVD    R7_(SB), R7
        SVC
        DCB     0                       ; 0: the call's number is in R0
        MOVQD   =0, R0
        BFC     Done
        COMD    R0, R0
Done
        MOVD    R0, R0_(SB)
        MOVD    R1, R1_(SB)
        MOVD    R2, R2_(SB)
        MOVD    R3, R3_(SB)
        MOVD    R4, R4_(SB)
        MOVD    R5, R5_(SB)
        MOVD    R6, R6_(SB)
        MOVD    R7, R7_(SB)
        EXIT    [R4, R5, R6, R7]
        RXP     0

;------------------------------------------------------------------------------
; The module's start. Acorn: 00B9C
_TKRegisters
        RXP     0

; What the compiler puts at the end of a module, for a signal in it
        CXP     SYSTEM_M2HANDLER

        END
