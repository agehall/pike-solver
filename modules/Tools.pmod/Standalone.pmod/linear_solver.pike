#pike 8.0
#pragma strict_types

//! Installed CLI entry point: pike -x linear_solver [--debug] [FILE].
inherit LinearEquationsCLI;

//! Pike's tool listing requires this runtime value, not just an AutoDoc comment.
constant description = "Exact equation solver and interactive CLI.";

//! Identify the installed launcher in help and argument-error messages.
protected void create()
{
    command_name = "pike -x linear_solver";
}
