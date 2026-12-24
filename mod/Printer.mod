IMPLEMENTATION MODULE Printer;

(* The devices lp:, rawlp: and printer:, which are the BBC Micro's printer, or one on a network.
   This is module 43 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, REGISTER, TKCALL, WORD;
FROM Econet IMPORT CloseReceive, NoReply, OpenReceive, ParseStation, ReceiveBlock, Transmit,
    WaitForReply;
FROM Error IMPORT BBCError, FileFacilityErrors, IOFacilityErrors;
FROM File IMPORT FileError, FileErrorAbout;
FROM IO IMPORT CapabilitiesPtr, DevInterfaceP, DeviceOperation, IOCapabilities, OpenType,
    OperationBits, OperationBitsSet, StreamBlockPtr, StreamOperation, StreamStatus,
    StreamStatusBits;
FROM IOSupport IMPORT IOError, IsTab, OSByte;
FROM Strings IMPORT CopyCC, ExtractCC, FindC, LengthC;
FROM SystemTypes IMPORT String;
FROM Utils IMPORT Capitalize, EqualIgnoringCase;

CONST
    BufferSize = 100;

TYPE
    SpoolerName = ARRAY [0..30] OF CHAR;
    Reply = RECORD (* from a machine that has a printer *)
        Handle : CARDINAL;
        Answer : ARRAY [0..2] OF CHAR;
    END;
    ByteBlock = RECORD (* for OSWORD *)
        Address : ADDRESS;
        Byte : CHAR;
    END;

VAR
    Buffer : ARRAY [0..BufferSize-1] OF CHAR;
    Used : CARDINAL;
    InUse : BOOLEAN;
    Raw : BOOLEAN;
    Column : CARDINAL;
    SinceEscape : CARDINAL; (* characters *)
    Spooler : SpoolerName;

(* Acorn: 13BFF *)
PROCEDURE PrinterDriver (operation : DeviceOperation; name, data : ARRAY OF CHAR;
                         interface : DevInterfaceP) : INTEGER;
VAR
    r6 : INTEGER;
    v8 : INTEGER;
    r4 : INTEGER;
    v16 : CARDINAL;
    big32 : SpoolerName;
    v24 : CARDINAL;
    v28 : CARDINAL;
    v32 : CARDINAL;
    big4 : ARRAY [0..3] OF CHAR;
    big8 : ARRAY [0..7] OF CHAR;
    v44 : BOOLEAN;
    big160 : ARRAY [1..20] OF Reply;
    unused52 : CARDINAL;
    unused56 : CARDINAL;
    v60 : CARDINAL;
    v64 : CARDINAL;
    big16 : ARRAY [0..15] OF CHAR;
    big8x : ByteBlock;

    (* Makes ready for the answer of a machine that has a printer. Acorn: 13BCC *)
    PROCEDURE Listen (VAR answer : ARRAY OF CHAR) : CARDINAL;
    VAR
            big24 : ReceiveBlock;
    BEGIN
            big24.Station := 0;
            big24.Network := 0;
            big24.Port := 158;
            big24.Buffer := ADR (answer [0]);
            big24.Length := LengthC (answer);
            RETURN OpenReceive (big24)
    END Listen;

BEGIN
    v16 := 0;
    IF FindC (name, "#", v16) THEN
        ExtractCC (name, v16 + 1, LengthC (name), big32);
        name [v16] := 0C;
        Capitalize (big32);
        IF NOT EqualIgnoringCase (big32, Spooler) THEN
            CopyCC (big32, Spooler);
            v16 := 0;
            v44 := FALSE;
            WHILE (v16 <= 30) AND NOT v44 AND (Spooler [v16] # 0C) DO
                v44 := (Spooler [v16] > "9") OR (Spooler [v16] < ".");
                INC (v16)
            END;
            IF v44 THEN
                v24 := LengthC (big32);
                FOR v16 := 0 TO 5 DO
                    IF v24 < v16 + 1 THEN
                        big8 [v16] := " "
                    ELSE
                        big8 [v16] := big32 [v16]
                    END
                END;
                v64 := 0;
                REPEAT
                    INC (v64);
                    big160 [v64].Handle := Listen (big160 [v64].Answer)
                UNTIL CARDINAL (big160 [v64].Handle) = 0;
                DEC (v64);
                big8 [6] := 1C;
                big8 [7] := 0C;
                IF Transmit (0, 159, big8, 8) = 0 THEN
                    v32 := 0;
                    FOR r6 := 1 TO v64 DO
                        v60 := WaitForReply (big160 [r6].Handle, 1000);
                        IF v60 # NoReply THEN
                            big16 [0] := CHAR (big160 [r6].Handle);
                            v8 := TKCALL (7, 17, ADR (big16 [0]));
                            IF ((big160 [r6].Answer [0] = 0C) OR (big160 [r6].Answer [0] = 3C))
                                AND (v32 = 0) THEN
                                v32 := ORD (big16 [3]);
                                v28 := ORD (big16 [4])
                            END
                        ELSE
                            CloseReceive (big160 [r6].Handle)
                        END
                    END;
                    IF v32 = 0 THEN
                        r4 := FileErrorAbout (BadNetworkID, big32)
                    END
                ELSE
                    FOR r6 := 1 TO v64 DO
                        CloseReceive (big160 [r6].Handle)
                    END;
                    r4 := FileError (36)
                END
            ELSE
                r4 := ParseStation (Spooler, v28, v32)
            END;
            big4 [0] := 3C;
            big4 [1] := CHAR (v32);
            big4 [2] := CHAR (v28);
            (* FAULT: this can't be true, as TKCALL gives a CARDINAL. So if there is no such printer
               server, that isn't an error. *)
            IF TKCALL (7, 19, ADR (big4 [0])) < 0 THEN
                r4 := BBCError (REGISTER (1))
            END;
            IF r4 < 0 THEN
                Spooler [0] := 0C;
                RETURN r4
            END
        END
    END;
    r4 := 0;
    CASE operation OF
        DevAdd :
            Initialise
    |   DevOpen :
            r4 := OpenStream (interface^.Mode, name, data, interface^.StreamRef)
    |   DevSaveFile :
            r4 := StartPrinter ();
            IF r4 >= 0 THEN
                Raw := EqualIgnoringCase ("rawlp", name);
                WITH interface^.Buffer DO
                    IF Length # 0 THEN
                        v16 := 0;
                        IF CARDINAL (Data) >= 0FFFF0000H THEN
                            big8x.Address := ADR (Data^ [0]);
                            WHILE (v16 <= Length - 1) AND (r4 >= 0) DO
                                v8 := TKCALL (7, 5, ADR (big8x));
                                r4 := Put (big8x.Byte);
                                INC (v16);
                                INC (big8x.Address)
                            END
                        ELSE
                            WHILE (v16 <= Length - 1) AND (r4 >= 0) DO
                                r4 := Put (Data^ [v16]);
                                INC (v16)
                            END
                        END;
                        r4 := Flush ()
                    END
                END;
                StopPrinter
            END
    |   DevCapabilities :
            r4 := Describe (name, data, interface^.Capabilities)
    |   DevRemove, DevLogon, DevLogoff :
    ELSE
        r4 := IOError (IllegalOperation)
    END;
    RETURN r4
END PrinterDriver;

(* Acorn: 13FE4 *)
PROCEDURE Initialise;
BEGIN
    Used := 0;
    InUse := FALSE;
    Column := 0;
    SinceEscape := 0
END Initialise;

(* A program is about to run, or has ended. Acorn: 13FF7 *)
PROCEDURE PushEnvironment;
VAR
    result : INTEGER;
BEGIN
    result := Flush ()
END PushEnvironment;

(* A program is about to run, or has ended. Acorn: 14003 *)
PROCEDURE PopEnvironment;
VAR
    result : INTEGER;
BEGIN
    result := Flush ()
END PopEnvironment;

(* Puts a character in the buffer. A new line needs a return too. Acorn: 1400F *)
PROCEDURE Put (ch : CHAR) : INTEGER;
VAR
    result : INTEGER;
BEGIN
    IF ch = 12C THEN
        result := Put (15C);
        IF result < 0 THEN
            RETURN result
        END
    END;
    IF Used >= 100 THEN
        result := Flush ();
        IF result < 0 THEN
            RETURN result
        END
    END;
    Buffer [Used] := ch;
    INC (Used);
    RETURN 0
END Put;

(* Prints what is in the buffer. After 20 characters it looks for Escape.

   FAULT: a tab can take the count past 20, and then it never looks again. Acorn: 1404B *)
PROCEDURE Flush () : INTEGER;
VAR
    result : INTEGER;
    ch : CHAR;
    i : CARDINAL;
    r4 : INTEGER;
BEGIN
    r4 := 0;
    OSByte (3, 26);
    i := 0;
    WHILE (i < Used) AND (r4 >= 0) DO
        ch := Buffer [i];
        INC (i);
        IF NOT Raw AND (ch = 11C) THEN
            REPEAT
                result := TKCALL (1, 32);
                INC (Column);
                INC (SinceEscape)
            UNTIL IsTab (Column)
        ELSE
            result := TKCALL (1, CARDINAL (ch));
            IF ch = 12C THEN
                Column := 0
            ELSE
                INC (Column)
            END;
            INC (SinceEscape)
        END;
        IF SinceEscape = 20 THEN
            SinceEscape := 0;
            (* FAULT: this can't be true either. *)
            IF TKCALL (6, 0, 1) < 0 THEN
                r4 := IOError (PrinterNotAvailable)
            END
        END
    END;
    Used := 0;
    OSByte (3, 4);
    RETURN r4
END Flush;

(* Turns the printer on. Acorn: 140F2 *)
PROCEDURE StartPrinter () : INTEGER;
VAR
    result : INTEGER;
    r6 : INTEGER;
    r5 : CARDINAL;
BEGIN
    IF InUse THEN
        RETURN IOError (PrinterInUse)
    END;
    r6 := TKCALL (6, 3, 0);
    r5 := REGISTER (2);
    result := TKCALL (1, 2);
    r6 := TKCALL (6, 0, 1);
    IF (result < 0) OR (r6 < 0) THEN
        result := IOError (PrinterNotAvailable)
    END;
    r6 := TKCALL (6, 3, r5);
    IF result >= 0 THEN
        InUse := TRUE
    END;
    RETURN result
END StartPrinter;

(* Acorn: 14166 *)
PROCEDURE StopPrinter;
VAR
    result : INTEGER;
    r6 : CARDINAL;
    unused : CARDINAL;
BEGIN
    result := TKCALL (6, 3, 0);
    r6 := REGISTER (2);
    result := TKCALL (1, 3);
    result := TKCALL (6, 3, r6);
    InUse := FALSE
END StopPrinter;

(* Acorn: 141A5 *)
PROCEDURE OpenStream (mode : OpenType; name, data : ARRAY OF CHAR; stream : StreamBlockPtr) :
    INTEGER;
VAR
    result : INTEGER;
BEGIN
    result := 0;
    IF mode # OpenOut THEN
        result := IOError (BadOpenType)
    ELSE
        result := StartPrinter ();
        IF result >= 0 THEN
            WITH stream^ DO
                Proc := PrinterStream;
                OpenMode := OpenOut;
                IF EqualIgnoringCase ("rawlp", name) THEN
                    Raw := TRUE;
                    Status := StreamStatus{UserFlag}
                ELSE
                    Raw := FALSE;
                    Status := StreamStatus{}
                END
            END
        END
    END;
    RETURN result
END OpenStream;

(* Acorn: 141F3 *)
PROCEDURE Describe (name, data : ARRAY OF CHAR; VAR capabilities : IOCapabilities) : INTEGER;
BEGIN
    IF EqualIgnoringCase ("rawlp", name) THEN
        capabilities.Operations := OperationBitsSet{OPOutput}
    ELSE
        capabilities.Operations := OperationBitsSet{OPOutput, OPFiltered}
    END;
    capabilities.LeafNameLength := 15;
    capabilities.DeviceWidth := 132;
    capabilities.DeviceHeight := 66;
    RETURN 0
END Describe;

(* Acorn: 1422C *)
PROCEDURE PrinterStream (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
VAR
    result : INTEGER;
    i : CARDINAL;
    text : String;
    capabilities : CapabilitiesPtr;
BEGIN
    result := 0;
    CASE operation OF
        IOStreamData :
            capabilities := CapabilitiesPtr (argument);
            WITH capabilities^ DO
                IF UserFlag IN stream^.Status THEN
                    Operations := OperationBitsSet{OPOutput}
                ELSE
                    Operations := OperationBitsSet{OPOutput, OPFiltered}
                END;
                DeviceWidth := 132;
                DeviceHeight := 66
            END
    |   IOFlushOut :
            result := Flush ()
    |   IOClose :
            result := Flush ();
            StopPrinter
    |   IOWrite :
            result := Put (CHAR (argument));
            IF (result >= 0) AND (CHAR (argument) = 12C) THEN
                result := Flush ()
            END
    |   IOBlockWrite :
            WITH stream^ DO
                i := 0;
                text := String (argument);
                WHILE (i < CARDINAL (Param)) AND (result >= 0) DO
                    result := Put (text^ [i]);
                    INC (i)
                END
            END
    ELSE
        result := IOError (IllegalOperation)
    END;
    RETURN result
END PrinterStream;

BEGIN
    Spooler [0] := 0C
END Printer.
