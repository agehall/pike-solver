#pike 8.0
#pragma strict_types

//! Independent reference for the three equation forms in the supplied corpus.
//! Uses native integers, fraction-free elimination, and private exact fractions.
//! No production parser, solver, or rational implementation is loaded or reused.
protected string root = combine_path(getcwd(), dirname(__FILE__), "..");

protected int gcd(int a, int b)
{
    a = abs(a); b = abs(b);
    while (b) { int remainder = a % b; a = b; b = remainder; }
    return a;
}

//! Reduced exact fraction used only by the independent back-substitution.
class Fraction
{
    int numerator, denominator;

    protected void create(int n, int d)
    {
        if (!d) error("Zero denominator in the independent reference.\n");
        int divisor = gcd(n, d);
        numerator = n / divisor; denominator = d / divisor;
        if (denominator < 0) { numerator = -numerator; denominator = -denominator; }
    }

    Fraction minus(Fraction other)
    {
        return Fraction(numerator * other->denominator - other->numerator * denominator,
                        denominator * other->denominator);
    }

    Fraction times(Fraction other)
    {
        return Fraction(numerator * other->numerator, denominator * other->denominator);
    }
}

class Row
{
    mapping(string:int) coefficients;
    int rhs;

    protected void create(mapping(string:int) terms, int value)
    {
        coefficients = terms; rhs = value;
    }

    //! Remove canceled terms and common factors after each integer elimination.
    void normalize()
    {
        int divisor = abs(rhs);
        foreach (coefficients; string name; int coefficient) {
            if (!coefficient) m_delete(coefficients, name);
            else divisor = gcd(divisor, coefficient);
        }
        divisor = divisor || 1;
        rhs /= divisor;
        foreach (coefficients; string name; int coefficient)
            coefficients[name] = coefficient / divisor;
    }
}

class Input
{
    array(Row) equations = ({});
    multiset(string) names = (<>);
}

class Expression
{
    Fraction value;
    mapping(string:Fraction) free;

    protected void create(Fraction number, mapping(string:Fraction)|void terms)
    {
        value = number; free = terms || ([]);
    }
}

protected int identifier(string text)
{
    if (!sizeof(text)) return 0;
    for (int i = 0; i < sizeof(text); i++) {
        int ch = text[i];
        if (!(ch >= 'A' && ch <= 'Z' || ch >= 'a' && ch <= 'z' || ch == '_' ||
              i > 0 && ch >= '0' && ch <= '9')) return 0;
    }
    return 1;
}

protected int integer_literal(string text, int|void allow_plus)
{
    if (!sizeof(text)) return 0;
    int start = text[0] == '-' || allow_plus && text[0] == '+';
    if (start == sizeof(text)) return 0;
    for (int i = start; i < sizeof(text); i++)
        if (text[i] < '0' || text[i] > '9') return 0;
    return 1;
}

protected int decimal(string text)
{
    int start = text[0] == '-' || text[0] == '+';
    int value;
    for (int i = start; i < sizeof(text); i++) value = value * 10 + text[i] - '0';
    return text[0] == '-' ? -value : value;
}

//! Parse only constants, signed offsets, and midpoints; unsupported data fails.
Input parse(string data)
{
    for (int i = 0; i < sizeof(data); i++)
        if (data[i] > 127) error("Corpus input must be ASCII.\n");
    array(string) lines = replace(replace(data, "\r\n", "\n"), "\r", "\n") / "\n";
    if (!sizeof(lines[-1])) lines = sizeof(lines) > 1 ? lines[..sizeof(lines)-2] : ({});
    Input result = Input();
    foreach (lines; int number; string line) {
        array(string) equality = line / "=";
        if (sizeof(equality) != 2 || !identifier(equality[0]))
            error("Unsupported corpus equation at line %d: %s\n", number+1, line);
        string lhs = equality[0], rhs = equality[1];
        mapping(string:int) row = ([lhs:1]);
        result->names[lhs] = 1;
        function(string,int:void) add = lambda(string name, int coefficient) {
            result->names[name] = 1;
            row[name] += coefficient;
        };
        int value, matched;
        if (integer_literal(rhs)) {
            value = decimal(rhs);
            matched = 1;
        } else if (has_prefix(rhs, "(") && has_suffix(rhs, ")/2")) {
            array(string) pair = rhs[1..sizeof(rhs)-4] / "+";
            if (sizeof(pair) == 2 && identifier(pair[0]) && identifier(pair[1])) {
                row[lhs] = 2;
                add(pair[0], -1); add(pair[1], -1);
                matched = 1;
            }
        } else {
            for (int i = 1; i < sizeof(rhs); i++) {
                if (has_value("+-", rhs[i]) && identifier(rhs[..i-1]) &&
                    integer_literal(rhs[i..], 1)) {
                    add(rhs[..i-1], -1); value = decimal(rhs[i..]);
                    matched = 1;
                    break;
                }
            }
        }
        if (!matched) error("Unsupported corpus form at line %d: %s\n", number+1, line);
        Row equation = Row(row, value);
        equation->normalize();
        result->equations += ({equation});
    }
    return result;
}

typedef array(string)|object(Val.Null) Expectation;

//! Compute the same fixture schema as the original verifier, preserving raw-byte SHA.
mapping(string:mixed) reference(string(8bit) data)
{
    Input input = parse(data);
    mapping(string:Row) pivots = ([]);
    int consistent = 1;
    // Cross-multiply and reduce common factors instead of using rational row operations.
    foreach (input->equations, Row source) {
        Row row = Row(source->coefficients + ([]), source->rhs);
        while (sizeof(row->coefficients)) {
            string name = sort(indices(row->coefficients))[0];
            Row pivot = pivots[name];
            if (!pivot) { pivots[name] = row; break; }
            int scale = pivot->coefficients[name], factor = row->coefficients[name];
            foreach (indices(row->coefficients) | indices(pivot->coefficients), string key)
                row->coefficients[key] = scale * row->coefficients[key] -
                                         factor * pivot->coefficients[key];
            row->rhs = scale * row->rhs - factor * pivot->rhs;
            row->normalize();
        }
        if (!sizeof(row->coefficients) && row->rhs) consistent = 0;
    }

    // Track free-variable coefficients so a satisfying witness alone cannot imply uniqueness.
    mapping(string:Expression) expressions = ([]);
    array(string) ordered = sort(indices(pivots));
    for (int i = sizeof(ordered)-1; i >= 0; i--) {
        string name = ordered[i];
        Row row = pivots[name];
        Expression value = Expression(Fraction(row->rhs, row->coefficients[name]));
        foreach (row->coefficients; string dependency; int coefficient) {
            if (dependency == name) continue;
            Fraction factor = Fraction(coefficient, row->coefficients[name]);
            Expression other = expressions[dependency] ||
                Expression(Fraction(0, 1), ([dependency:Fraction(1, 1)]));
            value->value = value->value->minus(factor->times(other->value));
            foreach (other->free; string variable; Fraction q) {
                Fraction current = value->free[variable] || Fraction(0, 1);
                Fraction updated = current->minus(factor->times(q));
                if (updated->numerator) value->free[variable] = updated;
                else m_delete(value->free, variable);
            }
        }
        expressions[name] = value;
    }

    if (consistent) {
        // Set every free variable to zero and check all original integer rows.
        mapping(string:Fraction) witness = ([]);
        foreach (indices(input->names), string name)
            witness[name] = expressions[name] ? expressions[name]->value : Fraction(0, 1);
        foreach (input->equations, Row row) {
            Fraction residual = Fraction(row->rhs, 1);
            foreach (row->coefficients; string name; int coefficient)
                residual = residual->minus(Fraction(coefficient, 1)->times(witness[name]));
            if (residual->numerator)
                error("Independent satisfying assignment has a nonzero residual.\n");
        }
    }

    mapping(string:Expectation) values = ([]);
    foreach (sort(indices(input->names)), string name) {
        Expression expression = expressions[name];
        if (consistent && expression && !sizeof(expression->free))
            values[name] = ({(string)expression->value->numerator,
                             (string)expression->value->denominator});
        else values[name] = Val.null;
    }
    return (["sha256":String.string2hex(Crypto.SHA256.hash(data)),
             "equations":sizeof(input->equations), "rank":sizeof(pivots),
             "consistent":consistent ? Val.true : Val.false, "values":values]);
}

protected string(8bit) read_source(string path)
{
    string|int(0..0) data = Stdio.read_file(path);
    if (!stringp(data)) error("Cannot read %s: %s\n", path, strerror(errno()));
    return [string(8bit)] data;
}

protected void verify(string mode)
{
    mapping(string:mixed) result = reference(read_source(combine_path(root, "equations.txt")));
    string fixture = combine_path(root, "tests", "fixtures", "corpus.json");
    if (mode == "--write") {
        if (!Stdio.mkdirhier(dirname(fixture)))
            error("Cannot create fixture directory: %s\n", strerror(errno()));
        string json = Standards.JSON.encode(result,
            Standards.JSON.HUMAN_READABLE | Standards.JSON.PIKE_CANONICAL) + "\n";
        if (Stdio.write_file(fixture, json) != sizeof(json))
            error("Cannot write complete fixture %s: %s\n", fixture, strerror(errno()));
    } else if (!equal(Standards.JSON.decode(read_source(fixture)), result))
        error("Corpus fixture disagrees with the independent exact reference.\n");
    mapping(string:Expectation) values = [mapping(string:Expectation)] result->values;
    int unique;
    foreach (values;; Expectation value) if (arrayp(value)) unique++;
    write("%d equations, %d variables, rank %d, consistent=%s, %d unique, %d undetermined\n",
          [int]result->equations, sizeof(values), [int]result->rank,
          result->consistent == Val.true ? "True" : "False", unique, sizeof(values)-unique);
}

//! --check never rewrites expectations; --write is explicit fixture regeneration.
int main(int argc, array(string) argv)
{
    if (argc == 2 && (argv[1] == "--help" || argv[1] == "-h")) {
        write("Usage: pike tests/verify_corpus.pike --check|--write\n");
        return 0;
    }
    if (argc != 2 || argv[1] != "--check" && argv[1] != "--write") {
        werror("Usage: pike tests/verify_corpus.pike --check|--write\n");
        return 2;
    }
    mixed failure = catch { verify(argv[1]); };
    if (failure) { werror("%s", describe_error(failure)); return 1; }
    return 0;
}
