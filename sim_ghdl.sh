ghdl -a --std=08 ternary_pkg.vhd ternary_alu.vhd pe_cell.vhd systolic_array_6x5.vhd tb_systolic_array.vhd
ghdl -e --std=08 tb_systolic_array
ghdl -r --std=08 tb_systolic_array --wave=setun_6x5.ghw
