#pike 8.0
#pragma strict_types

//! Run sorted test_*.pike programs with this interpreter and the local modules.
//! Paths are relative to this script; stop at the first failing test.
protected int run_tests()
{
    string root = combine_path(getcwd(), dirname(__FILE__));
    string directory = combine_path(root, "tests");
    array(string)|int(0..0) names = get_dir(directory);
    if (!names) error("Cannot list %s: %s\n", directory, strerror(errno()));
    array(string) files = ({});
    foreach (sort(names), string name) {
        if (!glob("test_*.pike", name)) continue;
        string path = combine_path(directory, name);
        object(Stdio.Stat)|int(0..0) info = file_stat(path);
        if (!info) error("Cannot stat %s: %s\n", path, strerror(errno()));
        if (info->isreg) files += ({path});
    }
    if (!sizeof(files)) error("No Pike tests found.\n");
    // spawn_pike forwards module paths in priority order, before its extra arguments.
    master()->add_module_path(combine_path(root, "modules"));
    foreach (files, string path) {
        write("Running %s\n", basename(path));
        Process.Process child = Process.spawn_pike(({path}));
        int status = child->wait();
        if (status < 0) {
            werror("Test %s terminated abnormally.\n", basename(path));
            return 1;
        }
        if (status) return status;
    }
    return 0;
}

//! Preserve failing test exit codes; report runner errors with status 1.
int main()
{
    int status;
    mixed failure = catch { status = run_tests(); };
    if (failure) { werror("%s", describe_error(failure)); return 1; }
    return status;
}
