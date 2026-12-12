# branch_not_taken_misaligned: a branch that is not taken never checks its (misaligned) target
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x6 = 9
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	bne x0, x0, .+6
	addi x6, x0, 9
done:	sw x0, 4(x30)
