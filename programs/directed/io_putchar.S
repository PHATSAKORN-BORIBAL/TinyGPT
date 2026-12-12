# io_putchar: PUTCHAR stores are visible on the I/O port; the EXIT store carries the exit code
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x5 = 0x48
# EXPECT x6 = 0x69
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT io_count = 3
# EXPECT io_sum = 0xB1
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, 0x48          # 'H'
	addi x6, x0, 0x69          # 'i'
	sw x5, 0(x30)
	sw x6, 0(x30)
done:	sw x0, 4(x30)
