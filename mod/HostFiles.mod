IMPLEMENTATION MODULE HostFiles;

(* Files that are kept by the BBC Micro, in any of its filing systems.
   This is module 24 of Panos 1.40. *)

IMPORT FileStream;
FROM SYSTEM IMPORT ADDRESS, ADR, REGISTER, TKCALL;
FROM CharCodes IMPORT CapitalCh;
FROM Convert IMPORT CardinalToString;
FROM Econet IMPORT FindOwnNetwork, HasEconet, ParseStation, SetTimeFromServer;
FROM Error IMPORT BBCError, BBCErrorAbout, Facility, FileFacilityErrors, IOFacilityErrors,
    NoRoomForResult;
FROM Failures IMPORT InitialisationFails, Panic;
FROM Fields IMPORT Extract, Insert;
FROM File IMPORT AllLikeDFS, FileError, FileErrorAbout, OSFileArray, PanosNames;
FROM FileStream IMPORT CallCLI, CloseFile, ComparePaths, FileArguments, HostStream, MoveSectors,
    PathRelation, RemoveCarets, Transfer, TransferBlock;
FROM GlobalString IMPORT GetGlobalString;
FROM Handler IMPORT EscapeError, EscapeSeen;
FROM IO IMPORT DevInterfaceP, DevProc, DeviceOperation, DevicePtr, DirEntryPtr, FileHandle,
    OpenType, OperationBits, OperationBitsSet, STRING, StreamBlockPtr, StreamStatus,
    StreamStatusBits;
FROM IOSupport IMPORT DisposeBuffer, IOError, NewBuffer, SplitName;
FROM Separators IMPORT Ampersand, Colon, Dollar, Dot, Underline;
FROM Store IMPORT SystemAllocate, SystemDeallocate;
FROM Strings IMPORT ConcatCC, CopyCC, ExtractCC, FindC, LengthC;
FROM TKRegisters IMPORT Register, TKCall;
FROM TimeAndDate IMPORT BinaryTime, BinaryTimeOfParts, IsSet, TimeStamp, ValidTimeStamp;
FROM Utils IMPORT EqualIgnoringCase, ExtractElement, SplitAtChar;

CONST
    Text = "...";
    FilingText = "Filing";

CONST
    (* where things are in the second sector of a DFS disc *)
    LoadLow = 0;
    LoadHigh = 1;
    ExecLow = 2;
    ExecHigh = 3;
    LengthLow = 4;
    LengthHigh = 5;
    Mixed = 6; (* the highest bits of those three, and of the sector *)

TYPE
    DevicePart = ARRAY [0..28] OF CHAR;
    PathName = ARRAY [0..133] OF CHAR;
    FullName = ARRAY [0..163] OF CHAR;
    LeafName = ARRAY [0..14] OF CHAR;
    PathPtr = POINTER TO PathName;
    VectorRef = POINTER TO ARRAY [0..100] OF CARDINAL;
    ADFSName = POINTER TO ARRAY [0..9] OF CHAR; (* the ADFS and Econet have such names *)

    (* The first two sectors of a DFS disc. The letter of a file's directory is the last character
       of its name. *)
    DFSName = ARRAY [0..7] OF CHAR;
    DFSSector = RECORD
        Title : DFSName;
        Files : ARRAY [1..31] OF DFSName;
    END;
    DFSCatalogue = ARRAY [0..1] OF DFSSector; (* the names, and then where the files are *)
    LetterPtr = POINTER TO Letter;
    Letter = RECORD
        Name : CHAR;
        Next : LetterPtr;
    END;

    FilingSystem = (DFS, NFS, ADFS, WDFS);
    SystemSet = SET OF FilingSystem;
    OperationSet = SET OF DeviceOperation;
    FilingSystemRecord = RECORD
        Number : CARDINAL; (* the BBC Micro's number for it *)
        Name : ARRAY [0..3] OF CHAR;
        Selected : PathPtr; (* the directory that the filing system has *)
        Default : PathPtr; (* and the one that names without a directory are in *)
    END;

    (* A file server that has been logged on to. *)
    ServerPtr = POINTER TO Server;
    Server = RECORD
        Next : ServerPtr;
        Selected : PathName;
        Default : PathName;
        Disc : ARRAY [0..15] OF CHAR;
        Library : ARRAY [0..11] OF CHAR;
        Handles : ARRAY [0..3] OF CHAR; (* a block for OSWORD: a function and three handles *)
        Station : ARRAY [0..3] OF CHAR; (* another: a function, the station and the network *)
    END;

VAR
    Systems : ARRAY FilingSystem OF FilingSystemRecord;
    Previous : PathPtr; (* the directory that "back" would select *)
    OneDrive : BOOLEAN;
    Current : FilingSystem;
    DefaultSystem : FilingSystem;
    SystemOfNumber : ARRAY [4..11] OF FilingSystem;
    Servers : ServerPtr;
    CurrentServer : ServerPtr;
    DefaultServer : ServerPtr;
    Spare : ARRAY [1..3] OF ServerPtr;
    SystemPart : DevicePart; (* the name of the filing system *)
    Device : DevicePart; (* what was given, which may have a file server too *)
    Path : PathName;

(* An error about the file that is being used. Acorn: 075B0 *)
PROCEDURE NamedError (error : FileFacilityErrors) : INTEGER;
VAR
    buffer : ARRAY [0..163] OF CHAR;
BEGIN
    ConcatCC (Device, Colon, buffer);
    ConcatCC (buffer, Path, buffer);
    RETURN FileErrorAbout (error, buffer)
END NamedError;

(* Acorn: 075FF *)
PROCEDURE NamedBBCError (code : CARDINAL) : INTEGER;
VAR
    buffer : ARRAY [0..163] OF CHAR;
BEGIN
    ConcatCC (Device, Colon, buffer);
    ConcatCC (buffer, Path, buffer);
    RETURN BBCErrorAbout (code, buffer)
END NamedBBCError;

(* Acorn: 0764E *)
PROCEDURE FindFilingSystem (name : ARRAY OF CHAR) : FilingSystem;
VAR
    r7 : FilingSystem;
BEGIN
    IF LengthC (name) # 0 THEN
        FOR r7 := DFS TO WDFS DO
            IF EqualIgnoringCase (Systems [r7].Name, name) THEN
                RETURN r7
            END
        END;
        Panic ("Filing.GetFS - bad name")
    END;
    RETURN DefaultSystem
END FindFilingSystem;

(* Acorn: 07699 *)
PROCEDURE NameOfFilingSystem (number : CARDINAL; VAR name : ARRAY OF CHAR) : INTEGER;
VAR
    r7 : FilingSystem;
    unused : CARDINAL;
BEGIN
    FOR r7 := DFS TO WDFS DO
        IF Systems [r7].Number = number THEN
            CopyCC (Systems [r7].Name, name);
            RETURN 0
        END
    END;
    RETURN FileError (1)
END NameOfFilingSystem;

(* Takes one of the three that were set apart, if there is one left. Acorn: 076D9 *)
PROCEDURE NewServer (VAR server : ServerPtr) : INTEGER;
VAR
    i : CARDINAL;
BEGIN
    i := 1;
    WHILE (i <= 3) AND (Spare [i]^.Selected [0] # 0C) DO
        INC (i)
    END;
    IF i > 3 THEN
        RETURN SystemAllocate (server, 312)
    END;
    server := Spare [i];
    RETURN 0
END NewServer;

(* Acorn: 07719 *)
PROCEDURE DisposeServer (VAR server : ServerPtr);
VAR
    i : CARDINAL;
BEGIN
    i := 1;
    WHILE (i <= 3) AND (Spare [i] # server) DO
        INC (i)
    END;
    IF i > 3 THEN
        SystemDeallocate (server)
    ELSE
        Spare [i]^.Selected [0] := 0C
    END
END DisposeServer;

(* Finds out about the file server that has just been logged on to, if there is one, and makes the
   root (or the user's own directory) the default one. Acorn: 07757 *)
PROCEDURE SetDirectory () : INTEGER;
VAR
    big8 : FileHandle;
    big12 : TransferBlock;
    result : INTEGER;
    v16 : CARDINAL;
    big164 : FullName;
    buffer : ARRAY [0..15] OF CHAR;
    r5 : ServerPtr;
    v32 : ServerPtr;
    v36 : BOOLEAN;
BEGIN
    IF Current = NFS THEN
        v36 := HasEconet ();
        IF NOT v36 THEN
            RETURN FileError (36)
        END;
        result := SelectDirectory ("& ");
        IF result < 0 THEN
            RETURN result
        END;
        big8.Number := Systems [Current].Number;
        big8.Server := NIL;
        big12 [0] := ADR (buffer);
        result := Transfer (5, big8, big12);
        IF result < 0 THEN
            RETURN result
        END;
        result := NewServer (v32);
        IF result < 0 THEN
            RETURN result
        END;
        v32^.Next := NIL;
        v32^.Station [0] := 0C;
        result := TKCALL (7, 19, ADR (v32^.Station [0]));
        v16 := INTEGER (REGISTER (1));
        IF result < 0 THEN
            RETURN BBCError (v16)
        END;
        IF Servers = NIL THEN
            Servers := v32;
            DefaultServer := v32;
            CurrentServer := v32
        ELSE
            CurrentServer := Servers;
            r5 := Servers;
            WHILE (CurrentServer # NIL) AND ((CurrentServer^.Station [1] # v32^.Station [1]) OR
                (CurrentServer^.Station [2] # v32^.Station [2])) DO
                r5 := CurrentServer;
                CurrentServer := CurrentServer^.Next
            END;
            IF CurrentServer = NIL THEN
                r5^.Next := v32;
                CurrentServer := v32
            ELSE
                v32^.Next := CurrentServer^.Next;
                CurrentServer^ := v32^;
                DisposeServer (v32)
            END
        END;
        CopyCC (buffer, CurrentServer^.Disc);
        CurrentServer^.Library [0] := "/";
        big12 [0] := ADR (CurrentServer^.Library [1]);
        IF Transfer (6, big8, big12) < 0 THEN
            CurrentServer^.Library [0] := 0C
        END;
        CurrentServer^.Default [0] := 0C;
        CurrentServer^.Selected [0] := 0C
    END;
    GetRoot (big164);
    ConcatCC (big164, Dot, big164);
    IF Current = NFS THEN
        ConcatCC (big164, Ampersand, big164)
    ELSE
        ConcatCC (big164, Dollar, big164)
    END;
    WITH Systems [Current] DO
        CopyCC (big164, Default^);
        CopyCC (Text, Selected^)
    END;
    RETURN 0
END SetDirectory;

(* Finds a file server that has been logged on to. If the name is empty, takes the default one.
   Acorn: 07943 *)
PROCEDURE FindServer (station : ARRAY OF CHAR; VAR server : ServerPtr) : INTEGER;
VAR
    result : INTEGER;
    v8 : CARDINAL;
    v12 : CARDINAL;
    buffer : ARRAY [0..30] OF CHAR;
BEGIN
    result := 0;
    IF station [0] = 0C THEN
        server := DefaultServer
    ELSE
        result := ParseStation (station, v8, v12);
        IF result >= 0 THEN
            server := Servers;
            WHILE (server # NIL) AND ((ORD (server^.Station [1]) # v12) OR (ORD (server^.Station
                [2]) # v8)) DO
                server := server^.Next
            END
        END
    END;
    IF server = NIL THEN
        ConcatCC (Device, Colon, buffer);
        result := FileErrorAbout (NotLoggedOn, buffer)
    END;
    RETURN result
END FindServer;

(* Keeps the state of the current file server. Acorn: 079D2 *)
PROCEDURE SaveServer (server : ServerPtr);
VAR
    result : INTEGER;
BEGIN
    IF server # NIL THEN
        WITH server^ DO
            CopyCC (Systems [NFS].Selected^, Selected);
            CopyCC (Systems [NFS].Default^, Default);
            Handles [0] := 6C;
            result := TKCALL (7, 19, ADR (Handles [0]))
        END
    END
END SaveServer;

(* Makes a file server the current one. Acorn: 07A21 *)
PROCEDURE UseServer (server : ServerPtr);
VAR
    result : INTEGER;
BEGIN
    IF server # NIL THEN
        WITH server^ DO
            CopyCC (Selected, Systems [NFS].Selected^);
            CopyCC (Default, Systems [Current].Default^);
            Handles [0] := 7C;
            result := TKCALL (7, 19, ADR (Handles [0]));
            Station [0] := 1C;
            result := TKCALL (7, 19, ADR (Station [0]))
        END
    END
END UseServer;

(* Makes the filing system that has a file the current one. The name is ours. Acorn: 07A94 *)
PROCEDURE UseFilingSystem (file : FileHandle);
VAR
    result : INTEGER;
    r6 : CARDINAL;
BEGIN
    r6 := file.Number MOD 256;
    IF NOT (r6 IN {4, 5, 8, 11}) THEN
        Panic ("SelectFS -  bad id")
    END;
    IF Systems [Current].Number # r6 THEN
        Current := SystemOfNumber [r6];
        result := TKCALL (6, 143, 18, r6)
    END;
    IF (Current = NFS) AND (file.Server # NIL) AND (file.Server # CurrentServer) THEN
        SaveServer (CurrentServer);
        UseServer (file.Server);
        CurrentServer := file.Server
    END
END UseFilingSystem;

(* Does what OSFILE does. The name is in the selected directory. Acorn: 07B8E *)
PROCEDURE Catalogue (action : CARDINAL; name : ARRAY OF CHAR; VAR block : OSFileArray) : INTEGER;
VAR
    r7 : INTEGER;
    v8 : CARDINAL;
    unused12 : CARDINAL;

    (* Acorn: 07B1A *)
    PROCEDURE Clear (VAR block : OSFileArray) : INTEGER;
    BEGIN
            block [0] := 0;
            block [1] := 0;
            block [2] := 0;
            block [3] := 0;
            RETURN 2
    END Clear;

    (* Acorn: 07B32 *)
    PROCEDURE CallOSFile (onlyLocks : BOOLEAN) : INTEGER;
    BEGIN
            Register [0] := 10;
            Register [1] := action;
            Register [2] := ADR (name [0]);
            Register [3] := v8;
            Register [4] := block [0];
            Register [5] := block [1];
            Register [6] := block [2];
            Register [7] := block [3];
            IF (action = 4) AND (Current = DFS) OR onlyLocks THEN
                Register [7] := CARDINAL (BITSET (Register [7]) * {3, 7})
            END;
            TKCall;
            RETURN Register [1]
    END CallOSFile;

BEGIN
    v8 := LengthC (name);
    IF (v8 = 0) OR (Current = NFS) AND (name [0] = "&") THEN
        IF action = 5 THEN
            RETURN Clear (block)
        END;
        RETURN NamedError (NullName)
    END;
    r7 := CallOSFile (FALSE);
    IF (Register [1] MOD 256 = 168) AND (Current = NFS) THEN
        IF action IN {2, 3} THEN
            RETURN 0
        ELSIF action IN {1, 4} THEN
            r7 := CallOSFile (TRUE)
        END
    END;
    IF (Current = DFS) AND (action # 0) THEN
        Register [7] := CARDINAL (BITSET (Register [7]) + {0, 1, 4, 5})
    END;
    block [0] := Register [4];
    block [1] := Register [5];
    block [2] := Register [6];
    block [3] := Register [7];
    IF action = 5 THEN
        IF r7 < 1 THEN
            IF (Current = DFS) AND IsDFSDirectory (name) THEN
                r7 := Clear (block)
            ELSE
                r7 := NamedError (FileNotFound)
            END
        END
    ELSIF INTEGER (Register [0]) < 0 THEN
        r7 := NamedBBCError (r7)
    ELSIF (Current IN SystemSet {ADFS, WDFS}) AND (action # 0) AND (r7 # 1) AND (r7 # 2) THEN
        r7 := NamedError (FileNotFound)
    ELSIF r7 = 0 THEN
        IF (Current = DFS) AND (action = 6) AND (Systems [DFS].Selected^ [3] = "$") AND (v8 = 1)
            THEN
        ELSIF action IN {4, 6} THEN
            r7 := NamedError (FileNotFound)
        END
    END;
    RETURN r7
END Catalogue;

(* Returns what the file is, or 0 if there is none. Acorn: 07CFD *)
PROCEDURE PANOSFile (Command : CARDINAL; filename : ARRAY OF CHAR;
                     VAR ParamBlockArray : OSFileArray) : INTEGER;
VAR
    result : INTEGER;
    big136 : PathName;
    big16 : LeafName;
    r5 : ServerPtr;
    big8 : FileHandle;
    v24 : CARDINAL;
    buffer : ARRAY [0..20] OF CHAR;
    device : DevicePtr;
    r4 : CARDINAL;
    v40 : BOOLEAN;
    v44 : BOOLEAN;
    v48 : DevProc;
BEGIN
    result := SplitName (filename, device, Device, Path, FALSE, v44, TRUE, TRUE);
    IF result < 0 THEN
        RETURN result
    END;
    v48 := HostDriver;
    IF CARDINAL (device^.Driver) # CARDINAL (v48) THEN
        RETURN NamedError (BadFSName)
    END;
    IF FindC (Device, "#", v24) THEN
        ExtractCC (Device, v24 + 1, LengthC (Device), buffer);
        ExtractCC (Device, 0, v24, SystemPart)
    ELSE
        CopyCC (Device, SystemPart);
        buffer [0] := 0C
    END;
    r4 := Systems [FindFilingSystem (SystemPart)].Number;
    big8.Number := r4;
    big8.Server := NIL;
    CopyCC (Path, big136);
    UseFilingSystem (big8);
    IF Current = NFS THEN
        r5 := CurrentServer;
        result := FindServer (buffer, CurrentServer);
        IF result < 0 THEN
            RETURN result
        END;
        IF r5 # CurrentServer THEN
            SaveServer (r5);
            UseServer (CurrentServer)
        END
    END;
    MakePath (big136, big136, v40);
    SplitLeaf (big136, big16);
    result := GoToDirectory (big136, Command = 0, v40);
    IF result >= 0 THEN
        result := Catalogue (Command, big16, ParamBlockArray)
    END;
    RETURN result
END PANOSFile;

(* Selects a directory with the filing system's own commands. Acorn: 07E74 *)
PROCEDURE SelectDirectory (path : ARRAY OF CHAR) : INTEGER;
VAR
    big136 : PathName;
    result : INTEGER;
    v12 : CARDINAL;
    r6 : CARDINAL;
BEGIN
    v12 := 0;
    IF Current = NFS THEN
        IF path [0] = ":" THEN
            IF FindC (path, ".", v12) THEN
                r6 := v12 + 1
            ELSE
                r6 := v12
            END;
            ExtractCC (path, 1, v12, big136);
            ConcatCC ("sdisc ", big136, big136);
            result := CallCLI (big136);
            IF result < 0 THEN
                CopyCC (Text, Systems [Current].Selected^);
                RETURN result
            END;
            IF r6 # v12 THEN
                ExtractCC (path, r6, LengthC (path), path)
            ELSE
                RETURN result
            END
        END;
        IF path [0] = "&" THEN
            IF v12 = 0 THEN
                result := CallCLI ("dir");
                IF result < 0 THEN
                    RETURN result
                END
            END;
            ExtractCC (path, 2, LengthC (path), path);
            IF path [0] = 0C THEN
                RETURN 0
            END
        END
    END;
    ConcatCC ("dir ", path, big136);
    RETURN CallCLI (big136)
END SelectDirectory;

(* The name of the disc that is used if none is given. Acorn: 07FAA *)
PROCEDURE GetRoot (VAR path : ARRAY OF CHAR);
BEGIN
    IF Current = NFS THEN
        IF CurrentServer # NIL THEN
            ConcatCC (Colon, CurrentServer^.Disc, path)
        ELSE
            path [0] := 0C
        END
    ELSE
        CopyCC (":0", path)
    END
END GetRoot;

(* Selects a directory, if it isn't selected already, by the shortest way. Acorn: 07FED *)
PROCEDURE GoToDirectory (path : ARRAY OF CHAR; writing, ofExtension : BOOLEAN) : INTEGER;
VAR
    big136 : PathName;
    big136x : PathName;
    i : CARDINAL;
    length : CARDINAL;
    result : INTEGER;
    v24 : CARDINAL;
    buffer : ARRAY [0..1] OF CHAR;
    r6 : INTEGER;
    v36 : PathRelation;
    r5 : CARDINAL;
    v44 : CARDINAL;
    r4 : CARDINAL;
    block : OSFileArray;
BEGIN
    CopyCC (Systems [Current].Selected^, big136x);
    IF Current = DFS THEN
        i := 0;
        v24 := LengthC (path);
        buffer := ".$";
        IF FindC (path, ".", i) AND (path [v24 - 1] # "&") THEN
            buffer [1] := path [v24 - 1]
        END;
        IF (v24 > 6) OR (v24 > 4) AND (path [4] # ".") THEN
            RETURN FileErrorAbout (DirectoryNotFound, path)
        END;
        IF i # v24 THEN
            path [i] := 0C
        END;
        INC (i);
        ConcatCC (path, buffer, big136);
        IF big136 [i] # "$" THEN
            result := SelectDirectory (Dollar)
        END;
        IF (big136 [i] # "$") AND NOT ofExtension AND writing AND (Catalogue (5, big136, block)
            # 2) THEN
            r6 := FileErrorAbout (NotADirectory, big136)
        ELSE
            r6 := SelectDirectory (big136)
        END;
        IF r6 >= 0 THEN
            CopyCC (big136, Systems [DFS].Selected^)
        ELSE
            CopyCC (Text, big136x)
        END
    ELSE
        r4 := ComparePaths (Systems [Current].Selected^, path, v36, v44);
        IF v36 = Same THEN
            RETURN 0
        END;
        CopyCC (path, Systems [Current].Selected^);
        IF Current # NFS THEN
            IF EqualIgnoringCase (path, Previous^) THEN
                CopyCC (big136x, Previous^);
                RETURN CallCLI ("back")
            END;
            CopyCC (big136x, Previous^)
        END;
        big136 [0] := 0C;
        r5 := 0;
        IF (v36 = Elsewhere) AND (r4 # 0) THEN
            IF Current = NFS THEN
                r4 := 0
            ELSE
                big136 [0] := "^";
                big136 [1] := 0C;
                i := r4;
                r5 := 1;
                WHILE FindC (big136x, ".", i) DO
                    INC (r5);
                    INC (i);
                    ConcatCC (big136, ".^", big136)
                END
            END
        END;
        i := LengthC (path);
        IF i <= r4 THEN
            IF (Current # NFS) AND (v44 <= r5 + 1) THEN
                ExtractCC (path, 3, i, big136)
            END
        ELSE
            IF r5 # 0 THEN
                IF v44 < r5 + 1 THEN
                    ExtractCC (path, 3, r4, big136)
                ELSE
                    ConcatCC (big136, Dot, big136)
                END
            END;
            ExtractCC (path, r4, i, path);
            ConcatCC (big136, path, big136)
        END;
        r6 := SelectDirectory (big136);
        IF (r6 < 0) AND writing AND ofExtension THEN
            length := LengthC (big136);
            i := length;
            WHILE (length # 0) AND (big136 [length] # ".") DO
                DEC (length)
            END;
            IF length # 0 THEN
                ExtractCC (big136, length + 1, i, path)
            ELSE
                CopyCC (big136, path)
            END;
            big136 [length] := 0C;
            IF Current IN SystemSet {ADFS, WDFS} THEN
                CopyCC (Text, Previous^)
            END;
            IF length # 0 THEN
                r6 := SelectDirectory (big136)
            ELSE
                r6 := 0
            END;
            IF r6 >= 0 THEN
                ConcatCC ("cdir ", path, big136);
                r6 := CallCLI (big136);
                IF r6 >= 0 THEN
                    r6 := SelectDirectory (path)
                END
            END;
            IF r6 < 0 THEN
                CopyCC (Text, big136x)
            END
        END
    END;
    IF r6 < 0 THEN
        IF (Current = NFS) AND (r4 = 0) THEN
            CopyCC (Text, Systems [Current].Selected^)
        ELSE
            CopyCC (big136x, Systems [Current].Selected^);
            IF Current IN SystemSet {ADFS, WDFS} THEN
                CopyCC (Text, Previous^)
            END
        END
    END;
    RETURN r6
END GoToDirectory;

(* Makes the whole path of a file from the name that was given. Acorn: 0866E *)
PROCEDURE MakePath (name : ARRAY OF CHAR; VAR path : ARRAY OF CHAR; VAR hadExtension : BOOLEAN);
VAR
    r7 : CHAR;
    big164 : FullName;
    unused12 : CARDINAL;
    v16 : CARDINAL;
    unused20 : CARDINAL;
    unused24 : CARDINAL;

    (* Changes "dir.name-ext" to the file that it stands for. Acorn: 0842F *)
    PROCEDURE ReplaceExtension (VAR path : ARRAY OF CHAR);
    VAR
            length : CARDINAL;
            v8 : CARDINAL;
            buffer : ARRAY [0..50] OF CHAR;
            big32 : ARRAY [0..30] OF CHAR;
            big32x : ARRAY [0..30] OF CHAR;
            big32xx : ARRAY [0..30] OF CHAR;
            big4 : ARRAY [0..3] OF CHAR;
            big164 : ARRAY [0..163] OF CHAR;
            unused : CARDINAL;
    BEGIN
            length := LengthC (path) + 1;
            REPEAT
                DEC (length)
            UNTIL (length = 0) OR (path [length] = "-");
            IF (path [length] = "-") AND PanosNames THEN
                ExtractCC (path, length + 1, LengthC (path), big4);
                hadExtension := big4 [0] # 0C;
                IF (Current = DFS) OR AllLikeDFS THEN
                    ConcatCC ("File$", SystemPart, buffer);
                    ConcatCC (buffer, ":-", buffer);
                    ConcatCC (buffer, big4, buffer);
                    IF GetGlobalString (big32, v8, buffer) < 0 THEN
                        ConcatCC ("File$-", big4, buffer);
                        IF GetGlobalString (big32, v8, buffer) < 0 THEN
                            hadExtension := FALSE;
                            RETURN
                        END
                    END;
                    SplitAtChar ("-", FALSE, big32, big32x, big32xx)
                ELSE
                    big32xx [0] := 0C;
                    IF big4 [0] # 0C THEN
                        ConcatCC (Underline, big4, big32x);
                        ConcatCC (big32x, Dot, big32x)
                    ELSE
                        big32x [0] := 0C
                    END
                END;
                path [length] := 0C
            ELSE
                hadExtension := FALSE;
                RETURN
            END;
            INC (length);
            REPEAT
                DEC (length)
            UNTIL (length = 0) OR (path [length] = ".");
            IF path [length] = "." THEN
                INC (length);
                ExtractCC (path, length, LengthC (path), big164)
            ELSE
                CopyCC (path, big164)
            END;
            path [length] := 0C;
            ConcatCC (path, big32x, path);
            ConcatCC (path, big164, path);
            IF big32xx [0] # 0C THEN
                ConcatCC (path, big32xx, path)
            END
    END ReplaceExtension;

BEGIN
    CopyCC (name, path);
    ReplaceExtension (path);
    r7 := path [0];
    IF r7 = "$" THEN
        IF Systems [Current].Default^ [0] = "&" THEN
            GetRoot (big164)
        ELSE
            v16 := 0;
            IF FindC (Systems [Current].Default^, ".", v16) THEN
            END;
            ExtractCC (Systems [Current].Default^, 0, v16, big164)
        END;
        ConcatCC (big164, Dot, big164);
        ConcatCC (big164, path, path)
    ELSIF r7 = "@" THEN
        ExtractCC (path, 1, LengthC (path), path);
        ConcatCC (Systems [Current].Default^, path, path)
    ELSIF r7 = "&" THEN
        GetRoot (big164);
        ConcatCC (big164, Dot, big164);
        IF Current # NFS THEN
            path [0] := "$"
        END;
        ConcatCC (big164, path, path)
    ELSIF r7 = ":" THEN
        r7 := path [1];
        IF (Current # NFS) AND OneDrive AND ((r7 = "1") OR (r7 = "3") OR (r7 = "5")) THEN
            DEC (path [1])
        END;
        v16 := 0;
        IF FindC (path, ".", v16) THEN
            IF path [v16 + 1] = "&" THEN
                IF Current # NFS THEN
                    path [v16 + 1] := "$"
                END
            ELSIF path [v16 + 1] = "$" THEN
            ELSE
                ExtractCC (path, v16, LengthC (path), big164);
                path [v16] := 0C;
                ConcatCC (path, ".$", path);
                ConcatCC (path, big164, path)
            END
        ELSE
            ConcatCC (path, ".$", path)
        END
    ELSIF LengthC (path) # 0 THEN
        ConcatCC (Systems [Current].Default^, Dot, big164);
        ConcatCC (big164, path, path)
    ELSE
        CopyCC (Systems [Current].Default^, path)
    END;
    RemoveCarets (path)
END MakePath;

(* Takes the last part off a path. Acorn: 0890A *)
PROCEDURE SplitLeaf (VAR path, leaf : ARRAY OF CHAR);
VAR
    i : CARDINAL;
    r6 : CARDINAL;
    j : CARDINAL;
    v16 : CARDINAL;
BEGIN
    r6 := 0;
    v16 := 0;
    WHILE FindC (path, ".", v16) DO
        INC (v16);
        r6 := v16
    END;
    j := 0;
    FOR i := r6 TO v16 DO
        leaf [j] := path [i];
        INC (j)
    END;
    path [r6 - 1] := 0C
END SplitLeaf;

(* Acorn: 08954 *)
PROCEDURE DeleteIfEmpty (directory : ARRAY OF CHAR);
VAR
    big16 : LeafName;
    result : INTEGER;
    big8 : FileHandle;
    block : OSFileArray;
    big12 : TransferBlock;
    buffer : ARRAY [0..15] OF CHAR;
    big164 : FullName;
BEGIN
    IF Current # DFS THEN
        big8.Number := Systems [Current].Number;
        big8.Server := NIL;
        big12 [2] := 0;
        big12 [0] := ADR (buffer);
        big12 [1] := 1;
        result := Transfer (8, big8, big12);
        IF big12 [1] = 1 THEN
            CopyCC (directory, big164);
            SplitLeaf (directory, big16);
            IF GoToDirectory (directory, FALSE, FALSE) >= 0 THEN
                IF (Current # NFS) AND EqualIgnoringCase (big164, Previous^) THEN
                    CopyCC (Text, Previous^)
                END;
                block [3] := 0;
                result := Catalogue (4, big16, block);
                result := Catalogue (6, big16, block)
            END
        END
    END
END DeleteIfEmpty;

(* Acorn: 08A4F *)
PROCEDURE IsDFSDirectory (name : ARRAY OF CHAR) : BOOLEAN;
VAR
    ch : CHAR;
    result : INTEGER;
    big12 : TransferBlock;
    buffer : ARRAY [0..11] OF CHAR;
    big8 : FileHandle;
    r4 : INTEGER;
BEGIN
    IF Current # DFS THEN
        RETURN FALSE
    END;
    IF name [0] = 0C THEN
        RETURN FALSE
    END;
    IF name [0] = 0C THEN
        RETURN FALSE
    END;
    IF Systems [DFS].Selected^ [LengthC (Systems [DFS].Selected^) - 1] # "$" THEN
        RETURN FALSE
    END;
    IF name [1] # 0C THEN
        RETURN FALSE
    END;
    ch := name [0];
    IF (ch = "$") OR (ch = "&") THEN
        RETURN TRUE
    END;
    result := SelectDirectory (name);
    big8.Number := 4;
    big8.Server := NIL;
    big12 [2] := 0;
    big12 [0] := ADR (buffer [0]);
    big12 [1] := 1;
    r4 := Transfer (8, big8, big12);
    result := SelectDirectory ("$ ");
    IF (r4 >= 0) AND (big12 [1] # 1) THEN
        RETURN TRUE
    END;
    RETURN FALSE
END IsDFSDirectory;

(* With one drive, the other side of a disc (drives 1, 3 and 5) is not used. Acorn: 08B1B *)
PROCEDURE UseOneDrive (one : BOOLEAN);
VAR
    r7 : FilingSystem;
BEGIN
    IF one THEN
        OneDrive := TRUE;
        r7 := DFS;
        LOOP
            IF Systems [r7].Default # NIL THEN
                IF (Systems [r7].Default^ [0] = ":") AND (ORD (Systems [r7].Default^ [1]) MOD 2 #
                    0) THEN
                    DEC (Systems [r7].Default^ [1]);
                    Systems [r7].Default^ [2] := ".";
                    Systems [r7].Default^ [3] := "$";
                    Systems [r7].Default^ [4] := 0C
                END;
                IF (Systems [r7].Selected^ [0] = ":") AND (ORD (Systems [r7].Selected^ [1]) MOD 2
                    # 0) THEN
                    CopyCC (Text, Systems [r7].Selected^)
                END
            END;
            IF r7 = DFS THEN
                r7 := ADFS
            ELSE
                EXIT
            END
        END
    ELSE
        OneDrive := FALSE
    END
END UseOneDrive;

(* Acorn: 08D5B *)
PROCEDURE HostDriver (operation : DeviceOperation; name, data : ARRAY OF CHAR;
                      interface : DevInterfaceP) : INTEGER;
VAR
    r6 : INTEGER;
    v8 : INTEGER;
    big16 : OSFileArray;
    big8 : TimeStamp;
    r5 : CARDINAL;
    v24 : BOOLEAN;
    v28 : BOOLEAN;
    big16x : LeafName;
    big164 : FullName;
    v40 : CARDINAL;
    r4 : ServerPtr;
    big8x : FileHandle;
    big32 : ARRAY [0..30] OF CHAR;
    v56 : FilingSystem;
    v60 : CARDINAL;
    v64 : CARDINAL;
    unused68 : CARDINAL;
    v72 : PathRelation;

    (* Acorn: 08BDC *)
    PROCEDURE FullServerName (server : ServerPtr; VAR name : ARRAY OF CHAR);
    VAR
            result : INTEGER;
            v8 : CARDINAL;
            buffer : ARRAY [0..21] OF CHAR;
    BEGIN
            result := CardinalToString (name, v8, ORD (server^.Station [2]), 10);
            ConcatCC ("nfs#", name, name);
            ConcatCC (name, Dot, name);
            result := CardinalToString (buffer, v8, ORD (server^.Station [1]), 10);
            ConcatCC (name, buffer, name);
            ConcatCC (name, CurrentServer^.Library, name);
            ConcatCC (name, Colon, name)
    END FullServerName;

    (* Is there such a filing system in the BBC Micro? Acorn: 08C8B *)
    PROCEDURE IsPresent (file : FileHandle) : BOOLEAN;
    VAR
            r7 : CARDINAL;
            result : INTEGER;
            v12 : CARDINAL;
            r5 : BOOLEAN;
            r4 : CARDINAL;
    BEGIN
            r7 := file.Number MOD 256;
            result := TKCALL (12, 0, 0);
            r4 := REGISTER (1);
            IF r4 = r7 THEN
                r5 := TRUE
            ELSE
                result := TKCALL (6, 143, 18, r7);
                result := TKCALL (12, 0, 0);
                v12 := REGISTER (1);
                r5 := v12 = r7
            END;
            RETURN r5
    END IsPresent;

    (* Acorn: 08CFE *)
    PROCEDURE Allocate (VAR place : ADDRESS; size : CARDINAL);
    BEGIN
            IF SystemAllocate (place, size) < 0 THEN
                InitialisationFails (FilingText, "Insufficient memory")
            END
    END Allocate;

    (* Acorn: 08D24 *)
    PROCEDURE GiveName (name : ARRAY OF CHAR; VAR to : STRING) : INTEGER;
    VAR
            length : CARDINAL;
    BEGIN
            length := LengthC (name);
            IF length > to.Length THEN
                RETURN NoRoomForResult (FileFacility)
            END;
            CopyCC (name, to.Data^);
            to.Length := length;
            RETURN 0
    END GiveName;

BEGIN
    CopyCC (name, Device);
    CopyCC (data, Path);
    v40 := 0;
    IF FindC (name, "#", v40) THEN
        ExtractCC (name, v40 + 1, LengthC (name), big32);
        name [v40] := 0C;
        v40 := 0;
        IF FindC (big32, "/", v40) THEN
            big32 [v40] := " "
        END
    ELSE
        big32 [0] := 0C
    END;
    v56 := FindFilingSystem (name);
    CopyCC (Systems [v56].Name, SystemPart);
    big8x.Number := Systems [v56].Number;
    big8x.Server := NIL;
    IF operation = DevAdd THEN
        Current := v56
    ELSE
        UseFilingSystem (big8x)
    END;
    IF Current = NFS THEN
        IF operation IN OperationSet {DevAdd, DevLogon} THEN
        ELSE
            IF (big32 [0] = 0C) AND (operation = DevLogoff) THEN
                CopyCC (data, big32)
            END;
            r4 := CurrentServer;
            r6 := FindServer (big32, CurrentServer);
            IF r6 < 0 THEN
                RETURN r6
            END;
            IF r4 # CurrentServer THEN
                SaveServer (r4);
                UseServer (CurrentServer)
            END
        END
    ELSIF big32 [0] # 0C THEN
        RETURN FileErrorAbout (BadFSName, Device)
    END;
    r6 := 0;
    IF (operation = DevReadDirectoryNames) AND (Current = DFS) THEN
        MakePath (data, big164, v28);
        r6 := ReadNames (interface^.DirContents, big164)
    ELSE
        big16x [0] := 0C;
        IF operation IN OperationSet {DevAdd, DevRemove, DevRename, DevReadDirectory,
            DevCapabilities, DevFullPathName, DevLogon, DevLogoff} THEN
        ELSE
            MakePath (data, big164, v28);
            CASE operation OF
                DevReadDirectoryNames :
                    IF Current IN SystemSet {ADFS, WDFS} THEN
                        SplitLeaf (big164, big16x)
                    END
            |   DevDelete :
                    IF (Current IN SystemSet {ADFS, WDFS}) AND EqualIgnoringCase (big164,
                        Previous^) THEN
                        CopyCC (Text, Previous^)
                    END;
                    v40 := ComparePaths (big164, Systems [Current].Default^, v72, v64);
                    IF v72 # Elsewhere THEN
                        RETURN FileError (38)
                    END;
                    SplitLeaf (big164, big16x)
            |   DevSelectDirectory :
            ELSE
                SplitLeaf (big164, big16x)
            END;
            v24 := (operation IN OperationSet {DevSaveFile, DevCreateFile}) OR (operation =
                DevOpen) AND (interface^.Mode = OpenOut);
            r6 := GoToDirectory (big164, v24, v28);
            IF r6 < 0 THEN
                RETURN r6
            END
        END;
        CASE operation OF
            DevAdd :
                IF NOT IsPresent (big8x) THEN
                    r6 := FileErrorAbout (BadFSName, Device)
                ELSE
                    IF Systems [Current].Default # NIL THEN
                        RETURN 0
                    END;
                    IF Current = DFS THEN
                        v60 := 7
                    ELSE
                        v60 := 134
                    END;
                    WITH Systems [Current] DO
                        Allocate (Default, v60 * 2);
                        Selected := PathPtr (CARDINAL (Default) + v60);
                        CopyCC (Text, Selected^);
                        CopyCC (Ampersand, Default^)
                    END;
                    IF Current IN SystemSet {ADFS, WDFS} THEN
                        Allocate (Previous, 134);
                        CopyCC (Text, Previous^)
                    ELSIF Current = NFS THEN
                        Allocate (Spare [1], 936);
                        FOR r5 := 1 TO 3 DO
                            Spare [r5] := ServerPtr ((r5 - 1) * 312 + CARDINAL (Spare [1]));
                            Spare [r5]^.Selected [0] := 0C
                        END;
                        IF HasEconet () THEN
                            FindOwnNetwork;
                            IF IsSet () THEN
                            ELSE
                                SetTimeFromServer
                            END
                        END
                    END;
                    v8 := SetDirectory ()
                END
        |   DevRemove :
                IF SystemPart [0] # 0C THEN
                    r6 := GoToDirectory (Systems [Current].Default^, FALSE, FALSE);
                    big8x.Number := Systems [DefaultSystem].Number;
                    big8x.Server := DefaultServer;
                    UseFilingSystem (big8x)
                END
        |   DevCapabilities :
                WITH interface^.Capabilities DO
                    Operations := OperationBitsSet{OPMedia, OPInput, OPOutput, OPUpdate, OPSeek};
                    IF EqualIgnoringCase (name, "DFS") THEN
                        LeafNameLength := 7
                    ELSE
                        LeafNameLength := 10
                    END;
                    DeviceWidth := 0;
                    DeviceHeight := 0;
                    Reserved1 := 1
                END
        |   DevReadDirectory :
                IF (DefaultSystem = NFS) AND (DefaultServer # NIL) THEN
                    FullServerName (DefaultServer, big164)
                ELSE
                    ConcatCC (name, Colon, big164)
                END;
                ConcatCC (big164, Systems [Current].Default^, big164);
                r6 := GiveName (big164, interface^.DirName)
        |   DevGetInformation :
                WITH interface^.Information DO
                    r6 := GetCatalogue (big16, TimeStamp, big16x);
                    IF r6 >= 0 THEN
                        Type := CARDINAL (r6);
                        LoadAddress := big16 [0];
                        ExecAddress := big16 [1];
                        Size := big16 [2];
                        Access := BITSET (big16 [3])
                    END
                END
        |   DevSetInformation :
                WITH interface^.Information DO
                    big16 [0] := CARDINAL (LoadAddress);
                    big16 [1] := CARDINAL (ExecAddress);
                    big16 [2] := CARDINAL (Size);
                    big16 [3] := CARDINAL (Access);
                    r6 := SetCatalogue (big16x, big16, TimeStamp)
                END
        |   DevCreateFile :
                r6 := GetCatalogue (big16, big8, big16x);
                IF (r6 = 1) OR (r6 = 2) AND NOT v28 AND IsDFSDirectory (big16x) THEN
                    r6 := NamedError (FileAlreadyExists)
                ELSE
                    r6 := BinaryTime (big8);
                    IF r6 < 0 THEN
                    ELSE
                        AddressesOfStamp (big16 [0], big16 [1], big8)
                    END;
                    IF r6 < 0 THEN
                        big16 [0] := 0;
                        big16 [1] := 0
                    END;
                    big16 [2] := 0;
                    big16 [3] := interface^.FileSize;
                    r6 := Catalogue (0, big16x, big16)
                END
        |   DevCreateDirectory :
                IF Current # DFS THEN
                    ConcatCC ("cdir ", big16x, big164);
                    r6 := CallCLI (big164)
                ELSE
                    r6 := FileError (31)
                END
        |   DevSaveFile :
                v8 := BinaryTime (big8);
                AddressesOfStamp (big16 [0], big16 [1], big8);
                big16 [2] := CARDINAL (interface^.Buffer.Data);
                big16 [3] := CARDINAL (interface^.Buffer.Data) + interface^.Buffer.Length;
                r6 := Catalogue (0, big16x, big16)
        |   DevDelete :
                r6 := Catalogue (6, big16x, big16);
                IF (r6 >= 0) AND v28 THEN
                    DeleteIfEmpty (big164)
                END
        |   DevLoadFile :
                r6 := LoadTheFile (big16x, interface^.Buffer.Length, CARDINAL
                    (interface^.Buffer.Data))
        |   DevOpen :
                r6 := OpenStream (interface^.Mode, big16x, interface^.StreamRef)
        |   DevSelectDirectory :
                DefaultSystem := Current;
                IF Current = NFS THEN
                    DefaultServer := CurrentServer
                END;
                CopyCC (Systems [Current].Selected^, Systems [Current].Default^)
        |   DevFullPathName :
                MakePath (data, big164, v28);
                IF (Current = NFS) AND (CurrentServer # NIL) THEN
                    FullServerName (CurrentServer, big32);
                    ConcatCC (big32, big164, big164)
                ELSE
                    ConcatCC (Colon, big164, big164);
                    ConcatCC (SystemPart, big164, big164)
                END;
                r6 := GiveName (big164, interface^.PhysicalName)
        |   DevRename :
                r6 := Rename (data, interface^.NewName.Data^)
        |   DevReadDirectoryNames :
                r6 := ReadNames (interface^.DirContents, big16x)
        |   DevLogon :
                IF Current = NFS THEN
                    ConcatCC (big32, "  ", big164);
                    ConcatCC (big164, data, big164);
                    ConcatCC ("i am ", big164, big164);
                    SaveServer (CurrentServer);
                    r4 := CurrentServer;
                    r6 := CallCLI (big164);
                    IF r6 < 0 THEN
                        ConcatCC ("i am ", data, big164);
                        r6 := CallCLI (big164)
                    END;
                    IF r6 >= 0 THEN
                        r6 := SetDirectory ();
                        IF r6 >= 0 THEN
                            SaveServer (CurrentServer);
                            UseServer (r4);
                            IF r4 # NIL THEN
                                CurrentServer := r4
                            END
                        END
                    END
                END
        |   DevLogoff :
                IF Current IN SystemSet {NFS, ADFS, WDFS} THEN
                    r6 := CallCLI ("bye");
                    IF r6 >= 0 THEN
                        CopyCC (Ampersand, Systems [Current].Selected^);
                        CopyCC (Ampersand, Systems [Current].Default^);
                        IF (Current = NFS) AND (CurrentServer # NIL) THEN
                            IF CurrentServer = Servers THEN
                                Servers := CurrentServer^.Next
                            ELSE
                                r4 := Servers;
                                WHILE r4^.Next # CurrentServer DO
                                    r4 := r4^.Next
                                END;
                                r4^.Next := CurrentServer^.Next
                            END;
                            DefaultServer := Servers;
                            UseServer (DefaultServer);
                            DisposeServer (CurrentServer);
                            CurrentServer := DefaultServer
                        END
                    END
                END
        ELSE
            r6 := IOError (IllegalOperation)
        END
    END;
    RETURN r6
END HostDriver;

(* Makes a time from the date that the Econet file server keeps. Acorn: 09641 *)
PROCEDURE StampOfDate (VAR stamp : TimeStamp; date : CARDINAL) : INTEGER;
BEGIN
    RETURN BinaryTimeOfParts (stamp, CARDINAL (BITSET (date) * {20, 21, 22, 23}) DIV 100000H + 81,
        CARDINAL (BITSET (date) * {16, 17, 18, 19}) DIV 10000H, CARDINAL (BITSET (date) * {8, 9,
        10, 11, 12, 13, 14, 15}) DIV 256, 0, 0, 0, 0)
END StampOfDate;

(* Acorn: 0968A *)
PROCEDURE GetCatalogue (VAR block : OSFileArray; VAR stamp : TimeStamp; name : ARRAY OF CHAR) :
    INTEGER;
VAR
    r7 : BOOLEAN;
    result : INTEGER;
BEGIN
    r7 := FALSE;
    result := Catalogue (5, name, block);
    IF result < 0 THEN
        RETURN result
    END;
    IF Current = DFS THEN
        IF Extract (block [0], 16, 17) = 2 THEN
            stamp.MS := Extract (block [0], 8, 15);
            stamp.LS := 0;
            Insert (stamp.LS, 24, 31, Extract (block [0], 0, 7));
            Insert (stamp.LS, 6, 23, Extract (block [1], 0, 17));
            block [0] := 0FFFFFF00H + stamp.MS;
            block [1] := stamp.LS;
            r7 := TRUE
        END
    ELSIF block [0] DIV 256 = 0FFFFFFH THEN
        stamp.MS := block [0] MOD 256;
        stamp.LS := block [1];
        r7 := TRUE
    END;
    IF r7 AND ValidTimeStamp (stamp) THEN
    ELSIF (Current = NFS) AND (StampOfDate (stamp, block [3]) >= 0) THEN
    ELSE
        stamp.MS := 0;
        stamp.LS := 0
    END;
    RETURN result
END GetCatalogue;

(* Acorn: 0977C *)
PROCEDURE SetCatalogue (name : ARRAY OF CHAR; block : OSFileArray; stamp : TimeStamp) : INTEGER;
VAR
    result : INTEGER;
    big16 : OSFileArray;
    big8 : TimeStamp;
BEGIN
    IF (stamp.LS # 0) OR (stamp.MS # 0) THEN
        IF NOT ValidTimeStamp (stamp) THEN
            RETURN NamedError (BadDateStamp)
        END;
        IF (block [0] > 0FFFFFF00H) AND (block [0] < 0FFFFFFFFH) OR ((block [0] = 0) OR (block [0]
            = 0FFFFFFFFH)) AND ((block [1] = 0) OR (block [1] = 0FFFFFFFFH)) THEN
            IF NOT ValidTimeStamp (stamp) THEN
                RETURN NamedError (BadDateStamp)
            END;
            AddressesOfStamp (block [0], block [1], stamp)
        END
    END;
    big16 := block;
    result := Catalogue (2, name, big16);
    IF result >= 0 THEN
        big16 := block;
        result := Catalogue (3, name, big16);
        IF result >= 0 THEN
            big16 := block;
            result := Catalogue (4, name, big16)
        END
    END;
    RETURN result
END SetCatalogue;

(* Loads a file, a part at a time so that Escape works. Acorn: 0985B *)
PROCEDURE LoadTheFile (name : ARRAY OF CHAR; length : CARDINAL; start : CARDINAL) : INTEGER;
VAR
    result : INTEGER;
    v8 : INTEGER;
    v12 : CARDINAL;
    v16 : CARDINAL;
    v20 : CARDINAL;
    v24 : CARDINAL;
    r6 : CARDINAL;
    r5 : CARDINAL;
    block : OSFileArray;
BEGIN
    result := Catalogue (5, name, block);
    IF result < 0 THEN
        RETURN result
    END;
    v12 := block [2];
    IF v12 > length THEN
        RETURN NamedError (FileTooLargeForBuffer)
    END;
    IF (Current # NFS) OR (v12 <= 10240) THEN
    ELSE
        v20 := ADR (name [0]);
        v16 := LengthC (name);
        result := TKCALL (11, 64, v20, v16);
        v24 := REGISTER (1);
        IF result < 0 THEN
        ELSE
            r5 := v12;
            LOOP
                IF EscapeSeen THEN
                    result := EscapeError;
                    EXIT
                END;
                r6 := r5;
                IF r6 > 10240 THEN
                    r6 := 10240
                END;
                Register [0] := 15;
                Register [1] := 4;
                Register [2] := v24;
                Register [3] := start;
                Register [4] := r6;
                TKCall;
                result := INTEGER (Register [1]);
                IF result < 0 THEN
                    result := NamedBBCError (result);
                    EXIT
                ELSE
                    INC (start, r6);
                    DEC (r5, r6);
                    IF r5 = 0 THEN
                        EXIT
                    END
                END
            END;
            v8 := TKCALL (11, 0, v24);
            RETURN result
        END
    END;
    block [0] := start;
    block [1] := 0;
    RETURN Catalogue (255, name, block)
END LoadTheFile;

(* Gives a file the time now. Acorn: 09971 *)
PROCEDURE StampFile (name : ARRAY OF CHAR) : INTEGER;
VAR
    block : OSFileArray;
    v8 : CARDINAL;
    stamp : TimeStamp;
    result : INTEGER;
BEGIN
    result := BinaryTime (stamp);
    IF result < 0 THEN
        RETURN result
    ELSE
        AddressesOfStamp (block [0], v8, stamp);
        result := Catalogue (2, name, block);
        IF result < 0 THEN
            RETURN result
        END;
        block [1] := v8;
        RETURN Catalogue (3, name, block)
    END
END StampFile;

(* The BBC Micro has no place for a file's time, so it is kept in its addresses. Acorn: 099CB *)
PROCEDURE AddressesOfStamp (VAR load, exec : CARDINAL; stamp : TimeStamp);
BEGIN
    IF Current = DFS THEN
        load := 0;
        exec := 0;
        Insert (load, 16, 17, 2);
        Insert (load, 8, 15, Extract (stamp.MS, 0, 7));
        Insert (load, 0, 7, Extract (stamp.LS, 24, 31));
        Insert (exec, 0, 17, Extract (stamp.LS, 6, 23))
    ELSE
        load := Extract (stamp.MS, 0, 7) + 0FFFFFF00H;
        exec := stamp.LS
    END
END AddressesOfStamp;

(* Opens a file and makes a stream for it. Acorn: 09AF3 *)
PROCEDURE OpenStream (type : OpenType; name : ARRAY OF CHAR; stream : StreamBlockPtr) : INTEGER;
VAR
    big8 : FileHandle;
    r6 : INTEGER;
    r4 : CARDINAL;
    big16 : OSFileArray;
    v20 : CARDINAL;

    (* Acorn: 09A58 *)
    PROCEDURE Open () : INTEGER;
    VAR
            r7 : CARDINAL;
            length : CARDINAL;
            result : INTEGER;
            r5 : INTEGER;
    BEGIN
            length := LengthC (name);
            IF length = 0 THEN
                RETURN FileError (12)
            END;
            r5 := TKCALL (11, (ORD (type) + 1) * 64, ADR (name [0]), length);
            r7 := INTEGER (REGISTER (1));
            IF r5 < 0 THEN
                r7 := NamedBBCError (r7)
            ELSE
                big8.Server := NIL;
                IF Current = NFS THEN
                    big8.Server := CurrentServer
                END;
                big8.Number := CARDINAL (r7) * 256 + Systems [Current].Number;
                IF type = OpenOut THEN
                    result := StampFile (name)
                END
            END;
            RETURN r7
    END Open;

BEGIN
    IF Catalogue (5, name, big16) = 2 THEN
        RETURN NamedError (NotAFile)
    END;
    CASE type OF
        OpenIn, OpenUpdate :
            r6 := Open ()
    |   OpenOut :
            IF Current = DFS THEN
                r6 := Catalogue (6, name, big16)
            END;
            r6 := Open ()
    ELSE
        r6 := IOError (ImplementationFail)
    END;
    IF r6 >= 0 THEN
        WITH stream^ DO
            Proc := HostStream;
            OpenMode := type;
            Status := StreamStatus{};
            File := big8
        END;
        r6 := FileArguments (v20, 2, big8);
        IF r6 < 0 THEN
        ELSE
            r4 := v20;
            IF (type = OpenIn) AND (r4 <= 2048) AND NewBuffer (stream, r4) THEN
                r6 := LoadTheFile (name, stream^.Buffer.BufferSize, CARDINAL
                    (stream^.Buffer.Data));
                IF r6 < 0 THEN
                    DisposeBuffer (stream)
                END;
                stream^.Buffer.ValidBytes := r4;
                stream^.Status := stream^.Status + StreamStatus{UserFlag}
            ELSIF NOT NewBuffer (stream, 512) THEN
                r6 := IOError (NoWorkspace)
            END
        END;
        IF ((r6 < 0) OR (UserFlag IN stream^.Status)) AND (CloseFile (stream^.File) < 0) THEN
            Panic ("IO - Failed to close file")
        END
    END;
    RETURN r6
END OpenStream;

(* Acorn: 09C11 *)
PROCEDURE Rename (old, new : ARRAY OF CHAR) : INTEGER;
VAR
    result : INTEGER;
    r6 : CARDINAL;
    r5 : CARDINAL;
    v16 : CARDINAL;
    big136 : PathName;
    big136x : PathName;
    big136xx : PathName;
    big136xxx : PathName;
    buffer : ARRAY [0..255] OF CHAR;
    big4 : ARRAY [0..1] OF CHAR;
    big4x : ARRAY [0..1] OF CHAR;
    v48 : PathRelation;
    v52 : CARDINAL;
    v56 : BOOLEAN;
    v60 : BOOLEAN;
    block : OSFileArray;
BEGIN
    MakePath (old, big136, v56);
    MakePath (new, big136x, v60);
    r6 := ComparePaths (big136, big136x, v48, v52);
    IF r6 = 0 THEN
        RETURN FileError (13)
    END;
    IF v48 = Inside THEN
        RETURN FileError (33)
    END;
    IF (v48 = Elsewhere) AND (r6 = LengthC (big136x) + 1) THEN
        RETURN NamedError (RenameAsDirectory)
    END;
    ExtractCC (big136, r6, LengthC (big136), big136xx);
    ExtractCC (big136x, r6, LengthC (big136x), big136xxx);
    big4 [0] := "$";
    big4 [1] := 0C;
    big4x [0] := "&";
    big4x [1] := 0C;
    IF EqualIgnoringCase (big136xx, big4) OR EqualIgnoringCase (big136xx, big4x) OR
        EqualIgnoringCase (big136xxx, big4) OR EqualIgnoringCase (big136xxx, big4x) THEN
        RETURN FileError (32)
    END;
    ExtractCC (big136, 0, r6 - 1, buffer);
    result := GoToDirectory (buffer, FALSE, FALSE);
    IF result < 0 THEN
        RETURN result
    END;
    result := Catalogue (5, big136xx, block);
    IF result < 0 THEN
        RETURN result
    ELSE
        IF result = 2 THEN
            v16 := 0;
            IF FindC (new, "-", v16) THEN
                RETURN FileErrorAbout (EmbeddedSpecialCharacter, new)
            END
        END;
        r6 := ComparePaths (big136, Systems [Current].Default^, v48, v52);
        IF v48 # Elsewhere THEN
            RETURN FileError (37)
        END;
        r6 := ComparePaths (big136, Systems [Current].Selected^, v48, v52);
        IF v48 # Elsewhere THEN
            CopyCC (Text, Systems [Current].Selected^)
        END;
        ConcatCC ("rename ", big136xx, buffer);
        ConcatCC (buffer, "  ", buffer);
        ConcatCC (buffer, big136xxx, buffer);
        result := CallCLI (buffer);
        IF (result < 0) AND v60 AND (Current # DFS) THEN
            v16 := 0;
            r5 := 0;
            WHILE FindC (big136xxx, ".", v16) DO
                r5 := v16;
                INC (v16)
            END;
            ExtractCC (big136xxx, 0, r5, big136xxx);
            ConcatCC ("cdir ", big136xxx, big136xxx);
            IF CallCLI (big136xxx) >= 0 THEN
                result := CallCLI (buffer)
            END
        END;
        IF (result >= 0) AND v56 AND (Current # DFS) THEN
            SplitLeaf (big136, big136xx);
            IF GoToDirectory (big136, FALSE, FALSE) >= 0 THEN
                DeleteIfEmpty (big136)
            END
        END;
        RETURN result
    END
END Rename;

(* Makes a list of all that is in a directory. Acorn: 0A60F *)
PROCEDURE ReadNames (VAR entries : DirEntryPtr; path : ARRAY OF CHAR) : INTEGER;
VAR
    big12 : ARRAY [0..11] OF CHAR;
    big12x : ARRAY [0..11] OF CHAR;
    result : INTEGER;
    big8 : ARRAY [0..7] OF CHAR;

    (* Acorn: 09F50 *)
    PROCEDURE AddEntry (VAR list : DirEntryPtr; name : ARRAY OF CHAR) : INTEGER;
    VAR
            result : INTEGER;
            v8 : DirEntryPtr;
    BEGIN
            result := SystemAllocate (v8, 48);
            IF result < 0 THEN
                Insert (result, 20, 27, ORD (FileFacility));
                RETURN result
            END;
            WITH v8^ DO
                Next := list;
                CopyCC (name, Name)
            END;
            list := v8;
            RETURN 0
    END AddEntry;

    (* The directory itself is a file, "", that can be read. Acorn: 09F9B *)
    PROCEDURE ReadADFS () : INTEGER;
    VAR
            result : INTEGER;
            v8 : INTEGER;
            v12 : INTEGER;
            v16 : CARDINAL;
            i : CARDINAL;
            r5 : BITSET;
            v28 : ADFSName;
            v32 : VectorRef;
            big8 : FileHandle;
            big12 : TransferBlock;
            ch : CHAR;
            v48 : BOOLEAN;
            buffer : ARRAY [0..3027] OF CHAR;
    BEGIN
            v8 := TKCALL (11, 64, ADR (path [0]), LengthC (path));
            result := INTEGER (REGISTER (1));
            IF v8 < 0 THEN
                RETURN NamedBBCError (result)
            END;
            big8.Server := NIL;
            big8.Number := result * 256 + 8;
            big12 [0] := ADR (buffer);
            big12 [1] := 3000;
            big12 [2] := 0;
            v12 := Transfer (3, big8, big12);
            v12 := CloseFile (big8);
            v16 := 1;
            v28 := ADFSName (ADR (buffer) + 5);
            WHILE v28^ [0] # 0C DO
                r5 := BITSET {};
                v48 := FALSE;
                i := 0;
                LOOP
                    ch := v28^ [i];
                    IF 7 IN BITSET (ORD (ch)) THEN
                        IF i <= 3 THEN CASE i OF
                            3 :
                                v48 := TRUE
                        |   2 :
                                r5 := r5 + BITSET {3, 7}
                        |   1 :
                                r5 := r5 + BITSET {1, 5}
                        |   0 :
                                r5 := r5 + BITSET {0, 4}
                        END END;
                        DEC (ch, 128);
                        v28^ [i] := ch
                    END;
                    IF (ch = 15C) OR (ch = " ") THEN
                        v28^ [i] := 0C;
                        IF i >= 3 THEN
                            EXIT
                        END
                    END;
                    INC (i);
                    IF i = 10 THEN
                        EXIT
                    END
                END;
                result := AddEntry (entries, v28^);
                IF result < 0 THEN
                    RETURN result
                END;
                v32 := VectorRef (CARDINAL (v28) + 10);
                WITH entries^.Info DO
                    dir := v48;
                    params [0] := v32^ [0];
                    params [1] := v32^ [1];
                    params [2] := v32^ [2];
                    params [3] := CARDINAL (r5);
                    IF (0FFFFFF00H < params [0]) AND (params [0] < 0FFFFFFFFH) THEN
                        stamp.MS := params [0] MOD 256;
                        stamp.LS := params [1]
                    ELSE
                        stamp.MS := 0;
                        stamp.LS := 0
                    END
                END;
                v28 := ADFSName (CARDINAL (v28) + 26);
                INC (v16)
            END;
            RETURN 0
    END ReadADFS;

    (* Reads the catalogue of the disc. Acorn: 0A14B *)
    PROCEDURE ReadDFS () : INTEGER;
    VAR
            i : CARDINAL;
            j : CARDINAL;
            length : CARDINAL;
            v20 : CARDINAL;
            v24 : CARDINAL;
            ch : CHAR;
            v32 : CHAR;
            v36 : CHAR;
            v40 : CARDINAL;
            v44 : BOOLEAN;
            v48 : LetterPtr;
            v52 : LetterPtr;
            buffer : ARRAY [0..1] OF CHAR;
            big512 : DFSCatalogue;
            result : INTEGER;
    BEGIN
            result := MoveSectors (FALSE, ORD (path [1]) - 48, 0, 2, ADR (big512));
            IF result < 0 THEN
                RETURN result
            END;
            v52 := NIL;
            length := LengthC (path);
            ch := CapitalCh (path [length - 1]);
            i := 1;
            WHILE (i <= 31) AND (big512 [0].Files [i] [0] # 0C) AND (result >= 0) DO
                v40 := ORD (big512 [0].Files [i] [7]);
                v32 := CHAR (CARDINAL (BITSET (v40) * {0..6}));
                v36 := CapitalCh (v32);
                IF v36 = ch THEN
                    IF 7 IN BITSET (v40) THEN
                        v24 := 11
                    ELSE
                        v24 := 3
                    END;
                    j := 6;
                    WHILE big512 [0].Files [i] [j] = " " DO
                        DEC (j)
                    END;
                    big512 [0].Files [i] [j + 1] := 0C;
                    result := AddEntry (entries, big512 [0].Files [i]);
                    IF result >= 0 THEN
                        WITH entries^.Info DO
                            dir := FALSE;
                            v20 := ORD (big512 [1].Files [i] [Mixed]);
                            params [0] := ORD (big512 [1].Files [i] [LoadHigh]) * 256 + CARDINAL
                                (BITSET (v20) * {2, 3}) * 4000H + ORD (big512 [1].Files [i]
                                [LoadLow]);
                            IF BITSET (params [0]) * {16, 17} = {16, 17} THEN
                                params [0] := CARDINAL (BITSET (params [0]) + {18..31})
                            END;
                            params [1] := ORD (big512 [1].Files [i] [ExecHigh]) * 256 + CARDINAL
                                (BITSET (v20) * {6, 7}) * 400H + ORD (big512 [1].Files [i]
                                [ExecLow]);
                            IF BITSET (params [1]) * {16, 17} = {16, 17} THEN
                                params [1] := CARDINAL (BITSET (params [1]) + {18..31})
                            END;
                            params [2] := ORD (big512 [1].Files [i] [LengthHigh]) * 256 +
                                CARDINAL
                                (BITSET (v20) * {4, 5}) * 1000H + ORD (big512 [1].Files [i]
                                [LengthLow]);
                            params [3] := v24;
                            IF BITSET (v20) * {2, 3} = {3} THEN
                                stamp.MS := ORD (big512 [1].Files [i] [LoadHigh]);
                                stamp.LS := ORD (big512 [1].Files [i] [LoadLow]) * 1000000H +
                                    params
                                    [1] MOD 40000H * 64;
                                params [0] := 0FFFFFF00H + stamp.MS;
                                params [1] := stamp.LS
                            ELSE
                                stamp.MS := 0;
                                stamp.LS := 0
                            END
                        END
                    END
                ELSIF ch = "$" THEN
                    v48 := v52;
                    v44 := FALSE;
                    WHILE (v48 # NIL) AND NOT v44 DO
                        IF v36 = v48^.Name THEN
                            v44 := TRUE
                        ELSE
                            v48 := v48^.Next
                        END
                    END;
                    IF NOT v44 THEN
                        result := SystemAllocate (v48, 8);
                        IF result < 0 THEN
                            RETURN result
                        END;
                        v48^.Next := v52;
                        v52 := v48;
                        v48^.Name := v36;
                        buffer [0] := v32;
                        buffer [1] := 0C;
                        result := AddEntry (entries, buffer);
                        IF result < 0 THEN
                            RETURN result
                        END;
                        WITH entries^.Info DO
                            dir := TRUE;
                            params [0] := 0;
                            params [1] := 0;
                            params [2] := 0;
                            params [3] := 0;
                            stamp.MS := 0;
                            stamp.LS := 0
                        END
                    END
                END;
                INC (i)
            END;
            RETURN result
    END ReadDFS;

    (* Acorn: 0A45E *)
    PROCEDURE ReadNFS () : INTEGER;
    VAR
            unused : CARDINAL;
            v8 : CARDINAL;
            r6 : BITSET;
            v16 : CARDINAL;
            v20 : CARDINAL;
            v24 : CARDINAL;
            v28 : CARDINAL;
            r5 : BITSET;
            buffer : ARRAY [0..127] OF CHAR;
            big8 : TimeStamp;
            v44 : VectorRef;
            v48 : ADFSName;
    BEGIN
            v20 := 0;
            LOOP
                buffer [0] := 0C;
                buffer [1] := 20C;
                buffer [2] := 0C;
                buffer [3] := 3C;
                buffer [4] := 0C;
                buffer [5] := 0C;
                buffer [6] := 0C;
                buffer [7] := 0C;
                buffer [8] := CHAR (v20);
                buffer [9] := 4C;
                buffer [10] := 15C;
                result := TKCALL (7, 20, ADR (buffer [0]));
                IF result < 0 THEN
                    RETURN result
                END;
                v28 := ORD (buffer [4]);
                v8 := 6;
                v16 := v28;
                WHILE v16 # 0 DO
                    v48 := ADFSName (ADR (buffer [v8]));
                    v24 := 0;
                    IF FindC (v48^, " ", v24) THEN
                        v48^ [v24] := 0C
                    END;
                    result := AddEntry (entries, v48^);
                    IF result < 0 THEN
                        RETURN result
                    END;
                    v44 := VectorRef (ADR (buffer [v8 + 10]));
                    WITH entries^.Info DO
                        r5 := BITSET (v44^ [2]) * {0..23};
                        dir := 5 IN r5;
                        params [0] := v44^ [0];
                        params [1] := v44^ [1];
                        r6 := BITSET {};
                        IF 0 IN r5 THEN
                            r6 := r6 + BITSET {4, 6}
                        END;
                        IF 1 IN r5 THEN
                            r6 := r6 + BITSET {5}
                        END;
                        IF 2 IN r5 THEN
                            r6 := r6 + BITSET {0, 2}
                        END;
                        IF 3 IN r5 THEN
                            r6 := r6 + BITSET {1}
                        END;
                        IF 4 IN r5 THEN
                            r6 := r6 + BITSET {3, 7}
                        END;
                        params [3] := CARDINAL (r6);
                        v44 := VectorRef (ADR (buffer [v8 + 24]));
                        params [2] := CARDINAL (BITSET (v44^ [0]) * {0..23});
                        IF (0FFFFFF00H < params [0]) AND (params [0] < 0FFFFFFFFH) THEN
                            stamp.LS := params [1];
                            stamp.MS := params [0] MOD 256
                        ELSIF StampOfDate (big8, CARDINAL (r5)) >= 0 THEN
                            stamp := big8
                        ELSE
                            stamp.MS := 0;
                            stamp.LS := 0
                        END
                    END;
                    INC (v20);
                    DEC (v16);
                    INC (v8, 27)
                END;
                IF v28 < 4 THEN
                    EXIT
                END
            END;
            RETURN 0
    END ReadNFS;

BEGIN
    CASE Current OF
        ADFS, WDFS :
            RETURN ReadADFS ()
    |   DFS :
            RETURN ReadDFS ()
    |   NFS :
            RETURN ReadNFS ()
    ELSE
        Panic ("Filing - bad FS")
    END
END ReadNames;

(* Acorn: 0A666 *)
PROCEDURE Initialise ();
BEGIN
    FileStream.Initialise
END Initialise;

(* Acorn: 0A670 *)
PROCEDURE SetUp ();
VAR
    i : CARDINAL;
    r5 : FilingSystem;
    v12 : CARDINAL;
    result : INTEGER;
BEGIN
    i := 0;
    v12 := 0;
    FOR r5 := DFS TO WDFS DO
        WITH Systems [r5] DO
            IF NOT ExtractElement ("DFS NFS ADFS WDFS", v12, Name) THEN
                InitialisationFails (FilingText, "inconsistency")
            END;
            REPEAT
                INC (i)
            UNTIL i IN {4, 5, 8, 11};
            Number := i;
            Default := NIL;
            SystemOfNumber [Number] := r5
        END
    END;
    result := TKCALL (12, 0, 0);
    i := INTEGER (REGISTER (1));
    IF (result < 0) OR (i > 11) OR NOT (i IN {4, 5, 8, 11}) THEN
        InitialisationFails (FilingText, "unknown filing system is active")
    END;
    Current := SystemOfNumber [i];
    DefaultSystem := Current;
    Servers := NIL;
    CurrentServer := NIL;
    DefaultServer := NIL
END SetUp;

BEGIN
    SetUp
END HostFiles.
