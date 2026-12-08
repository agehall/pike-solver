#pike 8.0
#pragma strict_types
inherit Stdio.Readline;

protected array(string) commands;
protected function(:array(string)) variable_names;

//! Recognize identifier characters without treating equation punctuation as text.
protected int identifier_character(int character)
{
    return character >= 'A' && character <= 'Z' ||
           character >= 'a' && character <= 'z' ||
           character >= '0' && character <= '9' || character == '_';
}

//! Replace just the identifier around the cursor, retaining operators and arguments.
//! Ambiguity extends a common prefix or lists matches without discarding a suffix.
protected void complete_identifier(string text, int cursor, int minimum, int limit,
                                   int with_commands)
{
    if (cursor < minimum) { get_output_controller()->beep(); return; }
    int start = cursor, end = cursor;
    while (start > minimum && identifier_character(text[start-1])) start--;
    while (end < limit && identifier_character(text[end])) end++;
    with_commands = with_commands && start == minimum;
    if (start < end && text[start] >= '0' && text[start] <= '9') {
        get_output_controller()->beep();
        return;
    }
    string prefix = cursor > start ? text[start..cursor-1] : "";
    string suffix = cursor < end ? text[cursor..end-1] : "";
    array(string) candidates = variable_names();
    if (with_commands) candidates = sort(Array.uniq(candidates + commands));
    array(string) matches = filter(candidates, lambda(string name) {
        return has_prefix(name, prefix) && has_suffix(name, suffix);
    });
    if (sizeof(matches) == 1) {
        string replacement = matches[0];
        if (with_commands && has_value(commands, replacement) && end == limit)
            replacement += " ";
        delete(start, end);
        insert(replacement, start);
    } else if (sizeof(matches)) {
        string common = String.common_prefix(matches);
        if (!sizeof(suffix) && sizeof(common) > sizeof(prefix))
            insert(common[sizeof(prefix)..], cursor);
        else list_completions(matches);
    } else get_output_controller()->beep();
}

//! Select completion from command context, including unfinished equation expressions.
protected void complete()
{
    string text = gettext();
    int cursor = getcursorpos(), start;
    int limit = sizeof(text);
    object(LinearEquationsInput) input = LinearEquationsInput(1);
    foreach (input->feed(text, 1), LinearEquationsInput.Statement statement) {
        int end = statement->offset + sizeof(statement->text);
        if (cursor >= statement->offset && cursor <= end) {
            start = statement->offset;
            limit = end;
            break;
        }
    }
    while (start < limit && has_value(" \t", text[start])) start++;
    int end = start;
    while (end < limit && !has_value(" \t", text[end])) end++;
    if (cursor < start) { get_output_controller()->beep(); return; }
    string command = end > start ? text[start..end-1] : "";
    int argument = end;
    while (argument < limit && has_value(" \t", text[argument])) argument++;
    string argument_text = argument < limit ? text[argument..limit-1] : "";
    int equation = limit > start && has_value(text[start..limit-1], '=') &&
        (!has_value(commands, command) || has_prefix(argument_text, "="));
    if (equation || !has_value(commands, command) || cursor <= end) {
        complete_identifier(text, cursor, start, limit, cursor <= end && !equation);
        return;
    }
    if (command == "load") { complete_path(text, cursor, argument, limit); return; }
    if (command == "replace") {
        while (argument < limit && !has_value(" \t", text[argument])) argument++;
        if (cursor <= argument) { get_output_controller()->beep(); return; }
        while (argument < limit && has_value(" \t", text[argument])) argument++;
        complete_identifier(text, cursor, argument, limit, 0);
    } else if (command == "solve" || command == "list") {
        if (command == "list" &&
            (has_value(argument_text, '*') || has_value(argument_text, '?'))) {
            get_output_controller()->beep();
            return;
        }
        complete_identifier(text, cursor, argument, limit, 0);
    } else get_output_controller()->beep();
}

//! Complete the literal load path without shell expansion; preserve quoting.
//! Close an unfinished quote only for a unique file, not for directories.
protected void complete_path(string text, int cursor, int start, int limit)
{
    while (start < limit && has_value(" \t", text[start])) start++;
    int argument_start = start;
    int quote;
    if (start < limit && has_value("'\"", text[start])) quote = text[start++];
    int end = limit;
    if (quote && end > start && text[end-1] == quote) end--;
    if (cursor < start) { get_output_controller()->beep(); return; }
    cursor = min(cursor, end);
    string prefix = cursor > start ? text[start..cursor-1] : "";
    string suffix = cursor < end ? text[cursor..end-1] : "";
    array(string) parts = prefix / "/";
    string base = parts[-1];
    int boundary = sizeof(prefix)-sizeof(base);
    string head = boundary ? prefix[..boundary-1] : "";
    string directory = sizeof(head) ? head : ".";
    array(string)|int(0..0) entries = get_dir(directory);
    if (!entries) {
        message(sprintf("Cannot list %s: %s", directory, strerror(errno())));
        return;
    }
    array(string) matches = ({});
    foreach (sort(entries), string entry) {
        if (!has_prefix(entry, base) ||
            (has_prefix(entry, ".") && !has_prefix(base, "."))) continue;
        string candidate = head + entry;
        object(Stdio.Stat)|int(0..0) info = file_stat(candidate);
        if (!info) {
            message(sprintf("Cannot inspect %s: %s", candidate, strerror(errno())));
            return;
        }
        if (info->isdir) candidate += "/";
        if (sizeof(suffix) && !has_suffix(candidate, suffix)) continue;
        matches += ({candidate});
    }
    if (!quote && sizeof(matches) && has_value(String.common_prefix(matches), ';')) {
        message("Quote filenames containing ';' before completing them.");
        return;
    }
    if (sizeof(matches) == 1) {
        string candidate = matches[0];
        string wrapper = quote ? sprintf("%c", quote) : "";
        // A literal leading quote must not become the command's quote delimiter.
        if (!quote && has_value("'\"", candidate[0])) candidate = "./" + candidate;
        string replacement = wrapper + candidate;
        if (!has_suffix(candidate, "/")) replacement += wrapper;
        delete(argument_start, limit);
        insert(replacement, argument_start);
    } else if (sizeof(matches)) {
        string common = String.common_prefix(matches);
        // Do not discard text after a cursor positioned inside an ambiguous path.
        if (!sizeof(suffix) && sizeof(common) > sizeof(prefix)) {
            string extra = common[sizeof(prefix)..];
            if (!quote && !sizeof(prefix) && has_value("'\"", extra[0])) extra = "./" + extra;
            insert(extra, cursor);
        } else list_completions(matches);
    } else get_output_controller()->beep();
}

//! Start terminal editing with Pike's bounded, initially empty session history.
//! Nothing loads from or saves to a history file.
//! Fetch variable names on each Tab so edits and loads cannot leave stale candidates.
protected void create(array(string) available, function(:array(string)) names)
{
    commands = sort(available + ({}));
    variable_names = names;
    ::create(Stdio.stdin, 0, Stdio.stdout);
    enable_history(({}));
    get_input_controller()->bind("^I", complete);
}
