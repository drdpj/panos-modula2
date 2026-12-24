IMPLEMENTATION MODULE Utils;

(* Small jobs on lines of text.
   This is module 26 of Panos 1.40. *)

FROM Separators IMPORT Dash;
FROM Strings IMPORT CaseMode, CompareCC, ConcatCC, CopyCC, ExtractCC, FindC, LengthC;
FROM SystemTypes IMPORT Comparison;

(* Gets the next element of Buffer, starting at Index, and leaves Index where it ends. There are
   spaces, tabs or commas between them. If one is too long, gets only its start. Returns FALSE at
   the end. Acorn: 0AED4 *)
PROCEDURE ExtractElement (Buffer : ARRAY OF CHAR; VAR Index : CARDINAL;
                          VAR Element : ARRAY OF CHAR) : BOOLEAN;
VAR
    ch : CHAR;
    i : CARDINAL;
    length : CARDINAL;
BEGIN
    i := Index;
    LOOP
        IF i > HIGH (Buffer) THEN
            EXIT
        END;
        ch := Buffer [i];
        IF (ch # " ") AND (ch # 11C) AND (ch # ",") THEN
            EXIT
        END;
        INC (i)
    END;
    IF (i > HIGH (Buffer)) OR (ch = 0C) THEN
        Index := i;
        RETURN FALSE
    END;
    length := 0;
    LOOP
        IF i > HIGH (Buffer) THEN
            EXIT
        END;
        ch := Buffer [i];
        IF (ch = 0C) OR (ch = " ") OR (ch = 11C) OR (ch = ",") THEN
            EXIT
        END;
        IF length > HIGH (Element) THEN
        ELSE
            Element [length] := ch;
            INC (length)
        END;
        INC (i)
    END;
    IF length <= HIGH (Element) THEN
        Element [length] := 0C
    END;
    Index := i;
    RETURN TRUE
END ExtractElement;

(* Changes small letters to capitals. Acorn: 0AF6F *)
PROCEDURE Capitalize (VAR Buffer : ARRAY OF CHAR);
VAR
    i : CARDINAL;
    ch : CHAR;
BEGIN
    i := 1;
    LOOP
        IF i > (HIGH (Buffer) + 1) THEN
            EXIT
        END;
        ch := Buffer [i - 1];
        IF ch = 0C THEN
            EXIT
        END;
        IF ("a" <= ch) AND (ch <= "z") THEN
            DEC (Buffer [i - 1], 32)
        END;
        INC (i)
    END
END Capitalize;

(* The name is ours. Acorn: 0AFAD *)
PROCEDURE EqualIgnoringCase (a, b : ARRAY OF CHAR) : BOOLEAN;
BEGIN
    RETURN CompareCC (a, b, IgnoreCase) = EQ
END EqualIgnoringCase;

(* Splits Item at the first Ch. If there is none, all of it goes to Right if LeftOptional, or else
   to Left. Acorn: 0AFD0 *)
PROCEDURE SplitAtChar (Ch : CHAR; LeftOptional : BOOLEAN; Item : ARRAY OF CHAR;
                       VAR Left, Right : ARRAY OF CHAR);
VAR
    index : CARDINAL;
BEGIN
    index := 0;
    IF FindC (Item, Ch, index) THEN
        ExtractCC (Item, 0, index, Left);
        INC (index);
        ExtractCC (Item, index, LengthC (Item), Right)
    ELSIF LeftOptional THEN
        CopyCC (Item, Right);
        Left [0] := 0C
    ELSE
        CopyCC (Item, Left);
        Right [0] := 0C
    END
END SplitAtChar;

(* Does Item begin with the text Beginning? Capitals and small letters are the same. The name is
   ours. Acorn: 0B04A *)
PROCEDURE BeginsWith (Beginning, Item : ARRAY OF CHAR) : BOOLEAN;
VAR
    wanted : CHAR;
    found : CHAR;
    i : CARDINAL;
    highBeginning : CARDINAL;
    highItem : CARDINAL;
BEGIN
    i := 0;
    highBeginning := HIGH (Beginning);
    highItem := HIGH (Item);
    LOOP
        IF i > highBeginning THEN
            RETURN TRUE
        END;
        wanted := Beginning [i];
        IF wanted = 0C THEN
            RETURN TRUE
        END;
        IF i > highItem THEN
            RETURN FALSE
        END;
        found := Item [i];
        IF found = 0C THEN
            RETURN FALSE
        END;
        IF ("a" <= wanted) AND (wanted <= "z") THEN
            DEC (wanted, 32)
        END;
        IF ("a" <= found) AND (found <= "z") THEN
            DEC (found, 32)
        END;
        IF wanted # found THEN
            RETURN FALSE
        END;
        INC (i)
    END
END BeginsWith;

(* Does the name of a file end with an extension, such as "-cmd"? If so, gets the
   extension with its "-". The name in front of that needs at least one character. The name of
       this
   procedure is ours. Acorn: 0B0BE *)
PROCEDURE HasExtension (Name : ARRAY OF CHAR; VAR Extension : FourChars) : BOOLEAN;
VAR
    i : CARDINAL;
    to : CARDINAL;
    length : CARDINAL;
    ch : CHAR;
BEGIN
    length := LengthC (Name);
    IF length < 2 THEN
    ELSE
        i := length - 1;
        LOOP
            IF length - i > 5 THEN
                EXIT
            END;
            ch := Name [i];
            IF ch = "-" THEN
                to := 0;
                WHILE i < length DO
                    Extension [to] := Name [i];
                    INC (i);
                    INC (to)
                END;
                IF to <= 3 THEN
                    Extension [to] := 0C
                END;
                RETURN TRUE
            END;
            IF (ch = ".") OR (ch = ":") THEN
                EXIT
            END;
            DEC (i);
            IF i = 0 THEN
                EXIT
            END
        END
    END;
    Extension [0] := 0C;
    RETURN FALSE
END HasExtension;

(* Copies the name of a file, and adds an extension if it has none. The name of this procedure is
   ours. Acorn: 0B137 *)
PROCEDURE AddExtension (Name, Extension : ARRAY OF CHAR; VAR Result : ARRAY OF CHAR);
VAR
    old : FourChars;
BEGIN
    IF HasExtension (Name, old) THEN
        CopyCC (Name, Result)
    ELSIF Extension [0] = "-" THEN
        ConcatCC (Name, Extension, Result)
    ELSE
        ConcatCC (Name, Dash, Result);
        ConcatCC (Result, Extension, Result)
    END
END AddExtension;

END Utils.
