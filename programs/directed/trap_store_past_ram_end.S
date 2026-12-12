# trap_store_past_ram_end: the first byte after the 64 KiB data RAM
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 4
# EXPECT trap
# EXPECT x5 = 0x10010000
# EXPECT x6 = 9
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	lui x5, 0x10010
	addi x6, x0, 9
fault:	sw x6, 0(x5)
