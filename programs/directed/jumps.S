# jumps: JAL, JALR (including bit 0 of the target), LUI, AUIPC, a backward JAL, link values
# Expected final state, derived by hand from the byte addresses in the comments (everything not listed is 0):
# EXPECT x1 = 0x0C
# EXPECT x2 = 0x14
# EXPECT x3 = 0x1018
# EXPECT x4 = 0xFFFFEFFF
# EXPECT x6 = 0xFFFFF024
# EXPECT x7 = 0x35
# EXPECT x8 = 0x30
# EXPECT x9 = 5
# EXPECT x11 = 0x48
# EXPECT x12 = 0x40
# EXPECT x14 = 3
# EXPECT x15 = 3
# EXPECT x16 = 0x5C
# EXPECT x17 = 1
# EXPECT x18 = 0x68
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # 0x00
	lui  x31, 0x10000          # 0x04
	jal  x1, .+12              # 0x08  -> 0x14, link 0x0C
	addi x5, x0, 99            # 0x0C  skipped
	addi x5, x0, 98            # 0x10  skipped
	auipc x2, 0                # 0x14  x2 = 0x14
	auipc x3, 1                # 0x18  x3 = 0x18 + 0x1000
	lui  x4, 0xFFFFF           # 0x1C  x4 = 0xFFFFF000
	addi x4, x4, -1            # 0x20  x4 = 0xFFFFEFFF
	auipc x6, 0xFFFFF          # 0x24  x6 = 0x24 - 0x1000 (mod 2^32)
	addi x7, x0, 0x35          # 0x28
	jalr x8, 0(x7)             # 0x2C  target = 0x35 with bit 0 cleared = 0x34, link 0x30
	addi x5, x0, 77            # 0x30  skipped
	addi x9, x0, 5             # 0x34
	addi x11, x0, 0x48         # 0x38
	jalr x12, -4(x11)          # 0x3C  target 0x44, link 0x40
	addi x5, x0, 55            # 0x40  skipped
	jal  x0, .+8               # 0x44  -> 0x4C, x0 is not written
	addi x5, x0, 44            # 0x48  skipped
	addi x14, x14, 1           # 0x4C  loop body
	addi x15, x0, 3            # 0x50
	bne  x14, x15, .-8         # 0x54  back to 0x4C until x14 == 3
	jal  x16, .+12             # 0x58  -> 0x64, link 0x5C
	addi x17, x17, 1           # 0x5C  reached by the backward jump
	jal  x0, .+12              # 0x60  -> 0x6C
	jal  x18, .-8              # 0x64  backward to 0x5C, link 0x68
	addi x5, x0, 33            # 0x68  never executed
done:	sw x0, 4(x30)              # 0x6C  EXIT
