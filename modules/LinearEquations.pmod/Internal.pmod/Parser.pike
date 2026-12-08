#pike 8.0
#pragma strict_types

import LinearEquations.Internal.Algebra;
import LinearEquations.Internal;

//! A retained nonlinear constraint and its original diagnostic/group metadata.
class PendingEquation
{
    //! Immutable expression and surviving dependencies before staged substitution.
    Expression expression;
    multiset(string) names;
    //! Original equation location for unsupported residual constraints.
    int line, column;

    //! Copy dependency ownership while sharing an immutable retained expression.
    protected void create(Expression value, multiset(string) dependencies, int l, int c)
    {
        expression = value;
        names = dependencies + (<>);
        line = l; column = c;
    }
}

//! Linear and retained equations plus every name, including canceled variables.
class ParsedInput
{
    array(LinearRow) rows = ({});
    array(PendingEquation) pending = ({});
    multiset(string) names = (<>);
}

protected LinearEquations.Internal.Budget budget;
protected LinearEquations.Internal.Tokenizer lexer;
protected LinearEquations.Internal.Tokenizer.Token token;
protected ParsedInput parsed = ParsedInput();

//! Create a single-use parser with fresh usage counters for the injected policy.
protected void create(LinearEquations.Budget policy)
{
    budget = LinearEquations.Internal.Budget(policy, "parse");
}

//! Replace the single-token lookahead, propagating lexical diagnostics.
protected void advance() { token = lexer->next(); }

//! Stop parsing with syntax_error at the current lookahead's location.
protected void expected(string description)
{
    throw(LinearEquations.SolverError("syntax_error", description,
                                     token->line, token->column));
}

//! Parse a unary sign or primary expression while accounting for recursive depth.
protected Expression unary()
{
    int line = token->line, column = token->column;
    budget->enter(line, column);
    Expression result;
    if (token->kind == '+' || token->kind == '-') {
        int negative = token->kind == '-';
        advance();
        result = unary();
        if (negative)
            result = Expression(number(-1, budget, line, column), line, column)
                     ->combine(result, '*', budget, line, column);
    } else if (token->kind == lexer->NUMBER) {
        result = Expression(number((int)token->text, budget, line, column), line, column);
        advance();
    } else if (token->kind == lexer->NAME) {
        // Keep lexical membership even when later polynomial operations cancel it.
        parsed->names[token->text] = 1;
        result = Expression(variable(token->text, budget), line, column);
        advance();
    } else if (token->kind == '(') {
        // Parentheses restart the full precedence hierarchy.
        advance();
        result = expression();
        if (token->kind != ')') expected("Expected ')'.");
        advance();
    } else expected("Expected an integer, identifier, unary sign, or '('.");
    // Only successful frames unwind; a diagnostic abandons this parser.
    budget->leave();
    return result;
}

//! Consume multiplication/division left to right, before additive operators.
protected Expression term()
{
    Expression result = unary();
    while (token->kind == '*' || token->kind == '/') {
        int op = token->kind, line = token->line, column = token->column;
        advance();
        result = result->combine(unary(), op, budget, line, column);
    }
    return result;
}

//! Consume addition/subtraction left to right using already-parsed terms.
protected Expression expression()
{
    Expression result = term();
    while (token->kind == '+' || token->kind == '-') {
        int op = token->kind;
        int line = token->line, column = token->column;
        advance();
        result = result->combine(term(), op, budget, line, column);
    }
    return result;
}

//! Parse and normalize every equation before exposing a System.
//! A Parser instance is single-use; failures throw source-located SolverError.
ParsedInput parse(string text)
{
    lexer = LinearEquations.Internal.Tokenizer(text, budget);
    advance();
    while (token->kind != lexer->END) {
        if (token->kind == lexer->NEWLINE) { advance(); continue; }
        int line = token->line, column = token->column;
        Expression left = expression();
        if (token->kind != '=') expected("Expected '='.");
        advance();
        // Combine both sides before checking degree, permitting cross-side cancellation.
        Expression equation = left->combine(expression(), '-', budget, line, column);
        if (token->kind != lexer->NEWLINE && token->kind != lexer->END)
            expected("Expected the end of the equation.");
        // Append every constraint: repeated left-hand variables are not assignments.
        if (equation->polynomial && equation->polynomial->is_linear())
            parsed->rows += ({equation->polynomial->linear_row(line, column)});
        else
            parsed->pending += ({PendingEquation(
                equation, equation->variables(budget), line, column)});
        if (token->kind == lexer->NEWLINE) advance();
    }
    // Skipping blank lines must not turn empty input into a valid empty system.
    if (!sizeof(parsed->rows) && !sizeof(parsed->pending))
        expected("Expected at least one equation.");
    return parsed;
}
