# trap_bad_jalr_funct3: JALR with funct3 != 0 is reserved
# Expected final state, derived by hand (everything not listed is 0; the pc is the address of `fault`):
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT cause = 1
# EXPECT trap
# EXPECT x5 = 3
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 3
fault:	.word 0x00129067          # jalr-opcode word with funct3 = 1
