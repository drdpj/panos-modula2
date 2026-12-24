IMPLEMENTATION MODULE XStore;

(* This is module 55 of Panos 1.40. *)

FROM SYSTEM IMPORT ADDRESS;
FROM Signals IMPORT SystemSignal;
FROM Store IMPORT Allocate, AllocateWithTag, Deallocate, DeallocateBottom, DeallocateGroup,
    DeallocateTop, GetNewTag, GetStoreInformation, HeapInformation, HeapTag, ResetHeapEnd,
    ReturnTag, SetHeapEnd, SetStoreTag;

(* Acorn: 17284 *)
PROCEDURE XAllocate(Size: INTEGER): ADDRESS;
VAR
    result : INTEGER;
    address : ADDRESS;
BEGIN
    result := Allocate (address, Size);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END;
    RETURN address
END XAllocate;

(* Acorn: 172A2 *)
PROCEDURE XDeallocate(BlockAddress: ADDRESS );
VAR
    result : INTEGER;
BEGIN
    result := Deallocate (BlockAddress);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XDeallocate;

(* Acorn: 172BA *)
PROCEDURE XDeallocateGroup(Tag: HeapTag );
VAR
    result : INTEGER;
BEGIN
    result := DeallocateGroup (Tag);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XDeallocateGroup;

(* Unlike SetStoreTag, this does not return the old tag. Acorn: 172D2 *)
PROCEDURE XSetStoreTag(Tag: HeapTag );
VAR
    result : INTEGER;
BEGIN
    result := SetStoreTag (Tag);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSetStoreTag;

(* Acorn: 172EA *)
PROCEDURE XGetNewTag(): HeapTag;
VAR
    result : INTEGER;
BEGIN
    result := GetNewTag ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END;
    RETURN result
END XGetNewTag;

(* Acorn: 17301 *)
PROCEDURE XReturnTag(Tag: HeapTag);
VAR
    result : INTEGER;
BEGIN
    result := ReturnTag (Tag);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XReturnTag;

(* Acorn: 17319 *)
PROCEDURE XAllocateWithTag(BytesRequired: CARDINAL;
                           UserTag: HeapTag): ADDRESS;
VAR
    result : INTEGER;
    address : ADDRESS;
BEGIN
    result := AllocateWithTag (address, BytesRequired, UserTag);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END;
    RETURN address
END XAllocateWithTag;

(* Acorn: 1733A *)
PROCEDURE XDeallocateTop(BlockAddress: ADDRESS;
                         SplitAddress: ADDRESS);
VAR
    result : INTEGER;
BEGIN
    result := DeallocateTop (BlockAddress, SplitAddress);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XDeallocateTop;

(* Acorn: 17355 *)
PROCEDURE XDeallocateBottom(BlockAddress: ADDRESS;
                            SplitAddress: ADDRESS);
VAR
    result : INTEGER;
BEGIN
    result := DeallocateBottom (BlockAddress, SplitAddress);
    IF result < 0 THEN
        SystemSignal (result, 2)
    END
END XDeallocateBottom;

(* Acorn: 17370 *)
PROCEDURE XGetStoreInformation(VAR Info: HeapInformation);
VAR
    result : INTEGER;
BEGIN
    result := GetStoreInformation (Info);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XGetStoreInformation;

(* Acorn: 17388 *)
PROCEDURE XSetHeapEnd(HeapEnd: ADDRESS);
VAR
    result : INTEGER;
BEGIN
    result := SetHeapEnd (HeapEnd);
    IF result < 0 THEN
        SystemSignal (result, 1)
    END
END XSetHeapEnd;

(* Acorn: 173A0 *)
PROCEDURE XResetHeapEnd();
VAR
    result : INTEGER;
BEGIN
    result := ResetHeapEnd ();
    IF result < 0 THEN
        SystemSignal (result, 0)
    END
END XResetHeapEnd;

BEGIN

END XStore.
