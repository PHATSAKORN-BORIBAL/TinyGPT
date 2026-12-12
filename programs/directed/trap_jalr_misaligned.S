# trap_jalr_misaligned: JALR to address 2: no link written
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 2
# EXPECT trap
# EXPECT x5 = 2
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 2
fault:	jalr x1, 0(x5)
