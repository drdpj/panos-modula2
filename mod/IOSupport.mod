IMPLEMENTATION MODULE IOSupport;

(* What the devices share: their errors, names, aliases and tab stops.
   This is module 23 of Panos 1.40. *)

IMPORT Console;
IMPORT Printer;
IMPORT Sets;
FROM SYSTEM IMPORT REGISTER, TKCALL;
FROM Console IMPORT ConsoleDriver;
FROM Error IMPORT ErrorCode, Facility, FileFacilityErrors, IOFacilityErrors;
FROM File IMPORT CheckPath, FileErrorAbout;
FROM GlobalString IMPORT GetGlobalString;
FROM HostFiles IMPORT HostDriver, NameOfFilingSystem;
FROM IO IMPORT AddDevice, ControlStream, DevProc, DevicePtr, ErrorStream, FindDevice, InputStream,
    OutputStream, StreamBlockPtr;
FROM NullDevice IMPORT NullDriver;
FROM Printer IMPORT PrinterDriver;
FROM SerialPort IMPORT SerialDriver;
FROM Sets IMPORT In, Incl;
FROM Storage IMPORT ALLOCATE, DEALLOCATE;
FROM StoreDevice IMPORT StoreDriver;
FROM Strings IMPORT ConcatCC, CopyCC, ExtractCC, FindC, LengthC;
FROM Utils IMPORT EqualIgnoringCase;

TYPE
    TabSet = ARRAY [0..7] OF BITSET;

VAR
    Tabs : TabSet;

(* Starts the drivers. Acorn: 06E88 *)
PROCEDURE Initialise;
BEGIN
    DefaultDevice := NIL;
    Console.Initialise;
    Printer.Initialise
END Initialise;

(* A program is about to run. What was typed for the last one is lost. Acorn: 06E97 *)
PROCEDURE PushEnvironment;
BEGIN
    Console.PushEnvironment;
    Printer.PushEnvironment
END PushEnvironment;

(* A program has ended. Acorn: 06EA2 *)
PROCEDURE PopEnvironment;
BEGIN
    Console.PopEnvironment;
    Printer.PopEnvironment
END PopEnvironment;

(* Acorn: 06EAD *)
PROCEDURE IOErrorAbout (error : IOFacilityErrors; info : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (IOFacility, ORD (error), info)
END IOErrorAbout;

(* Acorn: 06EC1 *)
PROCEDURE IOError (error : IOFacilityErrors) : INTEGER;
BEGIN
    RETURN IOErrorAbout (error, "")
END IOError;

(* Acorn: 06ED3 *)
PROCEDURE OSByte (command, x : CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := TKCALL (6, command, x)
END OSByte;

(* Is there a tab stop at a column? Every column past the last is one, so that a tab always ends.
   Acorn: 06EEE *)
PROCEDURE IsTab (column : CARDINAL) : BOOLEAN;
BEGIN
    RETURN (column > 255) OR In (column, Tabs)
END IsTab;

(* Sets the tab stops: there is one wherever the string has a "*". Acorn: 06F14 *)
PROCEDURE SetTabStops (TabString : ARRAY OF CHAR) : INTEGER;
VAR
    i : CARDINAL;
    length : CARDINAL;
BEGIN
    length := LengthC (TabString);
    IF length > 256 THEN
        RETURN IOError (TabStringTooBig)
    END;
    Sets.Initialise (Tabs, FALSE);
    FOR i := 1 TO length DO
        IF TabString [i - 1] = "*" THEN
            Incl (Tabs, i - 1)
        END
    END;
    RETURN 0
END SetTabStops;

(* Gets the tab stops, as a string with a "*" at each. Acorn: 06F6A *)
PROCEDURE GetTabStops (VAR TabString : ARRAY OF CHAR) : INTEGER;
VAR
    i : CARDINAL;
    r5 : CARDINAL;
BEGIN
    r5 := HIGH (TabString) + 1;
    IF r5 > 256 THEN
        r5 := 256
    END;
    FOR i := 1 TO r5 DO
        IF In (i - 1, Tabs) THEN
            TabString [i - 1] := "*"
        ELSE
            TabString [i - 1] := " "
        END
    END;
    IF r5 <= HIGH (TabString) THEN
        TabString [r5] := 0C
    END;
    RETURN 0
END GetTabStops;

(* Takes the name of a file apart, into its device and its path there. Acorn: 07114 *)
PROCEDURE SplitName (name : ARRAY OF CHAR; VAR entry : DevicePtr; VAR device, path : ARRAY OF
    CHAR;
                     indirect : BOOLEAN; VAR isStream : BOOLEAN; check : BOOLEAN;
                     wild : BOOLEAN) : INTEGER;
VAR
    v4 : CARDINAL;
    r7 : INTEGER;
    v12 : DevicePtr;
    v16 : CARDINAL;
    big12 : ARRAY [0..9] OF CHAR;
    r6 : CARDINAL;
    r4 : CARDINAL;

    (* The global string Context$xxx can give another name for the device xxx, with a path to go
       in front of the rest. Such names can follow one another, up to ten times. Acorn: 06FCC *)
    PROCEDURE ReplaceAliases (VAR device, path : ARRAY OF CHAR) : INTEGER;
    VAR
        v4 : CARDINAL;
        v8 : CARDINAL;
        buffer : ARRAY [0..36] OF CHAR;
        big256 : ARRAY [0..254] OF CHAR;
        r7 : CARDINAL;
    BEGIN
        r7 := 0;
        LOOP
            IF LengthC (device) > 29 THEN
                RETURN 0
            END;
            ConcatCC ("Context$", device, buffer);
            IF GetGlobalString (big256, v8, buffer) < 0 THEN
                RETURN 0
            END;
            INC (r7);
            IF r7 > 10 THEN
                RETURN IOErrorAbout (BadAlias, name)
            END;
            v4 := 1;
            IF FindC (big256, ":", v4) THEN
                IF v4 > (HIGH (device) + 1) THEN
                    RETURN IOErrorAbout (BadAlias, name)
                END;
                ExtractCC (big256, 0, v4, device);
                ExtractCC (big256, v4 + 1, v8, big256)
            ELSE
                device [0] := 0C;
                v4 := 0
            END;
            IF LengthC (big256) + LengthC (path) > (HIGH (path) + 1) THEN
                RETURN IOErrorAbout (BadAlias, name)
            END;
            ConcatCC (big256, path, path);
            IF v4 = 0 THEN
                RETURN 0
            END
        END
    END ReplaceAliases;

BEGIN
    r4 := LengthC (name);
    v4 := 1;
    IF NOT FindC (name, ":", v4) THEN
        IF r4 > (HIGH (path) + 1) THEN
            RETURN IOErrorAbout (BadDeviceData, name)
        END;
        CopyCC (name, path);
        device [0] := 0C
    ELSE
        IF v4 > (HIGH (device) + 1) THEN
            RETURN IOErrorAbout (BadDeviceName, name)
        END;
        ExtractCC (name, 0, v4, device);
        IF r4 - v4 > (HIGH (path) + 1) THEN
            RETURN IOErrorAbout (BadDeviceData, name)
        END;
        ExtractCC (name, v4 + 1, r4, path);
        r7 := ReplaceAliases (device, path);
        IF r7 < 0 THEN
            RETURN r7
        END
    END;
    r6 := LengthC (path);
    IF (r6 # 0) AND (path [r6 - 1] = ".") AND ((r6 < 3) OR (path [r6 - 2] # ".")) THEN
        path [r6 - 1] := 0C
    END;
    IF indirect AND (device [0] # 0C) THEN
        isStream := TRUE;
        IF EqualIgnoringCase ("INPUT", device) THEN
            RETURN InputStream ()
        END;
        IF EqualIgnoringCase ("OUTPUT", device) THEN
            RETURN OutputStream ()
        END;
        IF EqualIgnoringCase ("CONTROL", device) THEN
            RETURN ControlStream ()
        END;
        IF EqualIgnoringCase ("ERROR", device) THEN
            RETURN ErrorStream ()
        END
    END;
    isStream := FALSE;
    IF check THEN
        r7 := CheckPath (path, wild);
        IF r7 < 0 THEN
            RETURN r7
        END
    END;
    v16 := 0;
    IF FindC (device, "#", v16) THEN
    END;
    IF v16 > 10 THEN
        RETURN IOErrorAbout (BadDeviceName, device)
    END;
    ExtractCC (device, 0, v16, big12);
    ExtractCC (device, v16, LengthC (device), device);
    IF FindDevice (big12, v12, entry) THEN
        IF v16 = 0 THEN
            entry := DefaultDevice;
            IF DefaultDevice = NIL THEN
                RETURN IOErrorAbout (BadDeviceName, device)
            END;
            IF NOT indirect THEN
                isStream := FALSE
            END;
            ConcatCC (entry^.Name, device, device)
        ELSE
            IF NOT indirect THEN
                isStream := TRUE
            END;
            ConcatCC (big12, device, device)
        END;
        RETURN 0
    END;
    ConcatCC (big12, device, device);
    IF indirect THEN
        RETURN IOErrorAbout (BadDeviceName, device)
    END;
    RETURN FileErrorAbout (BadFSName, device)
END SplitName;

(* Returns false if there is no room for it. Acorn: 073AF *)
PROCEDURE NewBuffer (stream : StreamBlockPtr; size : CARDINAL) : BOOLEAN;
VAR
    r6 : BOOLEAN;
BEGIN
    WITH stream^.Buffer DO
        ALLOCATE (Data, size);
        r6 := Data # NIL;
        IF NOT r6 THEN
            BufferSize := 0
        ELSE
            BufferSize := size
        END;
        Index := 0;
        ValidBytes := 0;
        FilePointer := 0
    END;
    RETURN r6
END NewBuffer;

(* Acorn: 073E6 *)
PROCEDURE DisposeBuffer (stream : StreamBlockPtr);
BEGIN
    WITH stream^.Buffer DO
        IF Data # NIL THEN
            DEALLOCATE (Data, BufferSize)
        END
    END
END DisposeBuffer;

(* Adds the devices that every program has. If one can't be added, it is left out. The original
   also adds those for files here, and makes the filing system that the BBC Micro is using the
   default device. Here disc/filing_device.c does that, serial_device.c adds the printer and the
   serial port, and store_device.c adds the store. Acorn: 07414 *)
PROCEDURE AddAllDevices;
VAR
    r7 : INTEGER;
    r6 : CARDINAL;
    big12 : ARRAY [0..9] OF CHAR;
    v16 : DevicePtr;
    v20 : DevicePtr;

    (* Adds the devices that every program has. If one can't be added, it is left out. The
       original also adds those for files here, and makes the filing system that the BBC Micro is
       using the default device. Here disc/filing_device.c does that, serial_device.c adds the
       printer and the serial port, and store_device.c adds the store. Acorn: 073FF *)
    PROCEDURE Add (name : ARRAY OF CHAR; driver : DevProc);
    VAR
        result : INTEGER;
    BEGIN
        result := AddDevice (name, driver)
    END Add;

BEGIN
    r7 := TKCALL (12, 0, 0);
    r6 := REGISTER (1);
    Add ("null", NullDriver);
    Add ("rawvdu", ConsoleDriver);
    Add ("rawkb", ConsoleDriver);
    Add ("kb", ConsoleDriver);
    Add ("bbc", ConsoleDriver);
    Add ("tt", ConsoleDriver);
    Add ("vdu", ConsoleDriver);
    Add ("lp", PrinterDriver);
    Add ("rawlp", PrinterDriver);
    Add ("printer", PrinterDriver);
    Add ("rs423", SerialDriver);
    Add ("store", StoreDriver);
    Add ("wdfs", HostDriver);
    Add ("dfs", HostDriver);
    Add ("nfs", HostDriver);
    Add ("adfs", HostDriver);
    Add ("", HostDriver);
    r7 := NameOfFilingSystem (r6, big12);
    IF FindDevice (big12, v20, v16) THEN
        DefaultDevice := v16
    END
END AddAllDevices;

(* Makes the console usual again: the keyboard, the screen without the printer, and a tab stop at
   every eighth column. The name is ours. Acorn: 0756C *)
PROCEDURE ResetConsole;
VAR
    i : CARDINAL;
BEGIN
    OSByte (3, 4);
    OSByte (2, 0);
    Sets.Initialise (Tabs, FALSE);
    FOR i := 248 TO 0 BY -8 DO
        Incl (Tabs, i)
    END
END ResetConsole;

BEGIN
    ResetConsole
END IOSupport.
