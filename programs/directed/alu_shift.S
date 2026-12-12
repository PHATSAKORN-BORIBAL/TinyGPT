# alu_shift: shifts, set-less-than, logic and wrap-around arithmetic on edge-case values
# Expected final state, derived by hand (everything not listed is 0):
# EXPECT x5 = 0xFFFFFFFF
# EXPECT x6 = 1
# EXPECT x7 = 0x80000000
# EXPECT x8 = 0x80000000
# EXPECT x9 = 1
# EXPECT x10 = 0xFFFFFFFF
# EXPECT x11 = 0x10
# EXPECT x12 = 0x08000000
# EXPECT x13 = 0xF8000000
# EXPECT x14 = 1
# EXPECT x15 = 0
# EXPECT x16 = 1
# EXPECT x17 = 0
# EXPECT x18 = 1
# EXPECT x19 = 0xFFFFFFFE
# EXPECT x20 = 0x80000001
# EXPECT x21 = 0xFFFFF800
# EXPECT x22 = 0xFFFFF800
# EXPECT x23 = 0x80000001
# EXPECT x24 = 0x80000000
# EXPECT x25 = 0x7FFFFFFF
# EXPECT x26 = 0
# EXPECT x27 = 0x7FFFFFFF
# EXPECT x28 = 2
# EXPECT x29 = 33
# EXPECT x30 = 0x20000000
# EXPECT x31 = 0x10000000
# EXPECT io_count = 1
# EXPECT io_sum = 0
# EXPECT exit
	.option norvc
	.text
	lui  x30, 0x20000          # x30 = I/O base
	lui  x31, 0x10000          # x31 = data RAM base
	addi x5, x0, -1             # x5  = 0xFFFFFFFF
	addi x6, x0, 1              # x6  = 1
	lui  x7, 0x80000            # x7  = 0x80000000 (INT_MIN)
	sll  x8, x6, x5             # shift amount = x5 & 31 = 31      -> 0x80000000
	srl  x9, x7, x5             # 0x80000000 >> 31 logical          -> 1
	sra  x10, x7, x5            # 0x80000000 >> 31 arithmetic       -> 0xFFFFFFFF
	slli x11, x6, 4             # 1 << 4                            -> 0x10
	srli x12, x7, 4             # 0x80000000 >> 4                   -> 0x08000000
	srai x13, x7, 4             # arithmetic                        -> 0xF8000000
	slt  x14, x5, x6            # -1 < 1 signed                     -> 1
	sltu x15, x5, x6            # 0xFFFFFFFF < 1 unsigned           -> 0
	slti x16, x5, 0             # -1 < 0                            -> 1
	sltiu x17, x5, -1           # imm = 0xFFFFFFFF, not less than itself -> 0
	sltiu x18, x6, -1           # 1 < 0xFFFFFFFF                    -> 1
	xori x19, x6, -1            # 1 ^ 0xFFFFFFFF                    -> 0xFFFFFFFE
	sub  x20, x6, x7            # 1 - 0x80000000                    -> 0x80000001
	andi x21, x5, -2048         # 0xFFFFFFFF & 0xFFFFF800           -> 0xFFFFF800
	ori  x22, x0, -2048         # 0 | 0xFFFFF800                    -> 0xFFFFF800
	or   x23, x8, x6            # 0x80000000 | 1                    -> 0x80000001
	and  x24, x7, x5            # 0x80000000 & 0xFFFFFFFF           -> 0x80000000
	xor  x25, x5, x7            # 0xFFFFFFFF ^ 0x80000000           -> 0x7FFFFFFF
	add  x26, x5, x6            # -1 + 1 wraps                      -> 0
	addi x27, x7, -1            # INT_MIN - 1 wraps                 -> 0x7FFFFFFF
	addi x29, x0, 33
	sll  x28, x6, x29           # shift amount = 33 & 31 = 1        -> 2
	addi x0, x0, 5              # writes to x0 are discarded
done:	sw x0, 4(x30)              # EXIT
