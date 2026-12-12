# mem_lanes: byte / halfword / word loads (sign and zero extension) and partial stores
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x5 = 0x89ABCDEF
# EXPECT x6 = 0xFFFFFFEF
# EXPECT x7 = 0xEF
# EXPECT x8 = 0xFFFFFFCD
# EXPECT x9 = 0xAB
# EXPECT x10 = 0xFFFFFF89
# EXPECT x11 = 0xFFFFCDEF
# EXPECT x12 = 0xCDEF
# EXPECT x13 = 0xFFFF89AB
# EXPECT x14 = 0x89AB
# EXPECT x15 = 0x89ABCDEF
# EXPECT x16 = 0x11223344
# EXPECT x17 = 0xAA
# EXPECT x18 = 0xBEEF
# EXPECT x19 = 0xBEEFAA44
# EXPECT x20 = 0xAAEFBEEF
# EXPECT x21 = 0x10000010
# EXPECT x22 = 0x89ABCDEF
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT mem[0x0] = 0x89ABCDEF
# EXPECT mem[0x4] = 0xAAEFBEEF
# EXPECT mem[0xC] = 0x89ABCDEF
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	li   x5, 0x89ABCDEF
	sw   x5, 0(x31)             # mem[0] = 0x89ABCDEF (bytes EF CD AB 89, little endian)
	lb   x6, 0(x31)             # 0xEF sign-extended
	lbu  x7, 0(x31)             # 0xEF
	lb   x8, 1(x31)             # 0xCD sign-extended
	lbu  x9, 2(x31)             # 0xAB
	lb   x10, 3(x31)            # 0x89 sign-extended
	lh   x11, 0(x31)            # 0xCDEF sign-extended
	lhu  x12, 0(x31)            # 0xCDEF
	lh   x13, 2(x31)            # 0x89AB sign-extended
	lhu  x14, 2(x31)            # 0x89AB
	lw   x15, 0(x31)
	li   x16, 0x11223344
	sw   x16, 4(x31)            # mem[1] = 0x11223344
	li   x17, 0xAA
	sb   x17, 5(x31)            # byte lane 1  -> 0x1122AA44
	li   x18, 0xBEEF
	sh   x18, 6(x31)            # upper half   -> 0xBEEFAA44
	lw   x19, 4(x31)
	sb   x17, 4(x31)            # byte lane 0  -> 0xBEEFAAAA
	sb   x17, 7(x31)            # byte lane 3  -> 0xAAEFAAAA
	sh   x18, 4(x31)            # lower half   -> 0xAAEFBEEF
	lw   x20, 4(x31)
	addi x21, x31, 16
	sw   x5, -4(x21)            # negative offset: address base+12
	lw   x22, 12(x31)
	lb   x0, 0(x31)             # a load into x0 changes nothing
done:	sw x0, 4(x30)              # EXIT
