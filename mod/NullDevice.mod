IMPLEMENTATION MODULE NullDevice;

(* The device null:, which has nothing to read and forgets what is written.
   This is module 46 of Panos 1.40. *)

FROM SYSTEM IMPORT WORD;
FROM Error IMPORT IOFacilityErrors;
FROM IO IMPORT CapabilitiesPtr, DevInterfaceP, DeviceOperation, OpenType, OperationBits,
    OperationBitsSet, StreamBlockPtr, StreamOperation, StreamStatus, StreamStatusBits;
FROM IOSupport IMPORT IOError;

(* Acorn: 146E4 *)
PROCEDURE NullDriver (operation : DeviceOperation; name, data : ARRAY OF CHAR;
                      interface : DevInterfaceP) : INTEGER;
VAR
    result : INTEGER;
BEGIN
    result := 0;
    CASE operation OF
        DevOpen :
            WITH interface^.StreamRef^ DO
                Proc := NullStream;
                OpenMode := interface^.Mode;
                Status := StreamStatus{FileEnd}
            END
    |   DevLoadFile :
            interface^.Buffer.Length := 0
    |   DevCapabilities :
            WITH interface^ DO
                Capabilities.Operations := OperationBitsSet{OPInput, OPOutput, OPUpdate, OPSeek};
                Capabilities.LeafNameLength := 15;
                Capabilities.DeviceWidth := 0;
                Capabilities.DeviceHeight := 0
            END
    |   DevAdd, DevRemove, DevSaveFile, DevLogon, DevLogoff :
    ELSE
        result := IOError (IllegalOperation)
    END;
    RETURN result
END NullDriver;

(* Acorn: 1475B *)
PROCEDURE NullStream (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
VAR
    result : INTEGER;
    capabilities : CapabilitiesPtr;
BEGIN
    result := 0;
    CASE operation OF
        IOStreamData :
            capabilities := CapabilitiesPtr (argument);
            WITH capabilities^ DO
                CASE stream^.OpenMode OF
                    OpenIn :
                        Operations := OperationBitsSet{OPInput, OPSeek}
                |   OpenOut :
                        Operations := OperationBitsSet{OPOutput, OPSeek}
                |   OpenUpdate :
                        Operations := OperationBitsSet{OPUpdate, OPSeek}
                END;
                DeviceWidth := 0;
                DeviceHeight := 0
            END
    |   IORead, IOCurrentByte, IOBlockRead :
            IF stream^.OpenMode = OpenOut THEN
                result := IOError (IllegalOperation)
            ELSE
                result := IOError (EndFile)
            END;
            stream^.Param := WORD (0)
    |   IOWrite, IOBlockWrite :
            IF stream^.OpenMode = OpenIn THEN
                result := IOError (IllegalOperation)
            END
    END;
    RETURN result
END NullStream;

BEGIN

END NullDevice.
