# trap_jal_misaligned: JAL to a target that is not 4-byte aligned: no link written, pc stays
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 2
# EXPECT trap
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
fault:	jal x1, .+6
	addi x5, x0, 1
