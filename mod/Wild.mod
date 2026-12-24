IMPLEMENTATION MODULE Wild;

(* Names with wild characters. A * stands for any characters, or none, and a ? for one of them.
   This is module 49 of Panos 1.40. *)

FROM CharCodes IMPORT CapitalCh;
FROM Error IMPORT ErrorCode, Facility, NoRoomForResult, WildFacilityErrors;
FROM Signals IMPORT SystemSignal;
FROM Strings IMPORT FindC, LengthC;

CONST
    MostStars = 10;

TYPE
    Places = ARRAY [0..MostStars] OF CARDINAL; (* The first is not used. *)
    MatchRecord = RECORD
        Matched : BOOLEAN;
        InPattern : Places; (* where each * is *)
        InName : Places; (* where what it stands for begins *)
        Length : Places; (* how many characters that has *)
        Stars : CARDINAL;
    END;

(* The name is ours. Acorn: 16548 *)
PROCEDURE WildError (error : WildFacilityErrors) : INTEGER;
BEGIN
    RETURN ErrorCode (WildFacility, ORD (error), "")
END WildError;

(* The same, about a name. The name is ours. Acorn: 1655E *)
PROCEDURE WildErrorAbout (error : WildFacilityErrors; info : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (WildFacility, ORD (error), info)
END WildErrorAbout;

(* Compares a name with a pattern, and notes what each * stands for. When two characters differ, it
   goes back to the last * and lets that stand for one more. Acorn: 16574 *)
PROCEDURE Compare (wild, name : ARRAY OF CHAR; VAR match : MatchRecord) : INTEGER;
VAR
    length : CARDINAL;
    v8 : CARDINAL;
    v12 : CARDINAL;
    i : CARDINAL;
    j : CARDINAL;
    ch : CHAR;
    r4 : BOOLEAN;
BEGIN
    length := LengthC (wild);
    v8 := LengthC (name);
    v12 := 0;
    j := 0;
    LOOP
        IF j = length THEN
            EXIT
        END;
        IF wild [j] = "*" THEN
            INC (v12)
        END;
        INC (j)
    END;
    IF v12 > 10 THEN
        RETURN WildErrorAbout (TooManyStarFields, wild)
    END;
    j := 0;
    i := 0;
    match.Stars := 0;
    WHILE i # v8 DO
        r4 := j = length;
        IF NOT r4 THEN
            ch := wild [j];
            IF ch = "*" THEN
                INC (match.Stars);
                match.InPattern [match.Stars] := j;
                match.InName [match.Stars] := i;
                match.Length [match.Stars] := 0;
                INC (j)
            ELSIF (ch = "?") OR (CapitalCh (ch) = CapitalCh (name [i])) THEN
                INC (j);
                INC (i)
            ELSE
                r4 := TRUE
            END
        END;
        WHILE r4 AND (match.Stars # 0) DO
            i := match.InName [match.Stars] + match.Length [match.Stars];
            IF i # v8 THEN
                r4 := FALSE;
                INC (match.Length [match.Stars]);
                j := match.InPattern [match.Stars] + 1;
                INC (i)
            ELSE
                DEC (match.Stars)
            END
        END;
        IF r4 THEN
            match.Matched := FALSE;
            RETURN 0
        END
    END;
    match.Matched := (j = length) OR (CARDINAL (j) = length - 1) AND (wild [j] = "*");
    RETURN 0
END Compare;

(* Sets *matched to whether a name matches a pattern. Acorn: 1669F *)
PROCEDURE Match (VAR match : BOOLEAN;
                     wild  : ARRAY OF CHAR;
                     name  : ARRAY OF CHAR): INTEGER;
VAR
    big140 : MatchRecord;
    result : INTEGER;
BEGIN
    result := Compare (wild, name, big140);
    match := big140.Matched;
    RETURN result
END Match;

(* Acorn: 166CC *)
PROCEDURE XMatch (wild : ARRAY OF CHAR;
                  name : ARRAY OF CHAR): BOOLEAN;
VAR
    v4 : BOOLEAN;
    result : INTEGER;
BEGIN
    result := Match (v4, wild, name);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN v4
END XMatch;

(* Makes a new name from one that matches the old pattern: what each '*' and '?' stood for is put
   in the new pattern. So "*-old", "Hello-old" and "*-new" make "Hello-new". FAULT: if the new
   name just fits, a zero byte is written after the end of the array. FAULT: if a '*' at the end
   of the old pattern stands for nothing, the length is one too many, as no record was made of
   that '*'. Acorn: 166F3 *)
PROCEDURE Replace (VAR Result : ARRAY OF CHAR; VAR ResultLength : CARDINAL; Old : ARRAY OF CHAR;
                   Name : ARRAY OF CHAR; New : ARRAY OF CHAR) : INTEGER;
VAR
    length : CARDINAL;
    v8 : CARDINAL;
    i : CARDINAL;
    j : CARDINAL;
    k : CARDINAL;
    v24 : CARDINAL;
    v28 : CARDINAL;
    v32 : CARDINAL;
    v36 : CARDINAL;
    r5 : CARDINAL;
    r4 : CARDINAL;
    unused : CARDINAL;
    v52 : CARDINAL;
    v56 : CARDINAL;
    match : MatchRecord;
    result : INTEGER;
    unused2 : CARDINAL;
    unused3 : CARDINAL;
    v76 : CARDINAL;
    v80 : BOOLEAN;
BEGIN
    length := LengthC (Old);
    v8 := LengthC (New);
    v24 := 0;
    v28 := 0;
    v32 := 0;
    v36 := 0;
    IF length # 0 THEN
        FOR i := 0 TO length - 1 DO
            IF Old [i] = "?" THEN
                INC (v24)
            ELSIF Old [i] = "*" THEN
                INC (v28)
            END
        END
    END;
    IF v8 # 0 THEN
        FOR r5 := 0 TO v8 - 1 DO
            IF New [r5] = "?" THEN
                INC (v32)
            ELSIF New [r5] = "*" THEN
                INC (v36)
            END
        END
    END;
    IF (v24 # v32) OR (v28 # v36) THEN
        RETURN WildErrorAbout (InconsistentStarFields, New)
    END;
    result := Compare (Old, Name, match);
    IF result < 0 THEN
        RETURN result
    END;
    IF match.Matched # TRUE THEN
        RETURN WildErrorAbout (NoMatch, Name)
    END;
    ResultLength := v8 - match.Stars;
    FOR j := 1 TO match.Stars DO
        INC (ResultLength, match.Length [j])
    END;
    IF ResultLength > (HIGH (Result) + 1) THEN
        RETURN NoRoomForResult (WildFacility)
    END;
    j := 0;
    r5 := 0;
    r4 := 0;
    WHILE r5 < v8 DO
        IF New [r5] = "*" THEN
            INC (j);
            v76 := match.InName [j];
            IF match.Length [j] # 0 THEN
                FOR k := v76 TO v76 + match.Length [j] - 1 DO
                    Result [r4] := Name [k];
                    INC (r4)
                END
            END;
            INC (r5)
        ELSE
            Result [r4] := New [r5];
            INC (r5);
            INC (r4)
        END
    END;
    Result [r4] := 0C;
    j := 0;
    v52 := 0;
    v56 := 0;
    i := 0;
    WHILE i < length DO
        IF Old [i] = "*" THEN
            v52 := match.InName [j] + match.Length [j];
            INC (j)
        ELSIF Old [i] = "?" THEN
            v80 := FindC (Result, "?", v56);
            Result [v56] := Name [v52];
            INC (v56);
            INC (v52)
        ELSE
            INC (v52)
        END;
        INC (i)
    END;
    RETURN 0
END Replace;

(* Returns the length. Acorn: 168F0 *)
PROCEDURE XReplace (VAR Result : ARRAY OF CHAR; Old : ARRAY OF CHAR; Name : ARRAY OF CHAR;
                    New : ARRAY OF CHAR) : CARDINAL;
VAR
    v4 : CARDINAL;
    result : INTEGER;
BEGIN
    result := Replace (Result, v4, Old, Name, New);
    IF result < 0 THEN
        SystemSignal (result, 8)
    END;
    RETURN v4
END XReplace;

BEGIN

END Wild.
