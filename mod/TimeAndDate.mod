IMPLEMENTATION MODULE TimeAndDate;

(* Times and dates. A time stamp counts hundredths of a second since the start of 1900.
   This is module 7 of Panos 1.40. *)

FROM SYSTEM IMPORT ADR, TKCALL;
FROM CharCodes IMPORT CapitalCh;
FROM Error IMPORT ErrorCode, Facility, NoRoomForResult, TimeFacilityErrors;
FROM Signals IMPORT SystemSignal;
FROM Strings IMPORT CopyCC, ExtractCC, LengthC;

CONST
    AllMonths = "JanFebMarAprMayJunJulAugSepOctNovDec";

TYPE
    TIME = RECORD
        Year, Month, Day, Hour, Minute, Second, CentiSecond : CARDINAL;
    END;
    MonthNames = ARRAY [0..35] OF CHAR; (* three letters for each *)
    Writer = PROCEDURE (VAR ARRAY OF CHAR, TIME);

VAR
    DaysBefore : ARRAY [0..12] OF CARDINAL; (* up to the end of each month *)
    Month : CARDINAL;

(* Acorn: 00BCC *)
PROCEDURE TimeError (code : TimeFacilityErrors) : INTEGER;
BEGIN
    RETURN ErrorCode (TimeFacility, ORD (code), "")
END TimeError;

(* Writes the last two digits of a number. Acorn: 00BE0 *)
PROCEDURE Plant2 (VAR v : ARRAY OF CHAR; i : CARDINAL; val : CARDINAL);
BEGIN
    v [i] := CHAR (val DIV 10 + ORD ("0"));
    v [i + 1] := CHAR (val MOD 10 + ORD ("0"))
END Plant2;

(* Reads two digits. Returns FALSE if they aren't digits. Acorn: 00C1E *)
PROCEDURE Get2 (v : ARRAY OF CHAR; i : CARDINAL; VAR res : CARDINAL) : BOOLEAN;
VAR
    result : INTEGER;
    r6 : INTEGER;
BEGIN
    r6 := ORD (v [i]) - ORD ("0");
    result := ORD (v [i + 1]) - ORD ("0");
    IF (r6 >= 0) AND (r6 <= 9) AND (result >= 0) AND (result <= 9) THEN
        res := CARDINAL (r6) * 10 + CARDINAL (result);
        RETURN TRUE
    END;
    RETURN FALSE
END Get2;

(* Is there such a time? Only years from 1910 to 1999 are accepted.

   FAULT: a day of 0 is accepted. Acorn: 00C75 *)
PROCEDURE ValidTime (tim : TIME) : BOOLEAN;
VAR
    r6 : CARDINAL;
    r5 : CARDINAL;
    r4 : CARDINAL;
BEGIN
    r4 := tim.Year DIV 100;
    r5 := tim.Year MOD 100;
    IF ((r4 = 19) OR (r4 = 0)) AND (1 <= tim.Month) AND (tim.Month <= 12) THEN
        IF tim.Month = 2 THEN
            IF r5 MOD 4 = 0 THEN
                r6 := 29
            ELSE
                r6 := 28
            END
        ELSE
            r6 := ORD (tim.Month IN {1, 3, 5, 7, 8, 10, 12}) + 30
        END;
        RETURN (r5 >= 10) AND (r5 <= 99) AND (tim.Day <= r6) AND (tim.Hour < 24) AND (tim.Minute <
            60) AND (tim.Second < 60) AND (tim.CentiSecond < 100)
    END;
    RETURN FALSE
END ValidTime;

(* Acorn: 00D3F *)
PROCEDURE ValidTimeStamp (ts : TimeStamp) : BOOLEAN;
VAR
    tim : TIME;
BEGIN
    GetTime (ts, tim);
    RETURN ValidTime (tim)
END ValidTimeStamp;

(* Acorn: 00D5F *)
PROCEDURE ReadBBCTime (VAR t : TimeStamp);
VAR
    result : INTEGER;
BEGIN
    t.MS := 0;
    result := TKCALL (7, 1, ADR (t))
END ReadBBCTime;

(* Acorn: 00D7D *)
PROCEDURE SetBBCTime (t : TimeStamp);
VAR
    result : INTEGER;
BEGIN
    result := TKCALL (7, 2, ADR (t))
END SetBBCTime;

(* Works out the parts of a time stamp. Acorn: 00D97 *)
PROCEDURE GetTime (SYSTime : TimeStamp; VAR tim : TIME);
VAR
    v4 : CARDINAL;
    v8 : CARDINAL;
    v12 : CARDINAL;
    v16 : CARDINAL;
    v20 : CARDINAL;
    v24 : CARDINAL;
    r7 : CARDINAL;
    i : CARDINAL;
    r4 : BOOLEAN;
BEGIN
    v4 := SYSTime.LS DIV 256 + SYSTime.MS * 10000H * 256;
    v8 := (v4 MOD 33750 * 256 + SYSTime.LS MOD 256) DIV 100;
    v12 := v8 DIV 60;
    tim.Hour := v12 DIV 60;
    tim.Minute := v12 MOD 60;
    tim.Second := v8 MOD 60;
    tim.CentiSecond := (SYSTime.MS MOD 100 * 96 + SYSTime.LS MOD 100) MOD 100 * 100 DIV 100;
    v16 := v4 DIV 33750;
    IF v16 < 1460 THEN
        r7 := v16 MOD 365 + 1;
        v24 := v16 DIV 365;
        r4 := FALSE
    ELSE
        v20 := v16 - 1460;
        r7 := v20 MOD 1461 + 1;
        v24 := v20 DIV 1461 * 4 + 4;
        r4 := r7 <= 366;
        IF NOT r4 THEN
            INC (v24);
            DEC (r7, 366);
            INC (v24, (r7 - 1) DIV 365);
            r7 := (r7 - 1) MOD 365 + 1
        END
    END;
    tim.Year := v24;
    IF r4 AND (r7 = 60) THEN
        tim.Month := 2;
        tim.Day := 29
    ELSE
        IF r4 AND (r7 > 60) THEN
            DEC (r7)
        END;
        i := 1;
        WHILE r7 > DaysBefore [i] DO
            INC (i)
        END;
        DEC (r7, DaysBefore [i - 1]);
        tim.Month := i;
        tim.Day := r7
    END
END GetTime;

(* Makes a time stamp from its parts. Acorn: 00F55 *)
PROCEDURE PutTime (tim : TIME; VAR ts : TimeStamp);
VAR
    r6 : CARDINAL;
    r5 : CARDINAL;
    r4 : CARDINAL;
BEGIN
    WITH tim DO
        r6 := Year * 365 + DaysBefore [Month - 1] + (Day - 1) + Year DIV 4;
        IF (Month < 3) AND (Year MOD 4 = 0) AND (Year # 0) THEN
            DEC (r6)
        END;
        r4 := (Second + (Minute + Hour * 60) * 60) * 100 + CentiSecond;
        r5 := r6 * 33750 + r4 DIV 256;
        ts.MS := r5 DIV 1000000H;
        ts.LS := r5 MOD 1000000H * 256 + r4 MOD 256
    END
END PutTime;

(* Reads the clock. Even if it hasn't been set, and this fails, *stamp is changed. Acorn: 00FFC *)
PROCEDURE BinaryTime (VAR ts: TimeStamp): INTEGER;
BEGIN
    ReadBBCTime (ts);
    IF NOT ValidTimeStamp (ts) THEN
        RETURN TimeError (TimeNotSet)
    END;
    RETURN 0
END BinaryTime;

(* Acorn: 01019 *)
PROCEDURE SetBinaryTime (ts: TimeStamp): INTEGER;
BEGIN
    IF NOT ValidTimeStamp (ts) THEN
        RETURN TimeError (InvalidBinaryTime)
    END;
    SetBBCTime (ts);
    RETURN 0
END SetBinaryTime;

(* Acorn: 01036 *)
PROCEDURE BinaryTimeOfStandardTime (VAR ts: TimeStamp;
                                    stime: ARRAY OF CHAR): INTEGER;
VAR
    tim : TIME;
    v8 : CARDINAL;
BEGIN
    IF (LengthC (stime) < 22) OR NOT Get2 (stime, 0, v8) OR (v8 # 19) OR NOT Get2 (stime, 2,
        tim.Year) OR NOT Get2 (stime, 5, tim.Month) OR NOT Get2 (stime, 8, tim.Day) OR NOT Get2
        (stime, 11, tim.Hour) OR NOT Get2 (stime, 14, tim.Minute) OR NOT Get2 (stime, 17,
        tim.Second) OR NOT Get2 (stime, 20, tim.CentiSecond) OR NOT ValidTime (tim) THEN
        RETURN TimeError (BadTimeString)
    END;
    PutTime (tim, ts);
    RETURN 0
END BinaryTimeOfStandardTime;

(* Acorn: 011C2 *)
PROCEDURE BinaryTimeOfTextualTime (VAR ts: TimeStamp;
                                   ttime: ARRAY OF CHAR): INTEGER;
VAR
    big28 : TIME;

    (* Reads the first three letters of a month, in capitals or not. Acorn: 01148 *)
    PROCEDURE GetMonth (names : MonthNames; s : ARRAY OF CHAR; i : CARDINAL; VAR month : CARDINAL)
        : BOOLEAN;
    VAR
        j : CARDINAL;
        r6 : BOOLEAN;
        buffer : ARRAY [0..3] OF CHAR;
    BEGIN
        FOR j := 0 TO 2 DO
            buffer [j] := CapitalCh (s [i + j])
        END;
        month := 0;
        REPEAT
            j := 0;
            REPEAT
                r6 := buffer [j] = CAP (names [month * 3 + j]);
                INC (j)
            UNTIL NOT r6 OR (j > 2);
            INC (month)
        UNTIL r6 OR (month > 11);
        RETURN r6
    END GetMonth;

BEGIN
    big28.CentiSecond := 0;
    IF (LengthC (ttime) < 18) OR NOT Get2 (ttime, 0, big28.Day) OR NOT GetMonth (AllMonths, ttime,
        3, big28.Month) OR NOT Get2 (ttime, 7, big28.Year) OR NOT Get2 (ttime, 10, big28.Hour) OR
        NOT Get2 (ttime, 13, big28.Minute) OR NOT Get2 (ttime, 16, big28.Second) OR NOT ValidTime
        (big28) THEN
        RETURN TimeError (BadTimeString)
    END;
    PutTime (big28, ts);
    RETURN 0
END BinaryTimeOfTextualTime;

(* The numbers are written over an example, which has everything between them. DIFFERENT: the
   original always writes 19 for the century. Acorn: 01289 *)
PROCEDURE WriteStandard (VAR text : ARRAY OF CHAR; tim : TIME);
BEGIN
    CopyCC ("1985-02-17 11:23:12.14", text);
    Plant2 (text, 2, tim.Year);
    Plant2 (text, 5, tim.Month);
    Plant2 (text, 8, tim.Day);
    Plant2 (text, 11, tim.Hour);
    Plant2 (text, 14, tim.Minute);
    Plant2 (text, 17, tim.Second);
    Plant2 (text, 20, tim.CentiSecond)
END WriteStandard;

(* Acorn: 0133C *)
PROCEDURE WriteTextual (VAR text : ARRAY OF CHAR; tim : TIME);

    (* Copies three letters of names. Acorn: 01308 *)
    PROCEDURE PutMonth (names : MonthNames; VAR text : ARRAY OF CHAR; first : CARDINAL);
    BEGIN
        text [3] := names [first + 0];
        text [4] := names [first + 1];
        text [5] := names [first + 2]
    END PutMonth;

BEGIN
    CopyCC ("16 May 84 20:54:19", text);
    Plant2 (text, 0, tim.Day);
    PutMonth (AllMonths, text, (tim.Month - 1) * 3);
    Plant2 (text, 7, tim.Year);
    Plant2 (text, 10, tim.Hour);
    Plant2 (text, 13, tim.Minute);
    Plant2 (text, 16, tim.Second)
END WriteTextual;

(* Writes a time, and gives the characters of it from "from" up to but not including "to". "error"
   is the code to use if the time stamp isn't valid. Acorn: 013BA *)
PROCEDURE GiveText (VAR text : ARRAY OF CHAR; VAR length : CARDINAL; ts : TimeStamp;
                    error : TimeFacilityErrors; Write : Writer; from, to : CARDINAL) : INTEGER;
VAR
    tim : TIME;
    buffer : ARRAY [0..22] OF CHAR;
BEGIN
    GetTime (ts, tim);
    IF NOT ValidTime (tim) THEN
        RETURN TimeError (error)
    END;
    IF (HIGH (text) + 1) < to - from THEN
        RETURN NoRoomForResult (TimeFacility)
    END;
    Write (buffer (*23 of 24*), tim);
    ExtractCC (buffer (*23 of 24*), from, to, text);
    length := to - from;
    RETURN 0
END GiveText;

(* Acorn: 01434 *)
PROCEDURE StandardTimeOfBinaryTime (VAR stime      : ARRAY OF CHAR;
                                    VAR stimelength: CARDINAL;
                                    ts             : TimeStamp): INTEGER;
BEGIN
    RETURN GiveText (stime, stimelength, ts, InvalidBinaryTime, WriteStandard, 0, 22)
END StandardTimeOfBinaryTime;

(* Acorn: 01456 *)
PROCEDURE TextualTimeOfBinaryTime (VAR stime      : ARRAY OF CHAR;
                                   VAR stimelength: CARDINAL;
                                   ts             : TimeStamp): INTEGER;
BEGIN
    RETURN GiveText (stime, stimelength, ts, InvalidBinaryTime, WriteTextual, 0, 18)
END TextualTimeOfBinaryTime;

(* The time now, as "1985-02-17 11:23:12.14". Acorn: 01478 *)
PROCEDURE StandardTime (VAR thetime: ARRAY OF CHAR;
                        VAR length : CARDINAL): INTEGER;
VAR
    stamp : TimeStamp;
BEGIN
    ReadBBCTime (stamp);
    RETURN GiveText (thetime, length, stamp, TimeNotSet, WriteStandard, 0, 22)
END StandardTime;

(* The time now, as "20:54:19". Acorn: 014AB *)
PROCEDURE Time (VAR thetime: ARRAY OF CHAR;
                VAR length : CARDINAL): INTEGER;
VAR
    stamp : TimeStamp;
BEGIN
    ReadBBCTime (stamp);
    RETURN GiveText (thetime, length, stamp, TimeNotSet, WriteTextual, 10, 18)
END Time;

(* The date now, as "16 May 84". Acorn: 014E0 *)
PROCEDURE Date (VAR thedate: ARRAY OF CHAR;
                VAR length : CARDINAL): INTEGER;
VAR
    stamp : TimeStamp;
BEGIN
    ReadBBCTime (stamp);
    RETURN GiveText (thedate, length, stamp, TimeNotSet, WriteTextual, 0, 9)
END Date;

(* The time and date now, as "16 May 84 20:54:19". Acorn: 01513 *)
PROCEDURE TimeAndDate (VAR thetimeanddate: ARRAY OF CHAR;
                       VAR length        : CARDINAL): INTEGER;
VAR
    stamp : TimeStamp;
BEGIN
    ReadBBCTime (stamp);
    RETURN GiveText (thetimeanddate, length, stamp, TimeNotSet, WriteTextual, 0, 18)
END TimeAndDate;

(* Acorn: 01546 *)
PROCEDURE XBinaryTime (VAR ts: TimeStamp);
VAR
    result : INTEGER;
BEGIN
    result := BinaryTime (ts);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XBinaryTime;

(* Acorn: 0155E *)
PROCEDURE XSetBinaryTime (ts: TimeStamp);
VAR
    result : INTEGER;
BEGIN
    result := SetBinaryTime (ts);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSetBinaryTime;

(* Acorn: 01576 *)
PROCEDURE XBinaryTimeOfStandardTime (VAR ts: TimeStamp;
                                     stime: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := BinaryTimeOfStandardTime (ts, stime);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XBinaryTimeOfStandardTime;

(* Acorn: 01594 *)
PROCEDURE XBinaryTimeOfTextualTime (VAR ts: TimeStamp;
                                    ttime: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := BinaryTimeOfTextualTime (ts, ttime);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XBinaryTimeOfTextualTime;

(* Acorn: 015B2 *)
PROCEDURE XStandardTimeOfBinaryTime (VAR stime: ARRAY OF CHAR;
                                     ts        : TimeStamp): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := StandardTimeOfBinaryTime (stime, v8, ts);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XStandardTimeOfBinaryTime;

(* Acorn: 015D6 *)
PROCEDURE XTextualTimeOfBinaryTime (VAR stime: ARRAY OF CHAR;
                                    ts        : TimeStamp): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := TextualTimeOfBinaryTime (stime, v8, ts);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN v8
END XTextualTimeOfBinaryTime;

(* Acorn: 015FA *)
PROCEDURE XTime (VAR thetime: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := Time (thetime, v8);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN v8
END XTime;

(* Acorn: 0161B *)
PROCEDURE XStandardTime (VAR thetime: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := StandardTime (thetime, v8);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN v8
END XStandardTime;

(* Acorn: 0163C *)
PROCEDURE XDate (VAR thedate: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := Date (thedate, v8);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN v8
END XDate;

(* Acorn: 0165D *)
PROCEDURE XTimeAndDate (VAR thetimeanddate: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    v8 : CARDINAL;
BEGIN
    result := TimeAndDate (thetimeanddate, v8);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN v8
END XTimeAndDate;

(* Has the clock been set? The name is ours. Acorn: 0167E *)
PROCEDURE IsSet () : BOOLEAN;
VAR
    stamp : TimeStamp;
BEGIN
    ReadBBCTime (stamp);
    RETURN ValidTimeStamp (stamp)
END IsSet;

(* Makes a time stamp from the parts of a time. The year is from 1900, or has two digits: see
   Time_FullYear. The name is ours. Acorn: 0169B *)
PROCEDURE BinaryTimeOfParts (VAR ts : TimeStamp;
                             year, month, day, hour, minute, second, hundredth : CARDINAL) :
                                 INTEGER;
VAR
    tim : TIME;
BEGIN
    tim.Year := year;
    tim.Month := month;
    tim.Day := day;
    tim.Hour := hour;
    tim.Minute := minute;
    tim.Second := second;
    tim.CentiSecond := hundredth;
    IF NOT ValidTime (tim) THEN
        RETURN TimeError (InvalidBinaryTime)
    END;
    PutTime (tim, ts);
    RETURN 0
END BinaryTimeOfParts;

BEGIN
    DaysBefore [0] := 0;
    DaysBefore [1] := 31;
    DaysBefore [2] := 59;
    FOR Month := 3 TO 12 DO
        DaysBefore [Month] := DaysBefore [Month - 1] + 30 + ORD (Month IN {1, 3, 5, 7, 8, 10, 12})
    END
END TimeAndDate.
