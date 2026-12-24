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
    length : CARDINAL;
BEGIN
    length := HIGH (TabString) + 1;
    IF length > 256 THEN
        length := 256
    END;
    FOR i := 1 TO length DO
        IF In (i - 1, Tabs) THEN
            TabString [i - 1] := "*"
        ELSE
            TabString [i - 1] := " "
        END
    END;
    IF length <= HIGH (TabString) THEN
        TabString [length] := 0C
    END;
    RETURN 0
END GetTabStops;

(* Takes the name of a file apart, into its device and its path there. Acorn: 07114 *)
PROCEDURE SplitName (name : ARRAY OF CHAR; VAR entry : DevicePtr; VAR device, path : ARRAY OF
    CHAR;
                     indirect : BOOLEAN; VAR isStream : BOOLEAN; check : BOOLEAN;
                     wild : BOOLEAN) : INTEGER;
VAR
    place : CARDINAL;
    result : INTEGER;
    before : DevicePtr;
    hash : CARDINAL;
    type : ARRAY [0..9] OF CHAR;
    pathLength : CARDINAL;
    length : CARDINAL;

    (* The global string Context$xxx can give another name for the device xxx, with a path to go
       in front of the rest. Such names can follow one another, up to ten times. Acorn: 06FCC *)
    PROCEDURE ReplaceAliases (VAR device, path : ARRAY OF CHAR) : INTEGER;
    VAR
        colon : CARDINAL;
        length : CARDINAL;
        buffer : ARRAY [0..36] OF CHAR;
        value : ARRAY [0..254] OF CHAR;
        count : CARDINAL;
    BEGIN
        count := 0;
        LOOP
            IF LengthC (device) > 29 THEN
                RETURN 0
            END;
            ConcatCC ("Context$", device, buffer);
            IF GetGlobalString (value, length, buffer) < 0 THEN
                RETURN 0
            END;
            INC (count);
            IF count > 10 THEN
                RETURN IOErrorAbout (BadAlias, name)
            END;
            colon := 1;
            IF FindC (value, ":", colon) THEN
                IF colon > (HIGH (device) + 1) THEN
                    RETURN IOErrorAbout (BadAlias, name)
                END;
                ExtractCC (value, 0, colon, device);
                ExtractCC (value, colon + 1, length, value)
            ELSE
                device [0] := 0C;
                colon := 0
            END;
            IF LengthC (value) + LengthC (path) > (HIGH (path) + 1) THEN
                RETURN IOErrorAbout (BadAlias, name)
            END;
            ConcatCC (value, path, path);
            IF colon = 0 THEN
                RETURN 0
            END
        END
    END ReplaceAliases;

BEGIN
    length := LengthC (name);
    place := 1;
    IF NOT FindC (name, ":", place) THEN
        IF length > (HIGH (path) + 1) THEN
            RETURN IOErrorAbout (BadDeviceData, name)
        END;
        CopyCC (name, path);
        device [0] := 0C
    ELSE
        IF place > (HIGH (device) + 1) THEN
            RETURN IOErrorAbout (BadDeviceName, name)
        END;
        ExtractCC (name, 0, place, device);
        IF length - place > (HIGH (path) + 1) THEN
            RETURN IOErrorAbout (BadDeviceData, name)
        END;
        ExtractCC (name, place + 1, length, path);
        result := ReplaceAliases (device, path);
        IF result < 0 THEN
            RETURN result
        END
    END;
    pathLength := LengthC (path);
    IF (pathLength # 0) AND (path [pathLength - 1] = ".") AND ((pathLength < 3) OR (path [pathLength - 2] # ".")) THEN
        path [pathLength - 1] := 0C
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
        result := CheckPath (path, wild);
        IF result < 0 THEN
            RETURN result
        END
    END;
    hash := 0;
    IF FindC (device, "#", hash) THEN
    END;
    IF hash > 10 THEN
        RETURN IOErrorAbout (BadDeviceName, device)
    END;
    ExtractCC (device, 0, hash, type);
    ExtractCC (device, hash, LengthC (device), device);
    IF FindDevice (type, before, entry) THEN
        IF hash = 0 THEN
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
            ConcatCC (type, device, device)
        END;
        RETURN 0
    END;
    ConcatCC (type, device, device);
    IF indirect THEN
        RETURN IOErrorAbout (BadDeviceName, device)
    END;
    RETURN FileErrorAbout (BadFSName, device)
END SplitName;

(* Returns false if there is no room for it. Acorn: 073AF *)
PROCEDURE NewBuffer (stream : StreamBlockPtr; size : CARDINAL) : BOOLEAN;
VAR
    ok : BOOLEAN;
BEGIN
    WITH stream^.Buffer DO
        ALLOCATE (Data, size);
        ok := Data # NIL;
        IF NOT ok THEN
            BufferSize := 0
        ELSE
            BufferSize := size
        END;
        Index := 0;
        ValidBytes := 0;
        FilePointer := 0
    END;
    RETURN ok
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

(* Adds the devices that every program has, and makes the filing system that the BBC Micro is using the
   default device. Acorn: 07414 *)
PROCEDURE AddAllDevices;
VAR
    result : INTEGER;
    system : CARDINAL;
    name : ARRAY [0..9] OF CHAR;
    device : DevicePtr;
    before : DevicePtr;

    (* One that can't be added is left out. Acorn: 073FF *)
    PROCEDURE Add (name : ARRAY OF CHAR; driver : DevProc);
    VAR
        result : INTEGER;
    BEGIN
        result := AddDevice (name, driver)
    END Add;

BEGIN
    result := TKCALL (12, 0, 0);
    system := REGISTER (1);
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
    result := NameOfFilingSystem (system, name);
    IF FindDevice (name, before, device) THEN
        DefaultDevice := device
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
