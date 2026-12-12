// tb_directed: directed programs vs hand-derived expectations (see tb_diff.svh)
`timescale 1ns/1ps
`define TB_NAME tb_directed
`define TB_NAME_STR "tb_directed"
`define TB_DIR "build/directed"
`define TB_LIST "build/directed/list.txt"
`include "tb_diff.svh"
