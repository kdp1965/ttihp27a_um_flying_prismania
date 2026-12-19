###############################################################################
# Created by write_sdc
###############################################################################
current_design tt_um_flying_prismania
###############################################################################
# Timing Constraints
###############################################################################
create_clock -name clk -period 19.8400 [get_ports {clk}]
set_clock_transition 0.1500 [get_clocks {clk}]
set_clock_uncertainty 0.2500 clk
set_propagated_clock [get_clocks {clk}]
create_generated_clock -name pixel_clk -source [get_ports {clk}] -divide_by 2 [get_pins {pixel_gate.gate/GCLK}]
set_propagated_clock [get_clocks {pixel_clk}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ena}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {rst_n}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[0]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[1]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[2]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[3]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[4]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[5]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[6]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {ui_in[7]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[0]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[1]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[2]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[3]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[4]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[5]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[6]}]
set_input_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_in[7]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[0]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[1]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[2]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[3]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[4]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[5]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[6]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_oe[7]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[0]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[1]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[2]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[3]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[4]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[5]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[6]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uio_out[7]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[0]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[1]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[2]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[3]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[4]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[5]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[6]}]
set_output_delay 3.9680 -clock [get_clocks {clk}] -add_delay [get_ports {uo_out[7]}]
set_multicycle_path -hold\
    -through [list [get_nets {top.core.sequencer.age_now[0]}]\
           [get_nets {top.core.sequencer.age_now[1]}]\
           [get_nets {top.core.sequencer.age_now[2]}]\
           [get_nets {top.core.sequencer.age_now[3]}]\
           [get_nets {top.core.sequencer.age_now[4]}]\
           [get_nets {top.core.sequencer.age_now[5]}]\
           [get_nets {top.core.sequencer.age_now[6]}]\
           [get_nets {top.core.sequencer.age_now[7]}]\
           [get_nets {top.core.sequencer.age_now[8]}]\
           [get_nets {top.core.sequencer.angle[0]}]\
           [get_nets {top.core.sequencer.angle[1]}]\
           [get_nets {top.core.sequencer.angle[2]}]\
           [get_nets {top.core.sequencer.angle[3]}]\
           [get_nets {top.core.sequencer.angle[4]}]\
           [get_nets {top.core.sequencer.angle[5]}]\
           [get_nets {top.core.sequencer.angle[6]}]\
           [get_nets {top.core.sequencer.angle[7]}]\
           [get_nets {top.core.sequencer.bend[1]}]\
           [get_nets {top.core.sequencer.bend[2]}]\
           [get_nets {top.core.sequencer.bend[3]}]\
           [get_nets {top.core.sequencer.bend[4]}]\
           [get_nets {top.core.sequencer.bend[5]}]\
           [get_nets {top.core.sequencer.bend[6]}]\
           [get_nets {top.core.sequencer.bend[7]}]\
           [get_nets {top.core.sequencer.bend[8]}]\
           [get_nets {top.core.sequencer.bend_sign}]\
           [get_nets {top.core.sequencer.burst}]\
           [get_nets {top.core.sequencer.candidate[0]}]\
           [get_nets {top.core.sequencer.candidate[1]}]\
           [get_nets {top.core.sequencer.candidate[2]}]\
           [get_nets {top.core.sequencer.candidate[3]}]\
           [get_nets {top.core.sequencer.candidate[4]}]\
           [get_nets {top.core.sequencer.first}]\
           [get_nets {top.core.sequencer.head[0]}]\
           [get_nets {top.core.sequencer.head[10]}]\
           [get_nets {top.core.sequencer.head[1]}]\
           [get_nets {top.core.sequencer.head[2]}]\
           [get_nets {top.core.sequencer.head[3]}]\
           [get_nets {top.core.sequencer.head[4]}]\
           [get_nets {top.core.sequencer.head[5]}]\
           [get_nets {top.core.sequencer.head[6]}]\
           [get_nets {top.core.sequencer.head[7]}]\
           [get_nets {top.core.sequencer.head[8]}]\
           [get_nets {top.core.sequencer.head[9]}]\
           [get_nets {top.core.sequencer.lfsr[0]}]\
           [get_nets {top.core.sequencer.lfsr[10]}]\
           [get_nets {top.core.sequencer.lfsr[11]}]\
           [get_nets {top.core.sequencer.lfsr[12]}]\
           [get_nets {top.core.sequencer.lfsr[13]}]\
           [get_nets {top.core.sequencer.lfsr[14]}]\
           [get_nets {top.core.sequencer.lfsr[15]}]\
           [get_nets {top.core.sequencer.lfsr[1]}]\
           [get_nets {top.core.sequencer.lfsr[2]}]\
           [get_nets {top.core.sequencer.lfsr[3]}]\
           [get_nets {top.core.sequencer.lfsr[4]}]\
           [get_nets {top.core.sequencer.lfsr[5]}]\
           [get_nets {top.core.sequencer.lfsr[6]}]\
           [get_nets {top.core.sequencer.lfsr[7]}]\
           [get_nets {top.core.sequencer.lfsr[8]}]\
           [get_nets {top.core.sequencer.lfsr[9]}]\
           [get_nets {top.core.sequencer.period[0]}]\
           [get_nets {top.core.sequencer.period[1]}]\
           [get_nets {top.core.sequencer.period[2]}]\
           [get_nets {top.core.sequencer.period[3]}]\
           [get_nets {top.core.sequencer.period[4]}]\
           [get_nets {top.core.sequencer.period[5]}]\
           [get_nets {top.core.sequencer.period[6]}]\
           [get_nets {top.core.sequencer.period[7]}]\
           [get_nets {top.core.sequencer.phase[0]}]\
           [get_nets {top.core.sequencer.phase[1]}]\
           [get_nets {top.core.sequencer.phase[2]}]\
           [get_nets {top.core.sequencer.phase[3]}]\
           [get_nets {top.core.sequencer.phase[4]}]\
           [get_nets {top.core.sequencer.ray_length_choice[0]}]\
           [get_nets {top.core.sequencer.ray_length_choice[1]}]\
           [get_nets {top.core.sequencer.ray_step[0]}]\
           [get_nets {top.core.sequencer.ray_step[1]}]\
           [get_nets {top.core.sequencer.ray_step[2]}]\
           [get_nets {top.core.sequencer.reach[0]}]\
           [get_nets {top.core.sequencer.reach[1]}]\
           [get_nets {top.core.sequencer.spread[0]}]\
           [get_nets {top.core.sequencer.spread[1]}]\
           [get_nets {top.core.sequencer.spread[2]}]\
           [get_nets {top.core.sequencer.star_gap[0]}]\
           [get_nets {top.core.sequencer.star_gap[1]}]\
           [get_nets {top.core.sequencer.star_gap[2]}]\
           [get_nets {top.core.sequencer.star_gap[3]}]\
           [get_nets {top.core.sequencer.star_turn}]\
           [get_nets {top.core.sequencer.target[0]}]\
           [get_nets {top.core.sequencer.target[1]}]\
           [get_nets {top.core.sequencer.target[2]}]\
           [get_nets {top.core.sequencer.target[3]}]\
           [get_nets {top.core.sequencer.target[4]}]]\
    -to [list [get_cells {_62758_}]\
           [get_cells {_62759_}]\
           [get_cells {_62760_}]\
           [get_cells {_62761_}]\
           [get_cells {_62762_}]\
           [get_cells {_62763_}]] 1
set_multicycle_path -setup\
    -through [list [get_nets {top.core.sequencer.age_now[0]}]\
           [get_nets {top.core.sequencer.age_now[1]}]\
           [get_nets {top.core.sequencer.age_now[2]}]\
           [get_nets {top.core.sequencer.age_now[3]}]\
           [get_nets {top.core.sequencer.age_now[4]}]\
           [get_nets {top.core.sequencer.age_now[5]}]\
           [get_nets {top.core.sequencer.age_now[6]}]\
           [get_nets {top.core.sequencer.age_now[7]}]\
           [get_nets {top.core.sequencer.age_now[8]}]\
           [get_nets {top.core.sequencer.angle[0]}]\
           [get_nets {top.core.sequencer.angle[1]}]\
           [get_nets {top.core.sequencer.angle[2]}]\
           [get_nets {top.core.sequencer.angle[3]}]\
           [get_nets {top.core.sequencer.angle[4]}]\
           [get_nets {top.core.sequencer.angle[5]}]\
           [get_nets {top.core.sequencer.angle[6]}]\
           [get_nets {top.core.sequencer.angle[7]}]\
           [get_nets {top.core.sequencer.bend[1]}]\
           [get_nets {top.core.sequencer.bend[2]}]\
           [get_nets {top.core.sequencer.bend[3]}]\
           [get_nets {top.core.sequencer.bend[4]}]\
           [get_nets {top.core.sequencer.bend[5]}]\
           [get_nets {top.core.sequencer.bend[6]}]\
           [get_nets {top.core.sequencer.bend[7]}]\
           [get_nets {top.core.sequencer.bend[8]}]\
           [get_nets {top.core.sequencer.bend_sign}]\
           [get_nets {top.core.sequencer.burst}]\
           [get_nets {top.core.sequencer.candidate[0]}]\
           [get_nets {top.core.sequencer.candidate[1]}]\
           [get_nets {top.core.sequencer.candidate[2]}]\
           [get_nets {top.core.sequencer.candidate[3]}]\
           [get_nets {top.core.sequencer.candidate[4]}]\
           [get_nets {top.core.sequencer.first}]\
           [get_nets {top.core.sequencer.head[0]}]\
           [get_nets {top.core.sequencer.head[10]}]\
           [get_nets {top.core.sequencer.head[1]}]\
           [get_nets {top.core.sequencer.head[2]}]\
           [get_nets {top.core.sequencer.head[3]}]\
           [get_nets {top.core.sequencer.head[4]}]\
           [get_nets {top.core.sequencer.head[5]}]\
           [get_nets {top.core.sequencer.head[6]}]\
           [get_nets {top.core.sequencer.head[7]}]\
           [get_nets {top.core.sequencer.head[8]}]\
           [get_nets {top.core.sequencer.head[9]}]\
           [get_nets {top.core.sequencer.lfsr[0]}]\
           [get_nets {top.core.sequencer.lfsr[10]}]\
           [get_nets {top.core.sequencer.lfsr[11]}]\
           [get_nets {top.core.sequencer.lfsr[12]}]\
           [get_nets {top.core.sequencer.lfsr[13]}]\
           [get_nets {top.core.sequencer.lfsr[14]}]\
           [get_nets {top.core.sequencer.lfsr[15]}]\
           [get_nets {top.core.sequencer.lfsr[1]}]\
           [get_nets {top.core.sequencer.lfsr[2]}]\
           [get_nets {top.core.sequencer.lfsr[3]}]\
           [get_nets {top.core.sequencer.lfsr[4]}]\
           [get_nets {top.core.sequencer.lfsr[5]}]\
           [get_nets {top.core.sequencer.lfsr[6]}]\
           [get_nets {top.core.sequencer.lfsr[7]}]\
           [get_nets {top.core.sequencer.lfsr[8]}]\
           [get_nets {top.core.sequencer.lfsr[9]}]\
           [get_nets {top.core.sequencer.period[0]}]\
           [get_nets {top.core.sequencer.period[1]}]\
           [get_nets {top.core.sequencer.period[2]}]\
           [get_nets {top.core.sequencer.period[3]}]\
           [get_nets {top.core.sequencer.period[4]}]\
           [get_nets {top.core.sequencer.period[5]}]\
           [get_nets {top.core.sequencer.period[6]}]\
           [get_nets {top.core.sequencer.period[7]}]\
           [get_nets {top.core.sequencer.phase[0]}]\
           [get_nets {top.core.sequencer.phase[1]}]\
           [get_nets {top.core.sequencer.phase[2]}]\
           [get_nets {top.core.sequencer.phase[3]}]\
           [get_nets {top.core.sequencer.phase[4]}]\
           [get_nets {top.core.sequencer.ray_length_choice[0]}]\
           [get_nets {top.core.sequencer.ray_length_choice[1]}]\
           [get_nets {top.core.sequencer.ray_step[0]}]\
           [get_nets {top.core.sequencer.ray_step[1]}]\
           [get_nets {top.core.sequencer.ray_step[2]}]\
           [get_nets {top.core.sequencer.reach[0]}]\
           [get_nets {top.core.sequencer.reach[1]}]\
           [get_nets {top.core.sequencer.spread[0]}]\
           [get_nets {top.core.sequencer.spread[1]}]\
           [get_nets {top.core.sequencer.spread[2]}]\
           [get_nets {top.core.sequencer.star_gap[0]}]\
           [get_nets {top.core.sequencer.star_gap[1]}]\
           [get_nets {top.core.sequencer.star_gap[2]}]\
           [get_nets {top.core.sequencer.star_gap[3]}]\
           [get_nets {top.core.sequencer.star_turn}]\
           [get_nets {top.core.sequencer.target[0]}]\
           [get_nets {top.core.sequencer.target[1]}]\
           [get_nets {top.core.sequencer.target[2]}]\
           [get_nets {top.core.sequencer.target[3]}]\
           [get_nets {top.core.sequencer.target[4]}]]\
    -to [list [get_cells {_62758_}]\
           [get_cells {_62759_}]\
           [get_cells {_62760_}]\
           [get_cells {_62761_}]\
           [get_cells {_62762_}]\
           [get_cells {_62763_}]] 2
###############################################################################
# Environment
###############################################################################
set_load -pin_load 0.0060 [get_ports {uio_oe[7]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[6]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[5]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[4]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[3]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[2]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[1]}]
set_load -pin_load 0.0060 [get_ports {uio_oe[0]}]
set_load -pin_load 0.0060 [get_ports {uio_out[7]}]
set_load -pin_load 0.0060 [get_ports {uio_out[6]}]
set_load -pin_load 0.0060 [get_ports {uio_out[5]}]
set_load -pin_load 0.0060 [get_ports {uio_out[4]}]
set_load -pin_load 0.0060 [get_ports {uio_out[3]}]
set_load -pin_load 0.0060 [get_ports {uio_out[2]}]
set_load -pin_load 0.0060 [get_ports {uio_out[1]}]
set_load -pin_load 0.0060 [get_ports {uio_out[0]}]
set_load -pin_load 0.0060 [get_ports {uo_out[7]}]
set_load -pin_load 0.0060 [get_ports {uo_out[6]}]
set_load -pin_load 0.0060 [get_ports {uo_out[5]}]
set_load -pin_load 0.0060 [get_ports {uo_out[4]}]
set_load -pin_load 0.0060 [get_ports {uo_out[3]}]
set_load -pin_load 0.0060 [get_ports {uo_out[2]}]
set_load -pin_load 0.0060 [get_ports {uo_out[1]}]
set_load -pin_load 0.0060 [get_ports {uo_out[0]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {clk}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ena}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {rst_n}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[7]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[6]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[5]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[4]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[3]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[2]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[1]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {ui_in[0]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[7]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[6]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[5]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[4]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[3]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[2]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[1]}]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin {X} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {uio_in[0]}]
set_timing_derate -early 0.9500
set_timing_derate -late 1.0500
###############################################################################
# Design Rules
###############################################################################
set_max_transition 1.2000 [current_design]
set_max_fanout 10.0000 [current_design]
