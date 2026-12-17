public namespace docgen {

// Helper for recursive mkdir
func mkdir_p(path : std::string_view) {
    if(path.size() == 0) return;

    var temp = std::string();
    var i = 0u;
    while(i < path.size()) {
        const c = path.at(i);
        if(c == '/' || c == '\\') {
            if(temp.size() > 0) {
                unsafe { fs::raw::mkdir(temp.data()); }
            }
        }
        temp.append(c);
        i++;
    }
    if(temp.size() > 0) {
        unsafe { fs::raw::mkdir(temp.data()); }
    }
}

// Copies an optional C string (null means absent) into an owned string.
// SAFETY: a non-null p is a NUL-terminated string owned by the caller.
func optional_string(p : *char) : std::string {
    if(p == null) return std::string();
    return unsafe(std::string(p));
}

public unsafe func build_docs(root_path : *char, output_path : *char, index_path : *char, syntax_args : *char, explicit_output : bool, favicon : *char, logo : *char, description : *char, author : *char, keywords : *char, base_url : *char) : int {
    // SAFETY: root_path is a NUL-terminated C string supplied by the caller.
    var root_str = unsafe(std::string(root_path));
    var summary_path = std::string();
    var base_dir = std::string();

    var root_view = root_str.to_view();
    if(root_view.ends_with("SUMMARY.md")) {
        summary_path = root_str.copy();
        // Strip SUMMARY.md from root
        var len = root_str.size();
        var i = len - 1;
        while(i > 0) {
            const c = root_str.at(i);
            if(c == '/' || c == '\\') {
                 base_dir = std::string(root_str.to_view().subview(0, i));
                 break;
            }
            i--;
        }
        if(i == 0) {
             base_dir = std::string(".");
        }
    } else {
        base_dir = root_str.copy();
        summary_path = base_dir.copy();
        summary_path.append_view("/SUMMARY.md");
    }
    
    // Parse Summary
    unsafe { printf("Resolved Root: %s\n", base_dir.c_str()); }
    unsafe { printf("Resolved Summary Path: %s\n", summary_path.c_str()); }
    
    var summary = parse_summary(summary_path.to_view());
    if(summary == null) {
        unsafe { printf("Error: Could not parse SUMMARY.md at %s\n", summary_path.c_str()); }
        return 1;
    }

    // SAFETY: summary was checked non-null above and is heap-allocated.
    var summary_ref = unsafe(&*summary);
    unsafe { printf("Summary:\n"); }
    print_summary(summary_ref);
    unsafe { printf("Compiling documentation for: %s\n", summary_ref.title.c_str()); }

    var config = DocConfig {
        root_path : base_dir.copy(),
        build_dir : std::string(),
        site_name : summary_ref.title.copy(),
        base_url : optional_string(base_url),
        index_path : optional_string(index_path),
        syntax_highlights : std::vector<std::string>(),
        favicon_path : optional_string(favicon),
        logo_path : optional_string(logo),
        description : optional_string(description),
        author : optional_string(author),
        keywords : optional_string(keywords)
    };

    if(syntax_args != null) {
        // SAFETY: syntax_args is a NUL-terminated argv string.
        var s = unsafe(std::string_view(syntax_args));
        var start = 0u;
        var i = 0u;
        while(i < s.size()) {
            if(s.at(i) == ',') {
                 config.syntax_highlights.push_back(std::string(s.subview(start, i)));
                 start = i + 1u;
            }
            i++;
        }
        if(start < s.size()) {
            config.syntax_highlights.push_back(std::string(s.subview(start, s.size())));
        }
    }

    // SAFETY: output_path is a NUL-terminated C string supplied by the caller.
    var out_view = unsafe(std::string_view(output_path))
    if(!explicit_output && out_view.equals("book")) {
         // Default case: make it relative to root
         config.build_dir = base_dir.copy();
         config.build_dir.append_view("/book");
    } else {
         // User provided path, keep as is (relative to CWD)
         config.build_dir = std::string(out_view);
    }
    
    // Ensure build dir exists (recursive)
    unsafe { printf("Output Directory: %s\n", config.build_dir.c_str()); }
    mkdir_p(config.build_dir.to_view());
    
    var failed_pages = unsafe(generate(config, summary));
    if(failed_pages > 0) {
        unsafe { printf("Error: %d page(s) failed to generate; see diagnostics above\n", failed_pages); }
        return 1;
    }

    unsafe { printf("Documentation built successfully\n"); }
    return 0;
}

public unsafe func main(argc : int, argv : **char) : int {
    if(argc < 2) {
        unsafe { printf("Usage: docgen <root_dir> [-o output_dir] [--index index.html] [--syntax-highlight list] [--favicon path] [--logo path] [--description text] [--author name] [--keywords keywords] [--base-url url]\n"); }
        return 1;
    }
    
    var root = argv_at(argv, 1);
    var output = "book";
    var index_file : *char = null;
    var explicit_output = false;
    var syntax_args : *char = null;
    var favicon : *char = null;
    var logo : *char = null;
    var description : *char = null;
    var author : *char = null;
    var keywords : *char = null;
    var base_url : *char = null;

    var i = 2;
    while(i < argc) {
        const arg_str = argv_at(argv, i);
        // SAFETY: arg_str is a NUL-terminated entry of the C argument vector.
        var arg = unsafe(std::string_view(arg_str, strlen(arg_str)));
        if(arg.equals("--syntax-highlight")) {
            if(i + 1 < argc) {
                syntax_args = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--index")) {
            if(i + 1 < argc) {
                index_file = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("-o") || arg.equals("--output")) {
            if(i + 1 < argc) {
                output = argv_at(argv, i + 1);
                explicit_output = true;
                i++;
            }
        } else if(arg.equals("--favicon")) {
            if(i + 1 < argc) {
                favicon = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--logo")) {
            if(i + 1 < argc) {
                logo = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--description")) {
            if(i + 1 < argc) {
                description = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--author")) {
            if(i + 1 < argc) {
                author = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--keywords")) {
            if(i + 1 < argc) {
                keywords = argv_at(argv, i + 1);
                i++;
            }
        } else if(arg.equals("--base-url")) {
            if(i + 1 < argc) {
                base_url = argv_at(argv, i + 1);
                i++;
            }
        } else {
            // Assume it's output dir if not a flag and not already set
             if(!explicit_output) { 
                 output = arg_str;                 explicit_output = true;
             }
        }
        i++;
    }
    
    return unsafe(build_docs(root, output, index_file, syntax_args, explicit_output, favicon, logo, description, author, keywords, base_url));
}

// Returns argv[offset] as a C string.
// SAFETY: the C runtime guarantees argv[0..argc] are valid NUL-terminated
// strings for the whole lifetime of main; callers check offset < argc.
func argv_at(argv : **char, offset : int) : *char {
    var p = argv as *mut *char;
    var i = 0;
    while(i < offset) {
        unsafe { p = p + 1; }
        i++;
    }
    return unsafe { *p };
}

}

protected unsafe func main(argc : int, argv : **char) : int {
    return unsafe(docgen::main(argc, argv))
}