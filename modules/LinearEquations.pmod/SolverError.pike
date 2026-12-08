#pike 8.0
#pragma strict_types
inherit Error.Generic;

//! Stable diagnostic code and optional source location; message() is inherited.
//! A zero line/column means the failure has no specific input location.
string code;
//! 1-based source line, or zero when no input location applies.
int line;
//! 1-based character column, or zero when no input location applies.
int column;

//! Retain a diagnostic's stable fields and initialize Error.Generic's message.
//! Missing source coordinates default to zero.
protected void create(string kind, string description,
                      int|void source_line, int|void source_column)
{
    code = kind;
    line = source_line;
    column = source_column;
    ::create(line ? sprintf("%s at %d:%d: %s\n", code, line, column, description)
                  : sprintf("%s: %s\n", code, description));
}
