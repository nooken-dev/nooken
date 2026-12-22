.section .rodata
.global launch_script
launch_script:
    .incbin "launcher.embedded.sh"
    .byte 0

.balign 16
.global player_start, player_end
player_start:
    .incbin "player.zip"
player_end:

.balign 16
.global runtime_start, runtime_end
runtime_start:
    .incbin "runtime.tar.gz"
runtime_end:

.section .note.GNU-stack,"",@progbits
