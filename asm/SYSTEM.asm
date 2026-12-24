; SYSTEM - what the compiler expects to find in every program, and how signals and traps in a module are
; passed on.
;
; This is module 56 of Panos 1.40. It is nearly the same as the SYSTEM of Acorn's Modula-2 library, which
; survives as source (System, on a disc of the Modula-2 system). The names are from there.

        MODULE  SYSTEM

        EXPORTC _SYSTEM
        EXPORTC TRANSFER
        EXPORTC NEWPROCESS
        EXPORTC GFT
        EXPORTC GFTL
        EXPORTC GFTUPB
        EXPORTC GOTO
        EXPORTC SAVEREGS
        EXPORTC RESTREGS
        EXPORTC EXIT
        EXPORTC M2HANDLER
        EXPORTC M2TRAP
        EXPORTC INIT
        IMPORTC Exceptions_RAISEC = 'Exceptions'.'RAISEC'
        IMPORTC Handler_PanosHandler = 'Handler'.'PanosHandler'
        IMPORT  MOD2_GFTUPB             ; these three are in MOD2_DATA
        IMPORT  MOD2_GFT
        IMPORT  MOD2_GFTL

NIL     EQU     #x80000000

        AREADEF code_frame, [CODE, READ], DOUBLE
        AREADEF data_frame, [DATA], DOUBLE
        AREADEF end_frame, [DATA], DOUBLE

; This is the last module, so this label is after all of Panos.
; Area 3, end_frame, at Acorn: 1E990
        AREA    end_frame
        EXPORT  EndOfPanos
EndOfPanos

        AREA    data_frame
        EXPORT  data
data
        DEFSB   data
        DCD     0
        DCD     0
        DCD     NIL
Current EQU     12                      ; the process that runs
        DCD     0
Initial EQU     16                      ; where the first process is kept when it doesn't run
        DCD     0
Base    EQU     20                      ; the frame of what called the start
        DCD     0
First   EQU     24                      ; the first process
        DCD     0
Trap    EQU     28                      ; who deals with a trap
        CDESC   Exceptions_RAISEC
Signal  EQU     32                      ; and with a signal
        CDESC   Handler_PanosHandler
        DCD     0

        AREA    code_frame

; A process is known by the last word of its stack. When it doesn't run, that has its FP.
SavedFP EQU     0

; What NEWPROCESS puts on a new stack, for TRANSFER to return to
UserProc EQU    -4
SavedMOD EQU    -16
SavedPC EQU     -20
CallerFP EQU    -24

;------------------------------------------------------------------------------
; PROCEDURE NEWPROCESS (P : PROC; A : ADDRESS; n : CARDINAL; VAR new : PROCESS);
; Acorn: 18E90
N_proc  EQU     12
N_store EQU     16
N_size  EQU     20
N_new   EQU     24

NEWPROCESS
        ENTER   [], 0
        MOVD    N_store(FP), R0
        ADDD    N_size(FP), R0
        ADDQD   =-4, R0                 ; the last word of its stack
        MOVD    R0, 0(N_new(FP))
        ADDR    StartProcess, SavedPC(R0)
        MOVD    N_proc(FP), UserProc(R0)
        MOVQD   =0, CallerFP(R0)
        SPRD    MOD, SavedMOD(R0)
        ADDR    CallerFP(R0), SavedFP(R0)
        EXIT    []
        RXP     16

;------------------------------------------------------------------------------
; PROCEDURE TRANSFER (VAR source, destination : PROCESS);
; Acorn: 18EB5
T_from  EQU     12
T_to    EQU     16

TRANSFER
        ENTER   [R4, R5, R6, R7], 0
        SPRD    FP, SavedFP(Current(SB))
        MOVD    0(T_to(FP)), R0
        MOVD    Current(SB), 0(T_from(FP))
        MOVD    R0, Current(SB)
        LPRD    FP, SavedFP(Current(SB))
        ADDR    -16(FP), R0             ; the four registers are below its frame
        LPRD    SP, R0
        EXIT    [R4, R5, R6, R7]
        RXP     8

; A new process begins here. Its procedure is on top of the stack. The program ends if it returns.
; Acorn: 18ED5
StartProcess
        CXPD    0(SP)
        SPRD    MOD, TOS
        CXP     EXIT

;------------------------------------------------------------------------------
; Where the tables of the modules' global data are, for the debugger. They are empty in Panos, and
; nothing calls these.
; Acorn: 18EDC, 18EE2, 18EE8
GFT
        ADDR    MOD2_GFT, R0
        RXP     0
GFTL
        ADDR    MOD2_GFTL, R0
        RXP     0
GFTUPB
        MOVD    MOD2_GFTUPB, R0
        RXP     0

;------------------------------------------------------------------------------
; For a module Goto. The address of what it kept is above the return address: the registers, a frame,
; and where to go on.
; Acorn: 18EEE
GOTO
        LPRD    SP, 8(SP)
        ADDR    16(SP), R0
        LPRD    FP, R0
        EXIT    [R4, R5, R6, R7]
        RXP     4

; The same for one that keeps registers R4 to R7 at an address.
; Acorn: 18EFA
SAVEREGS
        ENTER   [], 0
        MOVD    12(FP), R0
        MOVD    R4, 0(R0)
        MOVD    R5, 4(R0)
        MOVD    R6, 8(R0)
        MOVD    R7, 12(R0)
        EXIT    []
        RXP     4

; Acorn: 18F10
RESTREGS
        ENTER   [], 0
        MOVD    12(FP), R0
        MOVD    0(R0), R4
        MOVD    4(R0), R5
        MOVD    8(R0), R6
        MOVD    12(R0), R7
        EXIT    []
        RXP     4

;------------------------------------------------------------------------------
; PROCEDURE EXIT;
; Leaves Panos. This doesn't return.
; Acorn: 18F26
EXIT
        ENTER   [], 0
        MOVQD   =0, TOS
        SVC
        DCB     17                      ; the end of the program, for Pandora

;------------------------------------------------------------------------------
; A module's code calls this for a trap in it, with the trap's code at 12(FP) and the PC of the fault at
; 16(FP). It goes on in RAISEC as if the place of the fault had called that.
; Acorn: 18F2D
M2TRAP
        ENTER   [], 0
        MOVD    16(FP), 4(FP)
        LPRD    FP, 0(FP)
        MOVZWD  Trap(SB), R0            ; the module of RAISEC
        MOVZWD  Trap+2(SB), R1          ; and its place in there
        MOVD    R0, 0(SP)
        ADDD    8(R0), R1               ; the start of the module's code
        MOVD    R1, TOS
        RXP     0

;------------------------------------------------------------------------------
; The same for a signal in a module.
; Acorn: 18F49
M2HANDLER
        MOVZWD  Signal(SB), R0
        MOVZWD  Signal+2(SB), R1
        MOVD    R0, 4(SP)
        ADDD    8(R0), R1
        MOVD    R1, 0(SP)
        RXP     0

;------------------------------------------------------------------------------
; Called when all the modules have started. A program could have one of its own here.
; Acorn: 18F5C
INIT
        RXP     0

;------------------------------------------------------------------------------
; The module's start. It makes a first process, so that TRANSFER has one to leave.
; Acorn: 18F5E
_SYSTEM
        ENTER   [], 0
        MOVD    0(FP), Base(SB)
        MOVQD   =0, 0(FP)               ; the last of the frames, for who follows them
        ADDR    Initial(SB), Current(SB)
        MOVD    Current(SB), First(SB)
        EXIT    []
        RXP     0

        END
