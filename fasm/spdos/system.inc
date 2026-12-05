
; flat assembler interface for SP-DOS
; Copyright (c) 1999-2024, Tomasz Grysztar.
; All rights reserved.
;
; The Linux x64 interface (SOURCE\LINUX\X64\SYSTEM.INC), with each Linux
; system call replaced by an SP-DOS call. The numbers are SP-DOS's, from
; its include\dos.inc.

DOS_ALLOCLOW = 15h
DOS_GETDATE  = 18h
DOS_OPEN     = 30h
DOS_CREATE   = 31h
DOS_CLOSE    = 32h
DOS_READ     = 33h
DOS_WRITE    = 34h
DOS_SEEK     = 35h
DOS_EXIT     = 41h
DOS_GETENV   = 48h

; spdos: make an SP-DOS call: EAX = function, arguments in RCX, RDX, R8.
; The gate (PROGRAM.ASM) changes to SP-DOS's own stack for the call, and
; keeps every register except RAX, the answer, and R9, the second answer
; (RDX) of a call that has two. Carry set: an error.
macro spdos function
{
	mov	eax,function
	call	qword [dos_gate]
}

init_memory:
	mov	[stack_limit],stack_bottom+10000h
	mov	ecx,[memory_setting]
	shl	rcx,10
	jnz	allocate_memory
	mov	ecx,2000000h		; 32 MB unless -m says otherwise
      allocate_memory:
	spdos	DOS_ALLOCLOW
	jc	no_low_memory
	mov	[additional_memory],eax
	lea	edx,[eax+ecx]
	mov	[memory_end],edx
	shr	ecx,2
	add	eax,ecx
	mov	[additional_memory_end],eax
	mov	[memory_start],eax
	ret
      no_low_memory:
	mov	esi,lf
	call	display_string
	push	_no_low_memory
	jmp	fatal_error

exit_program:
	movzx	ecx,al
	spdos	DOS_EXIT		; (doesn't return)

; ESI = a name, EDI = where its value goes. Returns EDI = after the value.
; The only variable FASM asks for is INCLUDE. If it isn't set, SP-DOS's own
; include files are used, where a stick made by mkusb has them.
get_environment_variable:
	mov	ecx,esi
	spdos	DOS_GETENV
	mov	rsi,rax
	jnc	copy_variable_value
	mov	esi,default_include
      copy_variable_value:
	lodsb
	cmp	edi,[memory_end]
	jae	out_of_memory
	stosb
	or	al,al
	jnz	copy_variable_value
	dec	edi
	ret

open:
	push	esi edi
	call	adapt_path
	mov	ecx,buffer
	mov	edx,1			; for reading
	spdos	DOS_OPEN
	pop	edi esi
	jc	file_error
	mov	ebx,eax
	clc
	ret
    adapt_path:
	mov	esi,edx
	mov	edi,buffer
      copy_path:
	lods	byte [esi]
	cmp	al,'\'
	jne	path_char_ok
	mov	al,'/'
      path_char_ok:
	stos	byte [edi]
	or	al,al
	jz	path_copied
	cmp	edi,buffer+1000h
	jae	out_of_memory
	jmp	copy_path
      path_copied:
	ret
create:
	push	esi edi
	call	adapt_path
	mov	ecx,buffer
	spdos	DOS_CREATE
	pop	edi esi
	jc	file_error
	mov	ebx,eax
	clc
	ret
close:
	mov	ecx,ebx
	spdos	DOS_CLOSE
	ret
read:
	push	ecx
	mov	r8d,ecx
	mov	ecx,ebx
	spdos	DOS_READ
	pop	ecx
	jc	file_error
	cmp	eax,ecx
	jne	file_error
	clc
	ret
    file_error:
	stc
	ret
write:
	push	ecx
	mov	r8d,ecx
	mov	ecx,ebx
	spdos	DOS_WRITE
	pop	ecx
	jc	file_error
	cmp	eax,ecx
	jne	file_error
	clc
	ret
lseek:
	movzx	r8d,al
	mov	ecx,ebx
	movsxd	rdx,edx
	spdos	DOS_SEEK
	ret

display_string:
	mov	edi,esi
	mov	edx,esi
	or	ecx,-1
	xor	al,al
	repne	scasb
	neg	ecx
	sub	ecx,2
	mov	r8d,ecx
	mov	ecx,[con_handle]
	spdos	DOS_WRITE
	ret
display_character:
	push	ecx
	mov	[character],dl
	mov	ecx,[con_handle]
	mov	edx,character
	mov	r8d,1
	spdos	DOS_WRITE
	pop	ecx
	ret
display_number:
	mov	r14d,ebx
	mov	ecx,1000000000
	xor	edx,edx
	xor	bl,bl
      display_loop:
	div	ecx
	mov	r15d,edx
	cmp	ecx,1
	je	display_digit
	or	bl,bl
	jnz	display_digit
	or	al,al
	jz	digit_ok
	not	bl
      display_digit:
	mov	dl,al
	add	dl,30h
	mov	r10d,ecx
	call	display_character
	mov	ecx,r10d
      digit_ok:
	mov	eax,ecx
	xor	edx,edx
	mov	ecx,10
	div	ecx
	mov	ecx,eax
	mov	eax,r15d
	or	ecx,ecx
	jnz	display_loop
	mov	ebx,r14d
	ret

display_user_messages:
	mov	[displayed_count],0
	call	show_display_buffer
	cmp	[displayed_count],0
	je	line_break_ok
	cmp	[last_displayed],0Ah
	je	line_break_ok
	mov	dl,0Ah
	call	display_character
      line_break_ok:
	ret
display_block:
	jecxz	block_displayed
	add	[displayed_count],ecx
	mov	al,[esi+ecx-1]
	mov	[last_displayed],al
	mov	r8d,ecx
	mov	edx,esi
	mov	ecx,[con_handle]
	spdos	DOS_WRITE
      block_displayed:
	ret

fatal_error:
	mov	[con_handle],2
	mov	esi,error_prefix
	call	display_string
	pop	esi
	call	display_string
	mov	esi,error_suffix
	call	display_string
	mov	al,0FFh
	jmp	exit_program
assembler_error:
	mov	[con_handle],2
	call	display_user_messages
	mov	ebx,[current_line]
	test	ebx,ebx
	jz	display_error_message
	push	dword 0
      get_error_lines:
	mov	eax,[ebx]
	cmp	byte [eax],0
	je	get_next_error_line
	push	ebx
	test	byte [ebx+7],80h
	jz	display_error_line
	mov	edx,ebx
      find_definition_origin:
	mov	edx,[edx+12]
	test	byte [edx+7],80h
	jnz	find_definition_origin
	push	edx
      get_next_error_line:
	mov	ebx,[ebx+8]
	jmp	get_error_lines
      display_error_line:
	mov	esi,[ebx]
	call	display_string
	mov	esi,line_number_start
	call	display_string
	mov	eax,[ebx+4]
	and	eax,7FFFFFFFh
	call	display_number
	mov	dl,']'
	call	display_character
	pop	esi
	cmp	ebx,esi
	je	line_number_ok
	mov	dl,20h
	call	display_character
	push	esi
	mov	esi,[esi]
	movzx	ecx,byte [esi]
	inc	esi
	call	display_block
	mov	esi,line_number_start
	call	display_string
	pop	esi
	mov	eax,[esi+4]
	and	eax,7FFFFFFFh
	call	display_number
	mov	dl,']'
	call	display_character
      line_number_ok:
	mov	esi,line_data_start
	call	display_string
	mov	esi,ebx
	mov	edx,[esi]
	call	open
	mov	al,2
	xor	edx,edx
	call	lseek
	mov	edx,[esi+8]
	sub	eax,edx
	jz	line_data_displayed
	push	eax
	xor	al,al
	call	lseek
	mov	ecx,[esp]
	mov	edx,[additional_memory]
	lea	eax,[edx+ecx]
	cmp	eax,[additional_memory_end]
	ja	out_of_memory
	call	read
	call	close
	pop	ecx
	mov	esi,[additional_memory]
      get_line_data:
	mov	al,[esi]
	cmp	al,0Ah
	je	display_line_data
	cmp	al,0Dh
	je	display_line_data
	cmp	al,1Ah
	je	display_line_data
	or	al,al
	jz	display_line_data
	inc	esi
	loop	get_line_data
      display_line_data:
	mov	ecx,esi
	mov	esi,[additional_memory]
	sub	ecx,esi
	call	display_block
      line_data_displayed:
	mov	esi,lf
	call	display_string
	pop	ebx
	or	ebx,ebx
	jnz	display_error_line
	cmp	[preprocessing_done],0
	je	display_error_message
	mov	esi,preprocessed_instruction_prefix
	call	display_string
	mov	esi,[current_line]
	add	esi,16
	mov	edi,[additional_memory]
	xor	dl,dl
      convert_instruction:
	lodsb
	cmp	al,1Ah
	je	copy_symbol
	cmp	al,22h
	je	copy_symbol
	cmp	al,3Bh
	je	instruction_converted
	stosb
	or	al,al
	jz	instruction_converted
	xor	dl,dl
	jmp	convert_instruction
      copy_symbol:
	or	dl,dl
	jz	space_ok
	mov	byte [edi],20h
	inc	edi
      space_ok:
	cmp	al,22h
	je	quoted
	lodsb
	movzx	ecx,al
	rep	movsb
	or	dl,-1
	jmp	convert_instruction
      quoted:
	mov	al,27h
	stosb
	lodsd
	mov	ecx,eax
	jecxz	quoted_copied
      copy_quoted:
	lodsb
	stosb
	cmp	al,27h
	jne	quote_ok
	stosb
      quote_ok:
	loop	copy_quoted
      quoted_copied:
	mov	al,27h
	stosb
	or	dl,-1
	jmp	convert_instruction
      instruction_converted:
	xor	al,al
	stosb
	mov	esi,[additional_memory]
	call	display_string
	mov	esi,lf
	call	display_string
      display_error_message:
	mov	esi,error_prefix
	call	display_string
	pop	esi
	call	display_string
	mov	esi,error_suffix
	call	display_string
	mov	al,2
	jmp	exit_program

; The time as Linux counts it: seconds since 1970 began, in EDX:EAX. SP-DOS
; gives the date as year*65536+month*256+day, and the time the same way.
make_timestamp:
	push	ebx esi edi
	spdos	DOS_GETDATE
	mov	esi,eax 		; the date
	mov	edi,r9d 		; the time
	mov	ebx,esi
	shr	ebx,16			; EBX = year
	movzx	ecx,si
	shr	ecx,8			; ECX = month
	; Count the year from March, so that a leap day comes last.
	sub	ecx,3
	jns	month_ok
	add	ecx,12
	dec	ebx
      month_ok:
	imul	eax,ecx,153		; days before this month, from March 1:
	add	eax,2			; (153*month+2)/5
	xor	edx,edx
	mov	ecx,5
	div	ecx
	movzx	ecx,si
	and	ecx,0FFh		; + the day
	lea	esi,[eax+ecx-1]
	imul	eax,ebx,365		; + 365 for each year
	add	esi,eax
	mov	eax,ebx 		; + the leap days
	shr	eax,2
	add	esi,eax
	mov	eax,ebx
	xor	edx,edx
	mov	ecx,100
	div	ecx
	sub	esi,eax
	shr	eax,2
	add	esi,eax
	sub	esi,719468		; - the days from year 0 to 1970
	mov	edx,edi
	call	seconds_of_day
	mov	ecx,eax
	mov	eax,esi
	mov	edx,86400
	mul	edx
	add	eax,ecx
	adc	edx,0
	pop	edi esi ebx
	ret

; Returns EAX = the seconds since midnight.
get_seconds:
	spdos	DOS_GETDATE
	mov	edx,r9d
      seconds_of_day:			; EDX = a time, packed
	mov	eax,edx
	shr	eax,16
	imul	eax,3600
	movzx	ecx,dh
	imul	ecx,60
	add	eax,ecx
	movzx	ecx,dl
	add	eax,ecx
	ret

error_prefix db 'error: ',0
error_suffix db '.'
lf db 0xA,0
line_number_start db ' [',0
line_data_start db ':',0xA,0
preprocessed_instruction_prefix db 'processed: ',0
default_include db '*/SRC/include;*/SRC/src/lib;*/SRC/src/programs/lib',0
