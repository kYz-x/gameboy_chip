#### Control Signal #####
addr_sel   = PC, SP, BC, DE, HL, PCH, PCL, AF, WZ, FF00+C,d FF00+Z, 0
data_sel   = A, B, C, D, E, F, H, L, SPH, SPL, PCH, PCL, 0
op1_sel    = A, B, C, D, E, F, H, L, Z, W, SPH, SPL, PCL, IR[5:3], 0
op2_sel    = A, B, C, D, E, F, H, L, Z, W, SPH, SPL, PCL, IR[5:3], 0
alu_op     = ADD, SUB, ...
wr_reg_sel = A, B, C, D, E, F, H, L, Z, W, 0
wr_bus_dst = IR, Z, W, 0
flags_mask = 4-bits mask
bus_rw     = R, W, 0
inc_dec    = INC, DEC, 0
wr_r16_sel = SP, BC, DE, HL, AF, PC, 0
wr_pc_addr = 1, 0
wr_idu_dst = PC, SP, BC, DE, HL, WZ, W, 0
addr_val   = 8-bit
idu_adj    = 1, 0
cb_mode    = 1, 0

# Default values
addr_sel   = 0
data_sel   = 0
op1_sel    = 0
op2_sel    = 0
alu_op     = NOP
wr_bus_dst = IR
wr_reg_sel = 0
flags_mask = 0000
bus_rw     = R
inc_dec    = None
wr_idu~_dst = None
wr_pc_addr = 0
addr_val   = 0
idu_adj    = 0


    addr_sel   = 
    data_sel   = 
    op1_sel    = 
    op2_sel    = 
    op_sel     = 
    wr_reg_sel = 
    wr_bus_dst = 
    flags_mask = 
    bus_rw     = 
    inc_dec    = 
    wr_idu_dst = 
    addr_val   =
    idu_adj    = 