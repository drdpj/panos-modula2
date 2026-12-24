; MOD2_DATA - the tables of the modules' data, for the debugger. They are empty in Panos.
;
; In Panos 1.40 this must have been part of module 1, which was made by a program. With this assembler, code
; comes first in an object file, but these have to be linked before any code. So they have a file of their own.
; As there is only data in it, the linker doesn't count it as a module.
;
; Area 1, tables, at Acorn: 17BE0

        MODULE  MOD2_DATA

        AREADEF tables, [DATA, READ], DOUBLE
        AREA    tables
        EXPORT  MOD2_GFTUPB
        EXPORT  MOD2_GFT
        EXPORT  MOD2_GFTL
MOD2_GFTUPB
MOD2_GFT
MOD2_GFTL

        END
