; ===========================================================================
; SP-DOS - programs\basic\sound.asm
;
; BEEP, SOUND and PLAY, on the PC's own little speaker. Many new PCs haven't
; got one: there the notes take as long, and nothing is heard.
;
; Notes wait in a queue. PLAY "MF" (which is how it starts) waits until they
; have all sounded; after PLAY "MB" the program goes on while they do.
; sound_tick, which is called many times a second, starts and ends them.
; ===========================================================================

NOTES_MAX       = 32
NOTE_SIZE       = 24                    ; hertz, how long it sounds, how long it takes

align 8
n_440           dq      440.0
n_semitone      dq      1.0594630943592953
n_timer         dq      1193182.0
n_tick          dq      54.945054945054945      ; thousandths of a second in a tick
n_whole         dq      240000.0
n_1_5           dq      1.5
n_7_8           dq      0.875
n_3_4           dq      0.75
n_one           dq      1.0
n_250           dq      250.0
n_800           dq      800.0
NoteSteps       db      9, 11, 0, 2, 4, 5, 7    ; A to G, in semitones from C

sound_init:
        mov     dword [PlayOctave], 4
        mov     dword [PlayTempo], 120
        mov     dword [PlayLength], 4
        mov     rax, [n_7_8]
        mov     [PlayPart], rax
        ret

; speaker_on: XMM0 = hertz. The PC's timer makes the speaker's signal.
speaker_on:
        movsd   xmm1, [n_timer]
        divsd   xmm1, xmm0
        cvtsd2si ecx, xmm1
        cmp     ecx, 65535
        jbe     .fits
        mov     ecx, 65535
.fits:
        mov     al, 0xB6
        out     0x43, al
        mov     al, cl
        out     0x42, al
        mov     al, ch
        out     0x42, al
        in      al, 0x61
        or      al, 3
        out     0x61, al
        mov     byte [SpeakerOn], 1
        ret
speaker_off:
        cmp     byte [SpeakerOn], 0
        je      .out
        in      al, 0x61
        and     al, 0xFC
        out     0x61, al
        mov     byte [SpeakerOn], 0
.out:
        ret

; sound_stop: no more notes.
sound_stop:
        mov     dword [NoteCount], 0
        mov     byte [NoteGoing], 0
        jmp     speaker_off

; sound_tick: is it time for the next note, or the end of this one?
sound_tick:
        cmp     dword [NoteCount], 0
        je      .out
        call    clock_ms
        cvtsi2sd xmm2, rax              ; XMM2 = now
.note:
        mov     eax, [NoteFirst]
        imul    eax, eax, NOTE_SIZE
        lea     rdx, [NoteQueue]
        add     rdx, rax                ; RDX = the note
        cmp     byte [NoteGoing], 0
        jne     .going
        movsd   [NoteAt], xmm2
.begin:
        mov     byte [NoteGoing], 1
        movsd   xmm0, [rdx]
        xorpd   xmm1, xmm1
        comisd  xmm0, xmm1
        je      .going                  ; a rest
        call    speaker_on
.going:
        movsd   xmm0, [NoteAt]
        movapd  xmm1, xmm0
        addsd   xmm0, [rdx + 16]
        comisd  xmm2, xmm0
        jae     .ended
        addsd   xmm1, [rdx + 8]
        comisd  xmm2, xmm1
        jae     speaker_off
.out:
        ret
.ended:                                 ; the next starts just when this one ends
        movsd   [NoteAt], xmm0
        call    speaker_off
        mov     eax, [NoteFirst]
        inc     eax
        and     eax, NOTES_MAX - 1
        mov     [NoteFirst], eax
        dec     dword [NoteCount]
        jz      .last
        imul    eax, eax, NOTE_SIZE
        lea     rdx, [NoteQueue]
        add     rdx, rax
        jmp     .begin
.last:
        mov     byte [NoteGoing], 0
        ret

; note_add: XMM0 = hertz (0 for a rest), XMM1 = how long it sounds, XMM2 = how
; long it takes, in thousandths of a second. (Keeps RSI, RDI and R15.)
note_add:
        movsd   [NoteNew], xmm0
        movsd   [NoteNew + 8], xmm1
        movsd   [NoteNew + 16], xmm2
.room:
        cmp     dword [NoteCount], NOTES_MAX
        jb      .add
        call    sound_pause
        jmp     .room
.add:
        mov     eax, [NoteFirst]
        add     eax, [NoteCount]
        and     eax, NOTES_MAX - 1
        imul    eax, eax, NOTE_SIZE
        lea     rdx, [NoteQueue]
        add     rdx, rax
        mov     rax, [NoteNew]
        mov     [rdx], rax
        mov     rax, [NoteNew + 8]
        mov     [rdx + 8], rax
        mov     rax, [NoteNew + 16]
        mov     [rdx + 16], rax
        inc     dword [NoteCount]
        jmp     sound_tick

; sound_drain: wait till all of them have sounded.
sound_drain:
        cmp     dword [NoteCount], 0
        je      sound_pause.out
        call    sound_pause
        jmp     sound_drain
sound_pause:
        push    rsi
        push    rdi
        push    r15
        sys     DOS_WAIT, 1000
        call    machine_tick
        call    sound_tick
        pop     r15
        pop     rdi
        pop     rsi
.out:
        ret

op_beep:
        movsd   xmm0, [n_800]
        movsd   xmm1, [n_250]
        movapd  xmm2, xmm1
        call    note_add
        call    sound_drain
        next

; SOUND hertz, ticks (18.2 of them are a second)
op_sound:
        sub     rbp, 16
        movsd   xmm0, [rbp]
        movsd   xmm1, [rbp + 8]
        cvtsd2si rax, xmm1
        cmp     rax, 65535
        ja      rt_e5
        xorpd   xmm2, xmm2
        comisd  xmm1, xmm2
        je      .stop
        cvtsd2si rax, xmm0
        cmp     rax, 32767
        ja      rt_e5
        cmp     eax, 37
        jb      rt_e5
        mulsd   xmm1, [n_tick]
        movapd  xmm2, xmm1
        call    note_add
        cmp     byte [PlayBack], 0
        jne     .done
        call    sound_drain
.done:
        next
.stop:
        call    sound_stop
        next

; PLAY(n): how many notes are still to come.
op_play_count:
        call    sound_tick
        mov     eax, [NoteCount]
        mov     [rbp - 8], rax
        next

; ---------------------------------------------------------------------------
; PLAY: a tune as a string. RSI = where we are in it, RDI = its end, R15 = the
; string.
; ---------------------------------------------------------------------------
op_play:
        vpop    r15
        test    r15, r15
        jz      .nothing
        lea     rsi, [r15 + STR_TEXT]
        mov     edi, [r15 + STR.Len]
        add     rdi, rsi
.command:
        cmp     rsi, rdi
        jae     .finished
        call    .letter
        cmp     al, ' '
        je      .command
        cmp     al, 9
        je      .command
        cmp     al, ';'
        je      .command
        cmp     al, '<'
        je      .lower
        cmp     al, '>'
        je      .higher
        cmp     al, 'N'
        je      .numbered
        cmp     al, 'P'
        je      .rest
        cmp     al, 'O'
        je      .octave
        cmp     al, 'L'
        je      .length
        cmp     al, 'T'
        je      .tempo
        cmp     al, 'M'
        je      .mode
        sub     al, 'A'
        cmp     al, 6
        ja      rt_e5

        ; A note
        movzx   eax, al
        lea     rdx, [NoteSteps]
        movzx   r8d, byte [rdx + rax]
        mov     eax, [PlayOctave]
        imul    eax, eax, 12
        add     r8d, eax                ; R8 = its number, from octave 0's C on
        call    .blanks
        jc      .note_length
        mov     al, [rsi]
        cmp     al, '#'
        je      .sharp
        cmp     al, '+'
        je      .sharp
        cmp     al, '-'
        jne     .note_length
        dec     r8d
        inc     rsi
        jmp     .note_length
.sharp:
        inc     r8d
        inc     rsi
.note_length:
        call    .number
        jc      .usual
        cmp     eax, 64
        ja      rt_e5
        test    eax, eax
        jnz     .note
.usual:
        mov     eax, [PlayLength]
.note:
        call    .time                   ; XMM2 = how long it takes
        call    .add_note
        jmp     .command
.numbered:
        call    .number
        jc      rt_e5
        cmp     eax, 84
        ja      rt_e5
        lea     r8d, [eax - 1]
        mov     eax, [PlayLength]
        call    .time
        test    r8d, r8d
        js      .silence
        call    .add_note
        jmp     .command
.rest:
        call    .number_64
        call    .time
.silence:
        xorpd   xmm0, xmm0
        xorpd   xmm1, xmm1
        call    note_add
        jmp     .command
.octave:
        call    .number
        jc      rt_e5
        cmp     eax, 6
        ja      rt_e5
        mov     [PlayOctave], eax
        jmp     .command
.lower:
        cmp     dword [PlayOctave], 0
        je      .command
        dec     dword [PlayOctave]
        jmp     .command
.higher:
        cmp     dword [PlayOctave], 6
        jae     .command
        inc     dword [PlayOctave]
        jmp     .command
.length:
        call    .number_64
        mov     [PlayLength], eax
        jmp     .command
.tempo:
        call    .number
        jc      rt_e5
        cmp     eax, 32
        jb      rt_e5
        cmp     eax, 255
        ja      rt_e5
        mov     [PlayTempo], eax
        jmp     .command
.mode:
        call    .blanks
        jc      rt_e5
        call    .letter
        mov     rdx, [n_7_8]
        cmp     al, 'N'
        je      .part
        mov     rdx, [n_one]
        cmp     al, 'L'
        je      .part
        mov     rdx, [n_3_4]
        cmp     al, 'S'
        je      .part
        cmp     al, 'F'
        je      .front
        cmp     al, 'B'
        jne     rt_e5
        cmp     byte [PlayBack], 0
        jne     .command
        call    sound_drain
        mov     byte [PlayBack], 1
        jmp     .command
.front:
        mov     byte [PlayBack], 0
        jmp     .command
.part:
        mov     [PlayPart], rdx
        jmp     .command
.finished:
        cmp     byte [PlayBack], 0
        jne     .release
        call    sound_drain
.release:
        mov     rcx, r15
        call    str_release
.nothing:
        next

; .letter: AL = the next character, in capitals
.letter:
        mov     al, [rsi]
        inc     rsi
        cmp     al, 'a'
        jb      .letter_out
        cmp     al, 'z'
        ja      .letter_out
        sub     al, 32
.letter_out:
        ret
; .blanks: skip spaces; carry set at the end
.blanks:
        cmp     rsi, rdi
        jae     .blanks_end
        cmp     byte [rsi], ' '
        jne     .blanks_out
        inc     rsi
        jmp     .blanks
.blanks_end:
        stc
        ret
.blanks_out:
        clc
        ret
; .number: EAX = the number here; carry set if there isn't one
.number:
        call    .blanks
        jc      .number_out
        movzx   ecx, byte [rsi]
        sub     ecx, '0'
        cmp     ecx, 10
        cmc
        jc      .number_out
        xor     eax, eax
.digit:
        cmp     rsi, rdi
        jae     .number_have
        movzx   ecx, byte [rsi]
        sub     ecx, '0'
        cmp     ecx, 9
        ja      .number_have
        inc     rsi
        imul    eax, eax, 10
        add     eax, ecx
        cmp     eax, 30000
        jbe     .digit
        mov     eax, 30000
        jmp     .digit
.number_have:
        clc
.number_out:
        ret
.number_64:
        call    .number
        jc      rt_e5
        cmp     eax, 64
        ja      rt_e5
        test    eax, eax
        jz      rt_e5
        ret
; .time: EAX = a length, and dots may come next -> XMM2 = its time
.time:
        movsd   xmm2, [n_whole]
        cvtsi2sd xmm0, dword [PlayTempo]
        divsd   xmm2, xmm0
        cvtsi2sd xmm0, eax
        divsd   xmm2, xmm0
.dots:
        cmp     rsi, rdi
        jae     .time_out
        cmp     byte [rsi], ' '
        je      .dot_next
        cmp     byte [rsi], '.'
        jne     .time_out
        mulsd   xmm2, [n_1_5]
.dot_next:
        inc     rsi
        jmp     .dots
.time_out:
        ret
; .add_note: R8D = a note's number, XMM2 = how long it takes
.add_note:
        movsd   xmm0, [n_440]           ; 440 hertz is number 33
        sub     r8d, 33
        je      .hertz
        jl      .down
.up:
        mulsd   xmm0, [n_semitone]
        dec     r8d
        jnz     .up
        jmp     .hertz
.down:
        divsd   xmm0, [n_semitone]
        inc     r8d
        jnz     .down
.hertz:
        movapd  xmm1, xmm2
        mulsd   xmm1, [PlayPart]
        jmp     note_add
