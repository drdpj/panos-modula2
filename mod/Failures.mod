IMPLEMENTATION MODULE Failures;

(* Reports of the failures that stop Panos.
   This is module 12 of Panos 1.40. *)

FROM SYSTEM IMPORT CALLEXTPROC;
FROM Backtrace IMPORT ShowCalls;
FROM Debug IMPORT RawWrch, UseWrch, WriteS;

(* Reports something that should never happen, and leaves Panos. Acorn: 02BD0 *)
PROCEDURE Panic (reason : ARRAY OF CHAR);
BEGIN
    UseWrch (RawWrch);
    WriteS ("*N*N*X07Panic: ");
    WriteS (reason);
    WriteS ("*N");
    ShowCalls (1);
    CALLEXTPROC ("SYSTEM.EXIT")
END Panic;

(* Reports that Panos could not start, and leaves it. Acorn: 02BFD *)
PROCEDURE InitialisationFails (module, cause : ARRAY OF CHAR);
BEGIN
    UseWrch (RawWrch);
    WriteS ("*N*N*X07Panos initialisation fails");
    WriteS ("*NFailing module: ");
    WriteS (module);
    WriteS ("*NCause:          ");
    WriteS (cause);
    WriteS ("*N");
    CALLEXTPROC ("SYSTEM.EXIT")
END InitialisationFails;

END Failures.
