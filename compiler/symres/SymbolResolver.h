// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "std/chem_string_view.h"
#include "std/chem_string.h"
#include "compiler/ASTDiagnoser.h"
#include "ast/base/AccessSpecifier.h"
#include "ast/base/ASTAllocator.h"
#include "compiler/symres/SymbolTable.h"
#include "compiler/symres/SymbolRange.h"
#include "ChildResolver.h"
#include "LinkSignatureAPI.h"
#include "SymResLinkBodyAPI.h"
#include "GenericInstantiatorPassAPI.h"
#include "compiler/generics/GenInstantiatorAPI.h"
#include "compiler/generics/InstantiationsContainer.h"
#include "compiler/symres/CoreNodes.h"
#include "compiler/symres/ImplementationsIndex.h"

class ASTNode;

class AnnotableNode;

class FunctionType;

class AccessChain;

class FunctionDeclaration;

class AnnotationController;

class ImportPathHandler;

class Scope;

class GlobalInterpretScope;

class VariableIdentifier;

class CompilerBinder;

struct SymbolRef {
#ifdef DEBUG
private:
    /**
     * stored during debug only
     */
    chem::string debug_name;
#endif
public:

    /**
     * the symbol view
     */
    chem::string_view symbol;

    /**
     * the node symbol is pointing to
     */
    ASTNode* node;

#ifdef DEBUG
    /**
     * constructor
     */
    inline SymbolRef(
            chem::string_view symbol,
            ASTNode* node
    ) : symbol(symbol), node(node), debug_name(symbol) {

    }
#else
    /**
     * constructor
     */
    inline SymbolRef(
        chem::string_view symbol,
        ASTNode* node
    ) : symbol(symbol), node(node) {

    }
#endif


};

class CTranslator;

/**
 * SymbolResolver is responsible for linking symbols, every symbol can declare itself
 * on a map and another node can lookup this symbol, generate an error if not found
 */
class SymbolResolver : public ASTDiagnoser {
private:

    /**
     * the symbol table is the one used to store symbols inside
     */
    SymbolTable table;

    /**
     * returns true when `declaration` (a function marked @override) may
     * coexist with `previous` (an already declared function of the same name)
     * because they come from different modules.
     *
     * this is only called from the rare collision branch of
     * declare_function_quietly, so the ancestor walk it performs is never on
     * the hot path.
     */
    bool allows_cross_module_override(FunctionDeclaration* declaration, ASTNode* previous);

    inline bool declare_function_quietly(const chem::string_view& name, FunctionDeclaration* declaration) {
        const auto previous = getSymbolTable().declare_no_shadow_sym(name, (ASTNode*) declaration);
        if(previous == nullptr) {
            return true;
        } else {
            if(getSymbolTable().is_in_current_scope(previous)) {
                // a top level function marked @override may shadow a same named
                // function declared in a *different* module. same module (or no
                // @override) still reports a duplicate symbol as before.
                if(allows_cross_module_override(declaration, previous->activeNode)) {
                    getSymbolTable().declare(name, (ASTNode*) declaration);
                    return true;
                }
                dup_sym_error(name, previous->activeNode, (ASTNode*) declaration);
                getSymbolTable().declare(name, (ASTNode*) declaration);
                return true;
            } else {
                const auto p = ((ASTNode*) declaration)->parent();
                if(p && p->kind() == ASTNodeKind::NamespaceDecl) {
                    getSymbolTable().declare(name, (ASTNode*) declaration);
                } else {
                    // cross-module @override also applies here (previous not in
                    // the current scope, e.g. pulled in by an import)
                    if(allows_cross_module_override(declaration, previous->activeNode)) {
                        getSymbolTable().declare(name, (ASTNode*) declaration);
                        return true;
                    }
                    dup_sym_error(name, previous->activeNode, (ASTNode*) declaration);
                    getSymbolTable().declare(name, (ASTNode*) declaration);
                }
                return true;
            };
        }
    }

public:

    /**
     * the resolver is used to resolve children added using impl to
     * non container types like int or *int
     */
    ChildResolver child_resolver;

    /**
     * a reference to global interpret scope is required
     * which helps to resolve conditions inside compile time if statements
     * to link code
     */
    GlobalInterpretScope& comptime_scope;

    /**
     * a reference to path handler allows resolution of paths in import statements during
     * symbol resolution
     */
    ImportPathHandler& path_handler;

    /**
     * generic instantiation registration mutex (recursive: signature finalization
     * may recursively register new generic types encountered in signatures)
     */
    std::recursive_mutex generic_inst_reg_mutex;

    /**
     * guards inference/publication of a top-level VarInitStatement's type while
     * link-signature tasks run in parallel across files (another file may read
     * the global's known type concurrently).
     */
    std::recursive_mutex link_sig_type_mutex;

    /**
     * the everything related to annotations handler
     */
    AnnotationController& controller;

    /**
     * the core module provides some nodes that help compilation process
     * for example operator overloading requires that we constrain function types
     * the core module provides interfaces for overloading operators
     */
    CoreNodes& coreNodes;

    /**
     * all 'impl' blocks are indexes in this class, so we can retrieve when user
     * uses operator overloading for example.
     */
    ImplementationsIndex& implsIndex;

    /**
     * ast allocator is the pointer to the allocator that is used to allocate ast nodes
     * globally, because it is used to store usages of generic types, so they are never disposed
     * because usages of ast types are needed to generate implementations based on usage
     * it is currently also being used to replace function calls with variant calls, and
     * switch cases with variant cases, because these can only be replaced at symbol resolution
     */
    ASTAllocator* ast_allocator;

    /**
     * module level allocator, used to allocate things like destructors / move functions
     * for non public structs and variant definition, since they are expected to be present
     * throughout module, we use this allocator
     */
    ASTAllocator* mod_allocator;

    /**
     * this is the reference to file level allocator which is used
     * to allocate things during symbol resolution, disposed right after this file has
     * symbol resolved
     */
    ASTAllocator& allocator;

    /**
     * the compiler binder is required to symbol resolve embedded nodes and values
     */
    CompilerBinder& binder;

    /**
     * this contains the generic instantiations
     */
    InstantiationsContainer& instContainer;

    /**
     * the generic instantiator, that instantiates concrete generic implementations
     */
    GenericInstantiatorAPI genericInstantiator;

    /**
     * is the codegen for arch 64bit
     */
    bool is64Bit;

    /**
     * the current module being symbol resolved
     */
    ModuleScope* current_mod_scope = nullptr;

    /**
     * instead of declaring the file symbols right when they are found, we store the file symbols
     * and when we link the file, we take symbol range (start and end index) of the private symbols in this vector
     * and enable them in a nested file scope, which ends after linking the file dropping the private symbols
     */
    std::vector<SymbolRef> stored_file_symbols;

    /**
     * constructor
     */
    SymbolResolver(
            CompilerBinder& binder,
            GlobalInterpretScope& global,
            ImportPathHandler& handler,
            AnnotationController& controller,
            InstantiationsContainer& container,
            CoreNodes& coreNodes,
            ImplementationsIndex& implsIndex,
            bool is64Bit,
            ASTAllocator& allocator,
            ASTAllocator* modAllocator,
            ASTAllocator* astAllocator
    );

    /**
     * get the unresolved declaration
     */
    UnresolvedDecl* get_unresolved_decl();

    /**
     * get a mutable reference to underlying symbol table
     */
    inline SymbolTable& getSymbolTable() {
        return table;
    }

    /**
     * change the ast allocator to given allocator
     */
    void setASTAllocator(ASTAllocator& newASTAllocator) {
        ast_allocator = &newASTAllocator;
        genericInstantiator.setAllocator(newASTAllocator);
    }

    /**
     * global scope start
     */
    inline void global_scope_start() {
        getSymbolTable().scope_start(SymResScopeKind::Global);
    }

    /**
     * a module scope begins, a module scope doesn't contain no symbols
     * we'll improve the design so that module scopes don't introduce any overhead
     * of performance and memory
     * a module is just there to indicate that a module exists, it helps us delete symbols
     * only in a specific module
     */
    inline unsigned long module_scope_start() {
        return getSymbolTable().scope_start_index(SymResScopeKind::Module);
    }

    /**
     * a file scope begins, a file scope should not be popped, this is because
     * symbols are expected to exist in other files
     */
    inline unsigned long file_scope_start() {
        return getSymbolTable().scope_start_index(SymResScopeKind::File);
    }

    /**
     * when a scope begins, this should be called
     * it would put a scope on current vector
     */
    inline void scope_start() {
        getSymbolTable().scope_start(SymResScopeKind::Default);
    }

    /**
     * when a scope begins, this should be called
     * it would put a scope on current vector
     * this method also returns an index, call it only when an index is required
     */
    inline unsigned long scope_start_index() {
        return getSymbolTable().scope_start_index(SymResScopeKind::Default);
    }

    /**
     * ends the scope, keeps the symbol entries so they can imported later
     */
    inline void file_scope_end(unsigned long scope_index) {
        getSymbolTable().drop_all_scopes_from(scope_index);
    }

    /**
     * ends the scope, keeps the symbol entries so they can imported later
     */
    inline void module_scope_end(unsigned long scope_index) {
        getSymbolTable().drop_all_scopes_from(scope_index);
    }

    /**
     * when a scope ends, this should be called
     * it would pop a scope map from the current vector
     */
    inline void scope_end() {
        getSymbolTable().scope_end();
    }

    /**
     * find a symbol on current symbol map
     */
    ASTNode* find(const chem::string_view& name) {
        return getSymbolTable().resolve(name);
    }

    /**
     * find a symbol on current symbol map
     */
    ASTNode* find(std::string& name) {
        return find(chem::string_view(name.data(), name.size()));
    }

    /**
     * this links the nodes of coreNodes
     */
    void link_core_nodes();

    /**
     * declare a symbol that will override the previous symbol if exists
     */
    void declare_or_shadow(const chem::string_view &name, ASTNode* node);

    /**
     * declare a symbol
     */
    void declare(const chem::string_view &name, ASTNode *node);

    /**
     * declares a node with string : name
     * this shadows, if the current symbol is namespaced
     * its best to use as the default function for declaring symbols
     */
    bool declare_tld_default(const chem::string_view &name, ASTNode *node);

    /**
     * declares a symbol for which entry already exists
     */
    inline void declare_entry(const SymbolEntry* entry, long index) {
        getSymbolTable().declare_entry(entry, index);
    }

    /**
     * declare name for which you own a string name
     */
    inline void declare(std::string& name, ASTNode* node) {
        declare(chem::string_view(name.data(), name.size()), node);
    }

    /**
     * declare a symbol that will be disposed at the end of this file instead of module
     */
    void declare_file_disposable(const chem::string_view &name, ASTNode *node);

    /**
     * declare a symbol that will be disposed at the end of this file instead of module
     */
    inline void declare_file_disposable(std::string &name, ASTNode *node) {
        declare_file_disposable(chem::string_view(name.data(), name.size()), node);
    }

    /**
     * this is the ultimate declare function for a node (except top level functions)
     * it will declare the node according to the given specifier, private symbols disposed at the end of file
     * internal symbols disposed at the end of module, has_runtime dictates whether it's runtime_name will be declared
     */
    void declare_tld_node(const chem::string_view& name, ASTNode* node, AccessSpecifier specifier, bool has_runtime);

    /**
     * this is the ultimate declare function for a node (except top level functions)
     * it will declare the node according to the given specifier, private symbols disposed at the end of file
     * internal symbols disposed at the end of module, has_runtime dictates whether it's runtime_name will be declared
     */
    inline void declare_tld_node(std::string& name, ASTNode* node, AccessSpecifier specifier, bool has_runtime) {
        declare_tld_node(chem::string_view(name.data(), name.size()), node, specifier, has_runtime);
    }

    /**
     * helper method that should be used to declare functions that takes into account
     * multiple methods with same names, it will declare function with access specifier
     * internal, which means function is visible to files in current module
     */
    void declare_function(const chem::string_view& name, FunctionDeclaration* declaration);

    /**
     * helper method that should be used to declare functions that are private
     */
    void declare_private_function(const chem::string_view& name, FunctionDeclaration* declaration);

    /**
     * this is the ultimate function that is used to declare functions, it will take into account
     * it's access specifier, it will also overload the function (in current scope, if feasible)
     */
    void declare_function(const chem::string_view& name, FunctionDeclaration* decl, AccessSpecifier specifier);

    /**
     * an exported function is declared using this method
     */
    void declare_exported_function(const chem::string_view& name, FunctionDeclaration* declaration) {
        declare_function_quietly(name, declaration);
    }

    /**
     * declare imported symbol from the given children map node
     */
    void declareImportedSymbol(
            ChildrenMapNode* node,
            const std::span<chem::string_view>& parts,
            const chem::string_view& alias,
            SourceLocation loc
    );

    /**
     * top level declare all the symbols in a file
     */
    SymbolRange tld_declare_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path
    );

    /**
     * link the signatures in the file
     * the returned result must be passed to generic_instantiation_file
     */
    SymResSignatureResult link_signature_file(
            Scope& scope,
            unsigned int fileId,
            const SymbolRange& range
    );

    /**
     * generic instantiation pass (runs after link signature, before after_link_signature_file)
     */
    GenInstSignatureResult generic_instantiation_file(
            Scope& scope,
            unsigned int fileId,
            const SymbolRange& range,
            SymResSignatureResult& sig_res
    );

    /**
     * link the signatures in the file (runs after generic instantiation)
     */
    void after_link_signature_file(
            Scope& scope,
            unsigned int fileId,
            const SymbolRange& range
    );

    /**
     * declare and link file in one shot, the symbols inside the file are erased
     */
    void declare_and_link_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path
    );

    /**
     * do not symbol resolve the file, just import it, it will just declare the symbols inside
     */
    void import_file(std::vector<ASTNode*>& nodes, const std::string_view& path, bool restrict_public);

    /**
     * enable file symbols for given scope index
     * this method allows you to redirect to a different table
     */
    void enable_file_symbols(SymbolTable& table, const SymbolRange& range);

    /**
     * will clear the symbol resolver, to make it ready for another compilation
     */
    void clear() {
        getSymbolTable().clear();
        stored_file_symbols.clear();
    }

};
