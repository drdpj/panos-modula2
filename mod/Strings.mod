(* This is module 9 of Panos 1.40. The source is Acorn's own, from its Modula-2 library of 1985. *)

(*
    Title:      Strings - Implementation
    LastEdit:   "Thu Nov  1 15:55:09 1984"
    Author:     Mick Jordan/Lee Smith
                Acorn Computers.
*)
IMPLEMENTATION MODULE Strings;
(* $T-, $R- *)  (* T+ switched on as necessary throughout *)

FROM SYSTEM IMPORT ADR, MAXCARD;
FROM SystemTypes IMPORT Comparison;
FROM Exceptions IMPORT RAISEC, ArrayIndexOutOfRange;
FROM Storage IMPORT ALLOCATE, DEALLOCATE;
FROM CharCodes IMPORT CapitalCh;

(* FAULT: it doesn't check that there was room. With the heap full, the string is cleared at NIL,
   which is the start of memory.
   Acorn: 0174C *)
PROCEDURE New(n: CARDINAL): String;
(*  allocate a string of length 'l' terminated with 0C *)
VAR  s: String;
BEGIN
    INC(n);
    ALLOCATE(s,n);
    REPEAT
      DEC(n);
      s^[n]:= 0C;
    UNTIL n=0;
    RETURN s;
END New;

(* Acorn: 0176E *)
PROCEDURE LengthC(chars: ARRAY OF CHAR): CARDINAL;
(* Return the number of characters in 'chars' *)
VAR len: CARDINAL;
BEGIN
    len:= 0;
    WHILE (len <= HIGH(chars)) AND (chars[len] # 0C) DO INC(len) END;
    RETURN len
END LengthC;

(* Acorn: 0178E *)
PROCEDURE LengthS(s: String): CARDINAL;
VAR len: CARDINAL;
BEGIN
    len:= 0;
    WHILE s^[len] # 0C DO INC(len) END;
    RETURN len
END LengthS;

(* Acorn: 017A6 *)
PROCEDURE Dispose (VAR s: String);
BEGIN
    DEALLOCATE (s, 0)
END Dispose;

(* Acorn: 017B5 *)
PROCEDURE CopyXX(from, to: String; hFrom, hTo: CARDINAL);
VAR
    i: CARDINAL;
BEGIN
(*  generic copy procedure, with explicit index check *)
    i := 0;
    WHILE (i <= hFrom) AND (from^[i] # 0C) DO
        IF i > hTo THEN
            RAISEC(ArrayIndexOutOfRange)
        ELSE
            to^[i] := from^[i];
        END (* if *);
        INC(i);
    END (* while *);
    IF i <= hTo THEN
        to^[i] := 0C;
    END (* if *);
END CopyXX;

(* Acorn: 017F1 *)
PROCEDURE CopyCC(from: ARRAY OF CHAR; VAR to: ARRAY OF CHAR);
BEGIN
    CopyXX(String(ADR(from)), String(ADR(to)), HIGH(from), HIGH(to));
END CopyCC;

(* Acorn: 0180C *)
PROCEDURE CopyCS(from: ARRAY OF CHAR): String;
VAR  to: String;  l: CARDINAL;
BEGIN
    l:= LengthC(from);
    to:= New(l);
    IF l # 0 THEN
        DEC(l)
    END (* if *);
    CopyXX(String(ADR(from)), to, l, l);
    RETURN to;
END CopyCS;

(* Acorn: 01836 *)
PROCEDURE CopySC(from: String;  VAR to: ARRAY OF CHAR);
BEGIN
    CopyXX(from, String(ADR(to)), MAXCARD, HIGH(to));
END CopySC;

(* Acorn: 01851 *)
PROCEDURE CopySS(from: String): String;
VAR  l: CARDINAL;  to: String;
BEGIN
    l:= LengthS(from);
    to:= New(l);
    IF l # 0 THEN
        DEC(l);
    END (* if *);
    CopyXX(from, to, l, l);
    RETURN to;
END CopySS;

(* Acorn: 01878 *)
PROCEDURE ConcatXX(head, tail: String; hHead, hTail: CARDINAL): String;
VAR  lHead, lTail, lTo: CARDINAL;  i: CARDINAL;  to: String;
BEGIN
(*  generic procedures for ConcatSS, ConcatCS, ConcatSC *)
(*  cannot use LengthS, since original C array may not be null terminated *)
    lHead := 0; lTail := 0;
    WHILE (lHead <= hHead) AND (head^[lHead] # 0C) DO
        INC(lHead)
    END (* while *);
    WHILE (lTail <= hTail) AND (tail^[lTail] # 0C) DO
        INC(lTail)
    END (* while *);

    lTo := lHead + lTail;
    to:= New(lTo);
    i:= 0;
    WHILE i < lHead DO to^[i]:= head^[i];      INC(i) END;
    WHILE i < lTo DO to^[i]:= tail^[i-lHead];  INC(i) END;
    RETURN to;
END ConcatXX;

(* Acorn: 018D7 *)
PROCEDURE ConcatSS(head, tail: String): String;
BEGIN
    RETURN ConcatXX(head, tail, MAXCARD, MAXCARD);
END ConcatSS;

(* Acorn: 018F2 *)
PROCEDURE ConcatCS(head: ARRAY OF CHAR;  tail: String): String;
BEGIN
    RETURN ConcatXX(String(ADR(head)), tail, HIGH(head), MAXCARD);
END ConcatCS;

(* Acorn: 0190D *)
PROCEDURE ConcatSC(head: String; tail: ARRAY OF CHAR): (* to *) String;
BEGIN
    RETURN ConcatXX(head, String(ADR(tail)), MAXCARD, HIGH(tail));
END ConcatSC;

(* Acorn: 01928 *)
PROCEDURE ConcatCC(head, tail: ARRAY OF CHAR; VAR to: ARRAY OF CHAR);
VAR i, j, highTail: CARDINAL;
    tailCopy: String;
    copied: BOOLEAN;
BEGIN
(*  care needed, since to=head or to=tail is ok but compiler
    might optimise to call by reference
*)
    IF ADR(tail) = ADR(to) THEN   (* same array (call by reference) *)
        tailCopy := CopyCS(tail); highTail := MAXCARD; copied := TRUE;
    ELSE
        tailCopy := String(ADR(tail)); highTail := HIGH(tail); copied := FALSE;
    END (* if *);
    IF ADR(head) # ADR(to) THEN
        CopyCC(head, to);
    END (* if *);

    i := 0; j := LengthC(head);
    WHILE (i <= highTail) AND (tailCopy^[i] # 0C) DO
        IF (i+j) > HIGH(to) THEN
            RAISEC(ArrayIndexOutOfRange);
        ELSE
            to[i+j] := tailCopy^[i];
        END (* if *);
        INC(i);
    END (* while *);
    IF i+j <= HIGH(to) THEN
        to[i+j] := 0C;
    END (* if *);

    IF copied THEN
      Dispose(tailCopy);
    END;
END ConcatCC;

(* *** comparison and equality primitives *** *)

(* Acorn: 019D1 *)
PROCEDURE EqualCC(l, r: ARRAY OF CHAR): BOOLEAN;
VAR  i: CARDINAL;
BEGIN
    i:= 0;
    WHILE (i <= HIGH(l)) AND (i <= HIGH(r)) DO
        IF l[i] # r[i] THEN
            RETURN FALSE;
        ELSIF l[i] = 0C THEN
            RETURN TRUE; (* cos r[i] = 0C by above equality *)
        ELSE
            INC(i);
        END (* if *);
    END (* while *);
    (* fallen off the end of one, equal so far *)
    IF i > HIGH(l) THEN
        RETURN (i > HIGH(r)) OR (r[i] = 0C);
    ELSE
        RETURN (i > HIGH(l)) OR (l[i] = 0C);
    END (* if *);
END EqualCC;

(* Acorn: 01A46 *)
PROCEDURE EqualSS(l, r: String): BOOLEAN;
VAR
    i: CARDINAL;
BEGIN
    i := 0;
    LOOP
        IF l^[i] # r^[i] THEN
            RETURN FALSE;
        ELSIF l^[i] = 0C THEN
            RETURN TRUE (* cos r^[i] = 0C by above equality *)
        ELSE
            INC(i);
        END (* if *);
    END (* loop *);
END EqualSS;

(* Acorn: 01A72 *)
PROCEDURE EqualCS(chars: ARRAY OF CHAR; s: String): BOOLEAN;
VAR
    i: CARDINAL;
BEGIN
    i := 0;
    LOOP
        IF (i > HIGH(chars)) THEN
            RETURN s^[i] = 0C;
        ELSIF chars[i] # s^[i] THEN
            RETURN FALSE;
        ELSIF s^[i] = 0C THEN
            RETURN chars[i] = 0C;
        ELSE
            INC(i);
        END (* if *);
    END (* loop *);
END EqualCS;

(* Acorn: 01AC0 *)
PROCEDURE CompareXX(l, r: String; hl, hr: CARDINAL;
                    c: CaseMode): Comparison;
(* Compare two strings *)
VAR  i: CARDINAL;  c1, c2: CHAR;
BEGIN
    i:= 0;
    WHILE (i <= hl) AND (i <= hr) DO
        c1:= l^[i];  c2:= r^[i];
        IF (c1 = 0C) AND (c2 = 0C) THEN RETURN EQ END;
        IF c = IgnoreCase THEN
            c1 := CapitalCh(c1); c2 := CapitalCh(c2);
        END (* if *);
        IF c1 = c2 THEN
            INC(i)
        ELSE
            IF c1 < c2 THEN RETURN LT ELSE RETURN GT END;
        END;
    END (* while *);
    (* fallen off the end of one, equal so far *)
    IF hl = hr THEN
        RETURN EQ
    ELSIF i > hl THEN
        IF (i > hr) OR (r^[i] = 0C) THEN
            RETURN EQ
        ELSE
            RETURN LT
        END (* if *);
    ELSE
        IF (i > hl) OR (l^[i] = 0C) THEN
            RETURN EQ
        ELSE
            RETURN GT
        END (* if *);
    END (* if *);
END CompareXX;

(* Acorn: 01B54 *)
PROCEDURE CompareCC(l, r: ARRAY OF CHAR; c: CaseMode): Comparison;
BEGIN
    RETURN CompareXX(String(ADR(l)), String(ADR(r)), HIGH(l), HIGH(r), c);
END CompareCC;

(* Acorn: 01B72 *)
PROCEDURE CompareSS(l, r: String; c: CaseMode): Comparison;
BEGIN
    RETURN CompareXX(l, r, MAXCARD, MAXCARD, c);
END CompareSS;

(* Acorn: 01B90 *)
PROCEDURE CompareCS(l: ARRAY OF CHAR;  r: String; c: CaseMode): Comparison;
BEGIN
    RETURN CompareXX(String(ADR(l)), r, HIGH(l), MAXCARD, c);
END CompareCS;

(* Acorn: 01BAE *)
PROCEDURE FindC(s: ARRAY OF CHAR; ch: CHAR; VAR index: CARDINAL): BOOLEAN;
VAR i: CARDINAL;
BEGIN
    i := 0;
    WHILE (i <= HIGH(s)) AND (s[i] # 0C) DO
        IF (s[i] = ch) AND (i >= index) THEN index := i; RETURN TRUE ELSE INC(i) END;
    END;
    (* Assert: i > HIGH(s) OR s[i] = 0C *)
    index := i;
    RETURN FALSE;
END FindC;

(* Acorn: 01BF0 *)
PROCEDURE FindS(s: String;  ch: CHAR;  VAR index: CARDINAL): BOOLEAN;
VAR i: CARDINAL;
BEGIN
    i := 0;
    WHILE (s^[i] # 0C) DO
        IF (s^[i] = ch) AND (i >= index) THEN index := i; RETURN TRUE ELSE INC(i) END;
    END;
    (* Assert: s[i] = 0C *)
    index := i;
    RETURN FALSE;
END FindS;

(* FAULT: the checks of the indexes are one too late, so one element past the end of either array
   can be read or written.
   Acorn: 01C26 *)
PROCEDURE ExtractCC(from: ARRAY OF CHAR;  lwb, upb: CARDINAL;
                    VAR to: ARRAY OF CHAR);
    (* *** includes from[lwb];  excludes from[upb] *** *)
VAR j: CARDINAL;
BEGIN
    j:=0;
    WHILE (lwb < upb) DO
    (* $T+ *)
        to[j]:= from[lwb];  INC(j);  INC(lwb);
    (* $T= *)
    END (* while *);
    IF j <= HIGH(to) THEN
        to[j]:= 0C;
    END (* if *);
END ExtractCC;

(* Acorn: 01C65 *)
PROCEDURE ExtractSS(from: String;  lwb, upb: CARDINAL): String;
VAR j: CARDINAL;
    to: String;
BEGIN
    j:=0;
    IF lwb < upb THEN
        to := New(upb-lwb);
    ELSE
        to := New(0);
    END (* if *);
    WHILE (lwb < upb) DO
        to^[j]:= from^[lwb];  INC(j);  INC(lwb);
    END (* while *);
    RETURN to;
END ExtractSS;

END Strings.
