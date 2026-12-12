# branches: all six branch conditions on signed / unsigned boundary values; bit k of x10/x13 is set when branch k was NOT taken
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x5 = 0xFFFFFFFF
# EXPECT x6 = 1
# EXPECT x7 = 1
# EXPECT x8 = 0x80000000
# EXPECT x9 = 0x7FFFFFFF
# EXPECT x10 = 1194
# EXPECT x11 = 0
# EXPECT x12 = 3
# EXPECT x13 = 86
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, -1
	addi x6, x0, 1
	addi x7, x0, 1
	lui  x8, 0x80000
	lui  x9, 0x80000
	addi x9, x9, -1
	beq x6, x7, .+8       # taken (equal)
	ori  x10, x10, 1
	beq x5, x6, .+8       # not taken
	ori  x10, x10, 2
	bne x5, x6, .+8       # taken
	ori  x10, x10, 4
	bne x6, x7, .+8       # not taken (equal)
	ori  x10, x10, 8
	blt x5, x6, .+8       # taken: -1 < 1 signed
	ori  x10, x10, 16
	blt x6, x5, .+8       # not taken
	ori  x10, x10, 32
	bge x6, x5, .+8       # taken: 1 >= -1
	ori  x10, x10, 64
	bge x5, x6, .+8       # not taken
	ori  x10, x10, 128
	bge x6, x7, .+8       # taken (equal)
	ori  x10, x10, 256
	bltu x6, x5, .+8       # taken: 1 < 0xFFFFFFFF unsigned
	ori  x10, x10, 512
	bltu x5, x6, .+8       # not taken
	ori  x10, x10, 1024
	bgeu x5, x6, .+8       # taken
	ori  x13, x13, 1
	bgeu x6, x5, .+8       # not taken
	ori  x13, x13, 2
	bltu x6, x7, .+8       # not taken (equal)
	ori  x13, x13, 4
	blt x8, x9, .+8       # taken: INT_MIN < INT_MAX signed
	ori  x13, x13, 8
	bltu x8, x9, .+8       # not taken: 0x80000000 < 0x7FFFFFFF is false unsigned
	ori  x13, x13, 16
	bge x9, x8, .+8       # taken
	ori  x13, x13, 32
	bgeu x9, x8, .+8       # not taken: 0x7FFFFFFF >= 0x80000000 is false unsigned
	ori  x13, x13, 64
	addi x11, x0, 3
	1:
	addi x12, x12, 1
	addi x11, x11, -1
	bne  x11, x0, 1b            # backward branch: loops 3 times
	beq  x0, x0, .+8            # compares x0 with x0: taken
	ori  x10, x10, 2047         # must be skipped
done:	sw x0, 4(x30)              # EXIT
