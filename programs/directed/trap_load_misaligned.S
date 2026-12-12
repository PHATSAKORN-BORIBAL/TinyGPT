# trap_load_misaligned: LW at an address with bit 0 set; the destination is not written
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 3
# EXPECT trap
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
fault:	lw x1, 1(x31)
