; ===========================================================================
; SP-DOS - programs\basic\words.asm
;
; The language's own words: the keywords, with the routines for the
; statements they start, the built-in functions, and the operations for each
; type.
; ===========================================================================

; keyword: a word and, if it can start a statement, the routine for that.
; It gets a number, K_word.
kw_next = 0
macro keyword word, routine
{
        kw_next = kw_next + 1
        K_#word = kw_next
        db      `word, 0
        if routine eq
                dd      0
        else
                dd      routine - SpxFile
        end if
}

Keywords:
        ; (These five are in the order of the types.)
        keyword DEFINT, st_deftype
        keyword DEFLNG, st_deftype
        keyword DEFSNG, st_deftype
        keyword DEFDBL, st_deftype
        keyword DEFSTR, st_deftype

        keyword PRINT, st_print
        keyword LPRINT, st_print
        keyword WRITE, st_write
        keyword INPUT, st_input
        keyword LINE, st_line
        keyword LET, st_let
        keyword IF, st_if
        keyword THEN
        keyword ELSE
        keyword ELSEIF
        keyword END, st_end
        keyword FOR, st_for
        keyword TO
        keyword STEP
        keyword NEXT
        keyword DO, st_do
        keyword LOOP
        keyword WHILE, st_while
        keyword WEND
        keyword UNTIL
        keyword EXIT, st_exit
        keyword SELECT, st_select
        keyword CASE
        keyword IS
        keyword GOTO, st_goto
        keyword GOSUB, st_gosub
        keyword RETURN, st_return
        keyword ON, st_on
        keyword RESUME, st_resume
        keyword ERROR, st_error
        keyword SYSTEM, st_system
        keyword STOP, st_stop
        keyword CALL, st_call
        keyword SUB, st_proc
        keyword FUNCTION, st_proc
        keyword DEF, st_def
        keyword DECLARE, st_skip
        keyword DIM, st_dim
        keyword REDIM, st_redim
        keyword COMMON, st_common
        keyword SHARED, st_shared
        keyword STATIC, st_static
        keyword ERASE, st_erase
        keyword OPTION, st_option
        keyword CONST, st_const
        keyword TYPE, st_type
        keyword AS
        keyword USING
        keyword DATA
        keyword REM
        keyword READ, st_read
        keyword RESTORE, st_restore
        keyword OPEN, st_open
        keyword CLOSE, st_close
        keyword GET, st_get
        keyword PUT, st_put
        keyword FIELD, st_field
        keyword LSET, st_lset
        keyword RSET, st_rset
        keyword SWAP, st_swap
        keyword CLS, st_cls
        keyword COLOR, st_color
        keyword LOCATE, st_locate
        keyword SCREEN, st_screen
        keyword WIDTH, st_width
        keyword SLEEP, st_sleep
        keyword RANDOMIZE, st_randomize
        keyword BEEP, st_beep
        keyword SOUND, st_sound
        keyword PLAY, st_play
        keyword CLEAR, st_clear
        keyword RUN, st_run
        keyword KILL, st_kill
        keyword FILES, st_files
        keyword RESET, st_reset
        keyword CHDIR, st_chdir
        keyword MKDIR, st_mkdir
        keyword RMDIR, st_rmdir
        keyword SHELL, st_shell
        keyword NAME, st_name
        keyword BLOAD, st_bload
        keyword BSAVE, st_bsave
        keyword POKE, st_poke
        keyword OUT, st_out
        keyword WAIT, st_wait
        keyword KEY, st_key
        keyword PSET, st_pset
        keyword PRESET, st_preset
        keyword CIRCLE, st_circle
        keyword PAINT, st_paint
        keyword DRAW, st_draw
        keyword PALETTE, st_palette
        keyword VIEW, st_view
        keyword WINDOW, st_window
        keyword PCOPY, st_pcopy
        keyword CHAIN, st_unsupported
        keyword LOCK, st_unsupported
        keyword UNLOCK, st_unsupported
        keyword AND
        keyword OR
        keyword XOR
        keyword EQV
        keyword IMP
        keyword NOT
        keyword MOD
        ; Words that can also be a variable's name.
        K_SOFT = kw_next + 1
        keyword MID, st_mid
        keyword SEEK, st_seek
        keyword SEG
        keyword TAB
        keyword SPC
        keyword OFF
        keyword LIST
        keyword BYVAL
        keyword ACCESS
        keyword OUTPUT
        keyword APPEND
        keyword RANDOM
        keyword BINARY
        keyword INTEGER
        keyword LONG
        keyword SINGLE
        keyword DOUBLE
        keyword STRING
        db      0

; function: its name, 1 if it ends with $, the type it returns, the fewest and
; the most arguments, the operation, and a letter for each argument: S a
; string, D a DOUBLE, I an INTEGER, L a LONG, F a SINGLE.
macro function name, dollar, type, least, most, routine, letters
{
        local   start
        db      name, 0
        db      dollar, type, 0, least, most
        dd      routine - SpxFile
start:
        if ~ letters eq
        db      letters
        end if
        rb_fill = 4 - ($ - start)
        times   rb_fill db 0
}
; special: one with a routine of its own, in expr.asm.
macro special name, dollar, routine
{
        db      name, 0
        db      dollar, 0, 1, 0, 0
        dd      routine - SpxFile
        dd      0
}

Functions:
        function 'LEFT', 1, T_STR, 2, 2, op_left, 'SD'
        function 'RIGHT', 1, T_STR, 2, 2, op_right, 'SD'
        function 'MID', 1, T_STR, 2, 3, op_mid, 'SDD'
        function 'LTRIM', 1, T_STR, 1, 1, op_ltrim, 'S'
        function 'RTRIM', 1, T_STR, 1, 1, op_rtrim, 'S'
        function 'UCASE', 1, T_STR, 1, 1, op_ucase, 'S'
        function 'LCASE', 1, T_STR, 1, 1, op_lcase, 'S'
        function 'SPACE', 1, T_STR, 1, 1, op_space, 'D'
        function 'CHR', 1, T_STR, 1, 1, op_chr, 'D'
        function 'ASC', 0, T_INT, 1, 1, op_asc, 'S'
        function 'VAL', 0, T_DBL, 1, 1, op_val, 'S'
        function 'HEX', 1, T_STR, 1, 1, op_hex, 'D'
        function 'OCT', 1, T_STR, 1, 1, op_oct, 'D'
        function 'SGN', 0, T_INT, 1, 1, op_sgn, 'D'
        function 'EOF', 0, T_INT, 1, 1, op_eof, 'D'
        function 'LOF', 0, T_LNG, 1, 1, op_lof, 'D'
        function 'LOC', 0, T_LNG, 1, 1, op_loc, 'D'
        function 'SEEK', 0, T_LNG, 1, 1, op_seek_fn, 'D'
        function 'FREEFILE', 0, T_INT, 0, 0, op_freefile
        function 'ERR', 0, T_INT, 0, 0, op_err
        function 'ERL', 0, T_LNG, 0, 0, op_erl
        function 'TIMER', 0, T_SNG, 0, 0, op_timer
        function 'INKEY', 1, T_STR, 0, 0, op_inkey
        function 'DATE', 1, T_STR, 0, 0, op_date
        function 'TIME', 1, T_STR, 0, 0, op_time
        function 'CSRLIN', 0, T_INT, 0, 0, op_csrlin
        function 'POS', 0, T_INT, 1, 1, op_pos, 'D'
        function 'COMMAND', 1, T_STR, 0, 0, op_command
        function 'ENVIRON', 1, T_STR, 1, 1, op_environ, 'S'
        function 'MKI', 1, T_STR, 1, 1, op_mki, 'I'
        function 'MKL', 1, T_STR, 1, 1, op_mkl, 'L'
        function 'MKS', 1, T_STR, 1, 1, op_mkl, 'F'
        function 'MKD', 1, T_STR, 1, 1, op_mkd, 'D'
        function 'CVI', 0, T_INT, 1, 1, op_cvi, 'S'
        function 'CVL', 0, T_LNG, 1, 1, op_cvl, 'S'
        function 'CVS', 0, T_SNG, 1, 1, op_cvs, 'S'
        function 'CVD', 0, T_DBL, 1, 1, op_cvd, 'S'
        function 'INPUT', 1, T_STR, 1, 2, op_input_chars, 'DD'
        function 'PEEK', 0, T_INT, 1, 1, op_peek, 'D'
        function 'INP', 0, T_INT, 1, 1, op_inp, 'D'
        function 'LPOS', 0, T_INT, 1, 1, op_lpos, 'D'
        function 'SETMEM', 0, T_LNG, 1, 1, op_setmem, 'D'
        function 'PMAP', 0, T_SNG, 2, 2, op_pmap, 'DD'
        function 'SCREEN', 0, T_INT, 2, 3, op_screen_fn, 'DDD'
        function 'PLAY', 0, T_INT, 1, 1, op_play_count, 'D'
        special 'LEN', 0, fn_len
        special 'STRING', 1, fn_string
        special 'INSTR', 0, fn_instr
        special 'STR', 1, fn_str
        special 'INT', 0, fn_int
        special 'FIX', 0, fn_fix
        special 'ABS', 0, fn_abs
        special 'SQR', 0, fn_sqr
        special 'SIN', 0, fn_sin
        special 'COS', 0, fn_cos
        special 'TAN', 0, fn_tan
        special 'ATN', 0, fn_atn
        special 'LOG', 0, fn_log
        special 'EXP', 0, fn_exp
        special 'CINT', 0, fn_cint
        special 'CLNG', 0, fn_clng
        special 'CSNG', 0, fn_csng
        special 'CDBL', 0, fn_cdbl
        special 'RND', 0, fn_rnd
        special 'FRE', 0, fn_fre
        special 'LBOUND', 0, fn_lbound
        special 'UBOUND', 0, fn_ubound
        special 'POINT', 0, fn_point
        special 'VARSEG', 0, fn_varseg
        special 'VARPTR', 0, fn_varptr
        special 'SADD', 0, fn_unsupported
        special 'STICK', 0, fn_unsupported
        special 'STRIG', 0, fn_unsupported
        special 'PEN', 0, fn_unsupported
        special 'FILEATTR', 0, fn_unsupported
        special 'IOCTL', 1, fn_unsupported
        special 'ERDEV', 0, fn_unsupported
        db      0

; --- Operations by type ----------------------------------------------------
; Each table has a dword for types 0 (unused), INTEGER, LONG, SINGLE, DOUBLE.
macro ops [routine]
{
        if routine eq 0
                dd      0
        else
                dd      routine - SpxFile
        end if
}

; From a type (rows of 5) to a type.
ConvertOps:
        ops     0, 0, 0, 0, 0
        ops     0, 0, 0, op_int_sng_cv, op_int_dbl_cv
        ops     0, op_lng_int, 0, op_int_sng_cv, op_int_dbl_cv
        ops     0, op_sng_int, op_sng_lng, 0, op_sng_dbl
        ops     0, op_dbl_int, op_dbl_lng, op_dbl_sng, 0
ConvertUnderOps:
        ops     0, 0, 0, 0, 0
        ops     0, 0, 0, op2_int_sng_cv, op2_int_dbl_cv
        ops     0, op2_lng_int, 0, op2_int_sng_cv, op2_int_dbl_cv
        ops     0, op2_sng_int, op2_sng_lng, 0, op2_sng_dbl
        ops     0, op2_dbl_int, op2_dbl_lng, op2_dbl_sng, 0
NegOps:
        ops     0, op_neg_int, op_neg_lng, op_neg_sng, op_neg_dbl
AbsOps:
        ops     0, op_abs_int, op_abs_lng, op_abs_sng, op_abs_dbl
; OPR_ADD and on, rows of 5.
ArithOps:
        ops     0, op_add_int, op_add_lng, op_add_sng, op_add_dbl
        ops     0, op_sub_int, op_sub_lng, op_sub_sng, op_sub_dbl
        ops     0, op_mul_int, op_mul_lng, op_mul_sng, op_mul_dbl
        ops     0, 0, 0, op_div_sng, op_div_dbl
        ops     0, 0, 0, op_pow_sng, op_pow_dbl
        ops     0, op_idiv_int, op_idiv_lng, 0, 0
        ops     0, op_mod, op_mod, 0, 0
        ops     0, op_and, op_and, 0, 0
        ops     0, op_or, op_or, 0, 0
        ops     0, op_xor, op_xor, 0, 0
        ops     0, op_eqv, op_eqv, 0, 0
        ops     0, op_imp, op_imp, 0, 0
; OPR_EQ and on: whole numbers, SINGLE, DOUBLE, strings.
CompareOps:
        ops     op_eq_int, op_eq_sng, op_eq_dbl, op_eq_str
        ops     op_ne_int, op_ne_sng, op_ne_dbl, op_ne_str
        ops     op_lt_int, op_lt_sng, op_lt_dbl, op_lt_str
        ops     op_gt_int, op_gt_sng, op_gt_dbl, op_gt_str
        ops     op_le_int, op_le_sng, op_le_dbl, op_le_str
        ops     op_ge_int, op_ge_sng, op_ge_dbl, op_ge_str
; For each type: jump if false, jump if true.
JumpOps:
        ops     0, 0, op_jf_int, op_jt_int, op_jf_int, op_jt_int
        ops     op_jf_sng, op_jt_sng, op_jf_dbl, op_jt_dbl
JumpBackOps:
        ops     0, 0, op_jf_int_back, op_jt_int_back, op_jf_int_back, op_jt_int_back
        ops     op_jf_sng_back, op_jt_sng_back, op_jf_dbl_back, op_jt_dbl_back
ForTestOps:
        ops     0, op_for_int, op_for_lng, op_for_sng, op_for_dbl
ForNextOps:
        ops     0, op_next_int, op_next_lng, op_next_sng, op_next_dbl
PrintOps:
        ops     0, op_print_int, op_print_int, op_print_sng, op_print_dbl, op_print_str

; Where (global, frame, parameter, on the stack), rows of 8 types.
LoadOps:
        ops     0, op_ldg_int, op_ldg_lng, op_ldg_sng, op_ldg_dbl, op_ldg_str, 0, 0
        ops     0, op_ldl_int, op_ldl_lng, op_ldl_sng, op_ldl_dbl, op_ldl_str, 0, 0
        ops     0, op_ldp_int, op_ldp_lng, op_ldp_sng, op_ldp_dbl, op_ldp_str, 0, 0
        ops     0, op_lda_int, op_lda_lng, op_lda_sng, op_lda_dbl, op_lda_str, 0, 0
StoreOps:
        ops     0, op_stg_int, op_stg_lng, op_stg_sng, op_stg_dbl, op_stg_str, 0, 0
        ops     0, op_stl_int, op_stl_lng, op_stl_sng, op_stl_dbl, op_stl_str, 0, 0
        ops     0, op_stp_int, op_stp_lng, op_stp_sng, op_stp_dbl, op_stp_str, 0, 0
        ops     0, op_sta_int, op_sta_lng, op_sta_sng, op_sta_dbl, op_sta_str, 0, 0
