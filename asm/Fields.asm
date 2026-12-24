; Fields - groups of bits in a word.
;
; This is module 17 of Panos 1.40. The library of Acorn's Modula-2 has a module with this name, which
; is written in Modula-2 and has more procedures.

        MODULE  Fields

        EXPORTC _Fields
        EXPORTC Extract
        EXPORTC Insert
        IMPORTC Exceptions_RAISE = 'Exceptions'.'RAISE'
        IMPORTC SYSTEM_M2HANDLER = 'SYSTEM'.'M2HANDLER'

        AREADEF code_frame, [CODE, READ, PIC], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE

        AREA    data_frame
        EXPORT  data
data
        DEFSB   data
        DCD     0

        AREA    code_frame

;------------------------------------------------------------------------------
; PROCEDURE Extract (v : WORD; low, high : CARDINAL) : CARDINAL;
; Gets the bits from low to high.
; Acorn: 0324C
E_value EQU     12
E_low   EQU     16
E_high  EQU     20

Extract
        ENTER   [], 0
        MOVD    E_low(FP), R3
        MOVD    E_high(FP), R0
        CMPD    =32, R3
        BLO     ExtractBad
        CMPD    =31, R0
        BLO     ExtractBad
        ADDQD   =1, R0
        CMPD    R3, R0
        BLS     ExtractGood             ; low may be high + 1, for no bits
ExtractBad
        ADDR    @32, TOS                ; the text's length
        ADDR    ExtractText, TOS
        CXP     Exceptions_RAISE
ExtractGood
        SUBD    R3, R0
        CMPQD   =0, R0
        BEQ     ExtractDone             ; no bits: 0
        MOVD    R0, R2                  ; how many
        MOVD    E_value(FP), R0
        CMPB    R2, =32
        BEQ     ExtractDone             ; all of them
        NEGD    R3, R1
        LSHD    R1, R0
        MOVQD   =-1, R1
        LSHD    R2, R1
        BICD    R1, R0
ExtractDone
        EXIT    []
        RXP     12
ExtractText
        DCB     'Invalid bounds to Fields.Extract', 0
        DCB     0, 0, 0

;------------------------------------------------------------------------------
; PROCEDURE Insert (VAR v : WORD; low, high : CARDINAL; field : CARDINAL);
; Changes the bits from low to high.
; Acorn: 032B8
I_value EQU     12
I_low   EQU     16
I_high  EQU     20
I_field EQU     24

Insert
        ENTER   [], 0
        MOVD    I_low(FP), R3
        MOVD    I_high(FP), R0
        CMPD    =32, R3
        BLO     InsertBad
        CMPD    =31, R0
        BLO     InsertBad
        ADDQD   =1, R0
        CMPD    R3, R0
        BLS     InsertGood
InsertBad
        ADDR    @31, TOS                ; the text's length
        ADDR    InsertText, TOS
        CXP     Exceptions_RAISE
InsertGood
        SUBD    R3, R0
        CMPQD   =0, R0
        BEQ     InsertDone              ; no bits: nothing to do
        MOVD    I_field(FP), R2
        CMPB    R0, =32
        BEQ     InsertAll
        MOVQD   =-1, R1
        LSHD    R0, R1                  ; R1 has the bits that the field can't have
        COMD    R1, R0
        LSHD    R3, R0                  ; R0 has those that change
        MOVD    0(I_value(FP)), R2
        BICD    R0, R2
        MOVD    I_field(FP), R0
        BICD    R1, R0
        LSHD    R3, R0
        ORD     R0, R2
InsertAll
        MOVD    R2, 0(I_value(FP))
InsertDone
        EXIT    []
        RXP     16

;------------------------------------------------------------------------------
; The module's start. Acorn: 03310
_Fields
        RXP     0

; For a signal in this module
        HANDLER
        CXP     SYSTEM_M2HANDLER

InsertText
        DCB     'Invalid bounds to Fields.Insert', 0

        END
