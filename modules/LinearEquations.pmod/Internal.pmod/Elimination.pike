#pike 8.0
#pragma strict_types
import LinearEquations.Internal.Algebra;

//! Private reduction state; no working rows or GMP values reach callers.
int inconsistent;
mapping(string:Gmp.mpq) unique = ([]);
protected LinearEquations.Internal.Budget budget;
protected LinearEquations.Internal.Groups dependencies;
protected mapping(string:array(string)) resolved = ([]);
protected array(string) discoveries = ({});

//! Replace row by row - factor*pivot, removing zeros and enforcing growth limits.
//! Both rows belong to private reduction state; pivot itself is not changed.
protected void subtract(LinearRow row, LinearRow pivot, Gmp.mpq factor)
{
    foreach (pivot->coefficients; string name; Gmp.mpq coefficient) {
        budget->spend(1, row->line, row->column);
        Gmp.mpq value = [object(Gmp.mpq)](-factor * coefficient);
        if (has_index(row->coefficients, name)) value += row->coefficients[name];
        budget->coefficient(value, row->line, row->column);
        if (value) row->coefficients[name] = value;
        else m_delete(row->coefficients, name);
    }
    // Apply the same row operation to the right side to preserve equivalence.
    row->rhs -= factor * pivot->rhs;
    budget->coefficient(row->rhs, row->line, row->column);
    budget->check("terms", sizeof(row->coefficients), row->line, row->column);
}

//! Reduce one connected group, recording unique values or a contradiction.
//! A pivot is unique only after all dependence on free variables has canceled.
protected void reduce(array(LinearRow) rows, string group)
{
    mapping(string:LinearRow) pivots = ([]);
    resolved[group] = ({});
    // Forward elimination: reuse existing pivots or normalize a new leading term.
    foreach (rows, LinearRow row) {
        while (sizeof(row->coefficients)) {
            // Lexical ordering makes the pivot rule independent of mapping iteration.
            string name = sort(indices(row->coefficients))[0];
            Gmp.mpq factor = row->coefficients[name];
            if (has_index(pivots, name)) subtract(row, pivots[name], factor);
            else {
                foreach (row->coefficients; string key; Gmp.mpq q) {
                    budget->spend(1, row->line, row->column);
                    row->coefficients[key] = [object(Gmp.mpq)](q / factor);
                    budget->coefficient(row->coefficients[key], row->line, row->column);
                }
                row->rhs /= factor;
                budget->coefficient(row->rhs, row->line, row->column);
                pivots[name] = row;
                break;
            }
        }
        // A zero left side with a nonzero right side proves inconsistency.
        if (!sizeof(row->coefficients) && row->rhs) {
            inconsistent = 1;
            return;
        }
    }

    // Resolve every pivot into free variables, allowing their terms to cancel.
    foreach (reverse(sort(indices(pivots))), string name) {
        LinearRow row = pivots[name];
        foreach (sort(indices(row->coefficients)), string dependency)
            if (dependency != name && has_index(pivots, dependency) &&
                has_index(row->coefficients, dependency))
                subtract(row, pivots[dependency], row->coefficients[dependency]);
        // A normalized pivot alone has no remaining free-variable contribution.
        if (sizeof(row->coefficients) == 1) {
            unique[name] = row->rhs;
            resolved[group] += ({name});
            discoveries += ({name});
        }
    }
}

//! Return a detached discovery-order list for the target's normalized group.
//! Canceled-only names have no group and therefore no exact resolutions.
array(string) resolution_order(string name)
{
    string|int(0..0) group = dependencies->group(name);
    return group && has_index(resolved, group) ? resolved[group] + ({}) : ({});
}

//! Return the complete pass discovery sequence for staged deduplication.
array(string) discovery_order() { return discoveries + ({}); }

//! Group normalized rows and reduce every group before returning a value.
//! Copy source rows before elimination; resource failures abort construction.
//! Reuse cumulative counters and, when staged, the original dependency graph.
protected void create(array(LinearRow) source,
                      LinearEquations.Internal.Budget limits,
                      LinearEquations.Internal.Groups|void graph)
{
    budget = limits;
    dependencies = graph || LinearEquations.Internal.Groups(budget);
    array(LinearRow) rows = ({});
    foreach (source, LinearRow original) {
        LinearRow row = original->duplicate();
        // Constant-only rows are either redundant or an immediate contradiction.
        if (!sizeof(row->coefficients)) {
            if (row->rhs) { inconsistent = 1; return; }
            continue;
        }
        rows += ({row});
        array(string) names = sort(indices(row->coefficients));
        dependencies->connect(names, row->line, row->column);
    }
    // Group after all unions, when representatives account for every equation.
    mapping(string:array(LinearRow)) groups = ([]);
    foreach (rows, LinearRow row) {
        string group = dependencies->group(indices(row->coefficients)[0]);
        if (!has_index(groups, group)) groups[group] = ({});
        groups[group] += ({row});
    }
    foreach (sort(indices(groups)), string group) {
        reduce(groups[group], group);
        // One contradictory group is enough to invalidate the whole system.
        if (inconsistent) return;
    }
}
