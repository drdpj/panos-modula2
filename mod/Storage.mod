IMPLEMENTATION MODULE Storage;

(* Allocating records for Panos itself, for NEW and DISPOSE.
   This is module 10 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS;
FROM Store IMPORT SystemAllocateWithTag, SystemDeallocate;

(* Allocates a record that goes when the current program ends. Sets pointer to NIL if there is no
   room. Acorn: 01CB0 *)
PROCEDURE ALLOCATE (VAR pointer : ADDRESS; size : CARDINAL);
VAR
    result : INTEGER;
    oldtag : CARDINAL; (* Nothing uses it. The name is from Panos 0.12. *)
BEGIN
    result := SystemAllocateWithTag (pointer, size, 0);
    IF result < 0 THEN
        pointer := NIL
    END
END ALLOCATE;

(* Gives back a record, and sets the variable to NIL. The size is not used. Acorn: 01CCD *)
PROCEDURE DEALLOCATE (VAR pointer : ADDRESS; size : CARDINAL);
BEGIN
    IF pointer # NIL THEN
        SystemDeallocate (pointer);
        pointer := NIL
    END
END DEALLOCATE;

END Storage.
