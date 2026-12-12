# muldiv: all eight M-extension operations including the division special cases
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x1 = 0xEDB6DB6E
# EXPECT x2 = 0xFFFFFFFE
# EXPECT x3 = 2
# EXPECT x4 = 0x12492492
# EXPECT x5 = 7
# EXPECT x6 = 0xFFFFFFFD
# EXPECT x7 = 0x80000000
# EXPECT x8 = 0xFFFFFFFF
# EXPECT x9 = 0
# EXPECT x10 = 0x7FFFFFFF
# EXPECT x11 = 0xFFFFFFEB
# EXPECT x12 = 0
# EXPECT x13 = 0x40000000
# EXPECT x14 = 0xFFFFFFFE
# EXPECT x15 = 0xFFFFFFFF
# EXPECT x16 = 0xFFFFFFFF
# EXPECT x17 = 3
# EXPECT x18 = 1
# EXPECT x19 = 0xFFFFFFFE
# EXPECT x20 = 1
# EXPECT x21 = 0
# EXPECT x22 = 0xFFFFFFFD
# EXPECT x23 = 0x24924924
# EXPECT x24 = 1
# EXPECT x25 = 0x80000000
# EXPECT x26 = 0
# EXPECT x27 = 0xFFFFFFFF
# EXPECT x28 = 0xFFFFFFFF
# EXPECT x29 = 7
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0xFFFFFFFD
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 7
	addi x6, x0, -3
	lui  x7, 0x80000            # INT_MIN
	addi x8, x0, -1
	addi x9, x0, 0
	lui  x10, 0x80000
	addi x10, x10, -1           # INT_MAX
	mul    x11, x5, x6          #  7 * -3 = -21
	mulh   x12, x6, x8          # (-3 * -1) >> 32 = 0
	mulh   x13, x7, x7          # 2^62 >> 32 = 0x40000000
	mulhu  x14, x8, x8          # (2^32-1)^2 >> 32 = 0xFFFFFFFE
	mulhsu x15, x8, x8          # -1 * (2^32-1) = -2^32+1 -> high word -1
	mulhsu x16, x6, x5          # -3 * 7 = -21 -> high word -1
	mulhu  x17, x7, x5          # 2^31 * 7 >> 32 = 3
	mul    x18, x10, x10        # (2^31-1)^2 low word = 1
	div    x19, x5, x6          #  7 / -3 = -2 (towards zero)
	rem    x20, x5, x6          #  7 % -3 = 1 (sign of the dividend)
	div    x21, x6, x5          # -3 / 7 = 0
	rem    x22, x6, x5          # -3 % 7 = -3
	divu   x23, x6, x5          # 0xFFFFFFFD / 7 = 613566756 = 0x24924924
	remu   x24, x6, x5          # remainder 1
	div    x25, x7, x8          # INT_MIN / -1 = INT_MIN (overflow case)
	rem    x26, x7, x8          # INT_MIN % -1 = 0
	div    x27, x5, x9          # x / 0 = all ones
	divu   x28, x5, x9          # x / 0 = all ones
	rem    x29, x5, x9          # x % 0 = x
	remu   x31, x6, x9          # x % 0 = x  (overwrites the RAM base, fine for this test)
	div    x1, x7, x5           # -2^31 / 7 = -306783378
	rem    x2, x7, x5           # remainder -2
	remu   x3, x7, x5           # 2^31 % 7 = 2
	divu   x4, x7, x5           # 2^31 / 7 = 306783378 = 0x12492492
done:	sw x0, 4(x30)              # EXIT
