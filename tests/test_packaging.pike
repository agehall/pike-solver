#pike 8.0
inherit "TestSupport.pike";

protected string root = combine_path(dirname(__FILE__), "..");
protected string pike = Process.search_path(master()->_pike_file_name);

//! Copy an isolated fixture using only Pike filesystem operations.
void copy_tree(string source, string destination)
{
    object info = file_stat(source);
    if (!info) error("Cannot stat %s\n", source);
    if (info->isdir) {
        if (!Stdio.mkdirhier(destination)) error("Cannot create %s\n", destination);
        array(string) names = get_dir(source);
        if (!names) error("Cannot list %s\n", source);
        foreach (names, string name)
            copy_tree(combine_path(source, name), combine_path(destination, name));
    } else if (!Stdio.cp(source, destination)) error("Cannot copy %s\n", source);
}

//! Build and install a PMAR under a disposable HOME, never into the user's modules.
int main()
{
    string temporary = combine_path(getenv("TMPDIR") || getenv("TEMP") || getenv("TMP") || getcwd(),
        "linear-equations-package-test." + String.string2hex(Crypto.Random.random_string(12)));
    check(mkdir(temporary, 0700), "Create an isolated packaging workspace");
    mixed failure = catch {
        string version = LinearEquations.VERSION;
        string archive = combine_path(temporary, "output with spaces", "solver.pmar");
        string no_tools = combine_path(temporary, "no external tools");
        if (!mkdir(no_tools)) error("Cannot create an empty executable search path.\n");
        mapping(string:mixed) build = Process.run(
            ({pike, combine_path(root, "package.pike"), archive}),
            (["cwd":temporary, "env":getenv() + (["PATH":no_tools])]));
        check(build->exitcode == 0 && file_stat(archive) && !sizeof(build->stderr),
              sprintf("Build a PMAR outside the checkout with no external tools on PATH: %O", build));

        Filesystem.Tar package = Filesystem.Tar(archive);
        object contents = package->cd("LinearEquations-" + version);
        check(contents->open("METADATA.TXT", "r")->read() ==
              "MODULE=LinearEquations,LinearEquationsCLI,LinearEquationsInput,LinearEquationsReadline,"
              "Tools.Standalone.linear_solver\nVERSION=" + version + "\nPLATFORM=any/any\n",
              "Archive declares version, all bundled modules, and portable Pike sources");
        check(contents->stat("MODULE/LinearEquations.pmod/Internal.pmod/PolynomialSolver.pike") &&
              contents->stat("MODULE/LinearEquationsCLI.pike") &&
              contents->stat("MODULE/LinearEquationsReadline.pike") &&
              contents->stat("MODULE/LinearEquationsInput.pike") &&
              contents->stat("MODULE/Tools.pmod/Standalone.pmod/linear_solver.pike") &&
              contents->open("LICENCE.md", "r")->read() ==
                  Stdio.read_file(combine_path(root, "LICENCE.md")) &&
              !contents->stat("MODULE/Tools.pmod/Standalone.pmod/linear_equations.pike") &&
              !contents->stat("AGENTS.md") && !contents->stat("IMPLEMENTATION_PLAN.md") &&
              !contents->stat("tests"),
              "Archive includes solver, terminal support, native CLI and licence, not development files");

        string original = Stdio.read_file(archive);
        mapping(string:mixed) repeated = Process.run(
            ({pike, combine_path(root, "package.pike"), archive}));
        check(repeated->exitcode == 1 && has_value(repeated->stderr, "Refusing to overwrite") &&
              Stdio.read_file(archive) == original, "Existing archives are never overwritten");
        mapping(string:mixed) old_arguments = Process.run(
            ({pike, combine_path(root, "package.pike"), "0.0.0-test", archive}));
        check(old_arguments->exitcode == 2 && Stdio.read_file(archive) == original,
              "Reject a separate version argument rather than overriding the module version");

        string checkout = combine_path(temporary, "source tree with spaces");
        check(Stdio.mkdirhier(checkout), "Create an isolated source tree with spaces in its path");
        foreach (({"modules", "package.pike", "README.md", "LICENCE.md", "DESIGN.md", "GLOSSARY.md",
                   "equations.txt"}), string path)
            copy_tree(combine_path(root, path), combine_path(checkout, path));
        check(Stdio.write_file(combine_path(checkout, "modules/exclude.pike.o"), "cache") &&
              Stdio.write_file(combine_path(checkout, "modules/unrelated.txt"), "not a module"),
              "Seed build artifacts that must not ship");
        string module_path = combine_path(checkout, "modules/LinearEquations.pmod/module.pmod");
        string module_source = Stdio.read_file(module_path);
        string declaration = sprintf("constant VERSION = %O;", version);
        foreach (({"", "../escape", "1.0\nMODULE=Other", "-1", "1.0\n", "1.0\0"}),
                 string invalid_version) {
            if (!Stdio.write_file(module_path, replace(module_source, declaration,
                    sprintf("constant VERSION = %O;", invalid_version))))
                error("Cannot set the isolated module version.\n");
            string invalid_archive = combine_path(temporary, "invalid.pmar");
            mapping(string:mixed) invalid = Process.run(
                ({pike, combine_path(checkout, "package.pike"), invalid_archive}));
            check(invalid->exitcode == 1 && has_value(invalid->stderr, "Module VERSION must") &&
                  !file_stat(invalid_archive), "Reject unsafe or malformed module versions");
        }
        if (!Stdio.write_file(module_path, replace(module_source, declaration, "")))
            error("Cannot remove the isolated module version.\n");
        mapping(string:mixed) missing_version = Process.run(
            ({pike, "-M", combine_path(root, "modules"), combine_path(checkout, "package.pike"),
              combine_path(temporary, "missing.pmar")}));
        check(missing_version->exitcode == 1 &&
              has_value(missing_version->stderr, "Cannot read LinearEquations.VERSION") &&
              !file_stat(combine_path(temporary, "missing.pmar")),
              sprintf("A missing module version fails explicitly without publishing an archive: %O",
                      missing_version));
        if (!Stdio.write_file(module_path, replace(module_source, declaration,
                "constant VERSION = \"1.2.3\";")))
            error("Cannot set the isolated release version.\n");
        string long_relative = "a"*60 + "/" + "b"*60 + "/leaf.pike";
        string long_source = combine_path(checkout, "modules", long_relative);
        string payload = "/*" + "x"*600 + "*/\n";
        if (!Stdio.mkdirhier(dirname(long_source)) || !Stdio.write_file(long_source, payload))
            error("Cannot create a long USTAR path fixture.\n");
        mapping(string:mixed) defaults = Process.run(
            ({pike, combine_path(checkout, "package.pike")}), (["cwd":temporary]));
        string default_archive = combine_path(checkout, "dist/LinearEquations-1.2.3.pmar");
        check(defaults->exitcode == 0 && !!file_stat(default_archive),
              "Default output is relative to the source root, including paths with spaces");
        object filtered = Filesystem.Tar(default_archive)->cd("LinearEquations-1.2.3");
        check(filtered->stat("MODULE/LinearEquations.pmod/module.pmod") &&
              !filtered->stat("MODULE/exclude.pike.o") && !filtered->stat("MODULE/unrelated.txt"),
              "Package only Pike sources, excluding compiled caches and unrelated files");
        check(has_value(filtered->open("METADATA.TXT", "r")->read(), "\nVERSION=1.2.3\n") &&
              has_value(filtered->open("MODULE/LinearEquations.pmod/module.pmod", "r")->read(),
                        "constant VERSION = \"1.2.3\";"),
              "Changing the local module version updates the archive name, metadata and source");
        check(filtered->open("MODULE/" + long_relative, "r")->read() == payload,
              "USTAR prefix fields and block padding preserve long paths and multi-block files");
        string embedded_output = combine_path(checkout, "modules", "build.pike");
        mapping(string:mixed) embedded = Process.run(
            ({pike, combine_path(checkout, "package.pike"), embedded_output}));
        check(embedded->exitcode == 0 &&
              !Filesystem.Tar(embedded_output)->cd("LinearEquations-1.2.3")->
                  stat("MODULE/build.pike"),
              "An output with a source extension inside modules is never included in itself");
        if (!rm(embedded_output)) error("Cannot remove the embedded-output fixture.\n");
        if (!Stdio.write_file(module_path, replace(module_source, declaration,
                sprintf("constant VERSION = %O;", "1" + "0"*200))))
            error("Cannot set the overlong archive-path fixture.\n");
        string overlong_archive = combine_path(temporary, "overlong.pmar");
        mapping(string:mixed) overlong = Process.run(
            ({pike, combine_path(checkout, "package.pike"), overlong_archive}));
        check(overlong->exitcode == 1 && has_value(overlong->stderr, "USTAR field is too long") &&
              !file_stat(overlong_archive), "Unrepresentable USTAR paths fail without leaving output");
        if (!Stdio.write_file(module_path, replace(module_source, declaration,
                "constant VERSION = \"1.2.3\";")))
            error("Cannot restore the isolated release version.\n");
        if (!rm(combine_path(checkout, "README.md"))) error("Cannot remove the failure fixture.\n");
        string failed_archive = combine_path(temporary, "incomplete.pmar");
        mapping(string:mixed) failed = Process.run(
            ({pike, combine_path(checkout, "package.pike"), failed_archive}));
        check(failed->exitcode == 1 && has_value(failed->stderr, "Cannot read") &&
              !file_stat(failed_archive), "A failed build removes its incomplete output");

        string home = combine_path(temporary, "isolated home");
        string modules = combine_path(home, "lib/pike/modules");
        check(Stdio.mkdirhier(modules), "Create the local installer destination");
        mapping(string:string) environment = getenv() + (["HOME":home, "USERPROFILE":home]);
        m_delete(environment, "PIKE_MODULE_PATH");
        mapping(string:mixed) location = Process.run(
            ({pike, "-e", "write(\"%s\", System.get_home());"}),
            (["env":environment, "cwd":temporary]));
        check(location->exitcode == 0 && location->stdout == home,
              "Installer HOME resolves only to the disposable test directory");
        mapping(string:mixed) installed = Process.run(
            ({pike, "-x", "pmar_install", "--local", archive}),
            (["env":environment, "cwd":temporary]));
        check(installed->exitcode == 0,
              sprintf("Install with Pike's native PMAR installer: %O", installed));

        mapping(string:mixed) library = Process.run(
            ({pike, "-M", modules, "-e",
              "object result = LinearEquations.parse(\"x=y+1;y=1/2\")->solve(\"x\");"
              "write(\"%s\\n%s\\n\", LinearEquations.VERSION, result->value->format());"}),
            (["env":environment, "cwd":temporary]));
        check(library->exitcode == 0 && library->stdout == version + "\n3/2\n" &&
              !sizeof(library->stderr),
              "Installed library exposes the packaged version and solves without source paths");
        mapping(string:mixed) cli = Process.run(
            ({pike, "-M", modules, "-x", "linear_solver"}),
            (["env":environment, "cwd":temporary,
              "stdin":"x*x+x=12;solve x;replace 1 x=7;solve x;list x;clear;list"]));
        check(cli->exitcode == 0 && !sizeof(cli->stderr) &&
              cli->stdout == "x = {-4, 3}\nReplaced equation 1.\nx = 7\n1: x=7\n"
                             "Cleared all equations.\nNo equations loaded.\n",
              "Installed CLI runs exact solving and editing without the checkout");
        mapping(string:mixed) help = Process.run(
            ({pike, "-M", modules, "-x", "linear_solver", "--help"}),
            (["env":environment, "cwd":temporary]));
        check(help->exitcode == 0 && !sizeof(help->stderr) &&
              has_value(help->stdout, "Usage: pike -x linear_solver [--debug] [FILE]") &&
              has_value(help->stdout, "replace ID EQUATION"),
              "Installed native tool forwards command-line options");
        mapping(string:mixed) discovery = Process.run(
            ({pike, "-M", modules, "-x"}), (["env":environment, "cwd":temporary]));
        string listing = discovery->stdout + discovery->stderr;
        check(discovery->exitcode == 1 && has_value(listing, "\n linear_solver ") &&
              has_value(listing, "Exact equation solver and interactive CLI."),
              "Installed CLI appears with its description in Pike's real tool listing");
    };
    if (!Stdio.recursive_rm(temporary)) error("Cannot clean up %s\n", temporary);
    if (failure) throw(failure);
    done();
}
