IMPLEMENTATION MODULE Exceptions;

(* What the compiler and the library call when a program goes wrong.
   This is module 3 of Panos 1.40. *)

FROM Backtrace IMPORT ShowCalls;
FROM Debug IMPORT WriteS;
FROM Error IMPORT ErrorCode, Facility;
FROM Program IMPORT Stop;

(* Writes the name of an exception and the list of procedures, and stops the program. Acorn: 00110
   *)
PROCEDURE RAISE (ex : ARRAY OF CHAR);
BEGIN
    WriteS ("RAISE (");
    WriteS (ex);
    WriteS ("):*N");
    ShowCalls (1);
    Stop (ErrorCode (reservedFacility, 0, ex))
END RAISE;

(* The same for one of the standard exceptions. Acorn: 00145 *)
PROCEDURE RAISEC (code : StdException);
BEGIN
    CASE code OF
        CaseIndexOutOfRange :
            RAISE ("CASE index out of range")
    |   AssignmentOutOfRange :
            RAISE ("Assigned value out of range")
    |   ArrayIndexOutOfRange :
            RAISE ("Array index out of range")
    |   ReturnMissing :
            RAISE ("missing RETURN in function")
    |   HaltFault :
            RAISE ("HALT")
    END
END RAISEC;

BEGIN

END Exceptions.
