#pike 8.0
#pragma strict_types

//! Shared normalized dependency graph for elimination and staged trace grouping.
protected mapping(string:string) parents = ([]);
protected LinearEquations.Internal.Budget budget;

//! Use the owning solve attempt's cumulative accounting.
protected void create(LinearEquations.Internal.Budget limits) { budget = limits; }

//! Return a registered name's representative, compressing its parent path.
//! Unregistered names have no normalized group and return zero.
string|int(0..0) group(string name)
{
    if (!has_index(parents, name)) return 0;
    string current = name;
    while (parents[current] != current) current = parents[current];
    while (parents[name] != name) {
        string next = parents[name];
        parents[name] = current;
        name = next;
    }
    return current;
}

//! Register and join co-occurring names, keeping a stable lexical representative.
void connect(array(string) names, int line, int column)
{
    foreach (names, string name) {
        budget->spend(1, line, column);
        if (!has_index(parents, name)) parents[name] = name;
    }
    foreach (names[1..], string name) {
        string a = group(names[0]), b = group(name);
        if (a < b) parents[b] = a;
        else parents[a] = b;
    }
}
