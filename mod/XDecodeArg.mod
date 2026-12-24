IMPLEMENTATION MODULE XDecodeArg;

(* This is module 41 of Panos 1.40. *)

FROM DecodeArg IMPORT ArgumentInit, DecodeEnd, DecodeInit, DecodedInformation, GetBooleanArg,
    GetCardinalArg, GetFileArg, GetIntegerArg, GetNumberOfValues, GetPresence, GetStateArg,
    GetStringArg, Substitute;
FROM File IMPORT InfoRec;
FROM Signals IMPORT SystemSignal;

(* Acorn: 13594 *)
PROCEDURE XDecodeInit( KeyString : ARRAY OF CHAR ;
                       ArgumentString : ARRAY OF CHAR ) : DecodedInformation ;
VAR
    result : INTEGER;
    arguments : DecodedInformation;
BEGIN
    result := DecodeInit (arguments, KeyString, ArgumentString);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN arguments
END XDecodeInit;

(* Acorn: 135BB *)
PROCEDURE XArgumentInit( KeyString : ARRAY OF CHAR;
                       InputWanted : BOOLEAN;
                       OutputWanted : BOOLEAN;
                       Identification : ARRAY OF CHAR;
                       HelpProcedure : PROC ) : DecodedInformation;
VAR
    result : INTEGER;
    arguments : DecodedInformation;
BEGIN
    result := ArgumentInit (arguments, KeyString, InputWanted, OutputWanted, Identification,
        HelpProcedure);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN arguments
END XArgumentInit;

(* Acorn: 135EB *)
PROCEDURE XGetStateArg( ArgumentName : ARRAY OF CHAR ;
                        DecodedArguments : DecodedInformation ) : BOOLEAN ;
VAR
    result : INTEGER;
    state : BOOLEAN;
BEGIN
    result := GetStateArg (state, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN state
END XGetStateArg;

(* Acorn: 1360F *)
PROCEDURE XGetPresence( ArgumentName : ARRAY OF CHAR;
                        DecodedArguments : DecodedInformation ):BOOLEAN;
VAR
    result : INTEGER;
    present : BOOLEAN;
BEGIN
    result := GetPresence (present, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN present
END XGetPresence;

(* Returns the length. Acorn: 13633 *)
PROCEDURE XGetStringArg( VAR Arg : ARRAY OF CHAR ;
                         ArgumentName : ARRAY OF CHAR ;
                         Index : CARDINAL ;
                         DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := GetStringArg (Arg, length, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        length := 0;
        SystemSignal (result, 6)
    END;
    RETURN length
END XGetStringArg;

(* Returns the length. Acorn: 13663 *)
PROCEDURE XGetFileArg (VAR Value : ARRAY OF CHAR; VAR Information : InfoRec;
                       Keyword : ARRAY OF CHAR; Index : CARDINAL;
                       DecodedArguments : DecodedInformation) : CARDINAL;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := GetFileArg (Value, length, Information, Keyword, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN length
END XGetFileArg;

(* Acorn: 13693 *)
PROCEDURE XGetBooleanArg( ArgumentName : ARRAY OF CHAR;
                          Index : CARDINAL;
                          DecodedArguments : DecodedInformation ) : BOOLEAN;
VAR
    result : INTEGER;
    value : BOOLEAN;
BEGIN
    result := GetBooleanArg (value, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN value
END XGetBooleanArg;

(* Acorn: 136BA *)
PROCEDURE XGetIntegerArg( ArgumentName : ARRAY OF CHAR ;
                          Index : CARDINAL ;
                          DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    value : INTEGER;
BEGIN
    result := GetIntegerArg (value, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN value
END XGetIntegerArg;

(* Acorn: 136E1 *)
PROCEDURE XGetCardinalArg( ArgumentName : ARRAY OF CHAR ;
                           Index : CARDINAL ;
                           DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    value : CARDINAL;
BEGIN
    result := GetCardinalArg (value, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN value
END XGetCardinalArg;

(* Acorn: 13708 *)
PROCEDURE XGetNumberOfValues( ArgumentName : ARRAY OF CHAR ;
                              DecodedArguments : DecodedInformation ):CARDINAL;
VAR
    result : INTEGER;
    number : CARDINAL;
BEGIN
    result := GetNumberOfValues (number, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN number
END XGetNumberOfValues;

(* Returns the length. Acorn: 1372C *)
PROCEDURE XSubstitute( VAR ResultString : ARRAY OF CHAR ;
                       String : ARRAY OF CHAR ;
                       DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := Substitute (ResultString, length, String, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN length
END XSubstitute;

(* Acorn: 13756 *)
PROCEDURE XDecodeEnd( DecodedArguments : DecodedInformation ) ;
VAR
    result : INTEGER;
BEGIN
    result := DecodeEnd (DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XDecodeEnd;

BEGIN

END XDecodeArg.
