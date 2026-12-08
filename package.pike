#pike 8.0
#pragma strict_types

//! Build a source-only PMAR using Pike alone, from any working directory.
protected string root = combine_path(getcwd(), dirname(__FILE__));

//! Minimal USTAR writer for regular files and their parent directories.
//! Exclusive creation protects existing outputs; exit cleanup removes failed builds.
class TarWriter
{
    protected Stdio.File stream = Stdio.File();
    protected string output;
    protected int complete;
    protected int timestamp = time();
    protected multiset(string) directories = (<>);

    protected void create(string path)
    {
        output = path;
        if (!stream->open(output, "wcx", 0644)) {
            if (file_stat(output, 1)) error("Refusing to overwrite %s\n", output);
            error("Cannot create %s: %s\n", output, strerror(errno()));
        }
        atexit(cleanup);
    }

    protected void cleanup()
    {
        if (complete) return;
        if (stream->is_open() && !stream->close())
            werror("Cannot close incomplete archive %s: %s\n", output, strerror(errno()));
        if (!rm(output))
            werror("Cannot remove incomplete archive %s: %s\n", output, strerror(errno()));
    }

    protected string field(string value, int width)
    {
        if (sizeof(value) > width) error("USTAR field is too long: %O\n", value);
        return value + "\0" * (width - sizeof(value));
    }

    protected string octal(int value, int width)
    {
        string digits = sprintf("%o", value);
        if (value < 0 || sizeof(digits) >= width)
            error("Value does not fit a USTAR numeric field: %d\n", value);
        return "0" * (width - 1 - sizeof(digits)) + digits + "\0";
    }

    protected void write_bytes(string data)
    {
        int written = stream->write(data);
        if (written != sizeof(data))
            error("Incomplete write to %s: wrote %d of %d bytes (%s).\n",
                  output, written, sizeof(data), strerror(stream->errno()));
    }

    protected void record(string path, string data, int directory)
    {
        string name = path, prefix = "";
        if (sizeof(name) > 100) {
            for (int i = sizeof(name)-2; i > 0; i--) {
                if (name[i] == '/' && i <= 155 && sizeof(name)-i-1 <= 100) {
                    prefix = name[..i-1];
                    name = name[i+1..];
                    break;
                }
            }
        }
        string header = field(name, 100) + octal(directory ? 0755 : 0644, 8) +
            octal(0, 8) + octal(0, 8) + octal(sizeof(data), 12) + octal(timestamp, 12) +
            "        " + (directory ? "5" : "0") + field("", 100) + "ustar\0" + "00" +
            field("", 32) + field("", 32) + octal(0, 8) + octal(0, 8) +
            field(prefix, 155) + field("", 12);
        int checksum;
        for (int i = 0; i < sizeof(header); i++) checksum += header[i];
        header = header[..147] + sprintf("%06o\0 ", checksum) + header[156..];
        write_bytes(header);
        write_bytes(data);
        write_bytes("\0" * ((512 - sizeof(data) % 512) % 512));
    }

    protected void directory(string path)
    {
        if (!sizeof(path) || path == "." || directories[path]) return;
        directory(dirname(path));
        record(path + "/", "", 1);
        directories[path] = 1;
    }

    //! Append one file, creating portable parent-directory records as necessary.
    void add(string path, string data)
    {
        directory(dirname(path));
        record(path, data, 0);
    }

    //! Finish the archive; only a successfully closed file survives exit cleanup.
    void finish()
    {
        write_bytes("\0" * 1024);
        if (!stream->close()) error("Cannot close %s: %s\n", output, strerror(errno()));
        complete = 1;
    }
}

//! Enumerate only regular Pike sources, without following symbolic links.
protected array(string) sources(string directory, string prefix)
{
    array(string)|int(0..0) names = get_dir(directory);
    if (!names) error("Cannot list %s: %s\n", directory, strerror(errno()));
    array(string) result = ({});
    foreach (sort(names), string name) {
        string path = combine_path(directory, name);
        object(Stdio.Stat)|int(0..0) info = file_stat(path, 1);
        if (!info) error("Cannot stat %s: %s\n", path, strerror(errno()));
        string relative = prefix + name;
        if (info->isdir) result += sources(path, relative + "/");
        else if (info->isreg && (has_suffix(name, ".pike") || has_suffix(name, ".pmod")))
            result += ({relative});
    }
    return result;
}

protected string read_source(string path)
{
    string|int(0..0) data = Stdio.read_file(path);
    if (!stringp(data)) error("Cannot read %s: %s\n", path, strerror(errno()));
    return data;
}

//! Resolve the local module at runtime, never an installed copy or a version override.
protected string release_version()
{
    master()->add_module_path(combine_path(root, "modules"));
    object module = compile_file(combine_path(root, "modules/LinearEquations.pmod/module.pmod"))();
    mixed value = module->VERSION;
    if (!stringp(value)) error("Cannot read LinearEquations.VERSION from the local module.\n");
    string version = [string] value;
    string allowed = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz._+-";
    int valid = sizeof(version) && has_value("0123456789", version[0]);
    for (int i = 0; valid && i < sizeof(version); i++) valid = has_value(allowed, version[i]);
    if (!valid)
        error("Module VERSION must start with a digit and contain only letters, digits, . _ + or -.\n");
    return version;
}

protected void build(string|void destination)
{
    string version = release_version();
    string name = "LinearEquations-" + version;
    string output = combine_path(getcwd(), destination || combine_path(root, "dist", name + ".pmar"));
    // Enumerate before creating the output, which could itself be inside modules/.
    array(string) files = sources(combine_path(root, "modules"), "");
    if (!Stdio.mkdirhier(dirname(output)))
        error("Cannot create output directory %s: %s\n", dirname(output), strerror(errno()));
    TarWriter archive = TarWriter(output);
    archive->add(name + "/METADATA.TXT",
        "MODULE=LinearEquations,LinearEquationsCLI,LinearEquationsInput,LinearEquationsReadline,"
        "Tools.Standalone.linear_solver\nVERSION=" + version + "\nPLATFORM=any/any\n");
    foreach (files, string relative)
        archive->add(name + "/MODULE/" + relative,
                     read_source(combine_path(root, "modules", relative)));
    foreach (({"README.md", "LICENCE.md", "DESIGN.md", "GLOSSARY.md", "equations.txt"}),
             string document)
        archive->add(name + "/" + document, read_source(combine_path(root, document)));
    archive->finish();
    write("Created %s\n", output);
}

//! Usage errors return 2; build failures return 1, with explicit diagnostics.
int main(int argc, array(string) argv)
{
    if (argc == 2 && (argv[1] == "-h" || argv[1] == "--help")) {
        write("Usage: pike package.pike [OUTPUT.pmar]\n");
        return 0;
    }
    if (argc > 2) {
        werror("Usage: pike package.pike [OUTPUT.pmar]\n");
        return 2;
    }
    foreach (({"SIGINT", "SIGTERM"}), string name)
        signal(signum(name), lambda(int number) { exit(128 + number); });
    mixed failure = catch { build(argc == 2 ? argv[1] : UNDEFINED); };
    if (failure) {
        werror("%s", describe_error(failure));
        return 1;
    }
    return 0;
}
