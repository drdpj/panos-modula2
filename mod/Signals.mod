IMPLEMENTATION MODULE Signals;

(* Signalling errors, for the procedures with names that begin with X.
   This is module 28 of Panos 1.40. The name of the module is ours. *)

FROM TrapHandler IMPORT SignalError;

(* Signals an error to the program. The number of doubles is how many words of parameters the
   procedure has that calls this. Acorn: 0B1D4 *)
PROCEDURE SystemSignal (Error : INTEGER; NumberOfDoubles : CARDINAL);
BEGIN
    SignalError (Error, NumberOfDoubles)
END SystemSignal;

END Signals.
