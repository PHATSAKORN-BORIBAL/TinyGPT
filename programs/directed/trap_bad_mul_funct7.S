# trap_bad_mul_funct7: an OP-class word with funct7 = 2 is reserved
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 1
# EXPECT trap
# EXPECT x5 = 3
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 3
fault:	.word 0x045282B3          # like mul x5, x5, x5 but funct7 = 2
