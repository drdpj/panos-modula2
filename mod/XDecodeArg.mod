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
    v8 : DecodedInformation;
BEGIN
    result := DecodeInit (v8, KeyString, ArgumentString);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN v8
END XDecodeInit;

(* Acorn: 135BB *)
PROCEDURE XArgumentInit( KeyString : ARRAY OF CHAR;
                       InputWanted : BOOLEAN;
                       OutputWanted : BOOLEAN;
                       Identification : ARRAY OF CHAR;
                       HelpProcedure : PROC ) : DecodedInformation;
VAR
    result : INTEGER;
    v8 : DecodedInformation;
BEGIN
    result := ArgumentInit (v8, KeyString, InputWanted, OutputWanted, Identification,
        HelpProcedure);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN v8
END XArgumentInit;

(* Acorn: 135EB *)
PROCEDURE XGetStateArg( ArgumentName : ARRAY OF CHAR ;
                        DecodedArguments : DecodedInformation ) : BOOLEAN ;
VAR
    result : INTEGER;
    v8 : BOOLEAN;
BEGIN
    result := GetStateArg (v8, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XGetStateArg;

(* Acorn: 1360F *)
PROCEDURE XGetPresence( ArgumentName : ARRAY OF CHAR;
                        DecodedArguments : DecodedInformation ):BOOLEAN;
VAR
    result : INTEGER;
    v8 : BOOLEAN;
BEGIN
    result := GetPresence (v8, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XGetPresence;

(* Returns the length. Acorn: 13633 *)
PROCEDURE XGetStringArg( VAR Arg : ARRAY OF CHAR ;
                         ArgumentName : ARRAY OF CHAR ;
                         Index : CARDINAL ;
                         DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetStringArg (Arg, v8, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        v8 := 0;
        SystemSignal (result, 6)
    END;
    RETURN v8
END XGetStringArg;

(* Returns the length. Acorn: 13663 *)
PROCEDURE XGetFileArg (VAR Value : ARRAY OF CHAR; VAR Information : InfoRec;
                       Keyword : ARRAY OF CHAR; Index : CARDINAL;
                       DecodedArguments : DecodedInformation) : CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetFileArg (Value, v8, Information, Keyword, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN v8
END XGetFileArg;

(* Acorn: 13693 *)
PROCEDURE XGetBooleanArg( ArgumentName : ARRAY OF CHAR;
                          Index : CARDINAL;
                          DecodedArguments : DecodedInformation ) : BOOLEAN;
VAR
    result : INTEGER;
    v8 : BOOLEAN;
BEGIN
    result := GetBooleanArg (v8, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN v8
END XGetBooleanArg;

(* Acorn: 136BA *)
PROCEDURE XGetIntegerArg( ArgumentName : ARRAY OF CHAR ;
                          Index : CARDINAL ;
                          DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    v8 : INTEGER;
BEGIN
    result := GetIntegerArg (v8, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN v8
END XGetIntegerArg;

(* Acorn: 136E1 *)
PROCEDURE XGetCardinalArg( ArgumentName : ARRAY OF CHAR ;
                           Index : CARDINAL ;
                           DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetCardinalArg (v8, ArgumentName, Index, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN v8
END XGetCardinalArg;

(* Acorn: 13708 *)
PROCEDURE XGetNumberOfValues( ArgumentName : ARRAY OF CHAR ;
                              DecodedArguments : DecodedInformation ):CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetNumberOfValues (v8, ArgumentName, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XGetNumberOfValues;

(* Returns the length. Acorn: 1372C *)
PROCEDURE XSubstitute( VAR ResultString : ARRAY OF CHAR ;
                       String : ARRAY OF CHAR ;
                       DecodedArguments : DecodedInformation ) : CARDINAL ;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := Substitute (ResultString, v8, String, DecodedArguments);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN v8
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
