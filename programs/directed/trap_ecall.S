# trap_ecall: ECALL is not implemented: illegal instruction, no effect, pc stays
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 1
# EXPECT trap
# EXPECT x5 = 1
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 1
fault:	ecall
	addi x6, x0, 2
