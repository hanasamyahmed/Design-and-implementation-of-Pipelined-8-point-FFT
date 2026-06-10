onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate /tb_fft8_real/W_X
add wave -noupdate /tb_fft8_real/W_Y
add wave -noupdate /tb_fft8_real/clk
add wave -noupdate /tb_fft8_real/rst_n
add wave -noupdate /tb_fft8_real/in_valid
add wave -noupdate -expand -group {New Group} /tb_fft8_real/x
add wave -noupdate -expand -group {New Group} /tb_fft8_real/X_re
add wave -noupdate -expand -group {New Group} /tb_fft8_real/X_im
add wave -noupdate /tb_fft8_real/out_valid
add wave -noupdate /tb_fft8_real/i
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {12402 ps} 0} {{Cursor 2} {3720 ps} 0}
quietly wave cursor active 2
configure wave -namecolwidth 150
configure wave -valuecolwidth 100
configure wave -justifyvalue left
configure wave -signalnamewidth 1
configure wave -snapdistance 10
configure wave -datasetprefix 0
configure wave -rowmargin 4
configure wave -childrowmargin 2
configure wave -gridoffset 0
configure wave -gridperiod 1
configure wave -griddelta 40
configure wave -timeline 0
configure wave -timelineunits ps
update
WaveRestoreZoom {0 ps} {78750 ps}
