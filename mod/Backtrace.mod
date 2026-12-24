IMPLEMENTATION MODULE Backtrace;

(* A list of the procedures on the stack, for a program that fails.
   This is module 14 of Panos 1.40. *)

FROM SYSTEM IMPORT REGISTER;
FROM Debug IMPORT Wrch, WriteC, WriteH, WriteS;
FROM ModuleCheck IMPORT IsModule;
FROM ModuleTable IMPORT Bounds, BoundsPointer, ModulePointer;

CONST
    FP = 9; (* for REGISTER *)

TYPE
    (* What ENTER and CXP leave on the stack. *)
    FramePointer = POINTER TO Frame;
    Frame = RECORD
        Previous : FramePointer;
        ReturnAddress : CARDINAL;
        CallersModule : CARDINAL; (* in the lower half *)
    END;

(* Lists the procedures that are active, without the first few. It follows the frames that ENTER makes. Acorn: 030EC *)
PROCEDURE ShowCalls (skip : CARDINAL);
VAR
    bounds : BoundsPointer;
    frame : FramePointer;
    module : ModulePointer;
    return : CARDINAL;
    lastModule : ModulePointer;
    firstUser : CARDINAL;
    called : BOOLEAN;
BEGIN
    bounds := Bounds ();
    firstUser := bounds^.FirstUserModule;
    frame := FramePointer (REGISTER (FP));
    WHILE (skip # 0) AND (CARDINAL (frame) # 0) DO
        frame := frame^.Previous;
        DEC (skip)
    END;
    called := FALSE;
    WHILE CARDINAL (frame) # 0 DO
        module := ModulePointer (frame^.CallersModule MOD 10000H);
        IF IsModule (module) THEN
        ELSE
            module := lastModule
        END;
        lastModule := module;
        IF NOT called THEN
            WriteS ("executing at MOD: ")
        ELSE
            WriteS ("called  from MOD: ")
        END;
        INC (called);
        WriteH (module);
        IF CARDINAL (module) >= firstUser THEN
            WriteS (" (#");
            WriteC ((CARDINAL (module) - firstUser) DIV 16 + 1);
            Wrch (41)
        END;
        WriteS (" PC: ");
        return := frame^.ReturnAddress;
        WriteH (return);
        WriteS (" (offset ");
        WriteH (return - CARDINAL (module^.ProgramBase));
        WriteS (")*N");
        frame := frame^.Previous
    END
END ShowCalls;

END Backtrace.
