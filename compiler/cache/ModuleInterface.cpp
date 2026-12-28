// Copyright (c) Chemical Language Foundation 2026.

#include "ModuleInterface.h"
#include "CanonicalSource.h"
#include "CacheEntry.h"
#include "compiler/processor/ASTFileResult.h"

#include "compiler/lab/LabModule.h"
#include "core/source/LocationManager.h"
#include "ast/base/ASTNode.h"
#include "ast/structures/Scope.h"
#include "ast/statements/Export.h"
#include "ast/statements/UsingStmt.h"
#include "ast/statements/Import.h"
#include "ast/statements/VarInit.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/EnumDeclaration.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/MembersContainer.h"
#include "ast/structures/If.h"
#include "ast/statements/Typealias.h"

#include <algorithm>
#include <map>

namespace chem::cache {

namespace {

bool isPlainElidableFunction(ASTNode* node) {
    if (node == nullptr || node->kind() != ASTNodeKind::FunctionDecl) return false;
    auto* decl = node->as_function_unsafe();
    if (!decl || !decl->body.has_value()) return false;
    if (decl->specifier() != AccessSpecifier::Public) return false;
    if (decl->is_comptime() || decl->is_async() || decl->is_expand_fn() ||
        decl->is_compiler_decl() || decl->is_extern() || decl->isExtensionFn()) {
        return false;
    }
    if (decl->where_clause != nullptr || decl->generic_parent != nullptr) return false;
    if (decl->attrs.inline_strategy != InlineStrategy::None) return false;
    // Skip functions whose parent is a container/namespace: their body may
    // be reached through implicit methods; only top-level free functions are
    // safely elided (callers collect spans only from file top-level nodes).
    return true;
}

bool scanMaterializableNode(ASTNode* node);

bool scanContainerMembers(ASTNode* container) {
    if (!container) return false;
    switch (container->kind()) {
        case ASTNodeKind::StructDecl:
        case ASTNodeKind::UnionDecl:
        case ASTNodeKind::VariantDecl: {
            auto* mc = container->as_members_container();
            if (!mc || mc->generic_parent != nullptr) return false;
            for (ASTNode* member : mc->get_parsed_nodes_container()) {
                if (!scanMaterializableNode(member)) return false;
            }
            for (ASTNode* member : mc->evaluated_nodes()) {
                if (!scanMaterializableNode(member)) return false;
            }
            return true;
        }
        case ASTNodeKind::EnumDecl:
            return true;
        default:
            return false;
    }
}

bool scanMaterializableNode(ASTNode* node) {
    if (node == nullptr) return true;
    switch (node->kind()) {
        case ASTNodeKind::FunctionDecl: {
            auto* decl = node->as_function_unsafe();
            if (!decl) return false;
            if (decl->is_comptime() || decl->is_async() || decl->is_expand_fn() ||
                decl->is_compiler_decl() || decl->isExtensionFn()) {
                return false;
            }
            if (decl->where_clause != nullptr || decl->generic_parent != nullptr) return false;
            if (decl->attrs.inline_strategy != InlineStrategy::None) return false;
            return true;
        }
        case ASTNodeKind::StructDecl:
        case ASTNodeKind::UnionDecl:
        case ASTNodeKind::VariantDecl:
            return scanContainerMembers(node);
        case ASTNodeKind::EnumDecl:
            return true;
        case ASTNodeKind::StructMember:
        case ASTNodeKind::VariantMember:
        case ASTNodeKind::EnumMember:
            return true;
        case ASTNodeKind::TypealiasStmt: {
            auto* alias = node->as_typealias_unsafe();
            return alias && !alias->is_comptime() && alias->generic_parent == nullptr;
        }
        case ASTNodeKind::UsingStmt:
        case ASTNodeKind::ExportStmt:
            return true;
        case ASTNodeKind::NamespaceDecl: {
            auto* ns = node->as_namespace_unsafe();
            if (!ns || ns->is_comptime() || ns->is_compiler_decl()) return false;
            for (ASTNode* child : ns->nodes) {
                if (!scanMaterializableNode(child)) return false;
            }
            return true;
        }
        case ASTNodeKind::Scope: {
            auto* scope = node->as_scope_unsafe();
            if (!scope) return false;
            for (ASTNode* child : scope->nodes) {
                if (!scanMaterializableNode(child)) return false;
            }
            return true;
        }
        default:
            // Generic/interface/impl/embedded/comptime/if/var/import nodes
            // fall back to the full check path.
            return false;
    }
}

bool moduleCanMaterialize(LabModule* module, bool compile_time_risk) {
    if (compile_time_risk) return false;
    if (!module) return false;
    if (module->type != LabModuleType::Directory && module->type != LabModuleType::Files) return false;
    if (module->types_only || module->is_remote) return false;
    if (!module->headers.empty() || !module->indexers.empty() ||
        !module->compiler_interfaces.empty()) {
        return false;
    }
    for (const auto& file_ptr : module->direct_files) {
        if (!file_ptr.result) return false;
        for (ASTNode* node : file_ptr.result->unit.scope.body.nodes) {
            if (!scanMaterializableNode(node)) return false;
        }
    }
    return true;
}

void collectElidableBodySpans(LabModule* module, LocationManager& loc_man,
                              const std::string& abs_path,
                              std::vector<CanonicalBodySpan>& spans) {
    for (const auto& file_ptr : module->direct_files) {
        if (!file_ptr.result || file_ptr.result->abs_path != abs_path) continue;
        for (ASTNode* node : file_ptr.result->unit.scope.body.nodes) {
            if (!isPlainElidableFunction(node)) continue;
            // A function nested inside a namespace/container is not directly in
            // the file scope list above; top-level functions are.
            auto* decl = node->as_function_unsafe();
            if (decl->get_parent() != nullptr &&
                decl->get_parent()->kind() != ASTNodeKind::FileScope &&
                decl->get_parent()->kind() != ASTNodeKind::ModuleScope) {
                continue;
            }
            const auto pos = loc_man.getLocationPos(decl->body->encoded_location());
            if (pos.fileId != file_ptr.file_id) continue;
            spans.push_back({pos.start.line, pos.start.character});
        }
    }
}

} // namespace

ModuleInterfacePackage analyzeModuleInterface(
        LabModule* module,
        LocationManager& loc_man,
        const std::vector<ModuleFileInput>& files,
        bool compile_time_risk) {
    ModuleInterfacePackage out;
    if (!module) return out;
    out.can_materialize_decls = moduleCanMaterialize(module, compile_time_risk);
    const bool elide_bodies = out.can_materialize_decls && !compile_time_risk;

    std::vector<const ModuleFileInput*> sorted;
    sorted.reserve(files.size());
    for (const auto& f : files) sorted.push_back(&f);
    std::sort(sorted.begin(), sorted.end(), [](const ModuleFileInput* a, const ModuleFileInput* b) {
        return a->path < b->path;
    });

    Hasher h("module-iface-own-v1");
    h.u32(kCacheSchemaVersion);
    h.u64(sorted.size());
    bool any_unverified = false;
    for (const ModuleFileInput* f : sorted) {
        Hash256 file_hash{};
        uint8_t mode = 0;
        if (!f->canonical_ok) {
            file_hash = f->raw_hash;
            mode = 0; // raw fallback
        } else if (!elide_bodies) {
            file_hash = f->canonical_hash;
            mode = 1; // full canonical (conservative for non-whitelisted modules)
        } else {
            std::vector<CanonicalBodySpan> spans;
            collectElidableBodySpans(module, loc_man, f->path, spans);
            std::string bytes;
            bool read_ok = readFileBytes(f->path, bytes) &&
                           Sha256::digest(bytes) == f->raw_hash;
            if (!read_ok) {
                out.source_mismatch = true;
                any_unverified = true;
                file_hash = f->canonical_hash;
                mode = 1;
            } else {
                auto elided = canonicalHashWithElidedBodies(bytes, spans);
                if (elided.canonical_ok) {
                    file_hash = elided.canonical_hash;
                    mode = 2; // body-elided canonical
                } else {
                    file_hash = f->canonical_hash;
                    mode = 1;
                }
            }
        }
        h.str(f->path);
        h.u8(mode);
        h.hash(file_hash);
    }
    out.own_digest = h.finish();
    out.cacheable = !any_unverified && !out.source_mismatch;
    return out;
}

} // namespace chem::cache
