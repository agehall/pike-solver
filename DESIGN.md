# Pike equation solver

## Status and goal

This records the implemented requirements, including constraint-dependent
simplification and [native exact polynomial solving](#native-exact-polynomial-systems)
over complex numbers, with rational and exact algebraic results.
The goal is a Pike module that parses equations such as those in
[equations.txt](./equations.txt) and solves for a caller-selected variable.
See [GLOSSARY.md](./GLOSSARY.md) for agreed domain terms.

## Implemented decisions

- Accept general linear expressions on both sides of an equation.
- Accept integer literals and rational coefficients; return exact rational or
  algebraic values over the complex solution domain. Decimal and complex input
  literals and approximate output remain outside scope.
- Interpret every equation as part of one simultaneous system. Contradictions
  anywhere make the system inconsistent, regardless of the target.
- Parse an immutable system once and support repeated individual target queries.
  Incremental library constraints, batch library queries, and parametric solutions
  are deferred. CLI edits rebuild immutable systems through the parse interface.
- Use the supplied sample as the initial performance baseline. Measure before
  setting numerical time or memory limits.
- Target Pike 8.0 on macOS and Linux; GMP is an allowed runtime requirement.
  The local runtime is Pike 8.0.1956; exact `Gmp.mpq` division and numerator/
  denominator access were verified. Linux runtime behavior is not yet verified.
- Deliver a library, tests, interface documentation, and an interactive CLI.
  Input comments and full symbolic explanation traces remain outside scope.
- Name the module `LinearEquations`. Parsing returns a `System` object; solving
  returns a typed `SolveResult` with an enum status.
- A unique result exposes a project-owned rational object. `MULTIPLE` exposes
  every distinct finite alternative as rational or algebraic-root objects;
  other results have no value. Keep GMP objects private.
- Fail fast on invalid input with typed, source-located errors.
- Use ASCII identifiers and equations separated by LF, CRLF, or `;`, allowing
  mixtures and a final equation without a separator. Ignore empty statements
  and spaces/tabs between tokens; reject input without any equation.
- Retain names even when coefficients cancel. Unknown targets take precedence
  over system inconsistency.
- Accept polynomial expressions that expand and cancel to a linear equation.
  Rejecting every intermediate variable multiplication is too restrictive.
- Simplify retained nonlinear constraints using uniquely determined values from
  linear constraints, repeating as new linear constraints emerge. Include
  variable divisors, such as `x/y=1` alongside `y=2`.
- Check linearity after simplifying the difference between both sides.
  Solve residuals through exact polynomial elimination; retain divisor domains
  through private inverse constraints instead of clearing them unsafely.
- Enforce simplification safety budgets with typed resource-limit errors.
  Establish numerical budgets from measurements before finalizing them.
- Accept an optional public `Budget` policy when parsing a system. It supports
  constructor-configurable positive resource limits and overridable check hooks.
  The same injected policy covers parsing and solving, with independent usage
  counters per system and phase; omitted budgets preserve the defaults.
- Support an optional resolution observer when querying a target. Report exact
  values in discovery order for its normalized connected group, only after
  whole-system consistency succeeds. Replay this order on cached queries.

The requirements interview is complete. Numerical safety budgets remain a
measurement-dependent implementation task, not permission for unlimited work.

## What the sample requires

The supplied file contains 1,606 equations over 1,816 distinct variables:

| Form | Count | Example |
| --- | ---: | --- |
| Constant | 244 | `GTHWTK_x=11786` |
| Offset | 650 | `VCHHBB_x=QTQKK_x-319` |
| Midpoint | 712 | `NHQPG_x=(GBP_x+JHCJ_x)/2` |

There are 1,232 distinct left-hand variables, of which 366 appear on the left
more than once. Another 584 variables appear only on the right. The undirected
variable graph has four connected groups, containing 750, 750, 158, and 158
variables.

Consequences:

- Equations are simultaneous constraints, not assignments. Repeated left-hand
  variables must retain every constraint, not overwrite a mapping entry.
- Solving must work backwards as well as forwards: `x=y+3` and `x=10` imply
  `y=7`. Input order must not affect the mathematical result.
- `_x` and `_y` are ordinary parts of case-sensitive identifiers. Their apparent
  coordinate meaning must not be built into the solver.
- There are fewer equations than variables. If consistent, the complete sample
  cannot uniquely determine every variable; individual targets may still have
  unique values. Consistency and target uniqueness need actual elimination.

## Core requirements

1. Accept a text block containing equations separated by LF, CRLF, or `;`, with
   optional whitespace around tokens and no required trailing separator.
2. Support identifiers, integer literals, parentheses, unary `+`/`-`, binary
   `+`, `-`, `*`, `/`, and exactly one `=` per equation.
3. Accept polynomial and rational expressions on either side, not just assignments.
4. Compute exact rational and algebraic values; never truncate division or
   introduce floating-point tolerances.
5. Distinguish unique, finite multiple, infinite, inconsistent, and unknown
   target outcomes.
6. Report invalid syntax, established division by zero, and resource exhaustion
   explicitly; inability to finish a bounded calculation is not a mathematical result.
7. Leave file access to the caller. Parsing and solving are library operations
   without console output or mutable process-global state.

Non-goals: inequalities, complex coefficient literals, functions, exponentiation
syntax, implicit multiplication, units, equation discovery,
and returning a full parametric solution. Decimal literals, comments, and full
step-by-step algebraic explanations can be considered separately.

## Parsing and linearity

Use a small tokenizer and recursive-descent parser with this grammar:

```text
input      := [ separators ] equation { separators equation } [ separators ] EOF
separators := separator { separator }
separator  := LF | CRLF | ";"
equation   := expression "=" expression
expression := term { ("+" | "-") term }
term       := unary { ("*" | "/") unary }
unary      := ("+" | "-") unary | primary
primary    := INTEGER | IDENTIFIER | "(" expression ")"
INTEGER    := [0-9]+
IDENTIFIER := [A-Za-z_][A-Za-z0-9_]*
```

Binary operators at the same precedence are left-associative. Newlines and
semicolons delimit equations, including inside parentheses; they do not continue
expressions. Spaces and tabs between tokens are insignificant. Reject trailing tokens,
empty input, missing operands, and additional equality signs with source
locations. Preserve physical line and column positions when ignoring empty
statements; semicolons advance the column, not the line. Library input contains
equations only, never CLI commands or quoted filenames.

Normalize intermediate expressions to sparse polynomials with exact rational
coefficients. Expand products and combine identical monomials, removing zero
coefficients. Only check the surviving polynomial degree after subtracting the
right-hand side from the left-hand side.

Thus `x*x-x*x+x=3`, `(x+1)*(x-1)-x*x=2*y`, and `x*x=x*x+x-3` are accepted;
`x*x+x=3` uses the polynomial fallback and has two exact algebraic values.

Normalize constant-divisor arithmetic immediately. Accept
`x/(y*y-y*y+2)=1`; report division by zero for `x/(y-y)=1`. Retain operations
around variable divisors until established values make them constant or the
polynomial fallback encodes their nonzero domains. `x/x=1` has infinitely many
defined values; `x*x/x=1` uniquely determines `x=1`, excluding zero.
Validate each division before simplifying its enclosing expression, including
one multiplied by zero. A divisor becoming zero after linear-value substitution raises
`division_by_zero` at the original `/`, rather than returning `INCONSISTENT`.
Never use Pike evaluation to parse input.

Once all higher-degree terms cancel or are removed by substitution, the
complete equality has an affine form:

```text
constant + sum(coefficients[variable] * variable)
```

Move its constant term to the right to produce a row
`sum(a_i * variable_i) = b`. Keep the set of identifiers from the original
tokens even when normalization cancels them; `x-x=0` mentions a known but
undetermined variable.

Polynomial expansion can grow rapidly even when the final expression is
linear. Establish documented safety budgets through measurements, covering
intermediate expression growth and parsing depth. Exceeding a budget raises
`resource_limit`; it must not return a partial polynomial or a mathematical
result status.

## Solver strategy

Use exact sparse Gaussian elimination for each linear stage. Substitution alone
cannot reliably handle cycles, reverse constraints, or multiple constraints
defining the same variable.

1. Parse every equation, retaining source locations, nonlinear polynomials, and
   operations around unresolved divisors. Do not retain trees for pure polynomial
   arithmetic; normalize those expressions eagerly.
2. Build variable-connected groups from normalized nonzero coefficients and
   retained expression dependencies, including divisors.
   Handle constant-only rows separately: `0=0` is redundant; `0=1` contradicts.
   Identifiers eliminated by normalization remain known.
3. Reduce each group with sparse row operations and exact rational arithmetic.
   Select pivots deterministically and discard coefficients that become zero.
   Dependent rows are valid; contradictory rows make the system inconsistent.
4. Use reduced row-echelon form, or equivalent back-substitution, to determine
   target uniqueness. A free target is undetermined. A pivot target is unique
   only when its final expression contains no free-variable terms.
5. Substitute only uniquely determined values into retained equations. If more
   equations become affine, add their linear rows and repeat elimination.
   Keep earlier rows, so every substituted value remains enforced.
6. If residual constraints remain, use exact polynomial elimination with guarded
   inverse variables. Determine whether the target projection has one, finitely
   many, or infinitely many complex values.
7. Cache completed staged reductions globally and polynomial fallback results
   per target. A new polynomial target can require additional bounded work;
   repeating a completed query does not. Query order must not change results.

Confirmed consistency policy: every query concerns the entire supplied system.
A contradiction in any group returns `inconsistent`, even if the target belongs
to another group. This avoids returning a value as though all constraints were
satisfied. After validating the target name, check this global consistency
before reporting a target value or lack of uniqueness.

Use arbitrary-precision integers and reduced rationals with a positive
denominator. `Gmp.mpq` was verified on the local Pike runtime:
`Gmp.mpq(3)/Gmp.mpq(2)` yields `3/2`, with `->num()` and `->den()` yielding
`3` and `2`. Keep the representation private so the interface does not depend
on GMP objects. Sparse elimination can become dense, and rational numerators can grow.
Measure the sample before promising latency or memory limits. Resource limits
must produce an explicit error, never a partial answer.

## Agreed module interface

Expose one small interface; keep tokenization, affine forms, graph grouping,
pivoting, and caches inside its implementation.

Usage (also covered by the tests):

```pike
LinearEquations.System system = LinearEquations.parse("x=y+3\nx=10");
LinearEquations.SolveResult result = system->solve("y");
```

`parse(text, budget)` optionally accepts a `LinearEquations.Budget` instance.
Its `check(resource, used, phase, line, column)` method is overridable for custom
accounting or cancellation; standard checks throw `resource_limit`. Custom
exceptions propagate unchanged. The system retains the policy for lazy
reduction, but private counters start fresh per parse and reduction attempt.
All stages and substitutions in an attempt share its cumulative allowance.
Cached queries do not consume reduction work or invoke its hooks.

Constructor configuration is copied, uses the resource names documented in
[README.md](./README.md), and rejects unknown names or nonpositive limits with
standard Pike errors. Custom policy state can be shared intentionally; resource
usage counters are never stored on that reusable policy.

Here `LinearEquations` denotes the module; `system` is an object. Use `->` for
object member access and named mapping entries, reserving `.` for constant
lookup.

`parse` returns an immutable `System` retaining every equation. `solve` returns
a typed `SolveResult` object with an enum-valued `status` and a `value` that is
either a project-owned rational object or `0`:

| Status | Value | Meaning |
| --- | --- | --- |
| `UNIQUE` | Rational object | Same target value in every solution |
| `MULTIPLE` | `0` | Complete finite list in `values`, at least two |
| `UNDERDETERMINED` | `0` | Infinitely many possible target values |
| `INCONSISTENT` | `0` | No simultaneous solution exists |
| `UNKNOWN_VARIABLE` | `0` | Target never appeared in the input |

For `UNIQUE`, `result->value->numerator` and `result->value->denominator`
are arbitrary-precision integers forming a reduced fraction with positive
denominator. Zero is represented by a rational object containing `0/1`, not
the absent-value sentinel `0`; integer answers have denominator `1`.
For `MULTIPLE`, `values` contains detached `Rational` or `AlgebraicRoot`
objects; it is empty otherwise. Both value types support exact `format()`.

Parse/solve validation failures use a documented error type carrying a stable code,
message, and 1-based line and column for parsing/validation errors. Stable codes:
`syntax_error` and `division_by_zero`. Parsing,
simplification, or solve-time resource limits use `resource_limit`, not a
mathematical status; include a source location when attributable to input.
Surviving nonlinear expressions and unresolved divisors use the polynomial
fallback during `solve`; they no longer raise `nonlinear_expression`.
A known zero divisor still fails during parsing.
Mathematical non-uniqueness and
inconsistency are normal results rather than exceptions. Empty input is a
`syntax_error`. An unknown target takes precedence over mathematical statuses.

### Resolution observation and interactive CLI

`system->solve(name, on_resolved)` optionally accepts a
`function(string, LinearEquations.Rational:void)` observer. Elimination records
unique-value discoveries by normalized variable group. Only after successful
whole-system consistency checking and handling every retained constraint does
`System` replay the target group's
discoveries, passing detached exact values. Unknown names and inconsistent
systems or failed reductions emit no events; a known but underdetermined target can have resolved
neighbors. Names canceled from all constraints have no group events.
Preserve the original normalized dependency graph through substitutions, and
record each variable only on its first discovery across stages.
The polynomial fallback records the queried target if it is uniquely resolved,
not each alternative algebraic root. Its completed trace is cached per target;
other target queries can have different polynomial discovery sequences.

The order describes the actual reduction algorithm, not a minimal causal chain
or a proof. Cached queries replay it without repeating elimination or budget
checks. Observer exceptions propagate unchanged and cannot publish partial
mathematical answers; the complete reduction cache remains valid.

The separate CLI adapter lives in `modules/LinearEquationsCLI.pike`, launched by
root-level `solve.sh [--debug] [FILE]`. It reads files and handles console output;
the equation module remains independent of both. Interactive commands are
`load FILE`, `solve VARIABLE`, `list`, `remove ID`, `replace ID EQUATION`,
`clear`, `debug [on|off]`, `help`, and `quit`.

`solve X,Y,Z` runs individual queries in the supplied order, preserving duplicate
targets, exact output, diagnostics, and debug traces as separate commands would.
Allow whitespace around commas; reject empty targets or whitespace within a name
before querying any target. Mathematical outcomes do not stop the list. Solver
exceptions stop batch input; terminal input continues with the remaining targets.
The library's single-target interface is unchanged.

Raw equation statements append simultaneous constraints, retaining duplicates.
Reparse the accumulated text into an immutable system; no incremental library
interface is introduced. Batch contiguous equation statements until a command or EOF
so large equation files are parsed once. Validate terminal equations immediately.
Keep original source paths, physical line numbers, and column offsets when
combining constraints. Each equation has its own ID even on a shared physical line.

`list` displays nonblank equations with stable positive session IDs, assigned in
source order only after parsing succeeds. IDs are never reused, including after
`clear` or `load`; removal never renumbers surviving equations. `remove ID` deletes
exactly one equation, and `replace ID EQUATION` atomically replaces one while
preserving its ID. Unknown/malformed IDs and invalid replacements leave the system
unchanged. Duplicates and general left-hand expressions remain independent
constraints; plain equation input still appends.

`list PATTERN` filters by whole, case-sensitive variable names using `*` for any
sequence and `?` for one character. Match lexical occurrences on either side,
including canceled terms, not substrings or transitive dependencies. Emit each
matching equation once with its existing ID; report no matches as a normal result.
Bare `list` remains unfiltered, including equations without variables.
Maintain per-equation identifier membership using the existing tokenizer after
successful parsing; refresh the sorted completion catalog at the same atomic
commit. Listing and completion must not invoke solving or modify constraints.

Reparse after successful edits and discard old solve caches. Preserve surviving
equations' provenance; replacement diagnostics refer to the replacement command's
original source line and column. Removing the last equation or using `clear`
leaves no system loaded; subsequent equation entry or `load` starts a new one.
`clear` also drops pending constraints but preserves debug settings and history.
These commands work in terminals, startup files, and pipes with the existing
recoverable-terminal/fail-fast-batch policy.

`pike package.pike [OUTPUT.pmar]` distributes the library and CLI together as an
uncompressed PMAR, with required `MODULE`, `VERSION`, and `PLATFORM=any/any`
metadata and a `MODULE/` source tree. No Pike runtime or compiled cache is bundled.
The public `LinearEquations.VERSION` string in `module.pmod` is the single
release-version source. The builder reads it through the local Pike module for
metadata, archive root, and default filename; it accepts no version override.
Reject missing or unsafe versions explicitly before creating an archive.
Load the local module file directly so an inherited or installed module cannot
supply a missing release version.
Use only Pike filesystem operations and native USTAR generation, without shell
utilities. Enumerate source files before creating the destination, excluding
symlinks, compiled caches, and unrelated files. Output creation is exclusive:
never overwrite an existing file, but allow a partial archive to be visible while
writing for portability across platforms/filesystems without hard links. Remove
incomplete output on errors and handled interrupts; forced termination can leave
it behind. This replaces the earlier shell builder's atomic hard-link publication.
The native tool entry point is `Tools.Standalone.linear_solver`, launched with
`pike -x linear_solver` after installation; local installs require their
module directory on Pike's search path. Build without modifying source files or
overwriting an existing archive. Verify actual PMAR installation into an isolated
temporary HOME and run the installed library and CLI without checkout module paths.

The positional file is a mixed equation/command stream executed in source order.
On successful file EOF, continue reading stdin, showing a prompt if it is a
terminal. A `quit` anywhere stops immediately, skipping remaining file and stdin
content. Piped stdin uses the same mixed format and exits at EOF without reopening
a terminal. Both newlines and unquoted semicolons separate statements; ignore
empty statements. Execute a piped statement at its separator without waiting
for EOF, and always execute the final fragment at EOF even without a separator.
Known command words followed by arguments
take precedence, except direct assignments such as `load = 2`; parenthesize a
command-named first variable in more complex equations, e.g. `(load)+x=2`.

The `load` command accepts equations only, not commands, and replaces the system
atomically: a failed file read or parse preserves the previous constraints.
Read at most the default input limit plus one character before parsing, so an
oversized file gets a resource diagnostic without an unbounded allocation.
Reject nonregular files. Paths can contain spaces and optional matching outer
quotes; semicolons within a quoted filename are literal. A newline still ends a
statement with an unclosed filename quote. No shell escaping is performed;
commands are never evaluated as Pike or shell code.

When stdin and stdout are terminals, `modules/LinearEquationsReadline.pike`
uses Pike's `Stdio.Readline` for editing, command/variable/path Tab completion, and Up/Down
history navigation. History is bounded to the current session and never persisted.
Complete literal paths, directories, quoted filenames, and common prefixes; list
ambiguous matches without executing input. Frame pipes incrementally rather than
waiting for a complete newline-terminated line.
Complete current variable names in comma-separated solve targets, plain list
filters, and new/replacement equations on either side. Preserve surrounding
operators and text, including when completing inside an identifier. Use the
statement at the cursor and preserve neighboring semicolon-separated statements.
Require quotes before completing filenames containing semicolons. At the first
identifier, offer commands and variables unless an explicit equation is present.
The Readline adapter receives a live name supplier, not a stale snapshot or a
solver dependency. Refresh candidates after accepted edits and loads; failed
parsing preserves them, and clearing removes all old names. Do not complete
wildcard list patterns or offer command names as expression operands.

Print exact answers and session confirmations on stdout, diagnostics and
resolution traces on stderr. Show prompts only for terminal input. Terminal errors
are recoverable and preserve accepted state; file/pipe errors stop processing and
return 1. Distinct mathematical outcomes remain normal query results. Quit/EOF
returns 0 and startup argument errors return 2.
Interactive Ctrl-C exits with 130 through Pike's normal exit path so Readline's
registered exit callbacks restore terminal settings. Default SIGINT termination
bypasses those callbacks and must not be used while terminal editing is active.

Verify real terminal keystrokes with Pike PTYs: command/path completion, ambiguity,
spaces/quotes, literal glob characters, Up recall, Down draft restoration, empty
history in new sessions, and recovery after parse/solve errors. Separately test
mixed startup files and pipes, continuing after file EOF, immediate quit, replacing
versus appending equations, fail-fast execution, and original source diagnostics.
Include mixed/repeated separators, physical columns after semicolons, quoted
semicolon filenames, EOF without a final separator, and an open-writer pipe
test proving semicolons execute before EOF. Verify library separators through
exact solve results, syntax failures, and token-budget boundaries as well.
Deliver SIGINT to the test's child PID and verify restored terminal attributes
and balanced screen-mode sequences for `xterm` and `xterm-256color`. Also check
restoration after normal quit and terminal EOF.

## Verification and acceptance

Test through the public parse/solve interface, using exact integer-pair
assertions rather than approximate numeric comparisons.

| Case | Example | Expected result |
| --- | --- | --- |
| Constant | `x=11786` | `x`: `11786/1` |
| Reverse constraint | `x=y+3`, `x=10` | `y`: `7/1` |
| Midpoint | `m=(a+b)/2`, `a=1`, `b=2` | `m`: `3/2` |
| Coupled equations | `x+y=10`, `x-y=2` | `x`: `6/1`, `y`: `4/1` |
| Cycle with free value | `x=y+1`, `y=x-1` | `x`: underdetermined |
| Unique target in a nonunique group | `x+y=2`, `x+y+z=5` | `z`: `3/1`; `x`: underdetermined |
| Redundant constraints | `x=1`, `2*x=2` | `x`: `1/1` |
| Contradiction | `x=1`, `x=2` | inconsistent |
| Disconnected contradiction | `x=1`, `y=2`, `y=3` | Query `x`: `INCONSISTENT` because the whole system has no solution; the `x` group alone gives `1/1` |
| Canceled identifier | `x-x=0` | `x`: underdetermined |
| Canceled divisor | `x=1/(y-y)` | division-by-zero error |
| Polynomial cancellation | `x*x=x*x+x-3` | `x`: `3/1` |
| Expanded cancellation | `(x+1)*(x-1)-x*x=2*y` | `y`: `-1/2` |
| Surviving nonlinear term | `x*x+x=3` | `MULTIPLE`, exact quadratic roots |
| Constant normalized divisor | `x/(y*y-y*y+2)=1` | `x`: `2/1`; `y`: underdetermined |
| Variable divisor | `x/x=1` | underdetermined; zero excluded by its domain |
| Constraint-dependent multiplication | `x*y=6`, `y=2` | `x`: `3/1` |
| Constraint-dependent division | `x/y=3`, `y*z=4`, `z=2` | `x`: `6/1` |
| Established zero factor | `x*y=0`, `y=0` | `x`: underdetermined |
| Substitution contradiction | `x*y=1`, `y=0` | inconsistent |
| Established zero divisor | `x/y=3`, `y=0` | solve-time division-by-zero error at `/` |
| Unknown identifier | `x=1`, query `z` | unknown variable |
| Unknown before contradiction | `x=1`, `x=2`, query `z` | unknown variable |

Also cover precedence, unary signs, CRLF/whitespace, invalid tokens, malformed
parentheses, nonlinear operands, empty input, and integers beyond machine-word
precision. Reordering equations must preserve mathematical results for valid
inputs. Repeated queries must not mutate observable state. Once safety budgets
are established, test that exceeding them raises `resource_limit`.

### Constraint-dependent simplification acceptance

The extension must pass the following through the public parse/solve interface,
with expected fractions specified independently of the solver under test:

1. **Staged exact solving.** Cover product and variable-divisor chains,
   reordered equations, and coupled rows produced by substitution. For example,
   `x*y=1`, `y=3/2` gives `x=2/3`; `x/y=3`, `y*z=4`, `z=2` gives `x=6`.
2. **Zero factors and contradictions.** Distinguish `x*y=0`, `y=0`
   (underdetermined `x`) from `x*y=1`, `y=0` (inconsistent). Validate nonlinear
   constraints even when linear rows already uniquely determine their variables.
3. **Divisor domains and diagnostics.** Cover nested divisors and divisors
   becoming zero in later stages. Check the original `/` line and column.
   `x=0*(1/y)`, `y=0` must throw `division_by_zero`, not resolve `x=0`.
   Independently known zero divisors must still fail during parsing.
4. **Fallback and global policy.** Residuals must use polynomial solving rather
   than guess free values or return premature answers. Cover `x*x=0`, coupled
   `x*y=6`, `x+y=5`, and disconnected residuals. Verify unknown-name precedence,
   global contradictions, and quiet failure on resource exhaustion.
5. **Confirmed traces and reuse.** For the divisor chain above, report
   `z=2`, `y=2`, `x=6` once each, in stage discovery order, excluding unrelated
   groups. Replay the completed group trace on cached queries. Inconsistency,
   resource errors, and zero-divisor errors must emit no events. Returned
   values and observer failures must not corrupt completed caches.
6. **Cumulative safety and retries.** A solve work allowance covers all passes
   and substitutions together, not each pass separately. Cover substitution
   coefficient growth and retained-tree depth boundaries. Failed reductions
   must leave original constraints intact; retries get fresh counters, and
   completed cached queries perform no additional budget checks.
7. **CLI integration.** Load staged constraints, display exact results and
   confirmed debug order, recover from deferred solve-time errors, and continue
   solving in the same session without leaking provisional resolutions.

Behavioral coverage lives in [test_staged.pike](./tests/test_staged.pike),
[test_normalization.pike](./tests/test_normalization.pike),
[test_limits.pike](./tests/test_limits.pike), and
[test_cli.pike](./tests/test_cli.pike). Run these with the full `pike test.pike` suite.
Polynomial classification has additional acceptance criteria below.

### Supplied corpus regression

For [equations.txt](./equations.txt), acceptance requires parsing all 1,606
equations without dropping duplicates and recording the classification of every
variable. Independently validate consistency and any unique answers before
freezing expected corpus results; do not assume the sample is consistent.
Useful checks include exact residuals for a satisfying assignment and
independently derived expected answers for selected targets. Any verification
tool remains a development dependency, not a runtime dependency.

The supplied corpus and its independent Pike oracle cover linear constraints only. They
remain a regression check, not independent verification of nonlinear support;
the extension's exact synthetic cases above provide that behavioral coverage.

## Agreed project layout

- `modules/`: Pike module implementation.
- `tests/`: behavioral tests and small synthetic fixtures.
- `test.pike` at the project root: Pike-only test entry point. Discover regular
  `tests/test_*.pike` files in sorted order and spawn the current interpreter with
  the local `modules/` path first. Resolve paths relative to the script, stop on
  the first failure, and propagate its nonzero exit code. An empty suite fails.

The test harness is implemented and verified: run `pike test.pike`. It also works
when invoked by absolute path from another working directory. See
[README.md](./README.md) for usage, concrete interface types, and safety budgets.
Runner regressions use an empty `PATH` and a conflicting module to check native
process spawning, local module priority, stream forwarding, and fail-fast behavior.

## Delivery sequence

1. **Runtime and safety measurements.** Verify required exact arithmetic on the
   supported platforms and establish initial simplification safety budgets.
2. **Parser and normalization.** Implement the public parse seam with focused
   valid/invalid expression tests, polynomial cancellation, source-located
   errors, and complete sample parsing.
3. **Exact solving.** Implement sparse elimination and the result statuses;
   pass the mathematical cases above before optimizing.
4. **Corpus validation.** Establish independently checked sample expectations,
   measure time and memory, then decide whether pivot heuristics or explicit
   resource budgets are needed.
5. **Packaging.** Document installation, runnable examples, the concrete result
   and error types, and verified test commands.

## Verification results and remaining platform gap

Verified on macOS with Pike 8.0.1956 and GMP:

- The Pike runner passed all twelve test programs (3,827 assertions), including source
  diagnostics, exact cancellation, mathematical outcomes, query isolation,
  native polynomial solving, and safety boundaries. The full runner also
  passes when invoked from outside the project working directory.
- Subsequent focused PMAR checks pass 29 assertions. They verify source-only
  archives, exclusive creation and failure cleanup, isolated native installation, installed solver
  and CLI execution, and extracting the local module version for archive names
  and metadata. Missing or unsafe versions fail without publishing an archive.
  Builds succeed with an empty `PATH`; long USTAR paths and multi-block payloads
  round-trip, and unrepresentable paths leave no partial output. Windows execution
  remains unverified.
- CLI tests cover mixed startup files and pipes, fail-fast source diagnostics,
  EOF/quit handling, and real-terminal completion, session-only history, draft
  restoration, and recovery after parse/solve errors. Semicolon cases cover
  quoted filenames, completion between statements, physical source coordinates,
  one-character input chunks, final unterminated input, and immediate execution
  while the pipe writer remains open. Parser tests check separator mixtures,
  exact linear/nonlinear results, invalid input, and token-limit boundaries.
- The constraint-dependent simplification cases above pass, including staged
  divisor chains, domain failures, confirmed traces, cumulative budgets,
  retries, and CLI error recovery.
- Native polynomial tests cover nontrivial S-polynomial reductions, coupled
  systems, exact complex and higher-degree roots, repeated-root removal,
  finite targets in infinite families, divisor filtering, and target-local
  cache isolation. Resource tests exercise coefficient, degree, basis-size,
  cancellation, and retry failures without provisional observer events.
- The independent Pike integer-elimination reference agrees on every corpus
  target: consistent, rank 1,606, 210 free degrees of freedom, 1,222 unique target
  values, and 594 underdetermined targets. It verifies an exact satisfying
  assignment against all original equations. It uses its own exact fractions and
  three-form parser, sharing no production parser, solver, or fraction helpers.
  The port matches the pre-existing frozen fixture, and 22 focused assertions
  cover exact results, free-variable cancellation, contradictions, unsupported
  input, standalone checking, and deterministic opt-in regeneration.
- The normal test runner, focused packaging test, builder, and corpus verifier
  use only Pike. CLI integration tests still use the POSIX `solve.sh` launcher
  and terminal facilities; full Windows validation remains outstanding.
  Recompute the independent oracle
  with `pike tests/verify_corpus.pike --check`; no Python runtime is needed.
- A local run of `pike -M modules tests/benchmark.pike` measured approximately
  46 ms parsing, 25 ms initial whole-system reduction, 1.7 ms for a cached sweep
  of all 1,816 targets, and 40 ms expanding/canceling two 4,096-term polynomials.
  The process peaked at approximately 19 MiB resident memory using macOS
  `/usr/bin/time -l`. These are observations, not performance promises.
- The sample has 32,712 characters and 13,603 tokens including newlines and the
  end token. Its unique public rational components require at most 15 bits.
  Documented budgets leave headroom and bound intermediate growth; tests cover
  exact structural boundaries plus cumulative-work and solve-time failures.

Linux validation is still required before claiming Linux support. The local
Docker client exists, but its daemon is unavailable; no Linux test result is
claimed. No container service was started.

## Constraint-dependent simplification: completeness and error precedence

The fast path handles repeated linear elimination and substitution of its unique
values, within the safety budgets.
Each advancing stage removes at least one retained equation; every pass and
substitution uses the same solve-phase accounting. Retained operator-tree height
is also bounded by `depth`, including left-associative trees without parentheses.

Residuals such as `x*x=0` or `x*y=6`, `x+y=5` now use native polynomial
elimination. A disconnected residual must also be validated before returning
a known target's answer.

After successful parsing, unknown targets bypass reduction. During reduction,
a contradiction proven by the currently available linear rows returns
`INCONSISTENT` without further substitution. Otherwise evaluate retained
equations in source order, preserving each divisor check; a newly zero divisor
throws immediately. Reduce all newly affine rows before falling back to
polynomial solving. Failures never publish a partial cache or confirmed
observer events; retries start from the original constraints with fresh counters.

## Native exact polynomial systems

**Status: implemented.** The library and CLI use native exact elimination,
without an external mathematics engine.

### Scope and number domain

- Support coupled polynomial systems over the complex numbers, including
  nonlinear families with infinitely many solutions.
- Keep Pike and GMP as the only runtime requirements. No external mathematics
  engine, Python runtime dependency, or remote solving service.
- Keep current input syntax and rational coefficients. Do not introduce complex
  literals, decimal approximation, exponentiation syntax, or a reserved `i`:
  identifiers remain opaque and case-sensitive.
- Query one target at a time; do not return parameterizations or joint
  assignments. A system can have infinitely many solutions while a particular
  target has only finitely many possible values.
- Preserve exactness. General algebraic answers may use exact `RootOf`
  representations; no floating-point fallback or promise of radical formulas.
- Retain whole-system consistency, unknown-name precedence, source diagnostics,
  isolated constraints/results, and explicit resource failures.

### Target results and exact values

Classify the target over all defined complex solutions:

| Status | Meaning |
| --- | --- |
| `UNIQUE` | Exactly one possible target value |
| `MULTIPLE` | Finitely many distinct target values, at least two |
| `UNDERDETERMINED` | Infinitely many possible target values |
| `INCONSISTENT` | No simultaneous defined solution exists |
| `UNKNOWN_VARIABLE` | Target never appeared in the input |

Add `MULTIPLE` without renumbering existing status constants. It carries a
detached exact list in a new `values` field; retain `value` for `UNIQUE`.
Other outcomes carry no candidate values. The finite list contains every
possible target value, without multiplicity, rather than unverified candidates.

An algebraic-root value exposes its defining polynomial and root index. Use
primitive integer coefficients in ascending degree order, with positive
leading coefficient, and a square-free polynomial. Define zero-based root
indices by ordering distinct complex roots by real part, then imaginary part.
For example, `RootOf(t*t+1, 0)` denotes `-i`, and index 1 denotes `i`.
This is an exact symbolic definition, not an approximate root location.
Simplify rational and simple quadratic answers where possible; higher-degree
answers need not have explicit radical forms. Numeric approximation and
arithmetic on returned algebraic-root objects are not part of this milestone.

With unchanged rational-coefficient input, a globally unique target value is
rational: any nonrational algebraic value would have other conjugate values
compatible with the same rational constraints and divisor domains. Thus the
existing rational `UNIQUE` value interface can remain intact.

### Divisor domains and computation

Preserve `division_by_zero` for divisors becoming zero through established
linear values, as in `x/y=3`, `y=0`. In general polynomial solving, exclude
candidate solutions violating divisor domains instead of aborting valid
alternatives. For example, `x*x=1`, `y=1/(x-1)` has the sole defined solution
`x=-1`, `y=-1/2`.

The native algorithm is exact Gröbner-basis elimination:

1. Retain the current linear and constraint-dependent solver as the fast path.
   Hand residual constraints to polynomial solving, using the same solve
   attempt's cumulative resource accounting.
2. Convert retained rational expressions to polynomial constraints while
   preserving every divisor domain. An inverse can be represented by an
   internal variable `u` and equation `u*d-1=0`; this enforces `d != 0` without
   discarding invalid-domain cases during cancellation. Internal variables must
   never collide with or appear as user identifiers.
3. Use exact rational coefficients and deterministic monomial ordering.
   Detect an inconsistent polynomial system when its ideal contains 1.
4. Eliminate all variables except the target. For a consistent system, a
   nonzero target polynomial gives a finite set of complex values. Remove
   repeated roots before constructing the exact result list.
5. If the target elimination ideal is zero, classify its projection as
   infinite, not as every complex number being allowed. For example,
   `x*y=1` permits infinitely many values of `x`, but excludes zero.
6. Publish results and observer events only after global validation. Preserve
   cached query replay; allow bounded additional elimination work for a new
   target when needed, with no partial result cached on failure.

Gröbner-basis calculations can grow very rapidly. Bound basis growth, pair
processing, degree, coefficients, and output construction under deterministic
resource accounting. An exhausted budget is `resource_limit`, never evidence
of inconsistency, uniqueness, or infinite solutions.

### Extension acceptance

These cases are verified through the public parse/solve interface in
[test_polynomial.pike](./tests/test_polynomial.pike):

| Equations | Expected query result |
| --- | --- |
| `x*x+x=12` | `x`: `MULTIPLE`, values `-4`, `3` |
| `x*x=2` | `x`: `MULTIPLE`, exact values `-sqrt(2)`, `sqrt(2)` |
| `x*x+1=0` | `x`: `MULTIPLE`, exact values `-i`, `i` |
| `x+y=5`, `x*y=6` | Each target: `MULTIPLE`, values `2`, `3` |
| `x*x=1`, `y-y=0` | `x`: `MULTIPLE`; `y`: `UNDERDETERMINED` |
| `x*x=0`, `x*y=0` | `x`: `UNIQUE`, value `0`; `y`: `UNDERDETERMINED` |
| `x*y=1` | Each target: `UNDERDETERMINED`; zero is not a valid value |
| `x*x=1`, `y=1/(x-1)` | `x`: `UNIQUE`, value `-1`; `y`: `UNIQUE`, value `-1/2` |
| `x*x=1`, `y=1/(x*x-1)` | `INCONSISTENT`; every root violates the divisor domain |
| `x/y=3`, `y=0` | Existing established-zero `division_by_zero` diagnostic |
| `x*x*x*x*x-x+1=0` | `x`: `MULTIPLE`, five distinct exact algebraic-root values |

Also verify disconnected polynomial contradictions, canceled names, unknown
targets, repeated roots, input-order independence, detached multiple-value
lists, cached queries, quiet failure paths, and recovery after budget errors.
Check the CLI's finite value lists and exact root notation. Preserve the
original corpus unchanged and rerun its independent linear oracle; do not
present that oracle as validation of the new algebraic algorithms.
