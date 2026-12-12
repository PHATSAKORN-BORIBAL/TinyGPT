# trap_after_stores: stores before the trap stay; the trapping store is dropped
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 3
# EXPECT trap
# EXPECT x5 = 0x1234
# EXPECT x6 = 0x777
# EXPECT mem[0x0] = 0x1234
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 0x234
	lui x5, 1
	addi x5, x5, 0x234
	sw x5, 0(x31)
	addi x6, x0, 0x777
fault:	sw x6, 2(x31)
