; Blocks - copying and comparing memory with the 32016's instructions for strings.
;
; This is module 30 of Panos 1.40. Its name, and those of its procedures, are ours.

        MODULE  Blocks

        EXPORTC _Blocks
        EXPORTC CopyWordsVar
        EXPORTC CopyBytesVar
        EXPORTC CopyWords
        EXPORTC CopyBytes
        EXPORTC EqualBytes
        EXPORTC EqualTexts

NIL     EQU     #x80000000

; Parameters of those that copy
Count   EQU     12
From    EQU     16
To      EQU     20

; and of EqualTexts
First   EQU     12
Second  EQU     16

        AREADEF code_frame, [CODE, READ, PIC], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE

        AREA    data_frame
        EXPORT  data
data
        DEFSB   data
        DCD     0
        ADDRESS data_end
        DCD     NIL
data_end

        AREA    code_frame

;------------------------------------------------------------------------------
; PROCEDURE CopyWordsVar (Count : CARDINAL; VAR From, To : ADDRESS);
; This and the next one leave From and To after what was copied. Nothing in
; Panos 1.40 calls them.
; Acorn: 0BD88
CopyWordsVar
        ENTER   [], 0
        MOVD    Count(FP), R0
        MOVD    0(From(FP)), R1
        MOVD    0(To(FP)), R2
        MOVSD
        MOVD    R2, 0(To(FP))
        MOVD    R1, 0(From(FP))
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE CopyBytesVar (Count : CARDINAL; VAR From, To : ADDRESS);
; Acorn: 0BDA5
CopyBytesVar
        ENTER   [], 0
        MOVD    Count(FP), R0
        MOVD    0(From(FP)), R1
        MOVD    0(To(FP)), R2
        MOVSB
        MOVD    R2, 0(To(FP))
        MOVD    R1, 0(From(FP))
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE CopyWords (Count : CARDINAL; From, To : ADDRESS);
; Acorn: 0BDC2
CopyWords
        ENTER   [], 0
        MOVD    Count(FP), R0
        MOVD    From(FP), R1
        MOVD    To(FP), R2
        MOVSD
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE CopyBytes (Count : CARDINAL; From, To : ADDRESS);
; Acorn: 0BDD5
CopyBytes
        ENTER   [], 0
        MOVD    Count(FP), R0
        MOVD    From(FP), R1
        MOVD    To(FP), R2
        MOVSB
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE EqualBytes (Count : CARDINAL; First, Second : ADDRESS) : BOOLEAN;
; Nothing in Panos 1.40 calls this.
; Acorn: 0BDE8
EqualBytes
        ENTER   [], 0
        MOVD    12(FP), R0
        MOVD    16(FP), R1
        MOVD    20(FP), R2
        CMPSB
        SEQD    R0
        EXIT    []
        RXP     12

;------------------------------------------------------------------------------
; PROCEDURE EqualTexts (First, Second : ADDRESS) : BOOLEAN;
; Each text begins with a byte that has its length.
; Acorn: 0BDFD
EqualTexts
        ENTER   [], 0
        MOVD    First(FP), R1
        MOVD    Second(FP), R2
        MOVZBD  0(R1), R0
        ADDQD   =1, R0                  ; the length has to be the same too
        CMPSB
        SEQD    R0
        EXIT    []
        RXP     8

;------------------------------------------------------------------------------
; The module's start. Acorn: 0BE15
_Blocks
        RXP     0

        END
