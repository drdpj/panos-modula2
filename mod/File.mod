IMPLEMENTATION MODULE File;

(* Files, whatever device they are on, and directories.
   This is module 21 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, WORD;
FROM Error IMPORT ErrorCode, Facility, FileFacilityErrors, NoRoomForResult;
FROM Failures IMPORT Panic;
FROM GlobalString IMPORT GetGlobalString, GetGlobalStringName;
FROM Handler IMPORT EscapeError, EscapeSeen;
FROM IO IMPORT DevInterfaceP, DevInterfaceR, DeviceOperation, DevicePtr, DirEntryPtr,
    FullDeviceType, IOCapabilities;
FROM IOSupport IMPORT DefaultDevice, SplitName;
FROM Separators IMPORT Colon, Dot;
FROM Sets IMPORT Incl, Initialise;
FROM Slist IMPORT Add, AddInOrder, Remove;
FROM Sort IMPORT Sort;
FROM Storage IMPORT ALLOCATE, DEALLOCATE;
FROM Store IMPORT GetNewSystemTag, ReturnSystemTag, SystemAllocateWithTag;
FROM Strings IMPORT CaseMode, CompareCC, CompareSS, ConcatCC, CopyCC, CopyCS, CopySC, Dispose,
    EqualCC, ExtractCC, FindC, LengthC, LengthS;
FROM SystemTypes IMPORT Comparison, String;
FROM TimeAndDate IMPORT BinaryTime, TimeStamp;
FROM TrapHandler IMPORT CallFoundProc, CallInfoProc, CallNameProc, CallPlainProc;
FROM Utils IMPORT EqualIgnoringCase;
FROM Wild IMPORT Match, Replace;

CONST
    OpenDirectory = 1234567H; (* what a handle points to begins with one of these *)
    ClosedDirectory = 76543210H;

TYPE
    DevicePart = ARRAY [0..28] OF CHAR;
    PatternDevice = ARRAY [0..29] OF CHAR;
    PathName = ARRAY [0..133] OF CHAR;
    FullName = ARRAY [0..163] OF CHAR;
    LeafName = ARRAY [0..14] OF CHAR;
    Extension = ARRAY [0..4] OF CHAR;
    DFSPath = ARRAY [0..17] OF CHAR;
    AnyDepth = (ThisDirectory, AnyDirectory, Everything); (* what "..." means for the rest *)

    (* A file that has been found. If the information isn't wanted, there is only the name. *)
    FoundPtr = POINTER TO Found;
    Found = RECORD
        Name : String;
        Kind : CARDINAL;
        Params : OSFileArray;
        Stamp : TimeStamp;
    END;
    LinkPtr = POINTER TO Link;
    Link = RECORD
        Next : LinkPtr;
        File : FoundPtr;
    END;

    FoundList = POINTER TO ARRAY [1..100000] OF FoundPtr;
    DirHandle = POINTER TO Directory;
    Directory = RECORD
        Magic : CARDINAL;
        ReadInfo : BOOLEAN;
        Files : FoundList;
        Count : CARDINAL;
    END;

    (* A search of a directory. *)
    SearchPtr = POINTER TO SearchRecord;
    SearchRecord = RECORD
        Path : PathName;
        Wanted : LeafName; (* the extension, or that whose directory is being looked in *)
        Handle : DirHandle;
        WithInfo : BOOLEAN;
        WithoutExtensions : BOOLEAN;
        Files : LinkPtr;
    END;

    (* On the DFS, global strings such as "FILE$-mod" say where the files with an extension are, and
       "FILE$DFS:-mod" too. This is one of them. *)
    VariablePtr = POINTER TO Variable;
    Variable = RECORD
        Next : VariablePtr;
        Name : ARRAY [0..15] OF CHAR;
        Ext : Extension;
    END;
    (* How the files with an extension are named in a directory. *)
    TemplatePtr = POINTER TO Template;
    Template = RECORD
        Next : TemplatePtr;
        Ext : Extension;
        Pattern : LeafName;
        Length : CARDINAL;
        Wanted : BOOLEAN;
    END;
    (* A directory that has such files. *)
    NodePtr = POINTER TO Node;
    Node = RECORD
        Next : NodePtr;
        Kind : CARDINAL; (* 0 for the directory itself *)
        Leaf : LeafName;
        Path : DFSPath;
        PathLength : CARDINAL;
        Templates : TemplatePtr;
        Children : NodePtr;
    END;
    DFSSearchPtr = POINTER TO DFSSearch;
    DFSSearch = RECORD
        Handle : DirHandle;
        Path : PathName;
        WithInfo : BOOLEAN;
        Files : LinkPtr;
    END;
    DFSVisitPtr = POINTER TO DFSVisit;
    DFSVisit = RECORD
        Search : DFSSearchPtr;
        Node : NodePtr;
        Deep : BOOLEAN;
        Path : PathName;
    END;

    PlainVisitorPtr = POINTER TO PlainVisitor;
    PlainVisitor = RECORD
        Proc : ProcessProc;
        Arg : WORD;
    END;

VAR
    NameChars : ARRAY [0..7] OF BITSET; (* the ordinary characters in a name *)
    Ch : CHAR;

(* Acorn: 047C4 *)
PROCEDURE FileError (error : CARDINAL) : INTEGER;
BEGIN
    RETURN ErrorCode (FileFacility, error, "")
END FileError;

(* Acorn: 047DA *)
PROCEDURE FileErrorAbout (error : FileFacilityErrors; info : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (FileFacility, ORD (error), info)
END FileErrorAbout;

(* Checks that a string could be the name of a file, without its device. In a logical name, no part
   can begin with '_', as the disc keeps extensions in such directories. An empty name is good.
   If there are spaces at the end, they are cut off. Acorn: 047F0 *)
PROCEDURE CheckPath (VAR path : ARRAY OF CHAR; logical : BOOLEAN) : INTEGER;
VAR
    result : INTEGER;
    partStart : BOOLEAN;
    started : BOOLEAN;
    inExtension : BOOLEAN;
    noName : BOOLEAN;
    afterColon : BOOLEAN;
    driveAllowed : BOOLEAN;
    firstSpace : INTEGER;
    i : CARDINAL;
    ch : CHAR;
    length : CARDINAL;
    special : BOOLEAN;
BEGIN
    result := 0;
    special := FALSE;
    partStart := TRUE;
    started := FALSE;
    inExtension := FALSE;
    noName := TRUE;
    afterColon := FALSE;
    driveAllowed := TRUE;
    firstSpace := -1;
    length := LengthC (path);
    IF length = 0 THEN
        RETURN 0
    END;
    FOR i := 0 TO length - 1 DO
        ch := path [i];
        IF ch # " " THEN
            IF firstSpace # -1 THEN
                result := -1
            END
        ELSE
            special := FALSE
        END;
        IF (ch = "_") AND partStart AND logical THEN
            result := -1
        END;
        IF ch # "." THEN
            IF special THEN
                result := -1
            ELSE
                partStart := FALSE
            END
        ELSE
            special := FALSE
        END;
        IF NOT (ORD (ch) MOD 32 IN NameChars [ORD (ch) DIV 32]) THEN
            IF (inExtension OR afterColon) AND (ch # " ") THEN
                result := -1
            END;
            CASE ch OF
                "@" :
                    IF i # 0 THEN
                        result := -1
                    END;
                    special := TRUE;
                    started := TRUE
            |   ":" :
                    IF (i # 0) OR (path [i + 1] = 0C) THEN
                        result := -1
                    END;
                    partStart := TRUE;
                    afterColon := TRUE
            |   "." :
                    IF partStart THEN
                        result := -1
                    ELSE
                        partStart := TRUE
                    END
            |   "-" :
                    IF noName THEN
                        result := -1
                    ELSE
                        inExtension := TRUE
                    END;
                    length := i
            |   "^" :
                    special := TRUE;
                    started := TRUE
            |   "$" :
                    IF started THEN
                        result := -1
                    ELSE
                        special := TRUE;
                        started := TRUE
                    END
            |   "&" :
                    special := TRUE;
                    started := TRUE;
                    IF NOT driveAllowed THEN
                        result := -1
                    END
            |   " " :
                    IF firstSpace = -1 THEN
                        firstSpace := i
                    END
            ELSE
                result := -1
            END;
            IF ch # "." THEN
                driveAllowed := FALSE
            END;
            noName := TRUE
        ELSE
            noName := FALSE;
            IF afterColon THEN
                IF path [i + 1] = "." THEN
                    driveAllowed := TRUE;
                    afterColon := FALSE
                END
            ELSE
                driveAllowed := FALSE;
                started := TRUE
            END
        END
    END;
    IF partStart THEN
        result := -1
    END;
    IF (result >= 0) AND (firstSpace > -1) THEN
        path [firstSpace] := 0C
    END;
    IF NOT PanosNames THEN
        RETURN 0
    ELSIF (result = -1) OR (INTEGER (LengthC (path) - length) > 5) THEN
        RETURN FileErrorAbout (EmbeddedSpecialCharacter, path)
    ELSE
        RETURN result
    END
END CheckPath;

(* Takes a name apart, and calls the driver of its device. Acorn: 049EA *)
PROCEDURE CallDevice (VAR device : DevicePtr; operation : DeviceOperation; name : ARRAY OF CHAR;
                      interface : DevInterfaceP; logical : BOOLEAN) : INTEGER;
VAR
    result : INTEGER;
    unused : CARDINAL;
    big32 : DevicePart;
    big136 : PathName;
    v20 : BOOLEAN;
BEGIN
    result := SplitName (name, device, big32, big136, FALSE, v20, TRUE, logical);
    IF result >= 0 THEN
        result := device^.Driver (operation, big32, big136, interface)
    END;
    RETURN result
END CallDevice;

(* Acorn: 04A4B *)
PROCEDURE CallDriver (operation : DeviceOperation; name : ARRAY OF CHAR; interface :
    DevInterfaceP;
                      logical : BOOLEAN) : INTEGER;
VAR
    device : DevicePtr;
BEGIN
    RETURN CallDevice (device, operation, name, interface, logical)
END CallDriver;

(* Logs on or off. The driver is given the user's name in place of the file's. Acorn: 04A66 *)
PROCEDURE CallForUser (operation : DeviceOperation; device, user : ARRAY OF CHAR) : INTEGER;
VAR
    result : INTEGER;
    v8 : DevInterfaceP;
    before : DevicePtr;
    big32 : DevicePart;
    big136 : PathName;
    v24 : BOOLEAN;
BEGIN
    result := SplitName (device, before, big32, big136, FALSE, v24, FALSE, FALSE);
    IF result >= 0 THEN
        result := before^.Driver (operation, big32, user, v8)
    END;
    RETURN result
END CallForUser;

(* Acorn: 04AC1 *)
PROCEDURE Logon (Device : ARRAY OF CHAR; User : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN CallForUser (DevLogon, Device, User)
END Logon;

(* Acorn: 04ADA *)
PROCEDURE Logoff (Device : ARRAY OF CHAR; User : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN CallForUser (DevLogoff, Device, User)
END Logoff;

(* Its device becomes the one for names that have none. Acorn: 04AF3 *)
PROCEDURE SetWorkingDirectory(Path: ARRAY OF CHAR): INTEGER;
VAR
    result : INTEGER;
    device : DevicePtr;
BEGIN
    result := CallDevice (device, DevSelectDirectory, Path, NIL, TRUE);
    IF result < 0 THEN
        RETURN result
    ELSE
        DefaultDevice := device;
        RETURN result
    END
END SetWorkingDirectory;

(* Acorn: 04B1B *)
PROCEDURE GetWorkingDirectory(VAR Path: ARRAY OF CHAR;
                              VAR Length: CARDINAL): INTEGER;
VAR
    result : INTEGER;
    request : DevInterfaceR;
BEGIN
    WITH request.DirName DO
        Data := ADR (Path);
        Length := HIGH (Path) + 1
    END;
    result := CallDriver (DevReadDirectory, "", ADR (request), TRUE);
    Length := request.DirName.Length;
    RETURN result
END GetWorkingDirectory;

(* Makes a file whose contents can be anything. Acorn: 04B5B *)
PROCEDURE CreateFile(Name: ARRAY OF CHAR; Size: CARDINAL): INTEGER;
VAR
    request : DevInterfaceR;
BEGIN
    request.FileSize := Size;
    RETURN CallDriver (DevCreateFile, Name, ADR (request), TRUE)
END CreateFile;

(* A directory's name can't have an extension. Acorn: 04B82 *)
PROCEDURE CreateDirectory(Name: ARRAY OF CHAR): INTEGER;
VAR
    request : DevInterfaceR;
    v8 : CARDINAL;
BEGIN
    v8 := 0;
    IF FindC (Name, "-", v8) THEN
        RETURN FileErrorAbout (EmbeddedSpecialCharacter, Name)
    END;
    request.DirectorySize := 50;
    RETURN CallDriver (DevCreateDirectory, Name, ADR (request), TRUE)
END CreateDirectory;

(* Deletes a file or an empty directory. Acorn: 04BCE *)
PROCEDURE DeleteFile(filename: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN CallDriver (DevDelete, filename, NIL, TRUE)
END DeleteFile;

(* Both names must be on the same device. Acorn: 04BE4 *)
PROCEDURE RenameFile(OldName: ARRAY OF CHAR;
                     NewName: ARRAY OF CHAR): INTEGER;
VAR
    request : DevInterfaceR;
    big32 : DevicePart;
    big32x : DevicePart;
    big136 : PathName;
    big136x : PathName;
    device : DevicePtr;
    before : DevicePtr;
    result : INTEGER;
    v36 : BOOLEAN;
BEGIN
    result := SplitName (NewName, before, big32x, big136x, FALSE, v36, TRUE, TRUE);
    IF result >= 0 THEN
        result := SplitName (OldName, device, big32, big136, FALSE, v36, TRUE, TRUE);
        IF result >= 0 THEN
            IF device # before THEN
                result := FileError (4)
            ELSE
                request.NewName.Data := ADR (big136x);
                request.NewName.Length := LengthC (big136x);
                result := device^.Driver (DevRename, big32, big136, ADR (request))
            END
        END
    END;
    RETURN result
END RenameFile;

(* The length must be right, as File_GetFileInformation gives it. Acorn: 04CA1 *)
PROCEDURE LoadFile(FileName: ARRAY OF CHAR;
                   Blength: CARDINAL; Buffer: ADDRESS): INTEGER;
VAR
    request : DevInterfaceR;
BEGIN
    request.Buffer.Data := Buffer;
    request.Buffer.Length := Blength;
    RETURN CallDriver (DevLoadFile, FileName, ADR (request), TRUE)
END LoadFile;

(* Acorn: 04CCD *)
PROCEDURE SaveFile(FileName: ARRAY OF CHAR;
                   Blength: CARDINAL; Buffer: ADDRESS ): INTEGER;
VAR
    request : DevInterfaceR;
BEGIN
    request.Buffer.Data := Buffer;
    request.Buffer.Length := Blength;
    RETURN CallDriver (DevSaveFile, FileName, ADR (request), TRUE)
END SaveFile;

(* Returns 1 for a file and 2 for a directory. Acorn: 04CF9 *)
PROCEDURE Information (VAR information : OSFileArray; VAR stamp : TimeStamp; name : ARRAY OF CHAR;
                       logical : BOOLEAN) : INTEGER;
VAR
    request : DevInterfaceR;
    result : INTEGER;
BEGIN
    result := CallDriver (DevGetInformation, name, ADR (request), logical);
    IF result < 0 THEN
    ELSE
        stamp := request.Information.TimeStamp;
        information [0] := CARDINAL (request.Information.LoadAddress);
        information [1] := CARDINAL (request.Information.ExecAddress);
        information [2] := request.Information.Size;
        information [3] := CARDINAL (request.Information.Access);
        result := request.Information.Type
    END;
    RETURN result
END Information;

(* Acorn: 04D4C *)
PROCEDURE GetFileInformation(VAR Catalogue: OSFileArray;
                             VAR DateStamp: TimeStamp;
                             filename: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN Information (Catalogue, DateStamp, filename, TRUE)
END GetFileInformation;

(* The length can't be changed. Acorn: 04D63 *)
PROCEDURE SetFileInformation(filename: ARRAY OF CHAR;
                             Catalogue: OSFileArray;
                             DateStamp: TimeStamp): INTEGER;
VAR
    request : DevInterfaceR;
BEGIN
    WITH request.Information DO
        TimeStamp := DateStamp;
        LoadAddress := Catalogue [0];
        ExecAddress := Catalogue [1];
        Size := Catalogue [2];
        Access := BITSET (Catalogue [3])
    END;
    RETURN CallDriver (DevSetInformation, filename, ADR (request), TRUE)
END SetFileInformation;

(* Acorn: 04DA7 *)
PROCEDURE SetDateStamp(filename: ARRAY OF CHAR;
                       DateStamp: TimeStamp): INTEGER;
VAR
    result : INTEGER;
    block : OSFileArray;
    stamp : TimeStamp;
BEGIN
    result := GetFileInformation (block, stamp, filename);
    IF result >= 0 THEN
        result := SetFileInformation (filename, block, DateStamp)
    END;
    RETURN result
END SetDateStamp;

(* Returns what File_GetFileInformation does. Acorn: 04DE4 *)
PROCEDURE GetDateStamp(VAR DateStamp: TimeStamp;
                       filename: ARRAY OF CHAR): INTEGER;
VAR
    block : OSFileArray;
BEGIN
    RETURN GetFileInformation (block, DateStamp, filename)
END GetDateStamp;

(* Gives a file the date now. Acorn: 04E05 *)
PROCEDURE Touch(filename: ARRAY OF CHAR): INTEGER;
VAR
    result : INTEGER;
    stamp : TimeStamp;
BEGIN
    result := BinaryTime (stamp);
    IF result >= 0 THEN
        result := SetDateStamp (filename, stamp)
    END;
    RETURN result
END Touch;

(* Gets the list of files from the driver, and visits each. After an error the rest aren't visited,
   but the list still has to be given back. Returns how many were visited, or the error.

   FAULT: if an event has to be dealt with, this ends at once, and the rest of the list is never
   given back. Acorn: 04E30 *)
PROCEDURE VisitAll (name : ARRAY OF CHAR; visitor : InfoProc; argument : WORD; ofUser : BOOLEAN) :
    INTEGER;
VAR
    request : DevInterfaceR;
    r7 : DirEntryPtr;
    result : INTEGER;
    r4 : CARDINAL;
    v20 : DirEntryPtr;
BEGIN
    request.DirContents := NIL;
    result := CallDriver (DevReadDirectoryNames, name, ADR (request), ofUser);
    r7 := DirEntryPtr (request.DirContents);
    r4 := 0;
    WHILE r7 # NIL DO
        IF EscapeSeen THEN
            RETURN EscapeError
        END;
        IF result >= 0 THEN
            IF ofUser THEN
                result := CallInfoProc (visitor, r7^.Name, r7^.Info, argument)
            ELSE
                result := visitor (r7^.Name, r7^.Info, argument)
            END;
            IF result >= 0 THEN
                INC (r4)
            END
        END;
        v20 := r7;
        r7 := r7^.Next;
        DEALLOCATE (v20, 48)
    END;
    IF result >= 0 THEN
        RETURN r4
    ELSE
        RETURN result
    END
END VisitAll;

(* The same, without the information. It has the same fault. Acorn: 04ECA *)
PROCEDURE PhysicalDirRead (DirName : ARRAY OF CHAR; processproc : UserProc; Argument : WORD) :
    INTEGER;
VAR
    request : DevInterfaceR;
    r7 : DirEntryPtr;
    result : INTEGER;
    r5 : CARDINAL;
    v20 : DirEntryPtr;
BEGIN
    request.DirContents := NIL;
    result := CallDriver (DevReadDirectoryNames, DirName, ADR (request), TRUE);
    r7 := DirEntryPtr (request.DirContents);
    r5 := 0;
    WHILE r7 # NIL DO
        IF EscapeSeen THEN
            RETURN EscapeError
        ELSE
            IF result >= 0 THEN
                result := CallNameProc (ProcessProc (processproc), r7^.Name, Argument);
                IF result >= 0 THEN
                    INC (r5)
                END
            END;
            v20 := r7;
            r7 := r7^.Next;
            DEALLOCATE (v20, 48)
        END
    END;
    IF result >= 0 THEN
        RETURN r5
    ELSE
        RETURN result
    END
END PhysicalDirRead;

(* Copies a text, or fails if it doesn't fit. Acorn: 04F46 *)
PROCEDURE CopyOut (from : ARRAY OF CHAR; VAR to : ARRAY OF CHAR; VAR length : CARDINAL;
                   facility : Facility) : INTEGER;
VAR
    i : CARDINAL;
    r6 : CARDINAL;
BEGIN
    r6 := LengthC (from);
    IF r6 > (HIGH (to) + 1) THEN
        length := 0;
        RETURN NoRoomForResult (FileFacility)
    ELSE
        FOR i := 1 TO r6 DO
            to [i - 1] := from [i - 1]
        END;
        IF r6 < (HIGH (to) + 1) THEN
            to [r6] := 0C
        END;
        length := r6;
        RETURN 0
    END
END CopyOut;

(* Acorn: 04F9F *)
PROCEDURE PhysicalDirReadWithInfo (dirname : ARRAY OF CHAR; processproc : InfoProc;
                                   userarg : WORD) : INTEGER;
BEGIN
    RETURN VisitAll (dirname, processproc, userarg, TRUE)
END PhysicalDirReadWithInfo;

(* For File itself. The name is as the disc has it. Acorn: 04FB6 *)
PROCEDURE VisitPhysical (name : ARRAY OF CHAR; visitor : InfoProc; argument : WORD) : INTEGER;
BEGIN
    RETURN VisitAll (name, visitor, argument, FALSE)
END VisitPhysical;

(* Gets the whole name of a file, as the disc has it, in two parts: the device, and the path from
   the root. Acorn: 04FCD *)
PROCEDURE GetFullName (VAR device : ARRAY OF CHAR; VAR deviceLength : CARDINAL; VAR path : ARRAY
    OF CHAR;
                       VAR pathLength : CARDINAL; name : ARRAY OF CHAR;
                       logical : BOOLEAN) : INTEGER;
VAR
    result : INTEGER;
    request : DevInterfaceR;
    before : DevicePtr;
    big32 : DevicePart;
    big164 : FullName;
    v24 : CARDINAL;
    v28 : CARDINAL;
BEGIN
    WITH request.PhysicalName DO
        Data := ADR (big164);
        Length := 164
    END;
    result := CallDevice (before, DevFullPathName, name, ADR (request), logical);
    IF result >= 0 THEN
        v28 := request.PhysicalName.Length;
        IF v28 < 164 THEN
            big164 [v28] := 0C
        END;
        v24 := 1;
        IF FindC (big164, ":", v24) THEN
            IF v24 > 29 THEN
                Panic ("File - device driver fails (FullPathName)")
            END;
            ExtractCC (big164, 0, v24, big32);
            ExtractCC (big164, v24 + 1, CARDINAL (v28), big164)
        ELSE
            result := CopyOut (before^.Name, big32, v28, FileFacility)
        END;
        IF result >= 0 THEN
            result := CopyOut (big32, device, deviceLength, FileFacility);
            IF result >= 0 THEN
                result := CopyOut (big164, path, pathLength, FileFacility)
            END
        END
    ELSE
        deviceLength := 0;
        pathLength := 0
    END;
    RETURN result
END GetFullName;

(* Acorn: 050EB *)
PROCEDURE PhysicalFileName(VAR FilingSystem    : ARRAY OF CHAR;
                           VAR Length1         : CARDINAL;
                           VAR PhysicalFileName: ARRAY OF CHAR;
                           VAR Length2         : CARDINAL;
                           filename: ARRAY OF CHAR): INTEGER;
BEGIN
    RETURN GetFullName (FilingSystem, Length1, PhysicalFileName, Length2, filename, TRUE)
END PhysicalFileName;

(* Finds where a file is in memory. Only a device that keeps its files there can say.
   Acorn: 05110 *)
PROCEDURE StoreFileAddress (VAR Address : ADDRESS; VAR Length : CARDINAL;
                            filename : ARRAY OF CHAR) : INTEGER;
VAR
    result : INTEGER;
    request : DevInterfaceR;
BEGIN
    result := CallDriver (DevBufferAddress, filename, ADR (request), TRUE);
    Address := request.StoreBuffer.Data;
    Length := request.StoreBuffer.Length;
    RETURN result
END StoreFileAddress;

(* What a name is, as the disc has it: 1 for a file, 2 for a directory, and 0 if there is none.
   Acorn: 05142 *)
PROCEDURE Kind (name : ARRAY OF CHAR) : CARDINAL;
VAR
    request : DevInterfaceR;
BEGIN
    IF CallDriver (DevGetInformation, name, ADR (request), FALSE) >= 0 THEN
        RETURN request.Information.Type
    END;
    RETURN 0
END Kind;

(* Visits the files of a directory of the DFS. One whose name is that of a directory for an
   extension is looked in too, and one that a template matches gets its logical name.
   Acorn: 05172 *)
PROCEDURE VisitDFS (name : ARRAY OF CHAR; VAR info : InfoRec; argument : WORD) : INTEGER;
VAR
    v4 : DFSVisitPtr;
    result : INTEGER;
    v12 : BOOLEAN;
    v16 : BOOLEAN;
    v20 : NodePtr;
    big136 : PathName;
    r5 : TemplatePtr;
    v32 : CARDINAL;
    length : CARDINAL;
    big16 : LeafName;
BEGIN
    v4 := DFSVisitPtr (argument);
    WITH v4^ DO WITH Search^ DO
        v12 := FALSE;
        v20 := Node^.Children;
        WHILE v20 # NIL DO
            IF EscapeSeen THEN
                RETURN EscapeError
            END;
            IF CompareCC (v20^.Leaf, name, IgnoreCase) = EQ THEN
                IF Deep THEN
                    result := SearchDFS (Search, v20, TRUE);
                    IF result < 0 THEN
                        RETURN result
                    ELSIF result = 1 THEN
                        v12 := TRUE
                    END
                ELSE
                    Join (Search^.Path, v20^.Path, big136);
                    IF Kind (big136) = 2 THEN
                        v12 := TRUE
                    END
                END
            END;
            v20 := v20^.Next
        END;
        IF v12 THEN
            RETURN 0
        END;
        r5 := Node^.Templates;
        WHILE r5 # NIL DO
            IF (Match (v16, r5^.Pattern, name) >= 0) AND v16 THEN
                IF r5^.Wanted THEN
                    v32 := 0;
                    IF FindC (r5^.Pattern, "*", v32) THEN
                    END;
                    length := LengthC (name) - (r5^.Length - v32);
                    ExtractCC (name, v32, length + 1, big16);
                    ConcatCC (big16, r5^.Ext, big16);
                    result := AddFile (big16, info, Search^.WithInfo, Search^.Files,
                        Search^.Handle)
                ELSE
                    result := 0
                END;
                RETURN result
            ELSE
                r5 := r5^.Next
            END
        END;
        IF Node^.Kind = 0 THEN
            result := AddFile (name, info, Search^.WithInfo, Search^.Files, Search^.Handle)
        ELSE
            result := 0
        END
    END END;
    RETURN result
END VisitDFS;

(* Visits the files of one directory. Returns 1 if it is there, and 0 if not. Acorn: 052FF *)
PROCEDURE SearchDFS (search : DFSSearchPtr; node : NodePtr; deep : BOOLEAN) : INTEGER;
VAR
    result : INTEGER;
    v8 : DFSVisitPtr;
BEGIN
    ALLOCATE (v8, 148);
    v8^.Search := search;
    v8^.Node := node;
    v8^.Deep := deep;
    Join (search^.Path, node^.Path, v8^.Path);
    result := VisitPhysical (v8^.Path, VisitDFS, WORD (v8));
    IF result >= 0 THEN
        result := 1
    ELSIF Kind (v8^.Path) # 2 THEN
        result := 0
    END;
    DEALLOCATE (v8, 148);
    RETURN result
END SearchDFS;

(* Reads a directory. Returns how many files there are. If the filter ends with an extension, only
   files with that are found, but the rest of the filter isn't looked at.

   FAULT: this doesn't check that there is room in the heap for what it keeps. Acorn: 05617 *)
PROCEDURE ReadDirectory (VAR handle : DirHandle; name : ARRAY OF CHAR;
                         readInfo, withoutExtensions : BOOLEAN; filter : ARRAY OF CHAR;
                         logical : BOOLEAN) : INTEGER;
VAR
    v4 : BOOLEAN;
    big8 : Extension;
    v12 : NodePtr;
    v16 : NodePtr;
    v20 : CARDINAL;
    v24 : NodePtr;
    v28 : NodePtr;
    v32 : LinkPtr;
    big32 : DevicePart;
    big136 : PathName;
    big136x : ARRAY [0..135] OF CHAR;
    big136xx : PathName;
    v52 : VariablePtr;
    v56 : VariablePtr;
    big32x : ARRAY [0..30] OF CHAR;
    v64 : CARDINAL;
    v68 : CARDINAL;
    v72 : CARDINAL;
    v76 : CARDINAL;
    r6 : NodePtr;
    v84 : INTEGER;
    v88 : INTEGER;
    v92 : BOOLEAN;
    big16 : ARRAY [0..15] OF CHAR;
    v100 : VariablePtr;
    v104 : VariablePtr;
    r5 : NodePtr;
    v112 : NodePtr;
    r4 : CARDINAL;
    v120 : DFSSearchPtr;
    v124 : SearchPtr;
    v128 : LinkPtr;
    v132 : LinkPtr;
    big40 : IOCapabilities;
    v140 : INTEGER;

    (* Acorn: 05370 *)
    PROCEDURE AddVariable (VAR list : VariablePtr; name : ARRAY OF CHAR);
    VAR
            v4 : VariablePtr;
            length : CARDINAL;
            v12 : CARDINAL;
            v16 : BOOLEAN;
    BEGIN
            ALLOCATE (v4, 28);
            CopyCC (name, v4^.Name);
            length := LengthC (name);
            v12 := 0;
            v16 := FindC (name, "-", v12);
            ExtractCC (name, v12, length, v4^.Ext);
            Add (list, v4)
    END AddVariable;

    (* Acorn: 053CA *)
    PROCEDURE DisposeVariables (list : VariablePtr);
    VAR
            v4 : VariablePtr;
    BEGIN
            WHILE list # NIL DO
                v4 := list;
                list := list^.Next;
                DEALLOCATE (v4, 28)
            END
    END DisposeVariables;

    (* Acorn: 053EA *)
    PROCEDURE NewNode (kind : CARDINAL; path : ARRAY OF CHAR) : NodePtr;
    VAR
            v4 : NodePtr;
            result : INTEGER;
    BEGIN
            result := SystemAllocateWithTag (v4, 56, v20);
            WITH v4^ DO
                Next := NIL;
                Kind := kind;
                CopyCC (path, Path);
                PathLength := LengthC (Path);
                Templates := NIL;
                Children := NIL
            END;
            RETURN v4
    END NewNode;

    (* Uses the global string that says where files with an extension are. Acorn: 05432 *)
    PROCEDURE AddMapping (name, extension : ARRAY OF CHAR);
    VAR
            buffer : ARRAY [0..17] OF CHAR;
            length : CARDINAL;
            i : CARDINAL;
            r7 : NodePtr;
            result : INTEGER;
            big136 : PathName;
            big16 : LeafName;
            r5 : CARDINAL;
            v36 : TemplatePtr;
    BEGIN
            result := GetGlobalString (buffer, length, name);
            IF result < 0 THEN
            ELSIF length <= 1 THEN
            ELSE
                i := 0;
                IF NOT FindC (buffer, "-", i) THEN
                ELSE
                    buffer [i] := "*";
                    SplitPath (buffer, big136, big16);
                    r7 := v24;
                    WHILE (r7 # NIL) AND (CompareCC (r7^.Path, big136, IgnoreCase) # EQ) DO
                        r7 := r7^.Next
                    END;
                    IF r7 = NIL THEN
                        length := LengthC (big136);
                        i := 0;
                        LOOP
                            IF i = length THEN
                                EXIT
                            ELSE
                                Ch := big136 [i];
                                IF (Ch = ".") OR (Ch = ":") OR (Ch = "&") OR (Ch = "$") OR (Ch =
                                    "@")
                                    OR (Ch = "^") THEN
                                    EXIT
                                END;
                                INC (i)
                            END
                        END;
                        IF (i = length) OR (Ch = ".") THEN
                            r5 := 1
                        ELSE
                            RETURN
                        END;
                        r7 := NewNode (r5, big136);
                        AddInOrder (v24, r7, HasMoreParts)
                    END;
                    result := SystemAllocateWithTag (v36, 36, v20);
                    CopyCC (extension, v36^.Ext);
                    CopyCC (big16, v36^.Pattern);
                    v36^.Length := LengthC (big16);
                    v36^.Wanted := TRUE;
                    AddInOrder (r7^.Templates, v36, IsMoreSpecial);
                    IF withoutExtensions THEN
                        v36^.Wanted := FALSE
                    ELSIF v4 THEN
                        IF CompareCC (extension, big8, IgnoreCase) = EQ THEN
                            v16 := r7
                        ELSE
                            v36^.Wanted := FALSE
                        END
                    END
                END
            END
    END AddMapping;

    (* Acorn: 055D2 *)
    PROCEDURE IsInside (node, outer : NodePtr) : BOOLEAN;
    VAR
            i : CARDINAL;
    BEGIN
            IF outer^.PathLength = 0 THEN
                RETURN node^.Kind = 1
            ELSE
                i := 0;
                WHILE (outer^.Path [i] = node^.Path [i]) AND (i < outer^.PathLength) DO
                    INC (i)
                END;
                RETURN (i = outer^.PathLength) AND (node^.Path [i] = ".")
            END
    END IsInside;

BEGIN
    IF Kind (name) # 2 THEN
        RETURN FileErrorAbout (DirectoryNotFound, name)
    END;
    v84 := GetFullName (big32, v64, big136, v64, name, logical);
    IF v84 < 0 THEN
        RETURN v84
    END;
    v4 := FALSE;
    big8 [0] := 0C;
    v64 := LengthC (filter);
    IF v64 # 0 THEN
        v72 := v64;
        LOOP
            DEC (v72);
            Ch := filter [v72];
            IF Ch = "-" THEN
                IF v72 = v64 - 1 THEN
                ELSIF INTEGER (v64) - INTEGER (v72) > 5 THEN
                ELSE
                    ExtractCC (filter, v72, v64, big8);
                    v4 := TRUE
                END;
                EXIT
            ELSIF (Ch = "?") OR (Ch = "*") OR (Ch = ".") THEN
                EXIT
            ELSIF v72 = 0 THEN
                EXIT
            END
        END
    END;
    ConcatCC (big32, Colon, big32);
    v84 := FullDeviceType (big40, big32);
    IF PanosNames AND (AllLikeDFS OR EqualIgnoringCase (big32, "DFS:")) THEN
        v52 := NIL;
        v56 := NIL;
        IF big40.Reserved1 # 0 THEN
            ConcatCC ("FILE$", big32, big32x);
            ConcatCC (big32x, "-*", big32x);
            v68 := 0;
            v140 := NoRoomForResult (EnvFacility);
            LOOP
                v88 := GetGlobalStringName (big16, v64, v68);
                IF v88 < 0 THEN
                    IF v88 = v140 THEN
                    ELSE
                        EXIT
                    END
                ELSE
                    IF (Match (v92, "FILE$-*", big16) >= 0) AND v92 THEN
                        AddVariable (v52, big16)
                    ELSIF (Match (v92, big32x, big16) >= 0) AND v92 THEN
                        AddVariable (v56, big16)
                    END
                END;
                INC (v68)
            END
        END;
        v88 := GetNewSystemTag ();
        IF v88 < 0 THEN
            RETURN v88
        END;
        v20 := CARDINAL (v88);
        v24 := NIL;
        v12 := NewNode (0, "");
        Add (v24, v12);
        v16 := v12;
        v100 := v56;
        WHILE v100 # NIL DO
            AddMapping (v100^.Name, v100^.Ext);
            v100 := v100^.Next
        END;
        v100 := v52;
        WHILE v100 # NIL DO
            v104 := v56;
            WHILE (v104 # NIL) AND (CompareCC (v100^.Ext, v104^.Ext, IgnoreCase) # EQ) DO
                v104 := v104^.Next
            END;
            IF v104 = NIL THEN
                AddMapping (v100^.Name, v100^.Ext)
            END;
            v100 := v100^.Next
        END;
        DisposeVariables (v52);
        DisposeVariables (v56);
        v28 := NIL;
        WHILE v24 # NIL DO
            r6 := v24;
            Remove (v24, r6);
            v112 := v28;
            WHILE (v112 # NIL) AND NOT IsInside (r6, v112) DO
                v112 := v112^.Next
            END;
            IF v112 = NIL THEN
                Add (v28, r6)
            ELSE
                LOOP
                    r5 := v112^.Children;
                    WHILE (r5 # NIL) AND NOT IsInside (r6, r5) DO
                        r5 := r5^.Next
                    END;
                    IF r5 = NIL THEN
                        Add (v112^.Children, r6);
                        v76 := v112^.PathLength;
                        IF r6^.Path [v76] = "." THEN
                            INC (v76)
                        END;
                        r4 := v76;
                        REPEAT
                            INC (r4)
                        UNTIL (r4 = r6^.PathLength) OR (r6^.Path [r4] = ".");
                        ExtractCC (r6^.Path, v76, r4, r6^.Leaf);
                        EXIT
                    ELSE
                        v112 := r5
                    END
                END
            END
        END
    END;
    ALLOCATE (handle, 16);
    handle^.Magic := OpenDirectory;
    handle^.ReadInfo := readInfo;
    handle^.Count := 0;
    v32 := NIL;
    IF NOT PanosNames OR NOT AllLikeDFS AND NOT EqualIgnoringCase (big32, "DFS:") THEN
        ALLOCATE (v124, 168);
        CopyCC (name, v124^.Path);
        v124^.Handle := handle;
        v124^.WithInfo := readInfo;
        v124^.WithoutExtensions := withoutExtensions;
        v124^.Files := v32;
        CopyCC (big8, v124^.Wanted);
        IF PanosNames AND (big40.Reserved1 # 0) THEN
            IF v4 THEN
                v124^.Wanted [0] := "_";
                Join (name, v124^.Wanted, big136xx);
                v84 := VisitPhysical (big136xx, VisitExtension, WORD (v124));
                IF EscapeSeen THEN
                ELSIF (v84 < 0) AND (Kind (big136xx) = 0) THEN
                    v84 := 0
                END
            ELSE
                v84 := VisitPhysical (name, VisitDirectory, WORD (v124))
            END
        ELSE
            v84 := VisitPhysical (name, VisitPlain, WORD (v124))
        END;
        v32 := v124^.Files;
        DEALLOCATE (v124, 168)
    ELSE
        ALLOCATE (v120, 148);
        v120^.Handle := handle;
        CopyCC (name, v120^.Path);
        v120^.WithInfo := readInfo;
        v120^.Files := v32;
        IF withoutExtensions THEN
            v84 := SearchDFS (v120, v12, FALSE)
        ELSIF v4 THEN
            v84 := SearchDFS (v120, v16, FALSE)
        ELSE
            r6 := v28;
            REPEAT
                v84 := SearchDFS (v120, r6, TRUE);
                r6 := r6^.Next
            UNTIL (v84 < 0) OR (r6 = NIL)
        END;
        v32 := v120^.Files;
        DEALLOCATE (v120, 148);
        v88 := ReturnSystemTag (v20)
    END;
    IF v84 < 0 THEN
        v128 := v32;
        WHILE v128 # NIL DO
            Remove (v32, v128);
            Dispose (v128^.File^.Name);
            CASE readInfo OF
                TRUE :
                    DEALLOCATE (v128^.File, 32)
            |   FALSE :
                    DEALLOCATE (v128^.File, 4)
            END;
            v132 := v128^.Next;
            DEALLOCATE (v128, 8);
            v128 := v132
        END;
        DEALLOCATE (handle, 16);
        RETURN v84
    END;
    WITH handle^ DO
        IF Count # 0 THEN
            ALLOCATE (Files, 4 * Count);
            v128 := v32;
            FOR v68 := 1 TO Count DO
                Files^ [v68] := v128^.File;
                v132 := v128;
                v128 := v128^.Next;
                DEALLOCATE (v132, 8)
            END;
            Sort (Files^, Count, IsBefore)
        END
    END;
    RETURN handle^.Count
END ReadDirectory;

(* Reads a directory. The extension is what follows the '-', or empty for all files.
   Acorn: 05C77 *)
PROCEDURE InitDirRead(VAR handle   : DirHandle;
                        dirName    : ARRAY OF CHAR;
                        readInfo   : BOOLEAN;
                        targetIsDir: BOOLEAN;
                        target     : ARRAY OF CHAR  ): INTEGER;
VAR
    result : INTEGER;
    big32 : DevicePart;
    big164 : FullName;
    device : DevicePtr;
    v20 : BOOLEAN;
BEGIN
    result := SplitName (dirName, device, big32, big164, FALSE, v20, TRUE, TRUE);
    IF result >= 0 THEN
        ConcatCC (Colon, big164, big164);
        ConcatCC (big32, big164, big164);
        result := ReadDirectory (handle, big164, readInfo, targetIsDir, target, TRUE)
    END;
    RETURN result
END InitDirRead;

(* Visits the files of the directory itself. When it finds a directory for an extension, looks in
   that too. Acorn: 05D09 *)
PROCEDURE VisitDirectory (name : ARRAY OF CHAR; VAR info : InfoRec; argument : WORD) : INTEGER;
VAR
    search : SearchPtr;
    big164 : FullName;
    unused : CARDINAL;
BEGIN
    search := SearchPtr (argument);
    IF name [0] = "_" THEN
        IF search^.WithoutExtensions THEN
            RETURN 0
        END;
        CopyCC (name, search^.Wanted);
        Join (search^.Path, search^.Wanted, big164);
        RETURN VisitPhysical (big164, VisitExtension, WORD (search))
    END;
    RETURN AddFile (name, info, search^.WithInfo, search^.Files, search^.Handle)
END VisitDirectory;

(* Visits the files of a device that keeps names as they are. Those without the extension that is
   wanted are passed over.

   FAULT: capitals matter here, but nowhere else in names. So "*-txt" doesn't find "README-TXT".
   Acorn: 05D82 *)
PROCEDURE VisitPlain (name : ARRAY OF CHAR; VAR info : InfoRec; argument : WORD) : INTEGER;
VAR
    r7 : INTEGER;
    length : CARDINAL;
    i : CARDINAL;
    search : SearchPtr;
BEGIN
    search := SearchPtr (argument);
    IF search^.Wanted [0] # 0C THEN
        i := LengthC (name);
        length := LengthC (search^.Wanted);
        IF length >= i THEN
            RETURN 0
        END;
        FOR r7 := length TO 1 BY -1 DO
            IF name [i - 1] # search^.Wanted [r7 - 1] THEN
                RETURN 0
            ELSE
                DEC (i)
            END
        END
    END;
    RETURN AddFile (name, info, search^.WithInfo, search^.Files, search^.Handle)
END VisitPlain;

(* Visits the files of a directory for an extension, such as "_mod". Acorn: 05DF0 *)
PROCEDURE VisitExtension (name : ARRAY OF CHAR; VAR info : InfoRec; argument : WORD) : INTEGER;
VAR
    i : CARDINAL;
    search : SearchPtr;
    unused : CARDINAL;
    big16 : LeafName;
BEGIN
    search := SearchPtr (argument);
    i := 0;
    WHILE (i <= HIGH (name)) AND (name [i] # 0C) DO
        INC (i)
    END;
    ConcatCC (name, search^.Wanted, big16);
    big16 [i] := "-";
    RETURN AddFile (big16, info, search^.WithInfo, search^.Files, search^.Handle)
END VisitExtension;

(* Adds a file to the list. Acorn: 05E51 *)
PROCEDURE AddFile (name : ARRAY OF CHAR; VAR info : InfoRec; withInfo : BOOLEAN; VAR files :
    LinkPtr;
                   VAR handle : DirHandle) : INTEGER;
VAR
    v4 : LinkPtr;
    unused : CARDINAL;
BEGIN
    ALLOCATE (v4, 8);
    CASE withInfo OF
        TRUE :
            ALLOCATE (v4^.File, 32)
    |   FALSE :
            ALLOCATE (v4^.File, 4)
    END;
    WITH v4^.File^ DO
        Name := CopyCS (name);
        IF withInfo THEN
            Params := info.params;
            Stamp := info.stamp;
            Kind := ORD (info.dir) + 1
        END
    END;
    Add (files, v4);
    INC (handle^.Count);
    RETURN 0
END AddFile;

(* Acorn: 05F1B *)
PROCEDURE HasMoreParts (first, second : ADDRESS) : BOOLEAN;
VAR
    a : NodePtr;
    b : NodePtr;

    (* Acorn: 05EC4 *)
    PROCEDURE PartsIn (name : ARRAY OF CHAR) : CARDINAL;
    VAR
            i : CARDINAL;
            r5 : CARDINAL;
            length : CARDINAL;
            v16 : BOOLEAN;
    BEGIN
            length := LengthC (name);
            IF length = 0 THEN
                RETURN 0
            END;
                v16 := FALSE;
                r5 := 1;
                FOR i := 0 TO length - 1 DO
                    IF (name [i] = ":") AND (i # 0) THEN
                        v16 := TRUE
                    END;
                    IF name [i] = "." THEN
                        INC (r5)
                    END
                END;
                IF v16 THEN
                    INC (r5)
                END;
                RETURN r5
    END PartsIn;

BEGIN
    a := NodePtr (first);
    b := NodePtr (second);
    RETURN PartsIn (a^.Path) < PartsIn (b^.Path)
END HasMoreParts;

(* Acorn: 05F52 *)
PROCEDURE IsMoreSpecial (first, second : ADDRESS) : BOOLEAN;
VAR
    a : TemplatePtr;
    b : TemplatePtr;
BEGIN
    a := TemplatePtr (first);
    b := TemplatePtr (second);
    RETURN (a^.Length > b^.Length) OR (a^.Length = b^.Length) AND (CompareCC (a^.Ext, b^.Ext,
        IgnoreCase) = LT)
END IsMoreSpecial;

(* Is the name of one file before that of another? Capitals don't matter. Acorn: 05F85 *)
PROCEDURE IsBefore (first, second : WORD) : BOOLEAN;
VAR
    a : FoundPtr;
    b : FoundPtr;
BEGIN
    a := FoundPtr (first);
    b := FoundPtr (second);
    RETURN CompareSS (a^.Name, b^.Name, IgnoreCase) = LT
END IsBefore;

(* From here to the end of the module, Acorn's compiler no longer remembered which values were in R0
   to R3, and ours does. So some of these procedures have other scratch registers. A small change
   to another procedure can set that off, but it isn't known what did it here. *)

(* Gets a file by its number, which starts at 1. Information is given only if File_InitDirRead
   was asked for it. Acorn: 05FA8 *)
PROCEDURE GetDirEntry(  VAR filename: ARRAY OF CHAR;
                        VAR nameLength: CARDINAL;
                        VAR infoRec     : InfoRec;
                        index    : CARDINAL;
                        handle   : DirHandle): INTEGER;
VAR
    r4 : CARDINAL;
BEGIN
    IF (handle = NIL) OR (handle^.Magic # OpenDirectory) THEN
        RETURN FileError (5)
    END;
    IF (index = 0) OR (index > handle^.Count) THEN
        RETURN FileError (7)
    END;
    WITH handle^.Files^ [index]^ DO
        r4 := LengthS (Name);
        IF r4 > (HIGH (filename) + 1) THEN
            RETURN NoRoomForResult (FileFacility)
        END;
        CopySC (Name, filename);
        nameLength := r4;
        IF handle^.ReadInfo THEN
            infoRec.dir := Kind = 2;
            infoRec.params := Params;
            infoRec.stamp := Stamp
        END;
        RETURN 0
    END
END GetDirEntry;

(* Gives back a directory that was read. Acorn: 06033 *)
PROCEDURE EndDirRead(handle: DirHandle): INTEGER;
VAR
    i : CARDINAL;
    r5 : CARDINAL;
BEGIN
    IF (handle = NIL) OR (handle^.Magic # 1234567H) THEN
        RETURN FileError (5)
    END;
    WITH handle^ DO
        Magic := ClosedDirectory;
        FOR i := 1 TO handle^.Count DO
            Dispose (Files^ [i]^.Name);
            CASE handle^.ReadInfo OF
                TRUE :
                    DEALLOCATE (Files^ [i], 32)
            |   FALSE :
                    DEALLOCATE (Files^ [i], 4)
            END
        END;
        r5 := 4 * Count;
        IF r5 # 0 THEN
            DEALLOCATE (Files, r5)
        END
    END;
    DEALLOCATE (handle, 16);
    RETURN 0
END EndDirRead;

(* Acorn: 06597 *)
PROCEDURE ExpandPattern (name : ARRAY OF CHAR; visitor : InfoProc; argument : WORD;
                         withoutExtensions, ofUser : BOOLEAN) : INTEGER;
VAR
    v4 : BOOLEAN;
    r7 : INTEGER;
    big136 : PathName;
    big164 : FullName;
    big32 : PatternDevice;

    (* Visits the files of a directory that match a pattern, and those of the directories inside
       it. Acorn: 06243 *)
    PROCEDURE Search (directory : FullName; depth : AnyDepth; pattern : PathName; visitor :
        InfoProc;
                      argument : WORD; ofUser, logical : BOOLEAN) : INTEGER;
    VAR
            r7 : INTEGER;
            v8 : INTEGER;
            r4 : BOOLEAN;
            v16 : BOOLEAN;
            v20 : DirHandle;
            v24 : INTEGER;
            v28 : CARDINAL;
            v32 : CARDINAL;
            v36 : CARDINAL;
            big28 : InfoRec;
            big16 : ARRAY [0..14] OF CHAR;
            big136 : ARRAY [0..133] OF CHAR;
            big136x : PathName;
            big164 : FullName;

        (* Moves the parts at the start of a pattern that aren't wild to the end of the directory.
           Returns true if that was all of it. Then "directory" is the name of a file.
           Acorn: 060CC *)
        PROCEDURE TakePlainParts (VAR directory : FullName; VAR depth : AnyDepth;
                                  VAR pattern : PathName) : BOOLEAN;
        VAR
                    i : CARDINAL;
                    length : CARDINAL;
                    r5 : CARDINAL;
                    big164 : FullName;
        BEGIN
                    IF depth # ThisDirectory THEN
                        RETURN FALSE
                    END;
                    length := LengthC (pattern);
                    r5 := 0;
                    i := 0;
                    LOOP
                        IF i = length THEN
                            Join (directory, pattern, directory);
                            RETURN TRUE
                        END;
                        IF pattern [i] = "." THEN
                            IF (length > i + 2) AND (pattern [i + 1] = ".") AND (pattern [i + 2] =
                                ".")
                                THEN
                                IF i # 0 THEN
                                    ExtractCC (pattern, 0, i, big164);
                                    Join (directory, big164, directory)
                                END;
                                IF length > i + 3 THEN
                                    ExtractCC (pattern, i + 3, length, pattern);
                                    depth := AnyDirectory
                                ELSE
                                    depth := Everything
                                END;
                                RETURN FALSE
                            END;
                            r5 := i
                        ELSIF (pattern [i] = "?") OR (pattern [i] = "*") THEN
                            IF r5 # 0 THEN
                                ExtractCC (pattern, 0, r5, big164);
                                Join (directory, big164, directory);
                                ExtractCC (pattern, r5 + 1, length, pattern)
                            END;
                            RETURN FALSE
                        END;
                        INC (i)
                    END
        END TakePlainParts;

        (* Acorn: 06213 *)
        PROCEDURE CallVisitor (VAR name : FullName; visitor : InfoProc; VAR info : InfoRec;
            argument : WORD;
                               ofUser : BOOLEAN) : INTEGER;
        BEGIN
                    IF ofUser THEN
                        RETURN CallFoundProc (visitor, name, info, argument)
                    END;
                    RETURN visitor (name, info, argument)
        END CallVisitor;

    BEGIN
            IF TakePlainParts (directory, depth, pattern) THEN
                r7 := Information (big28.params, big28.stamp, directory, logical);
                IF r7 >= 0 THEN
                    big28.dir := r7 = 2
                ELSE
                    RETURN 0
                END;
                INC (v4);
                RETURN CallVisitor (directory, visitor, big28, argument, ofUser)
            END;
            IF Kind (directory) # 2 THEN
                RETURN 0
            END;
            IF depth = Everything THEN
                r4 := FALSE;
                big136 := ""
            ELSE
                v28 := 0;
                v32 := LengthC (pattern);
                IF FindC (pattern, ".", v28) THEN
                    ExtractCC (pattern, 0, v28, big136);
                    IF (v32 > v28 + 2) AND (pattern [v28 + 1] = ".") AND (pattern [v28 + 2] = ".")
                        THEN
                        IF v32 = v28 + 3 THEN
                            r4 := FALSE
                        ELSE
                            r4 := TRUE
                        END
                    ELSE
                        INC (v28);
                        r4 := TRUE
                    END;
                    ExtractCC (pattern, v28, v32, big136x)
                ELSE
                    CopyCC (pattern, big136);
                    r4 := FALSE
                END
            END;
            IF NOT r4 THEN
                r7 := ReadDirectory (v20, directory, TRUE, withoutExtensions, big136, logical);
                IF r7 < 0 THEN
                    RETURN r7
                END;
                v24 := r7;
                v28 := 0;
                WHILE (r7 >= 0) AND (v28 < CARDINAL (v24)) DO
                    INC (v28);
                    r7 := GetDirEntry (big16, v36, big28, v28, v20);
                    IF r7 < 0 THEN
                    ELSIF (depth = Everything) AND (big136 [0] = 0C) OR (Match (v16, big136,
                        big16) >=
                        0) AND v16 THEN
                        INC (v4);
                        Join (directory, big16, big164);
                        r7 := CallVisitor (big164, visitor, big28, argument, ofUser)
                    END
                END;
                v8 := EndDirRead (v20);
                IF r7 < 0 THEN
                    RETURN r7
                END;
                IF v8 < 0 THEN
                    RETURN v8
                END
            END;
            IF r4 OR (depth # ThisDirectory) THEN
                r7 := ReadDirectory (v20, directory, TRUE, TRUE, "", logical);
                IF r7 < 0 THEN
                    RETURN r7
                END;
                v24 := r7;
                v28 := 0;
                r7 := 0;
                WHILE (r7 >= 0) AND (v28 < CARDINAL (v24)) DO
                    INC (v28);
                    r7 := GetDirEntry (big16, v36, big28, v28, v20);
                    IF (r7 < 0) OR NOT big28.dir THEN
                    ELSE
                        Join (directory, big16, big164);
                        IF r4 THEN
                            IF (Match (v16, big136, big16) >= 0) AND v16 THEN
                                r7 := Search (big164, ThisDirectory, big136x, visitor, argument,
                                    ofUser, FALSE)
                            END
                        END;
                        IF r7 < 0 THEN
                        ELSIF depth # ThisDirectory THEN
                            r7 := Search (big164, depth, pattern, visitor, argument, ofUser,
                                FALSE)
                        END
                    END
                END;
                v8 := EndDirRead (v20);
                IF r7 < 0 THEN
                    RETURN r7
                END;
                IF v8 < 0 THEN
                    RETURN v8
                END
            END;
            RETURN 0
    END Search;

BEGIN
    r7 := SplitPattern (name, big32, big136);
    IF r7 < 0 THEN
        RETURN r7
    END;
    r7 := CountDots (big32, big136);
    IF r7 < 0 THEN
        RETURN r7
    END;
    CopyCC (big32, big164);
    v4 := FALSE;
    r7 := Search (big164, ThisDirectory, big136, visitor, argument, ofUser, TRUE);
    IF r7 < 0 THEN
        RETURN r7
    END;
    RETURN ORD (v4)
END ExpandPattern;

(* Acorn: 0661D *)
PROCEDURE CallPlainVisitor (name : ARRAY OF CHAR; VAR info : InfoRec; argument : WORD) : INTEGER;
VAR
    plain : PlainVisitorPtr;
BEGIN
    plain := PlainVisitorPtr (argument);
    RETURN CallPlainProc (plain^.Proc, name, plain^.Arg)
END CallPlainVisitor;

(* Visits every file that matches a pattern. Returns how many there are. Acorn: 06636 *)
PROCEDURE Expand (wildName      : ARRAY OF CHAR;
                  processProc   : ProcessProc;
                  processArg    : WORD;
                  targetIsDir   : BOOLEAN       ): INTEGER;
VAR
    big8 : PlainVisitor;
BEGIN
    big8.Proc := processProc;
    big8.Arg := processArg;
    RETURN ExpandPattern (wildName, CallPlainVisitor, WORD (ADR (big8)), targetIsDir, TRUE)
END Expand;

(* Acorn: 06669 *)
PROCEDURE ExpandWithInfo (template : ARRAY OF CHAR; processproc : InfoProc; userarg : WORD;
                          WithoutExtensions : BOOLEAN) : INTEGER;
BEGIN
    RETURN ExpandPattern (template, processproc, userarg, WithoutExtensions, TRUE)
END ExpandWithInfo;

(* Acorn: 06684 *)
PROCEDURE ExpandForPanos (name : ARRAY OF CHAR; visitor : InfoProc; argument : WORD;
                          withoutExtensions : BOOLEAN) : INTEGER;
BEGIN
    RETURN ExpandPattern (name, visitor, argument, withoutExtensions, FALSE)
END ExpandForPanos;

(* Acorn: 0669F *)
PROCEDURE SplitPath (path : ARRAY OF CHAR; VAR directory, leaf : ARRAY OF CHAR);
VAR
    i : CARDINAL;
    length : CARDINAL;
BEGIN
    length := LengthC (path);
    i := length - 1;
    LOOP
        IF i = 0 THEN
            CopyCC ("", directory);
            CopyCC (path, leaf);
            EXIT
        END;
        IF path [i] = "." THEN
            ExtractCC (path, 0, i, directory);
            ExtractCC (path, i + 1, length, leaf);
            EXIT
        END;
        IF path [i] = ":" THEN
            IF path [i - 1] = ":" THEN
                DEC (i)
            END;
            ExtractCC (path, 0, i + 1, directory);
            ExtractCC (path, i + 1, length, leaf);
            EXIT
        END;
        DEC (i)
    END
END SplitPath;

(* Puts a name after a directory, with a dot between them if there should be one. The result can go
   in the place of either. Acorn: 06758 *)
PROCEDURE Join (a, b : ARRAY OF CHAR; VAR to : ARRAY OF CHAR);
VAR
    length : CARDINAL;
BEGIN
    CopyCC (a, to);
    length := LengthC (a);
    IF (length # 0) AND (a [length - 1] # ":") AND NOT EqualCC ("", b) THEN
        ConcatCC (to, Dot, to)
    END;
    ConcatCC (to, b, to)
END Join;

(* Divides a pattern into its device, with a colon, and the rest. If there is no device, that part
   is empty. Acorn: 067C5 *)
PROCEDURE SplitPattern (name : ARRAY OF CHAR; VAR device : PatternDevice;
                        VAR pattern : PathName) : INTEGER;
VAR
    result : INTEGER;
    before : DevicePtr;
    v12 : BOOLEAN;
BEGIN
    result := SplitName (name, before, device, pattern, FALSE, v12, FALSE, FALSE);
    IF result >= 0 THEN
        IF v12 THEN
            ConcatCC (device, Colon, device)
        ELSE
            device [0] := 0C
        END
    END;
    RETURN result
END SplitPattern;

(* Counts the "..."s in a pattern. There can be at most one, and two dots alone are wrong.
   Acorn: 0681A *)
PROCEDURE CountDots (VAR device : PatternDevice; VAR pattern : PathName) : INTEGER;
VAR
    i : CARDINAL;
    length : CARDINAL;
    r4 : INTEGER;
    big164 : FullName;
BEGIN
    r4 := 0;
    length := LengthC (pattern);
    i := 0;
    WHILE length >= i + 2 DO
        IF (pattern [i + 0] = ".") AND (pattern [i + 1] = ".") THEN
            IF (length = i + 2) OR (pattern [i + 2] # ".") THEN
                ConcatCC (device, pattern, big164);
                RETURN FileErrorAbout (NullPathComponent, big164)
            END;
            INC (r4);
            IF r4 > 1 THEN
                ConcatCC (device, pattern, big164);
                RETURN FileErrorAbout (TooManyWildPaths, big164)
            END;
            INC (i, 3)
        END;
        REPEAT
            INC (i)
        UNTIL (i >= length) OR (pattern [i] = ".")
    END;
    RETURN r4
END CountDots;

(* Makes a new name from one that matches the old pattern. If one pattern has "...", so must the
   other. The name is the whole one, as File_Expand gives it. Acorn: 06AE9 *)
PROCEDURE FileReplace (VAR Result : ARRAY OF CHAR; VAR ResultLength : CARDINAL; Old : ARRAY OF
    CHAR;
                       Name : ARRAY OF CHAR; New : ARRAY OF CHAR) : INTEGER;
VAR
    v4 : CARDINAL;
    v8 : CARDINAL;
    v12 : CARDINAL;
    r7 : INTEGER;
    r6 : INTEGER;
    r5 : INTEGER;
    r4 : CARDINAL;
    big32 : PatternDevice;
    big32x : PatternDevice;
    big32xx : PatternDevice;
    big136 : PathName;
    big136x : PathName;
    big136xx : PathName;
    big136xxx : PathName;
    big164 : FullName;
    big164x : FullName;
    big164xx : FullName;

    (* How many parts are there in a name, up to a length? Dots divide them. Acorn: 068E0 *)
    PROCEDURE CountParts (VAR path : PathName) : CARDINAL;
    VAR
            i : CARDINAL;
            length : CARDINAL;
            r4 : CARDINAL;
    BEGIN
            length := LengthC (path);
            r4 := 0;
            i := 0;
            WHILE i < length DO
                INC (r4);
                REPEAT
                    INC (i)
                UNTIL (i = length) OR (path [i] = ".")
            END;
            RETURN r4
    END CountParts;

    (* How many parts are there before the "..."? Acorn: 06911 *)
    PROCEDURE PartsBefore (VAR pattern : PathName) : CARDINAL;
    VAR
            i : CARDINAL;
            r5 : CARDINAL;
    BEGIN
            r5 := 0;
            i := 0;
            WHILE (pattern [i + 0] # ".") OR (pattern [i + 1] # ".") OR (pattern [i + 2] # ".") DO
                INC (r5);
                REPEAT
                    INC (i)
                UNTIL pattern [i] = "."
            END;
            RETURN r5
    END PartsBefore;

    (* Acorn: 06958 *)
    PROCEDURE PartsAfter (VAR pattern : PathName) : CARDINAL;
    VAR
            length : CARDINAL;
            r5 : CARDINAL;
    BEGIN
            r5 := 0;
            length := LengthC (pattern) - 1;
            WHILE (pattern [length - 0] # ".") OR (pattern [length - 1] # ".") OR (pattern [length
                -
                2] # ".") DO
                INC (r5);
                REPEAT
                    DEC (length)
                UNTIL pattern [length] = "."
            END;
            RETURN r5
    END PartsAfter;

    (* Takes some parts off both ends of a name, and gives what is left. Acorn: 069A9 *)
    PROCEDURE MiddleOf (VAR name : PathName; before, after : CARDINAL; VAR middle : PathName);
    VAR
            i : CARDINAL;
            j : CARDINAL;
            length : CARDINAL;
            k : CARDINAL;
    BEGIN
            length := LengthC (name);
            i := 0;
            FOR k := 1 TO before DO
                REPEAT
                    INC (i)
                UNTIL (name [i - 1] = ".") OR (i = length)
            END;
            j := length;
            FOR k := 1 TO after DO
                REPEAT
                    DEC (j)
                UNTIL (name [j] = ".") OR (j = 0)
            END;
            ExtractCC (name, i, j, middle)
    END MiddleOf;

    (* Puts parts of a name in the place of "...". Acorn: 06A1A *)
    PROCEDURE ReplaceEllipsis (VAR pattern, middle : PathName; VAR whole : FullName);
    VAR
            big164 : FullName;
            i : CARDINAL;
            j : CARDINAL;
            length : CARDINAL;
    BEGIN
            length := LengthC (pattern);
            i := 0;
            WHILE (pattern [i + 0] # ".") OR (pattern [i + 1] # ".") OR (pattern [i + 2] # ".") DO
                INC (i)
            END;
            j := length;
            WHILE (pattern [j - 1] # ".") OR (pattern [j - 2] # ".") OR (pattern [j - 3] # ".") DO
                DEC (j)
            END;
            ExtractCC (pattern, 0, i, whole);
            Join (whole, middle, whole);
            ExtractCC (pattern, j, length, big164);
            Join (whole, big164, whole)
    END ReplaceEllipsis;

BEGIN
    r7 := SplitPattern (Old, big32, big136);
    IF r7 < 0 THEN
        RETURN r7
    END;
    r7 := SplitPattern (New, big32xx, big136xx);
    IF r7 < 0 THEN
        RETURN r7
    END;
    r7 := SplitPattern (Name, big32x, big136x);
    IF r7 < 0 THEN
        RETURN r7
    END;
    r6 := CountDots (big32, big136);
    IF r6 < 0 THEN
        RETURN r6
    END;
    r5 := CountDots (big32xx, big136xx);
    IF r5 < 0 THEN
        RETURN r5
    END;
    IF r6 # r5 THEN
        RETURN FileError (16)
    END;
    IF r6 = 1 THEN
        v12 := PartsBefore (big136);
        r4 := PartsAfter (big136);
        IF CountParts (big136x) < v12 + r4 THEN
            RETURN FileError (17)
        END;
        MiddleOf (big136x, v12, r4, big136xxx);
        ReplaceEllipsis (big136, big136xxx, big164);
        ReplaceEllipsis (big136xx, big136xxx, big164x);
        ConcatCC (big32, big164, big164);
        ConcatCC (big32xx, big164x, big164x);
        ConcatCC (big32x, big136x, big164xx);
        r7 := Replace (Result, ResultLength, big164, Name, big164x)
    ELSE
        v4 := CountParts (big136);
        v8 := CountParts (big136x);
        IF v4 # v8 THEN
            RETURN FileError (17)
        END;
        ConcatCC (big32, big136, big164);
        ConcatCC (big32xx, big136xx, big164x);
        ConcatCC (big32x, big136x, big164xx);
        r7 := Replace (Result, ResultLength, big164, big164xx, big164x)
    END;
    RETURN r7
END FileReplace;

(* Is this a name with '*', '?' or "..." in it? FAULT: if the count is 0, there is no last
   character, and this goes on until it finds a zero byte. Acorn: 06D21 *)
PROCEDURE IsWild(filename: ARRAY OF CHAR): BOOLEAN;
VAR
    i : CARDINAL;
    ch : CHAR;
BEGIN
    i := 0;
    WHILE i <= HIGH (filename) DO
        ch := filename [i];
        IF ch = 0C THEN
            RETURN FALSE
        END;
        IF (ch = "*") OR (ch = "?") THEN
            RETURN TRUE
        ELSE
            IF (ch = ".") AND (i + 2 <= HIGH (filename)) AND (filename [i + 1] = ".") AND
                (filename [i + 2] = ".") THEN
                RETURN TRUE
            END;
            INC (i)
        END
    END;
    RETURN FALSE
END IsWild;

BEGIN
    Initialise (NameChars, FALSE);
    FOR Ch := "A" TO "Z" DO
        Incl (NameChars, Ch);
        Incl (NameChars, ORD (Ch) - ORD ("A") + ORD ("a"))
    END;
    FOR Ch := "0" TO "9" DO
        Incl (NameChars, Ch)
    END;
    Incl (NameChars, 33);
    Incl (NameChars, 47);
    Incl (NameChars, 95);
    AllLikeDFS := FALSE;
    PanosNames := TRUE
END File.
