# Project guidance

## Read first

Read [DESIGN.md](./DESIGN.md) before changing parsing, solving, result semantics,
or the public interface. It records the agreed requirements and remaining
verification gaps. Confirm decisions that change scope and update the design
when they are agreed.
Read [GLOSSARY.md](./GLOSSARY.md) before changing domain terminology.

## Invariants

- Treat input as simultaneous constraints; retain repeated left-hand variables.
- Treat identifiers as opaque, case-sensitive names, including `_x` and `_y`.
- Use exact arithmetic throughout solving; preserve rational results.
- Keep unique, finite multiple, infinitely underdetermined, inconsistent, and
  unknown-variable outcomes distinct according to the agreed interface.
- Solve over complex numbers with rational coefficients. Preserve exact
  algebraic-root definitions; never substitute floating-point approximations.
- Parse input as data with source-located diagnostics; never evaluate it as Pike.
- Keep parsing and solving independent of file access and console output.

## Code quality and commits

- Keep all code well structured, with cohesive classes and functions and clear
  responsibilities.
- Keep code well documented: document public interfaces, assumptions, and error
  behavior; use concise comments to explain non-obvious algorithms and decisions.
- Use Pike features such as classes, enums, mappings, multisets, and arrays where
  they fit the problem.
- Use strong, precise types wherever possible, including function parameters,
  return values, and collection element, key, and value types.
- Group changes into logical, focused commits. Give each commit a descriptive
  message explaining what changed and why.

## Project layout

- Put module implementation code in `modules/` and tests in `tests/`.
- Use root-level `test.pike` as the test entry point. Spawn the current Pike
  interpreter with the local `modules/` path taking precedence over inherited
  module paths. Resolve paths relative to the script, and propagate test failures
  as a nonzero exit status.

## Implementation workflow

1. Inspect the current implementation and available test tooling before editing.
2. Implement the smallest agreed milestone. Keep internal algebra and elimination
   details behind the public parse/solve interface.
3. Add focused behavioral tests for the change. Use exact expected fractions and
   include failure cases; do not infer expected answers from the solver itself.
4. Run the relevant tests and report the command and outcome. When introducing
   the first runnable test harness, document its verified invocation here.
5. Update directly affected interface and requirements documentation.

Preserve [equations.txt](./equations.txt) as the supplied acceptance fixture.
Put small synthetic cases in tests rather than altering the corpus. Follow the
verification criteria in [DESIGN.md](./DESIGN.md) when validating the full sample.

## Verified validation commands

- `pike test.pike`: all Pike behavioral tests using local modules; also verified from
  outside the project working directory.
- `pike tests/verify_corpus.pike --check`: independently recompute and check the
  exact corpus fixture using only Pike, without production solver helpers.
- `pike -M modules tests/benchmark.pike`: non-gating timing measurements.

Implementation files use `#pragma strict_types`. Pike 8 declares GMP arithmetic
operator results as `mixed`; narrow `[object(Gmp.mpq)]` assertions at arithmetic
expressions preserve the known exact type without converting through floats.
