// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "std/chem_string_view.h"
#include <vector>
#include <span>
#include "ast/structures/FileScope.h"
#include "core/diag/Diagnostic.h"
#include <string>
#include "ast/utils/IffyConditional.h"
#include "compiler/lab/PackageKind.h"
#include "compiler/ModuleOptionRegistry.h"

typedef IffyBase ModFileIfBase;
typedef IffyCondId ModFileIfId;
typedef IffyCondExpr ModFileIfExpr;
typedef IffyExprOp ModFileIfExprOp;;

struct ModFileSource {

    chem::string_view path;

    IffyBase* if_cond = nullptr;

    SourceLocation location = 0;

};

struct ModFileShipFile {

    chem::string_view path;

    IffyBase* if_cond = nullptr;

};

enum class ModFileLinkLibKind {
    Name,
    Path
};

enum class ModFileLinkLibVisibility { Unknown };

enum class ModFileLinkLibType { Unknown };

struct ModFileIncludeDir {

    chem::string_view path;

    IffyBase* if_cond = nullptr;

};

struct ModFileLinkLib {

    chem::string_view name;

    ModFileLinkLibKind kind = ModFileLinkLibKind::Name;

    ModFileLinkLibVisibility visibility = ModFileLinkLibVisibility::Unknown;

    ModFileLinkLibType type = ModFileLinkLibType::Unknown;

    IffyBase* if_cond = nullptr;

};

struct ModFileCFile {

    chem::string_view path;

    IffyBase* if_cond = nullptr;

    std::vector<ModFileIncludeDir> include_dirs;

    /// location of the C file path (used by cap/ffi manifest diagnostics)
    SourceLocation location = 0;

};

class ModuleFileData {
public:

    /**
     * the scope name in the .mod file's module declaration
     */
    chem::string_view scope_name;

    /**
     * the module name in the .mod file's module declaration
     */
    chem::string_view module_name;

    /**
     * the package kind parsed from the .mod file's declaration keyword
     * module/library -> Library, application -> Application
     */
    PackageKind package_kind = PackageKind::Library;

    /**
     * the scope is used to contain the file
     */
    FileScope scope;

    /**
     * sources list tells us directories or files included in compilation
     */
    std::vector<ModFileSource> sources_list;

    /**
     * libraries user asked us to link for this module
     */
    std::vector<ModFileLinkLib> link_libs;

    /**
     * files user asked us to ship for this module
     */
    std::vector<ModFileShipFile> ship_files;

    /**
     * include directories for C/C++ files in this module
     */
    std::vector<ModFileIncludeDir> include_dirs;

    /**
     * C files to be compiled and linked
     */
    std::vector<ModFileCFile> c_files;

    /**
     * interface declarations in chemical.mod file allowing user to import
     * compiler interfaces easily
     */
    std::vector<chem::string_view> compiler_interfaces;

    /**
     * indexer names parsed from `index_with "<name>", ...` statements.
     * An indexer is a compiler plugin that indexes this module's public surface.
     * The statement is repeatable and each value is a plain string identifier.
     */
    std::vector<chem::string_view> indexers;

    /**
     * module options parsed from `option <key> = <value>` statements.
     * Each option has been validated against the global option registry.
     * This is consumed by both the modconv and direct-import paths.
     */
    std::vector<ModFileOption> options;

    /**
     * Optional capability grant parsed from a top-level `caps { ... }`
     * statement. `caps_declared` is separate from the mask because an empty
     * block (`caps {}`) is an explicit empty grant set, not "no cap policy".
     */
    uint32_t caps_mask = 0;
    bool caps_declared = false;
    SourceLocation caps_location = 0;

    /**
     * this is not empty if a ready error occurred
     */
    std::string read_error;

    /**
     * lexer diagnostics for the .mod file
     */
    std::vector<Diag> lex_diagnostics;

    /**
     * diagnostics for the .mod file
     */
    std::vector<Diag> parse_diagnostics;

    /**
     * the file id is not given and module scope is also null because file
     * doesn't belong to a module
     */
    ModuleFileData(
            ASTFileMetaData& meta
    ) : scope(meta, nullptr) {

    }

    /**
     * makes this object reusable for another parse
     */
    void clear() {
        scope_name = "";
        module_name = "";
        scope.body.nodes.clear();
        sources_list.clear();
        link_libs.clear();
        ship_files.clear();
        include_dirs.clear();
        c_files.clear();
        compiler_interfaces.clear();
        indexers.clear();
        options.clear();
        caps_mask = 0;
        caps_declared = false;
        caps_location = 0;
        read_error.clear();
        lex_diagnostics.clear();
        parse_diagnostics.clear();
    }

};

class ModuleFileDataUnit {
public:

    /**
     * allocator
     */
    ASTAllocator allocator;

    /**
     * meta data
     */
    ASTFileMetaData metaData;

    /**
     * module file data
     */
    ModuleFileData modFileData;

    /**
     * module file data unit
     */
    ModuleFileDataUnit(
        std::size_t heapBathSize,
        unsigned int fileId,
        std::string abs_path
    ) : allocator(heapBathSize), metaData(fileId, nullptr, std::move(abs_path)), modFileData(metaData) {

    }

    /**
     * make the object reusable for another parse
     */
    void clear() {
        modFileData.clear();
        allocator.clear();
    }

};