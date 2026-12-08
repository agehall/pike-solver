# LinearEquations for Pike

A Pike 8.0+ module for solving simultaneous polynomial constraints over complex
numbers with exact rational and algebraic results. It combines linear
elimination, constraint-dependent simplification, and native polynomial
elimination. Requires Pike's GMP module; no external mathematics engine or
third-party runtime packages.

This module was created after solving the Advent of Code 2026 day 7 part 2 problem and the input for that problem was used to verify this solution. This solver is more competent than what is required for the AoC problem that inspired it.

Validated on macOS with Pike 8.0.1956. Linux is a target platform but has not yet
been validated.

## Licence

The module uses the same GPL, LGPL, and MPL licensing choices as Pike.
See [LICENCE.md](./LICENCE.md) for the versions, scope, and full license links.
The licence notice is included in PMAR archives.

## PMAR distribution

Build a versioned Pike Module Archive from any working directory:

```text
pike package.pike
# Optional explicit output path:
pike package.pike releases/LinearEquations-0.1.0.pmar
```

The release version is defined once as `LinearEquations.VERSION` in
[`modules/LinearEquations.pmod/module.pmod`](./modules/LinearEquations.pmod/module.pmod),
currently `0.1.0`. Update that constant before packaging a new release; there is
no separate command-line version argument. The builder reads it using the local
Pike module and uses it for the archive's root directory and PMAR metadata.
The default output is `dist/LinearEquations-VERSION.pmar`, relative to the project,
not the caller's working directory. Output files are created exclusively, so
existing archives are never overwritten. An incomplete archive can be visible
while building; errors, Ctrl-C, and SIGTERM remove it. Forced termination or power
loss can leave an incomplete file that must be removed before retrying.
Versions must start with a digit and contain only letters, digits, `.`, `_`, `+`,
or `-`. The builder uses only Pike, including native filesystem operations and
USTAR generation: no shell, `tar`, `find`, `cp`, or `mktemp` is needed. It ships
sources only; no compiled output, downloads, or dependency installations are
included. The builder is intended to work on Windows as well, but Windows runtime
validation has not yet been performed.

The uncompressed PMAR contains the solver, CLI, Readline adapter, a native
`pike -x linear_solver` entry point, documentation, and the sample equations.
Its layout follows the [PMAR specification](https://modules.gotpike.org/docs/PMARCreation.html).
It declares `PLATFORM=any/any` because it ships Pike sources rather than compiled
code. Users still need Pike 8.0 with GMP; this is not a standalone executable or
a claim of completed Linux validation.

Install locally without administrator privileges, then run the installed CLI:

```sh
mkdir -p "$HOME/lib/pike/modules"
pike -x pmar_install --local dist/LinearEquations-0.1.0.pmar
pike -M "$HOME/lib/pike/modules" -x linear_solver
pike -M "$HOME/lib/pike/modules" -x linear_solver --debug equations.txt
```

Local installations need that module path when launching Pike, including for
library programs. System-wide installations use Pike's normal module path.
List locally installed tools with `pike -M "$HOME/lib/pike/modules" -x`; the
solver appears as `linear_solver`, with a short description.
Pike returns status 1 when listing tools without selecting one; this is normal.
Rebuild and reinstall the PMAR to pick up the renamed tool. Older installations
may retain the previous `linear_equations` entry point; new archives omit it.
The source checkout's `solve.sh` remains available for development. The native
installer installs the `MODULE/` contents; documentation and the sample remain
in the archive and can be extracted with `tar -xf`.

## Interactive CLI

Start a command session from the project directory:

```sh
./solve.sh
```

Or execute a file at startup, optionally enabling debug output:

```sh
./solve.sh equations.txt
./solve.sh --debug equations.txt
```

Type commands at the `solver>` prompt:

```text
load equations.txt
solve GTHWTK_x
debug on
solve JJM_x
debug off
help
quit
```

- `load FILE` parses and replaces the current system only on success. A failed
  read or parse leaves the previous system available. Spaces in filenames are
  accepted, with optional matching single/double outer quotes; shell expansion
  and escape interpretation are not performed.
- `solve VARIABLE` prints the exact answer, using `numerator/denominator` for
  rational nonintegers and ordinary integer notation otherwise. Finite
  alternatives print as a set, such as `x = {-4, 3}`. Complex and algebraic
  values use exact quadratic expressions or `RootOf` notation. Mathematical
  failure statuses remain distinct in diagnostics.
  Use `solve X,Y,Z` to query several targets in order, just like separate
  `solve` commands, including debug traces and diagnostics. Spaces around commas
  are accepted; empty targets are rejected before any query runs. Duplicate
  targets are queried again. Solver exceptions stop batch input, while terminal
  sessions continue with the remaining targets.
- `debug on`, `debug off`, and `debug` change or show the current trace setting.
- `list` shows each equation as `ID: EQUATION`. Use `list PATTERN` to show only
  equations directly mentioning a matching variable. Patterns match whole,
  case-sensitive names: `*` matches any sequence and `?` matches one character.
  For example, `list *_x` matches coordinate-style names ending in `_x`,
  while `list x` does not match `xx`. Both sides count, including canceled
  terms such as `x-x`; indirect dependencies do not count. An equation is
  shown only once even if several of its variables match. No matches is a
  normal result, reported as `No equations match PATTERN.`
- `remove ID` deletes one equation; `replace ID EQUATION` overwrites one while
  keeping its ID. Replacements are atomic: invalid input leaves the system intact.
- `clear` removes all equations, including cached answers. Debug settings and
  command history are unchanged.
- `help` lists commands; `quit` or EOF exits. Interactive Ctrl-C exits with
  status 130 and restores the terminal's input/output settings before returning
  to the shell.

Enter equations directly, such as `x=y+3` and `y=7`, to append simultaneous
constraints. Repeated left-hand variables do not overwrite earlier equations.
Separate commands and equations with newlines or semicolons:
`x=2; y=x+1; solve y`. Empty statements are ignored. Quote filenames containing
semicolons, for example `load "a;b.txt"; solve x`; there is no shell escaping.
`load FILE` instead replaces the system and accepts equations only, not commands.
Each equation gets its own ID even when several share one physical line.
IDs start at 1, are assigned in equation order, and are never reused during a
session, even after `clear` or `load`. Removing an equation does not renumber the
others; blank lines have no IDs. Successful edits rebuild the system, so subsequent
queries use the new constraints rather than cached answers.

For example, in a fresh session:

```text
x=2
y=x+1
list
replace 1 x=5
solve y
remove 2
clear
```

Here `solve y` prints `y = 6`. Editing by ID supports repeated left-hand variables
and general equations such as `x+y=3` without treating equations as assignments.

When both input and output are terminals, Tab completes commands, variable names,
and `load` filenames, including directories and paths with spaces. Variable
completion works for each comma-separated `solve` target, a plain `list` filter,
and identifiers on either side of new or `replace` equations. For example,
with `Alpha` already known, `solve Alph<Tab>` becomes `solve Alpha`, and
`new=Alph<Tab>+1` becomes `new=Alpha+1`. Completion replaces only the identifier
around the cursor, retaining operators, commas, and the rest of the line.
Completion uses the statement at the cursor and preserves neighboring
semicolon-separated statements. Quote semicolon-containing paths before
completing them.

Names come from the currently accepted equations, including canceled names,
and are case-sensitive. Successful edits, removal, `load`, and `clear` refresh
the catalog; failed input leaves it unchanged. At the first identifier of an
unfinished line, both commands and variables can be offered. Ambiguous names
and paths expand to their shared prefix or display matching entries. A `list`
filter containing wildcards is left unchanged by Tab. Completion does not solve
equations or expand shell expressions. Up/Down navigate the current session's history;
Down also restores an unfinished draft. History is never saved to disk.

Startup files can mix equations and commands, separated by newlines or semicolons:

```text
x=y+3
y=7
solve x
debug on
solve y
```

They execute in order, then continue reading the terminal or stdin. A `quit`
in the file exits immediately, ignoring the remaining file and stdin.
The same format works through a pipe:

```sh
printf 'x*x+x=12; solve x' | ./solve.sh
```

In a pipe, a semicolon executes the preceding statement without waiting for a
newline or EOF. EOF always executes the final statement, even without a trailing
newline or semicolon, then exits; it never reopens a terminal. Empty statements
are ignored. Command
words take precedence when followed by arguments, so use `(load)+x=2` for an
equation whose first variable is also a command. Direct assignments such as
`load=2` or `load = 2` remain equations.

Debug output goes to stderr; answers and session confirmations go to stdout.
Tracing lists uniquely resolved variables from the requested variable's
normalized connected group, in the order elimination discovers their values.
The entire system is still checked: events are recorded and displayed only
after global consistency succeeds and every retained constraint is handled.
No provisional values appear on inconsistency or solve-time errors. Staged
discoveries retain their original dependency groups and appear only once.
This is a resolution trace, not a minimal dependency chain
or a symbolic proof; an underdetermined target can still have uniquely resolved
neighbors. Repeated queries replay the same cached discovery order.
The general polynomial fallback records a uniquely resolved target after the
linear-stage discoveries; it does not report alternative roots as confirmed
values. Its trace and classification are cached per target, so different
polynomial targets need not have identical discovery sequences.

The launcher resolves its module path relative to itself and works from other
directories. Relative equation filenames are resolved from the caller's working
directory. Prompts appear only on a terminal. Terminal command, parse, and solve
errors preserve accepted constraints and allow another command. Files and pipes
stop at the first invalid statement, I/O error, or solver exception and return 1;
diagnostics retain original physical line and column positions, including after
semicolons. Mathematical outcomes such as
inconsistency or an unknown variable are normal query results, not input errors.
Normal quit/EOF returns 0 and invalid startup arguments return 2.
Use `./solve.sh --help` for startup usage.

## Library usage

After installing the PMAR, Pike code accesses the library as `LinearEquations`,
not `linear_solver` (the CLI tool name). No `import` or `#include` is required.
The installed module works independently of the source checkout.

Save either complete example below as `example.pike`. For a local PMAR
installation, run it with:

```sh
pike -M "$HOME/lib/pike/modules" example.pike
```

For a system-wide installation on Pike's normal module path:

```sh
pike example.pike
```

When developing from the source checkout instead, use:

```sh
pike -M ./modules your_program.pike
```

### Example: an exact linear result

```pike
#pike 8.0

int main()
{
    LinearEquations.System system = LinearEquations.parse("x=y+3\nx=10");
    LinearEquations.SolveResult result = system->solve("y");
    if (result->status == LinearEquations.UNIQUE)
        write("%d/%d\n", result->value->numerator, result->value->denominator);
    return 0;
}
```

This prints `7/1`. Parse once and call `system->solve(name)` repeatedly; the
system reuses a private, lazy reduction. The module does not read files or print.
Callers supply the text, for example using `Stdio.read_file`.
Semicolons work here too: `LinearEquations.parse("x=2; y=x+1")` creates the
same system as newline-separated input; solving `y` gives exactly `3`.

### Example: multiple queries, nonlinear results, and a custom budget

The same installed module supports nonlinear constraints. Query each target
individually; inspect its status before accessing `value` or `values`.
This example increases the work limit while retaining all other defaults:

```pike
#pike 8.0

int main()
{
    LinearEquations.Budget budget =
        LinearEquations.Budget((["work":4000000]));
    LinearEquations.System system = LinearEquations.parse(
        "fixed=3/2\nx*x+x=12\nfree=free", budget);

    foreach (({"fixed", "x", "free", "missing"}), string name) {
        LinearEquations.SolveResult result = system->solve(name);
        switch (result->status) {
        case LinearEquations.UNIQUE:
            write("%s = %s\n", name, result->value->format());
            break;
        case LinearEquations.MULTIPLE:
            array(string) alternatives = ({});
            foreach (result->values, LinearEquations.SolveResult.ExactValue value)
                alternatives += ({value->format()});
            write("%s = {%s}\n", name, alternatives * ", ");
            break;
        case LinearEquations.UNDERDETERMINED:
            werror("%s is underdetermined.\n", name);
            break;
        case LinearEquations.INCONSISTENT:
            werror("The complete system has no simultaneous solution.\n");
            break;
        case LinearEquations.UNKNOWN_VARIABLE:
            werror("Unknown variable: %s.\n", name);
            break;
        }
    }
    return 0;
}
```

Standard output is:

```text
fixed = 3/2
x = {-4, 3}
```

Standard error reports `free is underdetermined.` and `Unknown variable: missing.`
The identity `free=free` introduces a known variable without fixing its value;
`missing` never appeared in the equations. Queries for known targets check
consistency of the whole system, not just equations mentioning that target.
For example, replacing
the input with `x=1\nx=2` produces `INCONSISTENT` for `x`.

Both `Rational` and `AlgebraicRoot` provide `format()`, so the same display code
also handles exact irrational or complex alternatives without using floats.
Parsing and solving can throw `LinearEquations.SolverError` for invalid syntax,
division by zero, or resource exhaustion; these are distinct from result statuses.
See [Injecting a budget](#injecting-a-budget) and
[Public interface](#public-interface) for further customization and tracing.

## Input

- Separate equations with LF, CRLF, or `;`, in any mixture. The final equation
  needs no trailing separator. Empty statements are ignored; input containing
  only separators and whitespace is invalid.
- Case-sensitive ASCII identifiers: `[A-Za-z_][A-Za-z0-9_]*`.
- Integer literals, parentheses, unary signs, and `+`, `-`, `*`, `/`.
- Multiplication/division precede addition/subtraction; binary operators of the
  same precedence associate left to right.
- Spaces and tabs between tokens are ignored. Separators cannot occur inside
  expressions or parentheses. Diagnostics retain physical line and column
  positions; a semicolon advances the column, not the line.
- All equations are simultaneous constraints, including repeated left sides.

Polynomial terms may expand and cancel across both sides: `x*x=x*x+x-3`
is accepted and determines `x=3`. Remaining nonlinear expressions and variable
divisors are retained for solving. The solver derives unique values from the
available linear constraints, substitutes those values, and repeats whenever
more constraints become linear. For example:

```text
x/y=3
y*z=4
z=2
```

This determines `z=2`, then `y=2`, then `x=6`, regardless of equation order.
`x*y=1` with `y=3/2` gives the exact answer `x=2/3`.

Residual constraints use exact polynomial elimination, including coupled
systems and nonlinear families:

| Equations | Result |
| --- | --- |
| `x*x+x=12` | `x`: `{-4, 3}` |
| `x*x+1=0` | `x`: `{-i, i}` |
| `x*x=2` | `x`: `{-sqrt(2), sqrt(2)}` |
| `x+y=5`, `x*y=6` | Each target: `{2, 3}` |
| `x*x=0`, `x*y=0` | `x=0`; `y` has infinitely many values |
| `x*y=1` | Each target has infinitely many values, but cannot be zero |
| `x*x=1`, `y=1/(x-1)` | `x=-1`, `y=-1/2`; the invalid root `x=1` is excluded |

Divisor domains survive cancellation and multiplication by zero. `x/x=1`
allows every nonzero complex `x`; it is underdetermined, not the unconstrained
identity `1=1`. Divisors becoming zero through established linear values still
raise a source-located error:
`x=0*(1/y)` with `y=0` raises `division_by_zero`, not a value for `x`.
Candidate roots violating a divisor domain are excluded; if every candidate
is excluded, the result is `INCONSISTENT`.

Identifiers that cancel remain known. Input still uses rational coefficients;
`i` is an ordinary identifier, not a complex input literal. Complex numbers
occur in results. The solver classifies targets, not joint assignments or
parameterizations, and raises `resource_limit` if exact computation exceeds
the configured budgets.
Decimals, input comments, implicit multiplication, functions, and exponentiation
are not supported.

## Public interface

`LinearEquations.parse(string text, LinearEquations.Budget|void budget)` returns
a `LinearEquations.System`. Omitting the budget preserves the default limits.
`system->solve(string name)` returns a `LinearEquations.SolveResult`.
It also accepts an optional resolution observer:

```pike
system->solve("y", lambda(string name, LinearEquations.Rational value) {
    werror("resolved %s = %d/%d\n", name, value->numerator, value->denominator);
});
```

The observer receives detached values from the target's group after whole-system
consistency checking, including on cached queries. It is not called for unknown
targets, inconsistent systems, or unresolved variables. Observer exceptions
propagate unchanged; no file access or printing occurs unless caller code does
so. Budget hooks remain independent: replaying a trace does not repeat reduction
work or budget checks.

| `result->status` | `result->value` | Meaning |
| --- | --- | --- |
| `LinearEquations.UNIQUE` | `LinearEquations.Rational` | Same target value in every solution |
| `LinearEquations.MULTIPLE` | `0` | A finite list of at least two values in `result->values` |
| `LinearEquations.UNDERDETERMINED` | `0` | Known target has infinitely many possible values |
| `LinearEquations.INCONSISTENT` | `0` | The complete system has no solution |
| `LinearEquations.UNKNOWN_VARIABLE` | `0` | Name never appeared in the input |

Statuses are enum constants also available on `LinearEquations.SolveResult`;
the enum type is `LinearEquations.SolveResult.Status`.

A rational value has arbitrary-precision integer `numerator` and `denominator`
fields. Fractions are reduced and denominators positive; numeric zero is a
rational object containing `0/1`, not the absent-value sentinel.

For `MULTIPLE`, `result->values` is a detached array containing all distinct
possible target values, without multiplicities. Members are `Rational` or
`AlgebraicRoot` objects; both provide `format()` for exact display.
The array is empty for every other status. Existing status numbers are unchanged.

An `AlgebraicRoot` exposes integer `coefficients` in ascending degree order and
`root_index`. The defining polynomial is primitive and square-free with positive
leading coefficient. Indices start at zero and order distinct complex roots by
real part, then imaginary part. `RootOf([1, 0, 1], 0)` denotes `-i`; index 1
denotes `i`. Higher-degree roots are symbolic definitions, not computed decimal
approximations. Rational linear/quadratic roots simplify to `Rational`; other
quadratics have exact display expressions. Arithmetic, numeric evaluation, and
comparison of algebraic-root objects are not provided.

```pike
LinearEquations.SolveResult roots =
    LinearEquations.parse("x*x+x=12")->solve("x");
foreach (roots->values, LinearEquations.SolveResult.ExactValue value)
    write("%s\n", value->format()); // -4, then 3
```

Because input coefficients remain rational, any globally unique target value
is rational even though the solution domain is complex.

A target may be unique even when other variables are underdetermined. However,
a contradiction anywhere prevents any known target from having a solution:
for `x=1`, `y=2`, `y=3`, solving for `x` returns `INCONSISTENT`.
Unknown names are checked first, even if a reduction would prove inconsistency
or exceed a resource limit. This applies only after parsing succeeds.

The parsed constraints are immutable through the public interface. Returned
result/value objects are detached snapshots; changing their fields does not
change future answers. Apart from `Budget`, class constructors and the `Internal`
namespace are not supported entry points; use `parse` and `solve`.

## Errors and safety limits

Parsing or solving fails at the first detected error by throwing
`LinearEquations.SolverError`, which inherits `Error.Generic`. Inspect its
`code`, `line`, `column`, and inherited `message()` method.

| Code | Meaning |
| --- | --- |
| `syntax_error` | Invalid grammar or empty input |
| `division_by_zero` | A divisor simplifies to zero |
| `resource_limit` | A documented work or growth budget was exceeded |

Lines/columns are 1-based; a tab counts as one character. Zero line/column means
no particular source location applies. Zero-divisor errors point to the original
division operator. A known zero divisor fails during parsing; one revealed by
linear-value substitution fails during solving. Polynomial fallback resource
errors use the first residual equation's location where no more specific
operation applies. Polynomial residuals no longer raise `nonlinear_expression`.
Resource failures can occur while parsing or during a first reduction; failed
reductions do not cache partial answers. Mathematical outcomes are results,
not exceptions.

A contradiction proven by the current linear constraints returns `INCONSISTENT`
without further substitution. Otherwise deferred expressions are evaluated in
source order; zero divisors fail immediately. Newly linear constraints are
checked for contradiction before handing residuals to polynomial elimination.

The default safety budgets, tested against the sample and bounded synthetic
inputs, are configurable using these resource names:

| Resource | Meaning | Default maximum |
| --- | --- | ---: |
| `input` | Input characters | 1,000,000 |
| `tokens` | Tokens, including newlines and final end token | 200,000 |
| `token_length` | Identifier or integer-literal characters | 4,096 |
| `depth` | Unary/parenthesis parsing frames and retained operator-tree height | 64 |
| `terms` | Terms per polynomial/linear row and total retained polynomial-basis terms | 4,096 |
| `degree` | Variable factors per intermediate monomial | 128 |
| `bits` | Coefficient numerator magnitude or denominator bits | 16,384 |
| `work` | Accounted arithmetic/copy work per parse or reduction | 2,000,000 |

Simplification budgets apply to intermediate expressions, even if a large
expression would eventually cancel. These are deterministic safety guards, not
wall-clock or process-memory guarantees.

### Injecting a budget

Construct a budget with any subset of the resource limits:

```pike
LinearEquations.Budget budget =
    LinearEquations.Budget((["work":4000000, "depth":96]));
LinearEquations.System system = LinearEquations.parse("x=3/2", budget);
LinearEquations.SolveResult result = system->solve("x");
```

Limits must be positive integers. Unknown names, zero limits, and negative limits
raise standard Pike errors when constructing the budget. The configuration is
copied, so later changes to the supplied mapping do not change the budget.
`budget->limit(resource)` returns a configured maximum. The documented
`LinearEquations.Budget.MAX_*` constants expose the defaults.

The same policy object is used for parsing and solving. Private usage counters
start fresh for each parse and each whole-system reduction attempt: a `work`
allowance is not shared between phases, between systems, or across failed
attempts. All elimination passes and substitutions within one solve attempt
share a single cumulative allowance. Reusing the policy does not spend another
system's allowance. Completed
reductions remain cached as before.
The general fallback may perform a fresh bounded elimination for a different
target; repeated queries for a cached target do not invoke budget hooks.

### Custom accounting and cancellation

Inherit `LinearEquations.Budget` and override `check` to observe or change resource
enforcement:

```pike
class CancelableBudget
{
    inherit LinearEquations.Budget;
    int cancelled;

    //! Honor caller cancellation at resource checks while retaining numeric limits.
    void check(string resource, int used, string phase,
               int|void line, int|void column)
    {
        if (cancelled)
            throw(LinearEquations.SolverError(
                "resource_limit", "Canceled by caller.", line, column));
        ::check(resource, used, phase, line, column);
    }
}
```

Pass an instance to `parse` just like the base budget. Each check receives the
resource name, observed usage, phase (`"parse"` or `"solve"`), and available
source location. Call `::check` to keep the configured numeric limits; an
override that omits it takes responsibility for enforcement. Exceptions from
custom checks propagate unchanged, and failed reductions never cache partial
answers.

Custom policy state, such as a cancellation flag or telemetry, is intentionally
shared wherever that policy object is reused; only the solver-owned usage
counters are independent. Hooks run at resource-check points, not on every
query: unknown names and cached results do not initiate reduction checks.

## Tests and verification

Run all behavioral tests:

```sh
pike test.pike
```

The runner uses only Pike: it locates the project relative to itself and starts
each `tests/test_*.pike` program in filename order with the current interpreter.
The local module path takes precedence over inherited paths. It stops at the
first failing test and preserves its nonzero exit code; an empty suite is an error.
It can be invoked from another working directory and needs no shell.
Some CLI integration tests still use `solve.sh` and POSIX terminal facilities,
so running the complete suite on Windows remains unverified.
The focused packaging test builds with an empty executable search
path to verify that packaging needs no external tools, installs into a temporary HOME,
then exercises the installed library and CLI without modifying existing modules.
Run that focused check with `pike -M modules tests/test_packaging.pike`.

The supplied [equations.txt](./equations.txt) is unchanged. An independent
[Pike reference](./tests/verify_corpus.pike) uses integer row elimination and
its own exact fractions to reproduce the checked corpus fixture:

```sh
pike tests/verify_corpus.pike --check
```

Use `--write` instead only to deliberately regenerate the fixture after reviewing
the reference calculation. Regeneration produces deterministically ordered JSON;
`--check` never rewrites expectations. The verifier accepts only the sample's
constant, offset, and midpoint forms, and verifies a satisfying assignment against
every equation. It shares no parser, solver, or fraction helpers with the production
module, needs no `-M` option, and uses no external tools. Python is not required.

The fixture checks every one of the sample's 1,816 variables. The sample is
consistent, has rank 1,606 and 210 free degrees of freedom, with 1,222 uniquely
determined targets and 594 underdetermined targets.

For reproducible, non-gating timing measurements:

```sh
pike -M modules tests/benchmark.pike
```

See [DESIGN.md](./DESIGN.md) for measured results and requirements,
and [GLOSSARY.md](./GLOSSARY.md) for domain terminology.
