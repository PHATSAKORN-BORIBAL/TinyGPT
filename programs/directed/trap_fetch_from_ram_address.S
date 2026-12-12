# trap_fetch_from_ram_address: the data RAM is not executable. A jump to its base address
# fetches from outside the instruction memory and traps as an illegal instruction.
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x1 = 0x10000000
# EXPECT cause = 1
# EXPECT pc = 0x10000000
# EXPECT trap
	.option norvc
	.text
	lui  x1, 0x10000           # x1 = data RAM base
	jalr x0, 0(x1)
