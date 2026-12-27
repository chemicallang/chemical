// Typed safe handles are canonical (`lab::ModuleId` / `lab::JobId`);
// the raw build interfaces stay at module scope for the CBI ABI, and raw
// pointer helpers live under `lab::raw`.

public enum ModuleType {
    File,
    CFile,
    CPPFile,
    ObjFile,
    Directory
}

public enum PackageKind {
    Library,
    Application
}

public struct ModuleOptions {
    var stack_protector : std::string_view;
    var optimization_level : int = 0;
    // ABI: keep this an `int`; C++ `LabModuleOptions::host` is an `int` and
    // `ModulegetOptions` hands this struct across CBI by pointer.
    // 0 = any/unset, 1 = js, 2 = native. A host 1 (js) module is
    // declarations-only on a non-JS job.
    var host : int = 0;
    // Proposal 0005 module policy defaults (0/1). A module may opt into a
    // default restriction applied to every function body it defines; a
    // function overrides it by declaring the positive effect, e.g. `[panic]`.
    var no_panic : int = 0;
    var no_alloc : int = 0;
    var no_unsafe : int = 0;
    var no_blocking : int = 0;
    var pure : int = 0;
}

@compiler.interface
public interface Module {
    func getType(&self) : ModuleType
    func getScopeName(&self) : std::string_view
    func getName(&self) : std::string_view

    func getBitcodePath(&self) : std::string_view
    func setBitcodePath(&self, path : &std::string_view)

    func getObjectPath(&self) : std::string_view
    func setObjectPath(&self, path : &std::string_view)

    func getLlvmIrPath(&self) : std::string_view
    func setLlvmIrPath(&self, path : &std::string_view)

    func getAsmPath(&self) : std::string_view
    func setAsmPath(&self, path : &std::string_view)

    func getOptions(&self) : *mut ModuleOptions

    // adds an indexer (a compiler plugin that indexes this module's public
    // surface). The name is copied into the module, so the caller's view may die.
    func addIndexer(&self, name : &std::string_view)

    // sets the optional capability policy (comma/space separated names:
    // fs, net, env, process, unsafe, ffi). The string is parsed into a copied
    // mask and the module is marked as declaring caps; unknown tokens never
    // grant a capability. Appended at the end to preserve the CBI ABI.
    func setCapabilities(&self, caps : &std::string_view)
}

public enum LabJobType {
    Executable,
    JITExecutable,
    Library,
    ToCTranslation,
    ToChemicalTranslation,
    ProcessingOnly,
    CBI,
    Interpretation
}

public enum LabJobStatus {
    Pending,
    Launched,
    Success,
    Failure
}

public enum OutputMode  : int {
    Debug,
    DebugQuick,
    DebugComplete,
    ReleaseFast,
    ReleaseSmall,
    ReleaseSafe
}

@compiler.interface
public interface LabJob {
    func getType(&self) : LabJobType
    func getName(&self) : std::string_view
    func getAbsPath(&self) : std::string_view
    func getBuildDir(&self) : std::string_view
    func getStatus(&self) : LabJobStatus
    func getTargetTriple(&self) : std::string_view
    func getMode(&self) : OutputMode
    func getTarget(&self) : &TargetData

    // set absolute path
    func setAbsPath(&self, path : std::string_view)
}

@compiler.interface
public interface LabJobCBI : LabJob {

}

public enum CBIFunctionType {
    InitializeLexer,
    ParseMacroValue,
    ParseMacroNode,
    ParseMacroTopLevelNode,
    ParseMacroMemberNode,
    SymResDeclareTopLevelNode,
    SymResLinkSignatureNode,
    SymResLinkSignatureValue,
    SymResNode,
    SymResValue,
    ReplacementNodeDeclare,
    ReplacementNode,
    ReplacementValue,
    SemanticTokensPut,
    FoldingRangesPut,
    TransformerMain,
    IndexModule,
    JobBegin
}

public struct DependencySymbolInfo {
    var symbols : std::span<ImportSymbol>
    var alias : std::string_view
    var location : u64
};

public struct ModuleDependency {
    var module : *mut Module
    var info : *mut DependencySymbolInfo
};

public enum ConflictResolutionStrategy {
    Default,
    PreferNewerVersion,
    PreferOlderVersion,
    RaiseError,
    OverridePrevious,
    KeepPrevious
}

@compiler.interface
public interface BuildContext {

    func getAnnotationController(&self) : *mut AnnotationController

    func new_package(&self, type : ModuleType, package_kind : PackageKind, scope_name : &std::string_view, name : &std::string_view, dependencies : std::span<ModuleDependency>) : *mut Module

    func set_module_symbol_info(&self, module : *mut Module, index : uint, info : &DependencySymbolInfo);

    func get_cached(&self, job : *LabJob, path : &std::string_view) : *mut Module

    func set_cached(&self, job : *LabJob, path : &std::string_view, module : *mut Module);

    func add_path(&self, module : *mut Module, path : &std::string_view);

    func add_dependency(&self, job : *mut LabJob, module : *mut Module, info : *mut DependencySymbolInfo);

    // adds the module to given job (as a dependency)
    func add_module(&self, job : *mut LabJob, module : *mut Module);

    // put the given before the existing job, so it is done before it
    func put_job_before(&self, newJob : *mut LabJob, existingJob : *mut LabJob);

    // would link this system library into the job of whoever consumes this module
    // the module parameter is optional (for better errors)
    func link_system_lib(&self, job : *mut LabJob, name : &std::string_view, module : *mut Module = null);

    func ship_file(&self, job : *mut LabJob, path : &std::string_view);

    // would add this library search path into the job
    func add_lib_search_path(&self, job : *mut LabJob, path : &std::string_view, module : *mut Module = null);

    // adds the given compiler interface to the module
    // returns true if it succeeds
    func add_compiler_interface(&self, module : *mut Module, interface : &std::string_view) : bool

    func resolve_condition(&self, job : *LabJob, condition : &std::string_view) : bool

    // allows to include c header in the module
    func include_header(&self, module : *mut Module, header : &std::string_view);

    // translate a module to chemical
    func translate_to_chemical (&self, module : *mut Module, output_path : &std::string_view) : *mut LabJob;

    // translate a chemical module to c file
    func translate_to_c (&self, name : &std::string_view, output_path : &std::string_view) : *mut LabJob

    // build executable using module dependencies
    func build_exe (&self, name : &std::string_view) : *mut LabJob;

    // compiles and runs the given executables instantly using jit
    func run_jit_exe (&self, name : &std::string_view) : *mut LabJob;

    // build a dynamic library using executable dependencies
    func build_dynamic_lib (&self, name : &std::string_view) : *mut LabJob;

    // build an interpretation job, that interprets the main function
    func build_interpretation (&self, name : &std::string_view) : *mut LabJob;

    // build a cbi by given name, that can be used to integrate with compiler
    func build_cbi (&self, name : &std::string_view) : *mut LabJobCBI

    // sets the environment to testing mode
    // which means def.test for next executables would return this value
    // also ensures that resources for testing are ready
    // call this with true, if you want to generate a testing executable
    // however compiler wasn't invoked with --test parameter
    func set_environment_testing(&self, job : *mut LabJob, value : bool);

    // have we built this cbi (job) before
    func contains_cbi(&self, key : &std::string_view) : bool

    // set that this cbi (job) has been built
    // the above contains call will return true
    func set_contains_cbi(&self, key : &std::string_view)

    // indexes a function from cbi, so it can be called when required
    func index_cbi_fn(&self, job : *mut LabJobCBI, key : &std::string_view, fn_name : &std::string_view, fn_type : CBIFunctionType) : bool

    // add a linkable object (.o file)
    func add_object (&self, job : *LabJob, path : &std::string_view) : void;

    // get build
    func build_path (&self) : std::string_view;

    // check if argument given to chemical compiler
    // you can give argument using -arg-myarg, pass myarg to this function to check
    func has_arg (&self, name : &std::string_view) : bool

    // get the argument given to chemical compiler
    func get_arg (&self, name : &std::string_view) : std::string_view

    // remove the argument given to chemical compiler
    func remove_arg (&self, name : &std::string_view) : void

    // define a definition, that you can access using defined compiler function
    // returns true, if defined
    func define (&self, job : *LabJob, name : &std::string_view) : bool

    // un-define a definition
    func undefine (&self, job : *LabJob, name : &std::string_view) : bool;

    // invoke llvm dll tool with given cli args
    func invoke_dlltool (&self, string_arr : std::span<std::string_view>) : int;

    // invoke ranlib tool with given cli args
    func invoke_ranlib (&self, string_arr : std::span<std::string_view>) : int;

    // invoke lib tool with given cli args
    func invoke_lib (&self, string_arr : std::span<std::string_view>) : int;

    // invoke ar with given cli args
    func invoke_ar (&self, string_arr : std::span<std::string_view>) : int;

    // sets the conflict resolution strategy for the job
    func set_conflict_resolution_strategy(&self, job : *mut LabJob, strategy : ConflictResolutionStrategy);

    // fetches a remote dependency for the job
    func fetch_job_dependency(&self, job : *mut LabJob, dep : &ImportRepo, strategy : ConflictResolutionStrategy = ConflictResolutionStrategy.Default) : bool;

    // fetches a remote dependency for the module
    func fetch_mod_dependency(&self, job : *mut LabJob, mod : *mut Module, dep : &ImportRepo, strategy : ConflictResolutionStrategy = ConflictResolutionStrategy.Default) : bool;

    // adds an include directory for the module
    // C/C++ only
    func add_include_dir(&self, module : *mut Module, path : &std::string_view);

}

public namespace raw {

public func (ctx : &BuildContext) new_module(type : ModuleType, scope_name : &std::string_view, name : &std::string_view, dependencies : std::span<ModuleDependency>) : *mut Module {
    return ctx.new_package(type, PackageKind.Library, scope_name, name, dependencies);
}

public func (ctx : &BuildContext) new_app_module(type : ModuleType, scope_name : &std::string_view, name : &std::string_view, dependencies : std::span<ModuleDependency>) : *mut Module {
    return ctx.new_package(type, PackageKind.Application, scope_name, name, dependencies);
}

public func (ctx : &BuildContext) directory_module(scope_name : &std::string_view, name : &std::string_view, dependencies : std::span<ModuleDependency>) : *mut Module {
    return ctx.new_package(ModuleType.Directory, PackageKind.Library, scope_name, name, dependencies);
}

func make_deps(vec : &mut std::vector<ModuleDependency>, dependencies : std::span<*mut Module>) { unsafe {
    if(dependencies.empty()) return;
    vec.reserve(dependencies.size())
    var start = dependencies.data()
    const end = start + dependencies.size()
    while(start != end) {
        vec.push(ModuleDependency { module : *start as *mut Module, info : null })
        start++;
    }
 }}

public func (ctx : &BuildContext) new_module_with_deps(type : ModuleType, package_kind : PackageKind, scope_name : &std::string_view, name : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    var vec = std::vector<ModuleDependency>()
    make_deps(&mut vec, dependencies)
    return ctx.new_package(type, package_kind, scope_name, name, unsafe(std::span<ModuleDependency>(vec.data(), vec.size())))
}

// a single .c file
public func (ctx : &BuildContext) c_file_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    var vec = std::vector<ModuleDependency>()
    make_deps(&mut vec, dependencies)
    const mod = ctx.new_package(ModuleType.CFile, PackageKind.Library, scope_name, name, unsafe(std::span<ModuleDependency>(vec.data(), vec.size())));
    ctx.add_path(mod, path)
    return mod;
}

// a single .cpp file
public func (ctx : &BuildContext) cpp_file_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    var vec = std::vector<ModuleDependency>()
    make_deps(&mut vec, dependencies)
    const mod = ctx.new_package(ModuleType.CPPFile, PackageKind.Library, scope_name, name, unsafe(std::span<ModuleDependency>(vec.data(), vec.size())));
    ctx.add_path(mod, path)
    return mod;
}

// a single .o file
public func (ctx : &BuildContext) object_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view) : *mut Module {
    const mod = ctx.new_package(ModuleType.ObjFile, PackageKind.Library, scope_name, name, std::span<ModuleDependency>());
    ctx.add_path(mod, path)
    return mod;
}

// directory module
public func (ctx : &BuildContext) empty_module(scope_name : &std::string_view, name : &std::string_view) : *mut Module {
    return ctx.new_module_with_deps(ModuleType.Directory, PackageKind.Library, scope_name, name, std::span<*mut Module>());
}

// directory module
public func (ctx : &BuildContext) chemical_dir_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    const mod = ctx.new_module_with_deps(ModuleType.Directory, PackageKind.Library, scope_name, name, dependencies);
    ctx.add_path(mod, path);
    return mod;
}

public func (ctx : &BuildContext) directory_app_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    const mod = ctx.new_module_with_deps(ModuleType.Directory, PackageKind.Application, scope_name, name, dependencies);
    ctx.add_path(mod, path);
    return mod;
}

} // namespace raw

public struct ImportSymbol {
    var parts : std::span<std::string_view>;
    var alias : std::string_view;
};

public struct ImportRepo {
    var scope : std::string_view
    var name : std::string_view
    var origin : std::string_view
    var from : std::string_view
    var subdir : std::string_view
    var version : std::string_view
    var branch : std::string_view
    var orphan_branch : bool = false
    var commit : std::string_view
    var alias : std::string_view
    var symbols : std::span<ImportSymbol>
    var location : u64
}


@compiler.interface
public interface AppBuildContext : BuildContext {

}

public namespace raw {

public func (ctx : &BuildContext) add_compiler_interfaces(mod : *mut Module, interfaces : std::span<std::string_view>) {
    if(!interfaces.empty()) {
        var i : uint = 0;
        const s = interfaces.size()
        while(i < s) {
            const ci = interfaces.at(i)
            ctx.add_compiler_interface(mod, unsafe(&*ci))
            i++;
        }
    }
}

public func (ctx : &BuildContext) create_module(scope_name : &std::string_view, name : &std::string_view, dir_path : &std::string_view, dependencies : std::span<*mut Module>, interfaces : std::span<std::string_view>) : *mut Module {
    var mod = ctx.chemical_dir_module(scope_name, name, dir_path, dependencies)
    ctx.add_compiler_interfaces(mod, interfaces)
    return mod;
}

public func (ctx : &BuildContext) default_get(buildFlag : *mut bool, cached : *mut *mut Module, build : (ctx : *BuildContext) => *mut Module) : *mut Module { unsafe {
    const c = *cached;
    if(c == null && *buildFlag == true) {
        const built = build(&raw ctx)
        *cached = built
        *buildFlag = false;
        return built;
    } else {
        return c;
    }
 }}

public func (ctx : &BuildContext) file_module(scope_name : &std::string_view, name : &std::string_view, path : &std::string_view, dependencies : std::span<*mut Module>) : *mut Module {
    if(path.ends_with(".c")) {
        const mod = ctx.new_module_with_deps(ModuleType.CFile, PackageKind.Library, scope_name, name, dependencies);
        ctx.add_path(mod, path);
        return mod;
    } else if(path.ends_with(".cpp")) {
        const mod = ctx.new_module_with_deps(ModuleType.CPPFile, PackageKind.Library, scope_name, name, dependencies);
        ctx.add_path(mod, path);
        return mod;
    } else if(path.ends_with(".o")) {
        const mod = ctx.new_module_with_deps(ModuleType.ObjFile, PackageKind.Library, scope_name, name, dependencies);
        ctx.add_path(mod, path);
        return mod;
    } else {
        const mod = ctx.new_module_with_deps(ModuleType.Directory, PackageKind.Library, scope_name, name, dependencies);
        ctx.add_path(mod, path);
        return mod;
    }
}

public func (ctx : &BuildContext) translate_file_to_chemical (c_path : &std::string_view, output_path : &std::string_view) : *mut LabJob {
    const deps : []*mut Module = []
    const mod = ctx.file_module("", "CFile", c_path, deps);
    return ctx.translate_to_chemical(mod, output_path);
}

// allows to include headers in the module
public func (ctx : &BuildContext) include_headers(module : *mut Module, headers : std::span<std::string_view>) {
    var i = 0;
    const total = headers.size();
    while(i < total) {
        var ele = headers.at(i as size_t);
        ctx.include_header(module, unsafe(&*ele));
        i++;
    }
}

public func (ctx : &BuildContext) index_def_cbi_fn(job : *mut LabJobCBI, name : &std::string_view, type : CBIFunctionType) {
    unsafe { ctx.index_cbi_fn(job, job.getName(), name, type) }
}

// -----------------------------------------------------
// --------------- BUILD PATH FUNCTIONS ----------------
// -----------------------------------------------------

public func (ctx : &BuildContext) build_job_dir_path(job_name : &std::string_view) : std::string {
    var view = ctx.build_path()
    // `new_path` is mutated through `append`, so it must be a `var`
    var new_path = std::string(&view);
    new_path.append('/');
    new_path.append_view(job_name);
    new_path.append_view(".dir");
    new_path.append('/')
    return new_path;
}

public func (ctx : &BuildContext) job_dir_path(job : *mut LabJob) : std::string {
    return unsafe(ctx.build_job_dir_path(job.getName()))
}

public func (ctx : &BuildContext) build_mod_file_path(job_name : &std::string_view, mod_scope : &std::string_view, mod_name : &std::string_view, file : &std::string_view) : std::string {
    var str = ctx.build_job_dir_path(job_name)
    str.append_view("modules/")
    if(!mod_scope.empty()) {
        str.append_view(mod_scope)
        str.append('.');
    }
    str.append_view(mod_name);
    str.append('/');
    str.append_view(file)
    return str;
}

public func (ctx : &BuildContext) build_llvm_ir_path(job_name : &std::string_view, mod_scope : &std::string_view, mod_name : &std::string_view) : std::string {
    return ctx.build_mod_file_path(job_name, mod_scope, mod_name, std::string_view("llvm_ir.ll"))
}

public func (ctx : &BuildContext) build_asm_path(job_name : &std::string_view, mod_scope : &std::string_view, mod_name : &std::string_view) : std::string {
    return ctx.build_mod_file_path(job_name, mod_scope, mod_name, std::string_view("asm.s"))
}

public func (ctx : &BuildContext) build_bitcode_path(job_name : &std::string_view, mod_scope : &std::string_view, mod_name : &std::string_view) : std::string {
    return ctx.build_mod_file_path(job_name, mod_scope, mod_name, std::string_view("bitcode.bc"))
}

public func (ctx : &BuildContext) llvm_ir_path(job : *mut LabJob, mod : *mut Module) : std::string {
    return unsafe(ctx.build_llvm_ir_path(job.getName(), mod.getScopeName(), mod.getName()))
}

public func (ctx : &BuildContext) asm_path(job : *mut LabJob, mod : *mut Module) : std::string {
    return unsafe(ctx.build_asm_path(job.getName(), mod.getScopeName(), mod.getName()))
}

public func (ctx : &BuildContext) bitcode_path(job : *mut LabJob, mod : *mut Module) : std::string {
    return unsafe(ctx.build_bitcode_path(job.getName(), mod.getScopeName(), mod.getName()))
}

} // namespace raw

public namespace lab {

public namespace raw {

    unsafe func find_last_pos_of_or(str : *char, len : size_t, value : char, value2 : char) : int {
        unsafe {
            if(len == 0) return -1;
            var i : int = len as int - 1;
            while(i >= 0) {
                // printf("checking %c against %c and %c \n", str[i], value, value2)
                if(str[i] == value || str[i] == value2) {
                    return i;
                }
                // printf("found not\n");
                i--;
            }
            return -1;
        }
    }

    func parent_path(str : std::string_view) : std::string {
        var final = std::string()
        var pos : int = 0
        comptime if(def.windows) {
            pos = unsafe(find_last_pos_of_or(str.data(), str.size(), '\\', '/'))
        } else {
            pos = unsafe(find_last_pos_of_or(str.data(), str.size(), '/', '/'))
        }
        if(pos > 0) {
            final.append_with_len(str.data(), (pos + 1) as size_t)
        }
        return final;
    }

    // TODO: remove retained, once runtime magic val support is available
    @retained
    public unsafe func curr_dir_of(path : *char, len : size_t) : std::string {
        return parent_path(unsafe(std::string_view(path, len)))
    }

    @expand
    public comptime func curr_dir() : std::string {
        const call_loc = intrinsics::get_call_loc(9999) // this gets the first runtime call location to this function
        const loc_path = intrinsics::get_loc_file_path(call_loc)
        const loc_path_size = intrinsics::size(loc_path)
        return unsafe(curr_dir_of(loc_path, loc_path_size))
    }

    // TODO: remove retained, once runtime magic val support is available
    @retained
    public unsafe func view_of(path : *char, len : size_t) : std::string_view {
        return unsafe(std::string_view(path, len))
    }

    @expand
    public comptime func get_my_path() : std::string_view {
        const call_loc = intrinsics::get_call_loc(9999) // this gets the first runtime call location to this function
        const loc_path = intrinsics::get_loc_file_path(call_loc)
        const loc_path_size = intrinsics::size(loc_path)
        return unsafe(view_of(loc_path, loc_path_size))
    }

    // TODO: remove retained, once runtime magic val support is available
    @retained
    public unsafe func appended_str(str : std::string, path : *char) : std::string {
        str.append_char_ptr(path)
        return str;
    }

    @expand
    public comptime func rel_path_to(path : %runtime<*char>) : std::string {
        return unsafe(appended_str(curr_dir(), path))
    }


} // namespace raw


    // Stable top-level aliases: generated build.lab and LLVM expansion bind
    // these names; the implementations remain in lab::raw.
    @expand
    public comptime func get_my_path() : std::string_view {
        return raw::get_my_path()
    }

    @expand
    public comptime func rel_path_to(path : %runtime<*char>) : std::string {
        return unsafe(raw::rel_path_to(path))
    }

}