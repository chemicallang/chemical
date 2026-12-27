// Copyright (c) Chemical Language Foundation 2025.

#include "ModToLabConverter.h"
#include "compiler/processor/ModuleFileData.h"
#include "compiler/lab/ModuleCapabilities.h"
#include "ast/statements/Import.h"
#include "std/except.h"

void writeWithSep(std::vector<chem::string_view>& list, char sep, std::ostream& output) {
    unsigned i = 0;
    const auto total = list.size();
    const auto last = total - 1;
    while(i < total) {
        output << list[i];
        if(i != last) {
            output << sep;
        }
        i++;
    }
}

void writeAsIdentifier(ImportStatement* stmt, unsigned index, std::ostream& output) {
    if(!stmt->getTopLevelAlias().empty()) {
        output << "__mod_";
        output << stmt->getTopLevelAlias();
    } else {
        //if(stmt->identifier.empty()) {
            output << "__mod_" << index << "_stmt";
        //} else {
        //    output << "__mod_";
        //    writeWithSep(stmt->identifier, '_', output);
        //}
    }
}

void writeIfConditional(ModFileIfBase* if_base, std::ostream& output) {
    if(if_base == nullptr) return;
    if(if_base->is_id) {
        const auto if_id = (ModFileIfId*) if_base;
        if(if_id->is_negative) {
            output << '!';
        }
        output << "__chx_job.getTarget().";
        output << if_id->value;
    } else {
        const auto if_expr = (ModFileIfExpr*) if_base;
        output << '(';
        writeIfConditional(if_expr->left, output);
        output << (if_expr->op == ModFileIfExprOp::And ? " && " : " || ");
        writeIfConditional(if_expr->right, output);
        output << ')';
    }
}

void writeSymbolInfo(std::ostream& output, ImportStatement* stmt, const chem::string_view& indent) {

    auto alias = stmt->getTopLevelAlias();
    auto& items = stmt->getImportItems();
    if(alias.empty() && items.empty()) {
        output << "info: null";
        return;
    }

    output << "info: &mut DependencySymbolInfo {\n";
    output << indent << "\talias: \"" << alias << "\",\n"; // alias

    if(items.empty()) {
        output << indent << "\tsymbols : std::span<ImportSymbol>(),\n";
    } else {
        output << indent << "\tsymbols: [ ";
        for(auto& sym : items) {
            output << "ImportSymbol { parts : ";
            if(sym.parts.empty()) {
                output << "std::span<std::string_view>(), ";
            } else {
                output << "[ ";
                for (auto& part: sym.parts) {
                    output << "std::string_view(\"" << part << "\"),";
                }
                output << "], ";
            }
            output << "alias: \"" << sym.alias << "\" }, ";
        }
        output << " ],\n";
    }
    output << indent << "\tlocation: intrinsics::get_raw_location(),\n";
    output << indent << "}";
}

void convertToBuildLab(const ModuleFileData& data, std::ostream& output) {

    // writing imports for modules
    output << "import lab;\n";
    output << "import std;\n";

    unsigned i = 0;

    // writing imports for dependencies
    for(const auto node : data.scope.body.nodes) {
        // for each import statement, we emit a statement
        switch(node->kind()) {
            case ASTNodeKind::ImportStmt: {
                const auto stmt = node->as_import_stmt_unsafe();
                if(stmt->isRemoteImport()) {
                    // skip remote imports here
                    continue;
                }
                if(stmt->isNativeLibImport()) {
                    output << "import \"@" << stmt->getSourcePath() << "/build.lab\" as ";
                    writeAsIdentifier(stmt, i, output);
                    output << '\n';
                } else {
                    output << "import \"" << stmt->getSourcePath() << "/build.lab\" as ";
                    writeAsIdentifier(stmt, i, output);
                    output << '\n';
                }
                break;
            }
            default:
#ifdef DEBUG
                CHEM_THROW_RUNTIME("expected import statement");
#endif
                continue;
        }
        i++;
    }

    // build method
    output << "\nusing namespace lab::raw;\n";
    output << "\npublic func build(ctx : *mut BuildContext, __chx_job : *mut LabJob) : *mut Module {\n";
    // Generated build code drives the build context and job through raw
    // pointers. The converter owns those pointers, so the generated body is
    // one explicit, audited unsafe boundary (S2.0b).
    output << "\tunsafe {\n";

    output << "\tvar __curr_lab_path = lab::get_my_path();\n";
    output << "\tconst __chx_already_exists = ctx.get_cached(__chx_job, &__curr_lab_path);\n";
    output << "\tif(__chx_already_exists != null) { return __chx_already_exists; }\n";

    // lets allocate the array for total local dependencies
    // first we figure out how many total local dependencies are there
    unsigned total_local_imports = 0;
    bool local_import_has_condition = false;
    for(const auto node : data.scope.body.nodes) {
        switch(node->kind()) {
            case ASTNodeKind::ImportStmt: {
                const auto stmt = node->as_import_stmt_unsafe();
                if(stmt->isRemoteImport()) {
                    // remote import, skip adding to deps list for now
                    continue;
                }
                // generate an if
                const auto has_if = stmt->if_condition != nullptr;
                if(has_if) {
                    local_import_has_condition = true;
                }
                total_local_imports++;
                break;
            }
            default:
                break;
        }
    }

    if (local_import_has_condition) {

        // now we allocate
        output << "\tvar deps : [" << total_local_imports << "]ModuleDependency;\n";

        // now we set each item in the array
        // some items may not make it, because their if condition resolved false
        // in that case, we won't put them in the array
        // we need a runtime integer variable to count
        output << "\tvar __dep_arr_i : uint = 0;\n";

        i = 0;
        // calling get functions on dependencies
        // identifiers for remote imports: import a from "..." -> a
        // we need to know which ones are remote.
        // We iterate again.
        for(const auto node : data.scope.body.nodes) {
            switch(node->kind()) {
                case ASTNodeKind::ImportStmt: {
                    const auto stmt = node->as_import_stmt_unsafe();
                    if(stmt->isRemoteImport()) {
                        // remote import, skip adding to deps list for now
                        continue;
                    }
                    // generate an if
                    const auto has_if = stmt->if_condition != nullptr;
                    if(has_if) {
                        output << "\tif(";
                        writeIfConditional(stmt->if_condition, output);
                        output << ") {\n\t";
                    }
                    // local import
                    output << "\tdeps[__dep_arr_i++] = " << "ModuleDependency { module: ";
                    writeAsIdentifier(stmt, i, output);
                    output << ".build(ctx, __chx_job), ";
                    writeSymbolInfo(output, stmt, "\t\t");
                    output << " };\n";
                    if (has_if) {
                        output << "\t}\n";
                    }
                    break;
                }
                default:
                    break;
            }
            i++;
        }

        output << "\tconst deps_view = std::span<ModuleDependency>(deps, __dep_arr_i);\n";

    } else {

        output << "\tconst deps : []ModuleDependency = [ ";

        i = 0;
        unsigned deps_size = 0;
        // calling get functions on dependencies
        // identifiers for remote imports: import a from "..." -> a
        // we need to know which ones are remote.
        // We iterate again.

        for(const auto node : data.scope.body.nodes) {
            switch(node->kind()) {
                case ASTNodeKind::ImportStmt: {
                    const auto stmt = node->as_import_stmt_unsafe();
                    if(stmt->isRemoteImport()) {
                        // remote import, skip adding to deps list for now
                        continue;
                    }
                    // local import
                    output << "ModuleDependency { module: ";
                    writeAsIdentifier(stmt, i, output);
                    output << ".build(ctx, __chx_job), ";
                    writeSymbolInfo(output, stmt, "\t\t");
                    output << " }, ";
                    deps_size++;
                    break;
                }
                default:
                    break;
            }
            i++;
        }

        output << " ];\n";

        output << "\tconst deps_view = std::span<ModuleDependency>(deps);\n";

    }

    const auto pkg_kind_str = (data.package_kind == PackageKind::Application) ? "PackageKind.Application" : "PackageKind.Library";
    output << "\tconst mod = ctx.new_package(ModuleType.Directory, " << pkg_kind_str << ", \"" << data.scope_name << "\", \"" << data.module_name << "\", deps_view);\n";
    output << "\tctx.set_cached(__chx_job, &__curr_lab_path, mod)\n";

    // Now handle remote imports
    i = 0;
    for(const auto node : data.scope.body.nodes) {
        switch(node->kind()) {
            case ASTNodeKind::ImportStmt: {
                const auto stmt = node->as_import_stmt_unsafe();
                if(stmt->isRemoteImport()) {
                    const auto has_if = stmt->if_condition != nullptr;
                    if(has_if) {
                        output << "\tif(";
                        writeIfConditional(stmt->if_condition, output);
                        output << ") {\n\t";
                    }
                    // remote import
                    // ctx.fetch_mod_dependency(__chx_job, mod, ImportRepo{...});
                    output << "\tctx.fetch_mod_dependency(__chx_job, mod, ImportRepo {\n";
                    output << "\t\tfrom: \"" << stmt->getSourcePath() << "\",\n"; // from
                    if(!stmt->getSubdir().empty()) output << "\t\tsubdir: \"" << stmt->getSubdir() << "\",\n"; // subdir
                    if(!stmt->getVersion().empty()) output << "\t\tversion: \"" << stmt->getVersion() << "\",\n"; // version
                    if(stmt->isBranchOrphan()) output << "\t\torphan_branch: true,\n"; // branch
                    if(!stmt->getBranch().empty()) output << "\t\tbranch: \"" << stmt->getBranch() << "\",\n"; // branch
                    if(!stmt->getCommit().empty()) output << "\t\tcommit: \"" << stmt->getCommit() << "\",\n"; // commit

                    auto alias = stmt->getTopLevelAlias();
                    if(!alias.empty()) output << "\t\talias: \"" << alias << "\",\n"; // alias

                    auto& items = stmt->getImportItems();
                    if(items.empty()) {
                        output << "\t\tsymbols : std::span<ImportSymbol>(),\n";
                    } else {
                        output << "\t\tsymbols: [ ";
                        for(auto& sym : items) {
                            output << "ImportSymbol { parts : ";
                            if(sym.parts.empty()) {
                                output << "std::span<std::string_view>(), ";
                            } else {
                                output << "[ ";
                                for (auto& part: sym.parts) {
                                    output << "std::string_view(\"" << part << "\"),";
                                }
                                output << "], ";
                            }
                            output << "alias: \"" << sym.alias << "\" }, ";
                        }
                        output << " ],\n";
                    }

                    output << "\t\tlocation: intrinsics::get_raw_location(),\n";
                    output << "\t});\n";
                    if (has_if) {
                        output << "\t}\n";
                    }
                }
                break;
            }
            default:
                break;
        }
        i++;
    }


    if(!data.sources_list.empty()) {
        for(auto& src : data.sources_list) {
            const auto has_if = src.if_cond != nullptr;
            if(has_if) {
                output << "\tif(";
                writeIfConditional(src.if_cond, output);
                output << ") {\n";
            } else {
                output << "\t{\n";
            }
            output << "\t\tvar rel_path = lab::rel_path_to(\"" << src.path << "\");\n";
            output << "\t\tctx.add_path(mod, rel_path.to_view());\n";
            output << "\t}\n";
        }
    }

    unsigned int c_file_index = 0;
    if(!data.c_files.empty()) {
        for(auto& lib : data.c_files) {
            const auto has_if = lib.if_cond != nullptr;
            if(has_if) {
                output << "\tif(";
                writeIfConditional(lib.if_cond, output);
                output << ") {\n\t";
            }

            output << "\tconst c_file_path_" << c_file_index << " = " << "lab::rel_path_to(\"" << lib.path << "\");\n";
            output << "\tconst c_file_mod_" << c_file_index << " = " << "ctx.c_file_module(\"" << data.scope_name << "\", \"" << data.module_name << "_cfile_" << c_file_index << "\", c_file_path_" << c_file_index << ".to_view(), std::span<*mut Module>());\n";

            // adding global includes (scopes to this chemical.mod file)
            unsigned int include_index = 0;
            for (auto& inc : data.include_dirs) {
                const auto has_include_if = inc.if_cond != nullptr;
                if(has_include_if) {
                    output << "\tif(";
                    writeIfConditional(inc.if_cond, output);
                    output << ") {\n\t";
                }
                output << "const c_inc_" << c_file_index << "_" << include_index << " = " << "lab::rel_path_to(\"" << inc.path << "\");\n";
                output << "\tctx.add_include_dir(c_file_mod_" << c_file_index << ", c_inc_" << c_file_index << "_" << include_index << ".to_view());\n";
                if(has_include_if) {
                    output << "\t}\n";
                }
                include_index++;
            }

            // adding global includes (scopes to this chemical.mod file)
            include_index = 0;
            for (auto& inc : lib.include_dirs) {
                const auto has_include_if = inc.if_cond != nullptr;
                if(has_include_if) {
                    output << "\tif(";
                    writeIfConditional(inc.if_cond, output);
                    output << ") {\n\t";
                }
                output << "const cg_inc_" << c_file_index << "_" << include_index << " = " << "lab::rel_path_to(\"" << inc.path << "\");\n";
                output << "\tctx.add_include_dir(c_file_mod_" << c_file_index << ", cg_inc_" << c_file_index << "_" << include_index << ".to_view());\n";
                if(has_include_if) {
                    output << "\t}\n";
                }
                include_index++;
            }

            output << "\tctx.add_dependency(__chx_job, c_file_mod_" << c_file_index << ", null)\n";

            c_file_index++;

            if(has_if) {
                output << "\t}\n";
            }
        }
    }

    if(!data.link_libs.empty()) {
        for(auto& lib : data.link_libs) {
            const auto has_if = lib.if_cond != nullptr;
            if(has_if) {
                output << "\tif(";
                writeIfConditional(lib.if_cond, output);
                output << ") {\n\t";
            }
            switch (lib.kind) {
                case ModFileLinkLibKind::Name:
                    output << "\tctx.link_system_lib(__chx_job, \"" << lib.name << "\", mod)\n";
                    break;
                case ModFileLinkLibKind::Path:
                    // store the path in a variable first: calling .to_view() on a
                    // temporary std::string is rejected by type checking (lifetime
                    // dependency on a destroyed temporary)
                    output << "\t{\n";
                    output << "var rel_path = lab::rel_path_to(\"" << lib.name << "\");";
                    output << "\t\tctx.add_lib_search_path(__chx_job, rel_path.to_view(), null)\n";
                    output << "\t}\n";
                    break;
            }
            if(has_if) {
                output << "\t}\n";
            }
        }
    }

    if(!data.ship_files.empty()) {
        for(auto& ship : data.ship_files) {
            const auto has_if = ship.if_cond != nullptr;
            if(has_if) {
                output << "\tif(";
                writeIfConditional(ship.if_cond, output);
                output << ") {\n\t";
            }
            // store the path in a variable first: calling .to_view() on a
            // temporary std::string is rejected by type checking (lifetime
            // dependency on a destroyed temporary)
            output << "\t{\n";
            output << "var rel_path = lab::rel_path_to(\"" << ship.path << "\");";
            output << "\t\tctx.ship_file(__chx_job, rel_path.to_view());\n";
            output << "\t}\n";
            if(has_if) {
                output << "\t}\n";
            }
        }
    }

    // --- Module Options ---
    // Cache mod.getOptions() in a local variable to avoid repeating the call.
    if(!data.options.empty()) {
        output << "\tvar __mod_opts = mod.getOptions();\n";
        for(auto& opt : data.options) {
            output << "\t__mod_opts." << opt.key << " = ";
            switch(opt.value.kind) {
                case ModOptionValueKind::Boolean:
                    // The proposal-0005 policy defaults are `int` ABI fields in
                    // the Chemical mirror (`ModuleOptions.no_panic : int`), so a
                    // boolean option is written as 1/0 rather than `true`.
                    output << (opt.value.bool_val ? "1" : "0");
                    break;
                case ModOptionValueKind::Integer:
                    output << opt.value.int_val;
                    break;
                case ModOptionValueKind::Float:
                    output << opt.value.float_val;
                    break;
                case ModOptionValueKind::String:
                    // `host` is an integer ABI field (0 = any, 1 = js,
                    // 2 = native) even though `chemical.mod` spells it as a
                    // string. Emitting a string here would hand libstdc++'s
                    // `std::string` to a `chem::string` field (different
                    // layout); keep the mirror type in both places an `int`.
                    if(opt.key == "host") {
                        if(opt.value.str_val == "js") {
                            output << "1";
                        } else if(opt.value.str_val == "native") {
                            output << "2";
                        } else {
                            output << "0";
                        }
                    } else {
                        output << "std::string_view(\"" << opt.value.str_val << "\")";
                    }
                    break;
                default:
                    break;
            }
            output << ";\n";
        }
    }

    if(!data.compiler_interfaces.empty()) {
        // writing each compiler interface
        for(const auto interface : data.compiler_interfaces) {
            output << "\tctx.add_compiler_interface(mod, \"" << interface << "\");\n";
        }
    }
    if(!data.indexers.empty()) {
        // writing each indexer (addIndexer copies the name into the module)
        for(const auto indexer : data.indexers) {
            output << "\tmod.addIndexer(\"" << indexer << "\");\n";
        }
    }
    if(data.caps_declared) {
        // Optional capability policy. `setCapabilities` takes a copied value
        // (not a retained view); an empty grant set is emitted as "".
        output << "\tmod.setCapabilities(\"" << format_capability_list(data.caps_mask) << "\");\n";
    }
    output << "\treturn mod;\n";
    output << "\t}\n";
    output << "}\n\n";

}