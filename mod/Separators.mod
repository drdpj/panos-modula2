IMPLEMENTATION MODULE Separators;

(* The characters that names of files are made with, as strings.
   This is module 22 of Panos 1.40. The names are ours. *)

BEGIN
    Underline [0] := "_";
    Underline [1] := 0C;
    Dollar [0] := "$";
    Dollar [1] := 0C;
    Dot [0] := ".";
    Dot [1] := 0C;
    Colon [0] := ":";
    Colon [1] := 0C;
    Ampersand [0] := "&";
    Ampersand [1] := 0C;
    Dash [0] := "-";
    Dash [1] := 0C;
    Comma [0] := ",";
    Comma [1] := 0C;
    Space [0] := " ";
    Space [1] := 0C
END Separators.
