#pike 8.0
#pragma strict_types

//! Nonpunctuation token kinds; punctuation uses its ASCII character code.
enum Kind {
    //! End of the supplied text.
    END,
    //! Unsigned decimal integer; values above ASCII avoid punctuation collisions.
    NUMBER = 256,
    //! Case-sensitive ASCII identifier, including underscores.
    NAME,
    //! Equation separator: LF, CRLF, or a semicolon.
    NEWLINE
};

//! Token spelling and its 1-based starting location in the original text.
class Token
{
    int kind;
    string text;
    int line;
    int column;

    //! Retain the token kind, original spelling, and starting line/column.
    protected void create(int k, string t, int l, int c)
    {
        kind = k; text = t; line = l; column = c;
    }
}

protected string source;
protected int offset;
protected int line = 1;
protected int column = 1;
protected int count;
protected LinearEquations.Internal.Budget budget;

//! Start at line/column one after checking the input-size budget.
protected void create(string text, LinearEquations.Internal.Budget limits)
{
    budget = limits;
    budget->check("input", sizeof(text), 1, 1);
    source = text;
}

//! Recognize a valid first identifier character, including underscore.
protected int letter(int c)
{
    return c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c == '_';
}

//! Recognize an ASCII decimal digit, without locale-dependent character classes.
protected int digit(int c) { return c >= '0' && c <= '9'; }

//! Read one token without evaluating input as Pike.
//! Throw source-located syntax_error or resource_limit on invalid/excessive input.
Token next()
{
    budget->check("tokens", ++count, line, column);
    // Skip horizontal whitespace but preserve equation separators.
    while (offset < sizeof(source) &&
           (source[offset] == ' ' || source[offset] == '\t')) {
        offset++; column++;
    }
    if (offset == sizeof(source)) return Token(END, "", line, column);
    int start = offset, l = line, c = column;
    int ch = source[offset++];
    column++;
    if (ch == ';') return Token(NEWLINE, ";", l, c);
    // Treat CRLF as one separator; a standalone carriage return is invalid.
    if (ch == '\n' || ch == '\r' && offset < sizeof(source) && source[offset] == '\n') {
        if (ch == '\r') offset++;
        line++; column = 1;
        return Token(NEWLINE, "\n", l, c);
    }
    if (letter(ch) || digit(ch)) {
        // Only identifiers may continue with letters; 2x remains two tokens.
        int kind = letter(ch) ? NAME : NUMBER;
        while (offset < sizeof(source) &&
               (digit(source[offset]) || kind == NAME && letter(source[offset]))) {
            offset++; column++;
        }
        budget->check("token_length", offset - start, l, c);
        return Token(kind, source[start..offset-1], l, c);
    }
    // Single-character operators pass through; other characters are diagnostics.
    if (has_value("+-*/()=", ch)) return Token(ch, source[start..start], l, c);
    throw(LinearEquations.SolverError("syntax_error",
          sprintf("Unexpected character %O.", source[start..start]), l, c));
}
