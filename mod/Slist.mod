(* This is module 50 of Panos 1.40. The source is Acorn's own, from its Modula-2 library of 1985. *)

(*
    Title:      Singly-linked list package - Implementation
    LastEdit:   "Tue May  3 16:44:15 1983"
    Author:     Mick Jordan
                Cambridge University Computer Laboratory

*)

IMPLEMENTATION MODULE Slist;

FROM SYSTEM IMPORT ADDRESS, WORD, ADR;

(* Acorn: 16930 *)
PROCEDURE Add(VAR listhead: ADDRESS; newelement: ADDRESS);
BEGIN
    newelement^ := WORD(listhead);
    listhead := newelement;
END Add;

(* Acorn: 16942 *)
PROCEDURE AddE(VAR listhead: ADDRESS; newelement: ADDRESS);
VAR t, tf: ADDRESS;
BEGIN
    t := ADR(listhead);
    LOOP
        tf := ADDRESS(t^);
        IF tf = NIL THEN EXIT;
        ELSE
            t := tf;                            (* onto next *)
        END;
    END;
    t^ := WORD(newelement);
    newelement^ := WORD(NIL);
END AddE;

(* Acorn: 16966 *)
PROCEDURE JoinE(VAR listhead: ADDRESS; newlist: ADDRESS);
VAR t, tf: ADDRESS;
BEGIN
    t := ADR(listhead);
    LOOP
        tf := ADDRESS(t^);
        IF tf = NIL THEN EXIT;
        ELSE
            t := tf;                            (* onto next *)
        END;
    END;
    t^ := WORD(newlist);
END JoinE;

(* Acorn: 16985 *)
PROCEDURE Remove(VAR listhead: ADDRESS; element: ADDRESS);
VAR t, tf: ADDRESS;

BEGIN
    t := ADR(listhead);
    LOOP
        tf := ADDRESS(t^);
        IF tf = NIL THEN EXIT
        ELSIF tf = element THEN                 (* match *)
            t^ := tf^;                          (* remove it *)
            EXIT;
        ELSE
            t := tf;                            (* onto next *)
        END;
    END;
END Remove;

(* Puts an element into a list that is in order, after all those that Precedes says are
   before it. This isn't in the library of 1985. Its name is ours. Acorn: 169AD *)
PROCEDURE AddInOrder(VAR listhead: ADDRESS; newelement: ADDRESS; Precedes: Comparator);
VAR t, tf: ADDRESS;
BEGIN
    t := ADR(listhead);
    LOOP
        tf := ADDRESS(t^);
        IF (tf = NIL) OR NOT Precedes(tf, newelement) THEN EXIT END;
        t := tf;
    END;
    newelement^ := WORD(tf);
    t^ := WORD(newelement);
END AddInOrder;

END Slist .
