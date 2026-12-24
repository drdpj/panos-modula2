IMPLEMENTATION MODULE ModuleCheck;

(* Whether numbers that are found on the stack can be modules.
   This is module 16 of Panos 1.40. *)

FROM ModuleTable IMPORT ModulePointer;

(* Can this be an address? Acorn: 031C8 *)
PROCEDURE IsAddress (address : CARDINAL) : BOOLEAN;
BEGIN
    RETURN (address # 0) AND (address < 1000000H)
END IsAddress;

(* Can this be the address of an entry in the table of modules? Acorn: 031E3 *)
PROCEDURE IsModule (module : ModulePointer) : BOOLEAN;
VAR
    unused : CARDINAL;
BEGIN
    RETURN (CARDINAL (module) MOD 16 = 0) AND (100H <= CARDINAL (module)) AND (CARDINAL (module)
        <= 0FFF0H) AND IsAddress (module^.LinkBase) AND (CARDINAL (module^.LinkBase) MOD 4 = 0)
        AND IsAddress (module^.StaticBase) AND IsAddress (module^.ProgramBase)
END IsModule;

END ModuleCheck.
