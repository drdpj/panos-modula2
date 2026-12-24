IMPLEMENTATION MODULE Dump;

(* Writes a program's memory to a file, for a debugger to look at after the program has gone wrong.
   The file begins with a table: a DumpHeaderData, and an IndexHeaderData for each thing that is
   in the file, with an IndexEntryData for each piece of it. After the table come the pieces.
   Compiled with: "$D-"
   This is module 53 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, WORD;
FROM Failures IMPORT Panic;
FROM Handler IMPORT UsersEnvironmentPTR;
FROM IO IMPORT CloseStream, FindOutput, SBlockWrite;
FROM Loader IMPORT GetProgramInfo, ModuleEntryRef, ProgramInfo, ScanModules;
FROM Signals IMPORT SystemSignal;
FROM Store IMPORT ForEachBlock, SystemAllocateHere, SystemDeallocate;

TYPE
    SectionKind = (PureKind, ReadOnlyKind, WriteableKind, UninitKind); (* as Loader has them *)
    PieceCounts = ARRAY DumpContent OF CARDINAL;

    (* Where the next piece is described in the table, and where it will be in the file *)
    PositionPtr = POINTER TO Position;
    Position = RECORD
        Next : ADDRESS;
        InFile : CARDINAL;
    END;

(* Writes the table, and then what it says. Acorn: 16ADC *)
PROCEDURE WriteFile (stream : CARDINAL; table : ADDRESS; VAR information : ProgramInfo;
                     environment : UsersEnvironmentPTR) : INTEGER;
VAR
    v4 : ADDRESS;
    v8 : ADDRESS;
    v12 : DumpHeader;
    v16 : IndexHeader;
    r7 : INTEGER;
    v24 : CARDINAL;
    v28 : CARDINAL;
    r5 : CARDINAL;
    r4 : IndexEntry;

    (* Acorn: 16AC8 *)
    PROCEDURE WriteWord (stream, value : CARDINAL) : INTEGER;
    VAR
            v4 : CARDINAL;
    BEGIN
            RETURN SBlockWrite (v4, stream, 4, ADR (value))
    END WriteWord;

BEGIN
    v4 := table;
    v12 := v4;
    INC (v4, 12);
    v24 := v12^.headerSize;
    v8 := table + v24;
    r7 := SBlockWrite (v28, stream, v24, table);
    IF r7 >= 0 THEN
        WHILE v4 < v8 DO
            v16 := v4;
            INC (v4, 8);
            FOR r5 := 1 TO v16^.entries DO
                r4 := v4;
                INC (v4, 12);
                CASE v16^.type OF
                    Environment :
                        r7 := SBlockWrite (v28, stream, 92, environment)
                |   EntryPoint :
                        r7 := WriteWord (stream, information.Entry)
                |   ImagePureLoadAddress :
                        r7 := WriteWord (stream, CARDINAL (information.Sections [0].Address))
                ELSE
                    r7 := SBlockWrite (v28, stream, r4^.size, r4^.base)
                END;
                IF r7 < 0 THEN
                    RETURN r7
                END
            END
        END;
        RETURN 0
    ELSE
        RETURN r7
    END
END WriteFile;

(* Acorn: 16BA8 *)
PROCEDURE AddPiece (VAR position : Position; entry : IndexEntry);
BEGIN
    INC (position.InFile, entry^.size);
    INC (position.Next, 12)
END AddPiece;

(* Acorn: 16BBD *)
PROCEDURE AddBlock (address : ADDRESS; size : CARDINAL; VAR argument : WORD);
VAR
    r7 : IndexEntry;
    r6 : PositionPtr;
BEGIN
    r6 := PositionPtr (argument);
    r7 := IndexEntry (r6^.Next);
    r7^.base := address;
    r7^.size := size;
    r7^.fileOffset := r6^.InFile;
    AddPiece (r6^, r7)
END AddBlock;

(* Acorn: 16BDD *)
PROCEDURE AddModule (module : ModuleEntryRef; VAR argument : WORD);
VAR
    r7 : IndexEntry;
    r6 : PositionPtr;
BEGIN
    r6 := PositionPtr (argument);
    r7 := IndexEntry (r6^.Next);
    r7^.base := ADDRESS (module);
    r7^.size := 16;
    r7^.fileOffset := r6^.InFile;
    AddPiece (r6^, r7)
END AddModule;

(* Acorn: 16BFE *)
PROCEDURE CountBlock (address : ADDRESS; size : CARDINAL; VAR count : WORD);
BEGIN
    count := WORD (CARDINAL (count) + 1)
END CountBlock;

(* How many pieces a part has. Acorn: 16C0F *)
PROCEDURE CountBlocks () : CARDINAL;
VAR
    count : CARDINAL;
BEGIN
    count := 0;
    ForEachBlock (CountBlock, count);
    RETURN count
END CountBlocks;

(* Acorn: 16C25 *)
PROCEDURE CountModule (module : ModuleEntryRef; VAR count : WORD);
BEGIN
    count := WORD (CARDINAL (count) + 1)
END CountModule;

(* How many pieces a part has. Acorn: 16C36 *)
PROCEDURE CountModules () : CARDINAL;
VAR
    count : CARDINAL;
BEGIN
    count := 0;
    ScanModules (CountModule, count);
    RETURN count
END CountModules;

(* Counts the pieces, and returns how large the table will be. Acorn: 16C4C *)
PROCEDURE Measure (wanted : DumpContentBits; VAR counts : PieceCounts) : INTEGER;
VAR
    r7 : DumpContent;
    r5 : CARDINAL;
BEGIN
    r5 := 12;
    FOR r7 := Environment TO Heap DO
        IF r7 IN wanted THEN
            INC (r5, 8);
            CASE r7 OF
                ModuleTable :
                    counts [r7] := CountModules ()
            |   Heap :
                    counts [r7] := CountBlocks ()
            ELSE
                counts [r7] := 1
            END;
            INC (r5, counts [r7] * 12)
        ELSE
            counts [r7] := 0
        END
    END;
    RETURN r5
END Measure;

(* Makes the table in the heap. The pieces are counted before the table is allocated, so it has no
   piece itself. Acorn: 16CF7 *)
PROCEDURE MakeTable (VAR table : ADDRESS; wanted : DumpContentBits; VAR information : ProgramInfo;
                     stack : ADDRESS) : INTEGER;
VAR
    size : CARDINAL;
    counts : PieceCounts;
    result : INTEGER;
    header : DumpHeader;
    r7 : IndexEntry;
    r6 : DumpContent;
    position : Position;
    argument : ADDRESS;
    r5 : SectionKind;
    r4 : IndexHeader;
BEGIN
    size := Measure (wanted, counts);
    result := SystemAllocateHere (table, size);
    IF result < 0 THEN
        RETURN result
    END;
    position.Next := table;
    position.InFile := size;
    header := DumpHeader (position.Next);
    header^.magic := DumpMagic;
    header^.content := wanted;
    header^.headerSize := size;
    INC (position.Next, 12);
    FOR r6 := Environment TO Heap DO
        IF r6 IN wanted THEN
            r4 := IndexHeader (position.Next);
            r4^.type := r6;
            r4^.entries := counts [r6];
            INC (position.Next, 8);
            r7 := IndexEntry (position.Next);
            IF r6 IN DumpContentBits {ModuleTable, Heap} THEN
                argument := ADR (position);
                IF r6 = ModuleTable THEN
                    ScanModules (AddModule, argument)
                ELSE
                    ForEachBlock (AddBlock, argument)
                END
            ELSE
                CASE r6 OF
                    Environment :
                        r7^.base := NIL;
                        r7^.size := 92
                |   EntryPoint :
                        r7^.base := NIL;
                        r7^.size := 4
                |   ImagePureLoadAddress :
                        r7^.base := NIL;
                        r7^.size := 4
                |   ImagePure .. ImageUninit :
                        r5 := SectionKind (ORD (r6) - ORD (ImagePure) + ORD (PureKind));
                        r7^.base := information.Sections [ORD (r5)].Address;
                        r7^.size := information.Sections [ORD (r5)].Size
                |   Stack :
                        r7^.base := stack;
                        r7^.size := CARDINAL (information.Stack) - CARDINAL (stack)
                END;
                r7^.fileOffset := position.InFile;
                AddPiece (position, r7)
            END
        END
    END;
    IF position.Next # table + size THEN
        Panic ("Dump.ConstructHeader fails")
    END;
    RETURN 0
END MakeTable;

(* FAULT: an error in closing the file is ignored, so the last of it may be missing.
   Acorn: 16E73 *)
PROCEDURE Dump(filename: ARRAY OF CHAR;
                content: DumpContentBits;
            environment: UsersEnvironmentPTR): INTEGER;
VAR
    v4 : ADDRESS;
    result : INTEGER;
    v12 : INTEGER;
    big40 : ProgramInfo;
    v20 : ADDRESS;
    r6 : CARDINAL;
BEGIN
    IF environment = NIL THEN
        EXCL (content, Environment)
    END;
    v4 := ADR (v4);
    GetProgramInfo (big40);
    result := MakeTable (v20, content, big40, v4);
    IF result < 0 THEN
    ELSE
        result := FindOutput (filename);
        IF result < 0 THEN
        ELSE
            r6 := CARDINAL (result);
            result := WriteFile (r6, v20, big40, environment);
            v12 := CloseStream (r6)
        END;
        SystemDeallocate (v20)
    END;
    RETURN result
END Dump;

(* Acorn: 16EE4 *)
PROCEDURE XDump(filename: ARRAY OF CHAR;
                content: DumpContentBits;
            environment: UsersEnvironmentPTR);
VAR
    result : INTEGER;
BEGIN
    result := Dump (filename, content, environment);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XDump;

END Dump.
