### LD r,n  —  00 rrr 110   (rrr ≠ 110; 0x36 is LD (HL),n)
M-cycles: 2

M2   Z <- mem[PC], PC <- PC+1
    addr_sel   = PC
    inc_dec    = INC
    wr_bus_dst = Z

M3 / M1   r <- Z, IR <- mem[PC], PC <- PC+1
    addr_sel   = PC
    inc_dec    = INC
    wr_bus_dst = 0
    op1_sel    = Z
    op2_sel    = 0
    op_sel     = ADD
    wr_r_sel   = rrr
    wr_bus_dst = IR
    flags_mask = 0000

### ADD HL, rr  —  00 rr 1001   
M-cycles: 2

M2   L <- L + lsb_rr
    addr_sel      = 0
    op1_sel       = L
    op2_sel       = r16_LSB(rr)
    op_sel        = ADD
    wr_r_sel      = L
    flags_mask    = 0b0111
    bus_rw        = 0

M3 / M1   H <- H + msb_rr, IR <- mem[PC], PC <- PC + 1
    addr_sel      = PC
    inc_dec       = INC
    op1_sel       = H
    op2_sel       = r16_MSB(rr)
    op_sel        = ADC
    wr_r_sel      = H
    wr_bus_dst    = IR
    flags_mask    = 0b0111
    bus_rw        = R


### PUSH rr  —  11 rr 0101
M-cycles: 4

M2  SP <- SP - 1
    addr_sel      = SP
    bus_rw        = 0
    inc_dec       = DEC
    wr_idu_dst    = SP

M3  SP <- SP - 1, mem[SP] <- rr_lsb
    addr_sel      = SP
    data_sel      = r16stk_msb(rr)
    bus_rw        = W
    inc_dec       = DEC
    wr_idu_dst    = SP

M4  SP <- SP, mem[SP] <- rr_lsb
    addr_sel      = SP
    data_sel      = r16stk_lsb(rr)
    bus_rw        = W
    inc_dec       = 0

M5/M1  PC <- PC + 1, IR <- mem[PC], PC <- PC + 1
    addr_sel    = PC
    wr_bus_dst  = IR
    bus_rw      = R
    inc_dec     = INC
    wr_idu_dst  = PC


### POP rr  —  11 rr 0001
M-cycles: 3

M2  SP <- SP + 1, Z <- mem[SP]
    addr_sel    = SP
    wr_bus_dst  = Z
    inc_dec     = INC
    wr_idu_dst  = SP

M3  SP <- SP + 1, W <- mem[SP]
    addr_sel      = SP
    wr_bus_dst    = W
    inc_dec       = INC
    wr_idu_dst    = SP

M4/M1  PC <- PC + 1, IR <- mem[PC], PC <- PC + 1, rr <- WZ
    addr_sel    = PC
    wr_w        = 0
    wr_bus_dst  = IR
    inc_dec     = INC
    wr_r16_dst  = r16stk(rr)
    wr_idu_dst  = PC


### LD r,r'  —  01 rrr rrr'  
M-cycles: 1

M2/M1   r <- r', PC <- PC+1, IR <- mem[PC]
    addr_sel      = PC
    inc_dec       = INC
    op1_sel       = rrr'
    op2_sel       = 0
    op_sel        = ADD
    wr_r_sel      = rrr
    wr_bus_dst    = IR
    flags_mask    = 0000

### ALU r,r'  —  10 ooo rrr  (ADD, SUB, ...)
M-cycles: 1

M2/M1   A <- A + r, PC <- PC+1, IR <- mem[PC]
    addr_sel      = PC
    inc_dec       = INC
    op1_sel       = A
    op2_sel       = rrr
    op_sel        = ooo
    wr_r_sel      = A if ooo /= CP else 0
    wr_bus_dst    = IR

### INC rr  —  00 rr 0011 
M-cycles: 1

M2  rr <- rr + 1
    addr_sel   = rr
    op_sel     = NOP
    inc_dec    = INC
    wr_idu_dst = rr

M3/M1   PC <- PC+1, IR <- mem[PC]
    addr_sel   = PC
    wr_bus_dst = IR
    inc_dec    = INC
    wr_idu_dst = PC


### JC cc, e  —  001 cc 000 
M-cycles: 2 if cc_check = 0
M-cycles: 3 if cc_check = 1

M2  PC <- PC+1, Z <- mem[PC], cc_check
    addr_sel   = PC
    cc_check   = flag(cc)
    wr_bus_dst = Z
    inc_dec    = INC 

if cc_check = 1:
M3  W <- adj PCH, Z <- PCL + Z
    addr_sel   = PCH
    bus_sel    = ALU    # why in geekio though
    wr_bus_dst = 0
    op1_sel    = Z
    op2_sel    = PCL
    op_sel     = ADD
    wr_r_sel   = Z
    flags_mask = 000
    bus_rw     = 0
    idu_adj    = 1
    wr_idu_dst = W


M4/M1  PC <- WZ+1, Z <- mem[PC], 
    addr_sel   = WZ
    wr_bus_dst = IR
    bus_rw     = R
    inc_dec    = INC
    idu_adj    = 0
    wr_idu_dst = PC

else:  #cc_check = 0
M3/M1: PC <- PC+1, IR <- mem[PC]
    addr_sel   = PC
    wr_bus_dst = IR
    wr_bus_dst = IR 
    inc_dec    = INC


### IE - 111111001

M2  PC <- PC+1, IR <- mem[PC], IME <- 1
    addr_sel   = PC
    inc_dec    = INC
    ime        = 1
