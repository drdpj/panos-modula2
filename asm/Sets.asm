; Sets - sets of more than 32 elements, as arrays of words.
;
; This is module 18 of Panos 1.40.

        MODULE  Sets

        EXPORTC _Sets
        EXPORTC Initialise
        EXPORTC Incl
        EXPORTC Excl
        EXPORTC In
        IMPORTC Exceptions_RAISE = 'Exceptions'.'RAISE'
        IMPORTC SYSTEM_M2HANDLER = 'SYSTEM'.'M2HANDLER'

; FAULT: the text has 23 characters. It ends with a zero, so nothing after it is written.
TextLength      EQU     25

        AREADEF code_frame, [CODE, READ, PIC], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE

        AREA    data_frame
        EXPORT  data
data
        DEFSB   data
        DCD     0
Text    EQU     4                       ; from SB
        DCB     'Large Set element range', 0

        AREA    code_frame

;------------------------------------------------------------------------------
; PROCEDURE Initialise (VAR Set : ARRAY OF BITSET; Full : BOOLEAN);
; Makes a set full or empty.
; Acorn: 03334
N_set   EQU     12
N_words EQU     16
N_full  EQU     20

Initialise
        ENTER   [], 8
        MOVD    N_set(FP), R3
        NEGD    N_full(FP), R1          ; TRUE is 1, so this is all ones or all zeros
        MOVD    N_words(FP), R0
        ADDQD   =-1, R0
        MOVQD   =0, R2
        BR      NextWord
SetWord
        MOVD    R1, R3[R2:D]
        ADDQD   =1, R2
NextWord
        CMPD    R0, R2
        BHS     SetWord
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE Incl (VAR Set : ARRAY OF BITSET; Element : WORD);
; Acorn: 03354
S_set   EQU     12
S_words EQU     16
S_what  EQU     20

Incl
        ENTER   [], 0
        MOVD    S_what(FP), R1
        MOVD    S_words(FP), R0
        LSHD    =5, R0
        CMPD    R1, R0
        BLO     InclGood
        ADDR    @TextLength, TOS
        ADDR    Text(SB), TOS
        CXP     Exceptions_RAISE
InclGood
        SBITD   R1, 0(S_set(FP))
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE Excl (VAR Set : ARRAY OF BITSET; Element : WORD);
; Acorn: 03376
Excl
        ENTER   [], 0
        MOVD    S_what(FP), R1
        MOVD    S_words(FP), R0
        LSHD    =5, R0
        CMPD    R1, R0
        BLO     ExclGood
        ADDR    @TextLength, TOS
        ADDR    Text(SB), TOS
        CXP     Exceptions_RAISE
ExclGood
        CBITD   R1, 0(S_set(FP))
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE In (Element : WORD; Set : ARRAY OF BITSET) : BOOLEAN;
; Acorn: 03398
T_what  EQU     12
T_set   EQU     16
T_words EQU     20

In
        ENTER   [], 0
        MOVD    T_what(FP), R1
        MOVD    T_words(FP), R0
        LSHD    =5, R0
        CMPD    R1, R0
        BLO     InGood
        MOVZBD  =TextLength, TOS
        ADDR    Text(SB), TOS
        CXP     Exceptions_RAISE
InGood
        TBITD   R1, 0(T_set(FP))
        SFSD    R0
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; The module's start. Acorn: 033BC
_Sets
        RXP     0

; For a signal in this module
        HANDLER
        CXP     SYSTEM_M2HANDLER

        END
