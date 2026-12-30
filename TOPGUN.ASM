;============================================================================
;                              T O P   G U N
;                       ALIEN INVASION  -  8086 ASSEMBLY
;----------------------------------------------------------------------------
;  Group 2, Section 7
;  Assembler : emu8086 (MASM style)  ->  COM program
;  Graphics  : VGA mode 13h, 320 x 200, 256 colours   (INT 10h, A000h)
;  Input     : own INT 09h handler (many keys at once) + INT 16h fallback
;  Sound     : PC speaker through the 8253 timer (ports 42h, 43h, 61h)
;
;  KEYS   arrows / WASD fly, SPACE gun, Z laser, X bomb, 1 2 3 abilities,
;         P pause, M sound, Esc menu
;  DEMO   F1-F4 go to level 1-4, F5 all abilities, F6 drop an orb,
;         F7 finish group / boss bar, F8 no damage, F9 blind, F10 slowpoke
;
;  HOW ONE FRAME IS MADE (this is what keeps the animation flicker-free)
;    1. begin_frame : wipe last frame's objects from the hidden back buffer
;    2. draw_...    : draw all objects into the back buffer. Every draw also
;                     writes down its rectangle ("dirty rectangle")
;    3. end_frame   : wait for the vertical retrace, then copy ONLY the dirty
;                     rectangles to video memory A000h
;
;  MEMORY (64 KB each)
;    CS          code + data + stack
;    CS + 1000h  back buffer
;    CS + 2000h  background picture of the level (stars, nebula, planet)
;    CS + 3000h  unpacked sprites (normal, frozen, cursed)
;
;  POSITIONS are kept in 1/16 pixel, so slow objects still move smoothly.
;============================================================================
org 100h
    jmp     start

;---------------------------------------------------------------- constants
MAX_EN   equ 16                 ; 8 enemies  x 2 (word index)
MAX_EB   equ 96                 ; 48 enemy bullets x 2
MAX_PB   equ 56                 ; 28 player bullets x 2
MAX_EX   equ 24                 ; 12 explosions x 2
MAX_PT   equ 64                 ; 32 particles x 2
MAX_OR   equ 6                  ; 3 orbs x 2
MAX_POP  equ 8                  ; 4 floating texts x 2
MAX_ST   equ 48                 ; 24 moving stars x 2
RL_SIZE  equ 800                ; 400 dirty rectangles per list x 2
PANEL    equ 176                ; panel colour (dark navy)
T_BOSS1  equ 10
T_FINAL  equ 13
LASER_CD equ 210                ; 3 seconds at 70 frames per second
BOMB_CD  equ 490                ; 7 seconds
FIRE_CD  equ 9
; sprite numbers (x 2, used as word index)
N_CH     equ 62
S_PLAYER equ 0
S_FLAME5 equ 2
S_FLAME8 equ 4
S_EN1_0  equ 6
S_EN1_1  equ 8
S_EN2_0  equ 10
S_EN2_1  equ 12
S_EN3_0  equ 14
S_EN3_1  equ 16
S_EN4_0  equ 18
S_EN4_1  equ 20
S_EN5_0  equ 22
S_EN5_1  equ 24
S_EN6_0  equ 26
S_EN6_1  equ 28
S_EN7_0  equ 30
S_EN7_1  equ 32
S_EN8_0  equ 34
S_EN8_1  equ 36
S_EN9_0  equ 38
S_EN9_1  equ 40
S_BOSS1  equ 42
S_BOSS2  equ 44
S_BOSS3  equ 46
S_BOSS4  equ 48
S_EXS0   equ 50
S_EXS1   equ 52
S_EXS2   equ 54
S_EXS3   equ 56
S_EXB0   equ 58
S_EXB1   equ 60
S_EXB2   equ 62
S_EXB3   equ 64
S_ORB0   equ 66
S_ORB1   equ 68
S_ORB2   equ 70
S_EB1    equ 72
S_EB2    equ 74
S_EB3    equ 76
S_EB4    equ 78
S_PB1    equ 80
S_PB2    equ 82
S_BOMB   equ 84
S_ICON0  equ 86
S_ICON1  equ 88
S_ICON2  equ 90
S_BUBBLE equ 92
S_WINGS  equ 94
N_SPR    equ 48
;
SRC_GUN   equ 1                 ; who did the damage
SRC_LASER equ 2
SRC_BOMB  equ 3
SRC_CHAIN equ 4
SRC_BLOOD equ 5

;============================================================================
;  PROGRAM START
;============================================================================
start:
    cld
    mov     ax, cs
    mov     ds, ax
    mov     es, ax
    mov     word ptr lite, 0
    cmp     ax, 0700h           ; emu8086 always loads a COM file at 0700h
    jne     st_segs
    mov     word ptr lite, 1             ; -> use the light settings (slow emulator)
st_segs:
    add     ax, 1000h
    mov     seg_back, ax
    mov     dst_seg, ax
    add     ax, 1000h
    mov     seg_bg, ax
    add     ax, 1000h
    mov     seg_spr, ax
    mov     ah, 0               ; random seed from the clock
    int     1Ah
    or      dx, 1
    mov     seed, dx
    mov     ah, 9
    mov     dx, offset m_load
    int     21h
    call    init_tables
    call    make_rows
    call    unpack_sprites
    mov     ax, 0013h           ; VGA 320x200x256
    int     10h
    call    pal_read
    call    hi_load
    call    key_install

main_menu:
    call    title_screen        ; returns AX = 0 play, 1 exit
    cmp     ax, 1
    je      quit_all
    call    new_game
play_level:
    call    level_begin
play_loop:
    call    game_tick
    cmp     word ptr g_state, 0
    je      play_loop
    cmp     word ptr g_state, 1          ; next level
    je      play_level
    cmp     word ptr g_state, 2          ; back to menu
    je      to_menu
    cmp     word ptr g_state, 3          ; game over
    je      do_over
    call    victory_screen
    jmp     to_menu
do_over:
    call    gameover_screen     ; AX = 1 retry this level
    cmp     ax, 1
    jne     to_menu
    mov     word ptr score, 0
    mov     word ptr p_hp, 5
    jmp     play_level
to_menu:
    call    hi_update
    jmp     main_menu

quit_all:
    call    snd_off
    call    fade_out
    call    key_remove
    mov     ax, 0003h           ; back to text mode
    int     10h
    mov     ah, 9
    mov     dx, offset m_bye
    int     21h
    mov     ax, 4C00h
    int     21h

;============================================================================
;  START-UP HELPERS
;============================================================================
make_rows proc                  ; row_tab[y] = y * 320
    mov     si, 0
    mov     ax, 0
mr_1:
    mov     row_tab[si], ax
    add     ax, 320
    add     si, 2
    cmp     si, 400
    jb      mr_1
    ret
make_rows endp

; Text art -> sprite segment. Pass 1 = all sprites in normal colours.
; Pass 2 and 3 = enemies again in "ice" and "curse" colours.
unpack_sprites proc
    mov     es, seg_spr
    mov     di, 0
    mov     si, offset art
    mov     word ptr un_tab, offset ch_norm
    mov     bp, 0
us_1:
    cmp     bp, S_EN1_0         ; remember where the enemies start
    jne     us_2
    mov     un_art, si
us_2:
    mov     spr_o[bp], di
    call    unpack_one
    add     bp, 2
    cmp     bp, S_WINGS
    jbe     us_1
    mov     ax, di              ; distance normal -> ice version
    mov     bx, S_EN1_0
    sub     ax, spr_o[bx]
    mov     ofs_ice, ax
    mov     word ptr un_tab, offset ch_ice
    call    unpack_enemies
    mov     ax, di
    mov     bx, S_EN1_0
    sub     ax, spr_o[bx]
    mov     ofs_curse, ax
    mov     word ptr un_tab, offset ch_curse
    call    unpack_enemies
    ret
unpack_sprites endp

unpack_enemies proc
    mov     si, un_art
    mov     bp, S_EN1_0
ue_1:
    call    unpack_one
    add     bp, 2
    cmp     bp, S_BOSS4
    jbe     ue_1
    ret
unpack_enemies endp

; one sprite: BP = id, SI = text art, ES:DI = destination
unpack_one proc
    mov     cx, spr_h[bp]
uo_row:
    push    cx
    mov     cx, spr_w[bp]
    push    cx
    mov     bx, di
    add     bx, cx
    dec     bx                  ; BX = mirrored pixel (right side)
    shr     cx, 1
uo_px:
    lodsb
    call    char_color
    mov     es:[di], al
    mov     es:[bx], al
    inc     di
    dec     bx
    loop    uo_px
    pop     cx
    shr     cx, 1
    add     di, cx              ; skip the mirrored half
    pop     cx
    loop    uo_row
    ret
unpack_one endp

char_color proc                 ; AL = art character -> AL = VGA colour
    cmp     al, 46              ; '.'
    je      cc_0
    push    bx
    cmp     al, 58              ; digits 0..9 -> 0..9
    jb      cc_dig
    cmp     al, 91              ; A..Z -> 10..35
    jb      cc_up
    sub     al, 61              ; a..z -> 36..61
    jmp     cc_get
cc_up:
    sub     al, 55
    jmp     cc_get
cc_dig:
    sub     al, 48
cc_get:
    mov     bx, un_tab
    xlatb
    pop     bx
    ret
cc_0:
    mov     al, 0
    ret
char_color endp

;============================================================================
;  KEYBOARD
;============================================================================
key_install proc
    mov     ax, 3509h           ; save old INT 9
    int     21h
    mov     old9_o, bx
    mov     old9_s, es
    mov     dx, offset key_isr
    mov     ax, 2509h
    int     21h
    ret
key_install endp

key_remove proc
    push    ds
    mov     dx, old9_o
    mov     ax, old9_s
    mov     ds, ax
    mov     ax, 2509h
    int     21h
    pop     ds
    ret
key_remove endp

; Hardware keyboard interrupt: keeps a table of the keys that are down,
; so moving + shooting + laser at the same time works.
key_isr:
    push    ax
    push    bx
    push    ds
    mov     ax, cs
    mov     ds, ax
    in      al, 60h
    mov     bl, al
    mov     bh, 0
    and     bl, 7Fh
    test    al, 80h
    jnz     ki_up
    cmp     byte ptr key_dn[bx], 0
    jne     ki_end              ; auto-repeat: ignore
    mov     byte ptr key_dn[bx], 1
    mov     al, bl
    mov     bx, ev_head         ; put the new key in the event queue
    mov     ev_buf[bx], al
    inc     bx
    and     bx, 15
    mov     ev_head, bx
    jmp     ki_end
ki_up:
    mov     byte ptr key_dn[bx], 0
ki_end:
    mov     al, 20h             ; end of interrupt
    out     20h, al
    pop     ds
    pop     bx
    pop     ax
    iret

; next key press: AL = scan code, 0 = none
get_key proc
    mov     bx, ev_tail
    cmp     bx, ev_head
    je      gk_bios
    mov     al, ev_buf[bx]
    inc     bx
    and     bx, 15
    mov     ev_tail, bx
    mov     ah, 0
    ret
gk_bios:                        ; emulators without INT 9 end up here
    mov     ah, 1
    int     16h
    jz      gk_none
    mov     ah, 0
    int     16h
    mov     al, ah
    mov     ah, 0
    call    legacy_key
    ret
gk_none:
    mov     ax, 0
    ret
get_key endp

; INT 16h mode: an arrow keeps moving the jet until another key is pressed
legacy_key proc
    push    ax
    push    bx
    mov     word ptr legacy, 1
    mov     byte ptr key_dn[4Bh], 0
    mov     byte ptr key_dn[4Dh], 0
    mov     byte ptr key_dn[48h], 0
    mov     byte ptr key_dn[50h], 0
    mov     byte ptr key_dn[1Eh], 0
    mov     byte ptr key_dn[20h], 0
    mov     byte ptr key_dn[11h], 0
    mov     byte ptr key_dn[1Fh], 0
    mov     bx, ax
    and     bx, 7Fh
    mov     byte ptr key_dn[bx], 1
    pop     bx
    pop     ax
    ret
legacy_key endp

flush_keys proc
    push    ax
    push    bx
    mov     ax, ev_head
    mov     ev_tail, ax
fk_1:
    mov     ah, 1
    int     16h
    jz      fk_2
    mov     ah, 0
    int     16h
    jmp     fk_1
fk_2:
    pop     bx
    pop     ax
    ret
flush_keys endp

;============================================================================
;  RANDOM NUMBERS AND SINE
;============================================================================
rnd proc                        ; AX = random word, other registers kept
    push    dx
    push    cx
    mov     ax, seed
    mov     cx, 25173
    mul     cx
    add     ax, 13849
    mov     seed, ax
    xchg    al, ah              ; the high byte is the more random one
    pop     cx
    pop     dx
    ret
rnd endp

rnd_max proc                    ; AX = random 0 .. CX-1
    push    dx
    call    rnd
    mov     dx, 0
    div     cx
    mov     ax, dx
    pop     dx
    ret
rnd_max endp

; AX = AX * sin(BX) / 128      BX = angle 0..63   (|AX| <= 250)
mul_sin proc
    push    bx
    push    cx
    push    dx
    and     bx, 63
    shl     bx, 1
    imul    word ptr sintab[bx]
    mov     cl, 7
    sar     ax, cl
    pop     dx
    pop     cx
    pop     bx
    ret
mul_sin endp

mul_cos proc
    push    bx
    add     bx, 16
    call    mul_sin
    pop     bx
    ret
mul_cos endp

; Smooth sine: BX = phase 0..1023, AX = amplitude -> AX = amplitude * sin
; Interpolates between table entries, so slow swinging does not jerk.
wave proc
    push    bx
    push    cx
    push    dx
    push    si
    mov     si, ax
    mov     cx, bx
    and     cx, 15              ; fraction
    push    cx
    mov     cl, 4
    shr     bx, cl
    pop     cx
    and     bx, 63
    push    bx
    inc     bx
    and     bx, 63
    shl     bx, 1
    mov     ax, sintab[bx]
    pop     bx
    shl     bx, 1
    sub     ax, sintab[bx]
    imul    cx
    mov     cx, ax              ; (next - this) * fraction
    mov     ax, sintab[bx]
    shl     ax, 1
    shl     ax, 1
    shl     ax, 1
    shl     ax, 1
    add     ax, cx              ; -2032 .. 2032
    imul    si
    mov     cx, 5               ; DX:AX / 2048
wv_1:
    shl     ax, 1
    rcl     dx, 1
    loop    wv_1
    mov     ax, dx
    pop     si
    pop     dx
    pop     cx
    pop     bx
    ret
wave endp

; Direction from point (AX,BX) to point (aim_x,aim_y) -> CX = angle 0..63
; 0 = down, 16 = right, 32 = up, 48 = left
aim proc
    push    ax
    push    bx
    push    dx
    push    si
    push    di
    mov     si, aim_x
    sub     si, ax              ; dx
    mov     di, aim_y
    sub     di, bx              ; dy
    mov     ax, si
    cmp     ax, 0
    jge     am_1
    neg     ax
am_1:
    mov     bx, di
    cmp     bx, 0
    jge     am_2
    neg     bx
am_2:
    cmp     ax, bx
    ja      am_flat
    mov     cx, 8               ; steep: angle = 8 * |dx| / |dy|
    mul     cx
    cmp     bx, 0
    jne     am_3
    mov     bx, 1
am_3:
    div     bx
    mov     cx, ax
    jmp     am_quad
am_flat:
    xchg    ax, bx              ; flat: angle = 16 - 8 * |dy| / |dx|
    mov     cx, 8
    mul     cx
    div     bx
    mov     cx, 16
    sub     cx, ax
am_quad:
    cmp     di, 0
    jge     am_4
    neg     cx
    add     cx, 32
am_4:
    cmp     si, 0
    jge     am_5
    neg     cx
am_5:
    and     cx, 63
    pop     di
    pop     si
    pop     dx
    pop     bx
    pop     ax
    ret
aim endp

;============================================================================
;  PALETTE (VGA DAC, ports 3C7h - 3C9h)
;============================================================================
pal_read proc
    cmp     word ptr lite, 0
    jne     pr_x
    mov     dx, 3C7h
    mov     al, 0
    out     dx, al
    mov     dx, 3C9h
    mov     si, 0
pr_1:
    in      al, dx
    mov     pal_buf[si], al
    inc     si
    cmp     si, 768
    jb      pr_1
pr_x:
    ret
pal_read endp

pal_level proc                  ; AX = brightness 0..16
    cmp     word ptr lite, 0
    jne     pv_x
    mov     bx, ax
    mov     dx, 3C8h
    mov     al, 0
    out     dx, al
    mov     dx, 3C9h
    mov     si, 0
    mov     cl, 4
pv_1:
    mov     al, pal_buf[si]
    mul     bl
    shr     ax, cl
    out     dx, al
    inc     si
    cmp     si, 768
    jb      pv_1
pv_x:
    ret
pal_level endp

fade_out proc
    mov     word ptr fd, 16
fo_1:
    call    wait_vr
    mov     ax, fd
    call    pal_level
    call    snd_tick
    dec     word ptr fd
    cmp     word ptr fd, 0
    jge     fo_1
    ret
fade_out endp

fade_in proc
    mov     word ptr fd, 0
fi_1:
    call    wait_vr
    mov     ax, fd
    call    pal_level
    call    snd_tick
    inc     word ptr fd
    cmp     word ptr fd, 16
    jbe     fi_1
    ret
fade_in endp

; Colour 0 is empty space: changing it flashes the whole sky for free.
sky_color proc                  ; BL,BH,CL = red, green, blue (0..63)
    cmp     word ptr lite, 0
    jne     sk_x
    push    ax
    push    dx
    mov     dx, 3C8h
    mov     al, 0
    out     dx, al
    mov     dx, 3C9h
    mov     al, bl
    out     dx, al
    mov     al, bh
    out     dx, al
    mov     al, cl
    out     dx, al
    pop     dx
    pop     ax
sk_x:
    ret
sky_color endp

;============================================================================
;  FRAME TIMING
;============================================================================
wait_vr proc                    ; wait for the start of vertical retrace
    push    ax
    push    bx
    push    cx
    push    dx
    cmp     word ptr lite, 0
    jne     wr_x
    mov     word ptr vr_ticks, 0
    mov     bl, 0               ; first wait until we are outside retrace
    call    wait_bit
    mov     bl, 8               ; then until it starts
    call    wait_bit
wr_x:
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
wait_vr endp

wait_bit proc
    mov     dx, 3DAh
wb_0:
    mov     cx, 0
wb_1:
    in      al, dx
    and     al, 8
    cmp     al, bl
    je      wb_x
    loop    wb_1
    push    bx                  ; safety: if the retrace bit never changes
    mov     ah, 0               ; for about 1/2 second, stop using it
    int     1Ah
    pop     bx
    cmp     word ptr vr_ticks, 0
    jne     wb_2
    mov     vr_ticks, dx
wb_2:
    sub     dx, vr_ticks
    cmp     dx, 9
    mov     dx, 3DAh
    jb      wb_0
    mov     word ptr lite, 1
wb_x:
    ret
wait_bit endp

;============================================================================
;  DIRTY RECTANGLES
;============================================================================
; AX = x, BX = y, CX = width, DX = height. Must be inside the screen.
rect_add proc
    cmp     word ptr hud_mode, 0
    jne     ra_x2
    push    ax
    push    bx
    push    cx
    push    di
    add     cx, ax
    and     ax, 0FFFEh          ; even address, copy whole words
    sub     cx, ax
    inc     cx
    shr     cx, 1
    shl     bx, 1
    add     ax, row_tab[bx]
    mov     di, rl_ptr
    cmp     di, rl_end
    jae     ra_full
    mov     rc_a[di], ax
    mov     rc_w[di], cx
    mov     rc_h[di], dx
    add     word ptr rl_ptr, 2
    jmp     ra_x
ra_full:
    mov     word ptr rl_over, 1          ; list full: refresh everything next time
ra_x:
    pop     di
    pop     cx
    pop     bx
    pop     ax
ra_x2:
    ret
rect_add endp

; copy rectangles  rc_[BX .. cl_end)  from segment cl_src to cl_dst
copy_rects proc
    push    es
    mov     es, cl_dst
cr_1:
    cmp     bx, cl_end
    jae     cr_x
    push    bx
    mov     si, rc_a[bx]
    mov     di, si
    mov     dx, rc_w[bx]
    mov     ax, rc_h[bx]
    mov     bx, 160
    sub     bx, dx
    shl     bx, 1               ; bytes to the next row
    push    ds
    mov     ds, cl_src
cr_2:
    mov     cx, dx
    rep movsw
    add     si, bx
    add     di, bx
    dec     ax
    jnz     cr_2
    pop     ds
    pop     bx
    add     bx, 2
    jmp     cr_1
cr_x:
    pop     es
    ret
copy_rects endp

copy_screen proc                ; whole screen cl_src -> cl_dst
    push    es
    push    ds
    mov     es, cl_dst
    mov     ds, cl_src
    mov     si, 0
    mov     di, 0
    mov     cx, 32000
    rep movsw
    pop     ds
    pop     es
    ret
copy_screen endp

present_bg proc                 ; background -> back buffer and screen
    mov     ax, seg_bg
    mov     cl_src, ax
    mov     ax, seg_back
    mov     cl_dst, ax
    call    copy_screen
    mov     word ptr cl_dst, 0A000h
    call    copy_screen
    mov     word ptr rl_cur, 0
    mov     word ptr rl_ptr, 0
    mov     word ptr rl_end, RL_SIZE
    mov     word ptr rl_oldn, 0
    mov     word ptr rl_old, 0
    mov     word ptr rl_over, 0
    mov     word ptr hd_n, 0
    ret
present_bg endp

begin_frame proc                ; remove last frame's objects
    mov     ax, seg_back
    mov     dst_seg, ax
    mov     cl_dst, ax
    mov     ax, seg_bg
    mov     cl_src, ax
    mov     bx, rl_old
    mov     ax, rl_oldn
    mov     cl_end, ax
    call    copy_rects
    ret
begin_frame endp

end_frame proc
    inc     word ptr frame
    call    snd_tick
    call    screen_fx
    call    wait_vr
    mov     ax, seg_back
    mov     cl_src, ax
    mov     word ptr cl_dst, 0A000h
    cmp     word ptr rl_over, 0
    je      ef_1
    call    copy_screen
    mov     word ptr rl_over, 0
    jmp     ef_2
ef_1:
    mov     bx, rl_old          ; places the objects have left
    mov     ax, rl_oldn
    mov     cl_end, ax
    call    copy_rects
    mov     bx, rl_cur          ; places where they are now
    mov     ax, rl_ptr
    mov     cl_end, ax
    call    copy_rects
    call    hud_copy
ef_2:
    mov     ax, rl_cur          ; this list becomes the old list
    mov     rl_old, ax
    mov     ax, rl_ptr
    mov     rl_oldn, ax
    cmp     word ptr rl_cur, 0
    je      ef_3
    mov     word ptr rl_cur, 0
    mov     word ptr rl_ptr, 0
    mov     word ptr rl_end, RL_SIZE
    ret
ef_3:
    mov     word ptr rl_cur, RL_SIZE
    mov     word ptr rl_ptr, RL_SIZE
    mov     word ptr rl_end, 1600
    ret
end_frame endp

hud_copy proc                   ; copy the one panel strip that was redrawn
    cmp     word ptr hd_n, 0
    je      hc_x
    push    es
    push    ds
    mov     bx, hd_y
    shl     bx, 1
    mov     si, row_tab[bx]
    add     si, 242
    mov     di, si
    mov     dx, hd_n
    mov     es, cl_dst
    mov     ds, cl_src
hc_1:
    mov     cx, 39
    rep movsw
    add     si, 242
    add     di, 242
    dec     dx
    jnz     hc_1
    pop     ds
    pop     es
    mov     word ptr hd_n, 0
hc_x:
    ret
hud_copy endp

; screen shake (VGA start address) and sky flash
screen_fx proc
    cmp     word ptr lite, 0
    jne     sf_x
    cmp     word ptr shake, 0
    je      sf_flash
    dec     word ptr shake
    mov     ax, 0
    cmp     word ptr shake, 0
    je      sf_1
    call    rnd
    and     ax, 3
sf_1:
    mov     cx, 80              ; one row = 80 units of 4 pixels
    mul     cx
    mov     cx, ax
    mov     dx, 3D4h
    mov     al, 0Ch
    out     dx, al
    inc     dx
    mov     al, ch
    out     dx, al
    dec     dx
    mov     al, 0Dh
    out     dx, al
    inc     dx
    mov     al, cl
    out     dx, al
sf_flash:
    cmp     word ptr flash_t, 0
    je      sf_x
    dec     word ptr flash_t
    mov     ax, flash_t
    shl     ax, 1
    shl     ax, 1               ; fades to black
    cmp     ax, 40
    jbe     sf_2
    mov     ax, 40
sf_2:
    mov     bx, 0
    mov     cx, 0
    test    word ptr flash_c, 1
    jz      sf_3
    mov     bl, al
sf_3:
    test    word ptr flash_c, 2
    jz      sf_4
    mov     bh, al
sf_4:
    test    word ptr flash_c, 4
    jz      sf_5
    mov     cl, al
sf_5:
    call    sky_color
sf_x:
    ret
screen_fx endp

;============================================================================
;  DRAWING  (all of it goes to segment dst_seg)
;============================================================================
; AX = x, BX = y (may be partly outside), SI = sprite id
; spr_mode : 0 normal, 1 flat colour spr_col, 2 half transparent
; spr_var  : 0 normal, ofs_ice or ofs_curse for the other colour sets
draw_sprite proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    push    di
    push    bp
    push    es
    mov     dx, spr_o[si]
    add     dx, spr_var         ; DX = source
    mov     cx, spr_w[si]
    mov     di, spr_h[si]
    mov     sp_full, cx
    cmp     bx, 0
    jge     ds_1
    add     di, bx              ; cut the top
    push    ax
    push    dx
    mov     ax, bx
    neg     ax
    mul     cx
    pop     dx
    add     dx, ax
    pop     ax
    mov     bx, 0
ds_1:
    mov     bp, 200
    sub     bp, bx
    cmp     di, bp
    jle     ds_2
    mov     di, bp              ; cut the bottom
ds_2:
    cmp     di, 0
    jg      far_1
    jmp     ds_out
far_1:
    cmp     ax, 0
    jge     ds_3
    add     cx, ax              ; cut the left side
    sub     dx, ax
    mov     ax, 0
ds_3:
    mov     bp, clip_r
    sub     bp, ax
    cmp     cx, bp
    jle     ds_4
    mov     cx, bp              ; cut the right side
ds_4:
    cmp     cx, 0
    jg      far_2
    jmp     ds_out
far_2:
    push    dx
    mov     dx, di
    call    rect_add
    pop     si                  ; SI = source
    shl     bx, 1
    mov     bx, row_tab[bx]
    add     bx, ax
    mov     bp, di              ; BP = rows
    mov     di, bx              ; DI = destination
    mov     dx, sp_full
    sub     dx, cx              ; source skip
    mov     bx, 320
    sub     bx, cx              ; destination skip
    mov     ah, spr_col
    mov     es, dst_seg
    cmp     word ptr spr_mode, 1
    je      ds_flat
    cmp     word ptr spr_mode, 2
    je      ds_half
    push    ds
    mov     ds, seg_spr
ds_r1:
    push    cx
ds_p1:
    lodsb
    or      al, al
    jz      ds_s1
    mov     es:[di], al
ds_s1:
    inc     di
    loop    ds_p1
    pop     cx
    add     si, dx
    add     di, bx
    dec     bp
    jnz     ds_r1
    pop     ds
    jmp     ds_out
ds_flat:
    push    ds
    mov     ds, seg_spr
ds_r2:
    push    cx
ds_p2:
    lodsb
    or      al, al
    jz      ds_s2
    mov     es:[di], ah
ds_s2:
    inc     di
    loop    ds_p2
    pop     cx
    add     si, dx
    add     di, bx
    dec     bp
    jnz     ds_r2
    pop     ds
    jmp     ds_out
ds_half:
    push    ds
    mov     ds, seg_spr
ds_r3:
    push    cx
ds_p3:
    lodsb
    or      al, al
    jz      ds_s3
    mov     ax, di              ; checkerboard: (x xor y) and 1
    xor     ax, bp
    test    al, 1
    jz      ds_s3
    mov     al, ds:[si-1]
    mov     es:[di], al
ds_s3:
    inc     di
    loop    ds_p3
    pop     cx
    add     si, dx
    add     di, bx
    dec     bp
    jnz     ds_r3
    pop     ds
ds_out:
    pop     es
    pop     bp
    pop     di
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
draw_sprite endp

draw_center proc                ; like draw_sprite, but AX,BX = centre
    push    ax
    push    bx
    push    cx
    mov     cx, spr_w[si]
    shr     cx, 1
    sub     ax, cx
    mov     cx, spr_h[si]
    shr     cx, 1
    sub     bx, cx
    call    draw_sprite
    pop     cx
    pop     bx
    pop     ax
    ret
draw_center endp

; filled box: AX = x, BX = y, CX = width, DX = height, colour in fcol
fill_box proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    di
    push    es
    cmp     cx, 0
    jle     fb_x
    call    rect_add
    mov     es, dst_seg
    shl     bx, 1
    mov     di, row_tab[bx]
    add     di, ax
    mov     al, fcol
    mov     bx, 320
    sub     bx, cx
fb_1:
    push    cx
    rep stosb
    pop     cx
    add     di, bx
    dec     dx
    jnz     fb_1
fb_x:
    pop     es
    pop     di
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
fill_box endp

; frame (outline): same registers as fill_box
draw_frame proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    dx
    mov     dx, 1
    call    fill_box            ; top
    pop     dx
    push    bx
    add     bx, dx
    dec     bx
    push    dx
    mov     dx, 1
    call    fill_box            ; bottom
    pop     dx
    pop     bx
    push    cx
    mov     cx, 1
    call    fill_box            ; left
    pop     cx
    add     ax, cx
    dec     ax
    mov     cx, 1
    call    fill_box            ; right
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
draw_frame endp

; a 2x2 dot with clipping: AX = x, BX = y, colour in fcol
dot proc
    cmp     ax, 0
    jl      dt_x
    cmp     ax, 238
    ja      dt_x
    cmp     bx, 0
    jl      dt_x
    cmp     bx, 198
    ja      dt_x
    push    ax
    push    bx
    push    cx
    push    dx
    push    es
    mov     cx, 2
    mov     dx, 2
    call    rect_add
    shl     bx, 1
    mov     bx, row_tab[bx]
    add     bx, ax
    mov     es, dst_seg
    mov     al, fcol
    mov     ah, al
    mov     es:[bx], ax
    mov     es:[bx+320], ax
    pop     es
    pop     dx
    pop     cx
    pop     bx
    pop     ax
dt_x:
    ret
dot endp

; dotted line (AX,BX) - (CX,DX), 16 dots, colour in fcol
dot_line proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    push    di
    push    bp
    sub     cx, ax              ; dx per 16 steps
    sub     dx, bx
    mov     si, cx
    mov     di, dx
    mov     cl, 4
    shl     ax, cl
    shl     bx, cl
    mov     bp, 16
dl_1:
    push    ax
    push    bx
    sar     ax, cl
    sar     bx, cl
    call    dot
    pop     bx
    pop     ax
    add     ax, si
    add     bx, di
    dec     bp
    jnz     dl_1
    pop     bp
    pop     di
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
dot_line endp

; text: SI = string (0 at the end), AX = x, BX = y, colour in tcol
draw_text proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    push    di
    push    bp
    push    es
    call    text_len            ; CX = width in pixels
    cmp     cx, 0
    je      tx_x
    mov     dx, 7
    call    rect_add
    mov     es, dst_seg
    shl     bx, 1
    mov     di, row_tab[bx]
    add     di, ax
    mov     dl, tcol
tx_ch:
    lodsb
    cmp     al, 0
    je      tx_x
    cmp     al, 32
    je      tx_sp
    sub     al, 32
    mov     ah, 7
    mul     ah
    mov     bx, ax              ; BX = first font row
    push    di
    mov     bp, 7
tx_row:
    mov     al, font[bx]
    inc     bx
    push    di
tx_px:
    shl     al, 1
    jnc     tx_no
    mov     es:[di], dl
tx_no:
    inc     di
    cmp     al, 0
    jne     tx_px
    pop     di
    add     di, 320
    dec     bp
    jnz     tx_row
    pop     di
tx_sp:
    add     di, 6
    jmp     tx_ch
tx_x:
    pop     es
    pop     bp
    pop     di
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
draw_text endp

text_len proc                   ; SI = string -> CX = width in pixels
    push    ax
    push    si
    mov     cx, 0
tl_1:
    lodsb
    cmp     al, 0
    je      tl_2
    add     cx, 6
    jmp     tl_1
tl_2:
    pop     si
    pop     ax
    ret
text_len endp

text_mid proc                   ; text centred on AX, with shadow
    push    ax
    push    cx
    call    text_len
    shr     cx, 1
    sub     ax, cx
    call    text_shadow
    pop     cx
    pop     ax
    ret
text_mid endp

text_shadow proc
    push    cx
    mov     cl, tcol
    mov     byte ptr tcol, 16
    inc     ax
    inc     bx
    call    draw_text
    dec     ax
    dec     bx
    mov     tcol, cl
    call    draw_text
    pop     cx
    ret
text_shadow endp

; big text: SI = string, AX = x, BX = y, big_s = scale,
; big_ramp = offset of 7 colours (one per row)
big_text proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    push    di
    push    bp
    mov     big_x, ax
    mov     big_y, bx
bt_ch:
    lodsb
    cmp     al, 0
    je      bt_x
    push    si
    sub     al, 32
    mov     ah, 7
    mul     ah
    mov     si, ax
    mov     bp, 0               ; row
bt_row:
    mov     bx, big_ramp
    mov     al, ds:[bx]
    cmp     word ptr big_flat, 0
    jne     bt_f
    push    si
    mov     si, bp
    mov     al, ds:[bx+si]
    pop     si
bt_f:
    mov     fcol, al
    mov     ax, bp
    mul     word ptr big_s
    add     ax, big_y
    mov     bx, ax              ; y
    mov     ax, big_x
    mov     dl, font[si]
    mov     di, 5
bt_px:
    shl     dl, 1
    jnc     bt_no
    push    dx
    mov     cx, big_s
    mov     dx, cx
    call    fill_box
    pop     dx
bt_no:
    add     ax, big_s
    dec     di
    jnz     bt_px
    inc     si
    inc     bp
    cmp     bp, 7
    jb      bt_row
    mov     ax, big_s
    mov     cx, 6
    mul     cx
    add     big_x, ax
    pop     si
    jmp     bt_ch
bt_x:
    pop     bp
    pop     di
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
big_text endp

; AX -> decimal text in num_buf, CX = minimum number of digits
num_text proc
    push    ax
    push    bx
    push    dx
    push    di
    mov     di, offset num_end
nt_1:
    mov     dx, 0
    mov     bx, 10
    div     bx
    add     dl, 48
    dec     di
    mov     ds:[di], dl
    dec     cx
    cmp     cx, 0
    jg      nt_1
    cmp     ax, 0
    jne     nt_1
    mov     si, di              ; SI = first digit
    pop     di
    pop     dx
    pop     bx
    pop     ax
    ret
num_text endp

;============================================================================
;  BACKGROUND PICTURE  (made once per level, only by code)
;============================================================================
make_bg proc                    ; bg_no = 0..3
    push    es
    mov     es, seg_bg
    mov     di, 0
    mov     ax, 0
    mov     cx, 32000
    rep stosw
    mov     bp, 150             ; fixed stars
    cmp     word ptr lite, 0
    je      mb_1
    mov     bp, 40
mb_1:
    mov     cx, star_wd
    call    rnd_max
    mov     di, ax
    mov     cx, 200
    call    rnd_max
    shl     ax, 1
    mov     bx, ax
    add     di, row_tab[bx]
    call    rnd
    and     al, 7
    add     al, 17              ; greys 17..24
    mov     es:[di], al
    dec     bp
    jnz     mb_1
    pop     es
    cmp     word ptr lite, 0
    jne     mb_x
    mov     bx, bg_no
    shl     bx, 1
    mov     al, neb_a[bx]
    mov     neb_c, al
    mov     word ptr neb_x, 60
    mov     word ptr neb_y, 60
    call    nebula
    mov     word ptr neb_x, 176
    mov     word ptr neb_y, 140
    call    nebula
    mov     al, neb_a[bx+1]
    mov     neb_c, al
    mov     word ptr neb_x, 110
    mov     word ptr neb_y, 104
    call    nebula
    cmp     word ptr no_plan, 0
    jne     mb_x
    call    planet
mb_x:
    mov     word ptr no_plan, 0
    ret
make_bg endp

; soft cloud around (neb_x,neb_y): ordered dithering, denser in the middle
nebula proc
    push    bx
    push    es
    mov     es, seg_bg
    mov     bp, -48             ; dy
nb_y:
    mov     bx, bp
    add     bx, neb_y
    shl     bx, 1
    mov     di, row_tab[bx]
    add     di, neb_x
    sub     di, 58
    mov     ax, bp
    imul    bp
    mov     nb_dy2, ax
    mov     si, -58             ; dx
nb_x:
    mov     ax, si
    imul    si
    mov     cx, ax
    shr     cx, 1               ; wider than high
    shr     ax, 1
    shr     ax, 1
    sub     cx, ax
    shr     ax, 1
    add     cx, ax              ; 0.375 * dx^2
    add     cx, nb_dy2
    mov     ax, 2200
    sub     ax, cx
    jle     nb_next
    mov     cl, 8
    shr     ax, cl              ; density 0..8
    push    ax
    mov     bx, bp
    and     bx, 3
    shl     bx, 1
    shl     bx, 1
    mov     ax, si
    and     ax, 3
    add     bx, ax
    pop     ax
    cmp     al, bayer[bx]
    jbe     nb_next
    cmp     byte ptr es:[di], 0
    jne     nb_next
    mov     al, neb_c
    mov     es:[di], al
nb_next:
    inc     di
    inc     si
    cmp     si, 58
    jl      nb_x
    inc     bp
    cmp     bp, 48
    jl      nb_y
    pop     es
    pop     bx
    ret
nebula endp

; shaded planet with cloud bands
planet proc
    push    es
    mov     es, seg_bg
    mov     bx, bg_no
    shl     bx, 1
    mov     ax, pla_x[bx]
    mov     pl_x, ax
    mov     ax, pla_y[bx]
    mov     pl_y, ax
    mov     ax, pla_r[bx]
    mov     pl_r, ax
    mul     ax
    mov     pl_r2, ax
    mov     cl, 2
    shr     ax, cl
    mov     pl_div, ax          ; one shade = r*r/4
    mov     bp, pl_r
    neg     bp
pn_y:
    mov     bx, bp
    add     bx, pl_y
    cmp     bx, 200
    jb      far_3
    jmp     pn_ny
far_3:
    shl     bx, 1
    mov     di, row_tab[bx]
    mov     si, pl_r
    neg     si
pn_x:
    mov     bx, si
    add     bx, pl_x
    cmp     bx, clip_r
    jb      far_4
    jmp     pn_nx
far_4:
    mov     ax, si              ; inside the circle?
    imul    si
    mov     cx, ax
    mov     ax, bp
    imul    bp
    add     ax, cx
    cmp     ax, pl_r2
    jb      far_5
    jmp     pn_nx
far_5:
    push    bx
    mov     bx, pl_r            ; distance to the light spot
    shr     bx, 1
    mov     ax, si
    add     ax, bx
    imul    ax
    mov     cx, ax
    mov     ax, bp
    add     ax, bx
    imul    ax
    add     cx, ax
    mov     bx, bp              ; cloud bands
    shl     bx, 1
    shl     bx, 1
    mov     ax, si
    sar     ax, 1
    sar     ax, 1
    add     bx, ax
    mov     ax, pl_r
    call    mul_sin
    shl     ax, 1
    shl     ax, 1
    add     cx, ax
    mov     bx, bp              ; dithering between two shades
    and     bx, 3
    shl     bx, 1
    shl     bx, 1
    mov     ax, si
    and     ax, 3
    add     bx, ax
    mov     al, bayer[bx]
    mov     ah, 0
    push    cx
    mov     cx, pl_div
    shr     cx, 1
    shr     cx, 1
    shr     cx, 1
    shr     cx, 1
    mul     cx
    pop     cx
    add     ax, cx
    cmp     ax, 0
    jge     pn_1
    mov     ax, 0
pn_1:
    mov     dx, 0
    div     word ptr pl_div
    cmp     ax, 7
    jbe     pn_2
    mov     ax, 7
pn_2:
    mov     bx, bg_no
    inc     bx
    shl     bx, 1
    shl     bx, 1
    shl     bx, 1
    dec     bx
    sub     bx, ax
    mov     al, pl_ramp[bx]
    pop     bx
    mov     es:[bx+di], al
pn_nx:
    inc     si
    cmp     si, pl_r
    jg      far_6
    jmp     pn_x
far_6:
pn_ny:
    inc     bp
    cmp     bp, pl_r
    jg      far_7
    jmp     pn_y
far_7:
    pop     es
    ret
planet endp

;============================================================================
;  MOVING STARS (3 speeds = depth)
;============================================================================
stars_init proc
    mov     si, 0
si_1:
    mov     cx, star_wd
    call    rnd_max
    mov     sr_x[si], ax
    mov     cx, 3200
    call    rnd_max
    mov     sr_y[si], ax
    add     si, 2
    cmp     si, MAX_ST
    jb      si_1
    ret
stars_init endp

stars_draw proc
    push    es
    mov     es, dst_seg
    mov     si, 0
sd_1:
    mov     bx, si
    shr     bx, 1
    and     bx, 3               ; layer
    mov     al, sr_col[bx]
    mov     sd_c, al
    shl     bx, 1
    mov     ax, sr_y[si]
    add     ax, sr_spd[bx]
    cmp     ax, 3184
    jb      sd_2
    mov     cx, star_wd
    call    rnd_max
    mov     sr_x[si], ax
    mov     ax, 0
sd_2:
    mov     sr_y[si], ax
    mov     cl, 4
    shr     ax, cl
    mov     bx, ax
    mov     ax, sr_x[si]
    push    bx
    shl     bx, 1
    mov     di, row_tab[bx]
    add     di, ax
    pop     bx
    cmp     byte ptr es:[di], 0 ; stars stay behind everything
    jne     sd_3
    mov     cx, 1
    mov     dx, 1
    call    rect_add
    mov     al, sd_c
    mov     es:[di], al
sd_3:
    add     si, 2
    cmp     si, MAX_ST
    jae     sd_x
    cmp     word ptr lite, 0
    je      sd_1
    cmp     si, 16
    jb      sd_1
sd_x:
    pop     es
    ret
stars_draw endp

;============================================================================
;  SOUND: one effect or one music note at a time on the PC speaker
;============================================================================
spk_set proc                    ; AX = timer divisor, 0 = silence
    cmp     word ptr lite, 0
    jne     ss_x
    cmp     ax, spk_last
    je      ss_x
    mov     spk_last, ax
    push    ax
    push    bx
    mov     bx, ax
    cmp     bx, 0
    je      ss_off
    mov     al, 0B6h
    out     43h, al
    mov     al, bl
    out     42h, al
    mov     al, bh
    out     42h, al
    in      al, 61h
    or      al, 3
    out     61h, al
    jmp     ss_1
ss_off:
    in      al, 61h
    and     al, 0FCh
    out     61h, al
ss_1:
    pop     bx
    pop     ax
ss_x:
    ret
spk_set endp

snd_off proc
    mov     word ptr mus_ptr, 0
    mov     word ptr sfx_t, 0
    mov     ax, 0
    call    spk_set
    ret
snd_off endp

sfx proc                        ; BX = effect number x 2
    cmp     word ptr sfx_t, 0
    je      sx_1
    cmp     bx, sfx_no          ; a higher number is more important
    jb      sx_x
sx_1:
    push    ax
    mov     sfx_no, bx
    mov     ax, sfx_frq[bx]
    mov     sfx_f, ax
    mov     ax, sfx_len[bx]
    mov     sfx_t, ax
    pop     ax
sx_x:
    ret
sfx endp

music proc                      ; AX = offset of a tune
    mov     mus_ptr, ax
    mov     mus_pos, ax
    mov     word ptr mus_t, 0
    ret
music endp

snd_tick proc                   ; once per frame
    push    ax
    push    bx
    push    cx
    call    music_step
    cmp     word ptr snd_mode, 2
    je      sn_quiet
    cmp     word ptr sfx_t, 0
    je      sn_music
    dec     word ptr sfx_t
    mov     bx, sfx_no
    mov     ax, sfx_stp[bx]
    cmp     ax, 7FFFh           ; noise (explosions)
    jne     sn_1
    call    rnd
    and     ax, 3FFFh
    add     ax, sfx_f
    jmp     sn_2
sn_1:
    add     sfx_f, ax
    mov     ax, sfx_f
sn_2:
    call    spk_set
    jmp     sn_x
sn_music:
    cmp     word ptr snd_mode, 0
    jne     sn_quiet
    mov     ax, mus_dv
    call    spk_set
    jmp     sn_x
sn_quiet:
    mov     ax, 0
    call    spk_set
sn_x:
    pop     cx
    pop     bx
    pop     ax
    ret
snd_tick endp

music_step proc
    cmp     word ptr mus_ptr, 0
    jne     ms_1
    mov     word ptr mus_dv, 0
    ret
ms_1:
    cmp     word ptr mus_t, 0
    jne     ms_play
ms_next:
    mov     bx, mus_pos
    mov     al, ds:[bx]
    cmp     al, 255             ; end of tune: start again
    jne     ms_2
    mov     ax, mus_ptr
    mov     mus_pos, ax
    jmp     ms_next
ms_2:
    mov     ah, 0
    mov     cl, ds:[bx+1]
    mov     ch, 0
    mov     mus_t, cx
    add     word ptr mus_pos, 2
    mov     bx, ax
    shl     bx, 1
    mov     ax, note_dv[bx]
    mov     mus_dv, ax
ms_play:
    dec     word ptr mus_t
    cmp     word ptr mus_t, 0            ; short gap, so repeated notes are heard
    jne     ms_x
    mov     word ptr mus_dv, 0
ms_x:
    ret
music_step endp

;============================================================================
;  HIGH SCORE FILE  (INT 21h)
;============================================================================
hi_load proc
    cmp     word ptr lite, 0
    jne     hl_x
    mov     ax, 3D00h
    mov     dx, offset hi_name
    int     21h
    jc      hl_x
    mov     bx, ax
    mov     ah, 3Fh
    mov     cx, 2
    mov     dx, offset hi_score
    int     21h
    mov     ah, 3Eh
    int     21h
hl_x:
    ret
hi_load endp

hi_update proc
    cmp     word ptr cheat, 0            ; demo keys used: does not count
    jne     hu_x
    mov     ax, score
    cmp     ax, hi_score
    jbe     hu_x
    mov     hi_score, ax
    cmp     word ptr lite, 0
    jne     hu_x
    mov     ah, 3Ch
    mov     cx, 0
    mov     dx, offset hi_name
    int     21h
    jc      hu_x
    mov     bx, ax
    mov     ah, 40h
    mov     cx, 2
    mov     dx, offset hi_score
    int     21h
    mov     ah, 3Eh
    int     21h
hu_x:
    ret
hi_update endp

;============================================================================
;  GAME START, LEVEL START
;============================================================================
new_game proc
    mov     ax, 0
    mov     score, ax
    mov     level, ax
    mov     st_shots, ax
    mov     st_hits, ax
    mov     st_kills, ax
    mov     st_sec, ax
    mov     sec_cnt, ax
    mov     buffs, ax
    mov     cheat, ax
    mov     god, ax
    mov     word ptr p_hp, 5
    mov     word ptr start_hp, 5
    ret
new_game endp

level_begin proc
    call    snd_off
    call    fade_out
    call    clear_all
    mov     ax, level
    mov     bg_no, ax
    mov     word ptr star_wd, 240
    mov     word ptr clip_r, 240
    call    make_bg
    call    panel_static
    call    stars_init
    call    present_bg
    mov     word ptr g_state, 0
    mov     word ptr wave_no, 0
    mov     word ptr lv_st, 0
    mov     word ptr lv_tm, 170
    mov     word ptr p_x, 1920           ; 120 * 16
    mov     word ptr p_y, 2720           ; 170 * 16
    mov     word ptr p_inv, 120
    cmp     word ptr p_hp, 0             ; coming back after "retry"
    jne     lb_1
    mov     word ptr p_hp, 5
lb_1:
    mov     bx, level
    shl     bx, 1
    mov     ax, lv_name1[bx]
    mov     ban_1, ax
    mov     ax, lv_name2[bx]
    mov     ban_2, ax
    mov     word ptr ban_t, 165
    mov     ax, offset tun_lvl
    cmp     word ptr level, 3
    jne     lb_2
    mov     ax, offset tun_boss
lb_2:
    call    music
    mov     word ptr hud_part, 0
    mov     bx, 0               ; draw the whole panel once
lb_3:
    call    begin_frame
    call    hud_draw
    call    end_frame
    inc     bx
    cmp     bx, 8
    jb      lb_3
    call    flush_keys
    call    fade_in
    ret
level_begin endp

; remove all objects and running effects. Abilities do NOT carry over.
clear_all proc
    push    es
    mov     ax, ds
    mov     es, ax
    mov     di, offset zero_a
    mov     cx, offset zero_z
    sub     cx, di
    shr     cx, 1
    mov     ax, 0
    rep stosw
    pop     es
    mov     word ptr combo, 1
    mov     word ptr bb_host, 0FFFFh
    mov     word ptr spr_var, 0
    mov     word ptr spr_mode, 0
    ret
clear_all endp

;============================================================================
;  ONE FRAME OF THE GAME
;============================================================================
game_tick proc
    call    begin_frame
    call    game_keys
    cmp     word ptr paused, 0
    jne     gt_draw
    call    update_player
    call    update_pbullets
    call    update_laser
    call    update_enemies
    call    update_ebullets
    call    update_orbs
    call    update_abilities
    call    update_timers
    call    update_level
gt_draw:
    cmp     word ptr lite, 0             ; slow emulator: draw every 3rd frame only
    je      gt_d1
    inc     word ptr lite_n
    cmp     word ptr lite_n, 3
    jb      gt_skip
    mov     word ptr lite_n, 0
gt_d1:
    call    draw_all
    call    end_frame
    ret
gt_skip:
    inc     word ptr frame
    ret
game_tick endp

draw_all proc
    call    stars_draw
    call    draw_orbs
    call    draw_beam
    call    draw_enemies
    call    draw_laser
    call    draw_pbullets
    call    draw_player
    call    draw_effects
    call    draw_ebullets
    call    draw_pops
    call    draw_bossbar
    call    draw_banner
    call    hud_draw
    ret
draw_all endp

;============================================================================
;  KEYS DURING THE GAME
;============================================================================
game_keys proc
gy_next:
    call    get_key
    cmp     al, 0
    jne     gy_1
    ret
gy_1:
    cmp     al, 19h             ; P = pause
    jne     gy_2
    xor     word ptr paused, 1
    mov     bx, 20
    call    sfx
    jmp     gy_next
gy_2:
    cmp     al, 01h             ; Esc = menu
    jne     gy_3
    mov     word ptr g_state, 2
    jmp     gy_next
gy_3:
    cmp     al, 32h             ; M = sound: all / effects only / off
    jne     gy_4
    inc     word ptr snd_mode
    cmp     word ptr snd_mode, 3
    jb      gy_next
    mov     word ptr snd_mode, 0
    jmp     gy_next
gy_4:
    cmp     word ptr paused, 0
    jne     gy_next
    cmp     al, 02h             ; 1, 2, 3 = abilities
    jb      gy_5
    cmp     al, 04h
    ja      gy_5
    mov     ah, 0
    sub     ax, 2
    shl     ax, 1
    mov     bx, ax
    call    use_ability
    jmp     gy_next
gy_5:
    cmp     al, 2Ch             ; Z or J = V-laser
    je      gy_z
    cmp     al, 24h
    je      gy_z
    cmp     al, 2Dh             ; X or K = bomb
    je      gy_x
    cmp     al, 25h
    je      gy_x
    call    demo_keys
    jmp     gy_next
gy_z:
    mov     word ptr want_lz, 6
    jmp     gy_next
gy_x:
    mov     word ptr want_bm, 6
    jmp     gy_next
game_keys endp

; F1..F10: jump directly to a feature (for the presentation)
demo_keys proc
    cmp     al, 3Bh
    jae     far_8
    jmp     dk_x
far_8:
    cmp     al, 44h
    jbe     far_9
    jmp     dk_x
far_9:
    mov     word ptr cheat, 1
    mov     ah, 0
    sub     ax, 3Bh
    cmp     ax, 3
    ja      dk_f5
    mov     level, ax           ; F1-F4 = go to level 1-4
    mov     word ptr g_state, 1
    mov     bx, ax
    shl     bx, 1
    mov     ax, buff_mask[bx]
    mov     buffs, ax
    ret
dk_f5:
    cmp     ax, 4               ; F5 = all three abilities
    jne     dk_f6
    mov     word ptr ab_own[0], 1
    mov     word ptr ab_own[2], 1
    mov     word ptr ab_own[4], 1
    ret
dk_f6:
    cmp     ax, 5               ; F6 = drop an orb (triangle, circle, square)
    jne     dk_f7
    mov     ax, 120
    mov     bx, 30
    mov     cx, demo_orb
    call    orb_at
    inc     word ptr demo_orb
    cmp     word ptr demo_orb, 3
    jb      dk_x
    mov     word ptr demo_orb, 0
    ret
dk_f7:
    cmp     ax, 6               ; F7 = finish this wave / boss health bar
    jne     dk_f8
    call    demo_kill
    ret
dk_f8:
    cmp     ax, 7               ; F8 = player cannot be hurt
    jne     dk_f9
    xor     word ptr god, 1
    ret
dk_f9:
    cmp     ax, 8               ; F9 = blind, F10 = slowpoke
    jne     dk_f10
    call    debuff_blind
    ret
dk_f10:
    call    debuff_slow
dk_x:
    ret
demo_keys endp

demo_kill proc
    cmp     word ptr lv_st, 4
    je      dm_boss
    cmp     word ptr lv_st, 1
    jne     dm_x
    mov     si, 0
dm_1:
    cmp     word ptr en_t[si], 0
    je      dm_2
    mov     word ptr en_dl[si], 0
    call    kill_enemy
dm_2:
    add     si, 2
    cmp     si, MAX_EN
    jb      dm_1
dm_x:
    ret
dm_boss:
    mov     word ptr bs_sh, 0
    cmp     word ptr bs_inv, 0
    jne     dm_x
    mov     word ptr en_hp[0], 1
    ret
demo_kill endp

;============================================================================
;  PLAYER
;============================================================================
update_player proc
    cmp     word ptr p_dead, 0
    je      up_1
    ret
up_1:
    cmp     word ptr ff_t, 0             ; FLASHFLASH controls the jet
    je      up_2
    ret
up_2:
    mov     dx, 32              ; speed 2 pixels per frame
    cmp     word ptr sl_t, 0
    je      up_3
    mov     dx, 13              ; SLOWPOKE
up_3:
    mov     bx, 0               ; wanted x speed
    cmp     byte ptr key_dn[4Bh], 0
    jne     up_l
    cmp     byte ptr key_dn[1Eh], 0
    je      up_4
up_l:
    sub     bx, dx
up_4:
    cmp     byte ptr key_dn[4Dh], 0
    jne     up_r
    cmp     byte ptr key_dn[20h], 0
    je      up_5
up_r:
    add     bx, dx
up_5:
    mov     cx, 0               ; wanted y speed
    cmp     byte ptr key_dn[48h], 0
    jne     up_u
    cmp     byte ptr key_dn[11h], 0
    je      up_6
up_u:
    sub     cx, dx
up_6:
    cmp     byte ptr key_dn[50h], 0
    jne     up_d
    cmp     byte ptr key_dn[1Fh], 0
    je      up_7
up_d:
    add     cx, dx
up_7:
    mov     ax, p_vx            ; soft acceleration
    call    approach
    mov     p_vx, ax
    add     p_x, ax
    mov     bx, cx
    mov     ax, p_vy
    call    approach
    mov     p_vy, ax
    add     p_y, ax
    cmp     word ptr p_x, 176            ; stay inside the lower play area
    jge     up_8
    mov     word ptr p_x, 176
up_8:
    cmp     word ptr p_x, 3648
    jle     up_9
    mov     word ptr p_x, 3648
up_9:
    cmp     word ptr p_y, 1600
    jge     up_10
    mov     word ptr p_y, 1600
up_10:
    cmp     word ptr p_y, 2960
    jle     up_11
    mov     word ptr p_y, 2960
up_11:
    mov     cl, 4
    mov     ax, p_x
    shr     ax, cl
    mov     p_px, ax
    mov     ax, p_y
    shr     ax, cl
    mov     p_py, ax
    ; --- weapon 1: straight continuous shot
    cmp     word ptr cd_fire, 0
    jne     up_12
    cmp     word ptr legacy, 0
    jne     up_fire
    cmp     byte ptr key_dn[39h], 0
    je      up_12
up_fire:
    mov     word ptr cd_fire, FIRE_CD
    inc     word ptr st_shots
    mov     word ptr pb_vx1, 0
    mov     word ptr pb_vy1, -96
    mov     word ptr pb_kind, 1
    cmp     word ptr bl_t, 0
    je      up_f1
    mov     word ptr pb_kind, 2          ; BLIND: a shot that always misses
    call    rnd
    and     ax, 63
    sub     ax, 32
    mov     pb_vx1, ax
up_f1:
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 12
    call    pb_add
    mov     bx, 2
    call    sfx
up_12:
    ; --- weapon 2: V-shaped laser
    cmp     byte ptr key_dn[2Ch], 0
    jne     up_lz
    cmp     byte ptr key_dn[24h], 0
    jne     up_lz
    cmp     word ptr want_lz, 0
    je      up_13
    dec     word ptr want_lz
up_lz:
    cmp     word ptr cd_laser, 0
    jne     up_13
    mov     word ptr want_lz, 0
    mov     word ptr cd_laser, LASER_CD
    mov     word ptr lz_t, 18
    mov     ax, bl_t
    mov     lz_miss, ax
    mov     si, 0
up_lz1:
    mov     word ptr en_lh[si], 0
    add     si, 2
    cmp     si, MAX_EN
    jb      up_lz1
    mov     bx, 10
    call    sfx
up_13:
    ; --- weapon 3: bomb
    cmp     byte ptr key_dn[2Dh], 0
    jne     up_bm
    cmp     byte ptr key_dn[25h], 0
    jne     up_bm
    cmp     word ptr want_bm, 0
    je      up_x
    dec     word ptr want_bm
up_bm:
    cmp     word ptr cd_bomb, 0
    jne     up_x
    mov     word ptr want_bm, 0
    mov     word ptr cd_bomb, BOMB_CD
    mov     word ptr pb_vx1, 0
    mov     word ptr pb_vy1, -24
    mov     word ptr pb_kind, 3
    cmp     word ptr bl_t, 0
    je      up_bm1
    mov     word ptr pb_kind, 4          ; blind bomb
up_bm1:
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 14
    call    pb_add
    mov     bx, 12
    call    sfx
up_x:
    ret
update_player endp

approach proc                   ; AX goes towards BX in steps of 7
    cmp     ax, bx
    je      ap_x
    jg      ap_dn
    add     ax, 7
    cmp     ax, bx
    jle     ap_x
    mov     ax, bx
    ret
ap_dn:
    sub     ax, 7
    cmp     ax, bx
    jge     ap_x
    mov     ax, bx
ap_x:
    ret
approach endp

; the player loses one of the 5 health bars
hurt_player proc
    cmp     word ptr p_inv, 0
    je      far_10
    jmp     hp_x
far_10:
    cmp     word ptr ff_t, 0
    je      far_11
    jmp     hp_x
far_11:
    cmp     word ptr p_dead, 0
    je      far_12
    jmp     hp_x
far_12:
    cmp     word ptr god, 0
    je      far_13
    jmp     hp_x
far_13:
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    dec     word ptr p_hp
    mov     word ptr p_inv, 110
    mov     word ptr combo, 1
    mov     word ptr combo_n, 0
    mov     word ptr shake, 14
    mov     word ptr flash_t, 10
    mov     word ptr flash_c, 1
    mov     bx, 24
    call    sfx
    mov     ax, p_px
    mov     bx, p_py
    mov     cx, 0
    call    expl_add
    mov     cx, 8
    mov     dl, 40
    call    parts_add
    call    regen_boss
    cmp     word ptr p_hp, 0
    jne     hp_1
    mov     word ptr p_dead, 130
    mov     ax, p_px
    mov     bx, p_py
    mov     cx, 1
    call    expl_add
    mov     cx, 16
    mov     dl, 43
    call    parts_add
    mov     word ptr lz_t, 0
    mov     word ptr shake, 40
    mov     bx, 26
    call    sfx
hp_1:
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
hp_x:
    ret
hurt_player endp

; final boss, 3rd bar: it heals every time the player is hit
regen_boss proc
    cmp     word ptr en_t[0], T_FINAL
    jne     rb_x
    cmp     word ptr bs_ph, 2
    jne     rb_x
    cmp     word ptr lv_st, 4
    jne     rb_x
    add     word ptr en_hp[0], 25
    mov     ax, bs_max
    cmp     en_hp[0], ax
    jle     rb_1
    mov     en_hp[0], ax
rb_1:
    mov     ax, en_px[0]
    mov     bx, en_py[0]
    mov     si, offset m_regen
    mov     dl, 48
    call    pop_add
rb_x:
    ret
regen_boss endp

debuff_blind proc
    mov     word ptr bl_t, 220
    mov     word ptr bl_max, 220
    mov     si, offset m_blind
    jmp     db_go
debuff_blind endp

debuff_slow proc
    mov     word ptr sl_t, 280
    mov     si, offset m_slow
db_go:
    push    ax
    push    bx
    push    dx
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 14
    mov     dl, 44
    call    pop_add
    mov     bx, 18
    call    sfx
    pop     dx
    pop     bx
    pop     ax
    ret
debuff_slow endp

draw_player proc
    cmp     word ptr p_dead, 0
    jne     dp_x
    test    word ptr p_inv, 4            ; blink while invulnerable
    jz      dp_0
    cmp     word ptr ff_t, 0
    je      dp_x
dp_0:
    mov     ax, p_px
    mov     bx, p_py
    add     bx, 12
    mov     si, S_FLAME5
    test    word ptr frame, 2
    jz      dp_1
    mov     si, S_FLAME8
dp_1:
    call    draw_center
    mov     bx, p_py
    mov     si, S_PLAYER
    cmp     word ptr sl_t, 0             ; slowed: the jet looks frozen in slime
    je      dp_2
    test    word ptr frame, 4
    jz      dp_2
    mov     word ptr spr_mode, 1
    mov     byte ptr spr_col, 44
dp_2:
    call    draw_center
    mov     word ptr spr_mode, 0
    cmp     word ptr ff_t, 0
    je      dp_x
    mov     si, S_BUBBLE
    call    draw_center
dp_x:
    ret
draw_player endp

;============================================================================
;  PLAYER BULLETS  1 = shot, 2 = blind shot, 3 = bomb, 4 = blind bomb
;============================================================================
pb_add proc                     ; AX = x, BX = y in pixels
    push    ax
    push    bx
    push    cx
    push    di
    mov     di, 0
pa_1:
    cmp     word ptr pb_t[di], 0
    je      pa_2
    add     di, 2
    cmp     di, MAX_PB
    jb      pa_1
    jmp     pa_x
pa_2:
    mov     cl, 4
    shl     ax, cl
    shl     bx, cl
    mov     pb_x[di], ax
    mov     pb_y[di], bx
    mov     ax, pb_vx1
    mov     pb_vx[di], ax
    mov     ax, pb_vy1
    mov     pb_vy[di], ax
    mov     ax, pb_kind
    mov     pb_t[di], ax
pa_x:
    pop     di
    pop     cx
    pop     bx
    pop     ax
    ret
pb_add endp

update_pbullets proc
    mov     di, 0
ub_1:
    cmp     word ptr pb_t[di], 0
    je      ub_next
    mov     ax, pb_vx[di]
    add     pb_x[di], ax
    mov     ax, pb_vy[di]
    add     pb_y[di], ax
    mov     cl, 4
    mov     ax, pb_x[di]
    sar     ax, cl
    mov     bx, pb_y[di]
    sar     bx, cl
    cmp     word ptr pb_t[di], 3
    jae     ub_bomb
    cmp     bx, -4
    jl      ub_del
    cmp     bx, 204
    jg      ub_del
    cmp     ax, -4
    jl      ub_del
    cmp     ax, 244
    jg      ub_del
    cmp     word ptr pb_t[di], 1
    jne     ub_next             ; blind shots pass through everything
    call    pb_collide
    jc      ub_del
    jmp     ub_next
ub_bomb:
    cmp     bx, 26              ; explodes at the top or at an enemy
    jl      ub_boom
    call    find_hit
    jc      ub_boom
    jmp     ub_next
ub_boom:
    call    bomb_explode
ub_del:
    mov     word ptr pb_t[di], 0
ub_next:
    add     di, 2
    cmp     di, MAX_PB
    jb      ub_1
    ret
update_pbullets endp

; AX,BX = point -> carry set and SI = enemy when it touches one
find_hit proc
    push    cx
    push    dx
    mov     si, 0
fh_1:
    cmp     word ptr en_t[si], 0
    je      fh_next
    cmp     word ptr en_dl[si], 0
    jne     fh_next
    cmp     word ptr en_cl[si], 0        ; cloaked wraith cannot be touched
    jne     fh_next
    mov     cx, en_px[si]
    sub     cx, ax
    jns     fh_2
    neg     cx
fh_2:
    mov     dx, en_py[si]
    sub     dx, bx
    jns     fh_3
    neg     dx
fh_3:
    push    bx
    mov     bx, en_t[si]
    shl     bx, 1
    cmp     cx, ty_hw[bx]
    jg      fh_4
    cmp     dx, ty_hh[bx]
    jg      fh_4
    pop     bx
    pop     dx
    pop     cx
    stc
    ret
fh_4:
    pop     bx
fh_next:
    add     si, 2
    cmp     si, MAX_EN
    jb      fh_1
    pop     dx
    pop     cx
    clc
    ret
find_hit endp

pb_collide proc                 ; basic shot at AX,BX -> carry = used up
    call    find_hit
    jnc     pc_no
    inc     word ptr st_hits
    push    ax
    push    bx
    mov     ax, 1
    mov     cx, SRC_GUN
    call    hit_enemy
    pop     bx
    pop     ax
    mov     cx, 2
    mov     dl, 43
    call    parts_add
    stc
    ret
pc_no:
    clc
    ret
pb_collide endp

; bomb at AX,BX: damage to everything within 48 pixels, clears bullets
bomb_explode proc
    push    di
    mov     br_x, ax
    mov     br_y, bx
    mov     word ptr br_t, 16
    mov     cx, 1
    call    expl_add
    mov     cx, 10
    mov     dl, 42
    call    parts_add
    mov     bx, 22
    call    sfx
    mov     word ptr shake, 12
    cmp     word ptr pb_t[di], 4
    jne     be_1
    mov     ax, br_x            ; blind: no damage
    mov     bx, br_y
    mov     si, offset m_miss
    mov     dl, 24
    call    pop_add
    jmp     be_x
be_1:
    mov     word ptr flash_t, 6
    mov     word ptr flash_c, 7
    mov     si, 0
be_2:
    cmp     word ptr en_t[si], 0
    je      be_next
    cmp     word ptr en_dl[si], 0
    jne     be_next
    mov     cx, 48
    cmp     word ptr en_t[si], T_BOSS1
    jb      be_3
    mov     cx, 66              ; bosses are big
be_3:
    mov     ax, en_px[si]
    sub     ax, br_x
    jns     be_4
    neg     ax
be_4:
    cmp     ax, cx
    ja      be_next
    mov     ax, en_py[si]
    sub     ax, br_y
    jns     be_5
    neg     ax
be_5:
    cmp     ax, cx
    ja      be_next
    mov     ax, 8
    mov     cx, SRC_BOMB
    call    hit_enemy
be_next:
    add     si, 2
    cmp     si, MAX_EN
    jb      be_2
    mov     di, 0               ; enemy bullets inside the blast vanish
be_6:
    cmp     word ptr eb_t[di], 0
    je      be_7
    mov     cl, 4
    mov     ax, eb_x[di]
    sar     ax, cl
    sub     ax, br_x
    add     ax, 48
    cmp     ax, 96
    ja      be_7
    mov     ax, eb_y[di]
    sar     ax, cl
    sub     ax, br_y
    add     ax, 48
    cmp     ax, 96
    ja      be_7
    mov     word ptr eb_t[di], 0
be_7:
    add     di, 2
    cmp     di, MAX_EB
    jb      be_6
be_x:
    pop     di
    ret
bomb_explode endp

draw_pbullets proc
    mov     di, 0
dq_1:
    mov     bp, pb_t[di]
    cmp     bp, 0
    je      dq_next
    mov     cl, 4
    mov     ax, pb_x[di]
    sar     ax, cl
    mov     bx, pb_y[di]
    sar     bx, cl
    mov     si, S_PB1
    cmp     bp, 1
    je      dq_2
    mov     si, S_PB2
    cmp     bp, 2
    je      dq_2
    mov     si, S_BOMB
dq_2:
    call    draw_center
    cmp     bp, 3
    jb      dq_next
    test    word ptr frame, 2            ; burning fuse
    jz      dq_next
    add     bx, 7
    mov     byte ptr fcol, 42
    call    dot
dq_next:
    add     di, 2
    cmp     di, MAX_PB
    jb      dq_1
    ret
draw_pbullets endp

;============================================================================
;  V-LASER: two beams from the nose of the jet that open like a V.
;  Everything they sweep over is hit once.
;============================================================================
update_laser proc
    cmp     word ptr lz_t, 0
    jne     ul_0
    ret
ul_0:
    dec     word ptr lz_t
    mov     ax, 18              ; slope grows from 4/64 to 38/64
    sub     ax, lz_t
    shl     ax, 1
    add     ax, 4
    mov     lz_k, ax
    cmp     word ptr lz_miss, 0
    jne     ul_x
    mov     si, 0
ul_1:
    cmp     word ptr en_t[si], 0
    je      ul_next
    cmp     word ptr en_dl[si], 0
    jne     ul_next
    cmp     word ptr en_lh[si], 0
    jne     ul_next
    mov     ax, p_py
    sub     ax, en_py[si]
    jle     ul_next
    mul     word ptr lz_k
    mov     cl, 6
    shr     ax, cl              ; AX = beam distance from the middle
    mov     cx, en_px[si]
    sub     cx, p_px
    jns     ul_2
    neg     cx
ul_2:
    sub     ax, cx
    jns     ul_3
    neg     ax
ul_3:
    mov     bx, en_t[si]
    shl     bx, 1
    mov     cx, ty_hw[bx]
    add     cx, 3
    cmp     ax, cx
    ja      ul_next
    mov     word ptr en_lh[si], 1
    mov     ax, 3
    mov     cx, SRC_LASER
    call    hit_enemy
ul_next:
    add     si, 2
    cmp     si, MAX_EN
    jb      ul_1
ul_x:
    ret
update_laser endp

draw_laser proc
    cmp     word ptr lz_t, 0
    jne     dz_0
    ret
dz_0:
    push    es
    mov     es, dst_seg
    mov     word ptr lz_acc, 0
    mov     ax, p_py
    sub     ax, 12
    mov     lz_y, ax
dz_seg:                         ; pieces of 8 rows = small rectangles
    mov     ax, lz_acc
    mov     cl, 6
    shr     ax, cl
    mov     lz_o, ax
    cmp     word ptr lz_y, 8
    jl      dz_x
    mov     bx, lz_y
    sub     bx, 7
    mov     dx, 8
    mov     cx, 10
    mov     ax, p_px            ; right rectangle
    add     ax, lz_o
    sub     ax, 2
    cmp     ax, 228
    ja      dz_r1
    call    rect_add
dz_r1:
    mov     ax, p_px            ; left rectangle
    sub     ax, lz_o
    sub     ax, 7
    jl      dz_r2
    call    rect_add
dz_r2:
    mov     bp, 8
dz_row:
    mov     ax, lz_acc
    mov     cl, 6
    shr     ax, cl
    mov     dx, ax              ; DX = offset from the middle
    mov     bx, lz_y
    shl     bx, 1
    mov     bx, row_tab[bx]
    mov     ax, p_px
    add     ax, dx
    cmp     ax, 230
    ja      dz_1
    mov     di, bx
    add     di, ax
    call    beam_row
dz_1:
    mov     ax, p_px
    sub     ax, dx
    cmp     ax, 7
    jl      dz_2
    mov     di, bx
    add     di, ax
    call    beam_row
dz_2:
    mov     ax, lz_k
    add     lz_acc, ax
    dec     word ptr lz_y
    dec     bp
    jnz     dz_row
    jmp     dz_seg
dz_x:
    pop     es
    ret
draw_laser endp

beam_row proc                   ; 5 pixels: blue, cyan, white, cyan, blue
    cmp     word ptr lz_miss, 0
    jne     bw_dim
    mov     byte ptr es:[di-2], 54
    mov     byte ptr es:[di-1], 52
    mov     byte ptr es:[di], 15
    mov     byte ptr es:[di+1], 52
    mov     byte ptr es:[di+2], 54
    ret
bw_dim:
    mov     byte ptr es:[di], 22
    ret
beam_row endp

;============================================================================
;  ENEMIES
;============================================================================
; new enemy: AX = type, CX = home x, DX = home y, DI = delay -> SI = slot
enemy_new proc
    mov     si, 0
nw_1:
    cmp     word ptr en_t[si], 0
    je      nw_2
    add     si, 2
    cmp     si, MAX_EN
    jb      nw_1
    ret
nw_2:
    mov     en_t[si], ax
    mov     en_hx[si], cx
    mov     en_px[si], cx
    mov     en_hy[si], dx
    mov     en_dl[si], di
    mov     word ptr en_py[si], -20
    mov     word ptr en_y[si], -320
    push    cx
    mov     cl, 4
    mov     bx, en_px[si]
    shl     bx, cl
    mov     en_x[si], bx
    pop     cx
    mov     bx, ax
    shl     bx, 1
    mov     ax, ty_hp[bx]
    mov     en_hp[si], ax
    mov     ax, ty_sh[bx]
    mov     en_sh[si], ax
    mov     word ptr en_st[si], 0
    mov     word ptr en_fl[si], 0
    mov     word ptr en_cl[si], 0
    mov     word ptr en_ax[si], 0
    mov     word ptr en_cd[si], 0
    mov     word ptr en_lh[si], 1
    call    rnd
    and     ax, 127
    add     ax, 60
    mov     en_fi[si], ax
    mov     ax, si              ; neighbours swing with different phases
    mov     cl, 5
    shl     ax, cl
    mov     en_ph[si], ax
    ret
enemy_new endp

update_enemies proc
    cmp     word ptr fz_t, 0             ; PERMAFROST: nobody moves or shoots
    je      ue_go
    mov     si, 0
ue_fz:
    cmp     word ptr en_fl[si], 0
    je      ue_fz1
    dec     word ptr en_fl[si]
ue_fz1:
    add     si, 2
    cmp     si, MAX_EN
    jb      ue_fz
    ret
ue_go:
    mov     si, 0
un_1:
    cmp     word ptr en_t[si], 0
    je      un_next
    cmp     word ptr en_dl[si], 0
    je      un_2
    dec     word ptr en_dl[si]
    jmp     un_next
un_2:
    cmp     word ptr en_fl[si], 0
    je      un_3
    dec     word ptr en_fl[si]
un_3:
    cmp     word ptr en_cd[si], 0
    je      un_4
    dec     word ptr en_cd[si]
un_4:
    push    si
    cmp     word ptr en_t[si], T_BOSS1
    jb      un_5
    call    boss_ai
    jmp     un_6
un_5:
    call    enemy_ai
un_6:
    pop     si
    cmp     word ptr en_t[si], 0
    je      un_next
    mov     cl, 4
    mov     ax, en_x[si]
    sar     ax, cl
    mov     en_px[si], ax
    mov     ax, en_y[si]
    sar     ax, cl
    mov     en_py[si], ax
    call    body_hit
un_next:
    add     si, 2
    cmp     si, MAX_EN
    jb      un_1
    ret
update_enemies endp

; jet and enemy collide
body_hit proc
    cmp     word ptr en_cl[si], 0
    jne     by_x
    mov     ax, p_px
    mov     bx, p_py
    sub     ax, en_px[si]
    jns     by_1
    neg     ax
by_1:
    sub     bx, en_py[si]
    jns     by_2
    neg     bx
by_2:
    mov     di, en_t[si]
    shl     di, 1
    mov     cx, ty_hw[di]
    add     cx, 2
    cmp     ax, cx
    ja      by_x
    mov     cx, ty_hh[di]
    add     cx, 2
    cmp     bx, cx
    ja      by_x
    call    hurt_player
by_x:
    ret
body_hit endp

enemy_ai proc
    add     word ptr en_ph[si], 9
    and     word ptr en_ph[si], 1023
    cmp     word ptr en_st[si], 0
    je      ai_enter
    cmp     word ptr en_st[si], 2
    jne     ai_hover
    jmp     ai_dive
    ; ---- state 0: fly in from the top, swinging into the formation
ai_enter:
    mov     ax, en_y[si]
    add     ax, 26
    mov     en_y[si], ax
    mov     cl, 4
    mov     dx, en_hy[si]
    shl     dx, cl
    sub     dx, ax              ; distance still to go
    jg      ai_e1
    mov     word ptr en_st[si], 1
    mov     dx, 0
ai_e1:
    mov     ax, dx              ; swing gets smaller near the formation
    mov     bx, en_ph[si]
    shl     bx, 1
    and     bx, 1023
    call    wave
    mov     bx, en_hx[si]
    shl     bx, cl
    add     ax, bx
    mov     en_x[si], ax
    ret
    ; ---- state 1: hold the formation, each type with its own swing
ai_hover:
    mov     di, en_t[si]
    shl     di, 1
    mov     bx, en_ph[si]
    mov     ax, ty_amp[di]
    call    wave
    mov     dx, en_hx[si]
    mov     cl, 4
    shl     dx, cl
    add     dx, ax
    mov     ax, en_x[si]        ; glide there (max 3 pixels per frame)
    mov     cx, 48
    call    glide
    mov     en_x[si], ax
    shl     bx, 1
    and     bx, 1023
    mov     ax, 90
    call    wave
    mov     dx, en_hy[si]
    mov     cl, 4
    shl     dx, cl
    add     dx, ax
    mov     ax, en_y[si]
    mov     cx, 32
    call    glide
    mov     en_y[si], ax
    call    enemy_defence
    ; ---- attack timer
    cmp     word ptr p_dead, 0
    jne     ai_x
    dec     word ptr en_fi[si]
    jg      ai_x
    mov     di, en_t[si]
    shl     di, 1
    mov     cx, 60
    call    rnd_max
    add     ax, ty_fire[di]
    cmp     word ptr diff, 0             ; rookie: slower, ace: faster
    jne     ai_f1
    mov     bx, ax
    shr     bx, 1
    add     ax, bx
ai_f1:
    cmp     word ptr diff, 2
    jne     ai_f2
    mov     bx, ax
    shr     bx, 1
    shr     bx, 1
    sub     ax, bx
ai_f2:
    mov     en_fi[si], ax
    call    enemy_attack
ai_x:
    ret
    ; ---- state 2: kamikaze dive
ai_dive:
    mov     ax, en_ax[si]       ; damaged ones are faster
    add     ax, en_y[si]
    mov     en_y[si], ax
    mov     dx, p_x
    mov     ax, en_x[si]
    mov     cx, 17
    cmp     word ptr en_t[si], 7
    jne     ai_d1
    mov     cx, 23              ; reaver follows better
ai_d1:
    call    glide
    mov     en_x[si], ax
    cmp     word ptr en_ax[si], 44
    jae     ai_d2
    test    word ptr frame, 3
    jnz     ai_d2
    inc     word ptr en_ax[si]
ai_d2:
    mov     ax, en_px[si]       ; near the player: self-destruction
    sub     ax, p_px
    add     ax, 14
    cmp     ax, 28
    ja      ai_d3
    mov     ax, en_py[si]
    sub     ax, p_py
    add     ax, 14
    cmp     ax, 28
    ja      ai_d3
    call    self_destruct
    ret
ai_d3:
    cmp     word ptr en_py[si], 190
    jl      ai_x
    call    self_destruct
    ret
enemy_ai endp

glide proc                      ; AX goes towards DX, at most CX per frame
    push    dx
    sub     dx, ax
    cmp     dx, cx
    jle     gl_1
    mov     dx, cx
gl_1:
    neg     cx
    cmp     dx, cx
    jge     gl_2
    mov     dx, cx
gl_2:
    add     ax, dx
    pop     dx
    ret
glide endp

; defence gimmicks that run all the time
enemy_defence proc
    mov     ax, en_t[si]
    cmp     ax, 5
    je      df_crab
    cmp     ax, 6
    je      df_wraith
    cmp     ax, 7
    je      df_reaver
    cmp     ax, 8
    jne     far_14
    jmp     df_sentinel
far_14:
    ret
df_crab:                        ; CRAB: closes its shell from time to time
    mov     ax, frame
    add     ax, en_ph[si]
    and     ax, 255
    mov     word ptr en_sh[si], 0
    cmp     ax, 90
    jbe     far_15
    jmp     df_x
far_15:
    mov     word ptr en_sh[si], 1
    ret
df_wraith:                      ; WRAITH: becomes invisible from time to time
    mov     ax, si
    mov     cl, 5
    shl     ax, cl
    add     ax, frame
    and     ax, 255
    mov     word ptr en_cl[si], 0
    cmp     ax, 100
    jbe     far_16
    jmp     df_x
far_16:
    mov     word ptr en_cl[si], 1
    ret
df_reaver:                      ; REAVER: jumps out of the way of shots
    cmp     word ptr en_cd[si], 0
    je      far_17
    jmp     df_x
far_17:
    mov     di, 0
df_r1:
    cmp     word ptr pb_t[di], 1
    jne     df_r2
    mov     cl, 4
    mov     ax, pb_x[di]
    sar     ax, cl
    sub     ax, en_px[si]
    add     ax, 10
    cmp     ax, 20
    ja      df_r2
    mov     bx, pb_y[di]
    sar     bx, cl
    sub     bx, en_py[si]
    cmp     bx, 45
    ja      df_r2
    mov     word ptr en_cd[si], 75
    mov     bx, 34
    cmp     ax, 10              ; go to the other side of the shot
    jb      df_r3
    neg     bx
df_r3:
    add     bx, en_hx[si]
    cmp     bx, 20
    jl      df_x
    cmp     bx, 220
    jg      df_x
    mov     en_hx[si], bx
    ret
df_r2:
    add     di, 2
    cmp     di, MAX_PB
    jb      df_r1
    ret
df_sentinel:                    ; SENTINEL: repairs itself
    mov     ax, frame
    and     ax, 63
    jnz     df_x
    cmp     word ptr en_hp[si], 12
    jge     df_x
    inc     word ptr en_hp[si]
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     cx, 2
    mov     dl, 48
    call    parts_add
df_x:
    ret
enemy_defence endp

; offence gimmicks
enemy_attack proc
    mov     ax, p_px
    mov     aim_x, ax
    mov     ax, p_py
    mov     aim_y, ax
    mov     bp, en_t[si]
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    add     bx, 7
    mov     dx, 24
    mov     word ptr eb_kind, 1
    cmp     bp, 1
    je      at_wasp
    cmp     bp, 2
    je      at_dive
    cmp     bp, 3
    je      at_slow
    cmp     bp, 4
    je      at_aim
    cmp     bp, 5
    je      at_three
    cmp     bp, 6
    je      at_blind
    cmp     bp, 7
    je      at_dive
    cmp     bp, 8
    je      at_burst
    jmp     at_warlock
at_wasp:                        ; straight down
    mov     cx, 0
    call    shoot
    ret
at_dive:                        ; start the suicide attack
    mov     word ptr en_st[si], 2
    mov     word ptr en_ax[si], 18
    mov     bx, 30
    call    sfx
    ret
at_slow:                        ; slowpoke ball
    mov     word ptr eb_kind, 3
    mov     dx, 20
    call    aim
    call    shoot
    ret
at_blind:                       ; blind ball
    mov     word ptr eb_kind, 4
    mov     dx, 22
    mov     word ptr en_cl[si], 0
    call    aim
    call    shoot
    ret
at_aim:                         ; fast aimed plasma
    mov     word ptr eb_kind, 2
    mov     dx, 32
    call    aim
    call    shoot
    ret
at_three:                       ; three shots, only when the shell is open
    cmp     word ptr en_sh[si], 0
    jne     at_later
    call    aim
    call    shoot
    add     cx, 5
    call    shoot
    sub     cx, 10
    call    shoot
    ret
at_later:
    mov     word ptr en_fi[si], 25
    ret
at_burst:                       ; burst of four quick shots
    mov     word ptr eb_kind, 2
    mov     dx, 30
    call    aim
    call    shoot
    inc     word ptr en_ax[si]
    cmp     word ptr en_ax[si], 4
    jae     at_b1
    mov     word ptr en_fi[si], 9
    ret
at_b1:
    mov     word ptr en_ax[si], 0
    ret
at_warlock:                     ; random debuff + plasma pair
    call    aim
    push    cx
    call    rnd
    and     ax, 1
    add     ax, 3
    mov     eb_kind, ax
    mov     ax, en_px[si]
    call    shoot
    mov     word ptr eb_kind, 2
    pop     cx
    add     cx, 4
    mov     dx, 28
    call    shoot
    sub     cx, 8
    call    shoot
    ret
enemy_attack endp

; kamikaze explodes: hurts the player when close
self_destruct proc
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     cx, 1
    call    expl_add
    mov     cx, 8
    mov     dl, 41
    call    parts_add
    mov     bx, 22
    call    sfx
    mov     word ptr shake, 8
    mov     ax, en_px[si]
    sub     ax, p_px
    add     ax, 20
    cmp     ax, 40
    ja      sl_1
    mov     ax, en_py[si]
    sub     ax, p_py
    add     ax, 20
    cmp     ax, 40
    ja      sl_1
    call    hurt_player
sl_1:
    cmp     word ptr en_t[si], 7         ; the reaver also throws splinters
    jne     sl_3
    mov     word ptr eb_kind, 1
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     dx, 24
    mov     cx, 0
sl_2:
    call    shoot
    add     cx, 8
    cmp     cx, 64
    jb      sl_2
sl_3:
    call    group_loss
    mov     word ptr en_t[si], 0
    ret
self_destruct endp

;----------------------------------------------------------------------------
; SI = enemy, AX = damage, CX = source (SRC_...)
hit_enemy proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    di
    push    bp
    mov     bp, cx              ; BP = source
    mov     di, en_t[si]
    cmp     di, 0
    jne     far_18
    jmp     he_x
far_18:
    cmp     word ptr en_py[si], -6       ; not yet on the screen
    jge     far_19
    jmp     he_x
far_19:
    cmp     word ptr lv_st, 5
    jne     far_20
    jmp     he_x
far_20:
    cmp     di, T_BOSS1
    jb      he_kind
    cmp     word ptr bs_inv, 0           ; boss changes its health bar
    je      far_21
    jmp     he_x
far_21:
    cmp     di, T_FINAL
    jne     far_22
    jmp     he_final
far_22:
    jmp     he_dmg
he_kind:
    cmp     word ptr en_cl[si], 0        ; cloaked
    je      far_23
    jmp     he_x
far_23:
    cmp     di, 4
    je      he_raptor
    cmp     di, 5
    je      he_crab
    cmp     di, 9
    je      he_warlock
    jmp     he_dmg
he_raptor:                      ; energy shield first
    cmp     word ptr en_sh[si], 0
    jg      far_24
    jmp     he_dmg
far_24:
    sub     en_sh[si], ax
    mov     word ptr en_fl[si], 3
    call    combo_hit
    mov     bx, 6
    call    sfx
    cmp     word ptr en_sh[si], 0
    jle     far_25
    jmp     he_x
far_25:
    mov     word ptr en_sh[si], 0
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     cx, 8
    mov     dl, 53
    call    parts_add
    jmp     he_x
he_crab:                        ; closed shell: shots bounce off,
    cmp     word ptr en_sh[si], 0        ; laser and bomb do half damage
    jne     far_26
    jmp     he_dmg
far_26:
    cmp     bp, SRC_GUN
    je      he_tink
    shr     ax, 1
    jmp     he_dmg
he_tink:
    mov     bx, 6
    call    sfx
    jmp     he_x
he_warlock:                     ; every third shot is thrown back
    cmp     bp, SRC_GUN
    je      far_27
    jmp     he_dmg
far_27:
    inc     word ptr en_sh[si]
    cmp     word ptr en_sh[si], 3
    jae     far_28
    jmp     he_dmg
far_28:
    mov     word ptr en_sh[si], 0
    mov     word ptr eb_kind, 2
    push    ax
    mov     ax, p_px
    mov     aim_x, ax
    mov     ax, p_py
    mov     aim_y, ax
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    call    aim
    mov     dx, 36
    call    shoot
    mov     cx, 4
    mov     dl, 36
    call    parts_add
    pop     ax
    mov     bx, 6
    call    sfx
    jmp     he_x
he_final:
    cmp     word ptr bs_ph, 3            ; IMMUNITY: only the basic gun works
    jne     he_f1
    cmp     bp, SRC_GUN
    je      he_dmg
    call    say_immune
    jmp     he_x
he_f1:
    cmp     word ptr bs_sh, 0            ; SHIELD
    je      he_dmg
    sub     bs_sh, ax
    mov     word ptr en_fl[si], 2
    call    combo_hit
    mov     bx, 6
    call    sfx
    cmp     word ptr bs_sh, 0
    jle     far_29
    jmp     he_x
far_29:
    mov     word ptr bs_sh, 0
    mov     word ptr shake, 12
    mov     word ptr flash_t, 8
    mov     word ptr flash_c, 6
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     cx, 16
    mov     dl, 53
    call    parts_add
    mov     si, offset m_shbrk
    mov     dl, 52
    call    pop_add
    mov     bx, 22
    call    sfx
    mov     si, 0
    jmp     he_x
he_dmg:
    ; ---- BLOODBANE: the first enemy hit is the host of the curse. All
    ;      damage to the host also goes to every other enemy on the map
    cmp     word ptr bb_t, 0
    je      he_1
    cmp     bp, SRC_CHAIN
    jae     he_1
    cmp     di, T_FINAL
    je      he_1
    call    curse_chain
he_1:
    sub     en_hp[si], ax
    mov     word ptr en_fl[si], 4
    cmp     bp, SRC_CHAIN
    jae     he_2
    call    combo_hit
he_2:
    cmp     word ptr en_hp[si], 0
    jg      he_3
    call    kill_enemy
    jmp     he_x
he_3:
    mov     bx, 4
    call    sfx
    mov     di, en_t[si]
    cmp     di, 2               ; KAMIKAZE: gets angry and faster
    jne     he_4
    add     word ptr en_ax[si], 6
    jmp     he_x
he_4:
    cmp     di, 3               ; JELLY: teleports away when hit
    jne     he_x
    cmp     word ptr en_cd[si], 0
    jne     he_x
    cmp     word ptr en_st[si], 1
    jne     he_x
    cmp     word ptr fz_t, 0
    jne     he_x
    mov     word ptr en_cd[si], 90
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    mov     cx, 6
    mov     dl, 54
    call    parts_add
    mov     cx, 180
    call    rnd_max
    add     ax, 30
    mov     en_hx[si], ax
    mov     en_px[si], ax
    mov     cl, 4
    shl     ax, cl
    mov     en_x[si], ax
    mov     ax, en_px[si]
    mov     cx, 6
    call    parts_add
he_x:
    pop     bp
    pop     di
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
hit_enemy endp

curse_chain proc                ; SI = enemy that was hit, AX = damage
    push    cx
    push    di
    mov     di, bb_host
    cmp     di, 0FFFFh
    je      ch_new
    cmp     word ptr en_t[di], 0
    jne     ch_1
ch_new:
    mov     bb_host, si         ; the first one hit carries the curse
    mov     di, si
ch_1:
    cmp     si, di
    jne     ch_x
    mov     word ptr ch_t, 10            ; show the blood lines
    mov     cx, en_px[si]
    mov     ch_x0, cx
    mov     cx, en_py[si]
    mov     ch_y0, cx
    push    si
    mov     di, si
    mov     si, 0
    mov     word ptr ch_n, 0
ch_2:
    cmp     si, di
    je      ch_3
    cmp     word ptr en_t[si], 0
    je      ch_3
    cmp     word ptr en_dl[si], 0
    jne     ch_3
    inc     word ptr ch_n
    mov     cx, SRC_CHAIN
    call    hit_enemy
ch_3:
    add     si, 2
    cmp     si, MAX_EN
    jb      ch_2
    pop     si
    cmp     word ptr ch_n, 0             ; nobody near: the curse hits twice
    jne     ch_x
    shl     ax, 1
ch_x:
    pop     di
    pop     cx
    ret
curse_chain endp

say_immune proc
    push    ax
    push    bx
    push    dx
    push    si
    cmp     word ptr imm_t, 0
    jne     iy_x
    mov     word ptr imm_t, 40
    mov     ax, en_px[0]
    mov     bx, en_py[0]
    add     bx, 14
    mov     si, offset m_immune
    mov     dl, 15
    call    pop_add
iy_x:
    pop     si
    pop     dx
    pop     bx
    pop     ax
    ret
say_immune endp

; combo: 6 hits in a row = next multiplier (x1 .. x5)
combo_hit proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    mov     word ptr combo_t, 110
    inc     word ptr combo_n
    cmp     word ptr combo_n, 6
    jb      co_x
    mov     word ptr combo_n, 0
    cmp     word ptr combo, 5
    jae     co_x
    inc     word ptr combo
    cmp     word ptr combo, 5
    jne     co_x
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 18
    mov     si, offset m_combo
    mov     dl, 44
    call    pop_add
    cmp     word ptr en_t[0], T_FINAL    ; final boss: a 5x combo gives an orb
    jne     co_x
    mov     word ptr combo, 1
    mov     cx, 160
    call    rnd_max
    add     ax, 40
    mov     bx, 70
    call    orb_random
co_x:
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
combo_hit endp

; SI = enemy that dies
kill_enemy proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    di
    mov     di, en_t[si]
    shl     di, 1
    inc     word ptr st_kills
    mov     ax, ty_score[di]
    mul     word ptr combo
    add     score, ax
    jnc     ke_1
    mov     word ptr score, 65535
ke_1:
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    cmp     word ptr en_t[si], T_FINAL
    je      ke_final
    cmp     word ptr en_t[si], T_BOSS1
    jae     ke_boss
    mov     cx, 0
    call    expl_add
    mov     cx, 7
    mov     dl, 43
    call    parts_add
    mov     bx, 16
    call    sfx
    call    group_loss
    mov     word ptr en_t[si], 0
    jmp     ke_x
ke_final:
    cmp     word ptr bs_ph, 3            ; three more health bars?
    jae     ke_boss
    call    next_phase
    jmp     ke_x
ke_boss:
    mov     word ptr en_hp[si], 0
    mov     word ptr lv_st, 5            ; long explosion, see update_level
    mov     word ptr lv_tm, 170
    call    wipe_bullets
    mov     word ptr fz_t, 0
    mov     word ptr bb_t, 0
    mov     word ptr bm_t, 0
    mov     word ptr flash_t, 12
    mov     word ptr flash_c, 7
    mov     word ptr shake, 60
    mov     di, 2               ; helpers of the boss die too
ke_2:
    cmp     word ptr en_t[di], 0
    je      ke_3
    mov     ax, en_px[di]
    mov     bx, en_py[di]
    mov     cx, 0
    call    expl_add
    mov     word ptr en_t[di], 0
ke_3:
    add     di, 2
    cmp     di, MAX_EN
    jb      ke_2
    mov     bx, 26
    call    sfx
ke_x:
    pop     di
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
kill_enemy endp

; one member of the group is gone. The last one leaves an orb.
group_loss proc
    push    ax
    push    bx
    push    cx
    cmp     word ptr lv_st, 1
    jne     go_x
    dec     word ptr wave_left
    jnz     go_x
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    cmp     bx, 120             ; keep it reachable
    jl      go_1
    mov     bx, 120
go_1:
    cmp     bx, 10
    jge     go_2
    mov     bx, 10
go_2:
    call    orb_random
go_x:
    pop     cx
    pop     bx
    pop     ax
    ret
group_loss endp

wipe_bullets proc
    push    di
    mov     di, 0
wb1_1:
    mov     word ptr eb_t[di], 0
    add     di, 2
    cmp     di, MAX_EB
    jb      wb1_1
    pop     di
    ret
wipe_bullets endp

draw_enemies proc
    mov     di, 0
dn_1:
    cmp     word ptr en_t[di], 0
    jne     far_30
    jmp     dn_next
far_30:
    cmp     word ptr en_dl[di], 0
    je      far_31
    jmp     dn_next
far_31:
    mov     bx, en_t[di]
    cmp     bx, T_BOSS1
    jae     dn_boss
    mov     si, bx              ; id = S_EN1_0 + (type-1)*4 + frame*2
    dec     si
    shl     si, 1
    shl     si, 1
    add     si, S_EN1_0
    cmp     bx, 5
    je      dn_crab
    cmp     word ptr fz_t, 0
    jne     dn_look
    mov     ax, frame
    add     ax, di
    test    ax, 8
    jz      dn_look
    add     si, 2
    jmp     dn_look
dn_crab:
    cmp     word ptr en_sh[di], 0
    je      dn_look
    add     si, 2
    jmp     dn_look
dn_boss:
    mov     si, bx
    sub     si, T_BOSS1
    shl     si, 1
    add     si, S_BOSS1
dn_look:
    mov     word ptr spr_mode, 0
    mov     word ptr spr_var, 0
    cmp     word ptr bb_t, 0             ; cursed
    je      dn_2
    mov     ax, ofs_curse
    mov     spr_var, ax
dn_2:
    cmp     word ptr fz_t, 0             ; frozen
    je      dn_3
    mov     ax, ofs_ice
    mov     spr_var, ax
dn_3:
    cmp     word ptr en_cl[di], 0        ; cloaked
    jne     dn_half
    cmp     word ptr bl_t, 0             ; blind: the pilot sees them badly
    je      dn_4
dn_half:
    mov     word ptr spr_mode, 2
dn_4:
    mov     ax, 2               ; just hit: white flash (bosses: 1 frame)
    cmp     word ptr en_t[di], T_BOSS1
    jb      dn_4a
    inc     ax
dn_4a:
    cmp     en_fl[di], ax
    jb      dn_5
    mov     word ptr spr_mode, 1
    mov     byte ptr spr_col, 15
dn_5:
    mov     ax, en_px[di]
    mov     bx, en_py[di]
    call    draw_center
    mov     word ptr spr_mode, 0
    mov     word ptr spr_var, 0
    cmp     word ptr en_t[di], 4         ; raptor's shield
    jne     dn_6
    cmp     word ptr en_sh[di], 0
    je      dn_next
    mov     si, S_BUBBLE
    call    draw_center
    jmp     dn_next
dn_6:
    cmp     word ptr en_t[di], T_FINAL
    jne     dn_next
    cmp     word ptr bs_sh, 0
    je      dn_7
    mov     byte ptr fcol, 53
    call    boss_ring
dn_7:
    cmp     word ptr bs_ph, 3
    jne     dn_next
    mov     byte ptr fcol, 44            ; golden ring = immune
    call    boss_ring
dn_next:
    add     di, 2
    cmp     di, MAX_EN
    jae     dn_x
    jmp     dn_1
dn_x:
    cmp     word ptr ch_t, 0             ; blood lines from the host to the others
    je      dn_y
    mov     di, 0
    mov     byte ptr fcol, 40
dn_c1:
    cmp     word ptr en_t[di], 0
    je      dn_c2
    cmp     word ptr en_dl[di], 0
    jne     dn_c2
    mov     ax, ch_x0
    mov     bx, ch_y0
    mov     cx, en_px[di]
    mov     dx, en_py[di]
    call    dot_line
dn_c2:
    add     di, 2
    cmp     di, MAX_EN
    jb      dn_c1
dn_y:
    ret
draw_enemies endp

boss_ring proc                  ; turning ring of 32 dots around the boss
    push    ax
    push    bx
    push    cx
    push    di
    mov     cx, 32
    mov     bx, frame
    shr     bx, 1
br_1:
    mov     ax, 40
    call    mul_sin
    push    bx
    push    ax
    mov     ax, 29
    call    mul_cos
    add     ax, en_py[0]
    mov     bx, ax
    pop     ax
    add     ax, en_px[0]
    call    dot
    pop     bx
    add     bx, 2
    loop    br_1
    pop     di
    pop     cx
    pop     bx
    pop     ax
    ret
boss_ring endp

;============================================================================
;  ENEMY BULLETS  1 = fire, 2 = plasma, 3 = slowpoke, 4 = blind
;============================================================================
; AX,BX = start, CX = angle, DX = speed (1/16 pixel), eb_kind
shoot proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    di
    mov     di, 0
so_1:
    cmp     word ptr eb_t[di], 0
    je      so_2
    add     di, 2
    cmp     di, MAX_EB
    jb      so_1
    jmp     so_x
so_2:
    push    cx
    mov     cl, 4
    shl     ax, cl
    shl     bx, cl
    pop     cx
    mov     eb_x[di], ax
    mov     eb_y[di], bx
    mov     ax, eb_kind
    mov     eb_t[di], ax
    cmp     word ptr diff, 1             ; difficulty changes bullet speed
    je      so_4
    ja      so_3
    sub     dx, 5
    jmp     so_4
so_3:
    add     dx, 5
so_4:
    mov     bx, cx
    mov     ax, dx
    call    mul_sin
    mov     eb_vx[di], ax
    mov     ax, dx
    call    mul_cos
    mov     eb_vy[di], ax
so_x:
    pop     di
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
shoot endp

update_ebullets proc
    cmp     word ptr fz_t, 0
    je      eu_0
    ret
eu_0:
    mov     di, 0
eu_1:
    cmp     word ptr eb_t[di], 0
    jne     far_32
    jmp     eu_next
far_32:
    mov     cl, 4
    mov     ax, eb_x[di]
    add     ax, eb_vx[di]
    mov     eb_x[di], ax
    sar     ax, cl
    mov     bx, eb_y[di]
    add     bx, eb_vy[di]
    mov     eb_y[di], bx
    sar     bx, cl
    cmp     ax, -5
    jl      eu_del
    cmp     ax, 245
    jg      eu_del
    cmp     bx, -8
    jl      eu_del
    cmp     bx, 205
    jg      eu_del
    sub     ax, p_px            ; small hit box, so dodging is fair
    add     ax, 5
    cmp     ax, 10
    ja      eu_next
    sub     bx, p_py
    add     bx, 6
    cmp     bx, 13
    ja      eu_next
    cmp     word ptr p_dead, 0
    jne     eu_next
    cmp     word ptr ff_t, 0
    jne     eu_next
    cmp     word ptr eb_t[di], 3
    je      eu_slow
    cmp     word ptr eb_t[di], 4
    je      eu_blind
    call    hurt_player
    jmp     eu_del
eu_slow:
    call    debuff_slow
    jmp     eu_del
eu_blind:
    call    debuff_blind
eu_del:
    mov     word ptr eb_t[di], 0
eu_next:
    add     di, 2
    cmp     di, MAX_EB
    jae     far_33
    jmp     eu_1
far_33:
    ret
update_ebullets endp

draw_ebullets proc
    mov     di, 0
eq_1:
    mov     si, eb_t[di]
    cmp     si, 0
    je      eq_next
    dec     si
    shl     si, 1
    add     si, S_EB1
    mov     cl, 4
    mov     ax, eb_x[di]
    sar     ax, cl
    mov     bx, eb_y[di]
    sar     bx, cl
    call    draw_center
eq_next:
    add     di, 2
    cmp     di, MAX_EB
    jb      eq_1
    ret
draw_ebullets endp

;============================================================================
;  ORBS  1 = triangle (cooldowns / 2), 2 = circle (health), 3 = square (ability)
;============================================================================
orb_random proc                 ; AX,BX = position
    push    cx
    push    ax
    mov     cx, 3
    call    rnd_max
    mov     cx, ax
    pop     ax
    call    orb_at
    pop     cx
    ret
orb_random endp

orb_at proc                     ; AX,BX = position, CX = kind 0..2
    push    ax
    push    bx
    push    cx
    push    di
    mov     di, 0
ob_1:
    cmp     word ptr or_t[di], 0
    je      ob_2
    add     di, 2
    cmp     di, MAX_OR
    jb      ob_1
    jmp     ob_x
ob_2:
    inc     cx
    mov     or_t[di], cx
    cmp     ax, 16              ; not too close to the walls
    jge     ob_3
    mov     ax, 16
ob_3:
    cmp     ax, 224
    jle     ob_4
    mov     ax, 224
ob_4:
    mov     cl, 4
    shl     ax, cl
    shl     bx, cl
    mov     or_x[di], ax
    mov     or_y[di], bx
ob_x:
    pop     di
    pop     cx
    pop     bx
    pop     ax
    ret
orb_at endp

update_orbs proc
    mov     di, 0
uo_1:
    cmp     word ptr or_t[di], 0
    je      uo_next
    add     word ptr or_y[di], 12        ; slow fall
    mov     cl, 4
    mov     ax, or_x[di]
    shr     ax, cl
    mov     bx, or_y[di]
    sar     bx, cl
    cmp     bx, 206
    jl      uo_2
    mov     word ptr or_t[di], 0
    jmp     uo_next
uo_2:
    cmp     word ptr p_dead, 0
    jne     uo_next
    sub     bx, p_py
    add     bx, 45
    cmp     bx, 90
    ja      uo_next
    sub     ax, p_px
    add     ax, 45
    cmp     ax, 90
    ja      uo_next
    mov     dx, p_x             ; near the jet: pulled in
    mov     ax, or_x[di]
    mov     cx, 20
    call    glide
    mov     or_x[di], ax
    mov     cl, 4
    shr     ax, cl
    sub     ax, p_px
    add     ax, 15
    cmp     ax, 30
    ja      uo_next
    sub     bx, 28
    cmp     bx, 34
    ja      uo_next
    call    orb_take
uo_next:
    add     di, 2
    cmp     di, MAX_OR
    jae     far_34
    jmp     uo_1
far_34:
    ret
update_orbs endp

orb_take proc
    push    di
    mov     cx, or_t[di]
    mov     word ptr or_t[di], 0
    add     word ptr score, 20
    mov     bx, 14
    call    sfx
    push    cx
    mov     ax, p_px
    mov     bx, p_py
    mov     cx, 8
    mov     dl, 15
    call    parts_add
    pop     cx
    cmp     cx, 1
    je      ok_tri
    cmp     cx, 2
    je      ok_circ
    ; square: one random ability that is not owned yet
    mov     cx, 3
    call    rnd_max
    shl     ax, 1
    mov     di, ax
    mov     cx, 3
ok_1:
    cmp     word ptr ab_own[di], 0
    je      ok_2
    add     di, 2
    cmp     di, 6
    jb      ok_3
    mov     di, 0
ok_3:
    loop    ok_1
    add     word ptr score, 100          ; all three owned: bonus points
    mov     si, offset m_bonus
    jmp     ok_pop
ok_2:
    mov     word ptr ab_own[di], 1
    call    ability_name
    jmp     ok_pop
ok_tri:
    mov     word ptr hs_t, 700           ; 10 seconds
    mov     si, offset m_haste
    jmp     ok_pop
ok_circ:
    mov     si, offset m_heal
    cmp     word ptr p_hp, 5
    jae     ok_full
    inc     word ptr p_hp
    jmp     ok_pop
ok_full:
    add     word ptr score, 50
    mov     si, offset m_bonus
ok_pop:
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 16
    mov     dl, 15
    call    pop_add
    pop     di
    ret
orb_take endp

ability_name proc               ; DI = 0,2,4 -> SI = name
    mov     si, offset m_frost
    cmp     di, 0
    je      an_x
    mov     si, offset m_flash
    cmp     di, 2
    je      an_x
    mov     si, offset m_bane
    cmp     word ptr level, 3
    jne     an_x
    mov     si, offset m_thirst ; changed version for the final boss
an_x:
    ret
ability_name endp

draw_orbs proc
    mov     di, 0
do_1:
    cmp     word ptr or_t[di], 0
    je      do_next
    mov     si, or_t[di]
    dec     si
    shl     si, 1
    add     si, S_ORB0
    mov     cl, 4
    mov     ax, or_x[di]
    sar     ax, cl
    mov     bx, or_y[di]
    sar     bx, cl
    call    draw_center
    push    di                  ; two sparks circle around the orb
    mov     cx, bx
    mov     dx, ax
    mov     bx, frame
    mov     byte ptr fcol, 15
    mov     ax, 11
    call    mul_sin
    mov     si, ax
    mov     ax, 11
    call    mul_cos
    mov     di, ax
    mov     ax, dx
    add     ax, si
    mov     bx, cx
    add     bx, di
    call    dot
    mov     ax, dx
    sub     ax, si
    mov     bx, cx
    sub     bx, di
    call    dot
    pop     di
do_next:
    add     di, 2
    cmp     di, MAX_OR
    jb      do_1
    ret
draw_orbs endp

;============================================================================
;  ABILITIES   BX = 0 PERMAFROST, 2 FLASHFLASH, 4 BLOODBANE / BLOODTHIRST
;============================================================================
use_ability proc
    cmp     word ptr p_dead, 0
    je      far_35
    jmp     ua_x
far_35:
    cmp     word ptr ab_own[bx], 0
    jne     far_36
    jmp     ua_x
far_36:
    cmp     word ptr level, 3            ; the last health bar is immune
    jne     ua_1
    cmp     word ptr bs_ph, 3
    jne     ua_1
    call    say_immune
    ret
ua_1:
    mov     word ptr ab_own[bx], 0       ;add one more ,1 for using ability again and again
    mov     di, bx
    call    ability_name
    push    bx
    mov     ax, p_px
    mov     bx, p_py
    sub     bx, 18
    mov     dl, 52
    call    pop_add
    mov     bx, 28
    call    sfx
    pop     bx
    cmp     bx, 2
    je      ua_flash
    ja      ua_blood
    mov     word ptr fz_t, 280           ; 4 seconds (560 for 8s) also page 6072
    mov     word ptr flash_t, 10
    mov     word ptr flash_c, 6
    ret
ua_flash:
    mov     word ptr ff_t, 105           ; 3 x 5 star points, 7 frames each
    mov     word ptr ff_c, 0
    mov     word ptr ff_i, 0
    mov     word ptr flash_t, 8
    mov     word ptr flash_c, 3
    ret
ua_blood:
    mov     word ptr bb_t, 560           ; 8 seconds, half the value for 4 sec, also in pg 6080
    mov     word ptr bb_host, 0FFFFh
    mov     word ptr flash_t, 10
    mov     word ptr flash_c, 1
ua_x:
    ret
use_ability endp

update_abilities proc
    cmp     word ptr fz_t, 0
    je      ab_1
    dec     word ptr fz_t
ab_1:
    cmp     word ptr bb_t, 0
    je      ab_3
    dec     word ptr bb_t
    cmp     word ptr level, 3
    jne     ab_3
    mov     ax, bb_t            ; BLOODTHIRST: damage every 24 frames
    mov     bl, 24
    div     bl
    cmp     ah, 0
    jne     ab_3
    cmp     word ptr en_t[0], T_FINAL
    jne     ab_3
    mov     si, 0
    mov     ax, 2         ;increase it for more damage
    mov     cx, SRC_BLOOD
    call    hit_enemy
    mov     ax, en_px[0]
    mov     bx, en_py[0]
    mov     cx, 4
    mov     dl, 40
    call    parts_add
ab_3:
    cmp     word ptr ff_t, 0
    jne     ab_4
    ret
ab_4:
    ; ---- FLASHFLASH: jump over the 5 points of a star and shoot
    dec     word ptr ff_t
    jnz     far_37
    jmp     ab_end
far_37:
    cmp     word ptr ff_c, 0
    je      ab_5
    dec     word ptr ff_c
    ret
ab_5:
    mov     word ptr ff_c, 6
    mov     bx, ff_i
    mov     ax, star_x[bx]
    mov     p_px, ax
    mov     cx, star_y[bx]
    mov     p_py, cx
    add     bx, 2
    cmp     bx, 10
    jb      ab_6
    mov     bx, 0
ab_6:
    mov     ff_i, bx
    call    near_enemy          ; -> aim_x, aim_y
    mov     bx, cx
    call    aim
    sub     cx, 2                ; 2 to 4 and 3 to 5 for 5 shots
    mov     si, 3               ; three shots per point
ab_7:
    push    ax
    push    bx
    mov     bx, cx
    mov     ax, 96
    call    mul_sin
    mov     pb_vx1, ax
    mov     ax, 96
    call    mul_cos
    mov     pb_vy1, ax
    mov     word ptr pb_kind, 1
    cmp     word ptr bl_t, 0
    je      ab_8
    mov     word ptr pb_kind, 2
ab_8:
    pop     bx
    pop     ax
    inc     word ptr st_shots
    call    pb_add
    add     cx, 2
    dec     si
    jnz     ab_7
    mov     bx, 8
    call    sfx
    ret
ab_end:                         ; back to the old place
    mov     cl, 4
    mov     ax, p_x
    shr     ax, cl
    mov     p_px, ax
    mov     ax, p_y
    shr     ax, cl
    mov     p_py, ax
    mov     word ptr p_inv, 50
    ret
update_abilities endp

; nearest enemy to (AX,CX) -> aim_x, aim_y. Without enemies: straight up
near_enemy proc
    push    ax
    push    bx
    push    cx
    push    dx
    push    si
    mov     aim_x, ax
    mov     word ptr aim_y, -500
    mov     bx, ax
    mov     word ptr ne_best, 30000
    mov     si, 0
ne_1:
    cmp     word ptr en_t[si], 0
    je      ne_next
    cmp     word ptr en_dl[si], 0
    jne     ne_next
    cmp     word ptr en_py[si], 0
    jl      ne_next
    mov     ax, en_px[si]
    sub     ax, bx
    jns     ne_2
    neg     ax
ne_2:
    mov     dx, en_py[si]
    sub     dx, cx
    jns     ne_3
    neg     dx
ne_3:
    add     ax, dx
    cmp     ax, ne_best
    jae     ne_next
    mov     ne_best, ax
    mov     ax, en_px[si]
    mov     aim_x, ax
    mov     ax, en_py[si]
    mov     aim_y, ax
ne_next:
    add     si, 2
    cmp     si, MAX_EN
    jb      ne_1
    pop     si
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
near_enemy endp

;============================================================================
;  TIMERS: cooldowns, debuffs, combo
;============================================================================
update_timers proc
    mov     cx, 1               ; HASTE: cooldowns run twice as fast
    cmp     word ptr hs_t, 0
    je      ut_1
    dec     word ptr hs_t
    mov     cx, 2
ut_1:
    cmp     word ptr cd_fire, 0
    je      ut_2
    dec     word ptr cd_fire
ut_2:
    cmp     word ptr cd_laser, 0
    je      ut_3
    dec     word ptr cd_laser
ut_3:
    cmp     word ptr cd_bomb, 0
    je      ut_4
    dec     word ptr cd_bomb
ut_4:
    loop    ut_1
    cmp     word ptr p_inv, 0
    je      ut_5
    dec     word ptr p_inv
ut_5:
    cmp     word ptr bl_t, 0
    je      ut_6
    dec     word ptr bl_t
ut_6:
    cmp     word ptr sl_t, 0
    je      ut_7
    dec     word ptr sl_t
ut_7:
    cmp     word ptr ch_t, 0
    je      ut_8
    dec     word ptr ch_t
ut_8:
    cmp     word ptr imm_t, 0
    je      ut_9
    dec     word ptr imm_t
ut_9:
    cmp     word ptr combo_t, 0
    je      ut_10
    dec     word ptr combo_t
    jnz     ut_10
    mov     word ptr combo, 1            ; no hit for 1.5 seconds
    mov     word ptr combo_n, 0
ut_10:
    inc     word ptr sec_cnt
    cmp     word ptr sec_cnt, 70
    jb      ut_x
    mov     word ptr sec_cnt, 0
    inc     word ptr st_sec
ut_x:
    ret
update_timers endp

;============================================================================
;  LEVEL SCRIPT
;  lv_st: 0 intro, 1 group fight, 2 pause, 3 boss warning, 4 boss fight,
;         5 boss explodes, 6 buff is awarded
;============================================================================
update_level proc
    cmp     word ptr p_dead, 0
    je      le_alive
    dec     word ptr p_dead
    jnz     le_x1
    mov     word ptr p_dead, 1
    mov     word ptr g_state, 3
le_x1:
    ret
le_alive:
    mov     ax, lv_st
    cmp     ax, 1
    je      le_fight
    cmp     ax, 4
    je      le_x1
    cmp     word ptr lv_tm, 0
    je      le_time
    dec     word ptr lv_tm
    cmp     ax, 5
    je      le_dying
    cmp     ax, 3
    jne     le_x1
    mov     ax, lv_tm           ; siren
    mov     bl, 34
    div     bl
    cmp     ah, 0
    jne     le_x1
    mov     bx, 32
    call    sfx
    ret
le_fight:
    cmp     word ptr wave_left, 0
    jne     le_x1
    mov     word ptr lv_st, 2
    mov     word ptr lv_tm, 130
    inc     word ptr wave_no
    ret
le_dying:                       ; many explosions on the boss
    mov     ax, lv_tm
    and     ax, 7
    jnz     le_x1
    mov     cx, 60
    call    rnd_max
    add     ax, en_px[0]
    sub     ax, 30
    push    ax
    mov     cx, 40
    call    rnd_max
    add     ax, en_py[0]
    sub     ax, 20
    mov     bx, ax
    pop     ax
    mov     cx, 1
    call    expl_add
    mov     cx, 6
    mov     dl, 43
    call    parts_add
    mov     bx, 22
    call    sfx
    ret
le_time:                        ; a timer has ended: next step
    cmp     ax, 0
    je      le_begin
    cmp     ax, 2
    je      le_next
    cmp     ax, 3
    je      le_boss
    cmp     ax, 5
    je      le_dead
    inc     word ptr level               ; 6: next level
    mov     word ptr g_state, 1
    ret
le_begin:
    cmp     word ptr level, 3
    je      le_warn
le_wave:
    call    spawn_wave
    mov     word ptr lv_st, 1
    ret
le_next:
    cmp     word ptr wave_no, 5
    jb      le_wave
le_warn:
    mov     word ptr lv_st, 3
    mov     word ptr lv_tm, 200
    mov     word ptr ban_1, offset m_warn
    mov     bx, level
    shl     bx, 1
    mov     ax, bs_name[bx]
    mov     ban_2, ax
    mov     word ptr ban_t, 190
    mov     ax, offset tun_boss
    call    music
    ret
le_boss:
    mov     word ptr lv_st, 4
    call    spawn_boss
    ret
le_dead:
    mov     ax, en_px[0]
    mov     bx, en_py[0]
    mov     cx, 16
    mov     dl, 44
    call    parts_add
    mov     word ptr en_t[0], 0
    mov     word ptr flash_t, 14
    mov     word ptr flash_c, 7
    mov     bx, 26
    call    sfx
    cmp     word ptr level, 3
    jne     le_buff
    mov     word ptr g_state, 4          ; the invasion is over
    ret
le_buff:
    mov     word ptr lv_st, 6
    mov     word ptr lv_tm, 330
    add     word ptr score, 500
    mov     word ptr ab_own[0], 0        ; abilities do not carry over
    mov     word ptr ab_own[2], 0
    mov     word ptr ab_own[4], 0
    mov     bx, level
    shl     bx, 1
    mov     ax, buff_mask[bx+2]
    mov     buffs, ax
    mov     ax, bf_name[bx]
    mov     ban_1, ax
    mov     word ptr ban_2, offset m_seal
    mov     word ptr ban_t, 310
    mov     ax, offset tun_win
    call    music
    ret
update_level endp

; groups come from wave_tab: type A, count A, type B, count B, formation
spawn_wave proc
    mov     ax, level
    mov     cx, 50              ; 5 groups x 5 words
    mul     cx
    mov     bx, ax
    mov     ax, wave_no
    mov     cx, 10
    mul     cx
    add     bx, ax
    mov     ax, wave_tab[bx]
    mov     wv_ta, ax
    mov     ax, wave_tab[bx+2]
    mov     wv_na, ax
    mov     ax, wave_tab[bx+4]
    mov     wv_tb, ax
    mov     ax, wave_tab[bx+6]
    mov     wv_nb, ax
    add     ax, wv_na
    mov     wave_left, ax
    mov     bx, wave_tab[bx+8]
    mov     cl, 4
    shl     bx, cl              ; 8 slots x 2 bytes
    mov     di, 0               ; delay
sw_1:
    mov     ax, wv_ta
    cmp     word ptr wv_na, 0
    je      sw_2
    dec     word ptr wv_na
    jmp     sw_3
sw_2:
    mov     ax, wv_tb
    cmp     word ptr wv_nb, 0
    je      sw_x
    dec     word ptr wv_nb
sw_3:
    mov     cx, form_x[bx]
    mov     dx, form_y[bx]
    push    bx
    call    enemy_new
    pop     bx
    add     bx, 2
    add     di, 14
    jmp     sw_1
sw_x:
    mov     ax, wave_no         ; "GROUP n"
    add     al, 49
    mov     m_wave[6], al
    mov     word ptr ban_1, offset m_wave
    mov     word ptr ban_2, offset m_empty
    mov     word ptr ban_t, 80
    ret
spawn_wave endp

spawn_boss proc
    mov     si, 0
sb_1:
    mov     word ptr en_t[si], 0
    add     si, 2
    cmp     si, MAX_EN
    jb      sb_1
    mov     word ptr bs_t, 0
    mov     word ptr bs_c, 0
    mov     word ptr bs_a, 0
    mov     word ptr bs_ph, 0
    mov     word ptr bs_sh, 0
    mov     word ptr bm_t, 0
    mov     word ptr bs_inv, 90
    mov     ax, level
    add     ax, T_BOSS1
    mov     cx, 120
    mov     dx, 46
    mov     di, 0
    call    enemy_new           ; always slot 0
    mov     ax, en_hp[0]
    mov     bs_max, ax
    mov     word ptr en_y[0], -480
    cmp     word ptr level, 3
    jne     sb_2
    mov     word ptr en_hy[0], 54
    mov     word ptr ban_1, offset m_twist1
    mov     word ptr ban_2, offset m_twist2
    mov     word ptr ban_t, 200
    mov     word ptr bs_inv, 150
sb_2:
    ret
spawn_boss endp

; final boss: one health bar is empty, the next stolen buff awakes
next_phase proc
    inc     word ptr bs_ph
    mov     ax, bs_max
    mov     en_hp[0], ax
    mov     word ptr bs_inv, 130
    mov     word ptr bs_c, 0
    mov     word ptr bm_t, 0
    mov     word ptr fz_t, 0
    mov     word ptr bb_t, 0
    cmp     word ptr ff_t, 0
    je      np_0
    mov     word ptr ff_t, 1
np_0:
    call    wipe_bullets
    mov     word ptr shake, 30
    mov     word ptr flash_t, 12
    mov     word ptr flash_c, 5
    mov     cx, 1
    call    expl_add
    mov     cx, 14
    mov     dl, 40
    call    parts_add
    mov     bx, 26
    call    sfx
    mov     bx, bs_ph
    cmp     bx, 1
    jne     np_1
    mov     word ptr bs_sh, 60
np_1:
    shl     bx, 1
    mov     ax, ph_name1[bx]
    mov     ban_1, ax
    mov     ax, ph_name2[bx]
    mov     ban_2, ax
    mov     word ptr ban_t, 150
    ret
next_phase endp

;============================================================================
;  BOSSES
;============================================================================
boss_ai proc
    inc     word ptr bs_t
    cmp     word ptr bs_inv, 0
    je      ba_1
    dec     word ptr bs_inv
ba_1:
    cmp     word ptr en_st[si], 0
    jne     ba_move
    mov     cl, 4
    mov     ax, en_y[si]        ; fly in
    add     ax, 11
    mov     en_y[si], ax
    mov     dx, en_hy[si]
    shl     dx, cl
    cmp     ax, dx
    jl      ba_x
    mov     word ptr en_st[si], 1
    mov     word ptr bs_t, 0
ba_x:
    ret
ba_move:
    cmp     word ptr lv_st, 4            ; exploding: stand still
    jne     ba_x
    cmp     word ptr bm_t, 0             ; no walking while the beam is on
    jne     ba_beam
    mov     bx, bs_t            ; walk left and right on a sine path
    mov     ax, en_t[si]
    sub     ax, 9
    add     ax, bs_ph
    mul     bx
    mov     bx, ax
    shl     bx, 1
    and     bx, 1023
    mov     ax, 1150
    cmp     word ptr en_t[si], 12
    jne     ba_2
    mov     ax, 480
ba_2:
    call    wave
    mov     dx, en_hx[si]
    mov     cl, 4
    shl     dx, cl
    add     dx, ax
    mov     ax, en_x[si]
    mov     cx, 28
    call    glide
    mov     en_x[si], ax
    mov     bx, bs_t
    shl     bx, 1
    shl     bx, 1
    shl     bx, 1
    and     bx, 1023
    mov     ax, 110
    call    wave
    mov     dx, en_hy[si]
    mov     cl, 4
    shl     dx, cl
    add     dx, ax
    mov     en_y[si], dx
    jmp     ba_att
ba_beam:
    dec     word ptr bm_t
    cmp     word ptr bm_t, 50
    jne     ba_3
    mov     bx, 34
    call    sfx
    mov     word ptr shake, 40
ba_3:
    cmp     word ptr bm_t, 50
    ja      ba_att
    mov     ax, p_px            ; beam touches the jet?
    sub     ax, en_px[si]
    add     ax, 13
    cmp     ax, 26
    ja      ba_att
    call    hurt_player
ba_att:
    cmp     word ptr p_dead, 0
    je      far_38
    jmp     ba_x
far_38:
    cmp     word ptr bs_inv, 0
    je      far_39
    jmp     ba_x
far_39:
    inc     word ptr bs_c
    mov     ax, p_px
    mov     aim_x, ax
    mov     ax, p_py
    mov     aim_y, ax
    mov     ax, en_px[si]
    mov     bx, en_py[si]
    add     bx, 12
    mov     dx, 25
    mov     word ptr eb_kind, 1
    mov     bp, bs_c
    mov     di, en_t[si]
    cmp     di, 11
    jb      b_queen
    je      b_mantis
    cmp     di, 12
    jne     far_40
    jmp     b_eye
far_40:
    jmp     b_over
    ; ---------------- boss 1: HIVE QUEEN - fans, stingers, calls drones
b_queen:
    test    bp, 63
    jnz     bq_1
    mov     cx, 5
    call    fan
bq_1:
    mov     cx, bp
    and     cx, 127
    cmp     cx, 32
    jne     bq_2
    mov     word ptr eb_kind, 2
    sub     ax, 18
    call    aim
    call    shoot
    add     ax, 36
    call    aim
    call    shoot
bq_2:
    and     bp, 511
    cmp     bp, 300
    jne     bq_x
    mov     ax, 2
    mov     cx, 45
    mov     dx, 40
    mov     di, 0
    call    enemy_new
    mov     ax, 2
    mov     cx, 195
    mov     di, 10
    call    enemy_new
bq_x:
    ret
    ; ---------------- boss 2: IRON MANTIS - claw shots and a heavy beam
b_mantis:
    cmp     bp, 420
    jb      bm_1
    mov     word ptr bs_c, 0
bm_1:
    cmp     bp, 200
    jb      bm_claws
    je      bm_start
    cmp     bp, 312
    jb      bm_x
    mov     cx, bp
    and     cx, 15
    jnz     bm_x
    mov     word ptr eb_kind, 2
    mov     dx, 32
    call    aim
    call    shoot
    ret
bm_start:
    mov     word ptr bm_t, 112
    mov     bx, 32
    call    sfx
bm_x:
    ret
bm_claws:
    mov     cx, bp
    and     cx, 31
    jnz     bm_x
    sub     ax, 20
    mov     di, 2
bm_2:
    mov     cx, 0
    call    shoot
    mov     cx, 4
    call    shoot
    mov     cx, 60
    call    shoot
    add     ax, 40
    dec     di
    jnz     bm_2
    ret
    ; ---------------- boss 3: VOID EYE - spiral, debuffs, teleport
b_eye:
    cmp     bp, 460
    jb      be1_1
    mov     word ptr bs_c, 0
be1_1:
    cmp     bp, 210
    jb      be1_spiral
    je      be1_ring
    cmp     bp, 250
    je      be1_tele
    cmp     bp, 280
    je      be1_slow
    cmp     bp, 370
    je      be1_blind
    cmp     bp, 325
    je      be1_fan
    cmp     bp, 410
    je      be1_fan
    ret
be1_spiral:
    call    spiral
    ret
be1_ring:
    call    ring
    ret
be1_fan:
    mov     cx, 7
    call    fan
    ret
be1_slow:
    mov     word ptr eb_kind, 3
    mov     cx, 3
    call    fan
    ret
be1_blind:
    mov     word ptr eb_kind, 4
    mov     cx, 3
    call    fan
    ret
be1_tele:
    mov     cx, 14
    mov     dl, 35
    call    parts_add
    mov     cx, 120
    call    rnd_max
    add     ax, 60
    mov     en_hx[si], ax
    mov     bx, en_py[si]
    mov     cx, 14
    call    parts_add
    mov     cl, 4
    shl     ax, cl
    mov     en_x[si], ax
    mov     bx, 30
    call    sfx
    ret
    ; ---------------- final boss: OVERLORD, one style per health bar
b_over:
    cmp     word ptr bs_ph, 1
    jb      bo_1
    je      bo_2
    cmp     word ptr bs_ph, 2
    je      bo_3
    jmp     bo_4
bo_1:                           ; bar 1: fans and plasma
    mov     cx, bp
    and     cx, 63
    jnz     bo_1a
    mov     cx, 5
    call    fan
    ret
bo_1a:
    cmp     cx, 32
    jne     bo_x
bo_pl:
    mov     word ptr eb_kind, 2
    mov     dx, 32
    sub     ax, 13
    call    aim
    call    shoot
    add     ax, 26
    call    aim
    call    shoot
bo_x:
    ret
bo_2:                           ; bar 2: shield + spiral
    call    spiral
    mov     cx, bp
    and     cx, 95
    cmp     cx, 95
    je      bo_pl
    ret
bo_3:                           ; bar 3: regeneration + rings + debuffs
    mov     cx, bp
    and     cx, 127
    jz      bo_3r
    cmp     cx, 64
    je      bo_3f
    cmp     cx, 100
    jne     bo_x
    mov     word ptr eb_kind, 3
    test    bp, 128
    jz      bo_3d
    mov     word ptr eb_kind, 4
bo_3d:
    mov     cx, 3
    call    fan
    ret
bo_3r:
    call    ring
    ret
bo_3f:
    mov     cx, 5
    call    fan
    ret
bo_4:                           ; bar 4: immunity, everything at once
    cmp     bp, 380
    jb      bo_4a
    mov     word ptr bs_c, 0
bo_4a:
    cmp     bp, 250
    jne     bo_4b
    mov     word ptr bm_t, 112
    mov     bx, 32
    call    sfx
    ret
bo_4b:
    ja      bo_4c
    call    spiral
    mov     cx, bp
    and     cx, 95
    cmp     cx, 60
    je      bo_3f
    ret
bo_4c:
    mov     cx, bp
    and     cx, 31
    jnz     far_41
    jmp     bo_pl
far_41:
    ret
boss_ai endp

fan proc                        ; CX = number of shots, centred on the jet
    push    cx
    push    di
    mov     di, cx
    push    di
    call    aim
    shr     di, 1
    shl     di, 1
    shl     di, 1               ; (n/2) * 4
    sub     cx, di
    pop     di
fa_1:
    call    shoot
    add     cx, 4
    dec     di
    jnz     fa_1
    pop     di
    pop     cx
    mov     bx, 8
    call    sfx
    ret
fan endp

ring proc
    mov     cx, bs_a
    push    di
    mov     di, 16
rn_1:
    call    shoot
    add     cx, 4
    dec     di
    jnz     rn_1
    pop     di
    add     word ptr bs_a, 2
    mov     bx, 22
    call    sfx
    ret
ring endp

spiral proc                     ; two turning arms
    test    bp, 7
    jnz     sr_1
    mov     cx, bs_a
    call    shoot
    add     cx, 32
    call    shoot
    add     word ptr bs_a, 5
sr_1:
    ret
spiral endp

draw_beam proc
    cmp     word ptr bm_t, 0
    je      bd_x
    cmp     word ptr en_t[0], 0
    je      bd_x
    mov     ax, en_px[0]
    mov     bx, en_py[0]
    add     bx, 12
    cmp     word ptr bm_t, 50
    jbe     bd_1
    test    word ptr frame, 4            ; warning line first
    jz      bd_x
    mov     byte ptr fcol, 40
    mov     cx, ax
    mov     dx, 206
    call    dot_line
    ret
bd_1:
    mov     dx, 200
    sub     dx, bx
    mov     byte ptr fcol, 40
    mov     cx, 14
    sub     ax, 7
    test    word ptr frame, 2
    jz      bd_2
    mov     cx, 18
    sub     ax, 2
bd_2:
    call    fill_box
    mov     byte ptr fcol, 42
    mov     ax, en_px[0]
    sub     ax, 5
    mov     cx, 10
    call    fill_box
    mov     byte ptr fcol, 15
    add     ax, 2
    mov     cx, 6
    call    fill_box
bd_x:
    ret
draw_beam endp

;============================================================================
;  EFFECTS: explosions, sparks, shock wave, floating texts
;============================================================================
expl_add proc                   ; AX,BX = centre, CX = 0 small, 1 big
    push    di
    mov     di, 0
xa_1:
    cmp     word ptr ex_t[di], 0
    je      xa_2
    add     di, 2
    cmp     di, MAX_EX
    jb      xa_1
    jmp     xa_x
xa_2:
    mov     word ptr ex_t[di], 1
    mov     ex_x[di], ax
    mov     ex_y[di], bx
    mov     ex_b[di], cx
xa_x:
    pop     di
    ret
expl_add endp

parts_add proc                  ; AX,BX = centre, CX = count, DL = colour
    push    ax
    push    bx
    push    cx
    push    dx
    push    di
    mov     pt_c1, dl
    push    cx
    mov     cl, 4
    shl     ax, cl
    shl     bx, cl
    pop     cx
    mov     di, 0
ps_1:
    cmp     word ptr pt_l[di], 0
    jne     ps_2
    mov     pt_x[di], ax
    mov     pt_y[di], bx
    push    ax
    call    rnd
    and     ax, 63
    sub     ax, 32
    mov     pt_vx[di], ax
    call    rnd
    and     ax, 63
    sub     ax, 34
    mov     pt_vy[di], ax
    call    rnd
    and     ax, 15
    add     ax, 12
    mov     pt_l[di], ax
    mov     al, pt_c1
    mov     ah, 0
    mov     pt_c[di], ax
    pop     ax
    dec     cx
    jz      ps_x
ps_2:
    add     di, 2
    cmp     di, MAX_PT
    jb      ps_1
ps_x:
    pop     di
    pop     dx
    pop     cx
    pop     bx
    pop     ax
    ret
parts_add endp

draw_effects proc
    ; ---- blast wave of the bomb: two rings of dots
    cmp     word ptr br_t, 0
    je      fx_ex
    dec     word ptr br_t
    mov     cx, 16
    sub     cx, br_t
    mov     ax, cx
    shl     ax, 1
    add     ax, cx              ; radius 3..48
    mov     br_r, ax
    mov     bx, 0
fx_1:
    mov     ax, br_r
    call    mul_sin
    mov     si, ax
    mov     ax, br_r
    call    mul_cos
    push    bx
    mov     bx, ax
    add     bx, br_y
    mov     ax, si
    add     ax, br_x
    mov     byte ptr fcol, 15
    cmp     word ptr br_t, 8
    ja      fx_2
    mov     byte ptr fcol, 42
fx_2:
    call    dot
    pop     bx
    add     bx, 2
    cmp     bx, 64
    jb      fx_1
fx_ex:
    mov     di, 0
fx_3:
    cmp     word ptr ex_t[di], 0
    je      fx_5
    mov     ax, ex_t[di]
    dec     ax
    mov     cl, 3               ; 5 frames per picture is too slow: use 4
    shr     ax, 1
    shr     ax, 1
    shl     ax, 1
    mov     si, ax
    add     si, S_EXS0
    cmp     word ptr ex_b[di], 0
    je      fx_4
    add     si, 8               ; big pictures follow the small ones
fx_4:
    mov     ax, ex_x[di]
    mov     bx, ex_y[di]
    call    draw_center
    inc     word ptr ex_t[di]
    cmp     word ptr ex_t[di], 16
    jbe     fx_5
    mov     word ptr ex_t[di], 0
fx_5:
    add     di, 2
    cmp     di, MAX_EX
    jb      fx_3
    mov     di, 0
fx_6:
    cmp     word ptr pt_l[di], 0
    je      fx_8
    dec     word ptr pt_l[di]
    mov     cl, 4
    mov     ax, pt_x[di]
    add     ax, pt_vx[di]
    mov     pt_x[di], ax
    sar     ax, cl
    mov     bx, pt_y[di]
    add     bx, pt_vy[di]
    mov     pt_y[di], bx
    sar     bx, cl
    inc     word ptr pt_vy[di]           ; a little gravity
    mov     cx, pt_c[di]
    mov     fcol, cl
    cmp     word ptr pt_l[di], 7
    ja      fx_7
    add     byte ptr fcol, 72            ; darker version of the same colour
    cmp     cx, 32
    jae     fx_7
    mov     byte ptr fcol, 20
fx_7:
    call    dot
fx_8:
    add     di, 2
    cmp     di, MAX_PT
    jb      fx_6
    ret
draw_effects endp

pop_add proc                    ; AX,BX = centre, SI = text, DL = colour
    push    ax
    push    bx
    push    cx
    push    di
    call    text_len
    push    cx
    shr     cx, 1
    sub     ax, cx
    pop     cx
    cmp     ax, 2
    jge     po_1
    mov     ax, 2
po_1:
    add     cx, ax              ; keep the text inside the window
    cmp     cx, 236
    jle     po_2
    sub     cx, 236
    sub     ax, cx
po_2:
    cmp     bx, 40
    jge     po_3
    mov     bx, 40
po_3:
    cmp     bx, 188
    jle     po_4
    mov     bx, 188
po_4:
    mov     di, po_i            ; do not cover a text that has just started
    sub     di, 2
    and     di, 7
    cmp     word ptr po_t[di], 35
    jb      po_5
    push    dx
    mov     dx, bx
    sub     dx, po_y[di]
    add     dx, 9
    cmp     dx, 18
    pop     dx
    ja      po_5
    mov     bx, po_y[di]
    sub     bx, 10
po_5:
    mov     di, po_i            ; oldest entry is replaced
    add     word ptr po_i, 2
    and     word ptr po_i, 7
    mov     po_x[di], ax
    mov     po_y[di], bx
    mov     po_p[di], si
    mov     word ptr po_t[di], 55
    mov     dh, 0
    mov     po_c[di], dx
    pop     di
    pop     cx
    pop     bx
    pop     ax
    ret
pop_add endp

draw_pops proc
    mov     di, 0
pp_1:
    cmp     word ptr po_t[di], 0
    je      pp_2
    dec     word ptr po_t[di]
    test    word ptr po_t[di], 1
    jz      pp_3
    dec     word ptr po_y[di]
pp_3:
    mov     ax, po_x[di]
    mov     bx, po_y[di]
    mov     si, po_p[di]
    mov     dx, po_c[di]
    mov     tcol, dl
    call    text_shadow
pp_2:
    add     di, 2
    cmp     di, MAX_POP
    jb      pp_1
    ret
draw_pops endp

draw_banner proc
    cmp     word ptr paused, 0
    je      dr_1
    mov     ax, 120
    mov     bx, 90
    mov     si, offset m_pause
    mov     byte ptr tcol, 15
    call    text_mid
    mov     bx, 102
    mov     si, offset m_pause2
    mov     byte ptr tcol, 24
    call    text_mid
    ret
dr_1:
    cmp     word ptr ban_t, 0
    jne     dr_2
    ret
dr_2:
    dec     word ptr ban_t
    mov     cx, ban_t           ; lines on both sides open and close
    cmp     cx, 20
    jbe     dr_3
    mov     cx, 20
dr_3:
    shl     cx, 1
    shl     cx, 1
    mov     ax, 120
    sub     ax, cx
    shl     cx, 1
    mov     bx, 78
    mov     dx, 1
    mov     byte ptr fcol, 52
    cmp     word ptr lv_st, 3
    jne     dr_4
    mov     byte ptr fcol, 40
dr_4:
    call    fill_box
    mov     bx, 106
    call    fill_box
    mov     ax, 120
    mov     bx, 84
    mov     byte ptr tcol, 44
    cmp     word ptr lv_st, 3
    jne     dr_5
    test    word ptr frame, 8            ; WARNING blinks red / white
    jz      dr_5
    mov     byte ptr tcol, 40
dr_5:
    mov     si, ban_1
    call    text_mid
    mov     bx, 95
    mov     byte ptr tcol, 15
    mov     si, ban_2
    call    text_mid
    ret
draw_banner endp

draw_bossbar proc
    cmp     word ptr lv_st, 4
    je      bb1_1
    ret
bb1_1:
    mov     ax, 20
    mov     bx, 4
    mov     cx, 200
    mov     dx, 6
    mov     byte ptr fcol, 24
    call    draw_frame
    mov     ax, en_hp[0]
    cmp     ax, 0
    jle     bb1_2
    mov     cx, 198
    mul     cx
    div     word ptr bs_max
    mov     cx, ax
    mov     bx, bs_ph
    mov     al, ph_col[bx]
    mov     fcol, al
    mov     ax, 21
    mov     bx, 5
    mov     dx, 4
    call    fill_box
bb1_2:
    cmp     word ptr en_t[0], T_FINAL
    jne     bb1_x
    cmp     word ptr bs_sh, 0            ; shield bar above the health bar
    je      bb1_3
    mov     ax, bs_sh
    mov     cx, 200
    mul     cx
    mov     cx, 60
    div     cx
    mov     cx, ax
    mov     ax, 20
    mov     bx, 1
    mov     dx, 2
    mov     byte ptr fcol, 52
    call    fill_box
bb1_3:
    mov     bp, 0               ; four squares = four health bars
    mov     ax, 20
bb1_4:
    mov     bx, bp
    mov     cl, ph_col[bx]
    cmp     bp, bs_ph
    jae     bb1_5
    mov     cl, 19              ; already empty
bb1_5:
    mov     fcol, cl
    mov     bx, 12
    mov     cx, 6
    mov     dx, 4
    call    fill_box
    add     ax, 9
    inc     bp
    cmp     bp, 4
    jb      bb1_4
    mov     bx, bs_ph
    shl     bx, 1
    mov     si, ph_tag[bx]
    mov     ax, 60
    mov     bx, 12
    mov     byte ptr tcol, 26
    call    draw_text
bb1_x:
    ret
draw_bossbar endp

;============================================================================
;  RIGHT PANEL. One of 8 parts is redrawn per frame (saves a lot of time)
;============================================================================
panel_static proc               ; fixed labels go into the background picture
    mov     ax, seg_bg
    mov     dst_seg, ax
    mov     word ptr hud_mode, 1
    mov     ax, 240
    mov     bx, 0
    mov     cx, 80
    mov     dx, 200
    mov     byte ptr fcol, PANEL
    call    fill_box
    mov     cx, 1
    mov     byte ptr fcol, 54
    call    fill_box
    mov     ax, 241
    mov     byte ptr fcol, 126
    call    fill_box
    mov     si, offset hud_txt
    call    print_list
    mov     word ptr hud_mode, 0
    mov     ax, seg_back
    mov     dst_seg, ax
    ret
panel_static endp

hud_strip proc                  ; BX = y, DX = height: clear one strip
    mov     hd_y, bx
    mov     hd_n, dx
    mov     ax, 242
    mov     cx, 78
    mov     byte ptr fcol, PANEL
    call    fill_box
    ret
hud_strip endp

hud_draw proc
    push    bx
    mov     word ptr hud_mode, 1
    mov     bx, hud_part
    inc     bx
    and     bx, 7
    mov     hud_part, bx
    cmp     bx, 0
    je      hd_0
    cmp     bx, 1
    je      hd_1
    cmp     bx, 2
    je      hd_2
    cmp     bx, 3
    jne     far_42
    jmp     hd_3
far_42:
    cmp     bx, 4
    jne     far_43
    jmp     hd_4
far_43:
    cmp     bx, 5
    jne     far_44
    jmp     hd_5
far_44:
    cmp     bx, 6
    jne     far_45
    jmp     hd_6
far_45:
    jmp     hd_7
hd_0:                           ; score
    mov     bx, 11
    mov     dx, 7
    call    hud_strip
    mov     ax, score
    mov     byte ptr tcol, 15
    call    hud_num
    jmp     hd_x
hd_1:                           ; best score
    mov     bx, 30
    mov     dx, 7
    call    hud_strip
    mov     ax, hi_score
    mov     byte ptr tcol, 26
    call    hud_num
    jmp     hd_x
hd_2:                           ; level and group
    mov     bx, 42
    mov     dx, 17
    call    hud_strip
    mov     ax, level
    add     al, 49
    mov     m_hlev[6], al
    mov     si, offset m_hlev
    cmp     word ptr level, 3
    jne     hd_2a
    mov     si, offset m_hfin
hd_2a:
    mov     ax, 246
    mov     byte ptr tcol, 52
    call    draw_text
    mov     si, offset m_hboss
    cmp     word ptr lv_st, 3
    jae     hd_2b
    cmp     word ptr level, 3
    je      hd_2b
    mov     ax, wave_no
    cmp     ax, 5
    jb      hd_2c
    mov     ax, 4
hd_2c:
    add     al, 49
    mov     m_hwav[6], al
    mov     si, offset m_hwav
hd_2b:
    mov     ax, 246
    mov     bx, 52
    mov     byte ptr tcol, 26
    call    draw_text
    jmp     hd_x
hd_3:                           ; five health bars
    mov     bx, 72
    mov     dx, 9
    call    hud_strip
    mov     di, 0
    mov     ax, 246
hd_3a:
    mov     cx, 12
    mov     dx, 9
    mov     byte ptr fcol, 22
    call    draw_frame
    cmp     di, p_hp
    jae     hd_3b
    mov     byte ptr fcol, 48            ; green, yellow, red
    cmp     word ptr p_hp, 3
    ja      hd_3c
    mov     byte ptr fcol, 44
    cmp     word ptr p_hp, 1
    ja      hd_3c
    mov     byte ptr fcol, 40
hd_3c:
    push    ax
    push    bx
    inc     ax
    inc     bx
    mov     cx, 10
    mov     dx, 7
    call    fill_box
    pop     bx
    pop     ax
hd_3b:
    add     ax, 14
    inc     di
    cmp     di, 5
    jb      hd_3a
    jmp     hd_x
hd_4:                           ; cooldowns
    mov     bx, 94
    mov     dx, 21
    call    hud_strip
    mov     ax, LASER_CD
    sub     ax, cd_laser
    mov     cx, 68
    mul     cx
    mov     cx, LASER_CD
    div     cx
    mov     cx, ax
    mov     bx, 94
    mov     al, 52
    call    gauge
    mov     ax, BOMB_CD
    sub     ax, cd_bomb
    mov     cx, 68
    mul     cx
    mov     cx, BOMB_CD
    div     cx
    mov     cx, ax
    mov     bx, 110
    mov     al, 42
    call    gauge
    mov     ax, 246
    mov     bx, 102
    mov     si, offset m_hbomb
    mov     byte ptr tcol, 24
    call    draw_text
    jmp     hd_x
hd_5:                           ; ability icons
    mov     bx, 130
    mov     dx, 21
    call    hud_strip
    mov     di, 0
    mov     ax, 246
hd_5a:
    mov     si, di
    add     si, S_ICON0
    mov     word ptr spr_mode, 2
    cmp     word ptr ab_own[di], 0       ; not owned = half transparent
    je      hd_5b
    mov     word ptr spr_mode, 0
hd_5b:
    push    ax
    call    ability_time        ; AX = time left, CX = full time
    cmp     ax, 0
    je      hd_5c
    mov     word ptr spr_mode, 0
    mov     bp, cx              ; active: small time bar under the icon
    mov     cx, 16
    mul     cx
    div     bp
    mov     cx, ax
    pop     ax
    push    ax
    mov     byte ptr fcol, 48
    mov     bx, 149
    mov     dx, 2
    call    fill_box
hd_5c:
    pop     ax
    mov     bx, 131
    push    cx
    mov     cx, clip_r
    push    cx
    mov     word ptr clip_r, 320
    call    draw_sprite
    pop     cx
    mov     clip_r, cx
    pop     cx
    mov     word ptr spr_mode, 0
    add     ax, 25
    add     di, 2
    cmp     di, 6
    jb      hd_5a
    jmp     hd_x
hd_6:                           ; haste, blind, slowpoke
    mov     bx, 161
    mov     dx, 23
    call    hud_strip
    mov     bx, 161
    mov     ax, hs_t
    mov     cx, 700
    mov     dl, 44
    mov     si, offset m_shaste
    call    status_line
    mov     ax, bl_t
    mov     cx, 220
    mov     dl, 35
    mov     si, offset m_sblind
    call    status_line
    mov     ax, sl_t
    mov     cx, 280
    mov     dl, 46
    mov     si, offset m_sslow
    call    status_line
    jmp     hd_x
hd_7:                           ; combo and collected buffs
    mov     bx, 185
    mov     dx, 14
    call    hud_strip
    mov     ax, combo
    add     al, 48
    mov     m_hcomb[7], al
    mov     si, offset m_hcomb
    mov     ax, 246
    mov     byte ptr tcol, 24
    cmp     word ptr combo, 2
    jb      hd_7a
    mov     byte ptr tcol, 43
    cmp     word ptr combo, 5
    jb      hd_7a
    mov     byte ptr tcol, 40
hd_7a:
    call    draw_text
    mov     di, 0               ; three gems: buffs waiting for the final
    mov     cx, buffs
    mov     ax, 246
hd_7b:
    mov     byte ptr fcol, 19
    shr     cx, 1
    jnc     hd_7c
    mov     bx, di
    mov     dl, ph_col[bx+1]
    mov     fcol, dl
hd_7c:
    push    cx
    mov     bx, 195
    mov     cx, 20
    mov     dx, 4
    call    fill_box
    pop     cx
    add     ax, 24
    inc     di
    cmp     di, 3
    jb      hd_7b
hd_x:
    mov     word ptr hud_mode, 0
    pop     bx
    ret
hud_draw endp

ability_time proc               ; DI = 0,2,4
    mov     ax, fz_t
    mov     cx, 280        ;560 for 8s
    cmp     di, 0
    je      ay_x
    mov     ax, ff_t
    mov     cx, 105
    cmp     di, 2
    je      ay_x
    mov     ax, bb_t
    mov     cx, 560    
ay_x:
    ret
ability_time endp

hud_num proc                    ; AX * 10 at x = 246, y = BX
    mov     cx, 5
    call    num_text
    mov     ax, 246
    call    draw_text
    ret
hud_num endp

gauge proc                      ; BX = y, CX = filled pixels, AL = colour
    push    cx
    push    ax
    mov     ax, 246
    mov     cx, 70
    mov     dx, 5
    mov     byte ptr fcol, 22
    call    draw_frame
    pop     ax
    pop     cx
    mov     fcol, al
    cmp     cx, 68
    jb      ga_1
    test    word ptr frame, 16           ; ready: glows
    jz      ga_1
    mov     byte ptr fcol, 15
ga_1:
    mov     ax, 247
    inc     bx
    mov     dx, 3
    call    fill_box
    dec     bx
    ret
gauge endp

status_line proc                ; AX = time, CX = full, DL = colour, SI = text
    cmp     ax, 0
    je      sl1_x
    push    ax
    mov     ax, 246
    mov     tcol, dl
    mov     fcol, dl
    call    draw_text
    pop     ax
    push    bx
    mov     bp, cx
    mov     cx, 30
    mul     cx
    div     bp
    mov     cx, ax
    mov     ax, 284
    inc     bx
    inc     bx
    mov     dx, 3
    call    fill_box
    pop     bx
sl1_x:
    add     bx, 8
    ret
status_line endp

; list of texts: dw x, db y, db colour, text, 0 ... ends with dw 0FFFFh
print_list proc
pl1_1:
    lodsw
    cmp     ax, 0FFFFh
    je      pl1_x
    mov     cx, ax
    lodsw
    mov     bl, al
    mov     bh, 0
    mov     tcol, ah
    mov     ax, cx
    call    draw_text
pl1_2:
    lodsb
    cmp     al, 0
    jne     pl1_2
    jmp     pl1_1
pl1_x:
    ret
print_list endp

;============================================================================
;  TITLE, HELP, GAME OVER AND VICTORY SCREENS
;============================================================================
; new full screen picture in the background segment, bg_no = AX
screen_new proc
    push    ax
    call    fade_out
    pop     ax
    mov     bg_no, ax
    mov     word ptr star_wd, 320
    mov     word ptr clip_r, 320
    mov     word ptr spr_mode, 0
    mov     word ptr spr_var, 0
    mov     word ptr shake, 1            ; puts the VGA start address back to 0
    mov     word ptr flash_t, 0
    call    screen_fx
    call    make_bg
    call    stars_init
    mov     ax, seg_bg
    mov     dst_seg, ax
    mov     word ptr hud_mode, 1
    ret
screen_new endp

screen_show proc
    mov     word ptr hud_mode, 0
    call    present_bg
    call    flush_keys
    call    fade_in
    ret
screen_show endp

title_screen proc               ; -> AX = 0 play, 1 exit
    call    title_paint
    mov     ax, offset tun_menu
    call    music
    call    screen_show
ts_1:
    call    begin_frame
    call    stars_draw
    call    title_parade
    call    title_menu
    call    end_frame
    call    get_key
    cmp     al, 0
    je      ts_1
    cmp     al, 48h
    je      ts_up
    cmp     al, 11h
    je      ts_up
    cmp     al, 50h
    je      ts_dn
    cmp     al, 1Fh
    je      ts_dn
    cmp     al, 32h
    je      ts_snd
    cmp     al, 1Ch
    je      ts_ok
    cmp     al, 39h
    je      ts_ok
    cmp     al, 01h
    jne     ts_1
    mov     ax, 1
    ret
ts_up:
    dec     word ptr menu_i
    jns     ts_blip
    mov     word ptr menu_i, 4
    jmp     ts_blip
ts_dn:
    inc     word ptr menu_i
    cmp     word ptr menu_i, 5
    jb      ts_blip
    mov     word ptr menu_i, 0
ts_blip:
    mov     bx, 20
    call    sfx
    jmp     ts_1
ts_snd:
    inc     word ptr snd_mode
    cmp     word ptr snd_mode, 3
    jb      ts_1
    mov     word ptr snd_mode, 0
    jmp     ts_1
ts_ok:
    mov     bx, 14
    call    sfx
    mov     ax, menu_i
    cmp     ax, 0
    jne     ts_2
    mov     ax, 0
    ret
ts_2:
    cmp     ax, 1
    jne     ts_3
    inc     word ptr diff
    cmp     word ptr diff, 3
    jae     far_46
    jmp     ts_1
far_46:
    mov     word ptr diff, 0
    jmp     ts_1
ts_3:
    cmp     ax, 2
    jne     ts_4
    call    help_screen
    jmp     title_screen
ts_4:
    cmp     ax, 3
    jne     ts_5
    call    intel_screen
    jmp     title_screen
ts_5:
    mov     ax, 1
    ret
title_screen endp

title_paint proc
    mov     ax, 2
    call    screen_new
    mov     ax, 160             ; wings behind the title
    mov     bx, 17
    mov     si, S_WINGS
    call    draw_center
    mov     word ptr big_s, 6
    mov     word ptr big_flat, 1
    mov     word ptr big_ramp, offset ramp_sh
    mov     si, offset m_title
    mov     ax, 40
    mov     bx, 33
    call    big_text            ; shadow
    mov     word ptr big_flat, 0
    mov     word ptr big_ramp, offset ramp_fire
    mov     ax, 37
    mov     bx, 30
    call    big_text
    mov     ax, 160
    mov     bx, 78
    mov     si, offset m_sub
    mov     byte ptr tcol, 52
    call    text_mid
    mov     bx, 191
    mov     si, offset m_foot
    mov     byte ptr tcol, 22
    call    text_mid
    ret
title_paint endp

title_parade proc               ; the nine enemies fly past
    mov     di, 0
tp_1:
    mov     ax, di
    mov     cx, 40
    mul     cx
    mov     bx, frame
    shr     bx, 1
    add     ax, bx
    mov     dx, 0
    mov     cx, 360
    div     cx
    sub     dx, 20
    push    dx                  ; x
    mov     bx, di
    mov     cl, 7
    shl     bx, cl
    mov     ax, frame
    shl     ax, 1
    shl     ax, 1
    shl     ax, 1
    add     bx, ax
    and     bx, 1023
    mov     ax, 64
    call    wave
    mov     cl, 4
    sar     ax, cl
    add     ax, 98
    mov     bx, ax
    mov     si, di
    shl     si, 1
    shl     si, 1
    add     si, S_EN1_0
    cmp     di, 4
    je      tp_2
    test    word ptr frame, 8
    jz      tp_2
    add     si, 2
tp_2:
    pop     ax
    call    draw_center
    inc     di
    cmp     di, 9
    jb      tp_1
    mov     bx, frame           ; the jet patrols below the menu
    shl     bx, 1
    shl     bx, 1
    and     bx, 1023
    mov     ax, 2100
    call    wave
    mov     cl, 4
    sar     ax, cl
    add     ax, 160
    push    ax
    mov     bx, 184
    mov     si, S_FLAME5
    test    word ptr frame, 2
    jz      tp_3
    mov     si, S_FLAME8
tp_3:
    call    draw_center
    pop     ax
    mov     bx, 172
    mov     si, S_PLAYER
    call    draw_center
    ret
title_parade endp

title_menu proc
    mov     di, 0
    mov     bx, 114
tm_1:
    mov     si, di
    shl     si, 1
    mov     si, menu_t[si]
    cmp     di, 1
    jne     tm_2
    mov     bp, diff
    shl     bp, 1
    mov     si, diff_t[bp]
tm_2:
    mov     byte ptr tcol, 27
    cmp     di, menu_i
    jne     tm_3
    mov     byte ptr tcol, 44
    push    bx                  ; markers left and right swing
    mov     bx, frame
    mov     ax, 4
    call    mul_sin
    pop     bx
    push    ax
    push    si
    mov     si, offset m_mk1
    add     ax, 84
    call    text_shadow
    pop     si
    pop     ax
    push    si
    neg     ax
    add     ax, 231
    mov     si, offset m_mk2
    call    text_shadow
    pop     si
tm_3:
    mov     ax, 160
    call    text_mid
    add     bx, 10
    inc     di
    cmp     di, 5
    jb      tm_1
    ret
title_menu endp

help_screen proc
    mov     word ptr no_plan, 1
    mov     ax, 0
    call    screen_new
    mov     si, offset help_txt
    call    print_list
    mov     si, offset help_spr
    call    sprite_list
    call    screen_show
    call    any_key
    ret
help_screen endp

intel_screen proc
    mov     word ptr no_plan, 1
    mov     ax, 1
    call    screen_new
    mov     si, offset intel_txt
    call    print_list
    mov     si, offset intel_spr
    call    sprite_list
    call    screen_show
    call    any_key
    ret
intel_screen endp

sprite_list proc                ; dw x, y, id ... 0FFFFh
sq_1:
    lodsw
    cmp     ax, 0FFFFh
    je      sq_x
    mov     cx, ax
    lodsw
    mov     bx, ax
    lodsw
    push    si
    mov     si, ax
    mov     ax, cx
    call    draw_center
    pop     si
    jmp     sq_1
sq_x:
    ret
sprite_list endp

any_key proc                    ; stars move until a key is pressed
ak_1:
    call    begin_frame
    call    stars_draw
    call    end_frame
    call    get_key
    cmp     al, 0
    je      ak_1
    ret
any_key endp

gameover_screen proc            ; -> AX = 1 retry, 0 menu
    call    hi_update
    call    snd_off
    mov     ax, 3
    call    screen_new
    mov     word ptr big_s, 5
    mov     word ptr big_flat, 0
    mov     word ptr big_ramp, offset ramp_red
    mov     si, offset m_over
    mov     ax, 28
    mov     bx, 50
    call    big_text
    mov     ax, 160
    mov     bx, 96
    mov     si, offset m_over2
    mov     byte ptr tcol, 24
    call    text_mid
    mov     si, offset over_txt
    call    print_list
    mov     ax, score
    mov     bx, 116
    call    stat_num0
    mov     ax, st_kills
    mov     bx, 128
    call    stat_num
    call    screen_show
gx_1:
    call    begin_frame
    call    stars_draw
    call    end_frame
    call    get_key
    cmp     al, 1Ch
    je      gx_yes
    cmp     al, 39h
    je      gx_yes
    cmp     al, 01h
    jne     gx_1
    mov     ax, 0
    ret
gx_yes:
    mov     ax, 1
    ret
gameover_screen endp

victory_screen proc
    mov     ax, p_hp            ; bonus for health
    mov     cx, 200
    mul     cx
    add     score, ax
    call    hi_update
    call    snd_off
    mov     ax, 0
    call    screen_new
    mov     ax, 160
    mov     bx, 14
    mov     si, S_WINGS
    call    draw_center
    mov     word ptr big_s, 5
    mov     word ptr big_flat, 0
    mov     word ptr big_ramp, offset ramp_ice
    mov     si, offset m_win
    mov     ax, 57
    mov     bx, 28
    call    big_text
    mov     ax, 160
    mov     bx, 70
    mov     si, offset m_win2
    mov     byte ptr tcol, 44
    call    text_mid
    mov     si, offset win_txt
    call    print_list
    mov     ax, score
    mov     bx, 88
    call    stat_num0
    mov     ax, st_kills
    mov     bx, 100
    call    stat_num
    mov     ax, st_hits         ; accuracy = hits * 100 / shots
    mov     cx, 100
    mul     cx
    mov     cx, st_shots
    cmp     cx, 0
    jne     vc_1
    mov     cx, 1
vc_1:
    div     cx
    cmp     ax, 100
    jbe     vc_2
    mov     ax, 100
vc_2:
    push    ax
    mov     bx, 112
    call    stat_num
    mov     ax, st_sec
    mov     bx, 124
    call    stat_num
    mov     ax, p_hp
    mov     bx, 136
    call    stat_num
    pop     ax
    mov     dl, 'S'             ; rank
    cmp     ax, 70
    jae     vc_3
    mov     dl, 'A'
    cmp     ax, 50
    jae     vc_3
    mov     dl, 'B'
    cmp     ax, 30
    jae     vc_3
    mov     dl, 'C'
vc_3:
    mov     m_rank, dl
    mov     word ptr big_s, 4
    mov     word ptr big_ramp, offset ramp_fire
    mov     si, offset m_rank
    mov     ax, 196
    mov     bx, 152
    call    big_text
    mov     ax, offset tun_win
    call    music
    call    screen_show
    mov     word ptr vc_t, 0
vc_4:
    call    begin_frame
    call    stars_draw
    inc     word ptr vc_t                ; fireworks
    mov     ax, vc_t
    and     ax, 31
    jnz     vc_5
    mov     cx, 200
    call    rnd_max
    add     ax, 20
    push    ax
    mov     cx, 140
    call    rnd_max
    add     ax, 20
    mov     bx, ax
    call    rnd
    and     al, 15
    add     al, 32
    mov     dl, al
    pop     ax
    mov     cx, 16
    call    parts_add
vc_5:
    call    draw_effects
    call    end_frame
    call    get_key
    cmp     al, 1Ch
    je      vc_x
    cmp     al, 01h
    jne     vc_4
vc_x:
    ret
victory_screen endp

stat_num proc                   ; number AX at x = 196, y = BX
    mov     byte ptr num_end, 0
    mov     cx, 1
    call    num_text
    mov     ax, 196
    mov     byte ptr tcol, 15
    call    draw_text
    mov     byte ptr num_end, 48
    ret
stat_num endp

stat_num0 proc                  ; the same with one extra 0 (score)
    mov     cx, 1
    call    num_text
    mov     ax, 196
    mov     byte ptr tcol, 15
    call    draw_text
    ret
stat_num0 endp

; tables with the addresses of the texts
init_tables proc
    mov     word ptr lv_name1[0], offset m_l1a
    mov     word ptr lv_name1[2], offset m_l2a
    mov     word ptr lv_name1[4], offset m_l3a
    mov     word ptr lv_name1[6], offset m_l4a
    mov     word ptr lv_name2[0], offset m_l1b
    mov     word ptr lv_name2[2], offset m_l2b
    mov     word ptr lv_name2[4], offset m_l3b
    mov     word ptr lv_name2[6], offset m_l4b
    mov     word ptr bs_name[0], offset m_b1
    mov     word ptr bs_name[2], offset m_b2
    mov     word ptr bs_name[4], offset m_b3
    mov     word ptr bs_name[6], offset m_b4
    mov     word ptr bf_name[0], offset m_bf1
    mov     word ptr bf_name[2], offset m_bf2
    mov     word ptr bf_name[4], offset m_bf3
    mov     word ptr ph_name1[0], offset m_empty
    mov     word ptr ph_name1[2], offset m_p2a
    mov     word ptr ph_name1[4], offset m_p3a
    mov     word ptr ph_name1[6], offset m_p4a
    mov     word ptr ph_name2[0], offset m_empty
    mov     word ptr ph_name2[2], offset m_p2b
    mov     word ptr ph_name2[4], offset m_p3b
    mov     word ptr ph_name2[6], offset m_p4b
    mov     word ptr ph_tag[0], offset m_t1
    mov     word ptr ph_tag[2], offset m_t2
    mov     word ptr ph_tag[4], offset m_t3
    mov     word ptr ph_tag[6], offset m_t4
    mov     word ptr menu_t[0], offset m_new
    mov     word ptr menu_t[2], offset m_dif1
    mov     word ptr menu_t[4], offset m_help
    mov     word ptr menu_t[6], offset m_intel
    mov     word ptr menu_t[8], offset m_exit
    mov     word ptr diff_t[0], offset m_dif0
    mov     word ptr diff_t[2], offset m_dif1
    mov     word ptr diff_t[4], offset m_dif2
    ret
init_tables endp

;============================================================================
;  DATA
;============================================================================
; --- system
lite     dw 0
legacy   dw 0
lite_n   dw 0
seg_back dw 0
seg_bg   dw 0
seg_spr  dw 0
dst_seg  dw 0
seed     dw 1
frame    dw 0
vr_ticks dw 0
old9_o   dw 0
old9_s   dw 0
key_dn   db 128 dup(0)
ev_buf   db 16 dup(0)
ev_head  dw 0
ev_tail  dw 0
aim_x    dw 0
aim_y    dw 0
ne_best  dw 0
fd       dw 0
un_tab   dw 0
un_art   dw 0
ofs_ice  dw 0
ofs_curse dw 0
cl_src   dw 0
cl_dst   dw 0
cl_end   dw 0
rl_cur   dw 0
rl_ptr   dw 0
rl_end   dw 0
rl_old   dw 0
rl_oldn  dw 0
rl_over  dw 0
hud_mode dw 0
hud_part dw 0
hd_y     dw 0
hd_n     dw 0
spr_mode dw 0
spr_var  dw 0
spr_col  db 0
fcol     db 0
tcol     db 0
sd_c     db 0
pt_c1    db 0
neb_c    db 0
sp_full  dw 0
clip_r   dw 240
star_wd  dw 240
big_s    dw 0
big_x    dw 0
big_y    dw 0
big_ramp dw 0
big_flat dw 0
num_buf  db 10 dup(0)
num_end  db 48, 0
bg_no    dw 0
no_plan  dw 0
neb_x    dw 0
neb_y    dw 0
nb_dy2   dw 0
pl_x     dw 0
pl_y     dw 0
pl_r     dw 0
pl_r2    dw 0
pl_div   dw 0
menu_i   dw 0
diff     dw 1
vc_t     dw 0
; --- sound
snd_mode dw 0
spk_last dw 0
sfx_no   dw 0
sfx_t    dw 0
sfx_f    dw 0
mus_ptr  dw 0
mus_pos  dw 0
mus_t    dw 0
mus_dv   dw 0
; effect:   -  shot  hit  tink fan  laser bomb orb  boom blind blip big  hurt over abil dive siren beam
; index*2:  0   2     4    6    8    10    12   14   16   18    20   22   24   26   28   30   32    34
sfx_frq  dw 0, 700,1500, 600,1400, 500,2400,1600,5000,1200, 900,6000,3000,9000,2600,1000,1700,8000
sfx_stp  dw 0, 160,-200, 120,  90, 110, 140, -90,7FFFh,260,-100,7FFFh,500,7FFFh,-60, 120, -14,7FFFh
sfx_len  dw 0,   3,   2,   3,   5,  16,  14,  12,  10,  20,   4,  18,  16,  50,  30,  12,  26,  45
; --- game state
score    dw 0
hi_score dw 500
level    dw 0
buffs    dw 0
cheat    dw 0
god      dw 0
demo_orb dw 0
g_state  dw 0
p_hp     dw 5
start_hp dw 5
st_shots dw 0
st_hits  dw 0
st_kills dw 0
st_sec   dw 0
sec_cnt  dw 0
combo    dw 1
bb_host  dw 0
; --- everything from here to zero_z is cleared at the start of a level
zero_a   dw 0
paused   dw 0
wave_no  dw 0
wave_left dw 0
lv_st    dw 0
lv_tm    dw 0
wv_ta    dw 0
wv_na    dw 0
wv_tb    dw 0
wv_nb    dw 0
p_x      dw 0
p_y      dw 0
p_px     dw 0
p_py     dw 0
p_vx     dw 0
p_vy     dw 0
p_inv    dw 0
p_dead   dw 0
cd_fire  dw 0
cd_laser dw 0
cd_bomb  dw 0
want_lz  dw 0
want_bm  dw 0
hs_t     dw 0
bl_t     dw 0
bl_max   dw 0
sl_t     dw 0
imm_t    dw 0
fz_t     dw 0
ff_t     dw 0
ff_c     dw 0
ff_i     dw 0
bb_t     dw 0
ch_t     dw 0
ch_n     dw 0
ch_x0    dw 0
ch_y0    dw 0
ab_own   dw 3 dup(0)
combo_n  dw 0
combo_t  dw 0
shake    dw 0
flash_t  dw 0
flash_c  dw 0
ban_t    dw 0
ban_1    dw 0
ban_2    dw 0
lz_t     dw 0
lz_k     dw 0
lz_y     dw 0
lz_o     dw 0
lz_acc   dw 0
lz_miss  dw 0
br_t     dw 0
br_x     dw 0
br_y     dw 0
br_r     dw 0
bs_t     dw 0
bs_c     dw 0
bs_a     dw 0
bs_ph    dw 0
bs_sh    dw 0
bs_inv   dw 0
bs_max   dw 1
bm_t     dw 0
po_i     dw 0
pb_vx1   dw 0
pb_vy1   dw 0
pb_kind  dw 0
eb_kind  dw 0
en_t     dw 8 dup(0)
en_x     dw 8 dup(0)
en_y     dw 8 dup(0)
en_px    dw 8 dup(0)
en_py    dw 8 dup(0)
en_hx    dw 8 dup(0)
en_hy    dw 8 dup(0)
en_hp    dw 8 dup(0)
en_st    dw 8 dup(0)
en_dl    dw 8 dup(0)
en_ph    dw 8 dup(0)
en_fl    dw 8 dup(0)
en_sh    dw 8 dup(0)
en_lh    dw 8 dup(0)
en_fi    dw 8 dup(0)
en_ax    dw 8 dup(0)
en_cl    dw 8 dup(0)
en_cd    dw 8 dup(0)
eb_t     dw 48 dup(0)
eb_x     dw 48 dup(0)
eb_y     dw 48 dup(0)
eb_vx    dw 48 dup(0)
eb_vy    dw 48 dup(0)
pb_t     dw 28 dup(0)
pb_x     dw 28 dup(0)
pb_y     dw 28 dup(0)
pb_vx    dw 28 dup(0)
pb_vy    dw 28 dup(0)
ex_t     dw 12 dup(0)
ex_x     dw 12 dup(0)
ex_y     dw 12 dup(0)
ex_b     dw 12 dup(0)
pt_l     dw 32 dup(0)
pt_x     dw 32 dup(0)
pt_y     dw 32 dup(0)
pt_vx    dw 32 dup(0)
pt_vy    dw 32 dup(0)
pt_c     dw 32 dup(0)
or_t     dw 3 dup(0)
or_x     dw 3 dup(0)
or_y     dw 3 dup(0)
po_t     dw 4 dup(0)
po_x     dw 4 dup(0)
po_y     dw 4 dup(0)
po_p     dw 4 dup(0)
po_c     dw 4 dup(0)
zero_z   dw 0

; --- enemy types     0  1  2  3  4  5  6  7  8  9   10   11   12   13
ty_hp    dw 0, 2, 2, 4, 4, 7, 5, 6,12, 9, 110, 150, 200, 130
ty_hw    dw 0, 9, 9, 9, 9, 9, 9, 9, 9, 9,  23,  23,  21,  28
ty_hh    dw 0, 9, 9, 9, 9, 9, 9, 9, 9, 9,  14,  14,  15,  20
ty_sh    dw 0, 0, 0, 0, 3, 0, 0, 0, 0, 0,   0,   0,   0,   0
ty_score dw 0, 5, 8,10,12,15,18,20,25,30, 200, 300, 400,1000
ty_fire  dw 0,150,90,190,120,130,190,90,140,170, 0, 0, 0, 0
ty_amp   dw 0,320,128,160,200,144,240,128,112,176, 0, 0, 0, 0

; --- groups: type A, count A, type B, count B, formation (0..3)
wave_tab dw 1,5,0,0,0
         dw 1,4,2,2,1
         dw 3,2,1,3,2
         dw 2,5,0,0,3
         dw 3,3,2,3,2
         dw 4,5,0,0,0
         dw 5,2,4,4,1
         dw 6,3,5,3,2
         dw 5,3,4,4,3
         dw 6,4,5,3,2
         dw 7,5,0,0,0
         dw 8,2,7,4,1
         dw 9,2,8,2,2
         dw 9,3,7,4,3
         dw 8,3,9,4,2

buff_mask dw 0, 1, 3, 7        ; collected buffs when level n starts
ph_col   db 40, 53, 48, 44

bayer    db 0,8,2,10, 12,4,14,6, 3,11,1,9, 15,7,13,5
neb_a    db 199,176, 179,184, 178,181, 183,180
pla_x    dw 196, 44, 190, 60
pla_y    dw 48, 60, 52, 44
pla_r    dw 34, 42, 38, 46
sr_col   db 20, 23, 28, 21
sr_spd   dw 5, 12, 26, 7
sr_x     dw 24 dup(0)
sr_y     dw 24 dup(0)

ramp_fire db 15, 92, 44, 43, 42, 41, 112
ramp_sh   db 176
ramp_red  db 64, 40, 40, 112, 112, 184, 184
ramp_ice  db 15, 15, 76, 52, 53, 54, 127

; --- texts
m_load   db 'TOP GUN is loading...','$'
m_bye    db 'Thanks for playing TOP GUN!',13,10,'$'
hi_name  db 'TOPGUN.HI',0
m_empty  db 0
m_title  db 'TOP GUN',0
m_sub    db 'ALIEN INVASION',0
m_foot   db 'ARROWS + ENTER    M SOUND    ESC EXIT',0
m_mk1    db '>',0
m_mk2    db '<',0
m_new    db 'START MISSION',0
m_dif0   db 'DIFFICULTY: ROOKIE',0
m_dif1   db 'DIFFICULTY: PILOT',0
m_dif2   db 'DIFFICULTY: ACE',0
m_help   db 'HOW TO PLAY',0
m_intel  db 'ENEMY INTEL',0
m_exit   db 'EXIT',0
m_pause  db 'PAUSED',0
m_pause2 db 'P CONTINUE   ESC MENU',0
m_wave   db 'GROUP 1',0
m_warn   db '! WARNING !',0
m_miss   db 'MISS',0
m_regen  db 'BOSS HEALS',0
m_blind  db 'BLIND!',0
m_slow   db 'SLOWPOKE!',0
m_immune db 'IMMUNE!',0
m_shbrk  db 'SHIELD BROKEN!',0
m_combo  db '5X COMBO!',0
m_haste  db 'COOLDOWNS / 2',0
m_heal   db '+1 HEALTH',0
m_bonus  db 'BONUS',0
m_frost  db 'PERMAFROST',0
m_flash  db 'FLASHFLASH',0
m_bane   db 'BLOODBANE',0
m_thirst db 'BLOODTHIRST',0
m_l1a    db 'LEVEL 1',0
m_l1b    db 'THE SWARM',0
m_l2a    db 'LEVEL 2',0
m_l2b    db 'IRON LEGION',0
m_l3a    db 'LEVEL 3',0
m_l3b    db 'THE VOID',0
m_l4a    db 'FINAL LEVEL',0
m_l4b    db 'THE MOTHERSHIP',0
m_b1     db 'HIVE QUEEN',0
m_b2     db 'IRON MANTIS',0
m_b3     db 'VOID EYE',0
m_b4     db 'THE OVERLORD',0
m_bf1    db 'BUFF WON: SHIELD',0
m_bf2    db 'BUFF WON: REGENERATION',0
m_bf3    db 'BUFF WON: IMMUNITY',0
m_seal   db 'SEALED UNTIL THE FINAL BOSS FIGHT',0
m_twist1 db 'THANKS FOR THE THREE BUFFS',0
m_twist2 db 'THEY BELONG TO ME NOW!',0
m_p2a    db 'STOLEN BUFF: SHIELD',0
m_p2b    db 'BREAK THE SHIELD FIRST',0
m_p3a    db 'STOLEN BUFF: REGENERATION',0
m_p3b    db 'IT HEALS WHEN YOU GET HIT',0
m_p4a    db 'STOLEN BUFF: IMMUNITY',0
m_p4b    db 'ONLY THE BASIC GUN WORKS',0
m_t1     db 'NO BUFF',0
m_t2     db 'SHIELD',0
m_t3     db 'REGENERATION',0
m_t4     db 'IMMUNITY',0
m_hlev   db 'LEVEL 1',0
m_hfin   db 'FINAL',0
m_hwav   db 'GROUP 1/5',0
m_hboss  db 'BOSS FIGHT',0
m_hbomb  db 'BOMB  X',0
m_hcomb  db 'COMBO X1',0
m_shaste db 'HASTE',0
m_sblind db 'BLIND',0
m_sslow  db 'SLOW',0
m_over   db 'GAME OVER',0
m_over2  db 'THE INVASION CONTINUES...',0
m_win    db 'VICTORY',0
m_win2   db 'EARTH IS SAFE, TOP GUN!',0
m_rank   db 'S',0

hud_txt  dw 246
         db 2, 53, 'SCORE',0
         dw 246
         db 21, 53, 'BEST',0
         dw 246
         db 63, 53, 'HEALTH',0
         dw 246
         db 85, 24, 'LASER Z',0
         dw 246
         db 121, 53, 'ABILITY',0
         dw 251
         db 152, 24, '1',0
         dw 276
         db 152, 24, '2',0
         dw 301
         db 152, 24, '3',0
         dw 0FFFFh

over_txt dw 100
         db 116, 24, 'SCORE',0
         dw 100
         db 128, 24, 'KILLS',0
         dw 91
         db 156, 44, 'ENTER  RETRY THIS LEVEL',0
         dw 91
         db 168, 44, 'ESC    MAIN MENU',0
         dw 0FFFFh

win_txt  dw 100
         db 88, 24, 'SCORE',0
         dw 100
         db 100, 24, 'KILLS',0
         dw 100
         db 112, 24, 'ACCURACY %',0
         dw 100
         db 124, 24, 'SECONDS',0
         dw 100
         db 136, 24, 'HEALTH LEFT',0
         dw 100
         db 162, 24, 'RANK',0
         dw 121
         db 190, 44, 'PRESS ENTER',0
         dw 0FFFFh

help_txt dw 127
         db 4, 44, 'HOW TO PLAY',0
         dw 12
         db 18, 52, 'ARROWS / WASD',0
         dw 110
         db 18, 27, 'FLY THE JET',0
         dw 12
         db 28, 52, 'SPACE',0
         dw 110
         db 28, 27, 'BASIC GUN (HOLD)',0
         dw 12
         db 38, 52, 'Z OR J',0
         dw 110
         db 38, 27, 'V-LASER, HITS AN AREA',0
         dw 12
         db 48, 52, 'X OR K',0
         dw 110
         db 48, 27, 'BOMB, SLOW BUT STRONG',0
         dw 12
         db 58, 52, '1  2  3',0
         dw 110
         db 58, 27, 'USE AN ABILITY',0
         dw 12
         db 68, 52, 'P  M  ESC',0
         dw 110
         db 68, 27, 'PAUSE, SOUND, MENU',0
         dw 30
         db 84, 44, 'COOLDOWNS RUN TWICE AS FAST',0
         dw 30
         db 100, 44, 'ONE HEALTH BAR BACK (MAX 5)',0
         dw 30
         db 116, 44, 'ONE RANDOM ABILITY:',0
         dw 36
         db 132, 52, 'PERMAFROST',0
         dw 110
         db 132, 27, 'FREEZES ALL ENEMIES',0
         dw 36
         db 150, 52, 'FLASHFLASH',0
         dw 110
         db 150, 27, 'STAR-SHAPED BLINK ATTACK',0
         dw 36
         db 168, 52, 'BLOODBANE',0
         dw 110
         db 168, 27, 'SPREADS DAMAGE TO EVERYONE',0
         dw 100
         db 190, 24, 'PRESS ANY KEY TO GO BACK',0
         dw 0FFFFh

help_spr dw 16, 87, S_ORB0
         dw 16, 103, S_ORB1
         dw 16, 119, S_ORB2
         dw 20, 135, S_ICON0
         dw 20, 153, S_ICON1
         dw 20, 171, S_ICON2
         dw 0FFFFh

intel_txt dw 127
         db 4, 44, 'ENEMY INTEL',0
         dw 34
         db 20, 48, 'WASP',0
         dw 94
         db 20, 27, 'WEAVES, SHOOTS DOWN',0
         dw 34
         db 37, 48, 'KAMIKAZE',0
         dw 94
         db 37, 27, 'SELF-DESTRUCTS, RAGES IF HIT',0
         dw 34
         db 54, 48, 'JELLY',0
         dw 94
         db 54, 27, 'THROWS SLOWPOKE, TELEPORTS',0
         dw 34
         db 71, 43, 'RAPTOR',0
         dw 94
         db 71, 27, 'ENERGY SHIELD, AIMED PLASMA',0
         dw 34
         db 88, 43, 'CRAB',0
         dw 94
         db 88, 27, 'CLOSES ITS SHELL, 3 SHOTS',0
         dw 34
         db 105, 43, 'WRAITH',0
         dw 94
         db 105, 27, 'INVISIBLE, THROWS BLIND',0
         dw 34
         db 122, 40, 'REAVER',0
         dw 94
         db 122, 27, 'DODGES, DIVES, SPLINTERS',0
         dw 34
         db 139, 40, 'SENTINEL',0
         dw 94
         db 139, 27, 'REPAIRS ITSELF, FIRES BURSTS',0
         dw 34
         db 156, 40, 'WARLOCK',0
         dw 94
         db 156, 27, 'REFLECTS SHOTS, BOTH DEBUFFS',0
         dw 34
         db 176, 26, 'EVERY LEVEL ENDS WITH ITS OWN BOSS',0
         dw 100
         db 190, 24, 'PRESS ANY KEY TO GO BACK',0
         dw 0FFFFh

intel_spr dw 18, 23, S_EN1_0
         dw 18, 40, S_EN2_0
         dw 18, 57, S_EN3_0
         dw 18, 74, S_EN4_0
         dw 18, 91, S_EN5_0
         dw 18, 108, S_EN6_0
         dw 18, 125, S_EN7_0
         dw 18, 142, S_EN8_0
         dw 18, 159, S_EN9_0
         dw 0FFFFh

; --- tables of text addresses (filled by init_tables)
lv_name1 dw 4 dup(0)
lv_name2 dw 4 dup(0)
bs_name  dw 4 dup(0)
bf_name  dw 3 dup(0)
ph_name1 dw 4 dup(0)
ph_name2 dw 4 dup(0)
ph_tag   dw 4 dup(0)
menu_t   dw 5 dup(0)
diff_t   dw 3 dup(0)

;----- sprite colours: character -> VGA colour (normal / frozen / cursed)
ch_norm  db 17,21,22,24,25,26,27,28,29,30,31,39,41,42,43,55
         db 56,57,58,59,64,65,66,67,71,72,73,77,78,79,92,111
         db 113,114,115,116,129,130,132,136,137,138,139,140,143,144,146,148
         db 149,152,174,175,189,193,201,203,208,209,215,216,222,245
ch_ice   db 126,149,148,148,79,79,79,78,78,103,102,148,148,79,78,149
         db 79,79,79,79,79,78,78,103,78,78,78,78,78,79,102,125
         db 150,149,148,148,149,149,148,149,148,148,148,148,148,148,148,148
         db 148,148,148,148,150,125,125,150,125,150,149,150,150,149
ch_curse db 111,110,110,134,133,38,38,64,63,63,62,110,134,38,64,110
         db 38,38,38,64,38,64,63,63,63,63,63,63,64,38,62,111
         db 111,110,110,109,110,110,110,110,110,110,109,109,110,110,110,109
         db 110,110,110,110,111,111,111,111,111,111,111,111,111,111
spr_w    dw 20,8,8,16,16,16,16,16,16,16,16,16,16,16,16,16
         dw 16,16,16,16,16,48,48,48,64,16,16,16,16,32,32,32
         dw 32,14,14,14,6,6,10,10,6,6,10,16,16,16,22,96
spr_h    dw 22,8,8,16,16,16,16,16,16,16,16,16,16,16,16,16
         dw 16,16,16,16,16,32,32,32,44,16,16,16,16,32,32,32
         dw 32,14,14,14,6,8,10,10,9,9,12,16,16,16,22,20
spr_o    dw 48 dup(0)
;----- pixel art. Every sprite is symmetric, so only the LEFT half is stored;
;----- the unpack routine mirrors it at start-up.  "." = transparent
; player (20x22)
art      db '..........'
         db '.........8'
         db '.........8'
         db '.........9'
         db '........5S'
         db '........5R'
         db '........TR'
         db '........TT'
         db '.......5TT'
         db '.......57T'
         db '.......579'
         db '......p479'
         db 'CC...p5579'
         db 'CC..o67579'
         db 'CCp4777579'
         db 'C355348579'
         db 'Cfppp57579'
         db 'ppppp68579'
         db '.....97o69'
         db '.....87136'
         db '.....441p5'
         db '..........'
; flame5 (8x8)
         db 'DNM.'
         db '.MD.'
         db '.E..'
         db '.D..'
         db '....'
         db '....'
         db '....'
         db '....'
; flame8 (8x8)
         db 'DNM.'
         db '.NL.'
         db '.MD.'
         db '.MD.'
         db '.D..'
         db '.D..'
         db '.D..'
         db '....'
; en1_0 (16x16)
         db '........'
         db '........'
         db '........'
         db 'P.....xx'
         db 'PPPP.xjk'
         db 'PPPOjfLP'
         db 'PPPPxCL4'
         db '.PPPxeCh'
         db '....xxjj'
         db '.....xhE'
         db '......NN'
         db '......ww'
         db '......hh'
         db '.......N'
         db '.......N'
         db '........'
; en1_1 (16x16)
         db '........'
         db '........'
         db '........'
         db '......xx'
         db '.....xjk'
         db 'PPPPxfLP'
         db 'PPPOxCL4'
         db 'PPPPxeCh'
         db 'PPPPjxjj'
         db '.....xhE'
         db '......NN'
         db '......ww'
         db '......hh'
         db '.......N'
         db '.......N'
         db '........'
; en2_0 (16x16)
         db 'D.......'
         db 'DD.X....'
         db 'DEDXXXX.'
         db 'DEECXXXX'
         db '.ENEXXCC'
         db '.DNECXWC'
         db '.DENCWXD'
         db '.DDEDWWC'
         db '..DDCXWW'
         db '...DDXCC'
         db '.....XCC'
         db '......XC'
         db '......XC'
         db '.......C'
         db '.......X'
         db '........'
; en2_1 (16x16)
         db 'D.......'
         db 'DD.X....'
         db 'DEDXXXX.'
         db 'DEECXXXX'
         db '.ENEXXCg'
         db '.DNECXhN'
         db '.DENCXhN'
         db '.DDEDXhE'
         db '..DDCXYh'
         db '...DDXCC'
         db '.....XCC'
         db '......XC'
         db '......XC'
         db '.......C'
         db '.......X'
         db '........'
; en3_0 (16x16)
         db '......yy'
         db '....yamm'
         db '...yamGT'
         db '...amGTR'
         db '..yamGTS'
         db '..yam4GS'
         db '..yaa4nG'
         db '..yaassG'
         db '...yaamm'
         db '..GGSTmG'
         db '..GGSmmG'
         db '...GS.mG'
         db '...GS..G'
         db '...GS..G'
         db '...GS..G'
         db '...GSS.G'
; en3_1 (16x16)
         db '......yy'
         db '....yamm'
         db '...yamGT'
         db '...amGTR'
         db '..yamGTS'
         db '..yam4GS'
         db '..yaa4nG'
         db '..yaassG'
         db '...yaamm'
         db '..GmTTGm'
         db '..G.TSGa'
         db '..G..SGy'
         db '.GG..SG.'
         db '.GG..SG.'
         db '..G..SG.'
         db '..GG.SGG'
; en4_0 (16x16)
         db '......c.'
         db '......cc'
         db '.c...cGI'
         db '.HH..cGI'
         db 'cHJIccHI'
         db '.KKJIcHI'
         db '.KcGIHHI'
         db '.K.cGHHM'
         db '.K...cHN'
         db '.....c4N'
         db '......cM'
         db '......cH'
         db '.......H'
         db '.......G'
         db '.......c'
         db '........'
; en4_1 (16x16)
         db '......c.'
         db '......cc'
         db '.c...cGI'
         db 'cHH..cGI'
         db '.HJIccHI'
         db '.KKJIcHI'
         db '.K.GIHHI'
         db '.K..GHHM'
         db '.K...cHN'
         db '.....c4N'
         db '......cM'
         db '......cH'
         db '.......H'
         db '.......G'
         db '.......c'
         db '........'
; en5_0 (16x16)
         db '........'
         db '...MMuWX'
         db '...Mhdef'
         db '...uXfKL'
         db '..uWegKL'
         db '..uXeLLK'
         db '..uXhhMK'
         db '..uXhXhD'
         db '..XuXhge'
         db 'DDDvvXXd'
         db 'DDDfuuuu'
         db 'DD...uuu'
         db 'DDM.....'
         db 'DDM.....'
         db 'DDM.....'
         db '.D......'
; en5_1 (16x16)
         db '........'
         db '.....vvv'
         db '....vvee'
         db '...vvfgg'
         db '..vvehKh'
         db '.vvXfhLh'
         db '.vvXfhLf'
         db '4vvvehLX'
         db '41vvehhX'
         db '4vvXefge'
         db '..vvXffe'
         db '..vvvXed'
         db '...vvvvX'
         db '....vvvv'
         db '......vv'
         db '........'
; en6_0 (16x16)
         db '........'
         db '.....aab'
         db '....ac4G'
         db '...abGb0'
         db '...acb00'
         db '...aGlz0'
         db '..abGmQs'
         db '..abGs00'
         db '..abGc00'
         db '..aaGGct'
         db '..aaGGGG'
         db '..aabbc4'
         db '..aaaaaa'
         db '..a.aaaa'
         db '..a.aa..'
         db '........'
; en6_1 (16x16)
         db '........'
         db '.....aab'
         db '....ac4G'
         db '...abGb0'
         db '...acb00'
         db '...aGlz0'
         db '..abGmQs'
         db '..abGs00'
         db '..abGc00'
         db '..aaGGct'
         db '..aaGGGG'
         db '.aaabbc4'
         db '.aaaaaaa'
         db '.aa.aa.a'
         db '.a..aa..'
         db '........'
; en7_0 (16x16)
         db '...L.V..'
         db '...LLVV.'
         db '...L.VVV'
         db '.....VVV'
         db '.VV.VVVu'
         db '.VVVVVVu'
         db '.VBBVVVu'
         db '.VBBBVdR'
         db '.VBBBBdR'
         db 'VBBBBVVu'
         db 'VBBVV.Vu'
         db 'VVV...VV'
         db 'V......V'
         db '.......V'
         db '.......V'
         db '........'
; en7_1 (16x16)
         db '...L.V..'
         db '...LLVV.'
         db '...L.VVV'
         db '.....VVV'
         db '.VV.VVVu'
         db '.VVVVVVu'
         db '.VBBVVV3'
         db '.VBBBVcR'
         db '.VBBBBcR'
         db 'VBBBBVVo'
         db 'VBBVV.Vu'
         db 'VVV...VV'
         db 'V......V'
         db '.......V'
         db '.......V'
         db '........'
; en8_0 (16x16)
         db '.......n'
         db '.....nno'
         db '...np367'
         db '..n46777'
         db '..p77753'
         db '.n4773WW'
         db '.n675WXC'
         db 'nlP73WCC'
         db 'nlP42WWC'
         db '.p343uWW'
         db '.no442uW'
         db '..p34432'
         db '..n75444'
         db '...76oo3'
         db '...87nnp'
         db '...88..n'
; en8_1 (16x16)
         db '.......n'
         db '.....nno'
         db '...np367'
         db '..n46777'
         db '..p77763'
         db '.n4773WC'
         db '.n676WCK'
         db 'nlP73WCD'
         db 'nlP42WCC'
         db '.p343WWX'
         db '.no44pWW'
         db '..p34432'
         db '..n75444'
         db '...76oo3'
         db '...87nnp'
         db '...88..n'
; en9_0 (16x16)
         db 'k.......'
         db 'kk......'
         db '.klk..kk'
         db '.kl5lkkk'
         db '.klQQlza'
         db '..kQQncI'
         db '..kQ5aHU'
         db '..kQlacU'
         db '..lQ5ab8'
         db '.klllztb'
         db '.kkkkkmo'
         db '.kk.kkl9'
         db '.....kk7'
         db '.....kkl'
         db '......kk'
         db '......k.'
; en9_1 (16x16)
         db 'k.......'
         db 'kk......'
         db '.klk..kk'
         db '.kl5lkkk'
         db '.klQQl1b'
         db '..kQQncJ'
         db '..kQ5cIU'
         db '..kQ4ccU'
         db '..lQ5bc8'
         db '.klll1bc'
         db '.kkkkkmo'
         db '.kk.kkl9'
         db '.....kk7'
         db '.....kkl'
         db '......kk'
         db '......k.'
; boss1 (48x32)
         db '.i..................E...'
         db '.iii................E...'
         db '.iiPiii.............EE..'
         db '.iiOOPiii...........EE..'
         db '.iiPOOOPiiii........hEEx'
         db '.iiPOOOOOP4iii.....xwEhw'
         db '.ii4OOOOOOOOPiiiixxwwjji'
         db '.iiiOOOOOOOOOOPijxwwiiih'
         db '.iiiOOOOOOOOOOO5xwwiih4P'
         db '..iiPOOOOOOOOOOwxvXXh4PO'
         db '..iiiPOOOOOOOO5xvKACChPO'
         db '..iiiii4POOOOOixWKACCePO'
         db '...iiiiiiiPOOOwxWCCCCWPP'
         db '.......iiiiiiPxxWCCCCWPP'
         db '..........iiiixxWCCCWXhh'
         db '..............xxwWWWWhhh'
         db '..............xxwwWXgiii'
         db '.........jjjjjjxxwwjiiii'
         db '.....jjjjjikkPPwxxwww9Ai'
         db '.....jjjPPPPPPPixxxww59w'
         db '......jjiPPPPPPPixxwhhUE'
         db '......jjjPPPPPPPiwEEEEME'
         db '......jjjiPPP4ijj.EEEEEE'
         db '.......jjjPkjjj....qqqqq'
         db '.......jjjjjj......qqqqq'
         db '.......jjjj........EEEEE'
         db '........j..........EEEEE'
         db '....................Yqqq'
         db '....................Zqqq'
         db '.....................hEE'
         db '......................EE'
         db '........................'
; boss2 (48x32)
         db '........................'
         db '......................dd'
         db '...................dddef'
         db '......33..........ddfDDD'
         db '.....33333.......ddDDDDL'
         db '....3367433......deDDDLN'
         db '...3358886333...ddgDDDLN'
         db '..3358888885333.ddDDDDLN'
         db '.334888888887433degm1DLN'
         db '334888888888886edDoRS1LN'
         db '337888835888888edDmRSsLN'
         db '337888533368888gdgtzydLN'
         db '33788733.3348884dfDt1DLN'
         db '33788433..CCC685deDDDDLN'
         db '3368633...CCC345ddDDDDLN'
         db '3368333...CCC333ddDDDDLN'
         db '336633.........3edgDDDDN'
         db '335333..........edfDDDDN'
         db '33333...........ddeDDDDN'
         db '33333...........dddgDDDN'
         db '3DD43............dddgDDM'
         db '34D43............ddddgDD'
         db '33DK3............dddeegD'
         db '33KD3..............d2peg'
         db '.33D3...............ep22'
         db '.33D3...............pplR'
         db '..344...............pmTR'
         db '..344................mlS'
         db '...34................pml'
         db '....4................p.z'
         db '....4................p..'
         db '........................'
; boss3 (48x32)
         db '........................'
         db '.......................J'
         db '...............cc......J'
         db '................ccc.ssss'
         db '................cctssstt'
         db '........JJJ.....tsstttaa'
         db '.........JJJJJIssttabbbb'
         db '..........JJJIbsttabbccc'
         db '............JcsttabbcH78'
         db '............csstab3899AA'
         db '...ccccccccctsttb69AA964'
         db '.....cccccccssta79AA6VVV'
         db '........cccbsttcK8A6V5c0'
         db '..........ctstaKK99VeA70'
         db '.......JJJJtst38AA6VdKe0'
         db '..JJJJJJJJJsst5AAA4VdBV0'
         db '...JJJJJJJJsst5AAA4VddV0'
         db '.......JJJJtstn9AA6VVdV0'
         db '..........ctssaK7AAuVVV0'
         db '........cccbsstcBKA7uVV0'
         db '.....cccccccssst49AA8duu'
         db '...ccccccccctsstt49AAA75'
         db '............csssttb699AA'
         db '............Jcssstttan45'
         db '..........JJJIbssssttttt'
         db '.........JJJJJIssssssttt'
         db '........JJJ.....tsssssss'
         db '................cctsssss'
         db '................ccc.ssss'
         db '...............cc......J'
         db '.......................J'
         db '........................'
; boss4 (64x44)
         db '.........................EE.....'
         db '.........................EEE....'
         db '.......uu.........EE.....EEE....'
         db '......uuuuu......EEE.....EEEE..z'
         db '.....uuVVuuu......EEE....EEEEgz2'
         db '...uuuVddduuuu....EEE....hEEEL35'
         db '..uuuVdddddVuuu...EEEE..zgEEM578'
         db '.uuudddCKCdddVuuu..EEE.zz3M56888'
         db 'uuVdddCKKKKCddVuuuWEEEEz14458888'
         db 'uudddCKKKKKKCdddVuuDEEL1p4458888'
         db 'uudddKKKKKKKKKCddVufEE5144468888'
         db 'uuVddKKKKKKKKKKKCdddEL1244478888'
         db '.uVddKKKKKKKKKKKKCddD1zo44478888'
         db '.uVddKKKKKKKKKKKKKKdd11444488888'
         db '.uuddCKKKKKKKKKKCCdddzp4p4457888'
         db '.uuddCKKKddddddddddd1z34suo44568'
         db '.uuddCKKdddddddddddd1z44sC413444'
         db '.uuddBKddddddddddddddz34zgUKW144'
         db '.uudddddddddddVuVddddzo41udCCuo4'
         db '.uudddddddddVuuuuVdddzn44nsuWt44'
         db '.uuVddddddduuuuuuuuVdz144444n344'
         db '.uuVdddddVuuuuuuuuuuu1z444444444'
         db '..uVddddVuuuuu.uuuuuutz344444444'
         db '..uVdddduuuuu....uuuuuzp444444eX'
         db '..uudddduuuu.......uuuzn44444XCD'
         db '..uuVddduuu........222z14444eeLU'
         db '..uuuddVuu......222no4nz3444XfMU'
         db '..uuuddVuu.....22o4666nzo444XeKU'
         db '...uuVduu......236MM662zn444eXeg'
         db '...uuuVuu......2p6EEM52zz3444vXX'
         db '...uuuuuu.......26EEM42zzn4444ev'
         db '....uuuuu.......246M6o2.zz344444'
         db '....uuuuu.......23666n2.zzn4ozp4'
         db '....uuuuu.......2o65n2...zz34zA0'
         db '.....uuuu.......2n5n22...zzn4140'
         db '.....uuuu.......2222......zz3o00'
         db '.....uuuu........22.......zzn4sz'
         db '......uuu........2.........zzoo4'
         db '......uuu..................zzzo4'
         db '.......u....................zzzo'
         db '.......u....................zzzz'
         db '.......u.....................zzz'
         db '..............................zz'
         db '................................'
; exs0 (16x16)
         db '........'
         db '........'
         db '........'
         db '........'
         db '......WW'
         db '.....XCD'
         db '.....CEN'
         db '.....DNU'
         db '....XDNU'
         db '....WCEM'
         db '......CC'
         db '......WW'
         db '........'
         db '........'
         db '........'
         db '........'
; exs1 (16x16)
         db '........'
         db '........'
         db '......WX'
         db '....WXCD'
         db '...WCDDE'
         db '..WXDEEE'
         db '..WCDENU'
         db '..WDDMAA'
         db '..WCDMUA'
         db '..WCDENU'
         db '..WCDDEE'
         db '...WXCDD'
         db '...WWWCC'
         db '......WW'
         db '........'
         db '........'
; exs2 (16x16)
         db '........'
         db '...WWWWW'
         db '..WWWCDD'
         db '.WWWCDDD'
         db '.WWCDEEE'
         db 'WWCDD.E.'
         db 'WWCDEE.W'
         db 'WWCDE.W.'
         db 'WWCD.E.W'
         db 'WWCDE.Z.'
         db '.WCDEE.E'
         db '.WWDDDE.'
         db '..WXCCDD'
         db '...WWWCC'
         db '...WWWWW'
         db '.....WW.'
; exs3 (16x16)
         db '........'
         db '....dfdf'
         db '....eDdd'
         db '..eCdd..'
         db '..dfd...'
         db '.edd....'
         db '.ffd....'
         db '.dd.....'
         db '.ef.....'
         db '.efd....'
         db '.dde....'
         db '..eDd...'
         db '..dddf..'
         db '....dfdf'
         db '.....d.d'
         db '........'
; exb0 (32x32)
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '...........WWWWW'
         db '..........WWWCCD'
         db '..........WWCDDD'
         db '.........WWCDDEE'
         db '.........WCDDEMN'
         db '........WWCDEEUA'
         db '.........WDDENAA'
         db '.........XDDENAA'
         db '.........WDDENUA'
         db '.........WCDDENN'
         db '..........WCDDEE'
         db '...........WXDDD'
         db '...........WWWCD'
         db '.............WWW'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
         db '................'
; exb1 (32x32)
         db '................'
         db '................'
         db '................'
         db '............WWWW'
         db '..........WWWWWW'
         db '.........WWWWWCX'
         db '........WWWWCDDD'
         db '.......WWWCDDDDD'
         db '......WWWXDDDDDD'
         db '......WWWCDDDEEE'
         db '.....WWWCDDDEEEE'
         db '.....WWXDDDDEEEE'
         db '.....WWCDDEEENUA'
         db '.....WWDDDEENAAA'
         db '....WWXDDEEENAAA'
         db '....WWXDDEEEUAAA'
         db '...WWWWDDEEMAAAA'
         db '...WWWWXDEEEUAAA'
         db '....WWWWCEEENAAA'
         db '....WWWWCDEEENUA'
         db '.....WWWCDDEEEMN'
         db '......WWCDDDDEEE'
         db '.......WCDDDDDEE'
         db '........WCDDDDDD'
         db '........WWCDDDDD'
         db '.........WWXCCXW'
         db '............WWWW'
         db '.............WWW'
         db '................'
         db '................'
         db '................'
         db '................'
; exb2 (32x32)
         db '................'
         db '................'
         db '..........WWWWWW'
         db '........WWWWWWWX'
         db '.......WWWWWXCDD'
         db '......WWWWCDDDDD'
         db '....WWWWWCDDDDDD'
         db '...WWWWWWDDDDEEE'
         db '..WWWWWWCDDDEEEE'
         db '..WWWWXDDDDEE.E.'
         db '..WWWWCDDDEE.E.E'
         db '..WWWWDDDEE.E.D.'
         db '..WWWXDDEE.E.X.W'
         db '..WWWCDDE.E.X.W.'
         db '.WWWXDDEEE.D.W.W'
         db '.WWWCDDEE.E.W.W.'
         db 'WWWWCDDDEE.D.W.W'
         db 'WWWWCDDDE.E.W.W.'
         db 'WWWWCDDDDE.E.W.W'
         db '.WWWDDDDDEE.E.W.'
         db '.WWWCDDDDE.E.E.D'
         db '.WWWCDDDDDE.E.E.'
         db '.WWWWDDDDDDEEE.E'
         db '..WWWXDDDDDDDEEE'
         db '...WWWXCDDDDDDDD'
         db '....WWWWWXDDDDDD'
         db '.......WWWWCDDDD'
         db '........WWWWWCDD'
         db '.........WWWWWWW'
         db '...........WWWWW'
         db '.............WWW'
         db '................'
; exb3 (32x32)
         db '................'
         db '...............d'
         db '..........dd..df'
         db '.........dfeddfD'
         db '........dCDDddeD'
         db '........dfDDdddd'
         db '.....dedddedd..d'
         db '....dfDDdddd....'
         db '....dDDDd.......'
         db '....ddfed.......'
         db '....dddd........'
         db '..deedd.........'
         db '..dDDfd.........'
         db '.ddDDfd.........'
         db '..ddedd.........'
         db '...ddd..........'
         db '..dddd..........'
         db '..dDDed.........'
         db '.deDDfd.........'
         db '..dfCdd.........'
         db '..ddddd.........'
         db '....dded........'
         db '....dCDDd.......'
         db '....dDDDd.......'
         db '....ddfddddd....'
         db '.....ddddeDfd..d'
         db '........dCDDdddf'
         db '........deDfddfD'
         db '.........dddddeD'
         db '..........d...dd'
         db '...............d'
         db '................'
; orb0 (14x14)
         db '.......'
         db '......D'
         db '......D'
         db '.....DE'
         db '.....DE'
         db '....DEN'
         db '....DEN'
         db '...DENU'
         db '...DNNA'
         db '..DENUA'
         db '.DDNNAA'
         db '.DENNNN'
         db 'DDDDDDD'
         db '.......'
; orb1 (14x14)
         db '....rrr'
         db '...rxjj'
         db '..rjjjk'
         db '.rxjjPA'
         db 'rxjjkPA'
         db 'rxj4PQA'
         db 'rxj9AAA'
         db 'rxj9AAA'
         db 'rxjk46A'
         db '.rxjj4A'
         db '.rrxjk9'
         db '..rrxxj'
         db '...rrrr'
         db '.....rr'
; orb2 (14x14)
         db '.FFFFFF'
         db 'FFFFFFF'
         db 'FFR9999'
         db 'FFT9999'
         db 'FFTTTTS'
         db 'FFTTTSA'
         db 'FFTTSAA'
         db 'FFTT8AA'
         db 'FFTTT9A'
         db 'FFTTTT9'
         db 'FFTTTTT'
         db 'FFTTTTT'
         db 'FFFFFFF'
         db '.FFFFFF'
; eb1 (6x6)
         db '.CC'
         db 'CCE'
         db 'CEU'
         db 'CEU'
         db 'CCE'
         db '.CC'
; eb2 (6x8)
         db '..c'
         db '.cJ'
         db 'cJ9'
         db 'cJA'
         db 'cJA'
         db 'cJ9'
         db '.cJ'
         db '..c'
; eb3 (10x10)
         db '...ZZ'
         db '.ZZEE'
         db '.ZEZZ'
         db 'ZEZZh'
         db 'ZEZhU'
         db 'ZEZhU'
         db 'ZEEZh'
         db '.ZEEZ'
         db '.ZZEE'
         db '...ZZ'
; eb4 (10x10)
         db '.....'
         db '....8'
         db '.887G'
         db '.87cb'
         db '88Gb0'
         db '88Gb0'
         db '.87cb'
         db '.887H'
         db '...88'
         db '.....'
; pb1 (6x9)
         db '.S.'
         db 'SR.'
         db 'RR.'
         db 'RR.'
         db 'SR.'
         db 'SR.'
         db 'FT.'
         db 'FF.'
         db 'FF.'
; pb2 (6x9)
         db '.1.'
         db '11.'
         db '11.'
         db '11.'
         db '11.'
         db '11.'
         db '11.'
         db '11.'
         db '11.'
; bomb (10x12)
         db '.....'
         db '....w'
         db '..w12'
         db '.0135'
         db '.hh5M'
         db '.EEEE'
         db '.fghh'
         db '.dwz1'
         db 'CCdvw'
         db 'CCCd.'
         db 'CC...'
         db 'C....'
; icon0 (16x16)
         db '........'
         db '.......R'
         db '.......9'
         db '.......9'
         db '.RR9....'
         db '..999...'
         db '...9RR9A'
         db '.....RAA'
         db '.....RAA'
         db '...9RR9A'
         db '..999...'
         db '.RR9....'
         db '.......9'
         db '.......9'
         db '.......R'
         db '........'
; icon1 (16x16)
         db '........'
         db '........'
         db '.......E'
         db '.......E'
         db '......EN'
         db '......EN'
         db '.EEEEEEU'
         db '..EENUUU'
         db '....ENUU'
         db '.....EUU'
         db '....ENUN'
         db '....ENNE'
         db '....EEE.'
         db '....E...'
         db '........'
         db '........'
; icon2 (16x16)
         db '........'
         db '.......V'
         db '.......V'
         db '......VB'
         db '.....VVB'
         db '.....VBB'
         db '....VBBB'
         db '...VVBBB'
         db '...VBVuB'
         db '...VB00B'
         db '..VVBVVB'
         db '...VBBBB'
         db '...VVBB0'
         db '....VBBB'
         db '.....VVV'
         db '.......V'
; bubble (22x22)
         db '.......TTTT'
         db '.....TTTS..'
         db '....TT.....'
         db '...TS......'
         db '..TS.......'
         db '.TT........'
         db '.T.........'
         db 'TT.........'
         db 'TS.........'
         db 'T..........'
         db 'T..........'
         db 'T..........'
         db 'T..........'
         db 'TS.........'
         db 'TT.........'
         db '.T.........'
         db '.TT........'
         db '..TS.......'
         db '...TT......'
         db '....TT.....'
         db '.....TTTT..'
         db '.......TTTT'
; wings (96x20)
         db '................................................'
         db '.YYY............................................'
         db '.YYYYYYYYYY....................................9'
         db '..YYhEEDhZYYYYYYYY.............................9'
         db '...YYhNNNNNMEDhZZYYYYYYY.......................8'
         db '....YYZhEEMNNNNNNMEEDhZYYYYYYYY...............9T'
         db '......YYYYYZhDEMNNNNNNNNMEDhZZYYYYYYYY........8G'
         db '.........YYYYYYYZZDEMNNNNNNNNNMEEDhZYYZ4589999TG'
         db '.......YYYYYZZZZYYYYYYZhEEMNNNNNNNNNNMEh88TTTTGS'
         db '.........YYYZDEEEEDDDZZZZYYZhDEMNNNNNNEYh88GGSSA'
         db '...........YYYDDEEEEEEEEEEEDDDZZZZDEMNhYYh98GTAA'
         db '.............YYYYYZZDDDEEEEEEEEEEEEEDDDYYY.99G8A'
         db '..................YYYZYYYZZDDDEEEEEEEEDYYY..9G9S'
         db '.................YYYYZZDDDZZZZZZZDDDDEZYYY.98GGG'
         db '...................YYYYZDDDZZZZZZZZZZZZZYY.9TGT9'
         db '......................YYYYYYYYYY.....YZZYY.9T89.'
         db '.......................................ZYY.99...'
         db '.........................................Y89....'
         db '................................................'
         db '................................................'
;----- 5x7 font, ASCII 32..90, 7 rows per character (bit 7 = left)
font     db 0,0,0,0,0,0,0,32,32,32,32,32,0,32
         db 80,80,80,0,0,0,0,80,80,248,80,248,80,80
         db 32,120,160,112,40,240,32,192,200,16,32,64,152,24
         db 96,144,160,64,168,144,104,96,32,64,0,0,0,0
         db 16,32,64,64,64,32,16,64,32,16,16,16,32,64
         db 0,32,168,112,168,32,0,0,32,32,248,32,32,0
         db 0,0,0,0,96,32,64,0,0,0,248,0,0,0
         db 0,0,0,0,0,96,96,0,8,16,32,64,128,0
         db 112,136,152,168,200,136,112,32,96,32,32,32,32,112
         db 112,136,8,16,32,64,248,248,16,32,16,8,136,112
         db 16,48,80,144,248,16,16,248,128,240,8,8,136,112
         db 48,64,128,240,136,136,112,248,8,16,32,64,64,64
         db 112,136,136,112,136,136,112,112,136,136,120,8,16,96
         db 0,96,96,0,96,96,0,0,96,96,0,96,32,64
         db 16,32,64,128,64,32,16,0,0,248,0,248,0,0
         db 64,32,16,8,16,32,64,112,136,8,16,32,0,32
         db 112,136,8,104,168,168,112,112,136,136,136,248,136,136
         db 240,136,136,240,136,136,240,112,136,128,128,128,136,112
         db 224,144,136,136,136,144,224,248,128,128,240,128,128,248
         db 248,128,128,240,128,128,128,112,136,128,184,136,136,120
         db 136,136,136,248,136,136,136,112,32,32,32,32,32,112
         db 56,16,16,16,16,144,96,136,144,160,192,160,144,136
         db 128,128,128,128,128,128,248,136,216,168,168,136,136,136
         db 136,136,200,168,152,136,136,112,136,136,136,136,136,112
         db 240,136,136,240,128,128,128,112,136,136,136,168,144,104
         db 240,136,136,240,160,144,136,120,128,128,112,8,8,240
         db 248,32,32,32,32,32,32,136,136,136,136,136,136,112
         db 136,136,136,136,136,80,32,136,136,136,168,168,168,80
         db 136,136,80,32,80,136,136,136,136,136,80,32,32,32
         db 248,8,16,32,64,128,248
;----- sine table: 64 steps, -127..127
sintab   dw 0,12,25,37,49,60,71,81,90,98,106,112,117,122,125,126
         dw 127,126,125,122,117,112,106,98,90,81,71,60,49,37,25,12
         dw 0,-12,-25,-37,-49,-60,-71,-81,-90,-98,-106,-112,-117,-122,-125,-126
         dw -127,-126,-125,-122,-117,-112,-106,-98,-90,-81,-71,-60,-49,-37,-25,-12
;----- planet colour ramps, 8 shades x 4 levels
pl_ramp  db 16,17,17,223,222,220,151,150
         db 16,17,17,186,209,211,137,137
         db 16,17,17,201,202,204,129,130
         db 16,17,17,185,185,113,113,113
;----- formations: 4 patterns x 8 slots
form_x   dw 30,56,82,108,134,160,186,212
         dw 120,94,146,68,172,42,198,120
         dw 48,96,144,192,48,96,144,192
         dw 120,177,200,177,120,63,40,63
form_y   dw 34,38,34,38,34,38,34,38
         dw 64,50,50,36,36,24,24,30
         dw 28,28,28,28,58,58,58,58
         dw 20,29,50,71,80,71,50,29
star_x   dw 120,170,38,202,70
star_y   dw 34,166,84,84,166
;----- PC-speaker divisors: 0=rest, 1=C3, 2=C#3 ... 48=B6
note_dv  dw 0,9121,8609,8126,7670,7240,6833,6450,6088,5746,5424,5119,4832,4561,4305,4063
         dw 3835,3620,3417,3225,3044,2873,2712,2560,2416,2280,2152,2032,1918,1810,1708,1612
         dw 1522,1437,1356,1280,1208,1140,1076,1016,959,905,854,806,761,718,678,640
         dw 604
tun_menu db 10,14,17,14,22,14,24,14,25,28,24,14,22,14,20,28
         db 17,14,20,14,22,42,0,14,6,14,13,14,18,14,22,14
         db 25,28,22,14,18,14,20,28,15,14,20,14,24,42,0,14
         db 10,14,17,14,22,14,25,14,29,28,27,14,25,14,24,28
         db 20,14,24,14,25,42,0,14,18,14,20,14,22,14,25,14
         db 24,28,17,28,22,56,0,28,255,255
tun_lvl  db 5,8,5,8,8,8,5,8,10,8,5,8,12,8,10,8
         db 5,8,5,8,8,8,5,8,15,8,12,8,10,8,8,8
         db 1,8,1,8,5,8,1,8,8,8,1,8,10,8,8,8
         db 3,8,3,8,7,8,3,8,10,8,7,8,12,8,15,8
         db 17,16,12,8,8,8,17,16,15,16,13,16,8,8,5,8
         db 13,16,12,16,10,16,5,8,10,8,13,8,12,8,10,16
         db 12,8,10,8,8,8,7,8,5,32,255,255
tun_boss db 3,7,3,7,15,7,3,7,9,7,3,7,10,7,3,7
         db 3,7,3,7,18,7,3,7,17,7,3,7,14,7,3,7
         db 11,7,11,7,15,7,11,7,18,7,17,7,15,7,14,7
         db 10,7,10,7,14,7,17,7,20,14,18,7,17,7,255,255
tun_win  db 13,10,17,10,20,10,25,20,20,10,25,40,27,10,29,10
         db 30,20,29,10,27,10,29,40,25,10,27,10,29,20,25,20
         db 20,20,22,10,24,10,25,60,0,60,255,255

; --- buffers
row_tab  dw 200 dup(0)
rc_a     dw 800 dup(0)
rc_w     dw 800 dup(0)
rc_h     dw 800 dup(0)
pal_buf  db 768 dup(0)

end

