yosys -m ghdl -p "ghdl --std=08 ternary_pkg.vhd ternary_alu.vhd pe_cell.vhd systolic_array_6x5.vhd -e systolic_array_6x5; synth_xilinx -family xc7 -top systolic_array_6x5"
