IMPLEMENTATION MODULE Random;

(* This is module 38 of Panos 1.40. *)

FROM SYSTEM IMPORT TSIZE;
FROM Failures IMPORT Panic;
FROM Store IMPORT SystemAllocateHere;

CONST
    FirstSeed = 17; (* so every program gets the same numbers *)

TYPE
    StatePointer = POINTER TO State;
    State = RECORD
        Outer : StatePointer; (* what the program before this one had *)
        Seed : CARDINAL;
    END;

VAR
    Current : State;

(* A program is about to run. Acorn: 11580 *)
PROCEDURE PushEnvironment () : INTEGER;
VAR
    outer : StatePointer;
    result : INTEGER;
BEGIN
    result := SystemAllocateHere (outer, TSIZE (State));
    IF result < 0 THEN
        RETURN result
    END;
    outer^ := Current;
    Current.Outer := outer;
    Current.Seed := FirstSeed;
    RETURN 0
END PushEnvironment;

(* A program has ended. The copy goes with the program's store. Acorn: 115AD *)
PROCEDURE PopEnvironment;
VAR
    outer : StatePointer;
BEGIN
    outer := Current.Outer;
    IF outer = NIL THEN
        Panic ("Random.PopEnvironment fails")
    END;
    Current := outer^
END PopEnvironment;

(* Returns the next number, which can be any of 32 bits. Acorn: 115CE *)
PROCEDURE Random () : CARDINAL;
BEGIN
    WITH Current DO
        Seed := 7FF8A3EDH * Seed + 2AA01D31H;
        RETURN Seed
    END
END Random;

(* Acorn: 115EB *)
PROCEDURE SetRandomSeed (seed : CARDINAL);
BEGIN
    Current.Seed := seed
END SetRandomSeed;

BEGIN
    Current.Outer := NIL;
    Current.Seed := FirstSeed
END Random.
