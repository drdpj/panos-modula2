IMPLEMENTATION MODULE XIO;

(* This is module 40 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS;
FROM IO IMPORT AddDevice, BlockRead, BlockWrite, BytesOutstanding, CloseStream, ControlStream,
    CurrentByte, DevProc, DeviceType, EndOfFile, ErrorStream, FindInput, FindOutput, FindUpdate,
    FlushOutput, FullDeviceType, FullStreamType, GetFileOffset, GetTabs, IOCapabilities,
    InputStream, OutputStream, ReadByte, RemoveDevice, SBlockRead, SBlockWrite, SCurrentByte,
    SFlushOutput, SReadByte, SWriteByte, SelectInput, SelectOutput, SelectUpdate,
    SetControlStream, SetErrorStream, SetFileOffset, SetTabs, StreamType, WriteByte;
FROM Signals IMPORT SystemSignal;

(* Acorn: 131A0 *)
PROCEDURE XAddDevice(DName  : ARRAY OF CHAR;
                     DeviceProc : DevProc);
VAR
    result : INTEGER;
BEGIN
    result := AddDevice (DName, DeviceProc);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XAddDevice;

(* Acorn: 131BE *)
PROCEDURE XRemoveDevice(DName  : ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := RemoveDevice (DName);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XRemoveDevice;

(* Acorn: 131D9 *)
PROCEDURE XFindInput(Destination: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := FindInput (Destination);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN result
END XFindInput;

(* Acorn: 131F6 *)
PROCEDURE XFindOutput(Destination: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := FindOutput (Destination);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN result
END XFindOutput;

(* Acorn: 13213 *)
PROCEDURE XFindUpdate(Destination: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := FindUpdate (Destination);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN result
END XFindUpdate;

(* Acorn: 13230 *)
PROCEDURE XCloseStream(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := CloseStream (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XCloseStream;

(* Acorn: 13248 *)
PROCEDURE XSelectInput(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SelectInput (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSelectInput;

(* Acorn: 13260 *)
PROCEDURE XSelectOutput(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SelectOutput (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSelectOutput;

(* Acorn: 13278 *)
PROCEDURE XSelectUpdate(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SelectUpdate (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSelectUpdate;

(* Acorn: 13290 *)
PROCEDURE XSetControlStream(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SetControlStream (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSetControlStream;

(* Acorn: 132A8 *)
PROCEDURE XSetErrorStream(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SetErrorStream (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSetErrorStream;

(* Acorn: 132C0 *)
PROCEDURE XInputStream(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := InputStream ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XInputStream;

(* Acorn: 132D7 *)
PROCEDURE XOutputStream(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := OutputStream ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XOutputStream;

(* Acorn: 132EE *)
PROCEDURE XControlStream(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := ControlStream ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XControlStream;

(* Acorn: 13305 *)
PROCEDURE XErrorStream(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := ErrorStream ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XErrorStream;

(* Acorn: 1331C *)
PROCEDURE XWriteByte(TheByte: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := WriteByte (TheByte);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XWriteByte;

(* Acorn: 13334 *)
PROCEDURE XReadByte(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := ReadByte ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XReadByte;

(* Acorn: 1334B *)
PROCEDURE XCurrentByte(): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := CurrentByte ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XCurrentByte;

(* Acorn: 13362 *)
PROCEDURE XBlockRead(BockLength: CARDINAL; BufferAddress: ADDRESS): CARDINAL;
VAR
    result : INTEGER;
    count : CARDINAL;
BEGIN
    result := BlockRead (count, BockLength, BufferAddress);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN count
END XBlockRead;

(* Unlike BlockWrite, this does not say how much was written. Acorn: 13383 *)
PROCEDURE XBlockWrite(BlockLength: CARDINAL; BufferAddress: ADDRESS);
VAR
    result : INTEGER;
    count : CARDINAL;
BEGIN
    result := BlockWrite (count, BlockLength, BufferAddress);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XBlockWrite;

(* Acorn: 133A1 *)
PROCEDURE XSWriteByte(StreamNumber: CARDINAL; TheByte: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SWriteByte (StreamNumber, TheByte);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XSWriteByte;

(* Acorn: 133BC *)
PROCEDURE XSReadByte(StreamNumber: CARDINAL): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := SReadByte (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN result
END XSReadByte;

(* Acorn: 133D6 *)
PROCEDURE XSCurrentByte(StreamNumber: CARDINAL): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := SCurrentByte (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN result
END XSCurrentByte;

(* Acorn: 133F0 *)
PROCEDURE XSBlockRead(StreamNumber: CARDINAL; BlockLength: CARDINAL;
                        BufferAddress: ADDRESS): CARDINAL;
VAR
    result : INTEGER;
    count : CARDINAL;
BEGIN
    result := SBlockRead (count, StreamNumber, BlockLength, BufferAddress);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN count
END XSBlockRead;

(* Unlike SBlockWrite, this does not say how much was written. Acorn: 13414 *)
PROCEDURE XSBlockWrite(StreamNumber: CARDINAL; BlockLength: CARDINAL;
                        BufferAddress: ADDRESS);
VAR
    result : INTEGER;
    count : CARDINAL;
BEGIN
    result := SBlockWrite (count, StreamNumber, BlockLength, BufferAddress);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XSBlockWrite;

(* Acorn: 13435 *)
PROCEDURE XGetFileOffset(StreamNumber: CARDINAL): CARDINAL;
VAR
    result : INTEGER;
    offset : CARDINAL;
BEGIN
    result := GetFileOffset (offset, StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN offset
END XGetFileOffset;

(* Acorn: 13453 *)
PROCEDURE XSetFileOffset(StreamNumber: CARDINAL; Offset: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SetFileOffset (StreamNumber, Offset);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XSetFileOffset;

(* Acorn: 1346E *)
PROCEDURE XBytesOutstanding(StreamNumber: CARDINAL): CARDINAL;
VAR
    result : INTEGER;
    count : CARDINAL;
BEGIN
    result := BytesOutstanding (count, StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN count
END XBytesOutstanding;

(* Acorn: 1348C *)
PROCEDURE XFlushOutput();
VAR
    result : INTEGER;
BEGIN
    result := FlushOutput ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END
END XFlushOutput;

(* Acorn: 134A1 *)
PROCEDURE XSFlushOutput(StreamNumber: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := SFlushOutput (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSFlushOutput;

(* Acorn: 134B9 *)
PROCEDURE XEndOfFile(StreamNumber: CARDINAL): BOOLEAN;
VAR
    result : INTEGER;
BEGIN
    result := EndOfFile (StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN result = 1
END XEndOfFile;

(* Acorn: 134DB *)
PROCEDURE XDeviceType(VAR Capabilities: IOCapabilities;
                        Name: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := DeviceType (Capabilities, Name);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XDeviceType;

(* Acorn: 134F9 *)
PROCEDURE XFullDeviceType (VAR Capabilities : IOCapabilities; Name : ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := FullDeviceType (Capabilities, Name);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XFullDeviceType;

(* Acorn: 13517 *)
PROCEDURE XStreamType (VAR Capabilities : IOCapabilities; StreamNumber : CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := StreamType (Capabilities, StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XStreamType;

(* Acorn: 13532 *)
PROCEDURE XFullStreamType (VAR Capabilities : IOCapabilities; StreamNumber : CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := FullStreamType (Capabilities, StreamNumber);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XFullStreamType;

(* Acorn: 1354D *)
PROCEDURE XSetTabs(TabString: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := SetTabs (TabString);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XSetTabs;

(* Returns the length of the string. Acorn: 13568 *)
PROCEDURE XGetTabs(VAR TabString: ARRAY OF CHAR): CARDINAL;
VAR
    length : CARDINAL;
    result : INTEGER;
BEGIN
    result := GetTabs (TabString, length);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN length
END XGetTabs;

BEGIN

END XIO.
