# trap_store_to_imem: a store to address 0: the instruction memory is not data memory
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 4
# EXPECT trap
# EXPECT x5 = 0x55
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 0x55
fault:	sw x5, 0(x0)
