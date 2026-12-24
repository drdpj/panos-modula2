; ModuleTable - where the table of modules is, and what is known about memory.
;
; This is module 15 of Panos 1.40.
; Area 3, code_table, at Acorn: 17BE0

        MODULE  ModuleTable

        EXPORTC _ModuleTable
        EXPORTC Table
        EXPORTC Bounds

NIL             EQU     #x80000000
TableStart      EQU     #x200           ; where the table of modules begins
BoundsStart     EQU     #x380           ; and what the start of Panos leaves about memory

        AREADEF code_frame, [CODE, READ, PIC], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE
        AREADEF code_table, [DATA, READ], DOUBLE

        AREA    data_frame
        EXPORT  data
data
        DEFSB   data
        ADDRESS procs
        ADDRESS data_end
        DCD     NIL
data_end

        AREA    code_frame
codeS

;------------------------------------------------------------------------------
; PROCEDURE Table () : ADDRESS;
; Nothing in Panos 1.40 calls this.
; Acorn: 031B0
Table
        ENTER   [], 0
        ADDR    @TableStart, R0
        EXIT    []
        RXP     0

;------------------------------------------------------------------------------
; PROCEDURE Bounds () : BoundsPointer;
; Acorn: 031BB
Bounds
        ENTER   [], 0
        ADDR    @BoundsStart, R0
        EXIT    []
        RXP     0

;------------------------------------------------------------------------------
; The module's start. Acorn: 031C6
_ModuleTable
        RXP     0
codeE

; What the compiler makes for the debugger: the size of the code and its place
        AREA    code_table
        EXPORT  debug
debug
        DCD     codeE-codeS
        DCD     3
        DCD     12
        ADDRESS codeS
procs
        CDESC   _ModuleTable
        CDESC   Table
        CDESC   Bounds

        END
