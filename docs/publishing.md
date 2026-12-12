# Publishing TinyGPT-RV to GitHub

Replace `<your-username>` with your GitHub user name.

## 1. Check the project locally first

```bash
cd TinyGPT-RV
make test            # must end with: ALL <n> TESTBENCHES PASSED
```

Needs `iverilog`, `python3` with `numpy`, `make`, a host `gcc` and the RISC-V bare-metal toolchain
(`sudo apt-get install iverilog python3-numpy gcc make gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf`).
Takes about two minutes on two CPU cores.

## 2. Create the repository

On GitHub: **New repository** -> name it `TinyGPT-RV` -> leave **Add README**, **.gitignore** and **license**
all **off** (the project has them) -> **Create repository**.

## 3a. Push with git

```bash
cd TinyGPT-RV
git init -b main
git add .
git status                      # build/, *.vvp, *.elf and tb/data/*.hex must NOT appear (see .gitignore)
git commit -m "Initial commit: TinyGPT-RV"
git remote add origin https://github.com/<your-username>/TinyGPT-RV.git
git push -u origin main
```

## 3b. Or upload through the web page

**Add file -> Upload files**, drag in the **contents** of the unzipped folder (including the hidden
`.github` and `.gitignore`; on macOS press Cmd+Shift+. in Finder to show hidden files) and commit.
The web uploader drops file permissions, which is why the Makefile calls `bash scripts/run_tests.sh`
and `bash scripts/build_gpt.sh` instead of running them directly.

## 4. Confirm that CI runs

Open the **Actions** tab. The workflow `CI` starts on the push and has three jobs:

| Job | What it does | Fails when |
|---|---|---|
| `test` | installs the tools, `make compile`, `make test` | any check or testbench fails, crashes, warns or runs zero checks |
| `lint` | installs Verilator, `make lint` | Verilator `-Wall` reports anything on the RTL |
| `gpt-full` | `make gpt-full`: the 8-name GPT run on the RTL (about 6 minutes of simulation) | the CPU's output differs from the host's |

**The workflow was written and its commands were run locally, but it has never been run on GitHub's
servers.** If the first run is red, open the failing step's log: the commands are the ones you can run
locally. A package name or version on the runner could differ from this sandbox.

## 5. Keep the claims accurate

* It is an RV32I **subset** plus M (45 instructions), single-cycle, **verified in simulation only**.
* It is not synthesised and not compliance-tested.
* Credit: the names dataset and the idea come from Andrej Karpathy's makemore / minimal-GPT work (MIT);
  the code here is new.
