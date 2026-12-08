#pike 8.0
#pragma strict_types
import LinearEquations.Internal;
import LinearEquations.Internal.Algebra;

//! Whole-system staged reduction; construction publishes only a completed outcome.
int inconsistent;
//! Exact values established by consistent linear passes, kept private to System.
mapping(string:Gmp.mpq) unique = ([]);
//! General polynomial classifications are cached per target, not as linear results.
int polynomial;
//! Complete finite alternatives for a MULTIPLE outcome, otherwise empty.
array(ExactRoots.Value) values = ({});
protected Elimination|int(0..0) linear;
protected Groups|int(0..0) dependencies;
protected mapping(string:array(string)) resolved = ([]);

//! Replay first discoveries from the target's original normalized dependency group.
array(string) resolution_order(string name)
{
    if (linear) return linear->resolution_order(name);
    string|int(0..0) group = dependencies->group(name);
    return group && has_index(resolved, group) ? resolved[group] + ({}) : ({});
}

//! Solve linear rows, substitute unique values, and repeat as new rows emerge.
//! Residuals use polynomial elimination; established zero divisors still throw.
//! All passes and substitutions share one fresh solve-phase usage allowance.
protected void create(array(LinearRow) source,
                      array(Parser.PendingEquation) pending,
                      LinearEquations.Budget policy, string target)
{
    Budget budget = Budget(policy, "solve");
    // Preserve the established linear path, including its accounting and order.
    if (!sizeof(pending)) {
        linear = Elimination(source, budget);
        inconsistent = linear->inconsistent;
        unique = linear->unique;
        return;
    }
    dependencies = Groups(budget);
    foreach (source, LinearRow row)
        dependencies->connect(indices(row->coefficients), row->line, row->column);
    foreach (pending, Parser.PendingEquation equation)
        dependencies->connect(indices(equation->names), equation->line, equation->column);

    array(LinearRow) rows = source + ({});
    while (1) {
        Elimination pass = Elimination(rows, budget, dependencies);
        if (pass->inconsistent) { inconsistent = 1; return; }
        foreach (pass->discovery_order(), string name)
            if (!has_index(unique, name)) {
                unique[name] = pass->unique[name];
                string group = dependencies->group(name);
                if (!has_index(resolved, group)) resolved[group] = ({});
                resolved[group] += ({name});
            }
        if (!sizeof(pending)) return;

        array(Parser.PendingEquation) remaining = ({});
        int added;
        foreach (pending, Parser.PendingEquation equation) {
            Expression simplified = equation->expression->substitute(unique, budget);
            if (simplified->polynomial && simplified->polynomial->is_linear()) {
                rows += ({simplified->polynomial->linear_row(
                    equation->line, equation->column)});
                added++;
            } else
                remaining += ({Parser.PendingEquation(
                    simplified, equation->names, equation->line, equation->column)});
        }
        // Check every newly linear row, including constant contradictions, first.
        if (added) { pending = remaining; continue; }
        polynomial = 1;
        PolynomialSolver result = PolynomialSolver(rows, remaining, target, budget);
        inconsistent = result->inconsistent;
        if (inconsistent) return;
        if (sizeof(result->values) == 1) {
            ExactRoots.Value value = result->values[0];
            // A single complex value defined over Q must be rational.
            if (!Program.inherits(object_program(value), LinearEquations.Rational))
                error("A unique rational-coefficient target was not rational.\n");
            LinearEquations.Rational rational = [object(LinearEquations.Rational)]value;
            if (!has_index(unique, target)) {
                unique[target] = [object(Gmp.mpq)](
                    Gmp.mpq(rational->numerator) / Gmp.mpq(rational->denominator));
                string group = dependencies->group(target);
                if (!has_index(resolved, group)) resolved[group] = ({});
                resolved[group] += ({target});
            }
        } else values = result->values;
        return;
    }
}
