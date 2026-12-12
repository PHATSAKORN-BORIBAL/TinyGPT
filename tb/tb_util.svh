// -----------------------------------------------------------------------------
// tb_util.svh - shared self-checking helpers for the TinyRV32 testbenches.
//
// `include this INSIDE a testbench module. It provides:
//   tb_begin(name)           start a testbench (resets the counters)
//   check_eq(what, got, exp) compare two values with !== (so X/Z never match)
//   check_true(what, cond)   cond must be exactly 1
//   tb_end()                 print the summary and finish
//   rnd32()                  deterministic xorshift32 pseudo-random numbers
//
// Output contract (relied on by scripts/run_tests.sh):
//   * every failed check prints a line starting with "[FAIL]"
//   * the last line before finishing is "RESULT: PASS" or "RESULT: FAIL"
//   * a testbench that ran zero checks FAILS, so an empty testbench cannot pass
//   * a failing testbench ends with $fatal, giving vvp a non-zero exit status
//   * run with +verbose to also print every passing check
// -----------------------------------------------------------------------------

  integer      tb_checks   = 0;
  integer      tb_failures = 0;
  logic        tb_verbose  = 1'b0;
  string       tb_name     = "tb";
  logic [31:0] rng_state   = 32'h1BAD_C0DE;

  task automatic tb_begin(input string name);
    tb_name     = name;
    tb_checks   = 0;
    tb_failures = 0;
    tb_verbose  = $test$plusargs("verbose");
  endtask

  task automatic check_eq(input string what,
                          input logic [31:0] got,
                          input logic [31:0] expected);
    tb_checks = tb_checks + 1;
    if (got !== expected) begin
      tb_failures = tb_failures + 1;
      $display("[FAIL] %s: %s: got 0x%08h, expected 0x%08h", tb_name, what, got, expected);
    end else if (tb_verbose) begin
      $display("[pass] %s: %s = 0x%08h", tb_name, what, got);
    end
  endtask

  task automatic check_true(input string what, input logic cond);
    tb_checks = tb_checks + 1;
    if (cond !== 1'b1) begin
      tb_failures = tb_failures + 1;
      $display("[FAIL] %s: %s: condition is not true", tb_name, what);
    end else if (tb_verbose) begin
      $display("[pass] %s: %s", tb_name, what);
    end
  endtask

  task automatic tb_end;
    $display("==== %s: %0d checks, %0d failures ====", tb_name, tb_checks, tb_failures);
    if (tb_failures == 0 && tb_checks > 0) begin
      $display("RESULT: PASS");
      $finish;
    end else begin
      $display("RESULT: FAIL");
      $fatal(1, "%s FAILED", tb_name);
    end
  endtask

  // Deterministic pseudo-random generator (xorshift32). Independent of the
  // simulator's $urandom so results are reproducible everywhere.
  function automatic logic [31:0] rnd32();
    rng_state = rng_state ^ (rng_state << 13);
    rng_state = rng_state ^ (rng_state >> 17);
    rng_state = rng_state ^ (rng_state << 5);
    return rng_state;
  endfunction
