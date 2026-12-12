# trap_bad_shift: SLLI with a non-zero funct7 is reserved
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
fault:	.word 0x02129293          # slli x5, x5, 1 with funct7 = 1
