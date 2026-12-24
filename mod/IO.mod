IMPLEMENTATION MODULE IO;

(* Streams and devices. A number of a stream is the address of its record.
   This is module 34 of Panos 1.40. *)

IMPORT IOSupport;
FROM SYSTEM IMPORT ADDRESS, ADR, WORD;
FROM Error IMPORT ErrorCode, Facility, IOFacilityErrors;
FROM Failures IMPORT InitialisationFails, Panic;
FROM IOSupport IMPORT AddAllDevices, GetTabStops, IOError, IOErrorAbout, SetTabStops, SplitName;
FROM Separators IMPORT Colon;
FROM Storage IMPORT ALLOCATE, DEALLOCATE;
FROM Store IMPORT SystemAllocateHere;
FROM Strings IMPORT ConcatCC, CopyCC, CopyCS, Dispose, LengthC;
FROM Utils IMPORT EqualIgnoringCase;

CONST
    Valid = 6D6A7321H; (* "!sjm", in a stream that is open *)
    Closed = 1237A6D6H;
    StreamsInSection = 8;

TYPE
    SectionPtr = POINTER TO Section;
    Section = RECORD
        Next : SectionPtr;
        Streams : ARRAY [0..StreamsInSection-1] OF StreamBlock;
    END;
    EnvironmentPtr = POINTER TO Environment;
    Environment = RECORD
        Outer : EnvironmentPtr; (* that of the program before *)
        Sections : SectionPtr;
        Input, Output, Control, Error : StreamBlockPtr; (* what the program before had selected *)
    END;

VAR
    EndError : INTEGER;
    StreamError : INTEGER;
    OperationError : INTEGER;
    Current : EnvironmentPtr;
    Starting : BOOLEAN;
    SelectedInput : StreamBlockPtr;
    SelectedOutput : StreamBlockPtr;
    SelectedControl : StreamBlockPtr;
    SelectedError : StreamBlockPtr;
    Null : StreamBlockPtr; (* the stream that is selected when nothing is *)
    Devices : DevicePtr;

(* Starts IO and the device drivers. The heap must be ready. If there is no room, Panos stops.
   Acorn: 0DBE4 *)
PROCEDURE Initialise;
BEGIN
    EndError := IOError (EndFile);
    StreamError := IOError (BadStreamNumber);
    OperationError := IOError (IllegalOperation);
    Current := NIL;
    Devices := NIL;
    IOSupport.Initialise;
    Starting := TRUE;
    IF PushEnvironment () < 0 THEN
        InitialisationFails ("IO", "failed to create I/O environment")
    END
END Initialise;

(* What a stream does that isn't open: it can only be closed. Acorn: 0DC25 *)
PROCEDURE NotOpen (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
BEGIN
    IF operation = IOClose THEN
        RETURN 0
    END;
    RETURN StreamError
END NotOpen;

(* Was the stream opened by the program that is running? Acorn: 0DC38 *)
PROCEDURE IsInEnvironment (stream : StreamBlockPtr) : BOOLEAN;
VAR
    r7 : StreamBlockPtr;
    r6 : CARDINAL;
BEGIN
    r6 := 0;
    REPEAT
        r7 := StreamByNumber (r6);
        INC (r6)
    UNTIL (r7 = NIL) OR (r7 = stream);
    RETURN r7 = stream
END IsInEnvironment;

(* Makes eight streams that aren't open. Returns NIL if there is no room. Acorn: 0DC5F *)
PROCEDURE NewSection () : SectionPtr;
VAR
    r5 : INTEGER;
    result : INTEGER;
    v12 : SectionPtr;
BEGIN
    result := SystemAllocateHere (v12, 548);
    IF result < 0 THEN
        RETURN NIL
    ELSE
        WITH v12^ DO
            Next := NIL;
            FOR r5 := 0 TO 7 DO
                WITH Streams [r5] DO
                    Validity := 6D6A7321H;
                    Status := StreamStatus{Free};
                    Proc := NotOpen;
                    ObjectName.Length := 0;
                    PromptStream := INTEGER (Null)
                END
            END
        END;
        RETURN v12
    END
END NewSection;

(* A program is about to run. Acorn: 0DCB3 *)
PROCEDURE PushEnvironment () : INTEGER;
VAR
    stream : StreamBlockPtr;
    unused : CARDINAL;
    v12 : EnvironmentPtr;
    unused2 : CARDINAL;
BEGIN
    ALLOCATE (v12, 24);
    IF v12 = NIL THEN
        RETURN IOError (NoWorkspace)
    END;
    v12^.Sections := NewSection ();
    IF v12^.Sections = NIL THEN
        DEALLOCATE (v12, 24);
        RETURN IOError (NoWorkspace)
    END;
    v12^.Outer := Current;
    Current := v12;
    WITH Current^ DO
        Input := SelectedInput;
        Output := SelectedOutput;
        Control := SelectedControl;
        Error := SelectedError
    END;
    IF Starting THEN
        Starting := FALSE;
        AddAllDevices;
        stream := StreamByNumber (0);
        WITH stream^ DO
            Status := StreamStatus{Protected};
            Proc := NotOpen
        END;
        Null := stream;
        SelectedInput := stream;
        SelectedOutput := stream;
        SelectedControl := stream;
        SelectedError := stream
    END;
    IOSupport.PushEnvironment;
    RETURN 0
END PushEnvironment;

(* A program has ended. Its streams are closed, and its devices are removed. Acorn: 0DD39 *)
PROCEDURE PopEnvironment;
VAR
    v4 : EnvironmentPtr;
    device : DevicePtr;
    before : DevicePtr;
    result : INTEGER;
    unused : CARDINAL;
    unused2 : CARDINAL;
BEGIN
    IF Current^.Outer = NIL THEN
        Panic ("IO.PopEnvironment fails - no saved environment")
    END;
    IOSupport.PopEnvironment;
    ReleaseAllStreams;
    device := Devices;
    WHILE device # NIL DO
        before := device^.Next;
        IF device^.Environment = Current THEN
            result := RemoveTheDevice (device^.Name, FALSE)
        END;
        device := before
    END;
    v4 := Current;
    Current := Current^.Outer;
    WITH v4^ DO
        SelectedInput := Input;
        SelectedOutput := Output;
        SelectedControl := Control;
        SelectedError := Error
    END
END PopEnvironment;

(* Panos is about to end. Acorn: 0DD92 *)
PROCEDURE RemoveAllDevices;
VAR
    result : INTEGER;
BEGIN
    WHILE Devices # NIL DO
        result := RemoveTheDevice (Devices^.Name, TRUE)
    END
END RemoveAllDevices;

(* Returns one of the streams of the program that is running, or NIL. Acorn: 0DDAF *)
PROCEDURE StreamByNumber (number : CARDINAL) : StreamBlockPtr;
VAR
    r7 : SectionPtr;
    r6 : CARDINAL;
    r5 : CARDINAL;
BEGIN
    r6 := number DIV 8;
    r5 := number MOD 8;
    r7 := Current^.Sections;
    WHILE (r6 # 0) AND (r7 # NIL) DO
        r7 := r7^.Next;
        DEC (r6)
    END;
    IF r7 = NIL THEN
        RETURN NIL
    END;
    RETURN ADR (r7^.Streams [r5])
END StreamByNumber;

(* Finds a stream that isn't in use.

   FAULT: if there is no room for another, this returns the null stream, and not NIL. So the null
   stream itself is opened, and then reading with nothing selected reads from that. Acorn: 0DDF5
   *)
PROCEDURE NewStream () : StreamBlockPtr;
VAR
    i : CARDINAL;
    stream : StreamBlockPtr;
    v12 : SectionPtr;
    r4 : BOOLEAN;
BEGIN
    stream := Null;
    v12 := Current^.Sections;
    r4 := FALSE;
    WHILE (v12 # NIL) AND NOT r4 DO
        WITH v12^ DO
            i := 0;
            WHILE (i < 8) AND NOT r4 DO
                IF Free IN Streams [i].Status THEN
                    stream := ADR (Streams [i]);
                    WITH stream^ DO
                        Status := StreamStatus{Free};
                        Validity := 6D6A7321H;
                        Proc := NotOpen;
                        Param := WORD (0)
                    END;
                    r4 := TRUE
                END;
                INC (i)
            END
        END;
        IF (v12^.Next = NIL) AND NOT r4 THEN
            v12^.Next := NewSection ()
        END;
        v12 := v12^.Next
    END;
    RETURN stream
END NewStream;

(* Closes a stream, unless it is protected. Acorn: 0DE76 *)
PROCEDURE ReleaseStream (stream : StreamBlockPtr) : INTEGER;
VAR
    result : INTEGER;
BEGIN
    result := 0;
    WITH stream^ DO
        IF NOT (Protected IN Status) THEN
            result := Proc (stream, IOClose, 0);
            Validity := 1237A6D6H;
            Status := StreamStatus{Free};
            Proc := NotOpen;
            IF ObjectName.Length # 0 THEN
                Dispose (ObjectName.Data);
                ObjectName.Length := 0
            END;
            PromptStream := INTEGER (Null)
        END
    END;
    RETURN result
END ReleaseStream;

(* Closes every stream of the current environment. Errors are ignored. Acorn: 0DEB6 *)
PROCEDURE ReleaseAllStreams;
VAR
    stream : StreamBlockPtr;
    r6 : CARDINAL;
BEGIN
    r6 := 0;
    LOOP
        stream := StreamByNumber (r6);
        IF stream = NIL THEN
            EXIT
        END;
        IF ReleaseStream (stream) < 0 THEN
        END;
        INC (r6)
    END
END ReleaseAllStreams;

(* Finds a device, and the one before it in the list. Acorn: 0DED8 *)
PROCEDURE FindDevice (name : ARRAY OF CHAR; VAR before, found : DevicePtr) : BOOLEAN;
BEGIN
    found := Devices;
    before := NIL;
    WHILE (found # NIL) AND NOT EqualIgnoringCase (found^.Name, name) DO
        before := found;
        found := found^.Next
    END;
    RETURN found # NIL
END FindDevice;

(* Acorn: 0DF20 *)
PROCEDURE AddDevice(DName  : ARRAY OF CHAR;
                    DeviceProc : DevProc): INTEGER;
VAR
    device : DevicePtr;
    before : DevicePtr;
    result : INTEGER;
BEGIN
    IF LengthC (DName) > 10 THEN
        RETURN IOErrorAbout (BadDeviceName, DName)
    END;
    IF FindDevice (DName, before, device) AND (device^.Environment = Current) THEN
        RETURN IOErrorAbout (DuplicateDevice, DName)
    END;
    ALLOCATE (device, 28);
    IF device = NIL THEN
        RETURN IOError (NoWorkspace)
    END;
    WITH device^ DO
        Driver := DeviceProc;
        CopyCC (DName, Name);
        Environment := Current;
        Next := NIL
    END;
    result := DeviceProc (DevAdd, DName, "", NIL);
    IF result < 0 THEN
        DEALLOCATE (device, 28);
        RETURN result
    END;
    device^.Next := Devices;
    Devices := device;
    RETURN 0
END AddDevice;

(* What a stream does whose device has been removed. Acorn: 0DFD1 *)
PROCEDURE DeviceGone (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
BEGIN
    RETURN ErrorCode (IOFacility, 19, stream^.ObjectName.Data^)
END DeviceGone;

(* Removes a device of the current environment. The driver is told, but can't refuse. "name" can be
   the one in the device itself. Acorn: 0DFEA *)
PROCEDURE RemoveTheDevice (name : ARRAY OF CHAR; closeStreams : BOOLEAN) : INTEGER;
VAR
    device : DevicePtr;
    before : DevicePtr;
    stream : StreamBlockPtr;
    r6 : CARDINAL;
    result : INTEGER;
    v24 : INTEGER;
BEGIN
    IF FindDevice (name, before, device) AND (device^.Environment = Current) THEN
        IF closeStreams THEN
            r6 := 0;
            REPEAT
                stream := StreamByNumber (r6);
                INC (r6);
                IF stream^.DeviceID = device THEN
                    result := CloseStream (CARDINAL (stream));
                    stream^.Proc := DeviceGone
                END
            UNTIL stream = NIL
        END;
        IF before = NIL THEN
            Devices := device^.Next
        ELSE
            before^.Next := device^.Next
        END;
        v24 := device^.Driver (DevRemove, name, "", NIL);
        DEALLOCATE (device, 28);
        RETURN 0
    ELSE
        RETURN ErrorCode (IOFacility, 3, name)
    END
END RemoveTheDevice;

(* Acorn: 0E078 *)
PROCEDURE RemoveDevice(DName  : ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN RemoveTheDevice (DName, TRUE)
END RemoveDevice;

(* Opens a stream, or finds one of those that have a name of their own. Acorn: 0E089 *)
PROCEDURE FindStream (name : ARRAY OF CHAR; mode : OpenType) : INTEGER;
VAR
    stream : StreamBlockPtr;
    result : INTEGER;
    device : DevicePtr;
    r5 : INTEGER;
    buffer : ARRAY [0..28] OF CHAR;
    big136 : ARRAY [0..133] OF CHAR;
    big164 : ARRAY [0..163] OF CHAR;
    request : DevInterfaceR;
    v36 : BOOLEAN;
BEGIN
    r5 := SplitName (name, device, buffer, big136, TRUE, v36, TRUE, TRUE);
    IF r5 >= 0 THEN
        IF v36 THEN
            stream := StreamBlockPtr (r5);
            IF (stream^.OpenMode # mode) AND (stream^.OpenMode # OpenUpdate) THEN
                r5 := OperationError
            END
        ELSE
            stream := NewStream ();
            IF stream = NIL THEN
                r5 := IOError (NotEnoughStreams)
            ELSE
                stream^.DeviceID := device;
                ConcatCC (buffer, Colon, big164);
                ConcatCC (big164, big136, big164);
                WITH stream^ DO
                    ObjectName.Data := CopyCS (big164);
                    ObjectName.Length := LengthC (big164)
                END;
                WITH request DO
                    Mode := mode;
                    StreamRef := stream
                END;
                r5 := stream^.DeviceID^.Driver (DevOpen, buffer, big136, ADR (request));
                IF r5 < 0 THEN
                    result := ReleaseStream (stream)
                END
            END
        END
    END;
    IF r5 >= 0 THEN
        r5 := INTEGER (stream)
    END;
    RETURN r5
END FindStream;

(* Acorn: 0E188 *)
PROCEDURE FindInput(Destination: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN FindStream (Destination, OpenIn)
END FindInput;

(* Acorn: 0E199 *)
PROCEDURE FindOutput(Destination: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN FindStream (Destination, OpenOut)
END FindOutput;

(* Acorn: 0E1AA *)
PROCEDURE FindUpdate(Destination: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN FindStream (Destination, OpenUpdate)
END FindUpdate;

(* Closes a stream. One that belongs to another environment stays open, but that isn't an error.
   FAULT: if it was the control or error stream, that is still remembered. Acorn: 0E1BB *)
PROCEDURE CloseStream(StreamNumber: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    ELSE
        IF IsInEnvironment (stream) THEN
            IF stream = SelectedInput THEN
                SelectedInput := Null
            END;
            IF stream = SelectedOutput THEN
                SelectedOutput := Null
            END;
            RETURN ReleaseStream (stream)
        END;
        RETURN 0
    END
END CloseStream;

(* FAULT: when a stream is refused, what was selected before is lost. Acorn: 0E1F6 *)
PROCEDURE Select (mode : OpenType; StreamNumber : CARDINAL; VAR selected : StreamBlockPtr) :
    INTEGER;
BEGIN
    selected := StreamBlockPtr (StreamNumber);
    IF selected^.Validity # 6D6A7321H THEN
        selected := Null;
        RETURN StreamError
    END;
    IF (selected^.OpenMode # mode) AND (selected^.OpenMode # OpenUpdate) AND (mode # OpenNull)
        THEN
        selected := Null;
        RETURN OperationError
    END;
    RETURN 0
END Select;

(* Acorn: 0E233 *)
PROCEDURE SelectInput(StreamNumber: CARDINAL): INTEGER;
BEGIN
    RETURN Select (OpenIn, StreamNumber, SelectedInput)
END SelectInput;

(* Acorn: 0E244 *)
PROCEDURE SelectOutput(StreamNumber: CARDINAL): INTEGER;
BEGIN
    RETURN Select (OpenOut, StreamNumber, SelectedOutput)
END SelectOutput;

(* Selects a stream for both. Acorn: 0E255 *)
PROCEDURE SelectUpdate(StreamNumber: CARDINAL): INTEGER;
VAR
    result : INTEGER;
BEGIN
    result := Select (OpenUpdate, StreamNumber, SelectedInput);
    SelectedOutput := SelectedInput;
    RETURN result
END SelectUpdate;

(* Acorn: 0E26C *)
PROCEDURE SetControlStream(StreamNumber: CARDINAL): INTEGER;
BEGIN
    RETURN Select (OpenNull, StreamNumber, SelectedControl)
END SetControlStream;

(* Acorn: 0E27D *)
PROCEDURE SetErrorStream(StreamNumber: CARDINAL): INTEGER;
BEGIN
    RETURN Select (OpenNull, StreamNumber, SelectedError)
END SetErrorStream;

(* Returns a stream, or an error if it is the null one. Acorn: 0E28E *)
PROCEDURE UnlessNull (stream : StreamBlockPtr) : INTEGER;
BEGIN
    IF stream = Null THEN
        RETURN IOError (NoStreamSelected)
    END;
    RETURN INTEGER (stream)
END UnlessNull;

(* Acorn: 0E2A4 *)
PROCEDURE InputStream(): INTEGER;
BEGIN
    RETURN UnlessNull (SelectedInput)
END InputStream;

(* Acorn: 0E2B0 *)
PROCEDURE OutputStream(): INTEGER;
BEGIN
    RETURN UnlessNull (SelectedOutput)
END OutputStream;

(* Acorn: 0E2BC *)
PROCEDURE ControlStream(): INTEGER;
BEGIN
    RETURN UnlessNull (SelectedControl)
END ControlStream;

(* Acorn: 0E2C8 *)
PROCEDURE ErrorStream(): INTEGER;
BEGIN
    RETURN UnlessNull (SelectedError)
END ErrorStream;

(* Acorn: 0E2D4 *)
PROCEDURE WriteByte(TheByte: CARDINAL): INTEGER;
BEGIN
    RETURN SelectedOutput^.Proc (SelectedOutput, IOWrite, TheByte)
END WriteByte;

(* Acorn: 0E2E7 *)
PROCEDURE ReadByte(): INTEGER;
BEGIN
    RETURN SelectedInput^.Proc (SelectedInput, IORead, 0)
END ReadByte;

(* Returns the next byte, and leaves it to be read again. Acorn: 0E2F9 *)
PROCEDURE CurrentByte(): INTEGER;
BEGIN
    RETURN SelectedInput^.Proc (SelectedInput, IOCurrentByte, 0)
END CurrentByte;

(* Acorn: 0E30B *)
PROCEDURE BlockRead(VAR BytesInserted: CARDINAL;
                     BlockLength: CARDINAL; BufferAddress: ADDRESS): INTEGER;
VAR
    result : INTEGER;
BEGIN
    WITH SelectedInput^ DO
        Param := WORD (BlockLength);
        result := Proc (SelectedInput, IOBlockRead, BufferAddress);
        BytesInserted := CARDINAL (Param)
    END;
    RETURN result
END BlockRead;

(* Acorn: 0E32B *)
PROCEDURE BlockWrite(VAR BytesWritten: CARDINAL;
                     BlockLength: CARDINAL; BufferAddress: ADDRESS): INTEGER;
VAR
    result : INTEGER;
BEGIN
    WITH SelectedOutput^ DO
        Param := WORD (BlockLength);
        result := Proc (SelectedOutput, IOBlockWrite, BufferAddress);
        BytesWritten := CARDINAL (Param)
    END;
    RETURN result
END BlockWrite;

(* Acorn: 0E34B *)
PROCEDURE SWriteByte(StreamNumber: CARDINAL; TheByte: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IOWrite, TheByte)
END SWriteByte;

(* Acorn: 0E36D *)
PROCEDURE SReadByte(StreamNumber: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IORead, 0)
END SReadByte;

(* Acorn: 0E38E *)
PROCEDURE SCurrentByte(StreamNumber: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IOCurrentByte, 0)
END SCurrentByte;

(* Acorn: 0E3AF *)
PROCEDURE SBlockRead(VAR BytesInserted: CARDINAL;
                     StreamNumber: CARDINAL; BlockLength: CARDINAL;
                     BufferAddress: ADDRESS): INTEGER;
VAR
    stream : StreamBlockPtr;
    r6 : INTEGER;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    ELSE
        stream^.Param := WORD (BlockLength);
        r6 := stream^.Proc (stream, IOBlockRead, BufferAddress);
        BytesInserted := CARDINAL (stream^.Param);
        RETURN r6
    END
END SBlockRead;

(* Acorn: 0E3DD *)
PROCEDURE SBlockWrite(VAR BytesWritten: CARDINAL;
                      StreamNumber: CARDINAL; BlockLength: CARDINAL;
                      BufferAddress: ADDRESS): INTEGER;
VAR
    stream : StreamBlockPtr;
    r6 : INTEGER;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    ELSE
        stream^.Param := WORD (BlockLength);
        r6 := stream^.Proc (stream, IOBlockWrite, BufferAddress);
        BytesWritten := CARDINAL (stream^.Param);
        RETURN r6
    END
END SBlockWrite;

(* Acorn: 0E40B *)
PROCEDURE GetFileOffset(VAR Offset: CARDINAL; StreamNumber: CARDINAL)
                        : INTEGER;
VAR
    stream : StreamBlockPtr;
    r6 : INTEGER;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    r6 := stream^.Proc (stream, IOReadPtr, 0);
    Offset := CARDINAL (stream^.Param);
    RETURN r6
END GetFileOffset;

(* Acorn: 0E435 *)
PROCEDURE SetFileOffset(StreamNumber: CARDINAL; Offset: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IOWritePtr, Offset)
END SetFileOffset;

(* Finds how many bytes can be read without waiting. Acorn: 0E459 *)
PROCEDURE BytesOutstanding(VAR Available: CARDINAL;
                           StreamNumber: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
    r6 : INTEGER;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    r6 := stream^.Proc (stream, IOBytesOutstanding, 0);
    Available := CARDINAL (stream^.Param);
    RETURN r6
END BytesOutstanding;

(* Acorn: 0E483 *)
PROCEDURE FlushOutput(): INTEGER;
BEGIN
    RETURN SelectedOutput^.Proc (SelectedOutput, IOFlushOut, 0)
END FlushOutput;

(* Returns 1 at the end of the file, and 0 if there is more. It may have to read a byte to know,
   so at a keyboard it waits. Acorn: 0E495 *)
PROCEDURE EndOfFile(StreamNumber: CARDINAL): INTEGER;
VAR
    result : INTEGER;
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    ELSE
        IF FileEnd IN stream^.Status THEN
            RETURN 1
        END;
        result := SCurrentByte (StreamNumber);
        IF result < 0 THEN
            IF result = EndError THEN
                RETURN 1
            END;
            RETURN result
        END;
        RETURN 0
    END
END EndOfFile;

(* Acorn: 0E4D2 *)
PROCEDURE SFlushOutput(StreamNumber: CARDINAL): INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IOFlushOut, 0)
END SFlushOutput;

(* Tells about a device, or about the stream if it is a special name. FAULT: for a special name
   only the first three words are set. Acorn: 0E4F3 *)
PROCEDURE FullDeviceType (VAR Capabilities : IOCapabilities; Name : ARRAY OF CHAR) : INTEGER;
VAR
    result : INTEGER;
    v8 : BOOLEAN;
    device : DevicePtr;
    buffer : ARRAY [0..133] OF CHAR;
    big32 : ARRAY [0..28] OF CHAR;
    request : DevInterfaceR;
BEGIN
    result := SplitName (Name, device, big32, buffer, TRUE, v8, TRUE, TRUE);
    IF result >= 0 THEN
        IF v8 THEN
            result := StreamType (Capabilities, CARDINAL (result))
        ELSE
            result := device^.Driver (DevCapabilities, big32, buffer, ADR (request));
            IF result >= 0 THEN
                Capabilities := request.Capabilities
            END
        END
    END;
    RETURN result
END FullDeviceType;

(* Sets only the first three words. Acorn: 0E57B *)
PROCEDURE DeviceType(VAR Capabilities: IOCapabilities;
                        Name: ARRAY OF CHAR): INTEGER;
VAR
    capabilities : IOCapabilities;
    result : INTEGER;
BEGIN
    result := FullDeviceType (capabilities, Name);
    IF result < 0 THEN
        RETURN result
    ELSE
        Capabilities.Operations := capabilities.Operations;
        Capabilities.DeviceWidth := capabilities.DeviceWidth;
        Capabilities.DeviceHeight := capabilities.DeviceHeight;
        RETURN result
    END
END DeviceType;

(* The stream's procedure sets as much as it knows. Acorn: 0E5B3 *)
PROCEDURE FullStreamType (VAR Capabilities : IOCapabilities; StreamNumber : CARDINAL) :
                          INTEGER;
VAR
    stream : StreamBlockPtr;
BEGIN
    stream := StreamBlockPtr (StreamNumber);
    IF stream^.Validity # 6D6A7321H THEN
        RETURN StreamError
    END;
    RETURN stream^.Proc (stream, IOStreamData, ADR (Capabilities))
END FullStreamType;

(* Sets only the first three words. Acorn: 0E5D5 *)
PROCEDURE StreamType (VAR Capabilities : IOCapabilities; StreamNumber : CARDINAL) : INTEGER;
VAR
    result : INTEGER;
    capabilities : IOCapabilities;
BEGIN
    result := FullStreamType (capabilities, StreamNumber);
    IF result < 0 THEN
        RETURN result
    ELSE
        Capabilities.Operations := capabilities.Operations;
        Capabilities.DeviceWidth := capabilities.DeviceWidth;
        Capabilities.DeviceHeight := capabilities.DeviceHeight;
        RETURN result
    END
END StreamType;

(* Acorn: 0E60A *)
PROCEDURE SetTabs(TabString: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN SetTabStops (TabString)
END SetTabs;

(* Acorn: 0E619 *)
PROCEDURE GetTabs(VAR TabString: ARRAY OF CHAR;
                  VAR TabStringLength: CARDINAL): INTEGER;
VAR
    result : INTEGER;
BEGIN
    result := GetTabStops (TabString);
    TabStringLength := LengthC (TabString);
    RETURN result
END GetTabs;

BEGIN

END IO.
