# trap_fetch_past_imem: a jump to the first byte after the 16 KiB instruction memory (0x4000).
# A fetch outside the instruction memory returns 0x00000000, which is illegal.
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x1 = 0x4000
# EXPECT cause = 1
# EXPECT pc = 0x4000
# EXPECT trap
	.option norvc
	.text
	lui  x1, 0x4               # x1 = 0x00004000
	jalr x0, 0(x1)             # target 0x4000: aligned, so the fetch happens and finds nothing
