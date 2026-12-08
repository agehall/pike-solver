#pike 8.0
#pragma strict_types
import LinearEquations.Internal.Algebra;

//! Completed classification of one target over all defined complex solutions.
int inconsistent;
//! Empty means an infinite target projection; otherwise every distinct exact value.
array(LinearEquations.Internal.ExactRoots.Value) values = ({});
protected array(Polynomial) constraints = ({});
protected LinearEquations.Internal.Budget budget;
protected int next_inverse;

//! Encode an inverse without ever admitting a zero denominator.
//! Even a zero polynomial produces a constraint, proving no defined solution.
protected Polynomial inverse(Polynomial divisor, int line, int column)
{
    if (divisor->is_constant() && sizeof(divisor->terms))
        return number(1, budget, line, column)->divide(divisor, line, column);
    // NUL cannot occur in a parsed identifier, so private names never collide.
    Polynomial auxiliary = variable(sprintf("\0inverse%d", next_inverse++), budget);
    constraints += ({divisor->multiply(auxiliary, line, column)->add(
        number(1, budget, line, column), -1, line, column)});
    return auxiliary;
}

//! Compile the residual system and eliminate to one target with shared accounting.
protected void create(array(LinearRow) rows,
                      array(LinearEquations.Internal.Parser.PendingEquation) pending,
                      string target, LinearEquations.Internal.Budget limits)
{
    budget = limits;
    foreach (rows, LinearRow row) {
        budget->spend(sizeof(row->coefficients)+1, row->line, row->column);
        mapping(string:Gmp.mpq) terms = row->coefficients + ([]);
        if (row->rhs) terms[""] = [object(Gmp.mpq)](-row->rhs);
        constraints += ({Polynomial(terms, budget)});
    }
    foreach (pending, LinearEquations.Internal.Parser.PendingEquation equation)
        constraints += ({equation->expression->polynomialize(budget, inverse)});
    int line = pending[0]->line, column = pending[0]->column;
    LinearEquations.Internal.Groebner reduction =
        LinearEquations.Internal.Groebner(constraints, target, budget, line, column);
    inconsistent = reduction->inconsistent;
    if (inconsistent) return;
    array(Gmp.mpq)|int(0..0) polynomial = reduction->target_polynomial();
    if (polynomial)
        values = LinearEquations.Internal.ExactRoots.roots(polynomial, budget, line, column);
}
