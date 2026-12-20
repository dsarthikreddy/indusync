# Official RV32I architecture tests

The workflow runs the 38 source files in `riscv-test-suite/rv32i_m/I/src`
from upstream revision `9bceaf5c02fa1131625bc6228b834e9e884c5801`. It
enables the declared cases in each file, compiles the same ELF for Spike
and both RTL CPU modes, and compares the memory signatures word for word.
The adapter supplies simulation memory, the linker layout, and a completion
signal. All testing takes place in GitHub Actions.

Open **Actions → Official RV32I architectural tests → Run workflow**.
When the run finishes, download **rv32i-architecture-results** and open
`pass-fail.tsv`. **PASS** means that the CPU reached the completion signal
and every signature word matched Spike. **FAIL** gives the first differing
word or a simulation error. **ERROR** means the reference test could not
be prepared or completed.

This is the aligned integer suite from the official repository's legacy
3.x framework. Privileged tests, exception handling and current ACT4
certification are outside this run. A test filename identifies the
instruction family under test. A mismatch can also result from a shared
operation such as a branch or a signature store.
