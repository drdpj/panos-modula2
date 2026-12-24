IMPLEMENTATION MODULE SerialPort;

(* The device rs423:, which is the BBC Micro's serial port.
   This is module 44 of Panos 1.40. *)

IMPORT IOSupport;
FROM SYSTEM IMPORT REGISTER, TKCALL, WORD;
FROM BBC IMPORT OSByte;
FROM Error IMPORT FileFacilityErrors, IOFacilityErrors;
FROM File IMPORT FileErrorAbout;
FROM IO IMPORT CapabilitiesPtr, DevInterfaceP, DeviceOperation, OpenModes, OpenType,
    OperationBits, OperationBitsSet, StreamBlockPtr, StreamOperation, StreamStatus,
    StreamStatusBits;
FROM IOSupport IMPORT IOError;
FROM Strings IMPORT FindC;
FROM SystemTypes IMPORT String;

VAR
    Readers : CARDINAL;

(* Acorn: 142DC *)
PROCEDURE SerialDriver (operation : DeviceOperation; name, data : ARRAY OF CHAR;
                        interface : DevInterfaceP) : INTEGER;
VAR
    result : INTEGER;
    place : CARDINAL;
BEGIN
    result := 0;
    place := 0;
    IF FindC (name, "#", place) THEN
        RETURN FileErrorAbout (BadFSName, name)
    END;
    CASE operation OF
        DevOpen :
            WITH interface^.StreamRef^ DO
                Proc := SerialStream;
                OpenMode := interface^.Mode;
                Status := StreamStatus{UserFlag};
                IF OpenMode IN OpenModes{OpenIn, OpenUpdate} THEN
                    IF Readers = 0 THEN
                        IOSupport.OSByte (21, 1);
                        IOSupport.OSByte (2, 2)
                    END;
                    INC (Readers)
                END
            END
    |   DevCapabilities :
            WITH interface^ DO
                Capabilities.Operations := OperationBitsSet{OPInput, OPOutput};
                Capabilities.LeafNameLength := 15;
                Capabilities.DeviceWidth := 0;
                Capabilities.DeviceHeight := 0
            END
    |   DevAdd, DevRemove, DevLogon, DevLogoff :
    ELSE
        result := IOError (IllegalOperation)
    END;
    RETURN result
END SerialDriver;

(* Acorn: 1439D *)
PROCEDURE SerialStream (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
VAR
    i : CARDINAL;
    result : INTEGER;
    ignored : INTEGER;
    text : String;
    chip : String;
    capabilities : CapabilitiesPtr;
    streams : CARDINAL;
    x : CARDINAL;
    y : CARDINAL;
    carry : BOOLEAN;
BEGIN
    result := 0;
    CASE operation OF
        IOStreamData :
            capabilities := CapabilitiesPtr (argument);
            WITH capabilities^ DO
                CASE stream^.OpenMode OF
                    OpenIn :
                        Operations := OperationBitsSet{OPInput}
                |   OpenOut :
                        Operations := OperationBitsSet{OPOutput}
                |   OpenUpdate :
                        Operations := OperationBitsSet{OPUpdate}
                END;
                IF NOT (UserFlag IN stream^.Status) THEN
                    Operations := Operations + OperationBitsSet{OPFiltered}
                END;
                DeviceWidth := 0;
                DeviceHeight := 0
            END
    |   IOClose :
            IF stream^.OpenMode IN OpenModes{OpenIn, OpenUpdate} THEN
                IF Readers <= 1 THEN
                    Readers := 1;
                    IOSupport.OSByte (2, 0)
                END;
                DEC (Readers)
            END
    |   IORead :
            REPEAT
                ignored := TKCALL (6, 145, 1)
            UNTIL NOT (0 IN BITSET (REGISTER (8)));
            result := REGISTER (3)
    |   IOBlockRead :
            WITH stream^ DO
                i := 0;
                text := String (argument);
                WHILE (i < CARDINAL (Param)) AND (result >= 0) DO
                    REPEAT
                        ignored := TKCALL (6, 145, 1)
                    UNTIL NOT (0 IN BITSET (REGISTER (8)));
                    text^ [i] := CHAR (REGISTER (3));
                    INC (i)
                END;
                Param := WORD (i)
            END
    |   IOWrite :
            ignored := TKCALL (6, 3, 7);
            streams := REGISTER (2);
            ignored := TKCALL (1, argument);
            IOSupport.OSByte (3, streams)
    |   IOBlockWrite :
            ignored := TKCALL (6, 3, 7);
            streams := REGISTER (2);
            chip := String(-16);
            WITH stream^ DO
                i := 0;
                text := String (argument);
                WHILE i < CARDINAL (Param) DO
                    REPEAT
                    UNTIL 6 IN BITSET (chip^ [0]);
                    chip^ [2] := text^ [i];
                    INC (i)
                END
            END;
            IOSupport.OSByte (3, streams)
    |   IOBytesOutstanding :
            WITH stream^ DO
                IF stream^.OpenMode = OpenOut THEN
                    result := IOError (IllegalOperation)
                ELSE
                    result := OSByte (x, y, carry, 128, 254, 0);
                    Param := WORD (x);
                    result := 0
                END
            END
    |   IOFlushOut :
    ELSE
        result := IOError (IllegalOperation)
    END;
    RETURN result
END SerialStream;

BEGIN
    Readers := 0
END SerialPort.
