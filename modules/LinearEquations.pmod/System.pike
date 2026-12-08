#pike 8.0
#pragma strict_types

protected array(LinearEquations.Internal.Algebra.LinearRow) rows;
protected array(LinearEquations.Internal.Parser.PendingEquation) pending;
protected multiset(string) names;
protected LinearEquations.Internal.Solver|int(0..0) reduction;
protected mapping(string:LinearEquations.Internal.Solver) target_reductions = ([]);
protected LinearEquations.Budget budget;

//! Constructed by parse(); constraints are copied and cannot be changed by callers.
//! Retain the supplied policy, but create fresh reduction counters only when needed.
protected void create(LinearEquations.Internal.Parser.ParsedInput parsed,
                      LinearEquations.Budget policy)
{
    // Detach collection ownership so later reduction cannot alter parser output.
    rows = ({});
    foreach (parsed->rows, LinearEquations.Internal.Algebra.LinearRow row)
        rows += ({row->duplicate()});
    pending = ({});
    foreach (parsed->pending, LinearEquations.Internal.Parser.PendingEquation equation)
        pending += ({LinearEquations.Internal.Parser.PendingEquation(
            equation->expression, equation->names, equation->line, equation->column)});
    names = parsed->names + (<>);
    budget = policy;
}

//! Query a target. Unknown names precede global consistency checking.
//! Reduction is lazy and reused. General polynomial eliminations are target-local.
//! Zero divisors and resource failures throw without caching provisional results.
//! Finite alternatives are returned in MULTIPLE.values, never as provisional events.
//! An optional observer receives detached exact values from the target's group
//! in discovery order, only after global consistency succeeds. Cached queries
//! replay the same order. Observer exceptions propagate unchanged.
LinearEquations.SolveResult solve(
    string name,
    function(string, LinearEquations.Rational:void)|void on_resolved)
{
    // Name validation precedes both expensive work and mathematical outcomes.
    if (!names[name])
        return LinearEquations.SolveResult(LinearEquations.SolveResult.UNKNOWN_VARIABLE);
    // Publish only a completed reduction; exceptions leave the cache empty.
    LinearEquations.Internal.Solver current = reduction || target_reductions[name];
    if (!current) {
        current = LinearEquations.Internal.Solver(rows, pending, budget, name);
        if (!current->polynomial || current->inconsistent) reduction = current;
        else target_reductions[name] = current;
    }
    // A disconnected contradiction still rules out a solution to this system.
    if (current->inconsistent)
        return LinearEquations.SolveResult(LinearEquations.SolveResult.INCONSISTENT);
    // Recorded order is replayed only after every group has passed consistency.
    if (on_resolved)
        foreach (current->resolution_order(name), string resolved) {
            Gmp.mpq value = current->unique[resolved];
            on_resolved(resolved, LinearEquations.Rational(
                        (int)value->num(), (int)value->den()));
        }
    if (sizeof(current->values))
        return LinearEquations.SolveResult(LinearEquations.SolveResult.MULTIPLE,
                                           0, current->values);
    if (!has_index(current->unique, name))
        return LinearEquations.SolveResult(LinearEquations.SolveResult.UNDERDETERMINED);
    // Return a detached integer-pair snapshot, never the private GMP object.
    Gmp.mpq q = current->unique[name];
    return LinearEquations.SolveResult(LinearEquations.SolveResult.UNIQUE,
           LinearEquations.Rational((int)q->num(), (int)q->den()));
}
