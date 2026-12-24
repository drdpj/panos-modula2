IMPLEMENTATION MODULE XFile;

(* This is module 54 of Panos 1.40. *)

IMPORT File;
FROM SYSTEM IMPORT ADDRESS, WORD;
FROM File IMPORT CreateDirectory, CreateFile, DeleteFile, DirHandle, EndDirRead, Expand,
    ExpandWithInfo, FileReplace, GetDateStamp, GetDirEntry, GetFileInformation,
    GetWorkingDirectory, InfoProc, InfoRec, InitDirRead, LoadFile, Logoff, Logon, OSFileArray,
    PhysicalDirRead, PhysicalDirReadWithInfo, ProcessProc, RenameFile, SaveFile, SetDateStamp,
    SetFileInformation, SetWorkingDirectory, StoreFileAddress, Touch, UserProc;
FROM Signals IMPORT SystemSignal;
FROM TimeAndDate IMPORT TimeStamp;

(* Acorn: 16F1C *)
PROCEDURE XLogon (Device : ARRAY OF CHAR; User : ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := Logon (Device, User);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XLogon;

(* Acorn: 16F3D *)
PROCEDURE XLogoff (Device : ARRAY OF CHAR; User : ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := Logoff (Device, User);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XLogoff;

(* Acorn: 16F5E *)
PROCEDURE XSetWorkingDirectory(Path: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := SetWorkingDirectory (Path);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XSetWorkingDirectory;

(* Acorn: 16F79 *)
PROCEDURE XGetWorkingDirectory(VAR Path: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := GetWorkingDirectory (Path, length);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN length
END XGetWorkingDirectory;

(* Acorn: 16F9A *)
PROCEDURE XCreateFile(Name: ARRAY OF CHAR; Size: CARDINAL);
VAR
    result : INTEGER;
BEGIN
    result := CreateFile (Name, Size);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XCreateFile;

(* Acorn: 16FB8 *)
PROCEDURE XCreateDirectory(Name: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := CreateDirectory (Name);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XCreateDirectory;

(* Acorn: 16FD3 *)
PROCEDURE XDeleteFile(filename: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := DeleteFile (filename);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XDeleteFile;

(* Acorn: 16FEE *)
PROCEDURE XRenameFile(OldName: ARRAY OF CHAR;
                      NewName: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := RenameFile (OldName, NewName);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XRenameFile;

(* Acorn: 1700F *)
PROCEDURE XLoadFile(FileName: ARRAY OF CHAR;
                    Blength: CARDINAL; Buffer: ADDRESS);
VAR
    result : INTEGER;
BEGIN
    result := LoadFile (FileName, Blength, Buffer);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XLoadFile;

(* Acorn: 17030 *)
PROCEDURE XSaveFile(FileName: ARRAY OF CHAR;
                    Blength: CARDINAL; Buffer: ADDRESS );
VAR
    result : INTEGER;
BEGIN
    result := SaveFile (FileName, Blength, Buffer);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XSaveFile;

(* Acorn: 17051 *)
PROCEDURE XGetFileInformation(VAR Catalogue: OSFileArray;
                              VAR DateStamp: TimeStamp;
                              filename: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := GetFileInformation (Catalogue, DateStamp, filename);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN result
END XGetFileInformation;

(* Acorn: 17074 *)
PROCEDURE XSetFileInformation(filename: ARRAY OF CHAR;
                              Catalogue: OSFileArray;
                              DateStamp: TimeStamp): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := SetFileInformation (filename, Catalogue, DateStamp);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN result
END XSetFileInformation;

(* Acorn: 17097 *)
PROCEDURE XSetDateStamp(filename: ARRAY OF CHAR;
                        DateStamp: TimeStamp);
VAR
    result : INTEGER;
BEGIN
    result := SetDateStamp (filename, DateStamp);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XSetDateStamp;

(* Acorn: 170B5 *)
PROCEDURE XGetDateStamp(VAR DateStamp: TimeStamp; filename: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := GetDateStamp (DateStamp, filename);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END
END XGetDateStamp;

(* Acorn: 170D3 *)
PROCEDURE XTouch(filename: ARRAY OF CHAR);
VAR
    result : INTEGER;
BEGIN
    result := Touch (filename);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XTouch;

(* Acorn: 170EE *)
PROCEDURE XPhysicalDirRead(DirName: ARRAY OF CHAR;
                           processproc: UserProc;
                           Argument: WORD): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := PhysicalDirRead (DirName, processproc, Argument);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN result
END XPhysicalDirRead;

(* Acorn: 17111 *)
PROCEDURE XPhysicalDirReadWithInfo (dirname : ARRAY OF CHAR; processproc : InfoProc;
                                    userarg : WORD) : CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := PhysicalDirReadWithInfo (dirname, processproc, userarg);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END;
    RETURN result
END XPhysicalDirReadWithInfo;

(* Acorn: 17134 *)
PROCEDURE XPhysicalFileName(VAR FilingSystem    : ARRAY OF CHAR;
                            VAR PhysicalFileName: ARRAY OF CHAR;
                            VAR Length2         : CARDINAL;
                            filename: ARRAY OF CHAR): CARDINAL;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := File.PhysicalFileName (FilingSystem, length, PhysicalFileName, Length2, filename);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN length
END XPhysicalFileName;

(* Acorn: 17165 *)
PROCEDURE XStoreFileAddress (VAR Length : CARDINAL; filename : ARRAY OF CHAR) : ADDRESS;
VAR
    result : INTEGER;
    address : ADDRESS;
BEGIN
    result := StoreFileAddress (address, Length, filename);
    IF result < 0 THEN
        SystemSignal (result, 3)
    END;
    RETURN address
END XStoreFileAddress;

(* Acorn: 1718A *)
PROCEDURE XInitDirRead(VAR handle      : DirHandle;
                           dirName     : ARRAY OF CHAR;
                           readInfo    : BOOLEAN;
                           targetIsDir : BOOLEAN;
                           target      : ARRAY OF CHAR ): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := InitDirRead (handle, dirName, readInfo, targetIsDir, target);
    IF result < 0 THEN
        SystemSignal (result, 7)
    END;
    RETURN result
END XInitDirRead;

(* Acorn: 171B7 *)
PROCEDURE XGetDirEntry( VAR filename: ARRAY OF CHAR;
                        VAR infoRec: InfoRec;
                        index      : CARDINAL;
                        handle     : DirHandle): CARDINAL;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := GetDirEntry (filename, length, infoRec, index, handle);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN length
END XGetDirEntry;

(* Acorn: 171E1 *)
PROCEDURE XEndDirRead(handle: DirHandle);
VAR
    result : INTEGER;
BEGIN
    result := EndDirRead (handle);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XEndDirRead;

(* Acorn: 171F9 *)
PROCEDURE XExpand (wildName      : ARRAY OF CHAR;
                   processProc   : ProcessProc;
                   processArg    : WORD;
                   targetIsDir   : BOOLEAN       ): CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := Expand (wildName, processProc, processArg, targetIsDir);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN result
END XExpand;

(* Acorn: 1721F *)
PROCEDURE XExpandWithInfo (template : ARRAY OF CHAR; processproc : InfoProc; userarg : WORD;
                           WithoutExtensions : BOOLEAN) : CARDINAL;
VAR
    result : INTEGER;
BEGIN
    result := ExpandWithInfo (template, processproc, userarg, WithoutExtensions);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN result
END XExpandWithInfo;

(* Acorn: 17245 *)
PROCEDURE XFileReplace (VAR Result : ARRAY OF CHAR; Old : ARRAY OF CHAR; Name : ARRAY OF CHAR;
                        New : ARRAY OF CHAR) : CARDINAL;
VAR
    result : INTEGER;
    length : CARDINAL;
BEGIN
    result := FileReplace (Result, length, Old, Name, New);
    IF result < 0 THEN
        SystemSignal (result, 8)
    END;
    RETURN length
END XFileReplace;

BEGIN

END XFile.
