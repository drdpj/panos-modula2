IMPLEMENTATION MODULE Error;

(* The numbers of errors, and their messages. The texts of the messages are in a file, "!PError". A
   "%" in one stands for the error's information, which is kept for the last five errors that
   had any.
   This is module 4 of Panos 1.40. *)

FROM SYSTEM IMPORT ADR, REGISTER, TKCALL;
FROM Convert IMPORT CardinalToString;
FROM Failures IMPORT InitialisationFails;
FROM Fields IMPORT Extract, Insert;
FROM File IMPORT GetFileInformation, LoadFile, OSFileArray;
FROM Signals IMPORT SystemSignal;
FROM Store IMPORT SystemAllocate, SystemDeallocate, SystemDeallocateTop;
FROM Strings IMPORT ConcatCC, CopyCC, LengthC, LengthS;
FROM SystemTypes IMPORT String;
FROM TimeAndDate IMPORT TimeStamp;

CONST
    ErrorTextFileText = "Error text file has incorrect format";

CONST
    Remembered = 5; (* errors whose information is kept *)

TYPE
    CommonErrors = (NoCommonError, ResultTooLong); (* The names are ours. *)
    TextPointer = POINTER TO ARRAY [0..3FFFFFFEH] OF CHAR;
    PackedText = POINTER TO RECORD
        Code : CHAR;
        Facility : CHAR;
        Text : ARRAY [0..255] OF CHAR; (* the first is its length *)
    END;
    Information = RECORD
        Number : INTEGER; (* of the error *)
        Text : String;
    END;

VAR
    Next : CARDINAL; (* where the next error's information goes *)
    Texts : TextPointer;
    TextCount : CARDINAL;
    Kept : ARRAY [1..Remembered] OF Information;
    BBCText : ARRAY [0..1] OF CHAR; (* a packed text that is only a "%" *)
    NoInfo : CHAR;

(* Loads the texts, from the current directory or else from the root of the disc. If there are
   none, Panos stops. The name is ours. Acorn: 00385 *)
PROCEDURE LoadTexts;
VAR
    unused4 : CARDINAL;
    v8 : CARDINAL;

    (* The name is ours. Acorn: 001B0 *)
    PROCEDURE FailToStart (cause : ARRAY OF CHAR);
    BEGIN
        InitialisationFails ("Error", cause)
    END FailToStart;

    (* Reads a whole file. Returns FALSE if it can't be read. Acorn: 001C5 *)
    PROCEDURE ReadFile (name : ARRAY OF CHAR; VAR address : TextPointer; VAR length : CARDINAL) :
        BOOLEAN;
    VAR
        result : INTEGER;
        block : OSFileArray;
        stamp : TimeStamp;
    BEGIN
        result := GetFileInformation (block, stamp, name);
        IF result < 0 THEN
        ELSE
            length := block [2];
            result := SystemAllocate (address, length);
            IF result < 0 THEN
            ELSE
                result := LoadFile (name, length, address)
            END
        END;
        RETURN result >= 0
    END ReadFile;

    (* Packs the messages of the file, each in the place of its line. Lines that don't begin with
       four hexadecimal digits are comments. Panos can't go on if one line is wrong. Acorn: 0027F
       *)
    PROCEDURE PackTexts (texts : TextPointer; length : CARDINAL);
    VAR
        r7 : CARDINAL;
        r5 : CHAR;
        r4 : CARDINAL;
        unused16 : CARDINAL;
        v20 : CARDINAL;
        v24 : CARDINAL;
        v28 : CARDINAL;
        v32 : CARDINAL;
        v36 : CARDINAL;

        (* Gets the value of a hexadecimal digit. Returns FALSE if it isn't one. Acorn: 00228 *)
        PROCEDURE HexDigit (ch : CHAR; VAR value : CARDINAL) : BOOLEAN;
        BEGIN
            value := ORD (ch);
            IF ("0" <= ch) AND (ch <= "9") THEN
                DEC (value, 48)
            ELSIF ("A" <= ch) AND (ch <= "F") THEN
                DEC (value, 55)
            ELSIF ("a" <= ch) AND (ch <= "f") THEN
                DEC (value, 87)
            ELSE
                value := 0;
                RETURN FALSE
            END;
            RETURN TRUE
        END HexDigit;

    BEGIN
        r7 := 0;
        r4 := 0;
        TextCount := 0;
        WHILE r7 < length DO
            IF HexDigit (texts^ [r7], v28) THEN
                v20 := v28;
                v24 := r7 + 4;
                INC (r7);
                WHILE r7 < v24 DO
                    IF (r7 = length) OR NOT HexDigit (texts^ [r7], v28) THEN
                        FailToStart (ErrorTextFileText)
                    END;
                    v20 := v20 * 16 + v28;
                    INC (r7)
                END;
                texts^ [r4] := CHAR (v20 MOD 256);
                INC (r4);
                texts^ [r4] := CHAR (v20 DIV 256);
                INC (r4);
                v32 := r4;
                INC (r4);
                v36 := 0;
                LOOP
                    IF r7 = length THEN
                        EXIT
                    ELSE
                        r5 := texts^ [r7];
                        INC (r7);
                        IF r5 = 12C THEN
                            EXIT
                        ELSE
                            INC (v36);
                            IF v36 > 255 THEN
                                FailToStart (ErrorTextFileText)
                            END;
                            texts^ [r4] := r5;
                            INC (r4)
                        END
                    END
                END;
                texts^ [v32] := CHAR (v36);
                INC (TextCount)
            ELSE
                REPEAT
                    r5 := texts^ [r7];
                    INC (r7)
                UNTIL (r7 = length) OR (r5 = 12C)
            END
        END;
        IF r4 < length - 16 THEN
            SystemDeallocateTop (texts, ADR (texts^ [r4]))
        END
    END PackTexts;

BEGIN
    IF NOT ReadFile ("!PError", Texts, v8) AND NOT ReadFile ("$.!PError", Texts, v8) THEN
        FailToStart ("Could not load error text file")
    END;
    PackTexts (Texts, v8)
END LoadTexts;

(* Returns the number for an error. If info isn't empty, it is kept as the error's information. The
   BBC Micro's own message goes before it for the BBC's errors. Acorn: 003D0 *)
PROCEDURE ErrorCode (facility : Facility; code : CARDINAL; info : ARRAY OF CHAR) : INTEGER;
VAR
    i : CARDINAL;
    length : CARDINAL;
    j : CARDINAL;
    v16 : CARDINAL;
    v20 : CARDINAL;
    result : INTEGER;
    buffer : ARRAY [0..99] OF CHAR;
BEGIN
    v16 := code MOD 512 + 0F0000E00H + ORD (facility) * 4096 + ORD (facility) * 100000H;
    IF facility = BBCFacility THEN
        result := TKCALL (31, ADR (buffer [0]), 100);
        v20 := REGISTER (2);
        IF v20 < 100 THEN
            buffer [v20] := 0C
        END;
        length := LengthC (info);
        IF (length # 0) AND (v20 + 2 <= 100) THEN
            buffer [v20] := ":";
            buffer [v20 + 1] := " ";
            i := v20 + 2;
            j := 0;
            WHILE (i < 100) AND (j < length) DO
                buffer [i] := info [j];
                INC (j);
                INC (i)
            END;
            IF i < 100 THEN
                buffer [i] := 0C
            END
        END;
        RETURN SetErrorInformation (v16, buffer)
    END;
    IF info [0] # 0C THEN
        RETURN SetErrorInformation (v16, info)
    END;
    RETURN v16
END ErrorCode;

(* The error of a facility whose caller gave too little room for a result. The name is ours.
   Acorn: 004B9 *)
PROCEDURE NoRoomForResult (facility : Facility) : INTEGER;
BEGIN
    RETURN ORD (reservedFacility) * 1000H + (ORD (ResultTooLong) + 0F0000E00H)
           + ORD (facility) * 100000H
END NoRoomForResult;

(* Makes an error from the number of one of the BBC Micro's. The name is ours. Acorn: 004DB *)
PROCEDURE BBCErrorAbout (number : CARDINAL; info : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (BBCFacility, number MOD 256, info)
END BBCErrorAbout;

(* The name is ours. 0.12 called it BBCError. Acorn: 004F9 *)
PROCEDURE BBCError (number : CARDINAL) : INTEGER;
BEGIN
    RETURN BBCErrorAbout (number, "")
END BBCError;

(* Adds a number to the end of a text. Acorn: 0050C *)
PROCEDURE CopyNumber (number, base : CARDINAL; VAR text : ARRAY OF CHAR);
VAR
    result : INTEGER;
    buffer : ARRAY [0..10] OF CHAR;
    v12 : CARDINAL;
BEGIN
    result := CardinalToString (buffer, v12, number, base);
    ConcatCC (text, buffer, text)
END CopyNumber;

(* An error of Error's own. The name is ours. Acorn: 00549 *)
PROCEDURE OwnError (error : ErrorFacilityErrors) : INTEGER;
BEGIN
    RETURN ErrorCode (ErrorFacility, ORD (error), "")
END OwnError;

(* Finds the message for an error, or returns NIL. Acorn: 00560 *)
PROCEDURE FindText (facility, code : CARDINAL) : String;
VAR
    r7 : TextPointer;
    r6 : CARDINAL;
    ch : CHAR;
    r4 : CHAR;
BEGIN
    IF facility = 14 THEN
        facility := 13
    END;
    IF facility = 12 THEN
        RETURN ADR (BBCText [0])
    ELSE
        ch := CHAR (facility);
        r4 := CHAR (code);
        r6 := 1;
        r7 := Texts;
        WHILE r6 <= TextCount DO
            IF (r7^ [0] = r4) AND (r7^ [1] = ch) THEN
                RETURN ADR (r7^ [2])
            ELSE
                r7 := TextPointer (ADR (r7^ [3]) + ORD (r7^ [2]));
                INC (r6)
            END
        END;
        RETURN NIL
    END
END FindText;

(* Copies as much of a text as there is room for, and says how much that is. Acorn: 005BE *)
PROCEDURE CopyPart (from : ARRAY OF CHAR; length : CARDINAL; VAR to : ARRAY OF CHAR;
                    VAR copied : CARDINAL);
VAR
    i : CARDINAL;
    r4 : CARDINAL;
BEGIN
    copied := length;
    r4 := HIGH (to) + 1;
    IF r4 < copied THEN
        copied := r4
    END;
    i := 0;
    WHILE i < copied DO
        to [i] := from [i];
        INC (i)
    END;
    IF i < r4 THEN
        to [i] := 0C
    END
END CopyPart;

(* Finds what is kept with an error, or NIL. An error's number says which of the last five it is,
   in bits 28 to 30. Acorn: 005FA *)
PROCEDURE FindInformation (error : INTEGER; VAR info : String) : INTEGER;
VAR
    r6 : CARDINAL;
BEGIN
    IF error < 0 THEN
    ELSE
        RETURN OwnError (NotAnErrorCode)
    END;
    r6 := Extract (error, 28, 30);
    IF (r6 < 1) OR (r6 > 5) THEN
        info := NIL;
        RETURN OwnError (NoInformation)
    ELSE
        Insert (error, 20, 27, 0);
        WITH Kept [r6] DO
            IF Number = error THEN
                info := Text
            ELSE
                info := NIL
            END
        END;
        RETURN 0
    END
END FindInformation;

(* Gets only the information that is kept with an error. If there was some, but others have
   replaced it, the text is empty and the result is still 0. Acorn: 0065E *)
PROCEDURE GetErrorInformation (VAR Info      : ARRAY OF CHAR;
                               VAR InfoLength: CARDINAL;
                                       Error : INTEGER) : INTEGER;
VAR
    result : INTEGER;
    text : String;
BEGIN
    result := FindInformation (Error, text);
    IF (result < 0) OR (text = NIL) THEN
        Info [0] := 0C;
        InfoLength := 0
    ELSE
        CopyPart (text^, LengthS (text), Info, InfoLength)
    END;
    RETURN result
END GetErrorInformation;

(* Returns the length. Acorn: 006A2 *)
PROCEDURE XGetErrorInformation (VAR Info : ARRAY OF CHAR; Error : INTEGER) : CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetErrorInformation (Info, v8, Error);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XGetErrorInformation;

(* Makes the message for an error that has no text, such as "Error 16_1F". Acorn: 00854 *)
PROCEDURE GetErrorMessage(VAR DetectFacility: ARRAY OF CHAR;
                          VAR Length1       : CARDINAL;
                          VAR InterFacility : ARRAY OF CHAR;
                          VAR Length2       : CARDINAL;
                          VAR Message       : ARRAY OF CHAR;
                          VAR Length3       : CARDINAL;
                          ErrorCode         : INTEGER) : INTEGER;
VAR
    v4 : CARDINAL;
    v8 : CARDINAL;
    v12 : CARDINAL;
    v16 : String;
    v20 : String;
    v24 : INTEGER;
    r7 : CHAR;
    r6 : CARDINAL;
    r5 : CARDINAL;
    r4 : CARDINAL;
    big24 : ARRAY [0..23] OF CHAR;

    (* A program's own facilities all have one name. Acorn: 006C6 *)
    PROCEDURE FacilityAt (number : CARDINAL) : CARDINAL;
    BEGIN
        IF number > ORD (TheLargestFacility) THEN
            IF number = 255 THEN
                RETURN 20
            END;
            RETURN 21
        END;
        RETURN number
    END FacilityAt;

    (* Adds a character to the message, if there is room. Acorn: 006EE *)
    PROCEDURE Put (ch : CHAR);
    BEGIN
        IF Length3 > HIGH (Message) THEN
        ELSE
            Message [Length3] := ch;
            INC (Length3)
        END
    END Put;

    (* Acorn: 0071B *)
    PROCEDURE FacilityName (facility : CARDINAL; VAR name : ARRAY OF CHAR);
    VAR
        buffer : ARRAY [0..11] OF CHAR;
    BEGIN
        CASE facility OF
            0 :
                buffer := "32000" (*8 of 1*)
        |   1 :
                buffer := "Convert" (*8 of 1*)
        |   2 :
                buffer := "Store" (*8 of 1*)
        |   19 :
                buffer := "Wild" (*8 of 1*)
        |   3 :
                buffer := "IO" (*4 of 1*)
        |   4 :
                buffer := "Loader" (*8 of 1*)
        |   5 :
                buffer := "Random" (*8 of 1*)
        |   6 :
                buffer := "Time" (*8 of 1*)
        |   9 :
                buffer := "GlobalString" (*12 of 1*)
        |   10 :
                buffer := "Control" (*8 of 1*)
        |   16 :
                buffer := "Panos" (*8 of 1*)
        |   12 :
                buffer := "BBC" (*4 of 1*)
        |   20 :
                buffer := "User" (*8 of 1*)
        |   13 :
                buffer := "KeyString" (*12 of 1*)
        |   14 :
                buffer := "Parameter" (*12 of 1*)
        |   15 :
                buffer := "File" (*8 of 1*)
        |   7 :
                buffer := "Exception" (*12 of 1*)
        |   8 :
                buffer := "Event" (*8 of 1*)
        |   17 :
                buffer := "Command" (*8 of 1*)
        |   18 :
                buffer := "Error" (*8 of 1*)
        ELSE
            buffer := "<unknown>" (*12 of 1*)
        END;
        CopyCC (buffer, name)
    END FacilityName;

BEGIN
    v4 := FacilityAt (Extract (ErrorCode, 12, 19));
    v8 := FacilityAt (Extract (ErrorCode, 20, 27));
    v12 := Extract (ErrorCode, 0, 8);
    IF (v4 = 16) AND (v8 # 16) THEN
        FacilityName (v8, big24)
    ELSE
        FacilityName (v4, big24)
    END;
    CopyPart (big24, LengthC (big24), DetectFacility, Length1);
    FacilityName (v8, big24);
    CopyPart (big24, LengthC (big24), InterFacility, Length2);
    v16 := FindText (v4, v12);
    IF v16 = NIL THEN
        big24 := "Error " (*8 of 1*);
        CopyNumber (v12, 16, big24);
        CopyPart (big24, LengthC (big24), Message, Length3)
    ELSE
        v24 := FindInformation (ErrorCode, v20);
        IF (v24 < 0) OR (v20 = NIL) THEN
            v20 := ADR (NoInfo)
        END;
        Length3 := 0;
        r5 := 0;
        big24 := "<unknown>" (*12 of 1*);
        FOR r4 := 1 TO ORD (v16^ [0]) DO
            r7 := v16^ [r4];
            IF r7 # "%" THEN
                Put (r7)
            ELSE
                r7 := v20^ [r5];
                IF (r7 = 0C) OR (r7 = "%") THEN
                    r6 := 0;
                    WHILE big24 [r6] # 0C DO
                        Put (big24 [r6]);
                        INC (r6)
                    END
                ELSE
                    REPEAT
                        Put (r7);
                        INC (r5);
                        r7 := v20^ [r5]
                    UNTIL (r7 = 0C) OR (r7 = "%")
                END;
                IF r7 = "%" THEN
                    INC (r5)
                END
            END
        END;
        IF Length3 <= HIGH (Message) THEN
            Message [Length3] := 0C
        END
    END;
    RETURN 0
END GetErrorMessage;

(* Returns the length of the facility's name. Acorn: 00A24 *)
PROCEDURE XGetErrorMessage(VAR DetectFacility: ARRAY OF CHAR;
                           VAR InterFacility : ARRAY OF CHAR;
                           VAR Length2       : CARDINAL;
                           VAR Message       : ARRAY OF CHAR;
                           VAR Length3       : CARDINAL;
                           ErrorCode         : INTEGER) : CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := GetErrorMessage (DetectFacility, v8, InterFacility, Length2, Message, Length3,
        ErrorCode);
    IF result < 0 THEN
        SystemSignal (result, 9)
    END;
    RETURN v8
END XGetErrorMessage;

(* Keeps a text as an error's information, in place of the oldest. Returns the error with its
   new number. If the text is empty, or the heap is full, nothing is kept. Acorn: 00A5E *)
PROCEDURE SetErrorInformation (Error: INTEGER;
                               Info : ARRAY OF CHAR) : INTEGER;
VAR
    text : String;
    i : CARDINAL;
    length : CARDINAL;
    unused : CARDINAL;
BEGIN
    length := LengthC (Info);
    IF (length = 0) OR (SystemAllocate (text, length + 1) < 0) THEN
        Insert (Error, 28, 30, 7);
        RETURN Error
    END;
    i := 0;
    WHILE i < length DO
        text^ [i] := Info [i];
        INC (i)
    END;
    text^ [i] := 0C;
    Insert (Error, 28, 30, Next);
    WITH Kept [Next] DO
        IF Text # NIL THEN
            SystemDeallocate (Text)
        END;
        Text := text;
        Number := Error;
        Insert (Number, 20, 27, 0)
    END;
    Next := Next MOD 5 + 1;
    RETURN Error
END SetErrorInformation;

(* Forgets all information. "dispose" is false only when Panos starts, as then there is nothing to
   give back. Acorn: 00AFE *)
PROCEDURE ForgetAll (dispose : BOOLEAN);
VAR
    i : CARDINAL;
BEGIN
    FOR i := 1 TO 5 DO
        WITH Kept [i] DO
            Number := 0;
            IF dispose AND (Text # NIL) THEN
                SystemDeallocate (Text)
            END;
            Text := NIL
        END
    END;
    Next := 1
END ForgetAll;

(* Acorn: 00B34 *)
PROCEDURE ClearErrorInformationCache;
BEGIN
    ForgetAll (TRUE)
END ClearErrorInformationCache;

BEGIN
    BBCText [0] := 1C;
    BBCText [1] := "%";
    NoInfo := 0C;
    ForgetAll (FALSE)
END Error.
