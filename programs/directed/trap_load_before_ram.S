# trap_load_before_ram: the last word before the data RAM
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 4
# EXPECT trap
# EXPECT x5 = 0x0FFFF000
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	lui x5, 0x0FFFF
fault:	lw x1, 0(x5)
