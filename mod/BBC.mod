IMPLEMENTATION MODULE BBC;

(* Calling the BBC Micro's operating system.
   This is module 45 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, REGISTER, TKCALL;
FROM File IMPORT OSFileArray;
FROM HostFiles IMPORT PANOSFile;
FROM Signals IMPORT SystemSignal;
FROM TKCalls IMPORT TKbyte, TKword;

VAR
    SizesNeeded : BOOLEAN; (* The first version of Pandora has the length of a block before it. *)
    Result : INTEGER;
    Version : CARDINAL;

(* Acorn: 14560 *)
PROCEDURE OSByte( VAR ResultX : CARDINAL;
                  VAR ResultY : CARDINAL;
                  VAR Cbit : BOOLEAN;
                      Command : CARDINAL;
                      ParamX : CARDINAL;
                      ParamY : CARDINAL ) : INTEGER;
VAR
    Result : INTEGER;
    X : CARDINAL;
    Y : CARDINAL;
    Z : CARDINAL;
    Flags : BITSET;
BEGIN
    Result := TKCALL (TKbyte, Command, ParamX, ParamY);
    X := REGISTER (1);
    Y := REGISTER (2);
    Z := REGISTER (3);
    Flags := BITSET (REGISTER (8));
    IF Result < 0 THEN
        RETURN X
    END;
    ResultX := Y MOD 256;
    ResultY := Z MOD 256;
    Cbit := 0 IN Flags;
    RETURN 0
END OSByte;

(* The first version of Pandora puts the length of a block in front of it, in two bytes. So
   what is there is saved. Acorn: 145C3 *)
PROCEDURE OSWord( Command : CARDINAL ; ParamBlock : ADDRESS ) : INTEGER;
VAR
    block : POINTER TO ARRAY [0..3] OF CHAR;
    Result : INTEGER;
    Error : INTEGER;
    saved0 : CHAR;
    saved1 : CHAR;
BEGIN
    IF (Command >= 128) AND SizesNeeded THEN
        block := ParamBlock - 2;
        saved0 := block^ [0];
        saved1 := block^ [1];
        block^ [0] := block^ [2];
        block^ [1] := block^ [3];
        Result := TKCALL (TKword, Command, block);
        Error := REGISTER (1);
        block^ [0] := saved0;
        block^ [1] := saved1
    ELSE
        Result := TKCALL (TKword, Command, ParamBlock);
        Error := REGISTER (1)
    END;
    IF Result < 0 THEN
        RETURN Error
    ELSE
        RETURN 0
    END
END OSWord;

(* Returns what the file is, or 0 if there is none. Acorn: 14633 *)
PROCEDURE OSFile( Command : CARDINAL;
                  FileName : ARRAY OF CHAR;
                  VAR ParamBlockArray : OSFileArray ) : INTEGER;
BEGIN
    RETURN PANOSFile (Command, FileName, ParamBlockArray)
END OSFile;

(* Acorn: 14648 *)
PROCEDURE XOSByte( VAR ResultY : CARDINAL;
                   VAR Cbit : BOOLEAN;
                       Command : CARDINAL;
                       ParamX : CARDINAL;
                       ParamY : CARDINAL ) : CARDINAL;
VAR
    result : INTEGER;
    x : CARDINAL;
BEGIN
    result := OSByte (x, ResultY, Cbit, Command, ParamX, ParamY);
    IF result < 0 THEN
        SystemSignal (result, 5)
    END;
    RETURN x
END XOSByte;

(* Acorn: 14674 *)
PROCEDURE XOSWord( Command : CARDINAL ; ParamBlock : ADDRESS );
VAR
    result : INTEGER;
BEGIN
    result := OSWord (Command, ParamBlock);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XOSWord;

(* Acorn: 1468F *)
PROCEDURE XOSFile( Command : CARDINAL;
                   FileName : ARRAY OF CHAR;
                   VAR ParamBlockArray : OSFileArray );
VAR
    result : INTEGER;
BEGIN
    result := OSFile (Command, FileName, ParamBlockArray);
    IF result < 0 THEN
        SystemSignal (result, 4)
    END
END XOSFile;

BEGIN
    Result := TKCALL (52);
    Version := REGISTER (1);
    SizesNeeded := Version DIV 256 = 1
END BBC.
