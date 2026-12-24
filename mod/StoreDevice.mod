IMPLEMENTATION MODULE StoreDevice;

(* The device store:, which keeps files in memory.
   This is module 48 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, TKCALL, WORD;
FROM Blocks IMPORT CopyBytes;
FROM Error IMPORT FileFacilityErrors, IOFacilityErrors;
FROM File IMPORT FileError, FileErrorAbout;
FROM FileStream IMPORT ComparePaths, PathRelation, RemoveCarets;
FROM IO IMPORT CapabilitiesPtr, DataPointer, DevInterfaceP, DeviceOperation, DirEntryPtr,
    OpenType, OperationBits, OperationBitsSet, StreamBlockPtr, StreamOperation, StreamStatus,
    StreamStatusBits;
FROM IOSupport IMPORT IOError;
FROM Separators IMPORT Colon, Dollar, Dot;
FROM Store IMPORT SystemAllocate, SystemDeallocate, SystemDeallocateTop;
FROM Strings IMPORT ConcatCC, CopyCC, CopySC, ExtractCC, FindC, FindS, LengthC;
FROM SystemTypes IMPORT String;
FROM TimeAndDate IMPORT BinaryTime, TimeStamp;
FROM Utils IMPORT EqualIgnoringCase;

CONST
    Used = 52434C53H; (* the magic number of a directory *)
    Unused = 35C43425H;
    MostOpen = 10;
    PerSection = 10;

TYPE
    PathName = ARRAY [0..123] OF CHAR;
    OperationSet = SET OF DeviceOperation;
    FileName = ARRAY [0..15] OF CHAR;
    ByteBlock = RECORD (* for OSWORD *)
        Address : ADDRESS;
        Byte : CHAR;
    END;

    (* A piece of a file. What is in the piece comes after this. *)
    ExtentPtr = POINTER TO Extent;
    Extent = RECORD
        Data : String;
        High : CARDINAL; (* the offset of its last byte *)
        NotUsed : CARDINAL;
        Next : ExtentPtr;
    END;

    FilePtr = POINTER TO FileRecord;
    FileRecord = RECORD
        Magic : CARDINAL; (* only a directory has it *)
        Name : FileName;
        Next : FilePtr; (* in the same directory. The last is followed by the root *)
        Contents : FilePtr; (* of a directory: its first file, or the root if it is empty *)
        Stamp : TimeStamp;
        LoadAddress : ADDRESS;
        ExecAddress : ADDRESS;
        Attributes : BITSET;
        Length : CARDINAL;
        Extents : ExtentPtr;
    END;

    (* The room for directories *)
    SectionPtr = POINTER TO Section;
    Section = RECORD
        Directories : ARRAY [1..PerSection] OF FileRecord;
        Next : SectionPtr;
    END;

    OpenFile = RECORD
        InUse : BOOLEAN;
        Mode : OpenType;
        File : FilePtr;
        Offset : CARDINAL; (* of the next byte *)
        Length : CARDINAL;
    END;

VAR
    Sections : SectionPtr;
    Root : FilePtr;
    I : CARDINAL;
    Current : FilePtr; (* the current directory *)
    OpenFiles : ARRAY [1..MostOpen] OF OpenFile;
    CurrentPath : PathName;
    LastPath : PathName; (* what the driver was last asked about *)

(* Allocates store, or sets the address to NIL. Acorn: 14FA4 *)
PROCEDURE New (VAR address : ADDRESS; size : CARDINAL);
VAR
    r7 : INTEGER;
BEGIN
    r7 := SystemAllocate (address, size);
    IF r7 < 0 THEN
        address := NIL
    END
END New;

(* Finds a free record for a directory, or NIL. It stays free until its magic number is set.
   Acorn: 14FBF *)
PROCEDURE FindFree (VAR directory : FilePtr);
VAR
    v4 : SectionPtr;
    r7 : CARDINAL;
    r6 : SectionPtr;
BEGIN
    r7 := 0;
    v4 := Sections;
    r6 := v4;
    WHILE (v4 # NIL) AND (r7 = 0) DO
        INC (r7);
        WHILE (r7 <= 10) AND (v4^.Directories [r7].Magic = 52434C53H) DO
            INC (r7)
        END;
        IF r7 > 10 THEN
            r6 := v4;
            v4 := v4^.Next;
            r7 := 0
        END
    END;
    IF v4 = NIL THEN
        New (v4, 564);
        IF v4 = NIL THEN
            directory := NIL;
            RETURN
        END;
        IF r6 = NIL THEN
            Sections := v4
        ELSE
            r6^.Next := v4
        END;
        v4^.Next := NIL;
        FOR r7 := 1 TO 10 DO
            v4^.Directories [r7].Magic := 35C43425H
        END;
        r7 := 1
    END;
    directory := ADR (v4^.Directories [r7])
END FindFree;

(* Frees the record of a directory. If its section has no others, gives that back. The first
   section always has the root. Acorn: 1508A *)
PROCEDURE FreeDirectory (VAR directory : FilePtr);
VAR
    r7 : CARDINAL;
    v8 : SectionPtr;
    r6 : SectionPtr;
    v16 : CARDINAL;
    r4 : BOOLEAN;
BEGIN
    v16 := 0;
    r6 := Sections;
    LOOP
        r4 := TRUE;
        FOR r7 := 1 TO 10 DO
            IF directory = ADR (r6^.Directories [r7]) THEN
                directory^.Magic := 35C43425H;
                v16 := r7
            ELSIF r6^.Directories [r7].Magic = 52434C53H THEN
                r4 := FALSE
            END
        END;
        IF v16 = 0 THEN
            v8 := r6;
            r6 := r6^.Next
        ELSE
            IF r4 THEN
                v8^.Next := r6^.Next;
                SystemDeallocate (r6)
            END;
            EXIT
        END
    END
END FreeDirectory;

(* Opens a file, and returns its number. Acorn: 15102 *)
PROCEDURE Use (file : FilePtr) : INTEGER;
VAR
    r7 : INTEGER;
BEGIN
    r7 := 1;
    WHILE (r7 <= 10) AND OpenFiles [r7].InUse DO
        INC (r7)
    END;
    IF r7 > 10 THEN
        RETURN FileError (23)
    END;
    OpenFiles [r7].InUse := TRUE;
    OpenFiles [r7].File := file;
    OpenFiles [r7].Length := file^.Length;
    RETURN r7
END Use;

(* Makes an extent for this many bytes, or for as many as there is room for, up to a limit, if the
   size is negative. For no bytes it is NIL. Acorn: 1515C *)
PROCEDURE NewExtent (VAR extent : ExtentPtr; size : INTEGER) : INTEGER;
VAR
    r5 : INTEGER;
BEGIN
    IF size < 0 THEN
        size := -16400
    ELSE
        INC (size, 16)
    END;
    IF size # 16 THEN
        r5 := SystemAllocate (extent, size);
        IF r5 < 0 THEN
            RETURN r5
        END;
        IF size < 0 THEN
            size := r5
        END;
        IF size <= 16 THEN
            SystemDeallocate (extent);
            RETURN FileError (6)
        ELSE
            WITH extent^ DO
                Data := String (CARDINAL (extent) + 16);
                High := size - 1 - 16;
                NotUsed := 0;
                Next := NIL
            END
        END
    ELSE
        extent := NIL
    END;
    RETURN 0
END NewExtent;

(* Gives back an extent and those after it. Acorn: 151DA *)
PROCEDURE FreeExtents (VAR extent : ExtentPtr);
VAR
    r6 : ExtentPtr;
BEGIN
    WHILE extent # NIL DO
        r6 := extent^.Next;
        SystemDeallocate (extent);
        extent := r6
    END
END FreeExtents;

(* Makes a file with room for "size" bytes, or for as many as an extent has if that is negative.
   Then opens it, and returns its number. FAULT: if the name is too long, the store for the file
   isn't given back. If too many files are open, that is an error, but the new file stays.
   Acorn: 151F9 *)
PROCEDURE Create (directory : FilePtr; name : ARRAY OF CHAR; size : INTEGER) : INTEGER;
VAR
    v4 : FilePtr;
    r6 : INTEGER;
    v12 : INTEGER;
    v16 : ExtentPtr;
BEGIN
    IF FindIn (directory, name) # 0 THEN
        RETURN FileErrorAbout (FileAlreadyExists, name)
    END;
    r6 := NewExtent (v16, size);
    IF r6 < 0 THEN
        RETURN r6
    END;
    New (v4, 56);
    IF v4 = NIL THEN
        FreeExtents (v16);
        RETURN FileError (6)
    END;
    WITH v4^ DO
        IF LengthC (name) > 15 THEN
            RETURN FileErrorAbout (BadFileName, name)
        END;
        CopyCC (name, Name);
        Extents := v16;
        Contents := NIL;
        Next := directory^.Contents;
        directory^.Contents := v4;
        Attributes := {0, 1, 3};
        v12 := BinaryTime (Stamp);
        LoadAddress := 0;
        ExecAddress := 0
    END;
    IF r6 >= 0 THEN
        v4^.Length := 0;
        r6 := Use (v4)
    END;
    RETURN r6
END Create;

(* Deletes a file, or a directory with nothing in it. FAULT: a file that is open is deleted too.
   Its stream then uses store that may belong to something else. Acorn: 152AF *)
PROCEDURE Delete (directory : FilePtr; name : ARRAY OF CHAR) : INTEGER;
VAR
    v4 : FilePtr;
    r7 : FilePtr;
    r6 : CARDINAL;
    r4 : INTEGER;
    v20 : PathRelation;
    v24 : CARDINAL;
    v28 : CARDINAL;
BEGIN
    v4 := directory;
    r6 := FindIn (v4, name);
    IF r6 = 0 THEN
        RETURN FileErrorAbout (FileNotFound, name)
    END;
    r4 := CheckAttributes (v4, {3});
    IF r4 < 0 THEN
        RETURN r4
    END;
    IF (v4^.Contents # NIL) AND (v4^.Contents # Root) THEN
        RETURN FileErrorAbout (DirectoryNotEmpty, name)
    END;
    IF r6 = 2 THEN
        v28 := ComparePaths (LastPath, CurrentPath, v20, v24);
        IF v20 # Elsewhere THEN
            RETURN FileError (38)
        END
    END;
    IF directory^.Contents = v4 THEN
        directory^.Contents := v4^.Next
    ELSE
        r7 := directory^.Contents;
        WHILE r7^.Next # v4 DO
            r7 := r7^.Next
        END;
        r7^.Next := v4^.Next
    END;
    IF r6 = 2 THEN
        FreeDirectory (v4)
    ELSE
        FreeExtents (v4^.Extents);
        SystemDeallocate (v4)
    END;
    RETURN 0
END Delete;

(* Makes a directory. FAULT: it is locked from the start, so it can't be deleted or renamed until
   its attributes are changed. FAULT: if the clock isn't set, that error is returned, though the
   directory has been made. Acorn: 1536C *)
PROCEDURE CreateDirectory (path : ARRAY OF CHAR) : INTEGER;
VAR
    r6 : INTEGER;
    v8 : FilePtr;
    v12 : FilePtr;
BEGIN
    r6 := FindDirectory (v12, path);
    IF r6 < 0 THEN
        RETURN r6
    END;
    IF FindIn (v12, path) # 0 THEN
        RETURN FileErrorAbout (DirectoryAlreadyExists, path)
    END;
    FindFree (v8);
    IF v8 = NIL THEN
        RETURN FileError (6)
    END;
    WITH v8^ DO
        IF LengthC (path) > 15 THEN
            RETURN FileErrorAbout (BadFileName, path)
        ELSE
            Magic := 52434C53H;
            CopyCC (path, Name);
            Extents := NIL;
            Contents := Root;
            Next := v12^.Contents;
            v12^.Contents := v8;
            Attributes := {};
            Length := 0;
            LoadAddress := 0;
            ExecAddress := 0;
            r6 := BinaryTime (Stamp);
            RETURN r6
        END
    END
END CreateDirectory;

(* Finds the directory that a path's last part is in, and changes the path to only that part.
   Acorn: 1542E *)
PROCEDURE FindDirectory (VAR directory : FilePtr; VAR path : ARRAY OF CHAR) : INTEGER;
VAR
    r7 : CARDINAL;
    v8 : CARDINAL;
    r6 : CARDINAL;
    big124 : PathName;
BEGIN
    v8 := 0;
    directory := Current;
    LOOP
        r7 := v8;
        IF FindC (path, ".", v8) THEN
            ExtractCC (path, r7, v8, big124);
            r6 := FindIn (directory, big124);
            IF r6 # 2 THEN
                ExtractCC (path, 0, v8, big124);
                IF r6 = 1 THEN
                    RETURN FileErrorAbout (NotADirectory, big124)
                END;
                RETURN FileErrorAbout (DirectoryNotFound, big124)
            END;
            INC (v8)
        ELSE
            ExtractCC (path, r7, v8, path);
            RETURN 0
        END
    END
END FindDirectory;

(* Finds a file in a directory, which is what "file" is at first. Returns 1 for a file, 2 for a
   directory and 0 for neither. The root is in every directory, as it comes after the last file.
   Acorn: 154E0 *)
PROCEDURE FindIn (VAR file : FilePtr; name : ARRAY OF CHAR) : CARDINAL;
VAR
    r5 : FilePtr;
BEGIN
    r5 := file;
    file := file^.Contents;
    WHILE (file # NIL) AND NOT EqualIgnoringCase (file^.Name, name) DO
        file := file^.Next
    END;
    IF file = NIL THEN
        file := r5;
        RETURN 0
    END;
    IF file^.Contents = NIL THEN
        RETURN 1
    END;
    RETURN 2
END FindIn;

(* Finds a file, and the directory that it is in. Returns what it is, or an error. Acorn: 1552A *)
PROCEDURE Find (VAR directory, file : FilePtr; path : ARRAY OF CHAR) : INTEGER;
VAR
    r7 : INTEGER;
BEGIN
    r7 := FindDirectory (directory, path);
    IF r7 >= 0 THEN
        file := directory;
        r7 := FindIn (file, path)
    END;
    RETURN r7
END Find;

(* Acorn: 1556F *)
PROCEDURE IsOpen (file : FilePtr) : BOOLEAN;
VAR
    r7 : CARDINAL;
BEGIN
    FOR r7 := 1 TO 10 DO
        IF OpenFiles [r7].InUse AND (OpenFiles [r7].File = file) THEN
            RETURN TRUE
        END
    END;
    RETURN FALSE
END IsOpen;

(* Checks that a file has these attributes. The root is always locked. Acorn: 155BB *)
PROCEDURE CheckAttributes (file : FilePtr; wanted : BITSET) : INTEGER;
VAR
    r7 : CARDINAL;
    r5 : BITSET;
BEGIN
    r5 := wanted - file^.Attributes;
    IF 9 IN file^.Attributes THEN
        RETURN FileErrorAbout (FileIsLocked, file^.Name)
    END;
    IF r5 = {} THEN
    ELSE
        FOR r7 := 0 TO 9 DO
            IF r7 IN r5 THEN
                CASE r7 OF
                    3 :
                        RETURN FileErrorAbout (FileIsLocked, file^.Name)
                |   0 :
                        RETURN FileErrorAbout (FileIsReadProtected, file^.Name)
                |   1 :
                        RETURN FileErrorAbout (FileIsWriteProtected, file^.Name)
                END
            END
        END
    END;
    RETURN 0
END CheckAttributes;

(* Opens a file. For output, the size is as in Create. Acorn: 1564A *)
PROCEDURE Open (mode : OpenType; size : INTEGER; VAR number : CARDINAL; path : ARRAY OF CHAR) :
    INTEGER;
VAR
    r7 : INTEGER;
    v8 : FilePtr;
    v12 : FilePtr;
    r6 : CARDINAL;
BEGIN
    r7 := 0;
    IF LengthC (path) = 0 THEN
        RETURN FileError (12)
    END;
    r7 := FindDirectory (v8, path);
    IF r7 < 0 THEN
        RETURN r7
    END;
    v12 := v8;
    r6 := FindIn (v12, path);
    CASE mode OF
        OpenIn :
            IF r6 = 0 THEN
                r7 := FileErrorAbout (FileNotFound, path)
            ELSE
                r7 := CheckAttributes (v12, {0});
                IF r7 >= 0 THEN
                    r7 := Use (v12)
                END
            END
    |   OpenUpdate :
            IF r6 = 0 THEN
                RETURN FileErrorAbout (FileNotFound, path)
            END;
            IF IsOpen (v12) THEN
                RETURN FileErrorAbout (FileIsOpen, path)
            END;
            r7 := CheckAttributes (v12, {0, 1});
            IF r7 >= 0 THEN
                r7 := Use (v12)
            END
    |   OpenOut :
            IF r6 # 0 THEN
                r7 := CheckAttributes (v12, {1, 3});
                CopyCC (v12^.Name, path);
                IF r7 >= 0 THEN
                    r7 := Delete (v8, path)
                END
            END;
            IF r7 >= 0 THEN
                r7 := Create (v8, path, size)
            END
    ELSE
        r7 := IOError (ImplementationFail)
    END;
    IF r7 >= 0 THEN
        number := r7;
        OpenFiles [number].Mode := mode;
        OpenFiles [number].Offset := 0
    END;
    RETURN r7
END Open;

(* Makes a whole path, which begins at the root. A '-' at the end is taken off. '&' is the root
   too. FAULT: a '^' is only understood in a path that doesn't begin with the root. In "$.Dir.^"
   it is a name, which isn't there. Acorn: 15793 *)
PROCEDURE WholePath (data : ARRAY OF CHAR; VAR path : ARRAY OF CHAR) : INTEGER;
VAR
    v4 : CARDINAL;
BEGIN
    v4 := 0;
    IF FindC (data, ":", v4) THEN
        RETURN FileErrorAbout (EmbeddedSpecialCharacter, data)
    END;
    v4 := LengthC (data);
    IF (v4 # 0) AND (data [v4 - 1] = "-") THEN
        data [v4 - 1] := 0C;
        DEC (v4)
    END;
    IF data [0] = "&" THEN
        IF (data [1] = ".") AND (data [2] = "$") THEN
            ExtractCC (data, 2, v4, data);
            DEC (v4, 2)
        ELSE
            data [0] := "$"
        END
    END;
    IF data [0] = "$" THEN
        CopyCC (data, path);
        RETURN 0
    END;
    IF data [0] = "@" THEN
        ExtractCC (data, 1, v4, data)
    ELSIF v4 # 0 THEN
        ConcatCC (Dot, data, data)
    END;
    ConcatCC (CurrentPath, data, path);
    RemoveCarets (path);
    RETURN 0
END WholePath;

(* Acorn: 158A4 *)
PROCEDURE StoreDriver (operation : DeviceOperation; name, data : ARRAY OF CHAR;
                       interface : DevInterfaceP) : INTEGER;
VAR
    r6 : INTEGER;
    v8 : CARDINAL;
    v12 : FilePtr;
    v16 : FilePtr;
    v20 : FilePtr;
    v24 : FilePtr;
    r5 : CARDINAL;
    v32 : String;
    v36 : String;
    v40 : CARDINAL;
    r4 : ExtentPtr;
    unused48 : CARDINAL;
    unused52 : CARDINAL;
    big124 : PathName;
    v60 : INTEGER;
    v64 : DirEntryPtr;
    big8 : ByteBlock;
    v72 : BITSET;
    v76 : PathRelation;
    v80 : CARDINAL;
    v84 : CARDINAL;
BEGIN
    v40 := 0;
    IF FindC (name, "#", v40) THEN
        RETURN FileErrorAbout (BadFSName, name)
    END;
    IF operation IN OperationSet{DevAdd, DevCapabilities, DevLogon, DevLogoff} THEN
    ELSE
        r6 := WholePath (data, big124);
        IF r6 < 0 THEN
            RETURN r6
        END;
        CopyCC (big124, LastPath)
    END;
    r6 := 0;
    CASE operation OF
        DevAdd :
            CopyCC (Dollar, CurrentPath);
            FindFree (Root);
            Root^.Magic := 52434C53H;
            Root^.Attributes := {9};
            Root^.Stamp.LS := 0;
            Root^.Stamp.MS := 0;
            Root^.Length := 0;
            CopyCC (Dollar, Root^.Name);
            Root^.Next := NIL;
            Root^.Contents := Root;
            Root^.Extents := NIL;
            Current := Root;
            FOR I := 1 TO 10 DO
                OpenFiles [I].InUse := FALSE
            END
    |   DevOpen :
            r6 := Open (interface^.Mode, -16384, v8, big124);
            IF r6 >= 0 THEN
                WITH interface^.StreamRef^ DO
                    Proc := StoreStream;
                    OpenMode := interface^.Mode;
                    Status := StreamStatus{};
                    File.Number := v8
                END
            END
    |   DevLoadFile :
            r6 := Open (OpenIn, 0, v8, big124);
            IF (r6 >= 0) AND (OpenFiles [v8].Length > interface^.Buffer.Length) THEN
                OpenFiles [v8].InUse := FALSE;
                r6 := FileErrorAbout (FileTooLargeForBuffer, big124)
            END;
            IF r6 >= 0 THEN
                r4 := OpenFiles [v8].File^.Extents;
                v36 := String (interface^.Buffer.Data);
                IF r4 = NIL THEN
                ELSIF CARDINAL (v36) >= 0FFFF0000H THEN
                    big8.Address := ADR (v36^ [0]);
                    REPEAT
                        v32 := r4^.Data;
                        FOR r5 := 0 TO r4^.High DO
                            big8.Byte := v32^ [r5];
                            v60 := TKCALL (7, 6, ADR (big8));
                            INC (big8.Address)
                        END;
                        r4 := r4^.Next
                    UNTIL r4 = NIL
                ELSE
                    v40 := 0;
                    REPEAT
                        CopyBytes (r4^.High + 1, r4^.Data, ADR (v36^ [v40]));
                        INC (v40, r4^.High + 1);
                        r4 := r4^.Next
                    UNTIL r4 = NIL
                END;
                OpenFiles [v8].InUse := FALSE
            END
    |   DevSaveFile :
            r6 := Open (OpenOut, interface^.Buffer.Length, v8, big124);
            IF r6 >= 0 THEN
                v36 := OpenFiles [v8].File^.Extents^.Data;
                v32 := String (interface^.Buffer.Data);
                IF interface^.Buffer.Length # 0 THEN
                    IF CARDINAL (v32) >= 0FFFF0000H THEN
                        big8.Address := ADR (v32^ [0]);
                        FOR v40 := 0 TO CARDINAL (interface^.Buffer.Length - 1) DO
                            v60 := TKCALL (7, 5, ADR (big8));
                            v36^ [v40] := big8.Byte;
                            INC (big8.Address)
                        END
                    ELSE
                        CopyBytes (interface^.Buffer.Length, v32, v36)
                    END
                END;
                OpenFiles [v8].Length := interface^.Buffer.Length;
                Close (OpenFiles [v8])
            END
    |   DevCreateFile :
            r6 := FindDirectory (v16, big124);
            IF r6 >= 0 THEN
                r6 := FindIn (v16, big124);
                IF r6 = 0 THEN
                    r6 := Create (v16, big124, interface^.FileSize);
                    IF r6 >= 0 THEN
                        OpenFiles [r6].Mode := OpenOut;
                        OpenFiles [r6].Length := interface^.FileSize;
                        Close (OpenFiles [r6])
                    END
                ELSE
                    r6 := FileErrorAbout (FileAlreadyExists, big124)
                END
            END
    |   DevCreateDirectory :
            r6 := CreateDirectory (big124)
    |   DevDelete :
            r6 := FindDirectory (v16, big124);
            IF r6 >= 0 THEN
                r6 := Delete (v16, big124)
            END
    |   DevRename :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                IF r6 = 0 THEN
                    r6 := FileErrorAbout (NoSuchFile, big124)
                ELSE
                    IF r6 = 2 THEN
                        v84 := ComparePaths (LastPath, CurrentPath, v76, v80);
                        IF v76 # Elsewhere THEN
                            RETURN FileError (37)
                        END;
                        v40 := 0;
                        IF FindS (interface^.NewName.Data, "-", v40) THEN
                            RETURN FileErrorAbout (EmbeddedSpecialCharacter,
                                interface^.NewName.Data^)
                        END
                    END;
                    r6 := CheckAttributes (v24, {3});
                    IF r6 >= 0 THEN
                        CopySC (interface^.NewName.Data, big124);
                        r6 := WholePath (big124, big124);
                        IF r6 < 0 THEN
                            RETURN r6
                        END;
                        r6 := FindDirectory (v20, big124);
                        IF r6 >= 0 THEN
                            r6 := FindIn (v20, big124);
                            IF r6 # 0 THEN
                                CopySC (interface^.NewName.Data, big124);
                                r6 := FileErrorAbout (FileAlreadyExists, big124)
                            ELSE
                                IF v16 # v20 THEN
                                    IF v16^.Contents = v24 THEN
                                        v16^.Contents := v24^.Next
                                    ELSE
                                        v12 := v16^.Contents;
                                        WHILE v12^.Next # v24 DO
                                            v12 := v12^.Next
                                        END;
                                        v12^.Next := v24^.Next
                                    END;
                                    v24^.Next := v20^.Contents;
                                    v20^.Contents := v24
                                END;
                                CopyCC (big124, v24^.Name)
                            END
                        END
                    END
                END
            END
    |   DevGetInformation :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                WITH interface^.Information DO
                    Type := CARDINAL (r6);
                    IF r6 = 0 THEN
                        r6 := FileErrorAbout (NoSuchFile, big124)
                    ELSE
                        Size := v24^.Length;
                        TimeStamp := v24^.Stamp;
                        Access := v24^.Attributes;
                        IF 3 IN Access THEN
                            EXCL (Access, 3)
                        ELSE
                            Access := Access + {3}
                        END;
                        LoadAddress := v24^.LoadAddress;
                        ExecAddress := v24^.ExecAddress
                    END
                END
            END
    |   DevSetInformation :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                WITH interface^.Information DO
                    IF r6 = 0 THEN
                        r6 := FileErrorAbout (NoSuchFile, big124)
                    ELSE
                        v24^.Stamp := TimeStamp;
                        v24^.LoadAddress := LoadAddress;
                        v24^.ExecAddress := ExecAddress;
                        v24^.Attributes := v24^.Attributes * {9};
                        Access := Access * {0, 1, 2, 3, 4, 5, 6, 7};
                        IF (3 IN Access) OR (9 IN v24^.Attributes) THEN
                            EXCL (Access, 3)
                        ELSE
                            Access := Access + {3}
                        END;
                        v24^.Attributes := v24^.Attributes + Access
                    END
                END
            END
    |   DevReadDirectory :
            ConcatCC (Colon, CurrentPath, big124);
            ConcatCC (name, big124, big124);
            FOR v40 := 0 TO LengthC (big124) DO
                interface^.DirName.Data^ [v40] := big124 [v40]
            END;
            interface^.DirName.Length := LengthC (big124)
    |   DevSelectDirectory :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                IF r6 = 2 THEN
                    Current := v24;
                    CopyCC (big124, CurrentPath)
                ELSIF r6 = 0 THEN
                    r6 := FileErrorAbout (DirectoryNotFound, big124)
                ELSE
                    r6 := FileErrorAbout (NotADirectory, big124)
                END
            END
    |   DevReadDirectoryNames :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                IF r6 # 2 THEN
                    r6 := FileErrorAbout (NotADirectory, big124)
                ELSE
                    v24 := v24^.Contents;
                    v40 := 0;
                    WHILE NOT EqualIgnoringCase (v24^.Name, Dollar) AND (r6 >= 0) DO
                        New (v64, 48);
                        IF v64 = NIL THEN
                            r6 := FileError (6)
                        ELSE
                            WITH v64^ DO
                                Next := interface^.DirContents;
                                CopyCC (v24^.Name, Name);
                                Info.dir := v24^.Contents # NIL;
                                Info.stamp := v24^.Stamp;
                                Info.params [0] := CARDINAL (v24^.LoadAddress);
                                Info.params [1] := CARDINAL (v24^.ExecAddress);
                                Info.params [2] := v24^.Length;
                                v72 := v24^.Attributes;
                                IF 3 IN v72 THEN
                                    EXCL (v72, 3)
                                ELSE
                                    v72 := v72 + {3}
                                END;
                                Info.params [3] := CARDINAL (v72)
                            END;
                            interface^.DirContents := v64
                        END;
                        v24 := v24^.Next
                    END
                END
            END
    |   DevCapabilities :
            WITH interface^.Capabilities DO
                Operations := OperationBitsSet{OPMedia, OPInput, OPOutput, OPUpdate, OPSeek};
                LeafNameLength := 15;
                DeviceWidth := 0;
                DeviceHeight := 0;
                Reserved1 := 0
            END
    |   DevBufferAddress :
            r6 := Find (v16, v24, big124);
            IF r6 >= 0 THEN
                IF r6 = 1 THEN
                    IF (v24^.Extents = NIL) OR (v24^.Extents^.Next # NIL) THEN
                        r6 := FileErrorAbout (FileNotContiguous, big124)
                    ELSE
                        interface^.StoreBuffer.Data := DataPointer (v24^.Extents^.Data);
                        interface^.StoreBuffer.Length := v24^.Length
                    END
                ELSIF r6 = 0 THEN
                    r6 := FileErrorAbout (FileNotFound, big124)
                ELSE
                    r6 := FileErrorAbout (NotAFile, big124)
                END
            END
    |   DevFullPathName :
            FOR v40 := 0 TO LengthC (big124) DO
                interface^.PhysicalName.Data^ [v40] := big124 [v40]
            END;
            interface^.PhysicalName.Length := LengthC (big124)
    |   DevRemove, DevLogon, DevLogoff :
    ELSE
        r6 := IOError (IllegalOperation)
    END;
    RETURN r6
END StoreDriver;

(* Finds the extent that a byte of a file is in. Returns the offset of the byte in that. If the
   file doesn't have so many extents, adds more if "extend" is TRUE. The byte can be past the
   end of the file, as an extent can have more room than is used. Acorn: 1610F *)
PROCEDURE FindOffset (offset : CARDINAL; file : FilePtr; VAR extent : ExtentPtr; VAR missing :
    BOOLEAN;
                      extend : BOOLEAN) : INTEGER;
VAR
    r6 : INTEGER;
BEGIN
    missing := FALSE;
    IF file^.Extents = NIL THEN
        IF extend THEN
            r6 := NewExtent (file^.Extents, -1);
            IF r6 < 0 THEN
                RETURN r6
            END
        ELSE
            missing := TRUE;
            RETURN 0
        END
    END;
    extent := file^.Extents;
    WHILE (extent # NIL) AND (offset > extent^.High) DO
        DEC (offset, extent^.High + 1);
        IF extent^.Next = NIL THEN
            IF extend THEN
                r6 := NewExtent (extent^.Next, -1);
                IF r6 < 0 THEN
                    RETURN r6
                END
            ELSE
                missing := TRUE;
                RETURN 0
            END
        END;
        extent := extent^.Next
    END;
    RETURN offset
END FindOffset;

(* Closes a file. Acorn: 16193 *)
PROCEDURE Close (VAR open : OpenFile);
VAR
    r6 : INTEGER;
    v8 : ExtentPtr;
    v12 : BOOLEAN;
BEGIN
    IF open.Mode # OpenIn THEN
        IF open.Length = 0 THEN
            FreeExtents (open.File^.Extents)
        ELSE
            r6 := FindOffset (open.Length - 1, open.File, v8, v12, FALSE);
            IF r6 < INTEGER (v8^.High - 30) THEN
                SystemDeallocateTop (v8, ADR (v8^.Data^ [r6 + 1]))
            END;
            v8^.High := r6
        END;
        open.File^.Length := open.Length
    END;
    open.InUse := FALSE
END Close;

(* FAULT: a stream can be moved past the end of its file. What is written then comes after bytes
   that may be anything, and IOBytesOutstanding gives a very large number. Acorn: 161F6 *)
PROCEDURE StoreStream (stream : StreamBlockPtr; operation : StreamOperation; argument : WORD) :
    INTEGER;
VAR
    v4 : INTEGER;
    r6 : INTEGER;
    v12 : INTEGER;
    v16 : CARDINAL;
    r5 : INTEGER;
    v24 : String;
    v28 : String;
    v32 : CapabilitiesPtr;
    v36 : ExtentPtr;
    v40 : ExtentPtr;
    v44 : BOOLEAN;
    v48 : INTEGER;
    r4 : CARDINAL;
BEGIN
    v4 := 0;
    CASE operation OF
        IOStreamData :
            v32 := CapabilitiesPtr (argument);
            WITH v32^ DO
                CASE stream^.OpenMode OF
                    OpenIn :
                        Operations := OperationBitsSet{OPMedia, OPInput, OPSeek}
                |   OpenOut :
                        Operations := OperationBitsSet{OPMedia, OPOutput, OPSeek}
                |   OpenUpdate :
                        Operations := OperationBitsSet{OPMedia, OPUpdate, OPSeek}
                END;
                DeviceWidth := 0;
                DeviceHeight := 0
            END
    |   IOClose :
            Close (OpenFiles [stream^.File.Number])
    |   IORead, IOCurrentByte :
            IF stream^.OpenMode = OpenOut THEN
                v4 := IOError (IllegalOperation)
            ELSE
                WITH OpenFiles [stream^.File.Number] DO
                    v4 := FindOffset (Offset, File, v36, v44, FALSE);
                    IF v44 OR (Offset >= Length) THEN
                        stream^.Status := stream^.Status + StreamStatus{FileEnd};
                        v4 := IOError (EndFile)
                    ELSIF v4 >= 0 THEN
                        IF operation = IORead THEN
                            INC (Offset)
                        END;
                        v4 := ORD (v36^.Data^ [v4])
                    END
                END
            END
    |   IOWrite :
            IF stream^.OpenMode = OpenIn THEN
                v4 := IOError (IllegalOperation)
            ELSE
                WITH OpenFiles [stream^.File.Number] DO
                    r6 := FindOffset (Offset, File, v36, v44, TRUE);
                    IF r6 < 0 THEN
                        RETURN r6
                    ELSE
                        v36^.Data^ [r6] := CHAR (argument);
                        INC (Offset);
                        IF Offset > Length THEN
                            Length := Offset
                        END
                    END
                END
            END
    |   IOBlockRead :
            IF stream^.OpenMode = OpenOut THEN
                v4 := IOError (IllegalOperation)
            ELSE
                v24 := String (argument);
                r4 := CARDINAL (stream^.Param);
                v16 := 0;
                WITH OpenFiles [stream^.File.Number] DO
                    REPEAT
                        r6 := FindOffset (Offset, File, v36, v44, FALSE);
                        IF v44 THEN
                            r6 := IOError (EndFile)
                        END;
                        IF r6 >= 0 THEN
                            IF Length <= Offset + r4 THEN
                                v12 := FindOffset (Length - 1, File, v40, v44, FALSE);
                                v4 := IOError (EndFile)
                            ELSE
                                v40 := NIL
                            END;
                            IF v40 # v36 THEN
                                v12 := v36^.High
                            END;
                            v48 := v12 - r6 + 1;
                            IF r4 > CARDINAL (v48) THEN
                                r5 := v48
                            ELSE
                                r5 := r4
                            END;
                            v28 := v36^.Data;
                            CopyBytes (r5, ADR (v28^ [r6]), ADR (v24^ [v16]));
                            INC (r6, r5);
                            INC (v16, r5);
                            INC (Offset, r5);
                            DEC (r4, r5)
                        ELSE
                            r4 := 0;
                            v4 := r6
                        END;
                        stream^.Param := WORD (v16)
                    UNTIL r4 = 0
                END;
                IF (v4 < 0) AND (v4 = IOError (EndFile)) THEN
                    stream^.Status := stream^.Status + StreamStatus{FileEnd}
                END
            END
    |   IOBlockWrite :
            IF stream^.OpenMode = OpenIn THEN
                v4 := IOError (IllegalOperation)
            ELSE
                r4 := CARDINAL (stream^.Param);
                v24 := String (argument);
                v16 := 0;
                WITH OpenFiles [stream^.File.Number] DO
                    REPEAT
                        r6 := FindOffset (Offset, File, v36, v44, TRUE);
                        IF r6 >= 0 THEN
                            v48 := INTEGER (v36^.High) - r6 + 1;
                            IF r4 > CARDINAL (v48) THEN
                                r5 := v48
                            ELSE
                                r5 := r4
                            END;
                            v28 := v36^.Data;
                            CopyBytes (r5, ADR (v24^ [v16]), ADR (v28^ [r6]));
                            INC (r6, r5);
                            INC (v16, r5);
                            INC (Offset, r5);
                            DEC (r4, r5);
                            IF Offset > Length THEN
                                Length := Offset
                            END
                        ELSE
                            r4 := 0;
                            v4 := r6
                        END;
                        stream^.Param := WORD (v16)
                    UNTIL r4 = 0
                END
            END
    |   IOWritePtr :
            EXCL (stream^.Status, FileEnd);
            OpenFiles [stream^.File.Number].Offset := CARDINAL (argument)
    |   IOReadPtr :
            stream^.Param := WORD (OpenFiles [stream^.File.Number].Offset)
    |   IOBytesOutstanding :
            IF stream^.OpenMode = OpenOut THEN
                v4 := IOError (IllegalOperation)
            ELSE
                WITH OpenFiles [stream^.File.Number] DO
                    stream^.Param := WORD (Length - Offset)
                END
            END
    |   IOFlushOut :
    ELSE
        v4 := IOError (IllegalOperation)
    END;
    RETURN v4
END StoreStream;

BEGIN
    Sections := NIL
END StoreDevice.
