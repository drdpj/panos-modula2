IMPLEMENTATION MODULE Panos;

(* The main module of Panos: starts each part of it, and obeys commands until the user leaves.
   This is module 2 of Panos 1.40. *)

IMPORT Handler;
IMPORT HostFiles;
IMPORT IO;
IMPORT Store;
FROM SYSTEM IMPORT ADR;
FROM BBC IMPORT OSByte, OSWord;
FROM Command IMPORT Start;
FROM Debug IMPORT RawWrch, UseWrch, WriteS;
FROM Error IMPORT LoadTexts;
FROM GlobalString IMPORT Initialise;
FROM IO IMPORT RemoveAllDevices;
FROM ModuleTable IMPORT Bounds, BoundsPointer;
FROM PanosVersion IMPORT Version;
FROM TimeAndDate IMPORT BinaryTimeOfParts, IsSet, SetBinaryTime, TimeStamp;

CONST
    ReadMastersClock = 14;
    Master = 3; (* what OSBYTE 0 says that the machine is *)

TYPE
    ClockBlock = ARRAY [0..31] OF CHAR;
        (* two digits in each: year, month, day, weekday, hour... *)

VAR
    bounds : BoundsPointer;

(* Sets the clock from that of a Master, if this is one. OSWORD 14 gives the parts of the time as
   pairs of decimal digits.

   FAULT: the year is given without its century, so 26 is taken as 1926. The name is ours.
   Acorn: 00000 *)
PROCEDURE SetClockFromMaster;
VAR
    i : CARDINAL;
    x : CARDINAL;
    y : CARDINAL;
    carry : BOOLEAN;
    r5 : CARDINAL;
    result : INTEGER;
    big32 : ClockBlock;
    stamp : TimeStamp;
BEGIN
    result := OSByte (x, y, carry, 0, 1, 0);
    IF (result < 0) OR (x # Master) THEN
    ELSE
        big32 [0] := 1C;
        result := OSWord (ReadMastersClock, ADR (big32 [0]));
        IF result < 0 THEN
        ELSE
            FOR i := 0 TO 6 DO
                r5 := ORD (big32 [i]);
                big32 [i] := CHAR (r5 DIV 16 * 10 + r5 MOD 16)
            END;
            result := BinaryTimeOfParts (stamp, ORD (big32 [0]), ORD (big32 [1]), ORD (big32 [2]),
                ORD (big32 [4]), ORD (big32 [5]), ORD (big32 [6]), 0);
            IF result < 0 THEN
            ELSE
                result := SetBinaryTime (stamp)
            END
        END
    END
END SetClockFromMaster;

BEGIN
    WriteS ("*PPanos ");
    WriteS (Version);
    WriteS (" (c) Acorn 1986*N");
    bounds := Bounds ();
    Store.Initialise (bounds^.FirstModule, bounds^.FirstUserModule, bounds^.StoreBase,
        bounds^.StoreEnd);
    HostFiles.Initialise;
    IO.Initialise;
    LoadTexts;
    Handler.Initialise (bounds^.HandlerSize);
    Initialise (bounds^.GlobalStringSize);
    IF IsSet () THEN
    ELSE
        SetClockFromMaster
    END;
    Start;
    UseWrch (RawWrch);
    WriteS ("*NLeaving Panos*N");
    RemoveAllDevices
END Panos.
