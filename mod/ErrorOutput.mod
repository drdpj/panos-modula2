IMPLEMENTATION MODULE ErrorOutput;

(* Writing to the error stream, for reports of errors.
   This is module 33 of Panos 1.40.
   Compiled with: "$D-,$R-" *)

FROM SYSTEM IMPORT ADR;
FROM CharCodes IMPORT Digits;
FROM IO IMPORT ErrorStream, SBlockWrite, SWriteByte;
FROM Strings IMPORT LengthC;

VAR
    Output : INTEGER; (* the stream *)

(* Finds the stream. Returns FALSE if there is none, and then nothing should be written.
   Acorn: 0DB00 *)
PROCEDURE Start () : BOOLEAN;
VAR
    stream : INTEGER;
BEGIN
    stream := ErrorStream ();
    IF stream < 0 THEN
        RETURN FALSE
    END;
    Output := stream;
    RETURN TRUE
END Start;

(* Acorn: 0DB18 *)
PROCEDURE Char (c : CHAR);
VAR
    result : INTEGER;
BEGIN
    result := SWriteByte (Output, ORD (c))
END Char;

(* Acorn: 0DB2B *)
PROCEDURE Text (text : ARRAY OF CHAR);
VAR
    result : INTEGER;
    written : CARDINAL;
BEGIN
    result := SBlockWrite (written, Output, LengthC (text), ADR (text))
END Text;

(* Writes a number in hexadecimal. If "digits" is 0, writes as many as it needs. Acorn: 0DB4A *)
PROCEDURE Hex (number : CARDINAL; digits : CARDINAL);
BEGIN
    IF digits = 0 THEN
        IF number > 15 THEN
            Hex (number DIV 16, 0)
        END
    ELSE
        IF digits > 8 THEN
            digits := 8
        END;
        IF digits > 1 THEN
            Hex (number DIV 16, digits - 1)
        END
    END;
    Char (Digits [number MOD 16])
END Hex;

(* The same, as Panos writes hexadecimal numbers: "16_1F". Acorn: 0DBB1 *)
PROCEDURE Number (number : CARDINAL; digits : CARDINAL);
BEGIN
    Text ("16_");
    Hex (number, digits)
END Number;

(* Acorn: 0DBC8 *)
PROCEDURE Line;
BEGIN
    Char (12C)
END Line;

END ErrorOutput.
