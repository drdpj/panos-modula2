; MOD2_INIT - starts every other module, and then Panos.
;
; This is module 1 of Panos 1.40. Acorn's linker makes such a module for a program. In 0.12 it was a source
; file, m2linit, and the names are from there. A module comes after those that it imports.

        MODULE  MOD2_INIT

        IMPORTC SYSTEM_Start = 'SYSTEM'.'_SYSTEM'
        IMPORTC TKRegisters_Start = 'TKRegisters'.'_TKRegisters'
        IMPORTC CharCodes_Start = 'CharCodes'.'_CharCodes'
        IMPORTC SystemTypes_Start = 'SystemTypes'.'_SystemTypes'
        IMPORTC Debug_Start = 'Debug'.'_Debug'
        IMPORTC ModuleTable_Start = 'ModuleTable'.'_ModuleTable'
        IMPORTC ModuleCheck_Start = 'ModuleCheck'.'_ModuleCheck'
        IMPORTC Backtrace_Start = 'Backtrace'.'_Backtrace'
        IMPORTC Failures_Start = 'Failures'.'_Failures'
        IMPORTC Fields_Start = 'Fields'.'_Fields'
        IMPORTC Sets_Start = 'Sets'.'_Sets'
        IMPORTC TKCalls_Start = 'TKCalls'.'_TKCalls'
        IMPORTC Separators_Start = 'Separators'.'_Separators'
        IMPORTC Utils_Start = 'Utils'.'_Utils'
        IMPORTC PanosVersion_Start = 'PanosVersion'.'_PanosVersion'
        IMPORTC TrapHandler_Start = 'TrapHandler'.'_TrapHandler'
        IMPORTC Signals_Start = 'Signals'.'_Signals'
        IMPORTC Blocks_Start = 'Blocks'.'_Blocks'
        IMPORTC GlobalString_Start = 'GlobalString'.'_GlobalString'
        IMPORTC IO_Start = 'IO'.'_IO'
        IMPORTC ErrorOutput_Start = 'ErrorOutput'.'_ErrorOutput'
        IMPORTC Convert_Start = 'Convert'.'_Convert'
        IMPORTC Random_Start = 'Random'.'_Random'
        IMPORTC XIO_Start = 'XIO'.'_XIO'
        IMPORTC XDecodeArg_Start = 'XDecodeArg'.'_XDecodeArg'
        IMPORTC Command_Start = 'Command'.'_Command'
        IMPORTC Program_Start = 'Program'.'_Program'
        IMPORTC DecodeArg_Start = 'DecodeArg'.'_DecodeArg'
        IMPORTC Handler_Start = 'Handler'.'_Handler'
        IMPORTC FileStream_Start = 'FileStream'.'_FileStream'
        IMPORTC Econet_Start = 'Econet'.'_Econet'
        IMPORTC HostFiles_Start = 'HostFiles'.'_HostFiles'
        IMPORTC Printer_Start = 'Printer'.'_Printer'
        IMPORTC BBC_Start = 'BBC'.'_BBC'
        IMPORTC SerialPort_Start = 'SerialPort'.'_SerialPort'
        IMPORTC NullDevice_Start = 'NullDevice'.'_NullDevice'
        IMPORTC Console_Start = 'Console'.'_Console'
        IMPORTC StoreDevice_Start = 'StoreDevice'.'_StoreDevice'
        IMPORTC IOSupport_Start = 'IOSupport'.'_IOSupport'
        IMPORTC Wild_Start = 'Wild'.'_Wild'
        IMPORTC Slist_Start = 'Slist'.'_Slist'
        IMPORTC Sort_Start = 'Sort'.'_Sort'
        IMPORTC File_Start = 'File'.'_File'
        IMPORTC LinkTable_Start = 'LinkTable'.'_LinkTable'
        IMPORTC Loader_Start = 'Loader'.'_Loader'
        IMPORTC Store_Start = 'Store'.'_Store'
        IMPORTC Storage_Start = 'Storage'.'_Storage'
        IMPORTC Strings_Start = 'Strings'.'_Strings'
        IMPORTC TimeAndDate_Start = 'TimeAndDate'.'_TimeAndDate'
        IMPORTC Error_Start = 'Error'.'_Error'
        IMPORTC Exceptions_Start = 'Exceptions'.'_Exceptions'
        IMPORTC Dump_Start = 'Dump'.'_Dump'
        IMPORTC XFile_Start = 'XFile'.'_XFile'
        IMPORTC XStore_Start = 'XStore'.'_XStore'
        IMPORTC Panos_Start = 'Panos'.'_Panos'
        IMPORTC SYSTEM_INIT = 'SYSTEM'.'INIT'
        IMPORTC SYSTEM_EXIT = 'SYSTEM'.'EXIT'


        AREADEF code_frame, [CODE, READ], DOUBLE

        AREADEF data, [DATA, READ], DOUBLE

; The tables of the modules' data, for the debugger. They are empty in Panos.
; Area 2, data, at Acorn: 17BE0
        AREA    data
        EXPORT  MOD2_GFTUPB
        EXPORT  MOD2_GFT
        EXPORT  MOD2_GFTL
MOD2_GFTUPB
MOD2_GFT
MOD2_GFTL
        DEFSB   MOD2_GFT

        AREA    code_frame

;------------------------------------------------------------------------------
; Where the program begins. Acorn: 18DA8
        ENTRY
        ENTER   [], 0
        CXP     SYSTEM_Start
        CXP     TKRegisters_Start
        CXP     CharCodes_Start
        CXP     SystemTypes_Start
        CXP     Debug_Start
        CXP     ModuleTable_Start
        CXP     ModuleCheck_Start
        CXP     Backtrace_Start
        CXP     Failures_Start
        CXP     Fields_Start
        CXP     Sets_Start
        CXP     TKCalls_Start
        CXP     Separators_Start
        CXP     Utils_Start
        CXP     PanosVersion_Start
        CXP     TrapHandler_Start
        CXP     Signals_Start
        CXP     Blocks_Start
        CXP     GlobalString_Start
        CXP     IO_Start
        CXP     ErrorOutput_Start
        CXP     Convert_Start
        CXP     Random_Start
        CXP     XIO_Start
        CXP     XDecodeArg_Start
        CXP     Command_Start
        CXP     Program_Start
        CXP     DecodeArg_Start
        CXP     Handler_Start
        CXP     FileStream_Start
        CXP     Econet_Start
        CXP     HostFiles_Start
        CXP     Printer_Start
        CXP     BBC_Start
        CXP     SerialPort_Start
        CXP     NullDevice_Start
        CXP     Console_Start
        CXP     StoreDevice_Start
        CXP     IOSupport_Start
        CXP     Wild_Start
        CXP     Slist_Start
        CXP     Sort_Start
        CXP     File_Start
        CXP     LinkTable_Start
        CXP     Loader_Start
        CXP     Store_Start
        CXP     Storage_Start
        CXP     Strings_Start
        CXP     TimeAndDate_Start
        CXP     Error_Start
        CXP     Exceptions_Start
        CXP     Dump_Start
        CXP     XFile_Start
        CXP     XStore_Start
        CXP     SYSTEM_INIT
        CXP     Panos_Start
        CXP     SYSTEM_EXIT

        END
