IMPLEMENTATION MODULE Command;

(* Panos's command line: it reads commands, and obeys those of its own.
   This is module 39 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS, ADR, WORD;
FROM CharCodes IMPORT CapitalCh;
FROM Convert IMPORT CardinalToString, StringToBoolean, StringToCardinal, StringToInteger;
FROM Debug IMPORT RawWrch, UseWrch;
FROM DecodeArg IMPORT ArgumentInit, DecodeEnd, DecodeInit, DecodedInformation, GetCardinalArg,
    GetFileArg, GetNumberOfValues, GetPresence, GetStateArg, GetStringArg, Substitute;
FROM Error IMPORT ClearErrorInformationCache, ErrorCode, Facility, GetErrorMessage;
FROM Failures IMPORT InitialisationFails;
FROM Fields IMPORT Extract, Insert;
FROM File IMPORT AllLikeDFS, CreateFile, DeleteFile, GetFileInformation, GetWorkingDirectory,
    InfoRec, LoadFile, OSFileArray, PanosNames, SetFileInformation, SetWorkingDirectory,
    StoreFileAddress;
FROM GlobalString IMPORT DeleteGlobalString, GetGlobalString, SetGlobalString;
FROM HostFiles IMPORT UseOneDrive;
FROM IO IMPORT CloseStream, ControlStream, CurrentByte, ErrorStream, FindInput, FindOutput,
    FindUpdate, InputStream, OutputStream, ReadByte, SBlockWrite, SReadByte, SWriteByte,
    SelectInput, SelectOutput, SetControlStream, SetErrorStream;
FROM Program IMPORT Execute, ObeyFile, RunFile, SetKnownCommandsPath, SwitchRequired,
    VerbosityRequired;
FROM Signals IMPORT SystemSignal;
FROM Store IMPORT DescribeUsedChain;
FROM Strings IMPORT ConcatCC, CopyCC, ExtractCC, FindC, LengthC;
FROM TimeAndDate IMPORT TimeStamp;
FROM TrapHandler IMPORT CallCommandProc, SetProcDebug;
FROM Utils IMPORT AddExtension, EqualIgnoringCase, ExtractElement;
FROM XDecodeArg IMPORT XGetPresence, XGetStateArg, XGetStringArg;
FROM XIO IMPORT XBlockWrite, XCloseStream, XFindInput, XInputStream, XSelectInput, XWriteByte;

TYPE
    CommandName = ARRAY [0..50] OF CHAR;
    FileName = ARRAY [0..79] OF CHAR;
    Identification = ARRAY [0..127] OF CHAR;
    FileNames = ARRAY [1..4] OF FileName;
    FileInfos = ARRAY [1..4] OF InfoRec;
    CommandNames = ARRAY [0..10] OF CommandName;
    StreamProc = PROCEDURE (CARDINAL) : INTEGER;

VAR
    Interactive : BOOLEAN; (* the user is typing, and it isn't a command file *)
    Finished : BOOLEAN; (* there are no more lines to obey *)
    LineResult : INTEGER; (* of the line that is being obeyed *)
    FilesArguments : DecodedInformation; (* those of the command file, or NIL *)
    DebugStream : CARDINAL;
    JustDot : ARRAY [0..1] OF CHAR;

(* Acorn: 1160C *)
PROCEDURE WriteDebug (c : WORD);
BEGIN
    IF SWriteByte (DebugStream, CARDINAL (c)) < 0 THEN
    END
END WriteDebug;

(* These say nothing if they fail. Acorn: 1161F *)
PROCEDURE PutChar (c : WORD);
VAR
    v4 : INTEGER;
BEGIN
    v4 := SWriteByte (ErrorStream (), CARDINAL (c))
END PutChar;

(* Acorn: 11632 *)
PROCEDURE Put (text : ARRAY OF CHAR);
VAR
    v4 : INTEGER;
    v8 : CARDINAL;
BEGIN
    v4 := SBlockWrite (v8, ErrorStream (), LengthC (text), ADR (text [0]))
END Put;

(* Acorn: 11653 *)
PROCEDURE PutLine (text : ARRAY OF CHAR);
BEGIN
    Put (text);
    PutChar (10)
END PutLine;

(* Acorn: 11668 *)
PROCEDURE Error (code : CARDINAL) : INTEGER;
BEGIN
    RETURN ErrorCode (CliFacility, code, "")
END Error;

(* Acorn: 1167E *)
PROCEDURE ErrorAbout (code : CARDINAL; text : ARRAY OF CHAR) : INTEGER;
BEGIN
    RETURN ErrorCode (CliFacility, code, text)
END ErrorAbout;

(* Reports an error, and makes it the result of the line. If there was one already, the lower
   number is kept. Acorn: 11694 *)
PROCEDURE Check (result : INTEGER);
BEGIN
    IF result < LineResult THEN
        LineResult := Report (result)
    END
END Check;

(* Writes the message of an error, unless that has been done already. Returns the error, changed
   to say that it has. Acorn: 116E5 *)
PROCEDURE Report (error : INTEGER) : INTEGER;
VAR
    big24 : ARRAY [0..20] OF CHAR;
    big24x : ARRAY [0..20] OF CHAR;
    big80 : ARRAY [0..79] OF CHAR;
    v16 : CARDINAL;
    v20 : CARDINAL;
    v24 : CARDINAL;
    v28 : INTEGER;
    unused32 : CARDINAL;

    (* Acorn: 116A9 *)
    PROCEDURE PutNumber (number : CARDINAL);
    BEGIN
            IF number >= 10 THEN
                PutNumber (number DIV 10)
            END;
            PutChar (number MOD 10 + ORD ("0"))
    END PutNumber;

BEGIN
    IF error >= 0 THEN
    ELSIF Extract (error, 28, 30) = 0 THEN
    ELSE
        IF error >= -511 THEN
            Put ("+++ Error -");
            PutNumber (-error)
        ELSE
            v28 := GetErrorMessage (big24, v16, big24x, v20, big80, v24, error);
            Put ("+++ ");
            PutLine (big80);
            Put ("+++ Detected by module ");
            Put (big24)
        END;
        PutLine ("");
        Insert (error, 28, 30, 0)
    END;
    RETURN error
END Report;

(* Reads a line from the input. The end of a command file isn't an error, but there are no more
   lines to obey. When the user is typing, it is, or it may be Escape. Then nothing more can be
   read from that stream, so another is opened. Acorn: 117A4 *)
PROCEDURE ReadLine (VAR line : ARRAY OF CHAR) : INTEGER;
VAR
    r7 : INTEGER;
    r6 : CARDINAL;
BEGIN
    r6 := 0;
    LOOP
        r7 := ReadByte ();
        IF r7 = 126 THEN
            IF CurrentByte () = 10 THEN
                r7 := ReadByte ()
            ELSIF r6 <= HIGH (line) THEN
                line [r6] := "~";
                INC (r6)
            END
        ELSIF (r7 < 0) OR (r7 = 10) THEN
            EXIT
        ELSIF r6 <= HIGH (line) THEN
            line [r6] := CHAR (r7);
            INC (r6)
        END
    END;
    IF r6 <= HIGH (line) THEN
        line [r6] := 0C
    END;
    IF r7 < 0 THEN
        IF NOT Interactive THEN
            Finished := TRUE;
            r7 := 0
        ELSE
            XCloseStream (XInputStream ());
            XSelectInput (XFindInput ("kb:"))
        END
    END;
    RETURN r7
END ReadLine;

(* The help of a command file is in its lines that begin with ".Help". This is called if the user
   asks for it. Acorn: 11830 *)
PROCEDURE ShowFilesHelp ();
VAR
    big256 : ARRAY [0..254] OF CHAR;
BEGIN
    WHILE NOT Finished AND (ReadLine (big256) >= 0) DO
        IF TakeWord (".Help", FALSE, big256) THEN
            XBlockWrite (LengthC (big256), ADR (big256 [0]));
            XWriteByte (10)
        END
    END;
    Finished := FALSE
END ShowFilesHelp;

(* If a line begins with this word, such as ".key", takes it off the line, perhaps with the spaces
   after it. If not, the line stays as it was. Acorn: 11889 *)
PROCEDURE TakeWord (word : ARRAY OF CHAR; takeSpaces : BOOLEAN; VAR line : ARRAY OF CHAR) :
    BOOLEAN;
VAR
    v4 : CARDINAL;
    v8 : CARDINAL;
    r7 : CARDINAL;
    r5 : CARDINAL;
    r4 : CHAR;
BEGIN
    IF line [0] = "$" THEN
        r7 := 1
    ELSE
        r7 := 0
    END;
    v8 := HIGH (line);
    LOOP
        IF r7 > v8 THEN
            RETURN FALSE
        END;
        r4 := line [r7];
        IF r4 = 0C THEN
            RETURN FALSE
        END;
        IF (r4 # " ") AND (r4 # 11C) THEN
            EXIT
        END;
        INC (r7)
    END;
    IF r4 # "." THEN
        RETURN FALSE
    END;
    r5 := 0;
    v4 := LengthC (word);
    REPEAT
        IF (r7 > v8) OR (CapitalCh (line [r7]) # CapitalCh (word [r5])) THEN
            RETURN FALSE
        END;
        INC (r7);
        INC (r5)
    UNTIL r5 = v4;
    IF r7 <= v8 THEN
        r4 := line [r7];
        IF (r4 # 0C) AND (r4 # " ") AND (r4 # 11C) THEN
            RETURN FALSE
        END
    END;
    IF takeSpaces THEN
        WHILE (r7 <= v8) AND ((line [r7] = " ") OR (line [r7] = 11C)) DO
            INC (r7)
        END
    END;
    r5 := 0;
    WHILE (r7 <= v8) AND (line [r7] # 0C) DO
        line [r5] := line [r7];
        INC (r7);
        INC (r5)
    END;
    line [r5] := 0C;
    RETURN TRUE
END TakeWord;

(* Obeys a command file. The result is that of the last line. Acorn: 1197A *)
PROCEDURE Obey (VAR Result : INTEGER; information : ADDRESS;
                FileName, ProcedureName, ProgramName, ArgumentString : ARRAY OF CHAR) : INTEGER;
VAR
    r7 : INTEGER;
    r6 : DecodedInformation;
    v12 : DecodedInformation;
    v16 : BOOLEAN;
    r5 : CARDINAL;
    v24 : INTEGER;
    v28 : INTEGER;
    big128 : Identification;
    big128x : ARRAY [0..127] OF CHAR;
    big256 : ARRAY [0..255] OF CHAR;
    r4 : BOOLEAN;
    v48 : INTEGER;
    unused52 : CARDINAL;

    (* The same without a report. Acorn: 11969 *)
    PROCEDURE CheckQuietly (result : INTEGER);
    BEGIN
            IF result < LineResult THEN
                LineResult := result
            END
    END CheckQuietly;

BEGIN
    AddExtension (FileName, "-cmd", big128x);
    v24 := LineResult;
    r6 := FilesArguments;
    v16 := Finished;
    r4 := Interactive;
    Interactive := FALSE;
    LineResult := 0;
    r7 := FindInput (big128x);
    CheckQuietly (r7);
    IF LineResult < 0 THEN
    ELSE
        CheckQuietly (SelectInput (r7));
        CheckQuietly (ReadLine (big256));
        IF TakeWord (".Identify", TRUE, big256) THEN
            r5 := LengthC (big256);
            IF r5 > 128 THEN
                big256 [128] := 0C
            END;
            CopyCC (big256, big128);
            CheckQuietly (ReadLine (big256))
        ELSE
            big128 := "Command file"
        END;
        IF LineResult < 0 THEN
        ELSE
            IF TakeWord (".key", TRUE, big256) THEN
                CheckQuietly (ArgumentInit (v12, big256, FALSE, TRUE, big128, ShowFilesHelp));
                FilesArguments := v12
            ELSE
                CheckQuietly (ArgumentInit (v12, "Arguments/L", FALSE, TRUE, big128,
                    ShowFilesHelp));
                FilesArguments := v12;
                IF LineResult >= 0 THEN
                    CheckQuietly (InterpretString (big256))
                END
            END;
            IF (LineResult < 0) AND IsStoppedBy (LineResult) THEN
            ELSE
                LineResult := InterpretCommands ()
            END;
            IF IsShown () THEN
                Put ("[[[ End of command file '");
                Put (FileName);
                PutLine ("' ]]]")
            END;
            v48 := DecodeEnd (FilesArguments)
        END
    END;
    FilesArguments := r6;
    Interactive := r4;
    Finished := v16;
    v28 := LineResult;
    LineResult := v24;
    RETURN v28
END Obey;

(* Obeys a command file, as a program. If the program is ended by Stop, as it is after "-help",
   that comes back to here. What was being obeyed before goes on as it was.

   FAULT: this never sets Result, though those who call it look at it. Acorn: 11B3A *)
PROCEDURE ObeyCommands (VAR Result : INTEGER; information : ADDRESS;
                        FileName, ProcedureName, ProgramName, ArgumentString : ARRAY OF CHAR) :
                            INTEGER;
BEGIN
    RETURN CallCommandProc (Obey, Result, information, FileName, ProcedureName, ProgramName,
        ArgumentString)
END ObeyCommands;

    (* Are the lines of a command file shown? The file's own argument "Verbose" says so, or the
       global string CLI$Echo, or how much programs say. Acorn: 11B66 *)
    PROCEDURE IsShown () : BOOLEAN;
    VAR
        v4 : BOOLEAN;
        v8 : BOOLEAN;
        r7 : INTEGER;
        v16 : CARDINAL;
        big20 : ARRAY [0..19] OF CHAR;
    BEGIN
        IF (GetPresence (v4, "Verbose", FilesArguments) >= 0) AND v4 THEN
            r7 := GetStateArg (v8, "Verbose", FilesArguments);
            IF r7 < 0 THEN
                v8 := FALSE
            END
        ELSIF GetGlobalString (big20, v16, "CLI$Echo") >= 0 THEN
            IF StringToBoolean (v8, big20) >= 0 THEN
            ELSE
                v8 := FALSE
            END
        ELSE
            v8 := VerbosityRequired (FilesArguments) >= 3
        END;
        RETURN v8
    END IsShown;

    (* Does this result stop a command file? Only the codes are compared, without the facility.
       With the usual CLI$Stop an error of Panos does, and so does a program's own from -512 to
       -64, but one from -63 to -1 doesn't. If CLI$Stop is 0, nothing does. Acorn: 11C5A *)
    PROCEDURE IsStoppedBy (result : INTEGER) : BOOLEAN;
    VAR
        r7 : INTEGER;
        r6 : CARDINAL;
        r5 : CARDINAL;

        (* The number in the global string CLI$Stop, which can be negative. Acorn: 11BF6 *)
        PROCEDURE StopCode () : INTEGER;
        VAR
                v4 : INTEGER;
                v8 : CARDINAL;
                v12 : CARDINAL;
                big36 : ARRAY [0..34] OF CHAR;
        BEGIN
                IF GetGlobalString (big36, v12, "CLI$Stop") >= 0 THEN
                    IF big36 [0] = "-" THEN
                        IF StringToInteger (v4, big36) >= 0 THEN
                            RETURN v4
                        END
                    ELSIF StringToCardinal (v8, big36) >= 0 THEN
                        RETURN v8
                    END
                END;
                RETURN -64
        END StopCode;

    BEGIN
        IF result >= 0 THEN
            RETURN FALSE
        ELSE
            r7 := StopCode ();
            r5 := Extract (r7, 0, 8);
            r6 := Extract (result, 0, 8);
            IF (r6 > r5) OR (r7 = 0) THEN
                RETURN FALSE
            END;
            RETURN TRUE
        END
    END IsStoppedBy;

    (* Reads lines from the input and obeys them, until the end of a file, an error that stops it,
       or ".quit". Returns the result of the last one. Acorn: 11C99 *)
    PROCEDURE InterpretCommands() : INTEGER;
    VAR
        v4 : CARDINAL;
        v8 : CARDINAL;
        v12 : CARDINAL;
        big256 : ARRAY [0..254] OF CHAR;
        unused20 : CARDINAL;
        v24 : BOOLEAN;
    BEGIN
        Finished := FALSE;
        LOOP
            LineResult := 0;
            ClearErrorInformationCache;
            IF Interactive THEN
                IF GetGlobalString (big256, v4, "CLI$Prompt") >= 0 THEN
                    v8 := 0;
                    v12 := 0;
                    IF (FindC (big256, "<", v8) OR FindC (big256, "\", v12)) AND (Substitute
                        (big256,
                        v4, big256, DecodedInformation (NIL)) >= 0) THEN
                    END;
                    Put (big256)
                END
            END;
            Check (ReadLine (big256));
            IF LineResult < 0 THEN
                SetResultCode (LineResult)
            ELSIF NOT Finished THEN
                Check (InterpretString (big256))
            END;
            IF Finished THEN
                EXIT
            END;
            IF (LineResult < 0) AND NOT Interactive THEN
                IF (GetPresence (v24, "Abandon", FilesArguments) >= 0) AND v24 THEN
                    IF XGetStateArg ("Abandon", FilesArguments) THEN
                        EXIT
                    END
                ELSIF IsStoppedBy (LineResult) THEN
                    EXIT
                END
            END
        END;
        RETURN LineResult
    END InterpretCommands;

    (* Divides a line into the name of a command and its arguments. Returns false if there is
       nothing in it. Acorn: 11DA8 *)
    PROCEDURE Divide (line : ARRAY OF CHAR; VAR name : ARRAY OF CHAR; VAR arguments : ARRAY OF
                  CHAR) : BOOLEAN;
    VAR
        v4 : CARDINAL;
        r6 : CARDINAL;
    BEGIN
        v4 := 0;
        IF ExtractElement (line, v4, name) THEN
            r6 := LengthC (line);
            WHILE (v4 < r6) AND ((line [v4] = " ") OR (line [v4] = 11C)) DO
                INC (v4)
            END;
            ExtractCC (line, v4, r6, arguments);
            RETURN TRUE
        END;
        RETURN FALSE
    END Divide;

    (* Obeys a line. In a command file it must begin with a '$'. A report of an error is written,
       and the result is put in CLI$ResultCode too. FAULT: an error in "<name>" is reported only
       for a line of a command file that is shown. If it isn't, or the user is typing, the line is
       obeyed with "<name>" as it is. Acorn: 12D3C *)
    PROCEDURE InterpretString( Line : ARRAY OF CHAR ) : INTEGER;
    VAR
        r7 : INTEGER;
        v8 : INTEGER;
        v12 : CARDINAL;
        r6 : CARDINAL;
        v20 : CARDINAL;
        v24 : CARDINAL;
        r5 : BOOLEAN;
        r4 : BOOLEAN;
        big52 : CommandName;
        big256 : ARRAY [0..254] OF CHAR;
        big256x : ARRAY [0..254] OF CHAR;
        commandArguments : ARRAY [0..254] OF CHAR;
        big256xxx : ARRAY [0..255] OF CHAR;

        (* Acorn: 11E0A *)
        PROCEDURE Set (arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                big64 : ARRAY [0..62] OF CHAR;
                big256 : ARRAY [0..254] OF CHAR;
                v16 : CARDINAL;
        BEGIN
                Check (DecodeInit (v4, "Name/A,Value/A/L", arguments));
                IF LineResult < 0 THEN
                ELSE
                    Check (GetStringArg (big64, v16, "Name", 1, v4));
                    Check (GetStringArg (big256, v16, "Value", 1, v4));
                    IF LineResult >= 0 THEN
                        Check (SetGlobalString (big64, big256))
                    END;
                    Check (DecodeEnd (v4))
                END
        END Set;

        (* Acorn: 11E9F *)
        PROCEDURE Delete (arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                big64 : ARRAY [0..62] OF CHAR;
                v12 : CARDINAL;
        BEGIN
                Check (DecodeInit (v4, "Name/A", arguments));
                IF LineResult < 0 THEN
                ELSE
                    Check (GetStringArg (big64, v12, "Name", 1, v4));
                    IF LineResult < 0 THEN
                    ELSE
                        Check (DeleteGlobalString (big64))
                    END;
                    Check (DecodeEnd (v4))
                END
        END Delete;

        (* Acorn: 11F0A *)
        PROCEDURE ShowDirectory;
        VAR
                big256 : ARRAY [0..254] OF CHAR;
                v8 : CARDINAL;
        BEGIN
                Check (GetWorkingDirectory (big256, v8));
                IF LineResult < 0 THEN
                ELSE
                    PutLine (big256)
                END
        END ShowDirectory;

        (* The same, from the global string. Acorn: 11F3E *)
        PROCEDURE UsePath;
        VAR
                big256 : ARRAY [0..254] OF CHAR;
                v8 : CARDINAL;
        BEGIN
                IF GetGlobalString (big256, v8, "CLI$Path") < 0 THEN
                    Check (ErrorCode (ControlFacility, 3, ""))
                ELSE
                    Check (SetKnownCommandsPath (big256))
                END
        END UsePath;

        (* Sets the directories where programs are looked for. Acorn: 11F8D *)
        PROCEDURE SetPath (arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                v8 : CARDINAL;
                big256 : ARRAY [0..254] OF CHAR;
        BEGIN
                Check (DecodeInit (v4, "Path/A/L", arguments));
                IF LineResult < 0 THEN
                ELSE
                    Check (GetStringArg (big256, v8, "Path", 1, v4));
                    IF LineResult < 0 THEN
                    ELSE
                        Check (SetGlobalString ("CLI$Path", big256));
                        IF LineResult < 0 THEN
                        ELSE
                            Check (SetKnownCommandsPath (big256))
                        END
                    END;
                    Check (DecodeEnd (v4))
                END
        END SetPath;

        (* Acorn: 12017 *)
        PROCEDURE Cache (arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                big320 : FileNames;
                big64 : ARRAY [0..63] OF CHAR;
                v16 : CARDINAL;
                r7 : CARDINAL;
                r6 : CARDINAL;
                v28 : CARDINAL;
                v32 : CARDINAL;
                v36 : CARDINAL;
                v40 : INTEGER;
                v44 : INTEGER;
                big112 : FileInfos;
                big28 : InfoRec;
                v56 : ADDRESS;
                v60 : CARDINAL;
                v64 : BOOLEAN;
                v68 : CHAR;
        BEGIN
                Check (DecodeInit (v4, "FILE/E/4 As/1 Force/S", arguments));
                IF LineResult >= 0 THEN
                    Check (GetNumberOfValues (v32, "FILE", v4));
                    r7 := 0;
                    v28 := 0;
                    REPEAT
                        INC (r7);
                        Check (GetFileArg (big320 [r7], v16, big112 [r7], "file", r7, v4));
                        IF LineResult >= 0 THEN
                            IF v16 <= 79 THEN
                                big320 [r7] [v16] := 0C
                            END;
                            INC (v28, big112 [r7].params [2])
                        END
                    UNTIL (LineResult < 0) OR (r7 = v32);
                    IF LineResult >= 0 THEN
                        Check (GetNumberOfValues (v36, "as", v4));
                        IF LineResult >= 0 THEN
                            IF v36 = 0 THEN
                                v16 := LengthC (big320 [1]);
                                r6 := v16;
                                LOOP
                                    IF r6 = 0 THEN
                                        EXIT
                                    END;
                                    DEC (r6);
                                    v68 := big320 [1] [r6];
                                    IF (v68 = ".") OR (v68 = ":") THEN
                                        INC (r6);
                                        EXIT
                                    END
                                END;
                                ExtractCC (big320 [1], r6, v16, big64)
                            ELSE
                                Check (GetStringArg (big64, v16, "as", 1, v4))
                            END;
                            IF LineResult >= 0 THEN
                                ConcatCC ("Store:", big64, big64);
                                v64 := SwitchRequired ("Force", v4, FALSE);
                                IF v64 THEN
                                    v40 := GetFileInformation (big28.params, big28.stamp, big64);
                                    IF v40 >= 1 THEN
                                        Insert (big28.params [3], 0, 3, 7);
                                        v44 := SetFileInformation (big64, big28.params,
                                            big28.stamp);
                                        Check (DeleteFile (big64))
                                    ELSE
                                        LineResult := 0
                                    END
                                END;
                                IF LineResult >= 0 THEN
                                    Check (CreateFile (big64, v28));
                                    IF LineResult >= 0 THEN
                                        Check (SetFileInformation (big64, big112 [1].params,
                                            big112
                                            [1].stamp));
                                        IF LineResult >= 0 THEN
                                            Check (StoreFileAddress (v56, v60, big64));
                                            r7 := 0;
                                            WHILE (LineResult >= 0) AND (r7 < v32) DO
                                                INC (r7);
                                                v16 := big112 [r7].params [2];
                                                Check (LoadFile (big320 [r7], v60, v56));
                                                DEC (v60, v16);
                                                INC (v56, v16)
                                            END
                                        END;
                                        IF LineResult < 0 THEN
                                            v44 := DeleteFile (big64)
                                        END
                                    END
                                END
                            END
                        END
                    END;
                    Check (DecodeEnd (v4))
                END
        END Cache;

        (* Writes its arguments, each as a line. If they make no sense as arguments, writes the
           whole text to the error stream as it is. Acorn: 122AE *)
        PROCEDURE Echo (VAR arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                r7 : CARDINAL;
                v12 : CARDINAL;
                v16 : CARDINAL;
                r6 : CARDINAL;
                v24 : CARDINAL;
                v28 : BOOLEAN;
                v32 : BOOLEAN;
                v36 : BOOLEAN;
                v40 : BOOLEAN;
                v44 : BOOLEAN;
                v48 : CARDINAL;
                r5 : INTEGER;
                v56 : CARDINAL;
                big256 : ARRAY [0..255] OF CHAR;
                big80 : ARRAY [0..79] OF CHAR;
        BEGIN
                r5 := DecodeInit (v4,
                    "NL=Line/L/? Chars/K/C/? TERMinate/S CR/S LF/S TO=OUTput/K[OUTPUT:]",
                        arguments);
                IF r5 < 0 THEN
                    PutLine (arguments)
                ELSE
                    Check (GetNumberOfValues (v12, "Line", v4));
                    IF LineResult >= 0 THEN
                        Check (GetPresence (v28, "TERMinate", v4));
                        IF LineResult >= 0 THEN
                            IF v28 THEN
                                Check (GetStateArg (v32, "TERMinate", v4))
                            ELSE
                                v32 := TRUE
                            END
                        END
                    END;
                    IF LineResult >= 0 THEN
                        Check (GetStateArg (v44, "CR", v4))
                    END;
                    IF LineResult >= 0 THEN
                        Check (GetPresence (v36, "LF", v4));
                        IF LineResult >= 0 THEN
                            IF v36 THEN
                                Check (GetStateArg (v40, "LF", v4))
                            ELSE
                                v40 := TRUE
                            END
                        END
                    END;
                    IF LineResult >= 0 THEN
                        Check (GetNumberOfValues (v16, "Chars", v4))
                    END;
                    IF LineResult >= 0 THEN
                        IF v16 > 256 THEN
                            v16 := 256
                        END;
                        Check (GetStringArg (big80, v48, "TO", 1, v4))
                    END;
                    IF LineResult >= 0 THEN
                        IF v48 < 80 THEN
                            big80 [v48] := 0C
                        END;
                        r5 := FindOutput (big80);
                        Check (r5)
                    END;
                    IF LineResult >= 0 THEN
                        r6 := r5;
                        r7 := 0;
                        WHILE (LineResult >= 0) AND (r7 < v16) DO
                            INC (r7);
                            Check (GetCardinalArg (v24, "Chars", r7, v4));
                            big256 [r7 - 1] := CHAR (v24 MOD 256)
                        END;
                        r7 := 0;
                        WHILE (LineResult >= 0) AND (r7 < v16) DO
                            INC (r7);
                            Check (SWriteByte (r6, ORD (big256 [r7 - 1])))
                        END;
                        r7 := 0;
                        WHILE (LineResult >= 0) AND (r7 < v12) DO
                            INC (r7);
                            Check (GetStringArg (big256, v48, "Line", r7, v4));
                            IF LineResult >= 0 THEN
                                Check (SBlockWrite (v56, r6, v48, ADR (big256 [0])));
                                IF (LineResult >= 0) AND ((r7 < v12) OR v32) THEN
                                    IF v44 THEN
                                        Check (SWriteByte (r6, 13))
                                    END;
                                    IF (LineResult >= 0) AND v40 THEN
                                        Check (SWriteByte (r6, 10))
                                    END
                                END
                            END
                        END;
                        r5 := OutputStream ();
                        IF (r5 < 0) OR (r6 # CARDINAL (r5)) THEN
                            r5 := ErrorStream ();
                            IF (r5 < 0) OR (r6 # CARDINAL (r5)) THEN
                                Check (CloseStream (r6))
                            END
                        END
                    END;
                    Check (DecodeEnd (v4))
                END
        END Echo;

        (* Sends the messages of Debug to a stream, or back to the screen. Acorn: 12514 *)
        PROCEDURE SetDebug (arguments : ARRAY OF CHAR);
        VAR
                r7 : INTEGER;
        BEGIN
                IF LengthC (arguments) = 0 THEN
                    IF CloseStream (DebugStream) < 0 THEN
                    END;
                    DebugStream := 0;
                    UseWrch (RawWrch)
                ELSE
                    r7 := FindOutput (arguments);
                    Check (r7);
                    IF r7 < 0 THEN
                    ELSE
                        IF CloseStream (DebugStream) < 0 THEN
                        END;
                        DebugStream := r7;
                        UseWrch (WriteDebug)
                    END
                END
        END SetDebug;

        (* Sets how much is reported of the calls that programs make. Acorn: 12568 *)
        PROCEDURE SetCallDebug (arguments : ARRAY OF CHAR);
        VAR
                v4 : CARDINAL;
                v8 : DecodedInformation;
        BEGIN
                Check (DecodeInit (v8, "Level/C[1]", arguments));
                IF LineResult < 0 THEN
                ELSE
                    Check (GetCardinalArg (v4, "Level", 1, v8));
                    IF LineResult < 0 THEN
                    ELSE
                        SetProcDebug (v4)
                    END;
                    Check (DecodeEnd (v8))
                END
        END SetCallDebug;

        (* Waits for Return, from the keyboard or another stream. Acorn: 125BA *)
        PROCEDURE Wait (arguments : ARRAY OF CHAR);
        VAR
                v4 : DecodedInformation;
                r7 : INTEGER;
                r6 : INTEGER;
                r5 : INTEGER;
                v20 : CARDINAL;
                r4 : INTEGER;
                unused28 : CARDINAL;
                unused32 : CARDINAL;
                big124 : ARRAY [0..123] OF CHAR;
        BEGIN
                Check (DecodeInit (v4, "CONTrol/K[KB:]", arguments));
                IF LineResult < 0 THEN
                ELSE
                    Check (GetStringArg (big124, v20, "control", 1, v4));
                    IF LineResult < 0 THEN
                    ELSE
                        r4 := FindInput (big124);
                        Check (r4);
                        IF LineResult < 0 THEN
                        ELSE
                            r6 := r4;
                            REPEAT
                                r7 := SReadByte (r6)
                            UNTIL (r7 < 0) OR (r7 = 10) OR (r7 = 13);
                            r5 := InputStream ();
                            IF (r5 < 0) OR (r5 # r4) THEN
                                r5 := ControlStream ();
                                IF (r5 < 0) OR (r5 # r4) THEN
                                    Check (CloseStream (r6))
                                END
                            END;
                            Check (r7)
                        END
                    END;
                    Check (DecodeEnd (v4))
                END
        END Wait;

        (* Lists these commands, except those for finding faults. In a command file it does
           nothing, as the lines with ".help" there are for the file's own help. Acorn: 12676 *)
        PROCEDURE ShowHelp (arguments : ARRAY OF CHAR);
        BEGIN
                IF NOT Interactive THEN
                ELSE
                    PutLine ("Command Interpreter V1.28");
                    PutLine ("Commands built-in to the command interpreter are:");
                    PutLine ("");
                    PutLine ("  .quit                     : Exit command interpreter");
                    PutLine ("  .set  <Name> <Value>      : Set global variable");
                    PutLine ("  .delete <Name>            : Delete global variable");
                    PutLine ("  .swd  <Path>              : Set working directory");
                    PutLine ("  .pwd                      : Print working directory");
                    PutLine ("  .obey <File> <ArgList>    : Execute command file");
                    PutLine ("  .run  <File> <ArgList>    : Run a relocatable image");
                    PutLine ("  .path <SearchPath>        : Specify program search path");
                    PutLine
                        ("  .cache <File(s)> [<Name>] : Load/concatenate file(s) to file in store:");
                    PutLine ("  .singleFloppy             : Map drives 1/3/5 to 0/2/4 (for ACW)");
                    PutLine ("  .dualFloppy               : Cancels effect of .singleFloppy");
                    PutLine ("  .compatible               : Make Panos 1.4 compatible with 1.10");
                    PutLine ("  .wait                     : Wait for <return>");
                    PutLine ("  .echo <Message>           : Print message");
                    PutLine ("  .help                     : Print this text")
                END
        END ShowHelp;

        (* Obeys a command that begins with a '.'. A '.' alone is for a remark. Acorn: 1286A *)
        PROCEDURE BuiltIn (name : ARRAY OF CHAR; arguments : ARRAY OF CHAR);
            (* Runs a program or a command file, whose arguments have no '-' in front if they are
               text for it.  FAULT: the X procedures here signal an error. When the user is typing
               there is no program to signal it to, so the name of a file with more than 124
               characters stops Panos. Acorn: 12749 *)
            PROCEDURE StartFile (kind : CHAR; arguments : ARRAY OF CHAR);
            VAR
                        v4 : DecodedInformation;
                        big124 : ARRAY [0..123] OF CHAR;
                        big124x : ARRAY [0..123] OF CHAR;
                        r7 : CARDINAL;
                        v20 : INTEGER;
                        r6 : BOOLEAN;
                        r5 : BOOLEAN;
            BEGIN
                        r6 := Finished;
                        r5 := Interactive;
                        Interactive := TRUE;
                        Check (DecodeInit (v4, "NAME/K, FILEname/A, ARGUMENTS/R['']", arguments));
                        IF LineResult < 0 THEN
                        ELSE
                            r7 := XGetStringArg (big124x, "FILEname", 1, v4);
                            r7 := XGetStringArg (arguments, "ARGUMENTS", 1, v4);
                            IF XGetPresence ("NAME", v4) THEN
                                r7 := XGetStringArg (big124, "NAME", 1, v4)
                            ELSE
                                CopyCC (big124x, big124)
                            END;
                            IF kind = "O" THEN
                                Check (ObeyFile (v20, big124x, big124, arguments))
                            ELSE
                                Check (RunFile (v20, big124x, big124, arguments))
                            END;
                            IF LineResult >= 0 THEN
                                Check (v20)
                            END;
                            Check (DecodeEnd (v4))
                        END;
                        Finished := r6;
                        Interactive := r5
            END StartFile;

        BEGIN
                IF name [1] = 0C THEN
                ELSIF EqualIgnoringCase (".Set", name) THEN
                    Set (arguments)
                ELSIF EqualIgnoringCase (".Swd", name) THEN
                    Check (SetWorkingDirectory (arguments))
                ELSIF EqualIgnoringCase (".Pwd", name) THEN
                    ShowDirectory
                ELSIF EqualIgnoringCase (".Obey", name) THEN
                    StartFile ("O", arguments)
                ELSIF EqualIgnoringCase (".Run", name) THEN
                    StartFile ("R", arguments)
                ELSIF EqualIgnoringCase (".Echo", name) THEN
                    Echo (arguments)
                ELSIF EqualIgnoringCase (".Delete", name) THEN
                    Delete (arguments)
                ELSIF EqualIgnoringCase (".Path", name) THEN
                    SetPath (arguments)
                ELSIF EqualIgnoringCase (".Newcommand", name) THEN
                    UsePath
                ELSIF EqualIgnoringCase (".Wait", name) THEN
                    Wait (arguments)
                ELSIF EqualIgnoringCase (".Help", name) THEN
                    ShowHelp (arguments)
                ELSIF EqualIgnoringCase (".StoreChains", name) THEN
                    DescribeUsedChain
                ELSIF EqualIgnoringCase (".Debug", name) THEN
                    SetDebug (arguments)
                ELSIF EqualIgnoringCase (".ProcDebug", name) THEN
                    SetCallDebug (arguments)
                ELSIF EqualIgnoringCase (".Cache", name) THEN
                    Cache (arguments)
                ELSIF EqualIgnoringCase (".SingleFloppy", name) THEN
                    UseOneDrive (TRUE)
                ELSIF EqualIgnoringCase (".DualFloppy", name) THEN
                    UseOneDrive (FALSE)
                ELSIF EqualIgnoringCase (".Compatible", name) THEN
                    AllLikeDFS := TRUE
                ELSIF EqualIgnoringCase (".NonPanosFS", name) THEN
                    PanosNames := FALSE
                ELSIF EqualIgnoringCase (".Quit", name) THEN
                    Finished := TRUE
                ELSE
                    Check (ErrorCode (CliFacility, 5, name))
                END
        END BuiltIn;

        (* Replaces the name of a command with what it is an alias for, and its arguments with the
           new ones, until it isn't an alias. A name that has been replaced already isn't replaced
           again, so that "Alias$dir" can use "dir" itself. If the arguments don't suit the key
           string of an alias, that is reported, and command_state.result says so. Acorn: 12B39 *)
        PROCEDURE ExpandAliases (VAR name : ARRAY OF CHAR; VAR arguments : ARRAY OF CHAR) :
            INTEGER;
        VAR
                big256 : ARRAY [0..254] OF CHAR;
                big572 : CommandNames;
                big256x : ARRAY [0..254] OF CHAR;
                v16 : CARDINAL;
                v20 : CARDINAL;
                big256xx : ARRAY [0..254] OF CHAR;
                v28 : DecodedInformation;
                r7 : CARDINAL;
        BEGIN
                FOR r7 := 0 TO 10 DO
                    CopyCC (name, big572 [r7]);
                    v20 := 0;
                    WHILE v20 < r7 DO
                        IF EqualIgnoringCase (name, big572 [v20]) THEN
                            RETURN 0
                        END;
                        INC (v20)
                    END;
                    ConcatCC ("Alias$", name, big256);
                    IF GetGlobalString (big256x, v16, big256) < 0 THEN
                        RETURN 0
                    END;
                    IF (big256x [0] = ".") AND Divide (big256x, big256, name) AND
                        EqualIgnoringCase
                        (".Key", big256) THEN
                        v20 := 0;
                        IF FindC (big256x, "~", v20) THEN
                            ExtractCC (big256x, v20 + 1, v16, big256xx);
                            ExtractCC (big256x, 5, v20, big256x);
                            Check (DecodeInit (v28, big256x, arguments));
                            Check (Substitute (big256x, v16, big256xx, v28));
                            Check (DecodeEnd (v28))
                        ELSE
                            RETURN ErrorAbout (3, big572 [r7])
                        END
                    ELSE
                        big256x [v16] := " ";
                        big256x [v16 + 1] := 0C;
                        ConcatCC (big256x, arguments, big256x)
                    END;
                    IF VerbosityRequired (FilesArguments) >= 10 THEN
                        Put ("Aliased => ");
                        PutLine (big256x)
                    END;
                    IF Divide (big256x, name, commandArguments) THEN
                    END
                END;
                RETURN ErrorAbout (2, big572 [0])
        END ExpandAliases;

    BEGIN
        r6 := LengthC (Line);
        v12 := r6;
        LineResult := 0;
        v20 := 0;
        v24 := 0;
        IF (r6 # 0) AND (FindC (Line, "<", v20) OR FindC (Line, "\", v24)) THEN
            r7 := Substitute (big256, v12, Line, FilesArguments);
            IF r7 >= 0 THEN
            ELSE
                v12 := r6;
                CopyCC (Line, big256);
                IF TakeWord (JustDot, FALSE, Line) THEN
                    r7 := 0
                END
            END
        ELSE
            CopyCC (Line, big256);
            r7 := 0
        END;
        IF NOT Interactive AND IsShown () THEN
            IF TakeWord (".Help", FALSE, big256) THEN
                v12 := 0
            ELSE
                PutLine (big256);
                Check (r7)
            END
        END;
        IF v12 # 0 THEN
            IF NOT Interactive THEN
                IF big256 [0] = "$" THEN
                    big256 [0] := " "
                ELSE
                    Finished := TRUE;
                    RETURN Error (1)
                END
            END;
            IF (LineResult >= 0) AND Divide (big256, big256x, commandArguments) THEN
                IF LengthC (big256x) > 50 THEN
                    RETURN Error (4)
                END;
                IF big256x [0] = "." THEN
                    BuiltIn (big256x, commandArguments)
                ELSE
                    CopyCC (big256x, big52);
                    Check (ExpandAliases (big256x, commandArguments));
                    IF LineResult >= 0 THEN
                        IF big256x [0] = "." THEN
                            BuiltIn (big256x, commandArguments)
                        ELSE
                            r4 := Finished;
                            r5 := Interactive;
                            Interactive := TRUE;
                            Check (Execute (v8, big256x, big52, commandArguments));
                            IF LineResult < 0 THEN
                            ELSE
                                Check (v8)
                            END;
                            Interactive := r5;
                            Finished := r4
                        END
                    END
                END
            END;
            SetResultCode (LineResult)
        END;
        RETURN LineResult
    END InterpretString;

    (* Puts a result in the global string that is for it. Acorn: 12F53 *)
    PROCEDURE SetResultCode (result : INTEGER);
    VAR
        big12 : ARRAY [0..10] OF CHAR;
        v8 : CARDINAL;
        v12 : INTEGER;
    BEGIN
        IF CardinalToString (big12, v8, result, 16) >= 0 THEN
            v12 := SetGlobalString ("CLI$ResultCode", big12)
        END
    END SetResultCode;

    (* Acorn: 12F93 *)
    PROCEDURE XInterpretString( Line : ARRAY OF CHAR );
    VAR
        r7 : INTEGER;
    BEGIN
        r7 := InterpretString (Line);
        IF r7 < 0 THEN
            SystemSignal (r7, 2)
        END
    END XInterpretString;

    (* Acorn: 12FAF *)
    PROCEDURE XInterpretCommands();
    VAR
        r7 : INTEGER;
    BEGIN
        r7 := InterpretCommands ();
        IF r7 < 0 THEN
            SystemSignal (LineResult, 0)
        END
    END XInterpretCommands;

    (* A name that ends with '-' has no extension, so nothing is added to it. Acorn: 1308A *)
    PROCEDURE Start ();
    VAR
        v4 : INTEGER;

        (* Obeys a command file if there is one with this name. Acorn: 12FC6 *)
        PROCEDURE ObeyIfThere (name : ARRAY OF CHAR) : BOOLEAN;
        VAR
                big48 : ARRAY [0..47] OF CHAR;
                v8 : INTEGER;
                big16 : OSFileArray;
                big8 : TimeStamp;
        BEGIN
                IF GetFileInformation (big16, big8, name) # 1 THEN
                    RETURN FALSE
                END;
                ConcatCC (".Obey ", name, big48);
                ConcatCC (big48, " -NoVerbose", big48);
                v8 := InterpretString (big48);
                RETURN TRUE
        END ObeyIfThere;

        (* If something fails here, Panos can't start. Acorn: 1303C *)
        PROCEDURE MustOpen (action : StreamProc; stream : INTEGER);
        BEGIN
                IF stream >= 0 THEN
                    stream := action (stream)
                END;
                IF stream < 0 THEN
                    InitialisationFails ("Command", "I/O setup failure")
                END
        END MustOpen;

        (* If something fails here, Panos can't start. Acorn: 13068 *)
        PROCEDURE MustWork (result : INTEGER);
        BEGIN
                Check (result);
                IF result < 0 THEN
                    InitialisationFails ("Command", "- ")
                END
        END MustWork;

    BEGIN
        MustOpen (SelectInput, FindUpdate ("tt:"));
        MustOpen (SelectOutput, FindOutput ("vdu:"));
        MustOpen (SetErrorStream, FindOutput ("vdu:"));
        MustOpen (SetControlStream, FindUpdate ("tt:"));
        LineResult := 0;
        MustWork (SetGlobalString ("CLI$Prompt", "-> "));
        MustWork (SetGlobalString ("CLI$Stop", "-64"));
        MustWork (SetGlobalString ("CLI$ResultCode", "16_4"));
        Interactive := TRUE;
        IF ObeyIfThere ("!Debug-") THEN
        ELSE
            IF InterpretString (".Debug null:") < 0 THEN
            END;
            IF ObeyIfThere ("!Panos-") THEN
            ELSIF ObeyIfThere ("$.!Panos-") THEN
            END
        END;
        v4 := InterpretCommands ()
    END Start;

BEGIN
    FilesArguments := DecodedInformation (NIL);
    DebugStream := 0;
    JustDot [0] := ".";
    JustDot [1] := 0C
END Command.
