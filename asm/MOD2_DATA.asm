; MOD2_DATA - an empty area, so that the linker puts tables before code.
;
; Some modules have code that has to be in the same part of memory as their tables. The linker puts the kind that
; it meets first in front. In Panos 1.40 that is the tables, so in Acorn's module 1, which was made by a program,
; they must have come before the code. With this assembler, code always comes first in an object file. So this
; file has to be the first in the link. As there is only data in it, the linker doesn't count it as a module.
;
; Area 1, tables, at Acorn: 17BE0

        MODULE  MOD2_DATA

        AREADEF tables, [DATA, READ], DOUBLE
        AREA    tables
        EXPORT  First
First

        END
