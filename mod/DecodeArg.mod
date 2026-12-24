IMPLEMENTATION MODULE DecodeArg;

(* Finds the arguments of a program in what the user typed. A key string says what they can be.
   This is module 35 of Panos 1.40. *)

IMPORT Strings;
FROM SYSTEM IMPORT ADDRESS, ADR, WORD;
FROM CharCodes IMPORT CapitalCh;
FROM Convert IMPORT BooleanToString, CardinalToString, IntegerToString, StringToBoolean,
    StringToCardinal, StringToInteger;
FROM Error IMPORT ErrorCode, Facility, GetErrorInformation, NoRoomForResult, SetErrorInformation;
FROM ErrorOutput IMPORT Line, Start, Text;
FROM File IMPORT ExpandForPanos, InfoProc, InfoRec, IsWild;
FROM GlobalString IMPORT GetGlobalString;
FROM IO IMPORT ErrorStream, FindInput, FindOutput, SelectInput, SelectOutput, SetControlStream,
    SetErrorStream;
FROM Program IMPORT Arguments, FileName, HelpRequired, IdentifyRequired, Stop;
FROM Sets IMPORT In, Incl, Initialise;
FROM Store IMPORT SystemAllocateHere, SystemDeallocate;
FROM Strings IMPORT ConcatCC, ConcatSC, ConcatSS, CopyCC, CopyCS, CopySC, CopySS, EqualCC,
    ExtractCC, ExtractSS, FindC, FindS, LengthC, LengthS;
FROM SystemTypes IMPORT String;
FROM TrapHandler IMPORT CallHelpProc;

CONST
    MaxQuantity = 10000;

TYPE
    Password = ARRAY [0..4] OF CHAR;
    ArgumentName = ARRAY [0..40] OF CHAR;
    LargeSet = ARRAY [0..7] OF BITSET;

    (* How a word matches the names of a keyword. A short one leaves out the end of a name, which
       begins with a small letter. *)
    Match = (WholeName, ShortName, NoName);

    TypeOfArgument = (StateType, IntegerType, CardinalType, BooleanType, FileType, RestType,
        LiteralType, StringType);
    ArgumentTypeSet = SET OF TypeOfArgument;

    (* The options, in the order of their letters. The last is for all the ways to give a quantity. *)
    Option = (OptionA, OptionK, OptionP, OptionN, OptionS, OptionI, OptionC, OptionB, OptionE,
        OptionL, OptionR, OptionQuantity);
    OptionSet = SET OF Option;

    (* A value of an argument. If it was wrong, the string is the information for its error. *)
    ValueR = RECORD
        Error : INTEGER;
        CASE TypeOfArgument OF
            StringType :
                StringValue : String;
        |   IntegerType :
                IntegerValue : INTEGER;
        |   CardinalType :
                CardinalValue : CARDINAL;
        |   BooleanType :
                BooleanValue : BOOLEAN;
        END;
    END;
    ValuesPtr = POINTER TO ARRAY [0..255] OF ValueR;
    FilesPtr = POINTER TO ARRAY [0..255] OF InfoRec;

    (* A keyword, and what the user gave for it. *)
    KeywordP = POINTER TO KeywordR;
    KeywordR = RECORD
        Next : KeywordP;
        Names : String; (* such as "Verbose=Verbosity" *)
        Type : TypeOfArgument;
        Quantity : CARDINAL; (* how many values it has *)
        Present : BOOLEAN; (* was its name given? *)
        State : BOOLEAN; (* was it given without "no"? *)
        Values : RECORD
            Size : CARDINAL; (* how many there is room for *)
            Array : ValuesPtr;
            Files : FilesPtr; (* for option E only *)
        END;
        Parsing : RECORD
            KeywordNeeded : BOOLEAN; (* option K *)
            PresenceMatters : BOOLEAN; (* option P *)
            CanHaveNo : BOOLEAN; (* option N *)
            Extension : String;
            MinimumQuantity : CARDINAL; (* 1 for option A *)
            MaximumQuantity : CARDINAL;
            ExactQuantityRequired : BOOLEAN;
            NextArgumentIndex : CARDINAL; (* where the next value goes *)
        END;
    END;
    (* Procedures that have an ARRAY OF CHAR, for a string whose length has to be found *)
    ErrorProc = PROCEDURE (CARDINAL, ADDRESS, CARDINAL) : INTEGER;
    ConvertProc = PROCEDURE (ADDRESS, String, CARDINAL) : INTEGER;
    InformationProc = PROCEDURE (INTEGER, String, CARDINAL) : INTEGER;

    DecodedInformation = POINTER TO Decoded;
    Decoded = RECORD
        Validity : Password;
        Keywords : KeywordP;
    END;

VAR
    ValidPassword : Password;
    Spaces : LargeSet;

    (* The text that is being read, and the first error in it. *)
    FirstError : INTEGER;
    Offset : CARDINAL; (* of the next character *)
    LastOffset : CARDINAL; (* of the one before *)
    Characters : String;
    TextLength : CARDINAL;
    Quoted : BOOLEAN; (* was the last word in quotes? *)
    Escaped : BOOLEAN; (* did the last character have a '\' in front? *)
    WhoseText : Facility; (* for errors *)

(* An error in a key string, which is the program's fault. Acorn: 0E644 *)
PROCEDURE KeyError (code : CARDINAL; text : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (ArgumentKeyFacility, code, text)
END KeyError;

(* An error in what the user typed. Acorn: 0E65A *)
PROCEDURE UserError (code : CARDINAL; text : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (ArgumentUserFacility, code, text)
END UserError;

(* Is this from DecodeInit, and not given back? Acorn: 0E670 *)
PROCEDURE IsValid (arguments : DecodedInformation) : BOOLEAN;
BEGIN
    RETURN (arguments # NIL) AND EqualCC (arguments^.Validity, ValidPassword)
END IsValid;

(* Finds the keyword that a word names.

   FAULT: a word that is short for two names is an error even if it is the whole of a later one.
   Acorn: 0E729 *)
PROCEDURE FindKeyword (word : String; keywords : KeywordP; VAR keyword : KeywordP;
                       VAR error : INTEGER) : BOOLEAN;
VAR
    v4 : ErrorProc;
    r7 : KeywordP;
    r5 : KeywordP;

    (* Compares a word with each of a keyword's names. There is a '=' between them. Acorn: 0E694
       *)
    PROCEDURE MatchNames (names, word : String; start : CARDINAL) : Match;
    VAR
                v4 : CARDINAL;
                i : CARDINAL;
                j : CARDINAL;
                v16 : CARDINAL;
                v20 : CARDINAL;
                r4 : CARDINAL;
    BEGIN
                i := 0;
                v4 := 0;
                v20 := LengthS (names);
                r4 := LengthS (word);
                WHILE v4 < v20 DO
                    i := v4;
                    IF FindS (names, "=", v4) THEN
                        v16 := v4
                    ELSE
                        v16 := v20;
                        v4 := v20
                    END;
                    j := start;
                    LOOP
                        IF i >= v16 THEN
                            IF j = r4 THEN
                                RETURN WholeName
                            END;
                            EXIT
                        ELSE
                            IF j >= r4 THEN
                                IF names^ [i] >= "a" THEN
                                    RETURN ShortName
                                ELSE
                                    EXIT
                                END
                            END;
                            IF CapitalCh (names^ [i]) = CapitalCh (word^ [j]) THEN
                                INC (i);
                                INC (j)
                            ELSE
                                EXIT
                            END
                        END
                    END;
                    INC (v4)
                END;
                RETURN NoName
    END MatchNames;

BEGIN
    v4 := ErrorProc (UserError);
    r5 := NIL;
    r7 := keywords;
    WHILE r7 # NIL DO
        CASE MatchNames (r7^.Names, word, 0) OF
            WholeName :
                keyword := r7;
                RETURN TRUE
        |   ShortName :
                IF r5 = NIL THEN
                    r5 := r7
                ELSE
                    error := v4 (37, word, LengthS (word));
                    RETURN FALSE
                END
        |   NoName :
        END;
        r7 := r7^.Next
    END;
    IF r5 # NIL THEN
        keyword := r5;
        RETURN TRUE
    ELSE
        error := v4 (4, word, LengthS (word));
        RETURN FALSE
    END
END FindKeyword;

(* Finds the argument that a program asks for. It must have one of these types. Acorn: 0E7B6 *)
PROCEDURE FindArgument (arguments : DecodedInformation; name : ARRAY OF CHAR; types :
    ArgumentTypeSet;
                        VAR keyword : KeywordP) : INTEGER;
VAR
    v4 : INTEGER;
    big44 : ArgumentName;
BEGIN
    IF NOT IsValid (arguments) THEN
        RETURN KeyError (0, "")
    END;
    CopyCC (name, big44);
    IF FindKeyword (ADR (big44 [0]), arguments^.Keywords, keyword, v4) THEN
        IF keyword^.Type IN types THEN
            RETURN 0
        END;
        RETURN KeyError (1, "")
    END;
    RETURN v4
END FindArgument;

(* Gets a value. If it is one that was wrong, returns its error, with the information that was
   kept. Acorn: 0E829 *)
PROCEDURE GetValue (arguments : DecodedInformation; VAR name : ARRAY OF CHAR; index : CARDINAL;
                    types : ArgumentTypeSet; VAR value : ValueR;
                    VAR information : InfoRec) : INTEGER;
VAR
    v4 : KeywordP;
    result : INTEGER;
BEGIN
    result := FindArgument (arguments, name, types, v4);
    IF result = 0 THEN
        IF index = 0 THEN
            RETURN KeyError (3, "")
        END;
        IF index > v4^.Quantity THEN
            RETURN KeyError (2, "")
        ELSE
            value := v4^.Values.Array^ [index - 1];
            IF v4^.Type = FileType THEN
                information := v4^.Values.Files^ [index - 1]
            END;
            RETURN value.Error
        END
    END;
    RETURN result
END GetValue;

(* Copies a string to a program's array, with a zero byte at the end if there is room.

   FAULT: for an array without any elements it writes that byte too. Acorn: 0E8A9 *)
PROCEDURE GiveText (string : String; VAR value : ARRAY OF CHAR; VAR length : CARDINAL) : INTEGER;
VAR
    i : CARDINAL;
BEGIN
    IF LengthS (string) > (HIGH (value) + 1) THEN
        RETURN NoRoomForResult (ArgumentUserFacility)
    END;
    FOR i := 0 TO HIGH (value) DO
        value [i] := string^ [i];
        IF string^ [i] = 0C THEN
            length := i;
            RETURN 0
        END
    END;
    length := HIGH (value) + 1;
    RETURN 0
END GiveText;

(* Gives back a string, unless it is NIL, and sets the variable to NIL. Acorn: 0E905 *)
PROCEDURE DisposeString (VAR string : String);
BEGIN
    IF string # NIL THEN
        Strings.Dispose (string);
        string := NIL
    END
END DisposeString;

(* Acorn: 0E91E *)
PROCEDURE Ok () : BOOLEAN;
BEGIN
    RETURN FirstError = 0
END Ok;

(* Remembers an error, unless there was one already. Acorn: 0E930 *)
PROCEDURE SetErrorWithText (code : CARDINAL; text : ARRAY OF CHAR);
BEGIN
    IF Ok () THEN
        IF WhoseText = ArgumentKeyFacility THEN
            FirstError := KeyError (code, text)
        ELSE
            FirstError := UserError (code, text)
        END
    END
END SetErrorWithText;

(* The same, for a message that has a word in it. Acorn: 0E964 *)
PROCEDURE SetErrorWithString (code : CARDINAL; string : String);
VAR
    v4 : ErrorProc;
BEGIN
    IF Ok () THEN
        IF WhoseText = ArgumentKeyFacility THEN
            v4 := ErrorProc (KeyError)
        ELSE
            v4 := ErrorProc (UserError)
        END;
        FirstError := v4 (code, ADR (string^ [0]), LengthS (string))
    END
END SetErrorWithString;

(* Remembers an error, unless there was one already. Acorn: 0E99B *)
PROCEDURE SetError (code : CARDINAL);
BEGIN
    SetErrorWithText (code, "")
END SetError;

(* Turns a string into a number. A wrong one is an error. Acorn: 0E9AD *)
PROCEDURE TakeNumber (VAR number : CARDINAL; string : String);
VAR
    v4 : InformationProc;
    v8 : ConvertProc;
    r6 : INTEGER;
BEGIN
    v8 := ConvertProc (StringToCardinal);
    r6 := v8 (ADR (number), string, LengthS (string));
    IF (r6 < 0) AND Ok () THEN
        v4 := InformationProc (SetErrorInformation);
        FirstError := v4 (r6, string, LengthS (string))
    END
END TakeNumber;

(* Starts to read a text. Acorn: 0E9EC *)
PROCEDURE Select (VAR text : ARRAY OF CHAR);
BEGIN
    Characters := ADR (text [0]);
    TextLength := LengthC (text);
    Offset := 0
END Select;

(* Acorn: 0EA08 *)
PROCEDURE ExtractFrom (text : ARRAY OF CHAR; start, end : CARDINAL) : String;
VAR
    v4 : String;
    r7 : String;
BEGIN
    v4 := CopyCS (text);
    r7 := ExtractSS (v4, start, end);
    DisposeString (v4);
    RETURN r7
END ExtractFrom;

(* Takes the next character. Acorn: 0EA2D *)
PROCEDURE Next (VAR c : CHAR) : BOOLEAN;
BEGIN
    LastOffset := Offset;
    IF Offset < TextLength THEN
        c := Characters^ [Offset];
        INC (Offset);
        RETURN TRUE
    END;
    c := 0C;
    RETURN FALSE
END Next;

(* Gets the next character without taking it. At the end sets it to zero and returns false.
   Acorn: 0EA56 *)
PROCEDURE Peek (VAR c : CHAR) : BOOLEAN;
BEGIN
    IF Offset < TextLength THEN
        c := Characters^ [Offset];
        RETURN TRUE
    END;
    c := 0C;
    RETURN FALSE
END Peek;

(* Puts back the character that was taken last. Acorn: 0EA78 *)
PROCEDURE Back;
BEGIN
    IF Escaped THEN
        Escaped := FALSE;
        Offset := LastOffset - 1
    ELSE
        Offset := LastOffset
    END
END Back;

(* Acorn: 0EA95 *)
PROCEDURE NextCapital (VAR c : CHAR) : BOOLEAN;
BEGIN
    IF Next (c) THEN
        c := CapitalCh (c);
        RETURN TRUE
    END;
    RETURN FALSE
END NextCapital;

(* Takes the next character, and a '\' in front of it. Acorn: 0EAB7 *)
PROCEDURE NextEscaped (VAR c : CHAR) : BOOLEAN;
BEGIN
    Escaped := FALSE;
    IF Next (c) THEN
        IF c = "\" THEN
            IF Next (c) THEN
                Escaped := TRUE;
                RETURN TRUE
            END;
            SetError (17);
            RETURN FALSE
        END;
        RETURN TRUE
    END;
    RETURN FALSE
END NextEscaped;

(* Acorn: 0EAF3 *)
PROCEDURE SkipSpace;
VAR
    ch : CHAR;
BEGIN
    WHILE Next (ch) AND In (ch, Spaces) DO
    END;
    Back
END SkipSpace;

(* Is this one of the characters that end a word? A ' ' stands for any space. Acorn: 0EB18 *)
PROCEDURE IsEnding (endings : ARRAY OF CHAR; c : CHAR) : BOOLEAN;
VAR
    v4 : CARDINAL;
BEGIN
    v4 := 0;
    IF In (c, Spaces) THEN
        c := " "
    END;
    RETURN FindC (endings, c, v4)
END IsEnding;

(* Allocates a record. If there is no room, sets the address to NIL and remembers the error, even
   if there was one already. Acorn: 0EB48 *)
PROCEDURE New (VAR address : ADDRESS; size : CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SystemAllocateHere (address, size);
    IF result < 0 THEN
        address := NIL;
        FirstError := result
    END
END New;

(* Acorn: 0EB66 *)
PROCEDURE Dispose (VAR address : ADDRESS);
BEGIN
    IF address # NIL THEN
        SystemDeallocate (address);
        address := NIL
    END
END Dispose;

(* Reads a word, and makes a string of it. Any of "endings" ends it, but isn't taken. It can also
   be in "<>", and then the '>' isn't taken either. The end of quotes is. A word can be empty
   only if it was in quotes. Returns FALSE, with NIL, if there is no word, or after an error.
   Acorn: 0EB7F *)
PROCEDURE ReadWord (noBrackets : BOOLEAN; endings : ARRAY OF CHAR; VAR word : String) : BOOLEAN;
VAR
    i : CARDINAL;
    ch : CHAR;
    buffer : ARRAY [0..255] OF CHAR;
BEGIN
    IF Next (ch) THEN
        IF (ch = '"') OR (ch = "'") THEN
            endings [0] := ch;
            endings [1] := 0C;
            Quoted := TRUE
        ELSIF (ch = "<") AND NOT noBrackets THEN
            endings [0] := ">";
            endings [1] := 0C;
            SkipSpace;
            Quoted := FALSE
        ELSE
            Back;
            Quoted := FALSE
        END
    ELSE
        Quoted := FALSE
    END;
    i := 0;
    WHILE NextEscaped (ch) AND (Escaped OR NOT IsEnding (endings, ch)) DO
        IF i <= 255 THEN
            buffer [i] := ch;
            INC (i)
        ELSE
            SetError (7)
        END
    END;
    Back;
    IF Quoted THEN
        IF NOT Next (ch) OR NOT IsEnding (endings, ch) THEN
            SetError (19)
        END
    END;
    IF Ok () AND (Quoted OR (i # 0)) THEN
        IF i <= 255 THEN
            buffer [i] := 0C
        END;
        word := CopyCS (buffer)
    ELSE
        word := NIL
    END;
    RETURN Ok () AND (word # NIL)
END ReadWord;

(* Acorn: 0EC8C *)
PROCEDURE ReadName (VAR keyword : KeywordR) : BOOLEAN;
VAR
    unused : CARDINAL;
BEGIN
    IF ReadWord (TRUE, "/, [", keyword.Names) THEN
    ELSE
        SetError (6)
    END;
    RETURN Ok ()
END ReadName;

(* Reads the options of a keyword, and an extension. Returns FALSE after an error. Acorn: 0ED82 *)
PROCEDURE ParseOptions (VAR keyword : KeywordR) : BOOLEAN;
VAR
    v4 : CHAR;
    r6 : OptionSet;
    v12 : Option;
    r5 : BOOLEAN;
    r4 : OptionSet;

    (* Reads the rest of an option that begins with this character.  FAULT: the string with a
       quantity isn't given back.  FAULT: this should also find "/R/3", which can't have more than
       one value. It looks at the type, but that isn't set until all the options have been read.
       Acorn: 0ECAD *)
    PROCEDURE ReadOption (c : CHAR; VAR option : Option; VAR keyword : KeywordR) : BOOLEAN;
    VAR
                v4 : CARDINAL;
                v8 : CARDINAL;
                unused : CARDINAL;
                text : String;
    BEGIN
                v4 := 0;
                IF FindC ("AKPNSICBELR", c, v4) THEN
                    option := VAL (Option, v4)
                ELSIF c = "?" THEN
                    option := OptionQuantity;
                    keyword.Parsing.MaximumQuantity := 10000
                ELSIF (c = "=") OR ("0" <= c) AND (c <= "9") THEN
                    option := OptionQuantity;
                    IF c = "=" THEN
                        keyword.Parsing.ExactQuantityRequired := TRUE;
                        IF NOT Next (c) THEN
                            SetError (10)
                        END
                    END;
                    Back;
                    IF ReadWord (TRUE, "/, [", text) THEN
                        TakeNumber (v8, text)
                    ELSE
                        SetError (10)
                    END;
                    IF NOT Ok () THEN
                        v8 := 1
                    END;
                    WITH keyword.Parsing DO
                        IF v8 > 10000 THEN
                            SetError (11);
                            v8 := 1
                        END;
                        MaximumQuantity := v8
                    END;
                    Back;
                    IF (keyword.Type = RestType) AND (keyword.Parsing.MaximumQuantity # 1) THEN
                        SetError (39)
                    END
                ELSE
                    SetError (8)
                END;
                RETURN Ok ()
    END ReadOption;

BEGIN
    r6 := OptionSet{};
    r5 := FALSE;
    WHILE Ok () AND Next (v4) AND (v4 = "/") DO
        IF NextCapital (v4) THEN
            IF ReadOption (v4, v12, keyword) THEN
                IF v12 IN r6 THEN
                    SetError (15)
                ELSE
                    INCL (r6, v12);
                    IF v12 IN OptionSet{OptionI, OptionC, OptionB, OptionE, OptionL, OptionR} THEN
                        IF r5 THEN
                            SetError (9)
                        ELSE
                            r5 := TRUE
                        END
                    END
                END
            END
        ELSE
            SetError (8)
        END
    END;
    Back;
    r4 := r6 * OptionSet{OptionI, OptionC, OptionB, OptionE, OptionL, OptionR};
    WITH keyword DO
        IF OptionS IN r6 THEN
            r6 := r6 + OptionSet{OptionN};
            keyword.Parsing.MaximumQuantity := 0;
            keyword.Parsing.ExactQuantityRequired := TRUE
        END;
        IF OptionN IN r6 THEN
            r6 := r6 + OptionSet{OptionP}
        END;
        IF OptionP IN r6 THEN
            r6 := r6 + OptionSet{OptionK}
        END;
        Parsing.KeywordNeeded := OptionK IN r6;
        Parsing.PresenceMatters := OptionP IN r6;
        Parsing.CanHaveNo := OptionN IN r6;
        IF OptionA IN r6 THEN
            Parsing.MinimumQuantity := 1
        END;
        IF Parsing.MaximumQuantity = 0 THEN
            Type := StateType
        ELSIF OptionI IN r4 THEN
            Type := IntegerType
        ELSIF OptionC IN r4 THEN
            Type := CardinalType
        ELSIF OptionB IN r4 THEN
            Type := BooleanType
        ELSIF OptionE IN r4 THEN
            Type := FileType;
            IF Peek (v4) AND (v4 = "-") AND ReadWord (TRUE, "/, [", Parsing.Extension) THEN
            END
        ELSIF OptionL IN r4 THEN
            Type := LiteralType
        ELSIF OptionR IN r4 THEN
            Type := RestType
        END
    END;
    RETURN Ok ()
END ParseOptions;

(* Adds to a keyword the value that a string says. One that is wrong is added too, with its error.
   The program finds out about that when it asks for the value. The string is given back.
   Acorn: 0EEEC *)
PROCEDURE AddFromString (VAR keyword : KeywordR; VAR string : String);
VAR
    result : INTEGER;
    big8 : ValueR;
    big28 : InfoRec;
    buffer : ARRAY [0..255] OF CHAR;
    v20 : CARDINAL;
    text : String;
BEGIN
    big8.Error := 0;
    CASE keyword.Type OF
        BooleanType :
            big8.Error := StringToBoolean (big8.BooleanValue, string^)
    |   IntegerType :
            big8.Error := StringToInteger (big8.IntegerValue, string^)
    |   CardinalType :
            big8.Error := StringToCardinal (big8.CardinalValue, string^)
    |   FileType :
            IF (keyword.Parsing.Extension = NIL) OR IsEnding (string^, "-") THEN
                text := string;
                string := NIL
            ELSE
                text := ConcatSS (string, keyword.Parsing.Extension);
                DisposeString (string)
            END;
            CopySC (text, buffer);
            DisposeString (text);
            result := ExpandForPanos (buffer, InfoProc (AddFile), ADR (keyword), FALSE);
            IF result > 0 THEN
                RETURN
            ELSE
                IF result = 0 THEN
                    IF IsWild (buffer) THEN
                        result := UserError (42, buffer)
                    ELSE
                        result := UserError (41, buffer)
                    END
                END;
                big8.StringValue := CopyCS (buffer);
                big8.Error := result
            END
    |   RestType .. StringType :
            big8.StringValue := string;
            string := NIL
    END;
    DisposeString (string);
    IF Ok () THEN
        IF big8.Error < 0 THEN
            IF GetErrorInformation (buffer, v20, big8.Error) < 0 THEN
            END;
            IF keyword.Type IN ArgumentTypeSet{FileType, RestType, LiteralType, StringType} THEN
                DisposeString (big8.StringValue)
            END;
            big8.StringValue := CopyCS (buffer)
        END;
        AddValue (keyword, big8, big28)
    END
END AddFromString;

(* Adds one of the files that a pattern matches. Acorn: 0F081 *)
PROCEDURE AddFile (name : ARRAY OF CHAR; information : InfoRec; argument : WORD) : INTEGER;
VAR
    big8 : ValueR;
    keyword : KeywordP;
BEGIN
    keyword := KeywordP (argument);
    big8.Error := 0;
    big8.StringValue := CopyCS (name);
    AddValue (keyword^, big8, information);
    RETURN FirstError
END AddFile;

(* Puts a value in the next place.

   FAULT: if a default was there, its string isn't given back. Acorn: 0F0C4 *)
PROCEDURE AddValue (VAR keyword : KeywordR; value : ValueR; VAR information : InfoRec);
VAR
    v4 : FilesPtr;
BEGIN
    IF keyword.Parsing.NextArgumentIndex >= keyword.Quantity THEN
        keyword.Quantity := keyword.Parsing.NextArgumentIndex + 1
    END;
    IF keyword.Quantity > keyword.Parsing.MaximumQuantity THEN
        SetErrorWithString (23, keyword.Names)
    ELSE
        IF keyword.Parsing.NextArgumentIndex >= keyword.Values.Size THEN
            Grow (keyword)
        END;
        IF NOT Ok () THEN
        ELSE
            keyword.Values.Array^ [keyword.Parsing.NextArgumentIndex] := value;
            v4 := keyword.Values.Files;
            IF keyword.Type = FileType THEN
                keyword.Values.Files^ [keyword.Parsing.NextArgumentIndex] := information
            END;
            INC (keyword.Parsing.NextArgumentIndex)
        END
    END
END AddValue;

(* Makes room for more values.

   FAULT: if there is room for only one of the two arrays, that one is lost. Acorn: 0F14B *)
PROCEDURE Grow (VAR keyword : KeywordR);
VAR
    v4 : ValuesPtr;
    v8 : FilesPtr;
    i : CARDINAL;
    r5 : CARDINAL;
BEGIN
    WITH keyword.Values DO
        IF Size = 0 THEN
            r5 := 1
        ELSE
            r5 := Size + 4
        END;
        New (v4, r5 * 8);
        IF Ok () AND (keyword.Type = FileType) THEN
            New (v8, r5 * 28)
        END;
        IF NOT Ok () THEN
        ELSE
            i := 0;
            WHILE i < r5 DO
                v4^ [i].StringValue := NIL;
                INC (i)
            END;
            i := 0;
            WHILE i < Size DO
                v4^ [i] := Array^ [i];
                IF keyword.Type = FileType THEN
                    v8^ [i] := Files^ [i]
                END;
                INC (i)
            END;
            Dispose (Array);
            Array := v4;
            Size := r5;
            IF keyword.Type = FileType THEN
                Dispose (Files);
                Files := v8
            END
        END
    END
END Grow;

(* Gives back all the values. For one that was wrong, the content is a string, whatever its type.
   Acorn: 0F200 *)
PROCEDURE RemoveValues (VAR keyword : KeywordR);
VAR
    i : CARDINAL;
    r4 : BOOLEAN;
BEGIN
    WITH keyword DO
        r4 := Type IN ArgumentTypeSet {FileType, RestType, LiteralType, StringType};
        i := 0;
        WHILE i < Values.Size DO
            WITH Values.Array^ [i] DO
                IF r4 OR (Error < 0) THEN
                    DisposeString (StringValue)
                END
            END;
            INC (i)
        END;
        Dispose (Values.Array);
        IF Type = FileType THEN
            Dispose (Values.Files)
        END;
        Values.Size := 0
    END
END RemoveValues;

(* Reads the default values, if there are any. The first value that the user gives will replace the
   first of them, and any that it doesn't replace stay. Acorn: 0F256 *)
PROCEDURE ParseDefaults (VAR keyword : KeywordR) : BOOLEAN;
VAR
    ch : CHAR;
    text : String;
    buffer : ARRAY [0..7] OF CHAR;
BEGIN
    IF Next (ch) AND (ch = "[") THEN
        IF keyword.Parsing.ExactQuantityRequired THEN
            SetError (22);
            RETURN FALSE
        END;
        REPEAT
            SkipSpace;
            IF ReadWord (TRUE, ", ]", text) THEN
                AddFromString (keyword, text)
            END;
            DisposeString (text)
        UNTIL NOT Ok () OR NOT Next (ch) OR (ch = "]");
        IF ch # "]" THEN
            SetError (16)
        END
    ELSE
        Back
    END;
    keyword.Parsing.NextArgumentIndex := 0;
    RETURN Ok ()
END ParseDefaults;

(* Copies a keyword to the heap, at the end of a list. Acorn: 0F2F9 *)
PROCEDURE AddKeyword (decoded : DecodedInformation; VAR keyword : KeywordR);
VAR
    new : KeywordP;

    PROCEDURE Append (VAR list : KeywordP);
    BEGIN
                    IF list = NIL THEN
                        list := new
                    ELSE
                        Append (list^.Next)
                    END
    END Append;

BEGIN
    New (new, 68);
    IF Ok () THEN
        new^ := keyword;
        Append (decoded^.Keywords)
    END
END AddKeyword;

(* If there is an error, the arguments stay as they were. Acorn: 0FA73 *)
PROCEDURE Decode (VAR arguments : DecodedInformation; VAR keys, text : ARRAY OF CHAR) : INTEGER;
VAR
    decoded : DecodedInformation;
    v8 : INTEGER;

    (* Reads a whole key string. Returns FALSE after an error.  FAULT: after an error in a
       keyword, its names, and its values if it was the options that were wrong, are lost.
       Acorn: 0F325 *)
    PROCEDURE ParseKeys () : BOOLEAN;
    VAR
                big68 : KeywordR;
                ch : CHAR;
    BEGIN
                WhoseText := ArgumentKeyFacility;
                Select (keys);
                SkipSpace;
                REPEAT
                    WITH big68 DO
                        Next := NIL;
                        Names := NIL;
                        Quantity := 0;
                        Type := StringType;
                        Present := FALSE;
                        State := FALSE;
                        WITH Values DO
                            Size := 0;
                            Array := NIL;
                            Files := NIL
                        END;
                        WITH Parsing DO
                            KeywordNeeded := FALSE;
                            PresenceMatters := FALSE;
                            CanHaveNo := FALSE;
                            Extension := NIL;
                            MinimumQuantity := 0;
                            MaximumQuantity := 1;
                            ExactQuantityRequired := FALSE;
                            NextArgumentIndex := 0
                        END
                    END;
                    IF ReadName (big68) AND ParseOptions (big68) THEN
                        IF ParseDefaults (big68) THEN
                            AddKeyword (decoded, big68)
                        ELSE
                            RemoveValues (big68)
                        END
                    END;
                    IF Next (ch) AND (ch # ",") AND NOT In (ch, Spaces) THEN
                        SetError (5)
                    END;
                    WHILE Next (ch) AND ((ch = ",") OR In (ch, Spaces)) DO
                    END;
                    Back
                UNTIL (ch = 0C) OR NOT Ok ();
                RETURN Ok ()
    END ParseKeys;

    (* Reads what the user typed. Returns FALSE after an error.  FAULT: for a comma at the end,
       the error should be NothingAfterComma. The one there is needs a word, and there is none.
       Acorn: 0F70E *)
    PROCEDURE ParseText () : BOOLEAN;
    VAR
                start : CARDINAL;
                word : String;
                keyword : KeywordP;
                next : KeywordP;
                v20 : CHAR;
                r7 : BOOLEAN;

        (* Finds the keyword that a word names, which can have "no" in front. If "mark" is TRUE,
           the keyword is marked as given.  FAULT: every keyword can have "no", and not only those
           with option N. Acorn: 0F40E *)
        PROCEDURE Find (word : String; mark : BOOLEAN; VAR keyword : KeywordP; VAR error :
            INTEGER) : BOOLEAN;
        VAR
                            v4 : INTEGER;
                            v8 : INTEGER;
        BEGIN
                            IF FindKeyword (word, decoded^.Keywords, keyword, v8) THEN
                                IF mark THEN
                                    keyword^.Present := TRUE;
                                    keyword^.State := TRUE
                                END;
                                RETURN TRUE
                            END;
                            IF (CapitalCh (word^ [0]) = "N") AND (CapitalCh (word^ [1]) = "O") AND
                                FindKeyword
                                (String (CARDINAL (word) + 2), decoded^.Keywords, keyword, v4)
                                    THEN
                                IF mark THEN
                                    keyword^.Present := TRUE;
                                    keyword^.State := FALSE
                                END;
                                RETURN TRUE
                            END;
                            error := v8;
                            RETURN FALSE
        END Find;

        (* Makes the word all the text for a keyword with option L or R.  FAULT: the word that was
           there isn't given back. Acorn: 0F499 *)
        PROCEDURE TakeText (type : TypeOfArgument; VAR text : String);
        VAR
                            v4 : KeywordP;
                            r7 : CARDINAL;
                            v12 : String;
                            r6 : CARDINAL;
                            v20 : INTEGER;
                            ch : CHAR;
                            r5 : BOOLEAN;
        BEGIN
                            IF type = RestType THEN
                                text := ExtractSS (Characters, start, TextLength);
                                Offset := TextLength
                            ELSE
                                Offset := start;
                                SkipSpace;
                                start := Offset;
                                r5 := FALSE;
                                r7 := 0;
                                v12 := NIL;
                                LOOP
                                    DisposeString (v12);
                                    r6 := Offset;
                                    SkipSpace;
                                    IF Next (ch) THEN
                                    INC (r7);
                                    IF ch = "-" THEN
                                        IF ReadWord (TRUE, "  ", v12) AND Find (v12, FALSE, v4,
                                            v20) THEN
                                            Offset := r6;
                                            DEC (r7);
                                            EXIT
                                        END
                                    ELSIF (ch = "'") OR (ch = '"') THEN
                                        Back;
                                        IF ReadWord (TRUE, "  ", v12) THEN
                                            r5 := Quoted
                                        END
                                    END
                                    ELSE
                                        EXIT
                                    END
                                END;
                                DisposeString (v12);
                                IF r5 AND (r7 = 1) THEN
                                    INC (start);
                                    DEC (r6)
                                END;
                                text := ExtractSS (Characters, start, r6)
                            END
        END TakeText;

        (* The word came after a '-'. If it names a keyword, makes that the one for the next
           value, and the word its value. If not, returns FALSE, perhaps with an error. When the
           keyword before it takes text, though, the word is only part of that.  FAULT: after
           "-noname", the copy of the word isn't given back. Acorn: 0F567 *)
        PROCEDURE TakeKeyword (report : BOOLEAN) : BOOLEAN;
        VAR
                            text : String;
                            v8 : INTEGER;
                            ch : CHAR;
                            r7 : CARDINAL;
        BEGIN
                            IF Quoted THEN
                                RETURN FALSE
                            END;
                            text := CopySS (word);
                            IF text = NIL THEN
                                RETURN FALSE
                            END;
                            IF Find (text, TRUE, keyword, v8) THEN
                                start := Offset;
                                IF keyword^.Type IN ArgumentTypeSet {RestType, LiteralType} THEN
                                    DisposeString (text);
                                    TakeText (keyword^.Type, word);
                                    RETURN TRUE
                                END;
                                IF keyword^.State = FALSE THEN
                                    keyword^.Parsing.NextArgumentIndex := 0;
                                    DisposeString (word);
                                    RETURN TRUE
                                END;
                                DisposeString (word);
                                SkipSpace;
                                r7 := Offset;
                                SkipSpace;
                                IF Next (ch) AND (ch = "-") AND Peek (ch) AND (("0" > ch) OR (ch >
                                    "9"))
                                    THEN
                                    Offset := r7
                                ELSIF keyword^.Parsing.NextArgumentIndex >=
                                    keyword^.Parsing.MaximumQuantity THEN
                                    Offset := r7
                                ELSE
                                    Back;
                                    IF ReadWord (TRUE, ", ", word) THEN
                                    END
                                END;
                                DisposeString (text);
                                RETURN TRUE
                            END;
                            IF (keyword # NIL) AND (keyword^.Type IN ArgumentTypeSet {RestType,
                                LiteralType}) THEN
                                DisposeString (text);
                                TakeText (keyword^.Type, word);
                                RETURN TRUE
                            ELSE
                                DisposeString (text);
                                IF report THEN
                                    FirstError := v8
                                END;
                                RETURN FALSE
                            END
        END TakeKeyword;

        (* Skips the keywords that need a name. Acorn: 0F6AB *)
        PROCEDURE SkipNamed (VAR keyword : KeywordP);
        BEGIN
                            WHILE (keyword # NIL) AND keyword^.Parsing.KeywordNeeded DO
                                keyword := keyword^.Next
                            END
        END SkipNamed;

        (* Checks that every keyword has enough values. Acorn: 0F6C9 *)
        PROCEDURE CheckQuantities (keywords : KeywordP);
        BEGIN
                            WHILE keywords # NIL DO
                                IF keywords^.Present AND NOT keywords^.State THEN
                                    keywords^.Quantity := 0
                                END;
                                IF keywords^.Quantity < keywords^.Parsing.MinimumQuantity THEN
                                    SetErrorWithString (26, keywords^.Names)
                                END;
                                IF keywords^.Parsing.ExactQuantityRequired AND (keywords^.Quantity
                                    <
                                    keywords^.Parsing.MaximumQuantity) THEN
                                    SetErrorWithString (27, keywords^.Names)
                                END;
                                keywords := keywords^.Next
                            END
        END CheckQuantities;

    BEGIN
                WhoseText := ArgumentUserFacility;
                Select (text);
                next := decoded^.Keywords;
                SkipNamed (next);
                IF Peek (v20) THEN
                END;
                start := Offset;
                word := NIL;
                r7 := FALSE;
                WHILE v20 # 0C DO
                    IF NOT r7 THEN
                        keyword := next
                    END;
                    SkipSpace;
                    IF Next (v20) AND (v20 = "-") AND Peek (v20) AND (("0" > v20) OR (v20 > "9"))
                        THEN
                        IF NOT ReadWord (TRUE, ", ", word) OR NOT TakeKeyword (TRUE) THEN
                            SetErrorWithString (30, word)
                        ELSIF r7 THEN
                            SetError (38)
                        END
                    ELSE
                        Back;
                        IF (keyword # NIL) AND (keyword^.Type IN ArgumentTypeSet{RestType,
                            LiteralType})
                            THEN
                            TakeText (keyword^.Type, word)
                        ELSIF ReadWord (TRUE, ", ", word) THEN
                        END
                    END;
                    IF keyword = NIL THEN
                        SetErrorWithString (24, word);
                        RETURN FALSE
                    END;
                    IF Ok () AND (word # NIL) THEN
                        AddFromString (keyword^, word)
                    END;
                    DisposeString (word);
                    start := Offset;
                    SkipSpace;
                    IF Next (v20) AND (v20 = ",") THEN
                        r7 := TRUE
                    ELSE
                        r7 := FALSE;
                        IF keyword^.Parsing.KeywordNeeded THEN
                        ELSE
                            next := keyword^.Next;
                            SkipNamed (next)
                        END;
                        Back
                    END;
                    SkipSpace;
                    IF Peek (v20) THEN
                    END
                END;
                IF r7 THEN
                    SetErrorWithString (24, word)
                END;
                IF (next # NIL) AND (next^.Type = RestType) AND (start # Offset) THEN
                    TakeText (RestType, word);
                    IF Ok () AND (word # NIL) THEN
                        AddFromString (next^, word)
                    END
                END;
                CheckQuantities (decoded^.Keywords);
                RETURN Ok ()
    END ParseText;

    (* There was an error in what the user typed. If they wanted help, or to know which version of
       the program this is, changes the error to one that says so. Looking makes errors of its
       own, which would replace the information of the first one. So that is kept here, and put
       back. Acorn: 0F8AD *)
    PROCEDURE LookForHelp ();
    VAR
                v4 : String;
                v8 : KeywordP;
                v12 : KeywordP;
                v16 : KeywordP;
                ch : CHAR;
                r7 : BOOLEAN;
                v28 : INTEGER;
                r6 : BOOLEAN;
                r5 : CARDINAL;
                result : INTEGER;
                v44 : CARDINAL;
                v48 : INTEGER;
                buffer : ARRAY [0..255] OF CHAR;
    BEGIN
                result := FirstError;
                r5 := CARDINAL (FirstError) DIV 10000000H MOD 8;
                IF (r5 >= 1) AND (r5 <= 5) THEN
                    v48 := GetErrorInformation (buffer, v44, FirstError)
                ELSE
                    r5 := 0
                END;
                r6 := FALSE;
                r7 := FALSE;
                FirstError := 0;
                v4 := CopyCS ("HELP");
                IF NOT FindKeyword (v4, decoded^.Keywords, v12, v28) THEN
                    v12 := NIL
                END;
                DisposeString (v4);
                v4 := CopyCS ("IDENTIFY");
                IF NOT FindKeyword (v4, decoded^.Keywords, v16, v28) THEN
                    v16 := NIL
                END;
                DisposeString (v4);
                IF (v12 = NIL) AND (v16 = NIL) THEN
                ELSE
                    Select (text);
                    REPEAT
                        SkipSpace;
                        IF Next (ch) AND (ch # "-") THEN
                            Back
                        END;
                        IF ReadWord (TRUE, ", ", v4) THEN
                            IF FindKeyword (v4, decoded^.Keywords, v8, v28) THEN
                                IF v8 = v12 THEN
                                    r6 := TRUE
                                ELSIF v8 = v16 THEN
                                    r7 := TRUE
                                END
                            END;
                            DisposeString (v4)
                        END;
                        SkipSpace;
                        IF Next (ch) AND (ch = ",") THEN
                            SkipSpace
                        ELSE
                            Back
                        END
                    UNTIL ch = 0C
                END;
                IF r6 THEN
                    IF r7 THEN
                        FirstError := UserError (21, "")
                    ELSE
                        FirstError := UserError (31, "")
                    END
                ELSIF r7 THEN
                    FirstError := UserError (32, "")
                ELSIF (r5 # 0) AND (v48 >= 0) THEN
                    FirstError := SetErrorInformation (result, buffer)
                ELSE
                    FirstError := result
                END
    END LookForHelp;

    (* Counts the values that are wrong. Acorn: 0FA38 *)
    PROCEDURE CountWrong (decoded : DecodedInformation) : INTEGER;
    VAR
                i : CARDINAL;
                r6 : KeywordP;
                r5 : CARDINAL;
    BEGIN
                r5 := 0;
                r6 := decoded^.Keywords;
                WHILE r6 # NIL DO
                    FOR i := 1 TO r6^.Quantity DO
                        IF r6^.Values.Array^ [i - 1].Error < 0 THEN
                            INC (r5)
                        END
                    END;
                    r6 := r6^.Next
                END;
                RETURN r5
    END CountWrong;

BEGIN
    FirstError := 0;
    WhoseText := ArgumentKeyFacility;
    New (decoded, 12);
    IF Ok () THEN
        WITH decoded^ DO
            Validity := ValidPassword;
            Keywords := NIL
        END;
        IF ParseKeys () THEN
            IF ParseText () THEN
                arguments := decoded;
                RETURN CountWrong (decoded)
            END;
            LookForHelp
        END
    END;
    v8 := Forget (decoded);
    RETURN FirstError
END Decode;

(* Gives back all that Decode made. Acorn: 0FAD0 *)
PROCEDURE Forget (arguments : DecodedInformation) : INTEGER;
VAR
    v4 : KeywordP;
    r7 : KeywordP;
BEGIN
    IF IsValid (arguments) THEN
        v4 := arguments^.Keywords;
        WHILE v4 # NIL DO
            DisposeString (v4^.Names);
            RemoveValues (v4^);
            r7 := v4^.Next;
            Dispose (v4);
            v4 := r7
        END;
        arguments^.Validity := "David";
        Dispose (arguments);
        RETURN 0
    END;
    RETURN KeyError (0, "")
END Forget;

(* The arguments can be NIL. Then there are only global strings. Acorn: 0FEA2 *)
PROCEDURE SubstituteIn (VAR result : ARRAY OF CHAR; VAR length : CARDINAL; text : ARRAY OF CHAR;
                        arguments : DecodedInformation) : INTEGER;
VAR
    keyword : KeywordP;
    v8 : CHAR;
    done : CARDINAL;
    wordStart : CARDINAL;
    buffer : ARRAY [0..255] OF CHAR;
    valueLength : CARDINAL;
    line : String;
    total : CARDINAL;
    v36 : String;
    big44 : ArgumentName;
    noExtension : BOOLEAN;
    r7 : BOOLEAN;
    r6 : BOOLEAN;
    unused56 : CARDINAL;

    (* Gets the name from what was in "<>", and whether there is a '-' in front. It ends at a
       space. Acorn: 0FB22 *)
    PROCEDURE GetName (VAR name : ARRAY OF CHAR; word : String);
    VAR
                i : CARDINAL;
                v8 : CARDINAL;
                unused : CARDINAL;
    BEGIN
                i := 0;
                WHILE word^ [i] = " " DO
                    INC (i)
                END;
                IF word^ [i] = "-" THEN
                    INC (i);
                    noExtension := TRUE
                ELSE
                    noExtension := FALSE
                END;
                v8 := i;
                IF FindS (word, " ", v8) OR (i # 0) THEN
                    ExtractCC (word^, i, v8, name)
                ELSE
                    CopySC (word, name)
                END
    END GetName;

    (* Adds the part of the line before the word, and then what is in the buffer. Acorn: 0FB83 *)
    PROCEDURE Add ();
    VAR
                text : String;
                i : CARDINAL;
                r6 : CARDINAL;
                v16 : CARDINAL;
                r5 : String;
                r4 : CARDINAL;
                ch : CHAR;
    BEGIN
                r6 := 0;
                IF wordStart > done THEN
                    r4 := wordStart - done;
                    text := Strings.New (r4);
                    v16 := Offset;
                    Offset := done;
                    i := 0;
                    WHILE (Offset < wordStart) AND NextEscaped (ch) DO
                        text^ [i] := ch;
                        INC (i)
                    END;
                    Escaped := FALSE;
                    IF i < r4 THEN
                        r5 := ExtractSS (text, 0, i);
                        Dispose (text);
                        text := r5
                    END;
                    Offset := v16;
                    INC (r6, i);
                    r5 := ConcatSS (line, text);
                    DisposeString (text);
                    DisposeString (line);
                    line := r5
                END;
                IF buffer [0] # 0C THEN
                    INC (r6, LengthC (buffer));
                    text := ConcatSC (line, buffer);
                    DisposeString (line);
                    line := text
                END;
                INC (total, r6);
                IF total > (HIGH (result) + 1) THEN
                    FirstError := NoRoomForResult (ArgumentUserFacility)
                END
    END Add;

    (* Adds the values of a keyword, and its name if it has option P. One that is wrong is an
       error, and ends that. Acorn: 0FC55 *)
    PROCEDURE AddValues (keyword : KeywordP);
    VAR
                i : CARDINAL;
                v8 : CARDINAL;
                length : CARDINAL;
                result : INTEGER;
                big8 : ValueR;
    BEGIN
                IF keyword^.Parsing.PresenceMatters AND keyword^.Present THEN
                    buffer [0] := "-";
                    IF keyword^.State THEN
                        buffer [1] := 0C
                    ELSE
                        buffer [1] := "N";
                        buffer [2] := "o";
                        buffer [3] := 0C
                    END;
                    ConcatCC (buffer, keyword^.Names^, buffer);
                    i := 0;
                    IF FindC (buffer, "=", i) THEN
                        buffer [i] := 0C
                    END;
                    IF (keyword^.Quantity # 0) AND (keyword^.Type # StateType) THEN
                        i := LengthC (buffer);
                        buffer [i] := " ";
                        buffer [i + 1] := 0C
                    END;
                    Add;
                    done := Offset
                END;
                IF (keyword^.Quantity = 0) OR (keyword^.Type = StateType) OR
                    keyword^.Parsing.PresenceMatters AND NOT keyword^.Present THEN
                    buffer [0] := 0C;
                    Add;
                    done := Offset
                ELSE
                    FOR i := 1 TO keyword^.Quantity DO
                        big8 := keyword^.Values.Array^ [i - 1];
                        IF big8.Error < 0 THEN
                            FirstError := SetErrorInformation (big8.Error, big8.StringValue^);
                            RETURN
                        END;
                        CASE keyword^.Type OF
                            RestType .. StringType :
                                CopySC (big8.StringValue, buffer)
                        |   FileType :
                                v8 := 0;
                                IF noExtension AND FindS (big8.StringValue, "-", v8) THEN
                                    ExtractCC (big8.StringValue^, 0, v8, buffer)
                                ELSE
                                    CopySC (big8.StringValue, buffer)
                                END
                        |   CardinalType :
                                result := CardinalToString (buffer, valueLength,
                                    big8.CardinalValue,
                                    10)
                        |   IntegerType :
                                result := IntegerToString (buffer, valueLength, big8.IntegerValue,
                                    10)
                        |   BooleanType :
                                result := BooleanToString (buffer, valueLength, big8.BooleanValue)
                        END;
                        IF i < keyword^.Quantity THEN
                            length := LengthC (buffer);
                            IF length <= 255 THEN
                                IF keyword^.Type # LiteralType THEN
                                    buffer [length] := ",";
                                    INC (length)
                                END;
                                IF length <= 255 THEN
                                    buffer [length] := " ";
                                    INC (length)
                                END;
                                IF length <= 255 THEN
                                    buffer [length] := 0C
                                END
                            END
                        END;
                        Add;
                        done := Offset
                    END
                END
    END AddValues;

BEGIN
    line := CopyCS ("");
    total := 0;
    done := 0;
    FirstError := 0;
    r6 := IsValid (arguments);
    WhoseText := ArgumentUserFacility;
    Select (text);
    REPEAT
        buffer [0] := 0C;
        SkipSpace;
        wordStart := Offset;
        r7 := Peek (v8) AND (v8 = "<");
        IF ReadWord (FALSE, ", <", v36) THEN
            IF r7 THEN
                SkipSpace;
                IF NOT Next (v8) OR (v8 # ">") THEN
                    FirstError := UserError (34, "")
                ELSE
                    GetName (big44, v36);
                    IF r6 THEN
                        IF FindArgument (arguments, big44, ArgumentTypeSet{StateType, IntegerType,
                            CardinalType, BooleanType, FileType, RestType, LiteralType,
                            StringType}, keyword) >= 0 THEN
                        IF noExtension AND (keyword^.Type # FileType) THEN
                            FirstError := KeyError (36, "")
                        END;
                        AddValues (keyword)
 END
                    ELSIF NOT noExtension AND (GetGlobalString (buffer, valueLength, big44) >= 0)
                        THEN
                        Add
                    ELSE
                        FirstError := UserError (33, big44)
                    END;
                    done := Offset
                END
            END;
            DisposeString (v36)
        END;
        SkipSpace;
        IF Next (v8) AND ((v8 = ",") OR In (v8, Spaces)) THEN
        ELSE
            Back
        END
    UNTIL (v8 = 0C) OR NOT Ok ();
    IF (FirstError < 0) AND (CARDINAL (FirstError) MOD 100000H = CARDINAL (UserError (19, "")) MOD
        100000H) THEN
        FirstError := 0
    END;
    IF Ok () THEN
        wordStart := Offset;
        buffer [0] := 0C;
        Add;
        FirstError := GiveText (line, result, length)
    END;
    DisposeString (line);
    RETURN FirstError
END SubstituteIn;

(* If there is an error, *arguments stays as it was. Acorn: 10073 *)
PROCEDURE DecodeInit( VAR DecodedArguments : DecodedInformation ;
                      KeyString : ARRAY OF CHAR ;
                      ArgumentString : ARRAY OF CHAR ) : INTEGER ;
BEGIN
    RETURN Decode (DecodedArguments, KeyString, ArgumentString)
END DecodeInit;

(* Works out the program's arguments, and does what the usual ones say. For help, calls the
   program's procedure "help" with the error stream as the output, and ends the program.
   "identity" is written if the user wants to know which version it is. Acorn: 10103 *)
PROCEDURE ArgumentInit(VAR DecodedArguments : DecodedInformation;
                       KeyString : ARRAY OF CHAR;
                       InputWanted : BOOLEAN;
                       OutputWanted : BOOLEAN;
                       Identification : ARRAY OF CHAR;
                       HelpProcedure  : PROC         ) : INTEGER;
VAR
    big256 : ARRAY [0..255] OF CHAR;
    v8 : String;
    r7 : INTEGER;
    v16 : CARDINAL;
    v20 : CARDINAL;
    r6 : String;

    (* Writes a message to the error stream, after the program's name. Acorn: 100B7 *)
    PROCEDURE WriteMessage (text : ARRAY OF CHAR);
    VAR
                v4 : CARDINAL;
                buffer : ARRAY [0..255] OF CHAR;
    BEGIN
                IF NOT Start () THEN
                ELSE
                    v4 := FileName (buffer);
                    Text (buffer);
                    Text (": ");
                    Text (text);
                    Line
                END
    END WriteMessage;

BEGIN
    v8 := CopyCS (KeyString);
    r6 := ConcatSC (v8, " ERRor/K[Error:] CONTrol/K[Control:]");
    DisposeString (v8);
    v8 := r6;
    r6 := ConcatSC (v8, " Abandon/S Confirm/S Force/S Verbose=Verbosity/K/N/C[3]");
    DisposeString (v8);
    v8 := r6;
    IF InputWanted THEN
        r6 := ConcatSC (v8, " INput=FROM[Input:]");
        DisposeString (v8);
        v8 := r6
    END;
    IF OutputWanted THEN
        r6 := ConcatSC (v8, " OUTput=TO/K[Output:]");
        DisposeString (v8);
        v8 := r6
    END;
    r6 := ConcatSC (v8, " IDentify/S HELP/S");
    DisposeString (v8);
    v8 := r6;
    v16 := Arguments (big256);
    r7 := Decode (DecodedArguments, v8^, big256);
    DisposeString (v8);
    IF r7 < 0 THEN
    ELSE
        r7 := GetStringArg (big256, v20, "Error", 1, DecodedArguments);
        IF r7 >= 0 THEN
            r7 := FindOutput (big256);
            IF r7 >= 0 THEN
                r7 := SetErrorStream (CARDINAL (r7))
            END;
            IF r7 < 0 THEN
                WriteMessage ("can't set error stream")
            END
        END;
        IF r7 >= 0 THEN
            r7 := GetStringArg (big256, v20, "Control", 1, DecodedArguments);
            IF r7 >= 0 THEN
                r7 := FindInput (big256);
                IF r7 >= 0 THEN
                    r7 := SetControlStream (CARDINAL (r7))
                END;
                IF r7 < 0 THEN
                    WriteMessage ("can't set control stream")
                END
            END
        END
    END;
    IF HelpRequired (DecodedArguments, r7) THEN
        IF IdentifyRequired (DecodedArguments, r7) THEN
            WriteMessage (Identification)
        END;
        r7 := SelectOutput (ErrorStream ());
        CallHelpProc (HelpProcedure);
        Stop (0)
    END;
    IF IdentifyRequired (DecodedArguments, r7) THEN
        WriteMessage (Identification)
    END;
    IF r7 < 0 THEN
        RETURN r7
    END;
    IF InputWanted THEN
        r7 := GetStringArg (big256, v20, "Input", 1, DecodedArguments);
        IF r7 >= 0 THEN
            r7 := FindInput (big256);
            IF r7 >= 0 THEN
                r7 := SelectInput (CARDINAL (r7))
            END;
            IF r7 < 0 THEN
                WriteMessage ("can't select input stream")
            END
        END
    END;
    IF r7 < 0 THEN
        RETURN r7
    END;
    IF OutputWanted THEN
        r7 := GetStringArg (big256, v20, "Output", 1, DecodedArguments);
        IF r7 >= 0 THEN
            r7 := FindOutput (big256);
            IF r7 >= 0 THEN
                r7 := SelectOutput (CARDINAL (r7))
            END;
            IF r7 < 0 THEN
                WriteMessage ("can't select output stream")
            END
        END
    END;
    RETURN r7
END ArgumentInit;

(* The same for option E only, with what is known about the file. Acorn: 1037B *)
PROCEDURE GetFileArg (VAR Value : ARRAY OF CHAR; VAR ValueLength : CARDINAL;
                      VAR Information : InfoRec; Keyword : ARRAY OF CHAR;
                      Index : CARDINAL; DecodedArguments : DecodedInformation) : INTEGER;
VAR
    result : INTEGER;
    big8 : ValueR;
BEGIN
    result := GetValue (DecodedArguments, Keyword, Index, ArgumentTypeSet{FileType}, big8,
        Information);
    IF result < 0 THEN
        RETURN SetErrorInformation (result, big8.StringValue^)
    END;
    RETURN GiveText (big8.StringValue, Value, ValueLength)
END GetFileArg;

(* Gets the value of an argument with option E, L or R, or with no type. For a pattern, each
   file that matches it is a value. Acorn: 103E0 *)
PROCEDURE GetStringArg( VAR Arg : ARRAY OF CHAR ;
                        VAR ArgLength : CARDINAL ;
                        ArgumentName : ARRAY OF CHAR ;
                        Index : CARDINAL ;
                        DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    big8 : ValueR;
    big28 : InfoRec;
BEGIN
    result := GetValue (DecodedArguments, ArgumentName, Index, ArgumentTypeSet{FileType, RestType,
        LiteralType, StringType}, big8, big28);
    IF result < 0 THEN
        RETURN SetErrorInformation (result, big8.StringValue^)
    END;
    RETURN GiveText (big8.StringValue, Arg, ArgLength)
END GetStringArg;

(* Was its name given without "no"? Acorn: 1044B *)
PROCEDURE GetStateArg( VAR Arg : BOOLEAN ;
                       ArgumentName : ARRAY OF CHAR ;
                       DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    v8 : KeywordP;
BEGIN
    result := FindArgument (DecodedArguments, ArgumentName, ArgumentTypeSet{StateType,
        IntegerType, CardinalType, BooleanType, FileType, RestType, LiteralType, StringType}, v8);
    IF result >= 0 THEN
        Arg := v8^.State
    END;
    RETURN result
END GetStateArg;

(* Was its name given? Acorn: 10470 *)
PROCEDURE GetPresence( VAR Presence : BOOLEAN;
                       ArgumentName : ARRAY OF CHAR;
                       DecodedArguments : DecodedInformation ): INTEGER;
VAR
    result : INTEGER;
    v8 : KeywordP;
BEGIN
    result := FindArgument (DecodedArguments, ArgumentName, ArgumentTypeSet{StateType,
        IntegerType, CardinalType, BooleanType, FileType, RestType, LiteralType, StringType}, v8);
    IF result >= 0 THEN
        Presence := v8^.Present
    END;
    RETURN result
END GetPresence;

(* Acorn: 10495 *)
PROCEDURE GetIntegerArg( VAR Arg : INTEGER ;
                         ArgumentName : ARRAY OF CHAR ;
                         Index : CARDINAL ;
                         DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    big8 : ValueR;
    big28 : InfoRec;
BEGIN
    result := GetValue (DecodedArguments, ArgumentName, Index, ArgumentTypeSet{IntegerType}, big8,
        big28);
    IF result < 0 THEN
        RETURN SetErrorInformation (result, big8.StringValue^)
    END;
    Arg := INTEGER (big8.StringValue);
    RETURN result
END GetIntegerArg;

(* Acorn: 104F5 *)
PROCEDURE GetCardinalArg( VAR Arg : CARDINAL ;
                          ArgumentName : ARRAY OF CHAR ;
                          Index : CARDINAL ;
                          DecodedArguments : DecodedInformation ) : INTEGER ;
VAR
    result : INTEGER;
    big8 : ValueR;
    big28 : InfoRec;
BEGIN
    result := GetValue (DecodedArguments, ArgumentName, Index, ArgumentTypeSet{CardinalType},
        big8, big28);
    IF result < 0 THEN
        RETURN SetErrorInformation (result, big8.StringValue^)
    END;
    Arg := CARDINAL (big8.StringValue);
    RETURN result
END GetCardinalArg;

(* Acorn: 10555 *)
PROCEDURE GetBooleanArg( VAR Arg : BOOLEAN;
                         ArgumentName : ARRAY OF CHAR;
                         Index : CARDINAL;
                         DecodedArguments : DecodedInformation ) : INTEGER;
VAR
    result : INTEGER;
    big8 : ValueR;
    big28 : InfoRec;
BEGIN
    result := GetValue (DecodedArguments, ArgumentName, Index, ArgumentTypeSet{BooleanType}, big8,
        big28);
    IF result < 0 THEN
        RETURN SetErrorInformation (result, big8.StringValue^)
    END;
    Arg := big8.BooleanValue;
    RETURN result
END GetBooleanArg;

(* Those of a pattern for files are counted one by one. Acorn: 105B7 *)
PROCEDURE GetNumberOfValues( VAR Number : CARDINAL ;
                             ArgumentName : ARRAY OF CHAR ;
                             DecodedArguments : DecodedInformation ): INTEGER ;
VAR
    result : INTEGER;
    v8 : KeywordP;
BEGIN
    result := FindArgument (DecodedArguments, ArgumentName, ArgumentTypeSet{StateType,
        IntegerType, CardinalType, BooleanType, FileType, RestType, LiteralType, StringType}, v8);
    IF result = 0 THEN
        IF v8^.Present AND NOT v8^.State THEN
            Number := 0
        ELSE
            Number := v8^.Quantity
        END
    END;
    RETURN result
END GetNumberOfValues;

(* The arguments can be NIL. Then there are only global strings. Acorn: 105EE *)
PROCEDURE Substitute( VAR ResultString : ARRAY OF CHAR ;
                      VAR ResultLength : CARDINAL ;
                      Source : ARRAY OF CHAR ;
                      DecodedArguments : DecodedInformation ) : INTEGER ;
BEGIN
    RETURN SubstituteIn (ResultString, ResultLength, Source, DecodedArguments)
END Substitute;

(* Gives back what DecodeInit made. FAULT: the extensions of files aren't given back.
   Acorn: 1060B *)
PROCEDURE DecodeEnd( DecodedArguments : DecodedInformation ) : INTEGER ;
BEGIN
    RETURN Forget (DecodedArguments)
END DecodeEnd;

BEGIN
    ValidPassword := "Keith";
    Initialise (Spaces, FALSE);
    Incl (Spaces, 32);
    Incl (Spaces, 9);
    Incl (Spaces, 10);
    Incl (Spaces, 13);
    Incl (Spaces, 12)
END DecodeArg.
