; SPDX-License-Identifier: Apache-2.0
; Copyright 2026 Johannes Möller, Syhra
; Sokoban for the Ensemble 1.2 / GeoWorks 1.28 profile.
; Language: lang.inc is empty for German and holds "%define LANG_EN 1" for
; an English edition; build.sh writes it.
;
; Rules: the worker walks in four directions and pushes one crate at a time;
; she cannot pull. Goal: every crate on a lamp. The 60 levels are our own
; (tools/levelgen.c, tools/gen_levels.py -> app/levels.inc), each with its
; smallest possible number of pushes and a solution.
;
; Graphics: the sprites (tools/make_sprites.py -> app/sprites.inc) exist in
; 24, 32 and 48 pixels; 64 and 96 pixels are drawn doubled. Everything that
; moves is first put together in memory (O_COMP, one byte per pixel), packed
; to a 16-colour bitmap (O_BMP) and drawn with one GrDrawBitmap, so nothing
; flickers.
;
; Animation: the process sends itself MSG_TICK through the event queue and
; sleeps 1 to 3 ticks (1/60 s) in it, as in Schnecke. So keys, mouse and
; menus work while something moves.
;
; Built on Sarkwo 1.2 (info dialog, help window, menus, toolbar, progress
; file) and Sandfall 1.0 (window that can grow, memory block).
%include "ensemble12.inc"
%include "lang.inc"
%define PROCESS_CLASS 0x40
%define FONT_TITLE 0x0202           ; Berkeley
%define FONT_UI    0x0A00           ; Bison
%define NLEVELS 60                  ; app/levels.inc checks it
%define SAVELEN 6+NLEVELS
%define AHEAD   3                   ; so many unsolved levels stay open

; ---- window layout
%define MARG 10                     ; margin around board and panel
%define PW   180                    ; panel width
%define PH   280                    ; panel height (smaller if the window is)

; ---- board: cells with a border of empty cells, so that a neighbour always
; exists. Index = (y+1)*STRIDE + x+1
%define STRIDE 18
%define NCELL  STRIDE*13
; cell values: 0 outside, 1 wall, 2 floor, 3 goal; +4 = crate on it
%define F_CRATE 4

; ---- memory block
%define MAXTS   48
%define O_COMP  0                   ; up to 3 cells, one byte per pixel
%define COMPSZ  3*MAXTS*MAXTS
%define O_BMP   COMPSZ              ; bitmap header (6) and 4-bit rows
%define BMPSZ   6+3*2*MAXTS*MAXTS
%define UMAX    4000                ; undo: one byte per step
%define O_UNDO  O_BMP+BMPSZ
%define BLKSIZE O_UNDO+UMAX

; ---- modes of the tick loop
%define M_IDLE  0
%define M_STEP  1                   ; the worker walks or pushes
%define M_WIPE  2                   ; a level appears
%define M_WON   3                   ; the worker cheers

%define WALKF   6                   ; frames per step: walking, pushing,
%define PUSHF   8
%define PATHF   4                   ; walking to a mouse click
%define HOLDT   12                  ; ticks until a held key repeats
%define HOLDMAX 75                  ; ... and without a sign of life ends

; Colours (GEOS default palette)
%define C_BLACK  0
%define C_LGREY  7
%define C_DGREY  8
%define C_YELLOW 14
%define C_WHITE  15
%define TRANSP   13                 ; transparent in the sprites

; directions: 0 up, 1 down, 2 left, 3 right (as in the solutions)
%define D_UP    0
%define D_DOWN  1
%define D_LEFT  2
%define D_RIGHT 3

; Process data, same layout as the SDK application template / Sarkwo.
%define V_WIN     0xAE
%define V_ODS     0xC0
%define V_OSI     0xC2
%define VIS_CLASS 0x100
%define V_FW   0xC4
%define V_FH   0xC6
%define V_WTAB 0xC8
%define V_INFO 0xCA
%define UI_RES   3
%define D_DLG    0xac          ; GenSummons "Info ueber Sokoban" (postbuild.pl)
%define INFO_W   300
%define INFO_H   262
%define FONT_BERK 0x0202
%define C_DLG    7
%define VIS_RES   11
%define VIS_CHUNK 0x22
%define MSG_TICK  0x0c30

%macro VIS_ENTER 0
 mov [es:V_ODS],ds
 mov [es:V_OSI],si
 push es
 pop ds
%endmacro

G1_METHOD 0x0a01, app_open
G1_METHOD 0x0a03, app_close
G1_METHOD 0x0004, meta_attach
G1_METHOD 0x0057, view_closed
G1_METHOD 0x0049, info_exposed
G1_METHOD 0x007b, info_kbd
G1_METHOD 0x0c03, info_menu
G1_METHOD 0x0c04, info_ok
G1_METHOD MSG_TICK, tick
G1_METHOD 0x0005, meta_detach
vis_class_table:
 db 'G1VISCLS'
 dw 12
 dw 0x2071,0x0049,0x007b,0x00c3,0x0057
 dw 0x0c10,0x0c11,0x0c12,0x0c13
 dw 0x0c20,0x0c21,0x0c22
 dw vis_draw,vis_exposed,vis_kbd_char,vis_start_select,vis_closed
 dw m_first,m_prev,m_next,m_max
 dw m_restart,m_undo,m_solution

app_open:
 push es
 pop ds
 mov word [V_WIN],0
 mov di,PROCESS_CLASS
 KCALL 489
 retf

; The application ends: stop the tick loop before its window goes away. A tick
; that draws while GEOS closes the window ends in "bad handle passed to
; system" (seen in GeoWorks 1.28).
meta_detach:
 mov word [es:V_WIN],0
 mov di,PROCESS_CLASS
 KCALL 489
 retf

app_close:
 mov word [es:V_WIN],0
 xor cx,cx
 retf

meta_attach:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

view_closed:
 cmp word [V_INFO],0
 je .main
 mov word [V_INFO],0
 jmp .super
.main:
 mov word [V_WIN],0
.super:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

; ---------------------------------------------------------------- info dialog
; Taken over unchanged from Sarkwo 1.2 (GeoArrows, Net, BeispielApp 2.4).
info_menu:
 mov word [V_INFO],1
 mov ax,0x4197                    ; MSG_GEN_INTERACTION_INITIATE
 mov si,D_DLG
 call info_ui_call
 retf

info_ok:
 retf

info_kbd:
 test dl,0x81
 jnz .pass
 cmp cl,0x1b                      ; ESC
 jne .pass
 cmp word [V_INFO],1
 jne .pass
 mov ax,0x419a                    ; MSG_GEN_INTERACTION_DISMISS
 mov si,D_DLG
 call info_ui_call
 retf
.pass:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

info_ui_call:
 push bx
 push di
 push ax
 mov bx,UI_RES
 KCALL 150                        ; GeodeGetResourceHandle
 pop ax
 mov di,0x80c0
 KCALL 169                        ; ObjMessage (call)
 pop di
 pop bx
 ret

info_exposed:
 mov di,cx
 KCALL 211                        ; GrCreateState
 KCALL 446                        ; GrBeginUpdate
 call info_bounds
 call info_paint
 KCALL 447                        ; GrEndUpdate
 KCALL 212                        ; GrDestroyState
 retf

info_bounds:
 push di
 KCALL 440                        ; GrGetWinBounds
 pop di
 push ax
 push bx
 push cx
 push dx
 mov si,ax
 or si,bx
 jz .not
 mov dx,ax
 xor cx,cx
 xor ax,ax
 push di
 KCALL 310                        ; GrApplyTranslation
 pop di
.not:
 pop dx
 pop cx
 pop bx
 pop ax
 sub cx,ax
 sub dx,bx
 inc cx
 inc dx
 mov [V_FW],cx
 mov [V_FH],dx
 ret

info_paint:
 mov al,C_DLG
 push di
 xor ah,ah
 KCALL 355                        ; GrSetAreaColor
 pop di
 xor ax,ax
 xor bx,bx
 mov cx,[V_FW]
 mov dx,[V_FH]
 push di
 KCALL 336                        ; GrFillRect
 pop di
 mov al,0
 push di
 xor ah,ah
 KCALL 359                        ; GrSetTextColor
 pop di
 mov si,info_tab
.l:
 mov al,[cs:si]
 or al,al
 jz .d
 mov bx,[cs:si+1]
 add si,3
 cmp al,1
 je .logo
 xor ah,ah
 push si
 push bx
 call info_font
 pop bx
 pop si
 call info_center
.skip:
 mov al,[cs:si]
 inc si
 or al,al
 jnz .skip
 jmp .l
.logo:
 push si
 mov ax,[V_FW]
 sub ax,72
 sar ax,1
 push di
 push ds
 push cs
 pop ds
 mov si,logo_bmp
 xor dx,dx
 xor cx,cx
 KCALL 326                        ; GrDrawBitmap
 pop ds
 pop di
 pop si
 jmp .l
.d:
 ret

info_font:
 push di
 mov bx,bw10
 cmp ax,12
 jb .t
 mov bx,bw12
.t:
 mov [V_WTAB],bx
 mov dx,ax
 mov cx,FONT_BERK
 xor ah,ah
 KCALL 366                        ; GrSetFont
 pop di
 push di
 xor al,al
 mov ah,0xff
 KCALL 362                        ; GrSetTextStyle
 pop di
 ret

info_center:
 push bx
 xor dx,dx
 push si
.w:
 mov al,[cs:si]
 or al,al
 jz .e
 inc si
 sub al,0x20
 jb .w
 xor ah,ah
 mov bx,ax
 add bx,[V_WTAB]
 mov al,[cs:bx]
 add dx,ax
 jmp .w
.e:
 pop si
 pop bx
 mov ax,[V_FW]
 sub ax,dx
 sar ax,1
 jns .x
 xor ax,ax
.x:
 push di
 push si
 push ds
 push cs
 pop ds
 xor cx,cx
 KCALL 330                        ; GrDrawText
 pop ds
 pop si
 pop di
 ret

; size, y, text (GEOS charset: 0x9A o-umlaut, 0x9F u-umlaut, 0xA9 copyright,
; 0x8A a-umlaut, 0xA7 sz)
info_tab:
 db 12
 dw 6
 db 'Sokoban',0
 db 12
 dw 24
 db 'Version 1.0',0
 db 1
 dw 46
%ifdef LANG_EN
 db 10
 dw 126
 db 'Puzzle game: push all crates',0
 db 10
 dw 140
 db 'onto the lamps',0
 db 10
 dw 154
 db 'Own code, graphics and levels',0
 db 10
 dw 168
 db 'in 8086 assembler for GeoWorks 1.*',0
%else
 db 10
 dw 126
 db 'Denkspiel: alle Kisten auf die',0
 db 10
 dw 140
 db 'Lampen schieben',0
 db 10
 dw 154
 db 'Eigener Code, eigene Grafik und Level',0
 db 10
 dw 168
 db 'in 8086-Assembler f',0x9F,'r GeoWorks 1.*',0
%endif
 db 12
 dw 190
 db '2026 ',0xA9,' by M',0x9A,'llerjaner',0
 db 12
 dw 208
 db 'Johannes M',0x9A,'ller, Syhra',0
%ifdef LANG_EN
 db 10
 dw 228
 db 'Apache License 2.0',0
%else
 db 10
 dw 228
 db 'Apache-Lizenz 2.0',0
%endif
 db 10
 dw 242
 db 'Build: 20261222-SKBN1',0
 db 0

; ---------------------------------------------------------------- menus
m_first:
 VIS_ENTER
 mov ax,1
 jmp m_goto
m_prev:
 VIS_ENTER
 mov ax,[cs:level]
 dec ax
 jz m_done
 jmp m_goto
m_next:
 VIS_ENTER
 call can_next
 jc m_done
 mov ax,[cs:level]
 inc ax
 jmp m_goto
m_max:
 VIS_ENTER
 mov ax,[cs:maxlevel]
m_goto:
 call goto_level
m_done:
 jmp vis_ret
m_restart:
 VIS_ENTER
 call new_board
 jmp vis_ret
m_undo:
 VIS_ENTER
 call undo
 jmp vis_ret
m_solution:
 VIS_ENTER
 cmp byte [cs:inited],0
 je m_done
 call new_board
 mov byte [cs:demo],1
 mov word [cs:demopos],0
 call panel_now
 jmp vis_ret

; AX = level: remember it and show it
goto_level:
 cmp byte [cs:inited],0
 je .r
 mov [cs:level],ax
 call save_progress
 call new_board
.r:
 ret

new_board:
 cmp byte [cs:inited],0
 je .r
 call start_level
 call redraw_all
.r:
 ret

; CF = 0 when the next level is unlocked
can_next:
 mov ax,[cs:level]
 cmp ax,[cs:maxlevel]
 jae .no
 clc
 ret
.no:
 stc
 ret

; ---------------------------------------------------------------- vis
vis_draw:
 VIS_ENTER
 mov word [V_WIN],1
 mov di,bp
 cmp byte [cs:inited],0
 jne .paint
 push di
 call init_game
 pop di
 cmp byte [cs:inited],0
 je .nomem
.paint:
 call win_bounds
 call layout
 call paint_all
 cmp byte [cs:running],0
 jne .r
 mov byte [cs:running],1
 call post_tick
.r:
 jmp vis_ret
.nomem:                                 ; no memory for the pictures
 mov al,C_DGREY
 call set_area
 xor ax,ax
 xor bx,bx
 mov cx,4000
 mov dx,3000
 call fill_rect
 jmp vis_ret

vis_exposed:
 VIS_ENTER
 mov word [V_WIN],1
 mov ax,0x0049
 jmp vis_super

; The window is closed or becomes an icon: the tick loop has to stop (drawing
; without a window is a fatal error); the next MSG_VIS_DRAW starts it again.
vis_closed:
 VIS_ENTER
 mov word [V_WIN],0
 mov byte [cs:heldon],0
 mov ax,0x0057
 jmp vis_super

vis_ret:
 mov si,[V_OSI]
 mov ds,[V_ODS]
 retf

; pass the message in AX on to VisContentClass (CX, DX, BP unchanged)
vis_super:
 push ds
 pop es
 mov si,[V_OSI]
 mov ds,[V_ODS]
 mov di,VIS_CLASS
 KCALL 489
 retf

; Keys. Arrow keys: a press walks one step (steps are queued while the worker
; is moving); as long as the key is held down she goes on (see tick_idle).
; DL bit 0 = release, bit 7 = state key.
vis_kbd_char:
 VIS_ENTER
 cmp byte [cs:inited],0
 je .pass
 test dl,0x80
 jnz .pass
 cmp ch,0xff
 jne .ascii
 mov al,cl
 sub al,0x90                     ; VC_UP, VC_DOWN, VC_RIGHT, VC_LEFT
 cmp al,3
 ja .noarrow
 cmp al,2
 jb .dir
 xor al,1                        ; -> 2 left, 3 right
.dir:
 test dl,1
 jnz .release
 call key_dir
 jmp .eaten
.release:
 cmp al,[cs:held]
 jne .eaten
 mov byte [cs:heldon],0
 jmp .eaten
.noarrow:
 test dl,1
 jnz .pass
 cmp cl,0x8d                     ; VC_ENTER
 je .fire
 cmp cl,0x88                     ; VC_BACKSPACE
 je .undo
 jmp .pass
.ascii:
 test dl,1
 jnz .pass
 mov al,cl
 cmp al,' '
 je .fire
 cmp al,13
 je .fire
 or al,0x20
 cmp al,'r'
 je .restart
 cmp al,'n'
 je .next
 cmp al,'p'
 je .prev
 cmp al,'u'
 je .undo
.pass:
 mov ax,0x007b
 jmp vis_super
.fire:
 cmp byte [cs:mode],M_WON
 jne .eaten
 call after_won
 jmp .eaten
.undo:
 call undo
 jmp .eaten
.restart:
 call new_board
 jmp .eaten
.next:
 call can_next
 jc .eaten
 mov ax,[cs:level]
 inc ax
 jmp .go
.prev:
 mov ax,[cs:level]
 dec ax
 jz .eaten
.go:
 call goto_level
.eaten:
 mov ax,0x8000
 jmp vis_ret

; AL = direction of a pressed arrow key
key_dir:
 cmp byte [cs:mode],M_WON
 je .r
 cmp byte [cs:demo],0
 je .play
 jmp new_board                   ; a key ends the demonstration
.play:
 mov dx,[cs:clock]
 cmp byte [cs:heldon],0
 je .first
 cmp al,[cs:held]
 jne .first
 mov [cs:heldlast],dx            ; keyboard repeat: still held
.r:
 ret
.first:
 mov byte [cs:heldon],1
 mov [cs:held],al
 mov [cs:heldt],dx
 mov [cs:heldlast],dx
 cmp byte [cs:bypath],0
 je .add
 call clear_queue                ; a key ends a walk started by the mouse
.add:
 cmp word [cs:qlen],4
 jae .r
 ; move the waiting steps to the start, then append the new one
 xor bx,bx
 mov si,[cs:qpos]
.shift:
 cmp bx,[cs:qlen]
 jae .put
 mov ah,[cs:queue+si+bx]
 mov [cs:queue+bx],ah
 inc bx
 jmp .shift
.put:
 mov [cs:queue+bx],al
 inc word [cs:qlen]
 mov word [cs:qpos],0
 ret

clear_queue:
 mov word [cs:qlen],0
 mov word [cs:qpos],0
 mov byte [cs:bypath],0
 ret

; Left button: walk to the clicked cell by the shortest way, or push the
; crate next to the worker.
vis_start_select:
 VIS_ENTER
 cmp byte [cs:inited],0
 je .done
 cmp byte [cs:mode],M_WON
 jne .play
 call after_won
 jmp .done
.play:
 cmp byte [cs:mode],M_WIPE
 je .done
 cmp byte [cs:demo],0
 je .cell
 call new_board
 jmp .done
.cell:
 mov ax,cx
 sub ax,[cs:bx0]
 jl .done
 mov cx,dx
 xor dx,dx
 div word [cs:tpx]
 cmp ax,[cs:cols]
 jae .done
 mov si,ax                       ; SI = column
 mov ax,cx
 sub ax,[cs:by0]
 jl .done
 xor dx,dx
 div word [cs:tpx]
 cmp ax,[cs:rows]
 jae .done
 mov bx,si
 call cell_index
 call click_cell
.done:
 mov ax,0x8000
 jmp vis_ret

; BX = clicked cell
click_cell:
 mov byte [cs:heldon],0
 call clear_queue
 mov si,[cs:ppos]                ; where the worker is (or will be)
 cmp byte [cs:mode],M_STEP
 jne .here
 mov si,[cs:pnext]
.here:
 mov al,[cs:grid+bx]
 test al,F_CRATE
 jnz .crate
 cmp al,2
 jb .r
 cmp bx,si
 je .r
 mov di,[cs:cnext]
 cmp byte [cs:pushing],0         ; a crate on its way stands there soon
 je .find
 or byte [cs:grid+di],F_CRATE
 push di
 call find_path
 pop di
 pushf
 and byte [cs:grid+di],~F_CRATE & 0xff
 popf
 jmp .found
.find:
 call find_path
.found:
 jc .r
 mov byte [cs:bypath],1
.r:
 ret
.crate:
 xor di,di
.nb:
 mov ax,si
 mov cx,di
 push di
 shl di,1
 add ax,[cs:delta+di]
 pop di
 cmp ax,bx
 je .push
 inc di
 cmp di,4
 jb .nb
 ret
.push:
 mov [cs:queue],cl
 mov word [cs:qlen],1
 ret

; Shortest way from cell SI to cell BX -> queue. Breadth first from the goal;
; way[] holds for every cell the direction towards it. CF = 1: no way.
find_path:
 mov cx,NCELL
 xor di,di
.clr:
 mov byte [cs:way+di],0xff
 inc di
 loop .clr
 mov byte [cs:way+bx],4
 mov [cs:bfs],bl
 xor bp,bp                       ; BP = read, CX = write position
 mov cx,1
.next:
 cmp bp,cx
 jae .none
 mov di,bp
 mov bl,[cs:bfs+di]
 xor bh,bh
 inc bp
 cmp bx,si
 je .found
 xor di,di
.nb:
 push di
 shl di,1
 mov dx,[cs:delta+di]
 pop di
 add dx,bx
 xchg bx,dx
 cmp byte [cs:way+bx],0xff
 jne .no
 mov al,[cs:grid+bx]
 cmp al,2
 je .free
 cmp al,3
 jne .no
.free:
 mov ax,di
 xor al,1                        ; back towards the goal
 mov [cs:way+bx],al
 xchg di,cx
 mov [cs:bfs+di],bl
 inc di
 xchg di,cx
.no:
 xchg bx,dx
 inc di
 cmp di,4
 jb .nb
 jmp .next
.none:
 stc
 ret
.found:
 xor di,di
.walk:
 mov al,[cs:way+bx]
 cmp al,4
 je .end
 mov [cs:queue+di],al
 inc di
 xor ah,ah
 shl ax,1
 push si
 mov si,ax
 add bx,[cs:delta+si]
 pop si
 jmp .walk
.end:
 mov [cs:qlen],di
 mov word [cs:qpos],0
 clc
 ret

; AX = row, BX = column -> BX = index of the cell. Destroys AX, DX.
cell_index:
 inc ax
 mov dx,STRIDE
 mul dx
 add bx,ax
 inc bx
 ret

; After a solved level: the next one (after a demonstration the same again).
after_won:
 cmp byte [cs:demo],0
 jne .again
 call can_next
 jc .again
 mov ax,[cs:level]
 inc ax
 jmp goto_level
.again:
 jmp new_board

; ---------------------------------------------------------------- the tick
post_tick:
 KCALL 149                       ; GeodeGetProcessHandle -> BX
 mov ax,MSG_TICK
 xor cx,cx
 xor si,si
 xor dx,dx
 xor bp,bp
 mov di,0x4000                   ; MF_FORCE_QUEUE
 KCALL 169                       ; ObjMessage
 ret

tick:
 push es
 pop ds
 cmp word [V_WIN],0
 jne .on
 mov byte [cs:running],0         ; the window is gone: stop
 retf
.on:
 mov word [cs:pause],3
 call gs_begin
 jc .sleep
 mov al,[cs:mode]
 cmp al,M_IDLE
 jne .n1
 call tick_idle
 jmp .extra
.n1:
 cmp al,M_STEP
 jne .n2
 call tick_step
 jmp .extra
.n2:
 cmp al,M_WIPE
 jne .n3
 call tick_wipe
 jmp .end
.n3:
 call tick_won
.extra:
 call tick_lamps
 call tick_spark
.end:
 call gs_end
.sleep:
 mov ax,[cs:pause]
 add [cs:clock],ax
 KCALL 184                       ; TimerSleep
 call post_tick
 retf

; Nothing moves: what comes next? Demonstration, queued steps, held key;
; otherwise the worker blinks and turns to the player after a while.
tick_idle:
 cmp byte [cs:demo],0
 je .queue
 call demo_next
 jmp .try
.queue:
 cmp word [cs:qlen],0
 je .held
 mov bx,[cs:qpos]
 mov al,[cs:queue+bx]
 inc word [cs:qpos]
 dec word [cs:qlen]
 jnz .try
 mov word [cs:qpos],0
.try:
 call try_move
 jnc .started
 call clear_queue
 jmp .blocked
.held:
 mov byte [cs:bypath],0
 cmp byte [cs:heldon],0
 je .still
 mov ax,[cs:clock]
 mov bx,ax
 sub ax,[cs:heldt]
 cmp ax,HOLDT
 jb .still
 sub bx,[cs:heldlast]
 cmp bx,HOLDMAX
 jbe .go
 mov byte [cs:heldon],0
 jmp .still
.go:
 mov al,[cs:held]
 call try_move
 jnc .started
 mov byte [cs:heldon],0          ; a wall
.blocked:
 mov word [cs:idle],0
 jmp draw_worker
.started:
 mov word [cs:idle],0
 jmp tick_step                   ; the first frame at once
.still:
 cmp byte [cs:stale],0           ; still in walking position
 je .calm
 call draw_worker
.calm:
 inc word [cs:idle]
 mov ax,[cs:idle]
 cmp ax,100                      ; 5 seconds
 jne .b
 mov byte [cs:pdir],D_DOWN
 call draw_worker
.b:
 mov ax,[cs:idle]
 and ax,63
 cmp ax,60
 jne .b2
 mov byte [cs:blink],1
 jmp draw_worker
.b2:
 cmp ax,63
 jne .r
 mov byte [cs:blink],0
 jmp draw_worker
.r:
 ret

; -> AL = next step of the solution
demo_next:
 mov bx,[cs:demopos]
 inc word [cs:demopos]
 mov cx,bx
 and cl,3
 shl cl,1
 shr bx,1
 shr bx,1
 add bx,[cs:solptr]
 mov al,[cs:bx]
 shr al,cl
 and al,3
 ret

; AL = direction. Starts a step if it is possible (CF = 0). The worker turns
; in any case.
try_move:
 mov [cs:pdir],al
 xor ah,ah
 shl ax,1
 mov si,ax
 mov dx,[cs:delta+si]
 mov bx,[cs:ppos]
 mov [cs:stepd],dx
 add bx,dx
 mov [cs:pnext],bx
 mov al,[cs:grid+bx]
 cmp al,2
 jb .no
 mov byte [cs:pushing],0
 mov ah,WALKF
 cmp byte [cs:bypath],0
 je .w
 mov ah,PATHF
.w:
 test al,F_CRATE
 jz .ok
 cmp byte [cs:bypath],0          ; a walk by mouse never pushes
 jne .no
 mov si,bx
 add si,dx                       ; the cell behind the crate
 mov al,[cs:grid+si]
 cmp al,2
 je .push
 cmp al,3
 jne .no
.push:
 mov [cs:cnext],si
 mov byte [cs:pushing],1
 and byte [cs:grid+bx],~F_CRATE & 0xff
 mov ah,PUSHF
.ok:
 mov [cs:nframes],ah
 mov al,[cs:pushing]
 mov [cs:pushpose],al
 mov byte [cs:phase],0
 mov byte [cs:mode],M_STEP
 xor byte [cs:foot],1
 call remember
 cmp word [cs:moves],9999
 jae .m
 inc word [cs:moves]
.m:
 cmp byte [cs:pushing],0
 je .region
 cmp word [cs:pushes],9999
 jae .region
 inc word [cs:pushes]
.region:
 ; the cells that change: worker, next cell and (pushing) the one behind
 mov ax,[cs:ppos]
 mov cx,2
 cmp byte [cs:pushing],0
 je .two
 inc cx
.two:
 call set_region
 clc
 ret
.no:
 stc
 ret

; AX = first cell, CX = number of cells in the direction stepd: region of the
; board to be put together (rcell = its top left cell, rcw x rch cells).
set_region:
 mov dx,[cs:stepd]
 mov bx,cx
 dec bx
 or dx,dx
 jns .pos
.back:                           ; up or left: the last cell is the first
 or bx,bx
 jz .pos
 add ax,dx
 dec bx
 jmp .back
.pos:
 mov [cs:rcell],ax
 mov word [cs:rcw],1
 mov word [cs:rch],1
 cmp dx,1
 je .hor
 cmp dx,-1
 je .hor
 mov [cs:rch],cx
 ret
.hor:
 mov [cs:rcw],cx
 ret

; undo stack: direction, bit 2 = a crate was pushed
remember:
 push es
 mov es,[cs:gseg]
 mov di,[cs:usp]
 cmp di,UMAX
 jb .room
 push ds                         ; full: forget the older half
 push es
 pop ds
 mov si,O_UNDO+UMAX/2
 mov di,O_UNDO
 mov cx,UMAX/4
 cld
 rep movsw
 pop ds
 mov di,UMAX/2
.room:
 mov al,[cs:pushing]
 shl al,1
 shl al,1
 or al,[cs:pdir]
 mov [es:di+O_UNDO],al
 inc di
 mov [cs:usp],di
 pop es
 ret

; One frame of a step.
tick_step:
 mov word [cs:pause],1
 ; slow computer: more than one BIOS tick (55 ms) since the last frame -
 ; leave out three frames for every further one
 push es
 mov ax,0x40
 mov es,ax
 mov ax,[es:0x6c]
 pop es
 mov bx,ax
 xchg [cs:biost],bx
 sub ax,bx                       ; AX = BIOS ticks since then
 cmp byte [cs:phase],0
 je .one                         ; first frame of a step
 dec ax
 jle .one
 cmp ax,3
 jbe .skip
 mov ax,3
.skip:
 mov bl,3
 mul bl
 add [cs:phase],al
.one:
 inc byte [cs:phase]
 mov byte [cs:stale],1
 mov al,[cs:phase]
 cmp al,[cs:nframes]
 jae .last
 jmp draw_region
.last:
 call finish_step
 call draw_region
 call panel_numbers
 jmp check_won

; The step is done: new places of worker and crate (no drawing).
finish_step:
 mov bx,[cs:pnext]
 mov [cs:ppos],bx
 mov byte [cs:mode],M_IDLE
 cmp byte [cs:pushing],0
 je .r
 mov byte [cs:pushing],0
 mov byte [cs:hadpush],1
 mov bx,[cs:cnext]
 or byte [cs:grid+bx],F_CRATE
 test byte [cs:grid+bx],1
 jz .count
 mov [cs:sparkcell],bx           ; a crate has reached a lamp
 mov byte [cs:spark],1
.count:
 jmp count_goals
.r:
 ret

; ongoal = crates standing on goals
count_goals:
 xor bx,bx
 xor ax,ax
.l:
 mov dl,[cs:grid+bx]
 cmp dl,3+F_CRATE
 jne .n
 inc ax
.n:
 inc bx
 cmp bx,NCELL
 jb .l
 mov [cs:ongoal],ax
 ret

check_won:
 mov ax,[cs:ongoal]
 cmp ax,[cs:ncrates]
 jne .r
 mov byte [cs:mode],M_WON
 mov word [cs:wint],0
 mov byte [cs:heldon],0
 call clear_queue
 ; rating: 3 stars with the fewest pushes, 2 if at most a quarter + 2 more
 mov ax,[cs:pushes]
 call rate
 mov [cs:stars],al
 cmp byte [cs:demo],0
 jne .panel
 mov ax,[cs:pushes]
 cmp ax,255
 jbe .b
 mov ax,255
.b:
 mov bx,[cs:level]
 dec bx
 mov ah,[cs:best+bx]
 or ah,ah
 jz .better
 cmp al,ah
 jae .unlock
.better:
 mov [cs:best+bx],al
.unlock:
 mov ax,[cs:level]
 add ax,AHEAD
 cmp ax,NLEVELS
 jbe .ml
 mov ax,NLEVELS
.ml:
 cmp ax,[cs:maxlevel]
 jbe .save
 mov [cs:maxlevel],ax
.save:
 call save_progress
.panel:
 mov di,[cs:gstate]
 jmp paint_panel
.r:
 ret

; AX = pushes -> AL = stars 0..3 (0 pushes: not solved yet)
rate:
 or ax,ax
 jz .r
 mov cx,ax
 mov dl,[cs:par]
 xor dh,dh
 mov al,3
 cmp cx,dx
 jbe .r
 mov bx,dx
 shr bx,1
 shr bx,1
 add bx,dx
 inc bx
 inc bx
 dec al
 cmp cx,bx
 jbe .r
 dec al
.r:
 ret

; A level appears diagonally, one step per tick.
tick_wipe:
 mov word [cs:pause],1
 inc word [cs:wipe]
 xor bx,bx                       ; column
.col:
 mov ax,[cs:wipe]
 sub ax,bx
 jl .done
 cmp ax,[cs:rows]
 jae .next
 push bx
 call cell_index
 call draw_cell
 pop bx
.next:
 inc bx
 cmp bx,[cs:cols]
 jb .col
.done:
 mov ax,[cs:rows]
 add ax,[cs:cols]
 cmp [cs:wipe],ax
 jb .r
 mov byte [cs:mode],M_IDLE
 mov word [cs:idle],0
 cmp byte [cs:demo],0
 je .r
 mov word [cs:pause],20
.r:
 ret

; Cheering: she jumps, sparks on the crates, the stars appear one by one.
tick_won:
 mov word [cs:pause],2
 cmp word [cs:wint],241
 jae .c
 inc word [cs:wint]
.c:
 mov ax,[cs:wint]
 cmp ax,196                      ; then she just stands there, arms up
 ja .stars
 mov bl,14
 div bl
 mov bl,ah
 xor bh,bh
 mov al,[cs:jumps+bx]
 xor ah,ah
 mul word [cs:ts]
 mov bx,24
 div bx
 mov [cs:jump],ax
 mov word [cs:stepd],STRIDE      ; region: the cell above and her own
 mov ax,[cs:ppos]
 sub ax,STRIDE
 mov cx,2
 call set_region
 call draw_region
.stars:
 mov ax,[cs:wint]
 mov bl,12
 div bl
 or ah,ah
 jnz .spark
 cmp al,[cs:stars]
 ja .spark
 mov cl,al
 dec cl
 mov al,SP_MEDAL1
 call draw_medal
.spark:
 cmp byte [cs:spark],0
 jne .r
 ; another crate, by chance
 call random
 xor dx,dx
 div word [cs:ncrates]           ; DX = which one
 xor bx,bx
.find:
 cmp byte [cs:grid+bx],3+F_CRATE
 jne .n
 dec dx
 js .this
.n:
 inc bx
 cmp bx,NCELL
 jb .find
 ret
.this:
 mov [cs:sparkcell],bx
 mov byte [cs:spark],1
.r:
 ret

random:
 mov ax,[cs:seed]
 mov dx,25173
 mul dx
 add ax,13849
 mov [cs:seed],ax
 mov al,ah
 xor ah,ah
 ret

; The lamps under free goals glow.
tick_lamps:
 mov ax,[cs:pause]
 add [cs:lampt],ax
 cmp word [cs:lampt],14
 jb .r
 mov word [cs:lampt],0
 mov al,[cs:lampph]
 inc al
 and al,3
 mov [cs:lampph],al
 mov bl,al
 xor bh,bh
 mov al,[cs:lampseq+bx]
 mov [cs:lamp],al
 xor bx,bx
.l:
 cmp byte [cs:grid+bx],3
 jne .n
 call busy_cell
 jc .n
 push bx
 call draw_cell
 pop bx
.n:
 inc bx
 cmp bx,NCELL
 jb .l
.r:
 ret

; The spark on a crate that has reached a lamp: 5 pictures.
tick_spark:
 cmp byte [cs:spark],0
 je .r
 mov ax,[cs:pause]
 add [cs:sparkt],ax
 cmp word [cs:sparkt],4
 jb .r
 mov word [cs:sparkt],0
 inc byte [cs:spark]
 cmp byte [cs:spark],6
 jbe .draw
 mov byte [cs:spark],0
.draw:
 mov bx,[cs:sparkcell]
 call busy_cell
 jc .r
 jmp draw_cell
.r:
 ret

; CF = 1 when cell BX belongs to the region that is drawn by a step (or the
; jumps) anyway. Keeps BX.
busy_cell:
 cmp byte [cs:mode],M_IDLE
 je .free
 mov ax,[cs:rcell]
 mov cx,[cs:rch]
.row:
 mov dx,bx
 sub dx,ax
 cmp dx,[cs:rcw]
 jb .busy
 add ax,STRIDE
 loop .row
.free:
 clc
 ret
.busy:
 stc
 ret

; Taking back the last step (as often as you like).
undo:
 cmp byte [cs:inited],0
 je .r
 cmp byte [cs:mode],M_WIPE
 je .r
 cmp byte [cs:demo],0
 je .play
 jmp new_board
.r:
 ret
.play:
 mov byte [cs:heldon],0
 call clear_queue
 cmp byte [cs:mode],M_STEP
 jne .rest
 call finish_step
.rest:
 cmp word [cs:usp],0
 je .r
 mov al,[cs:mode]
 mov byte [cs:mode],M_IDLE
 mov [cs:waswon],al
 mov byte [cs:spark],0
 mov byte [cs:stale],0
 dec word [cs:usp]
 push es
 mov es,[cs:gseg]
 mov di,[cs:usp]
 mov al,[es:di+O_UNDO]
 pop es
 mov ah,al
 and al,3
 mov [cs:pdir],al
 mov bl,al
 xor bh,bh
 shl bx,1
 mov dx,[cs:delta+bx]
 mov [cs:stepd],dx
 mov si,[cs:ppos]
 mov cx,2
 test ah,4
 jz .walk
 mov bx,si
 add bx,dx
 and byte [cs:grid+bx],~F_CRATE & 0xff
 or byte [cs:grid+si],F_CRATE
 inc cx
 cmp word [cs:pushes],0
 je .walk
 dec word [cs:pushes]
 mov byte [cs:hadpush],1
.walk:
 sub si,dx
 mov [cs:ppos],si
 cmp word [cs:moves],0
 je .m
 dec word [cs:moves]
.m:
 mov ax,si
 call set_region
 call count_goals
 mov word [cs:idle],0
 cmp byte [cs:waswon],M_WON
 jne .part
 jmp redraw_all                  ; also the panel and the last jump
.part:
 call gs_begin
 jc .r2
 call draw_region
 call panel_numbers
 call gs_end
.r2:
 ret

; ---------------------------------------------------------------- levels
init_game:
 mov ax,BLKSIZE
 mov cx,0xc000
 KCALL 0                         ; MemAlloc zeroed + locked
 jc .r
 mov [cs:ghan],bx
 mov [cs:gseg],ax
 push es
 mov ax,0x40
 mov es,ax
 mov ax,[es:0x6c]                ; BIOS tick counter seeds the sparks
 pop es
 mov [cs:seed],ax
 call load_progress
 mov byte [cs:inited],1
 call start_level
.r:
 ret

; Reads level [level] from levels.inc and starts it.
start_level:
 xor bx,bx
.clr:
 mov byte [cs:grid+bx],0
 inc bx
 cmp bx,NCELL
 jb .clr
 mov bx,[cs:level]
 dec bx
 shl bx,1
 mov si,[cs:level_tab+bx]
 xor ah,ah
 mov al,[cs:si]
 mov [cs:cols],ax
 mov al,[cs:si+1]
 mov [cs:rows],ax
 mov al,[cs:si+2]
 mov [cs:par],al
 add si,3
 mov word [cs:ncrates],0
 xor di,di                       ; DI = number of the cell
 mov bx,STRIDE+1
 xor dx,dx                       ; DL = column, DH = row
.cell:
 mov al,[cs:si]
 test di,1
 jnz .low
 mov cl,4
 shr al,cl
 jmp .have
.low:
 inc si
.have:
 inc di
 and al,15
 test al,8
 jz .nop
 mov [cs:ppos],bx
 and al,7
.nop:
 mov [cs:grid+bx],al
 test al,F_CRATE
 jz .noc
 inc word [cs:ncrates]
.noc:
 inc bx
 inc dl
 cmp dl,[cs:cols]
 jb .cell
 xor dl,dl
 add bx,STRIDE
 sub bx,[cs:cols]
 inc dh
 cmp dh,[cs:rows]
 jb .cell
 test di,1
 jz .even
 inc si
.even:
 add si,2                        ; number of steps (for tests only)
 mov [cs:solptr],si
 xor ax,ax
 mov [cs:moves],ax
 mov [cs:pushes],ax
 mov [cs:usp],ax
 mov [cs:idle],ax
 mov [cs:demo],al
 mov [cs:heldon],al
 mov [cs:pushing],al
 mov [cs:blink],al
 mov [cs:spark],al
 mov [cs:stale],al
 mov [cs:stars],al
 mov [cs:jump],ax
 mov byte [cs:pdir],D_DOWN
 call clear_queue
 call count_goals
 mov byte [cs:mode],M_WIPE
 mov word [cs:wipe],-1
 ; the look changes every 15 levels
 mov ax,[cs:level]
 dec ax
 mov bl,15
 div bl
 and al,3
 mov bl,18
 mul bl
 add ax,themes
 mov bx,ax
 mov al,[cs:bx]
 mov [cs:c_bg],al
 inc bx
 inc bx
 mov [cs:themap],bx
 cmp byte [cs:laid],0
 je .r
 call layout
.r:
 ret

; ---------------------------------------------------------------- drawing
; GState for drawing outside MSG_VIS_DRAW (animation frames). DI = GState,
; CF = 1 when there is no window. gs_end releases it.
begin_direct:
 push si
 push bp
 mov bx,VIS_RES
 KCALL 150
 mov si,VIS_CHUNK
 mov ax,0x2063                   ; MSG_VIS_VUP_CREATE_GSTATE
 mov di,0x8080
 KCALL 169
 mov di,bp
 pop bp
 pop si
 or di,di
 jz .no
 clc
 ret
.no:
 stc
 ret

gs_begin:
 cmp word [V_WIN],0
 je .no
 cmp byte [cs:laid],0
 je .no
 mov ax,[V_ODS]
 mov [cs:sv_ods],ax
 mov ax,[V_OSI]
 mov [cs:sv_osi],ax
 call begin_direct
 jc .back
 mov [cs:gstate],di
 call translate
 clc
 ret
.back:
 call gs_restore
.no:
 stc
 ret

gs_end:
 mov di,[cs:gstate]
 KCALL 212                       ; GrDestroyState
gs_restore:
 mov ax,[cs:sv_ods]
 mov [V_ODS],ax
 mov ax,[cs:sv_osi]
 mov [V_OSI],ax
 ret

; DI = GState: window origin to 0,0; size -> vw, vh (as Sandfall)
translate:
win_bounds:
 mov [cs:gstate],di
 push di
 KCALL 440                       ; GrGetWinBounds
 pop di
 push ax
 push bx
 push cx
 push dx
 mov si,ax
 or si,bx
 jz .not
 mov dx,ax
 xor cx,cx
 xor ax,ax
 push di
 KCALL 310                       ; GrApplyTranslation
 pop di
.not:
 pop dx
 pop cx
 pop bx
 pop ax
 sub cx,ax
 sub dx,bx
 inc cx
 inc dx
 mov [cs:vw],cx
 mov [cs:vh],dx
 ret

redraw_all:
 call gs_begin
 jc .r
 call layout
 call paint_all
 call gs_end
.r:
 ret

panel_now:
 call gs_begin
 jc .r
 call paint_panel
 call gs_end
.r:
 ret

; Size of the cells: the largest one with which the level fits beside the
; panel; board in the middle of the rest of the window.
layout:
 mov ax,[cs:vw]
 sub ax,PW+MARG
 cmp ax,60
 jge .p
 mov ax,60
.p:
 mov [cs:px],ax                  ; panel at the right
 mov bx,sizes
.try:
 mov ax,[cs:bx]                  ; size on the screen
 mov cx,ax
 mul word [cs:cols]
 mov [cs:boardw],ax
 mov ax,cx
 mul word [cs:rows]
 mov [cs:boardh],ax
 cmp word [cs:bx+8],0            ; the smallest: always
 je .take
 mov ax,[cs:px]
 sub ax,2*MARG-4                 ; 9 cells of 48 pixels in a view of 640
 cmp ax,[cs:boardw]
 jl .next
 mov ax,[cs:vh]
 sub ax,2*MARG
 cmp ax,[cs:boardh]
 jge .take
.next:
 add bx,8
 jmp .try
.take:
 mov [cs:tpx],cx
 mov ax,[cs:bx+2]
 mov [cs:ts],ax
 mov ax,[cs:bx+4]
 mov [cs:scale],ax
 mov ax,[cs:bx+6]
 mov [cs:sprtab],ax
 mov ax,[cs:px]
 sub ax,[cs:boardw]
 sar ax,1
 jns .x
 xor ax,ax
.x:
 mov [cs:bx0],ax
 mov ax,[cs:vh]
 sub ax,[cs:boardh]
 sar ax,1
 jns .y
 xor ax,ax
.y:
 mov [cs:by0],ax
 mov ax,[cs:vh]                  ; panel height
 sub ax,2*MARG
 cmp ax,PH
 jle .h
 mov ax,PH
.h:
 mov [cs:ph],ax
 mov ax,[cs:vh]
 sub ax,[cs:ph]
 sar ax,1
 jns .py
 xor ax,ax
.py:
 mov [cs:py],ax
 mov byte [cs:laid],1
 ret

paint_all:
 mov [cs:gstate],di
 mov al,[cs:c_bg]
 call set_area
 xor ax,ax
 xor bx,bx
 mov cx,[cs:vw]
 mov dx,[cs:vh]
 call fill_rect
 xor ax,ax                       ; AX = row, BX = column
.row:
 xor bx,bx
.col:
 mov dx,ax
 add dx,bx
 cmp byte [cs:mode],M_WIPE       ; not there yet
 jne .do
 cmp dx,[cs:wipe]
 jg .next
.do:
 push ax
 push bx
 call cell_index
 cmp byte [cs:grid+bx],0
 je .empty
 call draw_cell
.empty:
 pop bx
 pop ax
.next:
 inc bx
 cmp bx,[cs:cols]
 jb .col
 inc ax
 cmp ax,[cs:rows]
 jb .row
 cmp byte [cs:mode],M_STEP
 je .moving
 cmp byte [cs:mode],M_WON
 jne .panel
 cmp word [cs:wint],0
 je .panel
.moving:
 call draw_region
.panel:
 jmp paint_panel

; Cell BX alone
draw_cell:
 push word [cs:rcell]
 push word [cs:rcw]
 push word [cs:rch]
 mov [cs:rcell],bx
 mov word [cs:rcw],1
 mov word [cs:rch],1
 mov byte [cs:single],1
 call compose
 mov byte [cs:single],0
 pop word [cs:rch]
 pop word [cs:rcw]
 pop word [cs:rcell]
 ret

draw_worker:
 mov byte [cs:stale],0
 mov bx,[cs:ppos]
 jmp draw_cell

draw_region:
; Puts the region together and draws it: cells first, then the crate that is
; being pushed, then the worker.
compose:
 push es
 mov es,[cs:gseg]
 cld
 mov ax,[cs:rcw]
 mul word [cs:ts]
 mov [cs:cw],ax                  ; width of the picture
 mov ax,[cs:rch]
 mul word [cs:ts]
 mov [cs:chh],ax                 ; height
 mov ax,[cs:rcell]
 mov [cs:tcell],ax
 mov word [cs:ty],0
.row:
 mov word [cs:tx],0
 push word [cs:tcell]
.col:
 call put_cell
 inc word [cs:tcell]
 mov ax,[cs:ts]
 add ax,[cs:tx]
 mov [cs:tx],ax
 cmp ax,[cs:cw]
 jb .col
 pop word [cs:tcell]
 add word [cs:tcell],STRIDE
 mov ax,[cs:ts]
 add ax,[cs:ty]
 mov [cs:ty],ax
 cmp ax,[cs:chh]
 jb .row
 ; crate on its way
 xor ax,ax
 mov [cs:offs],ax
 cmp byte [cs:single],0          ; one cell alone: she is only drawn when
 je .region                      ; nothing moves
 cmp byte [cs:mode],M_IDLE
 je .worker
 jmp .blit
.region:
 cmp byte [cs:mode],M_STEP
 jne .worker
 mov al,[cs:phase]
 mul word [cs:ts]
 mov bl,[cs:nframes]
 xor bh,bh
 div bx
 mov [cs:offs],ax
 cmp byte [cs:pushing],0
 je .worker
 mov bx,[cs:pnext]
 mov al,[cs:phase]               ; it looks like on the nearer cell
 shl al,1
 cmp al,[cs:nframes]
 jb .near
 mov bx,[cs:cnext]
.near:
 mov ah,SP_CRATE
 test byte [cs:grid+bx],1
 jz .plain
 mov ah,SP_CRATEON
.plain:
 push ax
 mov bx,[cs:pnext]
 call moving_pos
 pop ax
 mov al,ah
 call put_sprite
.worker:
 mov bx,[cs:ppos]
 call cell_in_region
 jc .blit
 cmp byte [cs:mode],M_WIPE
 je .blit                        ; put_cell has drawn her already
 mov bx,[cs:ppos]
 call moving_pos
 cmp byte [cs:mode],M_WON
 jne .w2
 sub dx,[cs:jump]
.w2:
 push dx
 push cx
 call worker_sprite              ; AL, mirror flag
 pop cx
 pop dx
 call put_sprite
 mov byte [cs:mirror],0
.blit:
 call pack
 pop es
 ; position on the screen
 mov ax,[cs:rcell]
 call cell_pos                   ; AX = column, BX = row
 mul word [cs:tpx]
 add ax,[cs:bx0]
 push ax
 mov ax,bx
 mul word [cs:tpx]
 add ax,[cs:by0]
 mov bx,ax
 pop ax
; AX, BX = place: draws the bitmap at O_BMP
draw_bmp:
 mov di,[cs:gstate]
 push ds
 push di
 mov ds,[cs:gseg]
 mov si,O_BMP
 xor dx,dx
 xor cx,cx
 KCALL 326                       ; GrDrawBitmap
 pop di
 pop ds
 ret

; AX = cell -> AX = column, BX = row
cell_pos:
 mov bl,STRIDE
 div bl
 mov bl,al
 xor bh,bh
 dec bx
 mov al,ah
 xor ah,ah
 dec ax
 ret

; CF = 1 when cell BX is not in the region. Keeps BX.
cell_in_region:
 mov ax,[cs:rcell]
 mov cx,[cs:rch]
.row:
 mov dx,bx
 sub dx,ax
 cmp dx,[cs:rcw]
 jb .in
 add ax,STRIDE
 loop .row
 stc
 ret
.in:
 clc
 ret

; BX = cell where a movement starts -> CX, DX = place in the picture, moved
; by offs in the direction of the step
moving_pos:
 mov ax,bx
 call cell_pos
 mov cx,ax
 mov dx,bx
 mov ax,[cs:rcell]
 push dx
 call cell_pos
 pop dx
 sub cx,ax
 sub dx,bx
 push dx
 mov ax,cx
 imul word [cs:ts]
 mov cx,ax
 pop ax
 imul word [cs:ts]
 mov dx,ax
 mov ax,[cs:offs]
 mov bl,[cs:pdir]
 or bl,bl
 jnz .d
 sub dx,ax
 ret
.d:
 dec bl
 jnz .l
 add dx,ax
 ret
.l:
 dec bl
 jnz .r
 sub cx,ax
 ret
.r:
 add cx,ax
 ret

; -> AL = picture of the worker; mirror = 1 for left
worker_sprite:
 mov byte [cs:mirror],0
 cmp byte [cs:mode],M_WON
 jne .n
 mov al,SP_WIN
 ret
.n:
 mov bl,[cs:pdir]
 xor bh,bh
 cmp bl,D_LEFT
 jne .m
 mov byte [cs:mirror],1
.m:
 cmp byte [cs:mode],M_STEP
 je .step
 cmp byte [cs:stale],0           ; just pushed: keep the arms stretched, the
 je .rest                        ; next push may follow at once
 cmp byte [cs:pushpose],0
 je .stand
 mov al,[cs:pushpic+bx]
 inc al
 ret
.rest:
 cmp bl,D_DOWN
 jne .stand
 cmp byte [cs:blink],0
 je .stand
 mov al,SP_BLINK
 ret
.stand:
 mov al,[cs:stand+bx]
 ret
.step:
 cmp byte [cs:pushing],0
 je .walk
 mov al,[cs:pushpic+bx]
 ; two steps of the feet per cell
 mov ah,[cs:phase]
 shl ah,1
 cmp ah,[cs:nframes]
 jb .r
 inc al
.r:
 ret
.walk:
 mov al,[cs:stand+bx]
 mov ah,[cs:phase]               ; the last frame before the end: standing
 inc ah
 cmp ah,[cs:nframes]
 jae .r
 inc al
 add al,[cs:foot]
 ret

; Picture of cell tcell at (tx, ty): ground, wall, lamp, crate, spark.
put_cell:
 mov bx,[cs:tcell]
 mov al,[cs:grid+bx]
 mov [cs:tval],al
 or al,al
 jnz .there
 ; outside: background
 xor ax,ax
 xor bx,bx
 mov cx,[cs:ts]
 mov dx,cx
 mov ah,[cs:c_bg]
 jmp put_rect
.there:
 mov si,[cs:themap]
 mov [cs:rmap],si
 cmp al,1
 jne .ground
 ; wall: its front side is seen when no wall follows below
 mov al,SP_WALLTOP
 cmp byte [cs:grid+bx+STRIDE],1
 je .wt
 mov al,SP_WALLFACE
.wt:
 mov cx,[cs:tx]
 mov dx,[cs:ty]
 call put_sprite
 mov word [cs:rmap],identity
 ; edges where the wall ends
 mov bx,[cs:tcell]
 cmp byte [cs:grid+bx-STRIDE],1
 je .e1
 mov si,[cs:themap]
 mov ah,[cs:si+C_YELLOW]
 xor al,al
 xor bx,bx
 mov cx,[cs:ts]
 call thin
 call put_rect
.e1:
 mov bx,[cs:tcell]
 cmp byte [cs:grid+bx-1],1
 je .e2
 mov ah,C_BLACK
 xor al,al
 xor bx,bx
 call thin
 mov cx,dx
 mov dx,[cs:ts]
 call put_rect
.e2:
 mov bx,[cs:tcell]
 cmp byte [cs:grid+bx+1],1
 je .e3
 call thin
 mov ax,[cs:ts]
 sub ax,dx
 xor bx,bx
 mov cx,dx
 mov dx,[cs:ts]
 mov ah,C_BLACK
 call put_rect
.e3:
 ret
.ground:
 mov ax,bx                       ; some plates are worn
 mov dl,11
 div dl
 mov al,SP_FLOOR0
 cmp ah,4
 jne .fl
 inc al
.fl:
 mov cx,[cs:tx]
 mov dx,[cs:ty]
 call put_sprite
 mov word [cs:rmap],identity
 ; shadow of a wall above and at the left
 mov bx,[cs:tcell]
 cmp byte [cs:grid+bx-STRIDE],1
 jne .s1
 xor ax,ax
 mov ah,C_DGREY
 xor bx,bx
 mov cx,[cs:ts]
 mov dx,cx
 shr dx,1
 shr dx,1
 shr dx,1
 call put_rect
.s1:
 mov bx,[cs:tcell]
 cmp byte [cs:grid+bx-1],1
 jne .s2
 xor ax,ax
 mov ah,C_DGREY
 xor bx,bx
 call thin
 mov cx,dx
 shl cx,1
 mov dx,[cs:ts]
 call put_rect
.s2:
 test byte [cs:tval],F_CRATE
 jnz .crate
 test byte [cs:tval],1
 jz .last
 mov al,SP_GOAL0
 add al,[cs:lamp]
 jmp .put
.crate:
 mov al,SP_CRATE
 test byte [cs:tval],1
 jz .put
 inc al                          ; SP_CRATEON
.put:
 mov cx,[cs:tx]
 mov dx,[cs:ty]
 call put_sprite
 cmp byte [cs:spark],0
 je .last
 mov bx,[cs:tcell]
 cmp bx,[cs:sparkcell]
 jne .last
 mov bl,[cs:spark]
 xor bh,bh
 mov al,[cs:sparkpic+bx-1]
 cmp al,0xff
 je .last
 mov cx,[cs:tx]
 mov dx,[cs:ty]
 call put_sprite
.last:
 cmp byte [cs:mode],M_WIPE       ; standing worker while a level appears
 jne .r
 mov bx,[cs:tcell]
 cmp bx,[cs:ppos]
 jne .r
 mov al,SP_DOWN0
 mov cx,[cs:tx]
 mov dx,[cs:ty]
 jmp put_sprite
.r:
 ret

; DX = thickness of an edge: 1 or 2 pixels
thin:
 mov dx,1
 cmp word [cs:ts],32
 jb .r
 inc dx
.r:
 ret

; Rectangle in the picture: AL, BX = place inside the cell, CX x DX pixels,
; AH = colour. ES = memory block.
put_rect:
 push ax
 xor ah,ah
 add ax,[cs:tx]
 mov di,ax
 mov ax,dx                       ; AX = rows
 push ax
 add bx,[cs:ty]
 mov ax,bx
 mul word [cs:cw]
 add di,ax
 pop dx
 pop ax
 mov al,ah
.row:
 push cx
 push di
 rep stosb
 pop di
 pop cx
 add di,[cs:cw]
 dec dx
 jnz .row
 ret

; Sprite AL at CX, DX of the picture (O_COMP is at offset 0). Its colours go
; through the table at rmap. ES = memory block.
put_sprite:
 xor ah,ah
 mov si,ax
 shl si,1
 add si,[cs:sprtab]
 mov si,[cs:si]
 mov ax,dx
 imul word [cs:cw]
 add ax,cx
 mov di,ax
 mov dx,[cs:ts]                  ; DX = rows left
 mov [cs:rowsleft],dx
 cmp byte [cs:mirror],0
 jne .left
.row:
 push di
 mov dx,[cs:ts]                  ; DX = pixels left in this row
.run:
 mov al,[cs:si]
 inc si
 mov cl,al
 and cx,15
 inc cx
 sub dx,cx
 mov bl,al
 shr bl,1
 shr bl,1
 shr bl,1
 shr bl,1
 cmp bl,TRANSP
 je .skip
 xor bh,bh
 add bx,[cs:rmap]
 mov al,[cs:bx]
 rep stosb
 or dx,dx
 jnz .run
 jmp .rowend
.skip:
 add di,cx
 or dx,dx
 jnz .run
.rowend:
 pop di
 add di,[cs:cw]
 dec word [cs:rowsleft]
 jnz .row
 ret
.left:                           ; mirrored: from right to left
 add di,[cs:ts]
 dec di
 std
.lrow:
 push di
 mov dx,[cs:ts]
.lrun:
 mov al,[cs:si]
 inc si
 mov cl,al
 and cx,15
 inc cx
 sub dx,cx
 mov bl,al
 shr bl,1
 shr bl,1
 shr bl,1
 shr bl,1
 cmp bl,TRANSP
 je .lskip
 xor bh,bh
 add bx,[cs:rmap]
 mov al,[cs:bx]
 rep stosb
 jmp .lnext
.lskip:
 sub di,cx
.lnext:
 or dx,dx
 jnz .lrun
 pop di
 add di,[cs:cw]
 dec word [cs:rowsleft]
 jnz .lrow
 cld
 ret

; O_COMP (cw x chh, one byte per pixel) -> 4-bit bitmap at O_BMP, enlarged by
; scale (1 or 2). ES = memory block.
pack:
 push ds
 push bp
 push es
 pop ds
 mov di,O_BMP
 mov ax,[cs:cw]
 mul word [cs:scale]
 stosw
 mov ax,[cs:chh]
 mul word [cs:scale]
 stosw
 mov ax,0x0100                   ; not compacted, BMF_4BIT
 stosw
 mov si,O_COMP
 mov dx,[cs:chh]
 mov cl,4
 cmp word [cs:scale],1
 jne .double
.row:
 mov bp,[cs:cw]
 shr bp,1
.px:
 lodsw                           ; two pixels: AL left, AH right
 shl al,cl
 or al,ah
 stosb
 dec bp
 jnz .px
 dec dx
 jnz .row
 jmp .r
.double:
 push di
 mov bp,[cs:cw]
.dpx:
 lodsb
 mov ah,al
 shl al,cl
 or al,ah
 stosb
 dec bp
 jnz .dpx
 pop bx
 push si                         ; the same row once more
 mov si,bx
 mov cx,[cs:cw]
 rep movsb
 pop si
 mov cl,4
 dec dx
 jnz .double
.r:
 pop bp
 pop ds
 ret

; ---- GEOS calls that keep DI (the GState)
draw_text:
 push ds
 push cs
 pop ds
 push di
 KCALL 330                       ; GrDrawText
 pop di
 pop ds
 ret

set_area:
 push di
 xor ah,ah
 KCALL 355                       ; GrSetAreaColor
 pop di
 ret

set_text_color:
 push di
 xor ah,ah
 KCALL 359                       ; GrSetTextColor
 pop di
 ret

set_font:
 push di
 KCALL 366                       ; GrSetFont
 pop di
 ret

fill_rect:
 push di
 KCALL 336                       ; GrFillRect
 pop di
 ret

ui_font:
 mov cx,FONT_UI
 mov dx,10
 mov ax,10
 jmp set_font

mid_font:
 mov cx,FONT_TITLE
 mov dx,14
 mov ax,14
 jmp set_font

big_font:
 mov cx,FONT_TITLE
 mov dx,18
 mov ax,18
 jmp set_font

; ---------------------------------------------------------------- panel
; Offsets from the top of the panel
%define LINEH   14                  ; distance of the lines
%define Y_TITLE 8
%define Y_LEVEL 32
%define Y_NUM   53
%define Y_MEDAL 127
%define Y_TEXT  164
%define X_TEXT  14
%define X_NUM   92

paint_panel:
 mov di,[cs:gstate]
 ; box: light grey with a light and a dark edge
 mov al,C_WHITE
 call set_area
 mov ax,[cs:px]
 mov bx,[cs:py]
 mov cx,ax
 add cx,PW
 mov dx,bx
 add dx,[cs:ph]
 call fill_rect
 mov al,C_DGREY
 call set_area
 mov ax,[cs:px]
 mov bx,[cs:py]
 mov cx,ax
 add cx,PW
 mov dx,bx
 add dx,[cs:ph]
 add ax,2
 add bx,2
 call fill_rect
 mov al,C_LGREY
 call set_area
 mov ax,[cs:px]
 mov bx,[cs:py]
 mov cx,ax
 add cx,PW-2
 mov dx,bx
 add dx,[cs:ph]
 sub dx,2
 add ax,2
 add bx,2
 call fill_rect
 mov al,1                        ; dark blue
 call set_text_color
 call big_font
 mov ax,X_TEXT
 mov bx,Y_TITLE
 mov si,title
 mov cx,title_end-title
 call ptext
 mov al,C_BLACK
 call set_text_color
 call mid_font
 call buf_reset
 mov si,s_level
 mov cx,s_level_end-s_level
 call buf_str
 mov ax,[cs:level]
 call buf_num
 mov si,s_of
 mov cx,s_of_end-s_of
 call buf_str
 mov ax,NLEVELS
 call buf_num
 mov ax,X_TEXT
 mov bx,Y_LEVEL
 call ptext_buf
 ; names of the numbers
 call ui_font
 mov bx,Y_NUM
 mov si,labels
 mov ax,X_TEXT
 call lines
 mov byte [cs:hadpush],1
 call numbers
 mov ax,X_NUM                    ; optimum and record change only here
 mov bx,Y_NUM+3*LINEH
 mov dl,[cs:par]
 call pnum
 mov bx,[cs:level]
 mov dl,[cs:best+bx-1]
 mov ax,X_NUM
 mov bx,Y_NUM+4*LINEH
 call pnum
 ; stars: of the record, or appearing one after the other when solved
 mov byte [cs:mstar],0
.medal:
 mov al,SP_MEDAL0
 cmp byte [cs:mode],M_WON
 je .now
 push ax
 mov bx,[cs:level]
 mov al,[cs:best+bx-1]
 xor ah,ah
 call rate
 mov dl,al
 pop ax
 jmp .cmp
.now:
 push ax
 mov ax,[cs:wint]
 mov bl,12
 div bl
 mov dl,al
 pop ax
 cmp dl,[cs:stars]
 jbe .cmp
 mov dl,[cs:stars]
.cmp:
 cmp [cs:mstar],dl
 jae .grey
 inc al
.grey:
 mov cl,[cs:mstar]
 call draw_medal
 inc byte [cs:mstar]
 cmp byte [cs:mstar],3
 jb .medal
 ; text
 mov di,[cs:gstate]
 mov si,hints
 cmp byte [cs:mode],M_WON
 je .won
 cmp byte [cs:demo],0
 je .text
 mov si,t_demo
 jmp .text
.won:
 mov si,t_demoend
 cmp byte [cs:demo],0
 jne .big
 mov si,t_last
 cmp word [cs:level],NLEVELS
 je .big
 mov si,t_won
 cmp byte [cs:stars],3
 jne .big
 mov si,t_best
.big:
 push si
 mov al,4                        ; dark red
 call set_text_color
 call mid_font
 pop si
 xor cx,cx
 mov cl,[cs:si]
 inc si
 push si
 push cx
 mov ax,X_TEXT
 mov bx,Y_TEXT
 call ptext
 pop cx
 pop si
 add si,cx
 push si
 mov al,C_BLACK
 call set_text_color
 call ui_font
 pop si
 mov bx,Y_TEXT+21
 mov ax,X_TEXT
 jmp lines
.text:
 mov bx,Y_TEXT
 mov ax,X_TEXT

; AX, BX = place in the panel, SI = lines (length, text; 0 = end). Lines that
; do not fit into the panel are left out.
lines:
 mov [cs:lnx],ax
 mov [cs:lny],bx
.l:
 xor cx,cx
 mov cl,[cs:si]
 jcxz .r
 inc si
 mov bx,[cs:lny]
 mov ax,bx
 add ax,LINEH-1
 cmp ax,[cs:ph]
 jg .r
 mov ax,[cs:lnx]
 push si
 push cx
 call ptext
 pop cx
 pop si
 add si,cx
 add word [cs:lny],LINEH
 jmp .l
.r:
 ret

; AX, BX = place in the panel, SI/CX = text
ptext_buf:
 mov si,buf
 mov cx,[cs:blen]
ptext:
 add ax,[cs:px]
 add bx,[cs:py]
 jmp draw_text

; DL = number (0 = dash) at AX, BX in the panel
pnum:
 push ax
 push bx
 call buf_reset
 mov al,dl
 xor ah,ah
 or ax,ax
 jz .dash
 call buf_num
 jmp .out
.dash:
 mov byte [cs:buf],'-'
 inc word [cs:blen]
.out:
 pop bx
 pop ax
 jmp ptext_buf

; Moves; pushes and lamps only when a crate has moved. Called after each step.
panel_numbers:
 mov di,[cs:gstate]
 mov al,C_BLACK
 call set_text_color
 call ui_font
numbers:
 call buf_reset
 mov ax,[cs:moves]
 call buf_num
 mov bx,Y_NUM
 call num_field
 cmp byte [cs:hadpush],0
 je .r
 mov byte [cs:hadpush],0
 call buf_reset
 mov ax,[cs:pushes]
 call buf_num
 mov bx,Y_NUM+LINEH
 call num_field
 call buf_reset
 mov ax,[cs:ongoal]
 call buf_num
 mov si,s_slash
 mov cx,3
 call buf_str
 mov ax,[cs:ncrates]
 call buf_num
 mov bx,Y_NUM+2*LINEH
 call num_field
.r:
 ret

; the text in buf on a cleared field at X_NUM, BX
num_field:
 push bx
 mov al,C_LGREY
 call set_area
 pop bx
 push bx
 mov ax,[cs:px]
 add ax,X_NUM
 add bx,[cs:py]
 mov cx,ax
 add cx,60
 mov dx,bx
 add dx,LINEH-1
 call fill_rect
 pop bx
 mov ax,X_NUM
 jmp ptext_buf

; Star CL (0..2) of the panel, AL = SP_MEDAL0 or SP_MEDAL1
draw_medal:
 push es
 mov es,[cs:gseg]
 cld
 push word [cs:ts]
 push word [cs:scale]
 push word [cs:sprtab]
 push cx
 push ax
 mov ax,32
 mov [cs:ts],ax
 mov [cs:cw],ax
 mov [cs:chh],ax
 mov word [cs:scale],1
 mov word [cs:sprtab],sprtab32
 xor di,di
 mov ax,C_LGREY*0x101
 mov cx,32*32/2
 rep stosw
 pop ax
 xor cx,cx
 xor dx,dx
 mov byte [cs:mirror],0
 call put_sprite
 call pack
 pop cx
 pop word [cs:sprtab]
 pop word [cs:scale]
 pop word [cs:ts]
 pop es
 mov al,40
 mul cl
 add ax,[cs:px]
 add ax,X_TEXT
 mov bx,[cs:py]
 add bx,Y_MEDAL
 jmp draw_bmp

; ---- text buffer helpers
buf_reset:
 mov word [cs:blen],0
 ret

buf_str:
 jcxz .done
 mov al,[cs:si]
 mov bx,[cs:blen]
 mov [cs:buf+bx],al
 inc word [cs:blen]
 inc si
 dec cx
 jmp buf_str
.done:
 ret

buf_num:
 xor cx,cx
 mov bx,10
.div:
 xor dx,dx
 div bx
 push dx
 inc cx
 or ax,ax
 jnz .div
.out:
 pop ax
 add al,'0'
 mov bx,[cs:blen]
 mov [cs:buf+bx],al
 inc word [cs:blen]
 loop .out
 ret

; ---------------------------------------------------------------- progress
; STATE\SOKOBAN.SAV: 'S','B', highest unlocked level, current level, then
; the fewest pushes for every level (0 = not solved yet).
goto_state:
 mov ax,0
 KCALL 76
 mov bx,0
 mov dx,statedir
 KCALL 51                        ; FileSetCurrentPath
 ret

load_progress:
 push ds
 push cs
 pop ds
 mov word [savebuf],0
 call goto_state
 mov al,0xc0
 mov dx,savename
 KCALL 52                        ; FileOpen
 jc .out
 push ax
 mov bx,ax
 mov al,0
 mov cx,SAVELEN
 mov dx,savebuf
 KCALL 58                        ; FileRead
 pop bx
 mov ax,0
 KCALL 54                        ; FileClose
 cmp word [savebuf],'SB'
 jne .out
 mov ax,[savebuf+2]
 cmp ax,1
 jb .out
 cmp ax,NLEVELS
 ja .out
 mov [maxlevel],ax
 mov bx,[savebuf+4]
 cmp bx,1
 jb .out
 cmp bx,ax
 ja .out
 mov [level],bx
 mov cx,NLEVELS
 xor bx,bx
.b:
 mov al,[savebuf+6+bx]
 mov [best+bx],al
 inc bx
 loop .b
.out:
 pop ds
 ret

save_progress:
 push ds
 push cs
 pop ds
 call goto_state
 mov word [savebuf],'SB'
 mov ax,[maxlevel]
 mov [savebuf+2],ax
 mov ax,[level]
 mov [savebuf+4],ax
 mov cx,NLEVELS
 xor bx,bx
.b:
 mov al,[best+bx]
 mov [savebuf+6+bx],al
 inc bx
 loop .b
 mov ah,1
 mov al,0xc1
 mov cx,0
 mov dx,savename
 KCALL 53                        ; FileCreate
 jc .out
 push ax
 mov bx,ax
 mov cx,SAVELEN
 mov ax,0
 mov dx,savebuf
 KCALL 59                        ; FileWrite
 pop bx
 mov ax,0
 KCALL 54                        ; FileClose
.out:
 pop ds
 ret

; ---------------------------------------------------------------- data
%macro LINE 1+
 db %%e-%%s
%%s: db %1
%%e:
%endmacro

title: db 'Sokoban'
title_end:
s_level: db 'Level '
s_level_end:
s_slash: db ' / '
%ifdef LANG_EN
s_of: db ' of '
s_of_end:
labels:
 LINE 'Moves:'
 LINE 'Pushes:'
 LINE 'On lamps:'
 LINE 'Optimal:'
 LINE 'Your best:'
 db 0
hints:
 LINE 'Push every crate'
 LINE 'onto a lamp!'
 LINE 'Arrow keys: walk, push'
 LINE 'Click: walk there'
 LINE 'U: undo'
 LINE 'R: restart'
 LINE 'N / P: next / previous'
 db 0
t_demo:
 LINE 'This is how it works ...'
 LINE ' '
 LINE 'Any arrow key or a'
 LINE 'click: play yourself'
 db 0
t_demoend:
 LINE 'Solution'
 LINE 'Now it is your turn!'
 LINE 'Click or Space: restart'
 db 0
t_won:
 LINE 'Well done!'
 LINE 'Click or Space:'
 LINE 'next level'
 LINE 'R: try again'
 db 0
t_best:
 LINE 'Perfect!'
 LINE 'It cannot be done with'
 LINE 'fewer pushes.'
 LINE 'Click or Space:'
 LINE 'next level'
 db 0
t_last:
 LINE 'Fantastic!'
 LINE 'You solved the last'
 LINE 'level.'
 LINE 'Click or Space: again'
 db 0
savename: db 'SOKOBAEN.SAV',0
%else
s_of: db ' von '
s_of_end:
labels:
 LINE 'Schritte:'
 LINE 'Sch',0x9F,'be:'
 LINE 'Am Ziel:'
 LINE 'Optimal:'
 LINE 'Rekord:'
 db 0
hints:
 LINE 'Schiebe jede Kiste'
 LINE 'auf eine Lampe!'
 LINE 'Pfeile: gehen, schieben'
 LINE 'Klick: dorthin gehen'
 LINE 'U: Zug zur',0x9F,'ck'
 LINE 'R: neu starten'
 LINE 'N / P: Level vor / zur',0x9F,'ck'
 db 0
t_demo:
 LINE 'So geht es ...'
 LINE ' '
 LINE 'Pfeiltaste oder Klick:'
 LINE 'selbst spielen'
 db 0
t_demoend:
 LINE 'L',0x9A,'sung'
 LINE 'Jetzt bist du dran!'
 LINE 'Klick oder Leertaste:'
 LINE 'neu starten'
 db 0
t_won:
 LINE 'Geschafft!'
 LINE 'Klick oder Leertaste:'
 LINE 'n',0x8A,'chstes Level'
 LINE 'R: noch einmal'
 db 0
t_best:
 LINE 'Perfekt!'
 LINE 'Mit weniger Sch',0x9F,'ben'
 LINE 'geht es nicht.'
 LINE 'Klick oder Leertaste:'
 LINE 'n',0x8A,'chstes Level'
 db 0
t_last:
 LINE 'Gro',0xA7,'artig!'
 LINE 'Du hast das letzte'
 LINE 'Level geschafft.'
 LINE 'Klick: noch einmal'
 db 0
savename: db 'SOKOBAN.SAV',0
%endif
statedir: db 'STATE',0

delta:   dw -STRIDE, STRIDE, -1, 1
; cell sizes: on the screen, sprite, scale, sprite table; largest first
sizes:
 dw 96,48,2,sprtab48
 dw 64,32,2,sprtab32
 dw 48,48,1,sprtab48
 dw 32,32,1,sprtab32
 dw 24,24,1,sprtab24
 dw 0
stand:   db SP_UP0, SP_DOWN0, SP_SIDE0, SP_SIDE0
pushpic: db SP_PUP1, SP_PDOWN1, SP_PSIDE1, SP_PSIDE1
jumps:   db 0,3,5,7,8,8,7,5,3,0,0,0,0,0          ; 1/24 of a cell
lampseq: db 0,1,2,1
sparkpic: db 0xff, SP_STAR0, SP_STAR1, SP_STAR2, SP_STAR1, SP_STAR0
identity: db 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
; themes (18 bytes each): background, (unused), colours of ground and walls
themes:
 db 1,0, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15      ; bricks
 db 8,0, 0,1,2,3,1,5,3,7,8,9,10,11,9,13,15,15       ; ice
 db 6,0, 0,1,2,3,8,5,2,7,8,9,10,11,7,13,10,15       ; hedge on stones
 db 0,0, 0,1,2,3,3,5,1,7,8,9,10,11,11,13,9,15       ; night

%include "levels.inc"
%include "sprites.inc"

level:    dw 1
maxlevel: dw AHEAD
inited:   db 0
laid:     db 0
running:  db 0                    ; the tick loop is alive
mode:     db M_WIPE
demo:     db 0                    ; the solution is being shown
par:      db 0
pdir:     db D_DOWN
phase:    db 0
nframes:  db 0
pushing:  db 0
foot:     db 0
single:   db 0
pushpose: db 0
stale:    db 0                    ; the worker has to be drawn standing
blink:    db 0
mirror:   db 0
lamp:     db 0
lampph:   db 0
spark:    db 0
stars:    db 0
mstar:    db 0
hadpush:  db 0
waswon:   db 0
bypath:   db 0
heldon:   db 0
held:     db 0
tval:     db 0
c_bg:     db 1
cols:     dw 0
rows:     dw 0
ncrates:  dw 1
ongoal:   dw 0
moves:    dw 0
pushes:   dw 0
ppos:     dw 0                    ; cell of the worker
pnext:    dw 0                    ; ... after the step
cnext:    dw 0                    ; cell of the crate after the step
stepd:    dw 0
usp:      dw 0
idle:     dw 0
wipe:     dw 0
wint:     dw 0
jump:     dw 0
clock:    dw 0
biost:    dw 0
pause:    dw 3
heldt:    dw 0
heldlast: dw 0
lampt:    dw 0
sparkt:   dw 0
sparkcell: dw 0
solptr:   dw 0
demopos:  dw 0
qlen:     dw 0
qpos:     dw 0
seed:     dw 1
gseg:     dw 0
ghan:     dw 0
vw:       dw 0
vh:       dw 0
px:       dw 0
py:       dw 0
ph:       dw 0
bx0:      dw 0
by0:      dw 0
boardw:   dw 0
boardh:   dw 0
tpx:      dw 24
ts:       dw 24
scale:    dw 1
sprtab:   dw sprtab24
themap:   dw identity
rmap:     dw identity
rcell:    dw 0
rcw:      dw 1
rch:      dw 1
cw:       dw 24
chh:      dw 24
tcell:    dw 0
tx:       dw 0
ty:       dw 0
offs:     dw 0
rowsleft: dw 0
lnx:      dw 0
lny:      dw 0
gstate:   dw 0
sv_ods:   dw 0
sv_osi:   dw 0
blen:     dw 0
buf:      times 48 db 0
best:     times NLEVELS db 0
savebuf:  times SAVELEN db 0
grid:     times NCELL db 0
way:      times NCELL db 0
bfs:      times NCELL db 0
queue:    times NCELL+8 db 0
%include "berkwidth.inc"
%include "logo.inc"
G1_FINISH
