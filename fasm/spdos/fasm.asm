
; flat assembler interface for SP-DOS
; Copyright (c) 1999-2024, Tomasz Grysztar.
; All rights reserved.
;
; This is the Linux x64 interface (SOURCE\LINUX\X64\FASM.ASM), changed to
; run in SP-DOS. FASM's own license covers it: see ..\LICENSE.TXT.
;
; It assembles to CORE.BIN: flat bytes that only work at the address given
; by CORE_ORG, which has to be below 2 GB. PROGRAM.ASM, the part SP-DOS
; loads, moves it to wherever SP-DOS has room and adjusts its addresses.
; What changed from the Linux version, and why, is in ..\README.md.

	format	binary as 'bin'

	match =CORE_ORG, CORE_ORG { CORE_ORG equ 10000000h }
	org	CORE_ORG

	include 'modes.inc'

; The first 16 bytes: a jump to the start, then how much memory is needed.
core_start:
	jmp	start
	times 8-($-core_start) db 90h
	dq	core_end-core_start

; RCX = the command line, RDX = the routine in PROGRAM.ASM that makes an
; SP-DOS call. This never returns: it ends with DOS_EXIT.
start:
	mov	[command_line],rcx
	mov	[dos_gate],rdx
	lea	rsp,[stack_top]

	mov	[con_handle],1
	mov	esi,_logo
	call	display_string

	call	get_params
	jc	information

	call	init_memory

	mov	esi,_memory_prefix
	call	display_string
	mov	eax,[memory_end]
	sub	eax,[memory_start]
	add	eax,[additional_memory_end]
	sub	eax,[additional_memory]
	shr	eax,10
	call	display_number
	mov	esi,_memory_suffix
	call	display_string

	call	get_seconds
	mov	[start_time],eax

	and	[preprocessing_done],0
	call	preprocessor
	or	[preprocessing_done],-1
	call	parser
	call	assembler
	call	formatter

	call	display_user_messages
	movzx	eax,[current_pass]
	inc	eax
	call	display_number
	mov	esi,_passes_suffix
	call	display_string
	call	get_seconds
	sub	eax,[start_time]
	jnc	time_ok
	add	eax,24*60*60		; (past midnight)
      time_ok:
	or	eax,eax
	jz	display_bytes_count
	call	display_number
	mov	esi,_seconds_suffix
	call	display_string
      display_bytes_count:
	mov	eax,[written_size]
	call	display_number
	mov	esi,_bytes_suffix
	call	display_string
	xor	al,al
	jmp	exit_program

information:
	mov	esi,_usage
	call	display_string
	mov	al,1
	jmp	exit_program

get_params:
	mov	[input_file],0
	mov	[output_file],0
	mov	[symbols_file],0
	mov	[memory_setting],0
	mov	[passes_limit],100
	call	split_command_line
	or	ecx,ecx
	jz	bad_params
	mov	ebx,arguments
	mov	[definitions_pointer],predefinitions
	mov	[path_pointer],paths
      get_param:
	mov	esi,ebx
	mov	al,[rsi]
	cmp	al,'-'
	je	option_param
	cmp	[input_file],0
	jne	get_output_file
	call	collect_path
	mov	[input_file],edx
	jmp	next_param
      get_output_file:
	cmp	[output_file],0
	jne	bad_params
	call	collect_path
	mov	[output_file],edx
	jmp	next_param
      option_param:
	inc	rsi
	lodsb
	cmp	al,'m'
	je	memory_option
	cmp	al,'M'
	je	memory_option
	cmp	al,'p'
	je	passes_option
	cmp	al,'P'
	je	passes_option
	cmp	al,'d'
	je	definition_option
	cmp	al,'D'
	je	definition_option
	cmp	al,'s'
	je	symbols_option
	cmp	al,'S'
	je	symbols_option
      bad_params:
	stc
	ret
      memory_option:
	cmp	byte [rsi],0
	jne	get_memory_setting
	dec	ecx
	jz	bad_params
	call	next_word
	mov	esi,ebx
      get_memory_setting:
	call	get_option_value
	or	edx,edx
	jz	bad_params
	cmp	edx,1 shl (32-10)
	jae	bad_params
	mov	[memory_setting],edx
	jmp	next_param
      passes_option:
	cmp	byte [rsi],0
	jne	get_passes_setting
	dec	ecx
	jz	bad_params
	call	next_word
	mov	esi,ebx
      get_passes_setting:
	call	get_option_value
	or	edx,edx
	jz	bad_params
	cmp	edx,10000h
	ja	bad_params
	mov	[passes_limit],dx
      next_param:
	call	next_word
	dec	ecx
	jnz	get_param
	cmp	[input_file],0
	je	bad_params
	mov	eax,[definitions_pointer]
	mov	byte [eax],0
	mov	[initial_definitions],predefinitions
	clc
	ret
      definition_option:
	cmp	byte [rsi],0
	jne	get_definition
	dec	ecx
	jz	bad_params
	call	next_word
	mov	esi,ebx
      get_definition:
	mov	r12d,edi
	mov	edi,[definitions_pointer]
	call	convert_definition_option
	mov	[definitions_pointer],edi
	mov	edi,r12d
	jc	bad_params
	jmp	next_param
      symbols_option:
	cmp	byte [rsi],0
	jne	get_symbols_setting
	dec	ecx
	jz	bad_params
	call	next_word
	mov	esi,ebx
      get_symbols_setting:
	call	collect_path
	mov	[symbols_file],edx
	jmp	next_param
      get_option_value:
	xor	eax,eax
	mov	edx,eax
      get_option_digit:
	lodsb
	cmp	al,20h
	je	option_value_ok
	or	al,al
	jz	option_value_ok
	sub	al,30h
	jc	invalid_option_value
	cmp	al,9
	ja	invalid_option_value
	imul	edx,10
	jo	invalid_option_value
	add	edx,eax
	jc	invalid_option_value
	jmp	get_option_digit
      option_value_ok:
	dec	rsi
	clc
	ret
      invalid_option_value:
	stc
	ret
      convert_definition_option:
	mov	edx,edi
	cmp	edi,predefinitions+1000h
	jae	bad_definition_option
	xor	al,al
	stosb
      copy_definition_name:
	lodsb
	cmp	al,'='
	je	copy_definition_value
	cmp	al,20h
	je	bad_definition_option
	or	al,al
	jz	bad_definition_option
	cmp	edi,predefinitions+1000h
	jae	bad_definition_option
	stosb
	inc	byte [edx]
	jnz	copy_definition_name
      bad_definition_option:
	stc
	ret
      copy_definition_value:
	lodsb
	cmp	al,20h
	je	definition_value_end
	or	al,al
	jz	definition_value_end
	cmp	edi,predefinitions+1000h
	jae	bad_definition_option
	stosb
	jmp	copy_definition_value
      definition_value_end:
	dec	rsi
	cmp	edi,predefinitions+1000h
	jae	bad_definition_option
	xor	al,al
	stosb
	clc
	ret

; SP-DOS gives a program its command line as one string. Copy its words to
; "arguments", each ending in a 0. Double quotes hold a word with spaces in
; it together. Returns ECX = how many words.
split_command_line:
	mov	rsi,[command_line]
	mov	edi,arguments
	xor	ecx,ecx
      skip_spaces:
	lodsb
	cmp	al,20h
	je	skip_spaces
	cmp	al,9
	je	skip_spaces
	or	al,al
	jz	command_line_done
	inc	ecx
	xor	ah,ah			; AH = 1 inside quotes
      copy_word:
	cmp	al,22h
	jne	not_a_quote
	xor	ah,1
	jmp	next_in_word
      not_a_quote:
	or	al,al
	jz	word_done
	or	ah,ah
	jnz	store_in_word
	cmp	al,20h
	je	word_done
	cmp	al,9
	je	word_done
      store_in_word:
	stosb
      next_in_word:
	lodsb
	jmp	copy_word
      word_done:
	mov	byte [edi],0
	inc	edi
	or	al,al
	jnz	skip_spaces
      command_line_done:
	ret
; EBX = a word of "arguments": move it on to the next one.
next_word:
	inc	ebx
	cmp	byte [ebx-1],0
	jne	next_word
	ret

collect_path:
	mov	edi,[path_pointer]
	mov	edx,edi
     copy_path_to_low_memory:
	lodsb
	stosb
	test	al,al
	jnz	copy_path_to_low_memory
	mov	[path_pointer],edi
	retn

include 'system.inc'

include '..\core\version.inc'

_copyright db 'Copyright (c) 1999-2022, Tomasz Grysztar',0xA,0

_logo db 'flat assembler  version ',VERSION_STRING,0
_usage db 0xA
       db 'usage: fasm <source> [output]',0xA
       db 'optional settings:',0xA
       db ' -m <limit>         set the limit in kilobytes for the available memory',0xA
       db ' -p <limit>         set the maximum allowed number of passes',0xA
       db ' -d <name>=<value>  define symbolic variable',0xA
       db ' -s <file>          dump symbolic information for debugging',0xA
       db 0
_memory_prefix db '  (',0
_memory_suffix db ' kilobytes memory, x64)',0xA,0
_passes_suffix db ' passes, ',0
_seconds_suffix db ' seconds, ',0
_bytes_suffix db ' bytes.',0xA,0
_no_low_memory db 'failed to allocate memory within 32-bit addressing range',0

include '..\core\errors.inc'
include '..\core\symbdump.inc'
include '..\core\preproce.inc'
include '..\core\parser.inc'
include '..\core\exprpars.inc'
include '..\core\assemble.inc'
include '..\core\exprcalc.inc'
include '..\core\x86_64.inc'
include '..\core\avx.inc'
include '..\core\formats.inc'

include '..\core\tables.inc'
include '..\core\messages.inc'

align 4

include '..\core\variable.inc'

command_line dq ?
memory_setting dd ?
path_pointer dd ?
definitions_pointer dd ?
dos_gate dq ?
start_time dd ?
con_handle dd ?
displayed_count dd ?
last_displayed db ?
character db ?
preprocessing_done db ?

buffer rb 1000h
predefinitions rb 1000h
paths rb 10000h
arguments rb 1000h

; FASM's own stack: SP-DOS's could be anywhere, and FASM needs one below
; 4 GB. The lowest 64 KB are kept for the firmware, whose timer runs on
; whatever stack is in use; stack_limit (system.inc) stops FASM above them.
align 16
stack_bottom rb 50000h
stack_top:

core_end:
