#pike 8.0
#pragma strict_types

//! One framed statement, retaining physical source coordinates and stream offset.
class Statement
{
    //! Statement text without its separator.
    string text;
    //! One-based physical line and zero-based starting column.
    int line, column;
    //! Zero-based character offset in the complete input stream.
    int offset;

    //! Capture provenance independently of later parsing or command execution.
    protected void create(string value, int number, int start, int position)
    {
        text = value; line = number; column = start; offset = position;
    }
}

protected string pending = "";
protected int line = 1, column, offset;
protected int statement_line = 1, statement_column, statement_offset;
protected int quoted_paths, quote;

//! Enable quoted load filenames for CLI input; equation-only files have no quoting.
protected void create(int|void paths)
{
    quoted_paths = paths || 0;
}

//! Frame incrementally at newlines or unquoted semicolons, across arbitrary chunks.
//! at_eof flushes the last fragment even without a separator. Empty statements are
//! retained so callers can preserve locations while ignoring them as appropriate.
array(Statement) feed(string chunk, int|void at_eof)
{
    array(Statement) result = ({});
    int start;
    for (int i = 0; i < sizeof(chunk); i++) {
        int character = chunk[i];
        if (character == '\n' || character == ';' && !quote) {
            if (i > start) pending += chunk[start..i-1];
            if (character == '\n' && has_suffix(pending, "\r"))
                pending = sizeof(pending) > 1 ? pending[..sizeof(pending)-2] : "";
            result += ({Statement(pending, statement_line, statement_column, statement_offset)});
            pending = "";
            quote = 0;
            offset++;
            if (character == '\n') { line++; column = 0; }
            else column++;
            statement_line = line; statement_column = column; statement_offset = offset;
            start = i+1;
            continue;
        }
        if (quote) {
            if (character == quote) quote = 0;
        } else if (quoted_paths && has_value("'\"", character)) {
            string prefix = pending + (i > start ? chunk[start..i-1] : "");
            if (sizeof(prefix) && has_value(" \t", prefix[-1]) &&
                String.trim_all_whites(prefix) == "load") quote = character;
        }
        column++; offset++;
    }
    if (start < sizeof(chunk)) pending += chunk[start..];
    if (at_eof) {
        result += ({Statement(pending, statement_line, statement_column, statement_offset)});
        pending = "";
    }
    return result;
}
