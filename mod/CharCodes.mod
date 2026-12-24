(* This is module 6 of Panos 1.40. The source is Acorn's own, from its Modula-2 library of 1985. *)

(*
    Title:      CharCodes - Implementation
    LastEdit:   "Wed May 23 09:49:29 1984"
    Author:     Mick Jordan
                Acorn Research Centre
*)

IMPLEMENTATION MODULE CharCodes;

(* Acorn: 00BA0 *)
PROCEDURE CapitalCh(ch: CHAR): CHAR;
    BEGIN
        IF ('a' <= ch) AND (ch <= 'z') THEN
            DEC(ch, 32);
        END (* if *);
        RETURN ch;
    END CapitalCh;

BEGIN
    Digits := "0123456789ABCDEF";
END CharCodes.
