// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <vector>
#include <memory>
#include "LabModuleType.h"
#include "std/chem_string.h"
#include "ast/structures/ModuleScope.h"
#include "compiler/processor/ASTFileMetaData.h"
#include <span>
#include <optional>
#include "import_model/ModuleDependency.h"
#include "PackageKind.h"
#include "LabModuleOptions.h"
#include "ModuleCapabilities.h"

struct LabModule {

    /**
     * type of the module
     */
    LabModuleType type;

    /**
     * the package kind determines how the main function is treated
     * Library: main is mangled (multiple mains can coexist)
     * Application: main is no_mangle (becomes the entry point)
     */
    PackageKind package_kind = PackageKind::Library;

    /**
     * true when this module was downloaded from a remote source (a git /
     * remote import). Remote modules' tests are excluded from test runs by
     * default (the test runner filters them out unless --include-remote is
     * passed).
     */
    bool is_remote = false;

    /**
     * the scope name of the module
     */
    chem::string scope_name;

    /**
     * name of the module
     */
    chem::string name;

    /**
     * bitcode file path for this module
     */
    chem::string bitcode_path;

    /**
     * object file path for this module
     */
    chem::string object_path;

    /**
     * if not empty, module's llvm ir is written to at this path
     */
    chem::string llvm_ir_path;

    /**
     * if not empty, module's assembly is written to at this path
     */
    chem::string asm_path;

    /**
     * module scope
     */
    ModuleScope module_scope;

    /**
     * these headers are imported before any other files are processed
     */
    std::vector<chem::string> headers;

    /**
     * include directories for C/C++ compiler
     */
    std::vector<chem::string> include_dirs;

    /**
     * this path point to a c (.c, .h) file, a chemical file, a directory or a build.lab
     * depends on the type of module
     */
    std::vector<chem::string> paths;

    /**
     * these are interfaces (that contain functions)required by the module
     * which will be implemented by the compiler, to provide interaction between
     * module and compiler's api (cool, isn't it)
     */
    std::vector<std::span<const std::pair<chem::string_view, void*>>> compiler_interfaces;

    /**
     * names of compiler plugins that should index this module's public surface
     * (parsed from `index_with` in chemical.mod / set via Module.addIndexer).
     * Owned copies: the ModuleFileData/build.lab views do not outlive this record.
     */
    std::vector<chem::string> indexers;

    /**
     * Module options parsed from chemical.mod / set via build.lab.
     * WARNING: The C++ struct LabModuleOptions mirrors the Chemical struct
     * ModuleOptions in lang/libs/lab/src/lab.ch. Keep them in sync.
     */
    LabModuleOptions options;

    /**
     * Optional capability policy parsed from `caps { ... }` in chemical.mod
     * (or set by build.lab through Module.setCapabilities). Kept outside
     * LabModuleOptions so the ModuleOptions CBI struct layout is unchanged.
     * Absent policy (capabilities_declared == false) means unrestricted.
     */
    uint32_t capabilities = 0;
    bool capabilities_declared = false;

    inline bool declares_capabilities() const noexcept {
        return capabilities_declared;
    }

    inline bool has_capability(ModuleCapability cap) const noexcept {
        return (capabilities & capability_bit(cap)) != 0;
    }

    inline bool has_all_capabilities() const noexcept {
        return (capabilities & kAllCapabilities) == kAllCapabilities;
    }

    /**
     * Per-job: this module is included for its declarations/types only (its
     * `host` implementation does not exist on this job's backend). Set by
     * `LabBuildCompiler::mark_declaration_only_modules` at the start of
     * `process_modules`; never part of the public module options because it is
     * a property of the consumer job, not of the module.
     */
    bool types_only = false;

    /**
     * these files are calculated before compilation to see which direct files
     * are present in the module, which have changed, so we can determine whether
     * module requires compilation
     * direct files are known without parsing, for example for a directory module, every
     * file (even nested) is considered to be part of the module
     */
    std::vector<ASTFileMetaData> direct_files;

    /**
     * dependencies are the pointers to modules that this module depends on
     * these modules will be compiled first
     */
    std::vector<ModuleDependency> dependencies;

    /**
     * this flag is calculated before compilation based on whether the module's files
     * have changed or any module it depends on has changed
     * NOTE: nullopt means we haven't determined it
     */
    std::optional<bool> has_changed = std::nullopt;

    /**
     * calculated once for caching purposes
     */
    ChildrenMapNode* children = nullptr;

#ifdef LSP_BUILD
    /**
     * compiler interfaces strings are retained in lsp build, so they can
     * be serialized properly
     */
    std::vector<chem::string> compiler_interfaces_str;
#endif

    /**
     * helper for formatting scope name and mod name with a separator
     */
    static void format(std::string& str, const chem::string_view& scope_name, const chem::string_view& mod_name, char sep) {
        if(!scope_name.empty()) {
            str.append(scope_name.data(), scope_name.size());
            str.append(1, sep);
        }
        str.append(mod_name.data(), mod_name.size());
    }

    /**
     * formats the scope name module name into a single string separated by separator
     */
    static inline std::string format(const chem::string_view& scope_name, const chem::string_view& mod_name, char sep) {
        std::string str;
        format(str, scope_name, mod_name, sep);
        return str;
    }

    /**
     * constructor
     */
    LabModule(
            LabModuleType mod_type,
            chem::string scope_name,
            chem::string module_name
    ) : type(mod_type), scope_name(std::move(scope_name)), name(std::move(module_name)),
        module_scope(this->scope_name.to_chem_view(), this->name.to_chem_view(), this)
    {

    }

    /**
     * this allows updating the module and scope names
     */
    void update_mod_name(chem::string new_scope_name, chem::string new_module_name) {
        scope_name = std::move(new_scope_name);
        name = std::move(new_module_name);
        module_scope.scope_name = this->scope_name.to_chem_view();
        module_scope.module_name = this->name.to_chem_view();
    }

    /**
     * get the dependencies of this module
     */
    const std::vector<ModuleDependency>& get_dependencies() {
        return dependencies;
    }

    /**
     * reserve total dependencies before adding
     */
    void reserve_dependencies(std::size_t size) {
        dependencies.reserve(size);
    }

    /**
     * add a module dependency into this module
     */
    void add_dependency(LabModule* dependency, DependencySymbolInfo* info = nullptr) {
        dependencies.emplace_back(dependency, info);
    }

    /**
     * format the module name with scope name
     */
    inline std::string format(char sep = ':') {
        return format(scope_name.to_chem_view(), name.to_chem_view(), sep);
    }

    /**
     * prints the module in format scope_name:name
     */
    friend std::ostream& operator<<(std::ostream& os, const LabModule& mod);

};

std::ostream& operator<<(std::ostream& os, const LabModule& mod);