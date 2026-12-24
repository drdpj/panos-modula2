IMPLEMENTATION MODULE Econet;

(* The Econet: messages to every machine, the numbers of stations, and the file server's time.
   This is module 42 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, REGISTER, TKCALL;
FROM Error IMPORT FileFacilityErrors;
FROM File IMPORT FileErrorAbout;
FROM Strings IMPORT FindC, LengthC;
FROM TimeAndDate IMPORT BinaryTimeOfParts, SetBinaryTime, TimeStamp;

TYPE
    Text = ARRAY [0..7] OF CHAR;

VAR
    OwnNetwork : CARDINAL;

(* Sends up to 8 bytes to every machine. Returns 0, or what went wrong. Acorn: 13778 *)
PROCEDURE Transmit (control, port : CARDINAL; data : ARRAY OF CHAR; length : CARDINAL) : INTEGER;
VAR
    r7 : INTEGER;
    buffer : ARRAY [0..11] OF CHAR;
    r5 : CARDINAL;
    result : INTEGER;
BEGIN
    buffer [1] := CHAR (port);
    buffer [2] := CHAR (255);
    buffer [3] := CHAR (255);
    FOR r7 := 4 TO 11 DO
        buffer [r7] := " "
    END;
    IF length > 8 THEN
        length := 8
    END;
    FOR r7 := 1 TO length DO
        buffer [3 + r7] := CHAR (ORD (data [r7 - 1]))
    END;
    REPEAT
        buffer [0] := CHAR (128 + control);
        result := TKCALL (7, 16, ADR (buffer [0]))
    UNTIL buffer [0] # 0C;
    REPEAT
        result := TKCALL (6, 50, 0);
        r5 := REGISTER (2)
    UNTIL NOT (7 IN BITSET (r5));
    IF 6 IN BITSET (r5) THEN
        RETURN r5 MOD 8 + 1
    END;
    RETURN 0
END Transmit;

(* Makes ready for a message, and returns a number for it. Acorn: 13828 *)
PROCEDURE OpenReceive (block : ReceiveBlock) : CARDINAL;
VAR
    r5 : ADDRESS;
    buffer : ARRAY [0..15] OF CHAR;
    result : INTEGER;
    unused : CARDINAL;
BEGIN
    WITH block DO
    r5 := Buffer + Length;
        buffer [0] := 0C;
        buffer [1] := 177C;
        buffer [2] := CHAR (Port);
        buffer [3] := CHAR (Station);
        buffer [4] := CHAR (Network);
        buffer [5] := CHAR (Buffer MOD 256);
        buffer [6] := CHAR (Buffer DIV 256 MOD 256);
        buffer [7] := CHAR (Buffer DIV 10000H MOD 256);
        buffer [8] := CHAR (Buffer DIV 1000000H MOD 256);
        buffer [9] := CHAR (r5 MOD 256);
        buffer [10] := CHAR (r5 DIV 256 MOD 256);
        buffer [11] := CHAR (r5 DIV 10000H MOD 256);
        buffer [12] := CHAR (r5 DIV 1000000H MOD 256);
        result := TKCALL (7, 17, ADR (buffer [0]), buffer [4])
    END;
    RETURN ORD (buffer [0])
END OpenReceive;

(* Looks up to so many times whether the message has come. Acorn: 138EB *)
PROCEDURE WaitForReply (handle, tries : CARDINAL) : CARDINAL;
VAR
    r7 : CARDINAL;
    result : INTEGER;
BEGIN
    REPEAT
        DEC (tries);
        result := TKCALL (6, 51, handle);
        r7 := REGISTER (2)
    UNTIL (r7 # NoReply) OR (tries = 0);
    RETURN r7
END WaitForReply;

(* Acorn: 1391F *)
PROCEDURE CloseReceive (handle : CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := TKCALL (6, 52, handle)
END CloseReceive;

(* Finds out the number of the network that this machine is on. Acorn: 1393B *)
PROCEDURE FindOwnNetwork;
VAR
    big8 : Text;
    r6 : CARDINAL;
    r5 : CARDINAL;
    big24 : ReceiveBlock;
    unused : CARDINAL;
    unused2 : CARDINAL;
BEGIN
    big24.Station := 0;
    big24.Network := 0;
    big24.Port := 156;
    big24.Buffer := ADR (big8);
    big24.Length := 2;
    r6 := OpenReceive (big24);
    big8 := "BRIDGE";
    big8 [6] := CHAR (156);
    big8 [7] := 0C;
    IF Transmit (2, 156, big8, 8) # 0 THEN
        OwnNetwork := 0
    ELSE
        r5 := WaitForReply (r6, 300);
        CloseReceive (r6);
        IF r5 = NoReply THEN
            OwnNetwork := 0
        ELSE
            OwnNetwork := ORD (big8 [0])
        END
    END
END FindOwnNetwork;

(* Reads "network.station", or only a station. A network of 0 is our own. Acorn: 13A6B *)
PROCEDURE ParseStation (text : ARRAY OF CHAR; VAR network, station : CARDINAL) : INTEGER;
VAR
    r7 : INTEGER;
    v8 : CARDINAL;

    (* Reads a part of the text as a number. Acorn: 139C1 *)
    PROCEDURE Number (first, last : CARDINAL) : INTEGER;
    VAR
            i : CARDINAL;
            r6 : INTEGER;
            r5 : BOOLEAN;
    BEGIN
            r6 := 0;
            r5 := FALSE;
            FOR i := first TO last DO
                IF (text [i] > "9") OR (text [i] < "0") THEN
                    IF (text [i] = "/") OR (text [i] = " ") THEN
                        RETURN r6
                    END;
                    RETURN FileErrorAbout (BadNetworkID, text)
                END;
                IF text [i] = " " THEN
                    IF r5 THEN
                        RETURN r6
                    END
                ELSE
                    r5 := TRUE;
                    r6 := r6 * 10 + INTEGER (ORD (text [i]) - 48)
                END
            END;
            RETURN r6
    END Number;

BEGIN
    r7 := 0;
    v8 := 0;
    IF FindC (text, ".", v8) THEN
        IF v8 = 0 THEN
            RETURN FileErrorAbout (BadNetworkID, text)
        END;
        r7 := Number (0, v8 - 1);
        IF r7 < 0 THEN
            RETURN r7
        END;
        network := CARDINAL (r7);
        IF network = OwnNetwork THEN
            network := 0
        END;
        INC (v8)
    ELSE
        network := 0;
        v8 := 0
    END;
    IF r7 >= 0 THEN
        r7 := Number (v8, LengthC (text) - 1);
        IF r7 > 0 THEN
            station := CARDINAL (r7)
        ELSE
            RETURN FileErrorAbout (BadNetworkID, text)
        END
    END;
    RETURN r7
END ParseStation;

(* Acorn: 13B07 *)
PROCEDURE HasEconet () : BOOLEAN;
BEGIN
    IF 0 = CARDINAL (Transmit (0, 225, "..hello?", 8)) THEN
        RETURN TRUE
    END;
    RETURN FALSE
END HasEconet;

(* Acorn: 13B2E *)
PROCEDURE SetTimeFromServer;
VAR
    i : CARDINAL;
    result : INTEGER;
    buffer : ARRAY [0..127] OF CHAR;
    stamp : TimeStamp;
BEGIN
    FOR i := 0 TO 8 DO
        buffer [i] := 0C
    END;
    buffer [1] := 5C;
    buffer [3] := 20C;
    result := TKCALL (7, 20, ADR (buffer [0]));
    IF ORD (buffer [3]) = 0 THEN
        result := BinaryTimeOfParts (stamp, ORD (buffer [5]) DIV 16 + 81, ORD (buffer [5]) MOD 16, ORD
            (buffer [4]), ORD (buffer [6]), ORD (buffer [7]), ORD (buffer [8]), 0);
        IF result >= 0 THEN
            result := SetBinaryTime (stamp)
        END
    END
END SetTimeFromServer;

BEGIN
    OwnNetwork := 0
END Econet.
