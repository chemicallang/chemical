// Copyright (c) Chemical Language Foundation 2025.

#include "MIRLowerer.h"
#include "MIRLowererInternal.h"
#include "MIRLowererHelpers.h"
#include "MIRABI.h"
#include "MIRPrototype.h"
#include "MIRCheckElision.h"
#include "compiler/lab/LabModule.h"
#include "compiler/lab/ModuleCapabilities.h"
#include "ast/structures/ModuleScope.h"
#include "preprocess/visitors/RecursiveVisitor.h"

#include <cstdlib>
#include <iostream>
#include <optional>
#include <chrono>
#include <vector>

namespace mir {

MIRLowerer::~MIRLowerer() = default;


// The lowerer currently lowering on this thread. The translation driver wires
// the shared comptime callbacks once (they capture the *driver* lowerer); a
// parallel worker lowers through its own lowerer, so the callbacks consult this
// to publish/read the worker's folded comptime parameter bindings rather than
// the driver's. Null outside a lowering, in which case the callbacks fall back
// to the driver (the serial behaviour). Kept in a translation unit (not a
// header) so every backend shares one definition.
static thread_local MIRLowerer* tls_current_lowering = nullptr;

MIRLowerer* MIRLowerer::current_lowering() noexcept {
    return tls_current_lowering;
}

MIRLowerer* MIRLowerer::set_current_lowering(MIRLowerer* l) noexcept {
    MIRLowerer* prev = tls_current_lowering;
    tls_current_lowering = l;
    return prev;
}

} // namespace mir

#include "ast/base/BaseType.h"
#include "ast/types/GenericType.h"
#include "ast/types/DynamicType.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/ImplDefinition.h"
#include "ast/base/Value.h"
#include "ast/utils/Operation.h"
#include "ast/values/IntNumValue.h"
#include "ast/values/BoolValue.h"
#include "ast/values/FloatValue.h"
#include "ast/values/DoubleValue.h"
#include "ast/values/StringValue.h"
#include "ast/values/Negative.h"
#include "ast/values/NotValue.h"
#include "ast/values/BitwiseNot.h"
#include "ast/values/Expression.h"
#include "ast/values/CastedValue.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/DereferenceValue.h"
#include "ast/values/IndexOperator.h"
#include "ast/values/AddrOfValue.h"
#include "ast/values/ReferenceOfValue.h"
#include "ast/values/ArrayValue.h"
#include "ast/values/StructValue.h"
#include "ast/values/DynamicValue.h"
#include "ast/values/ComptimeValue.h"
#include "ast/values/StructMemberInitializer.h"
#include "ast/values/ValueNode.h"
#include "ast/values/AccessChain.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/Scope.h"
#include "ast/structures/BlockScope.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/structures/If.h"
#include "ast/structures/WhileLoop.h"
#include "ast/structures/ForLoop.h"
#include "ast/structures/EnumMember.h"
#include "ast/statements/VarInit.h"
#include "ast/statements/Return.h"
#include "ast/statements/Assignment.h"
#include "ast/statements/Break.h"
#include "ast/statements/Continue.h"
#include "ast/statements/IncDecNode.h"
#include "ast/statements/InlineAsmStmt.h"
#include "ast/statements/AccessChainNode.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/values/IncDecValue.h"
#include "ast/statements/ValueWrapperNode.h"
#include "ast/values/SizeOfValue.h"
#include "ast/values/AlignOfValue.h"
#include "ast/values/OffsetOfValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/ZeroedValue.h"
#include "ast/values/IfValue.h"
#include "ast/values/IsValue.h"
#include "ast/values/VariantCase.h"
#include "ast/values/VariantCaseVariable.h"
#include "ast/values/LambdaFunction.h"
#include "ast/values/ExtractionValue.h"
#include "ast/values/NewTypedValue.h"
#include "ast/values/NewValue.h"
#include "ast/values/PlacementNewValue.h"
#include "ast/statements/DestructStmt.h"
#include "ast/statements/DeallocStmt.h"
#include "ast/statements/PlacementNewNode.h"
#include "ast/statements/EmbeddedNode.h"
#include "ast/values/EmbeddedValue.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/structures/CapturedVariable.h"
#include "ast/values/SwitchValue.h"
#include "ast/values/LoopValue.h"
#include "ast/values/PatternMatchExpr.h"
#include "ast/values/InValue.h"
#include "ast/values/BlockValue.h"
#include "ast/statements/PatternMatchExprNode.h"
#include "ast/statements/Return.h"
#include "ast/statements/Break.h"
#include "ast/statements/Continue.h"
#include "ast/values/AwaitExpression.h"
#include "compiler/async/AsyncCTypes.h"
#include "compiler/async/AwaitNormalizePass.h"
#include "ast/types/ArrayType.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/DoWhileLoop.h"
#include "ast/structures/ForInLoop.h"
#include "ast/structures/InheritedType.h"
#include "ast/structures/BaseDefMember.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/UnnamedStruct.h"
#include "ast/structures/UnnamedUnion.h"
#include "ast/types/StructType.h"
#include "compiler/symres/ImplementationsIndex.h"
#include "compiler/symres/CoreNodes.h"
#include "MIREmitter.h"

namespace mir {

// --- optional D5 instrumentation (see MIRHotOps.h) --------------------------
#ifdef MIR_OPS_COUNTERS
MIRHotOps g_hot_ops;
namespace {
struct MIRHotOpsPrinter {
    ~MIRHotOpsPrinter() {
        if (std::getenv("MIR_OPS") == nullptr) return;
        std::cerr << "[MIR_OPS] functions=" << g_hot_ops.functions
                  << " instrs=" << g_hot_ops.instrs
                  << " lower_ms=" << (g_hot_ops.lower_ns / 1000000ULL)
                  << " place_lookup=" << g_hot_ops.place_lookup
                  << " place_bind=" << g_hot_ops.place_bind
                  << " name_lookup=" << g_hot_ops.name_lookup
                  << " name_bind=" << g_hot_ops.name_bind
                  << " type_map=" << g_hot_ops.type_map
                  << " intern=" << g_hot_ops.intern << std::endl;
    }
} g_hot_ops_printer;
} // namespace
#endif
// ---------------------------------------------------------------------------


PlaceId MIRLowerer::place_for_linked(ASTNode* linked) const {
    if (!linked) return MIR_INVALID_ID;
    MIR_OP(place_lookup);
    auto it = var_places_.find(linked);
    if (it == var_places_.end()) return MIR_INVALID_ID;
    return it->second;
}

PlaceId MIRLowerer::resolve_place_silent(Value* v) {
    if (!v) return MIR_INVALID_ID;
    Value* t = v;
    if (t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() == 1) t = c->values[0];
    }
    if (t->val_kind() != ValueKind::Identifier) return MIR_INVALID_ID;
    return place_for_linked(t->as_identifier_unsafe()->linked);
}

PlaceId MIRLowerer::resolve_place(Value* v, std::string& error) {
    if (!v) {
        error = "null place expression";
        return MIR_INVALID_ID;
    }
    Value* t = v;
    if (t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() == 1) t = c->values[0];
    }
    if (t->val_kind() != ValueKind::Identifier) {
        error = "expression is not a simple place (kind " +
                std::to_string(static_cast<int>(t->val_kind())) + ")";
        return MIR_INVALID_ID;
    }
    auto* id = t->as_identifier_unsafe();
    const PlaceId p = place_for_linked(id->linked);
    if (p == MIR_INVALID_ID) {
        error = "identifier '" + std::string(id->value.data(), id->value.size()) +
                "' does not resolve to a local place";
        return MIR_INVALID_ID;
    }
    return p;
}

PlaceId MIRLowerer::resolve_place_or_lower(Value* v, std::string& error) {
    const PlaceId direct = resolve_place(v, error);
    if (direct != MIR_INVALID_ID) return direct;
    // member access on the result of an expression (e.g. a function call that
    // returns an aggregate temporary): lower it and use its place if any.
    Value* t = v;
    if (t && t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() == 1) t = c->values[0];
    }
    if (!t) return MIR_INVALID_ID;
    std::string inner;
    MIRExprResult r = lower_expr(t, inner);
    if (r.ok() && r.kind == MIRExprKind::Place) return static_cast<PlaceId>(r.id);
    error = "expression is not a simple place (kind " +
            std::to_string(static_cast<int>(t->val_kind())) + ")" +
            (inner.empty() ? std::string() : ("; " + inner));
    return MIR_INVALID_ID;
}

FunctionDeclaration* MIRLowerer::resolve_method_fallback(BaseType* recv_type,
                                                         const std::string& name) {
    if (name.empty()) return nullptr;
    if (recv_type) {
        ASTNode* node = recv_type->get_direct_linked_canonical_node();
        if (!node) node = recv_type->get_direct_linked_node();
        if (node) {
            MembersContainer* mc = node->get_members_container();
            if (mc) {
                FunctionDeclaration* f =
                    mc->any_child_function(chem::string_view(name.data(), name.size()));
                if (f) return f;
            }
        }
    }
    // last resort: a top-level function with this name (extension functions on
    // non-static interfaces are not registered on the receiver's container)
    if (symbol_lookup_) return symbol_lookup_(name);
    return nullptr;
}

ExtendableMembersContainerNode* MIRLowerer::receiver_user_container(BaseType* recv_type) {
    if (!recv_type) return nullptr;
    BaseType* t = recv_type->canonical();
    if (!t) return nullptr;
    if (t->kind() == BaseTypeKind::Pointer) {
        t = t->as_pointer_type()->type ? t->as_pointer_type()->type->canonical() : nullptr;
    } else if (t->kind() == BaseTypeKind::Reference) {
        t = t->as_reference_type()->type ? t->as_reference_type()->type->canonical() : nullptr;
    }
    if (!t) return nullptr;
    ASTNode* n = t->get_direct_linked_canonical_node();
    if (!n) return nullptr;
    if (n->kind() == ASTNodeKind::InterfaceDecl) {
        // inside a default method the receiver is the interface `self`; the
        // emitted method belongs to the active impl struct
        auto* iface = n->as_interface_def_unsafe();
        if (iface->active_user && !iface->is_static()) return iface->active_user;
    }
    return n->as_extendable_member_container();
}

SymbolId MIRLowerer::intern_method_function(FunctionDeclaration* decl, BaseType* recv_type) {
    ASTNode* parent = decl ? decl->parent() : nullptr;
    if (!parent || parent->kind() != ASTNodeKind::InterfaceDecl) {
        return intern_function(decl);
    }
    auto* iface = parent->as_interface_def_unsafe();
    if (iface->is_static()) return intern_function(decl);
    ExtendableMembersContainerNode* user = receiver_user_container(recv_type);
    if (!user) return intern_function(decl);

    // an interface default method is emitted once per implementing struct; the
    // mangler keys its name off `active_user`, so set it while mangling
    // `active_user` and the mangler are shared translator state: hold the
    // visitor lock across setting it and mangling (the mangler callback re-locks
    // recursively).
    std::unique_lock<std::recursive_mutex> visitor_lock;
    if (visitor_mutex_) visitor_lock = std::unique_lock<std::recursive_mutex>(*visitor_mutex_);
    const auto prev = iface->active_user;
    iface->active_user = user;
    const std::string& name = mangle(decl);
    iface->active_user = prev;
    if (name.empty()) return intern_function(decl);

    auto it = named_method_symbols_.find(name);
    if (it != named_method_symbols_.end()) return it->second;

    TypeId ret = decl->returnType ? types_.map(decl->returnType) : types_.void_type();
    MIRScratch<TypeId> _ptypes(*this);
    std::vector<TypeId>& ptypes = _ptypes.v;
    for (FunctionParam* p : decl->params) {
        ptypes.push_back(p && p->type ? types_.map(p->type) : types_.opaque_type());
    }
    TypeId ftype = types_.function_signature(ret, ptypes, decl->isVariadic());
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Function;
    rec.linkage = (decl->is_extern() || decl->is_linkage_public()) ? MIRLinkage::External
                                                                  : MIRLinkage::Internal;
    rec.has_body = !decl->is_extern();
    rec.panic_free = decl->attrs.forbids_panic;
    rec.alloc_free = decl->attrs.forbids_alloc;
    rec.unsafe_free = decl->attrs.forbids_unsafe;
    rec.blocking_free = decl->attrs.forbids_blocking;
    rec.noreturn = decl->attrs.noreturn || decl->attrs.is_noReturn;
    rec.stdcall = decl->is_std_call();
    rec.type = ftype;
    SymbolId s = module_.symbols.add(rec, name.data(), static_cast<uint32_t>(name.size()),
                                     name.data(), static_cast<uint32_t>(name.size()));
    named_method_symbols_[name] = s;
    const uint32_t sig = intern_region_signature(decl);
    if (sig != MIR_INVALID_ID) module_.set_symbol_region_signature(s, sig);
    return s;
}

MIRExprResult MIRLowerer::lower_address_of(Value* inner, std::string& error,
                                          bool raw_mutable) {
    Value* t = inner;
    if (t && t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() == 1) t = c->values[0];
    }
    if (t && t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() >= 2) {
            // `&raw obj.field` / `&raw ptr->field`: return the last field address
            MIRExprResult first = lower_expr(c->values[0], error);
            if (!first.ok()) return first;
            PlaceId cur_place = MIR_INVALID_ID;
            ValueId cur_ptr = MIR_NULL;
            bool have_ptr = false;
            if (first.kind == MIRExprKind::Place) {
                cur_place = static_cast<PlaceId>(first.id);
                if (raw_mutable) mark_raw_escaped(cur_place);
            } else if (first.kind == MIRExprKind::Value ||
                       first.kind == MIRExprKind::Address) {
                cur_ptr = static_cast<ValueId>(first.id);
                have_ptr = true;
            } else {
                error = "address-of member base is not a place or pointer";
                return MIRExprResult::error();
            }
            for (size_t i = 1; i < c->values.size(); ++i) {
                std::string fname;
                if (!member_field_path(c->values[i - 1], c->values[i], fname, error)) return MIRExprResult::error();
                const ConstantId fc = module_.constants.add_string(
                    MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
                const TypeId ft = types_.map(c->values[i]->getType());
                const ValueId faddr = have_ptr ? builder_->field_addr_ptr(cur_ptr, fc, ft)
                                               : builder_->field_addr(cur_place, fc, ft);
                const MIRTypeRecord& ftr = module_.types.get(ft);
                const bool last = (i + 1 == c->values.size());
                if (last) {
                    if (ftr.kind == MIRTypeKind::Reference) {
                        // `&raw ref` on a reference field yields the referent
                        return MIRExprResult::value(builder_->load_indirect(faddr, ft), ft);
                    }
                    // the address of the last field (`&raw obj.field`)
                    return MIRExprResult::value(faddr, types_.pointer_type(ft, true));
                }
                // an intermediate pointer/reference field is dereferenced so the
                // next field is reached through it (`a.b->c`)
                cur_ptr = (ftr.kind == MIRTypeKind::Pointer ||
                           ftr.kind == MIRTypeKind::Reference)
                              ? builder_->load_indirect(faddr, ft)
                              : faddr;
                have_ptr = true;
            }
        }
    }
    if (t && t->val_kind() == ValueKind::DereferenceValue) {
        // `&*p` / `&raw *p` -> the pointer p itself
        auto* d = t->as_dereference_value_unsafe();
        MIRExprResult p = lower_expr(d->getValue(), error);
        if (!p.ok()) return p;
        return MIRExprResult::value(static_cast<ValueId>(p.id), p.type);
    }
    if (t && t->val_kind() == ValueKind::IndexOperator) {
        // `&raw arr[i]` / `&mut ptr[i]` -> the element address, not the element value
        auto* io = t->as_index_op_unsafe();
        MIRExprResult base = lower_expr(io->parent_val, error);
        if (!base.ok()) return base;
        maybe_register_call_temp(io->parent_val, base);
        if (base.kind == MIRExprKind::Place) {
            const TypeId bt = builder_->function().places[base.id].type;
            if (abi::is_struct_like(module_, bt)) {
                // `&x[i]` on a struct uses the `Index`/`IndexMut` method, which
                // already returns a pointer to the element
                BaseType* recv_t = io->parent_val ? io->parent_val->getType() : nullptr;
                FunctionDeclaration* fd = resolve_method_fallback(recv_t, "index_mut");
                if (!fd) fd = resolve_method_fallback(recv_t, "index");
                if (fd) {
                    VariableIdentifier op_id(chem::string_view("index"), nullptr, ZERO_LOC);
                    op_id.linked = fd;
                    FunctionCall op_call(&op_id, fd->returnType, ZERO_LOC);
                    op_call.values.push_back(io->idx);
                    return lower_method_call(base, recv_t, &op_call, error);
                }
            }
        }
        MIRExprResult idx = lower_expr(io->idx, error);
        if (!idx.ok()) return idx;
        const TypeId et = types_.map(io->getType());
        const TypeId ptrt = types_.pointer_type(et, true);
        if (base.kind == MIRExprKind::Place) {
            if (raw_mutable) mark_raw_escaped(static_cast<PlaceId>(base.id));
            return MIRExprResult::value(
                builder_->index_addr(static_cast<PlaceId>(base.id),
                                     static_cast<ValueId>(idx.id), et),
                ptrt);
        }
        if (base.kind == MIRExprKind::Value || base.kind == MIRExprKind::Address) {
            return MIRExprResult::value(
                builder_->index_addr_ptr(static_cast<ValueId>(base.id),
                                         static_cast<ValueId>(idx.id), et),
                ptrt);
        }
        error = "address-of index base is not a place or pointer";
        return MIRExprResult::error();
    }
    if (t && t->val_kind() == ValueKind::Identifier) {
        auto* id = t->as_identifier_unsafe();
        if (id->linked && id->linked->kind() == ASTNodeKind::VariantCaseVariable) {
            return lower_variant_payload(id->linked->as_variant_case_var_unsafe(), true, error);
        }
        if (id->linked && id->linked->kind() == ASTNodeKind::PatternMatchId) {
            auto* pmid = id->linked->as_patt_match_id_unsafe();
            if (place_for_linked(pmid) == MIR_INVALID_ID) {
                if (pmid->matchExpr != nullptr && pmid->matchExpr->is_tuple) {
                    return lower_pattern_element(pmid->matchExpr, pmid, true, error);
                }
                if (pmid->matchExpr != nullptr && pmid->matchExpr->is_array_pattern) {
                    return lower_array_pattern_element(pmid->matchExpr, pmid, true, error);
                }
                return lower_pattern_payload(pmid->matchExpr, pmid->member_param, true, error);
            }
            // Tuple destructuring binds a local: fall through to the normal
            // address-of-place path below.
        }
        if (id->linked && id->linked->kind() == ASTNodeKind::CapturedVariable) {
            return lower_captured_variable(id->linked->as_captured_var_unsafe(), true, error);
        }
        if (id->linked && id->linked->kind() == ASTNodeKind::ForInLoopStmt) {
            const PlaceId place = place_for_linked(id->linked);
            if (place != MIR_INVALID_ID) {
                const TypeId pt = builder_->function().places[place].type;
                return MIRExprResult::value(builder_->load(place, pt), pt);
            }
        }
        if (is_implicit_field_node(id->linked) && current_self_param_) {
            // `&field` inside a method is `&self.field`
            VariableIdentifier self_id(current_self_param_->name,
                                       current_self_param_->type, ZERO_LOC);
            self_id.linked = current_self_param_;
            std::string fname;
            if (!member_field_path(&self_id, id, fname, error)) {
                return MIRExprResult::error();
            }
            const ConstantId fc = module_.constants.add_string(
                MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
            const TypeId ft = types_.map(id->getType());
            MIRExprResult sb = lower_expr(&self_id, error);
            if (!sb.ok()) return sb;
            const ValueId faddr = (sb.kind == MIRExprKind::Place)
                                      ? builder_->field_addr(static_cast<PlaceId>(sb.id), fc, ft)
                                      : builder_->field_addr_ptr(static_cast<ValueId>(sb.id), fc, ft);
            const MIRTypeRecord& ftr = module_.types.get(ft);
            if (ftr.kind == MIRTypeKind::Reference) {
                // `&raw ref` on a reference field yields the referent address
                // (the stored reference value), not the field's own address
                return MIRExprResult::value(builder_->load_indirect(faddr, ft), ft);
            }
            return MIRExprResult::value(faddr, types_.pointer_type(ft, true));
        }
        const PlaceId p = place_for_linked(id->linked);
        if (p != MIR_INVALID_ID) {
            if (raw_mutable) mark_raw_escaped(p);
            const TypeId pt = builder_->function().places[p].type;
            const MIRTypeRecord& pr = module_.types.get(pt);
            const TypeId ast_t = types_.map(id->getType());
            if (pr.kind == MIRTypeKind::Reference ||
                (abi::is_aggregate(module_, ast_t) && pr.kind == MIRTypeKind::Pointer)) {
                // a reference denotes its referent, so `&x` is the reference value;
                // an aggregate parameter passed by pointer likewise
                return MIRExprResult::value(builder_->load(p, pt), pt);
            }
            const TypeId ptrt = types_.pointer_type(pt, true);
            return MIRExprResult::value(builder_->address_of(p, ptrt), ptrt);
        }
        const PlaceId pn = place_for_name(id->value);
        if (pn != MIR_INVALID_ID) {
            const TypeId pt = builder_->function().places[pn].type;
            const MIRTypeRecord& pr = module_.types.get(pt);
            const TypeId ast_t = types_.map(id->getType());
            if (pr.kind == MIRTypeKind::Reference ||
                (abi::is_aggregate(module_, ast_t) && pr.kind == MIRTypeKind::Pointer)) {
                return MIRExprResult::value(builder_->load(pn, pt), pt);
            }
            const TypeId ptrt = types_.pointer_type(pt, true);
            return MIRExprResult::value(builder_->address_of(pn, ptrt), ptrt);
        }
        if (id->linked && id->linked->kind() == ASTNodeKind::VarInitStmt) {
            auto* vi = id->linked->as_var_init();
            const SymbolId gs = intern_global(vi);
            const TypeId vt = types_.map(id->getType());
            const TypeId ptrt = types_.pointer_type(vt, false);
            // `&raw global` evaluates to the global's address, exactly like
            // `&raw local` above: report it as a value, not as an address-of-place.
            // An `Address` result means "this is a place; the expression's value
            // is the pointee", which made every store of `&raw global` into a
            // pointer destination write the *dereferenced* global instead (the
            // C backend then emitted `*(&g)` where the field type is `T*`).
            return MIRExprResult::value(builder_->global_addr(gs, ptrt), ptrt);
        }
        const std::string gname(id->value.data(), id->value.size());
        if (!gname.empty()) {
            const SymbolId gs = intern_named_global(gname);
            const TypeId vt = types_.map(id->getType());
            const TypeId ptrt = types_.pointer_type(vt, false);
            return MIRExprResult::value(builder_->global_addr(gs, ptrt), ptrt);
        }
    }
    MIRExprResult in = lower_expr(inner, error);
    if (!in.ok()) return in;
    // `&create()` keeps the call's temporary alive until the statement ends
    // (or the enclosing block when TLE applies), and the address-of operator
    // must return that temporary's address rather than the place itself.
    maybe_register_call_temp(inner, in);
    if (in.kind == MIRExprKind::Place) {
        const PlaceId place = static_cast<PlaceId>(in.id);
        const TypeId pt = builder_->function().places[place].type;
        const TypeId ptrt = types_.pointer_type(pt, true);
        return MIRExprResult::value(builder_->address_of(place, ptrt), ptrt);
    }
    return in;
}

void MIRLowerer::set_impls(ImplementationsIndex* idx, CoreNodes* core) {
    impls_index_ = idx;
    core_nodes_ = core;
    types_.set_copy_resolver([idx, core](BaseType* type) -> bool {
        if (idx == nullptr || core == nullptr || core->copy_interface == nullptr ||
            type == nullptr) {
            return false;
        }
        auto* container = type->get_members_container();
        if (container == nullptr) return false;
        return idx->get_impl(static_cast<ASTNode*>(core->copy_interface), container) != nullptr;
    });
}

void MIRLowerer::mark_moved(PlaceId place) {
    for (auto& d : destructibles_) {
        if (d.pattern_source == place) {
            // A payload materialized out of this value moves with it: its
            // slots must not drop what the destination now owns.
            builder_->set_drop(d.flag, false);
            set_drop_fields(d.fields, false);
        }
        if (d.place == place) {
            d.field_moved = true;
            builder_->set_drop(d.flag, false);
            set_drop_fields(d.fields, false);
        }
    }
}

void MIRLowerer::clear_moved_ref(Value* value) {
    Value* t = value;
    for (int guard = 0; guard < 4 && t; ++guard) {
        if (t->val_kind() == ValueKind::AccessChain) {
            auto* c = t->as_access_chain_unsafe();
            if (c->values.size() == 1) { t = c->values[0]; continue; }
            break;
        }
        if (t->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(t);
            if (u->getValue()) { t = u->getValue(); continue; }
            break;
        }
        break;
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return;
    auto* id = t->as_identifier_unsafe();
    if (!id->linked || id->linked->kind() != ASTNodeKind::PatternMatchId) {
        PlaceId own = place_for_linked(id->linked);
        if (own == MIR_INVALID_ID) own = place_for_name(id->value);
        if (own != MIR_INVALID_ID) mark_moved(own);
        return;
    }
    PatternMatchExpr* pm = id->linked->as_patt_match_id_unsafe()->matchExpr;
    if (!pm || !pm->expression) return;
    Value* src = pm->expression;
    for (int guard = 0; guard < 4 && src; ++guard) {
        if (src->val_kind() == ValueKind::AccessChain) {
            auto* c = src->as_access_chain_unsafe();
            if (c->values.size() == 1) { src = c->values[0]; continue; }
            break;
        }
        break;
    }
    if (!src || src->val_kind() != ValueKind::Identifier) return;
    auto* sid = src->as_identifier_unsafe();
    PlaceId sp = place_for_linked(sid->linked);
    if (sp == MIR_INVALID_ID) sp = place_for_name(sid->value);
    if (sp != MIR_INVALID_ID) mark_moved(sp);
}

void MIRLowerer::mark_moved_value(Value* value) {
    Value* t = value;
    for (int guard = 0; guard < 4 && t; ++guard) {
        if (t->val_kind() == ValueKind::AccessChain) {
            auto* c = t->as_access_chain_unsafe();
            if (c->values.size() == 1) { t = c->values[0]; continue; }
            return;
        }
        if (t->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(t);
            if (u->getValue()) { t = u->getValue(); continue; }
            return;
        }
        break;
    }
    if (!t) return;
    if (t->val_kind() == ValueKind::FunctionCall) {
        // A variant constructor (`Stream.Tcp(x)`, `Result.Ok(x)`) takes its
        // arguments by value, so every argument is moved into the constructed
        // value. Without this, the temporary's destructor runs at the end of the
        // statement and frees what the constructed value now owns (a closed
        // socket, a freed string, ...). Recurse for nested constructors.
        auto* fc = t->as_func_call_unsafe();
        ASTNode* leaf = nullptr;
        if (fc->parent_val) {
            if (fc->parent_val->val_kind() == ValueKind::AccessChain) {
                auto* ch = fc->parent_val->as_access_chain_unsafe();
                if (!ch->values.empty()) leaf = ch->values.back()->linked_node();
            } else {
                leaf = fc->parent_val->linked_node();
            }
        }
        if (leaf != nullptr && leaf->kind() == ASTNodeKind::VariantMember) {
            for (Value* arg : fc->values) mark_moved_value(arg);
        }
        return;
    }
    if (t->val_kind() != ValueKind::Identifier) return;
    auto* id = t->as_identifier_unsafe();
    if (id->linked && id->linked->kind() == ASTNodeKind::PatternMatchId) {
        // A pattern-bound payload is an alias into its source variant, so the
        // value being moved into a new local/field is already "in" the variant:
        // clear the *source's* drop flag, or the variant's destructor frees the
        // payload a second time after it has been moved out.
        clear_moved_ref(id);
        return;
    }
    PlaceId src = place_for_linked(id->linked);
    if (src == MIR_INVALID_ID) src = place_for_name(id->value);
    if (src != MIR_INVALID_ID) mark_moved(src);
}

bool MIRLowerer::is_pattern_bound_value(Value* value) {
    Value* t = value;
    for (int guard = 0; guard < 4 && t; ++guard) {
        if (t->val_kind() == ValueKind::AccessChain) {
            auto* c = t->as_access_chain_unsafe();
            if (c->values.size() == 1) { t = c->values[0]; continue; }
            return false;
        }
        if (t->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(t);
            if (u->getValue()) { t = u->getValue(); continue; }
            return false;
        }
        break;
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return false;
    auto* id = t->as_identifier_unsafe();
    return id->linked && id->linked->kind() == ASTNodeKind::PatternMatchId;
}

void MIRLowerer::mark_init_moved(Value* init_value) {
    Value* t = init_value;
    for (int guard = 0; guard < 4 && t; ++guard) {
        if (t->val_kind() == ValueKind::AccessChain) {
            auto* c = t->as_access_chain_unsafe();
            if (c->values.size() == 1) { t = c->values[0]; continue; }
            return;
        }
        if (t->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(t);
            if (u->getValue()) { t = u->getValue(); continue; }
            return;
        }
        break;
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return;
    BaseType* at = t->getType();
    BaseType* canon = at ? at->canonical() : nullptr;
    if (canon && canon->kind() == BaseTypeKind::Array) return;
    mark_moved_value(t);
}

void MIRLowerer::emit_drops() {
    // local/parameter scope destruction is reverse order of initialization
    // (mir-design.md §7.4); emit_drops_from already iterates innermost-first
    emit_drops_from(0);
}

void MIRLowerer::emit_storage_dead_from(size_t mark) {
    for (size_t i = scope_places_.size(); i-- > mark;) {
        if (builder_->current_block_terminated()) break;
        builder_->storage_dead(scope_places_[i]);
    }
}

void MIRLowerer::emit_drops_from(size_t mark) {
    for (size_t i = destructibles_.size(); i-- > mark;) {
        MIRDestructible& d = destructibles_[i];
        if (!d.fields.empty() && !d.raw_escaped) {
            // a field-wise destructible destroys only the initialized fields
            destroy_field_wise(d);
            continue;
        }
        const ValueId fv = builder_->load(d.flag, types_.bool_type());
        builder_->drop(d.place, d.dtor, fv);
    }
}




// A method of an `impl StaticInterface for T` uses the interface's erased self
// ABI (`void**`); see MIRDeclEmitter's identical helper.
static FunctionDeclaration* lower_static_iface_base_method(FunctionDeclaration* decl) {
    if (!decl) return nullptr;
    ASTNode* parent = decl->parent();
    if (!parent || parent->kind() != ASTNodeKind::ImplDecl) return nullptr;
    auto* impl = parent->as_impl_def_unsafe();
    if (!impl->interface_type) return nullptr;
    auto* iface = impl->interface_type->get_direct_linked_interface();
    if (!iface || !iface->is_static()) return nullptr;
    return iface->direct_child_function(decl->name_view());
}

namespace {

/** The declaration spells a lifetime on its return type (`&'a T` / `Foo<'a>`). */
bool declaration_has_return_lifetime(BaseType* type) {
    if (type == nullptr) return false;
    if (type->kind() == BaseTypeKind::Reference) {
        return !type->as_reference_type()->lifetime.empty();
    }
    if (type->kind() == BaseTypeKind::Generic) {
        for (chem::string_view lt : type->as_generic_type()->lifetime_args) {
            if (!lt.empty()) return true;
        }
    }
    return false;
}

} // namespace

bool MIRLowerer::lower_static_interface_stub(FunctionDeclaration* decl, MIRArena& arena,
                                             MIRFunction& func, std::string& error) {
    if (!decl) {
        error = "null static interface method";
        return false;
    }
    // A default method with a body is lowered as-is: it *is* the definition a
    // caller reaches when nothing implements the interface.
    if (decl->body.has_value()) {
        if (!lower_function(decl, arena, func, error)) return false;
        func.flags |= MF_WEAK_STUB;
        return true;
    }

    // Bodyless method: no implementation exists anywhere, so give it a stub.
    // The signature is `intern_function`'s — that is what every call site of a
    // not-yet-defined function already assumes — and the body is trivial.
    arena_ = &arena;
    current_func_ = decl;
    current_fn_is_comptime_ = decl->is_comptime();
    if (set_current_func_) set_current_func_(decl);
    var_places_.clear();
    name_places_.clear();
    destructibles_.clear();
    scope_places_.clear();
    stmt_temps_.clear();
    binding_init_ = false;
    temp_extension_operand_ = false;
    extension_anchor_ = MIR_INVALID_ID;

    func.symbol = intern_function(decl);
    // The body is created while its own module is being lowered, so this is where
    // the symbol's owning module is recorded (a *call* to a foreign function only
    // interns its symbol, it does not run this path).
    module_.attribute_symbol(func.symbol);
    lambda_scope_tag_ = sanitized_symbol_tag(func.symbol);
    // Region signatures are built from the declaration before any body
    // lowering, so MIRBorrowCheck (M4) never has to read the AST.
    func.region_signature = module_.symbol_region_signature(func.symbol);
    // A generic declaration is interned before its return type is linked, so a
    // cached signature can lack the return region. Rebuild from the linked
    // declaration when that happened (S4.6a aggregate returns).
    MIRRegionSignature current_sig;
    if (func.region_signature != MIR_INVALID_ID &&
        module_.region_signature_at(func.region_signature, current_sig) &&
        current_sig.return_region == MIR_INVALID_ID &&
        decl->returnType != nullptr) {
        if (declaration_has_return_lifetime(decl->returnType)) {
            const uint32_t fresh = intern_region_signature(decl);
            MIRRegionSignature fresh_sig;
            if (fresh != MIR_INVALID_ID &&
                module_.region_signature_at(fresh, fresh_sig) &&
                fresh_sig.return_region != MIR_INVALID_ID) {
                func.region_signature = fresh;
                module_.set_symbol_region_signature(func.symbol, fresh);
            }
        }
    }
    if (func.region_signature == MIR_INVALID_ID) {
        func.region_signature = intern_region_signature(decl);
        if (func.region_signature != MIR_INVALID_ID) {
            module_.set_symbol_region_signature(func.symbol, func.region_signature);
        }
    }
    if (func.region_signature != MIR_INVALID_ID) {
        MIRRegionSignature sig_copy;
        if (module_.region_signature_at(func.region_signature, sig_copy)) {
            func.region_var_count = sig_copy.lifetime_param_count;
        }
    }
    func.function_type = module_.symbols.get(func.symbol).type;

    MIRBuilder b(arena, module_, func);
    builder_ = &b;
    const BlockId entry = b.create_block();
    b.set_block(entry);
    func.entry_block = entry;

    const TypeId ret = func.function_type < module_.types.size()
                           ? module_.types.get(func.function_type).element
                           : MIR_INVALID_ID;
    if (ret == MIR_INVALID_ID || ret >= module_.types.size()) {
        b.unreachable();
    } else {
        const MIRTypeRecord& r = module_.types.get(ret);
        switch (r.kind) {
            case MIRTypeKind::Void:
                b.ret_void();
                break;
            case MIRTypeKind::Bool:
                b.ret(b.const_bool(ret, module_.constants.add_bool(ret, false)));
                break;
            case MIRTypeKind::Int:
                b.ret(b.const_int(ret, module_.constants.add_int(ret, 0)));
                break;
            case MIRTypeKind::Float:
                // an sret return is void above; a scalar gets a zero. The
                // emitter coerces the constant to the declared return type.
                if (r.size == 4) b.ret(b.const_float(ret, module_.constants.add_float(ret, 0.0f)));
                else if (r.size == 8) b.ret(b.const_double(ret, module_.constants.add_double(ret, 0.0)));
                else b.unreachable();
                break;
            case MIRTypeKind::Pointer:
            case MIRTypeKind::Reference:
            case MIRTypeKind::Function:
                b.ret(b.const_null(ret, module_.constants.add_null(ret)));
                break;
            default:
                // an aggregate passed back by pointer has no meaningful zero;
                // the C backend's stub is an empty body here as well
                b.unreachable();
                break;
        }
    }
    if (!b.ok()) {
        error = b.error() ? b.error() : "failed to build the stub body";
        return false;
    }
    func.flags |= MF_WEAK_STUB;
    return true;
}

static const MIROperand* no_panic_operand(const MIRFunction& fn,
                                           const MIRInstruction& inst,
                                           uint16_t index) {
    if (index >= inst.operand_count) return nullptr;
    return &fn.operands[inst.operand_offset + index];
}

/** The restricted effects proposal 0005 can prove over lowered MIR. */
enum class MIRRestrictedEffect : uint8_t { Panic = 0, Alloc, Unsafe, Blocking };

static bool forbids_effect(const FunctionDeclaration* decl, MIRRestrictedEffect effect) {
    switch (effect) {
        case MIRRestrictedEffect::Panic: return decl->attrs.forbids_panic;
        case MIRRestrictedEffect::Alloc: return decl->attrs.forbids_alloc;
        case MIRRestrictedEffect::Unsafe: return decl->attrs.forbids_unsafe;
        case MIRRestrictedEffect::Blocking: return decl->attrs.forbids_blocking;
    }
    return false;
}

static const char* effect_code(MIRRestrictedEffect effect) {
    switch (effect) {
        case MIRRestrictedEffect::Panic: return "SAFE-PANIC-001";
        case MIRRestrictedEffect::Alloc: return "SAFE-ALLOC-001";
        case MIRRestrictedEffect::Unsafe: return "SAFE-UNSAFE-004";
        case MIRRestrictedEffect::Blocking: return "SAFE-BLOCKING-001";
    }
    return "SAFE-EFFECT-001";
}

static const char* effect_spelling(MIRRestrictedEffect effect) {
    switch (effect) {
        case MIRRestrictedEffect::Panic: return "[no_panic]";
        case MIRRestrictedEffect::Alloc: return "[no_alloc]";
        case MIRRestrictedEffect::Unsafe: return "[no_unsafe]";
        case MIRRestrictedEffect::Blocking: return "[no_blocking]";
    }
    return "[no_effect]";
}

static bool symbol_is_free(const MIRSymbolRecord& rec, MIRRestrictedEffect effect) {
    switch (effect) {
        case MIRRestrictedEffect::Panic: return rec.panic_free;
        case MIRRestrictedEffect::Alloc: return rec.alloc_free;
        case MIRRestrictedEffect::Unsafe: return rec.unsafe_free;
        case MIRRestrictedEffect::Blocking: return rec.blocking_free;
    }
    return false;
}

/**
 * Direct unsafe constructs inside a body. The MIR type/system erases the
 * `unsafe` boundary (a raw dereference and a reference dereference lower to the
 * same ops), so `[no_unsafe]` has to look at the declaration body while it is
 * still available. Traps and explicit unsafe blocks are unsafe effects, not
 * panic effects (proposal 0005 decision 5).
 */
struct UnsafeUseScanner : RecursiveVisitor<UnsafeUseScanner> {
    bool found = false;

    void VisitUnsafeBlock(UnsafeBlock* block) {
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitUnsafeBlock(block);
    }
    void VisitInlineAsmStmt(InlineAsmStatement* stmt) {
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitInlineAsmStmt(stmt);
    }
    void VisitUnsafeValue(UnsafeValue* value) {
        // `unsafe(expr)` is an expression-level unsafe boundary.
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitUnsafeValue(value);
    }
    void VisitUnreachableStmt(UnreachableStmt* node) {
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitUnreachableStmt(node);
    }
    void VisitThrowStmt(ThrowStatement* node) {
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitThrowStmt(node);
    }
    void VisitDeleteStmt(DestructStmt* node) {
        // An explicit `delete`/destruct call is an ownership operation on a
        // raw pointer; `[no_unsafe]` treats it as unsafe.
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitDeleteStmt(node);
    }
    void VisitDeallocStmt(DeallocStmt* node) {
        found = true;
        RecursiveVisitor<UnsafeUseScanner>::VisitDeallocStmt(node);
    }
};

static bool body_uses_unsafe(FunctionDeclaration* decl) {
    if (decl == nullptr || !decl->body.has_value()) return false;
    UnsafeUseScanner scanner;
    scanner.visit_it(decl->body.value());
    return scanner.found;
}

/**
 * Reject a function that forbids an effect but whose lowered body can perform
 * it. Calls are accepted only when the callee carries the same explicit
 * restriction; indirect/dynamic calls, throws and direct traps have no provable
 * contract and are rejected. `[pure]` is the conjunction of the four effects.
 */
static bool check_function_effects(const MIRModule& module,
                                   const MIRFunction& fn,
                                   FunctionDeclaration* decl,
                                   std::string& error) {
    const bool checks_unsafe = decl->attrs.forbids_unsafe || decl->attrs.forbids_pure;
    if (checks_unsafe && body_uses_unsafe(decl)) {
        error = effect_code(MIRRestrictedEffect::Unsafe);
        error += ": function '";
        error.append(decl->name_view().data(), decl->name_view().size());
        error += "' is declared [no_unsafe] but its body uses an unsafe block, "
                 "inline assembly, a trap, a throw, or an explicit deallocation";
        return false;
    }

    auto reject_symbol = [&](const MIROperand* operand, const char* what,
                             MIRRestrictedEffect effect) -> bool {
        if (operand == nullptr || operand->kind() != MIROperandKind::Symbol) {
            return false;
        }
        const MIRSymbolRecord& rec = module.symbols.get(operand->id);
        if (symbol_is_free(rec, effect)) return false;
        const std::string_view callee = module.symbols.mangled_view(rec);
        error = effect_code(effect);
        error += ": function '";
        error.append(decl->name_view().data(), decl->name_view().size());
        error += "' ";
        error += what;
        error += " '";
        error.append(callee.data(), callee.size());
        error += "', whose effect set is not explicitly ";
        error += effect_spelling(effect);
        return true;
    };

    for (const MIRInstruction& inst : fn.instructions) {
        const MIROpcode op = inst.opcode();
        // Every effect is checked against every call-like instruction. A call
        // to an unannotated declaration fails closed for each restriction.
        for (MIRRestrictedEffect effect : {MIRRestrictedEffect::Panic, MIRRestrictedEffect::Alloc,
                                           MIRRestrictedEffect::Unsafe, MIRRestrictedEffect::Blocking}) {
            if (!forbids_effect(decl, effect)) continue;
            switch (op) {
                case MIROpcode::Call:
                    if (reject_symbol(no_panic_operand(fn, inst, 0), "calls", effect)) return false;
                    break;
                case MIROpcode::Init:
                case MIROpcode::Drop:
                case MIROpcode::Destroy:
                    if (reject_symbol(no_panic_operand(fn, inst, 1), "runs", effect)) return false;
                    break;
                case MIROpcode::CallIndirect:
                    error = effect_code(effect);
                    error += ": function '";
                    error.append(decl->name_view().data(), decl->name_view().size());
                    error += "' calls through a function pointer; the effect set cannot be proven";
                    return false;
                case MIROpcode::DynamicCall:
                    error = effect_code(effect);
                    error += ": function '";
                    error.append(decl->name_view().data(), decl->name_view().size());
                    error += "' uses dynamic dispatch; the effect set cannot be proven";
                    return false;
                case MIROpcode::AsyncAwait:
                    error = effect_code(effect);
                    error += ": function '";
                    error.append(decl->name_view().data(), decl->name_view().size());
                    error += "' awaits a coroutine; the effect set of the awaited future "
                             "cannot be proven under ";
                    error += effect_spelling(effect);
                    return false;
                case MIROpcode::Throw:
                    error = effect_code(effect);
                    error += ": function '";
                    error.append(decl->name_view().data(), decl->name_view().size());
                    error += "' can throw";
                    return false;
                default:
                    break;
            }
        }
        // A coroutine frame allocation is a direct heap allocation, and the
        // runtime allocator aborts/panics when it fails (see
        // `chemical_async_frame_alloc`). Both effects are therefore present on
        // every async ramp.
        if (op == MIROpcode::AsyncFrameAlloc &&
            (decl->attrs.forbids_alloc || decl->attrs.forbids_pure)) {
            error = effect_code(MIRRestrictedEffect::Alloc);
            error += ": function '";
            error.append(decl->name_view().data(), decl->name_view().size());
            error += "' allocates a coroutine frame but is declared [no_alloc]";
            return false;
        }
        if (op == MIROpcode::AsyncFrameAlloc &&
            (decl->attrs.forbids_panic || decl->attrs.forbids_pure)) {
            error = effect_code(MIRRestrictedEffect::Panic);
            error += ": function '";
            error.append(decl->name_view().data(), decl->name_view().size());
            error += "' allocates a coroutine frame whose allocation failure aborts "
                     "but is declared [no_panic]";
            return false;
        }
        if (op == MIROpcode::InlineAsm &&
            (decl->attrs.forbids_unsafe || decl->attrs.forbids_pure)) {
            error = effect_code(MIRRestrictedEffect::Unsafe);
            error += ": function '";
            error.append(decl->name_view().data(), decl->name_view().size());
            error += "' contains inline assembly but is declared [no_unsafe]";
            return false;
        }
        // Arbitrary inline assembly can allocate or issue a blocking syscall;
        // fail closed for those guarantees too (traps/assembly are classified
        // as unsafe rather than panic per proposal 0005 decision 5).
        if (op == MIROpcode::InlineAsm && !decl->attrs.forbids_pure &&
            (decl->attrs.forbids_alloc || decl->attrs.forbids_blocking)) {
            if (decl->attrs.forbids_alloc) {
                error = effect_code(MIRRestrictedEffect::Alloc);
                error += ": function '";
                error.append(decl->name_view().data(), decl->name_view().size());
                error += "' contains inline assembly whose allocation effect cannot be proven";
                return false;
            }
            error = effect_code(MIRRestrictedEffect::Blocking);
            error += ": function '";
            error.append(decl->name_view().data(), decl->name_view().size());
            error += "' contains inline assembly whose blocking effect cannot be proven";
            return false;
        }
    }
    return true;
}

/**
 * A1.13 opt-in capability fail-closed MIR guard. This catches indirect /
 * dynamic dispatch shapes the AST checker cannot prove (including
 * plugin-generated bodies). It is independent of the [no_*] effect attributes
 * and short-circuits immediately for modules that do not declare caps. A
 * capped module may only make indirect/dynamic calls when every capability is
 * granted.
 */
static bool check_capability_indirect_calls(const MIRModule& /*module*/,
                                            const MIRFunction& fn,
                                            FunctionDeclaration* decl,
                                            std::string& error) {
    if (decl == nullptr) return true;
    ModuleScope* scope = decl->get_mod_scope();
    LabModule* mod = scope != nullptr ? scope->container : nullptr;
    if (mod == nullptr || !mod->capabilities_declared) return true;
    if ((mod->capabilities & kAllCapabilities) == kAllCapabilities) return true;
    for (const MIRInstruction& inst : fn.instructions) {
        const MIROpcode op = inst.opcode();
        if (op != MIROpcode::CallIndirect && op != MIROpcode::DynamicCall) continue;
        error = "SAFE-CAP-007: module '";
        error += mod->format(':');
        error += "' ";
        error += op == MIROpcode::CallIndirect
                ? "calls through a function pointer"
                : "uses dynamic dispatch";
        error += "; capability set cannot be proven; avoid indirect calls, or add all "
                 "capabilities 'fs, net, env, process, unsafe, ffi' to caps { ... } in chemical.mod";
        return false;
    }
    return true;
}

/**
 * A call instruction whose callee never returns normally. Callee symbols carry
 * `[noreturn]` / `@no_return`, so a `[noreturn]` body may end with `panic(...)`
 * (which lowers to a call to `raw_panic`/`__chc_panic`) without the lowerer
 * having to rewrite control flow.
 */
static bool call_instruction_never_returns(const MIRModule& module,
                                           const MIRFunction& fn,
                                           const MIRInstruction& inst) {
    if (inst.opcode() != MIROpcode::Call || inst.operand_count == 0) return false;
    const MIROperand& callee = fn.operands[inst.operand_offset];
    if (callee.kind() != MIROperandKind::Symbol) return false;
    if (callee.id >= module.symbols.size()) return false;
    return module.symbols.get(callee.id).noreturn;
}

/**
 * The value of a compile-time-constant branch condition, if the operand is one.
 * A literal condition lowers to a `ConstBool`/`ConstInt` instruction whose
 * result carries `VF_CONSTANT`; a directly materialized constant operand is
 * accepted too. Folding those edges is what makes `while(true)`/`loop` with no
 * exit reachable and lets an appended fallthrough return stay dead.
 */
static bool constant_condition_value(const MIRModule& module, const MIRFunction& fn,
                                     const MIROperand* operand, bool& value) {
    if (operand == nullptr) return false;
    ConstantId cid = MIR_INVALID_ID;
    if (operand->kind() == MIROperandKind::Constant) {
        cid = operand->id;
    } else if (operand->kind() == MIROperandKind::Value && operand->id < fn.values.size()) {
        const MIRValueDef& def = fn.values[operand->id];
        if ((def.flags & VF_CONSTANT) == 0) return false;
        if (def.def_inst >= fn.instructions.size()) return false;
        const MIRInstruction& def_inst = fn.instructions[def.def_inst];
        if (def_inst.opcode() != MIROpcode::ConstBool &&
            def_inst.opcode() != MIROpcode::ConstInt) return false;
        if (def_inst.operand_count == 0) return false;
        cid = fn.operands[def_inst.operand_offset].id;
    } else {
        return false;
    }
    if (cid >= module.constants.size()) return false;
    const MIRConstant& c = module.constants.get(cid);
    if (c.kind != MIRConstantKind::Bool && c.kind != MIRConstantKind::Int) return false;
    value = c.bits != 0;
    return true;
}

/**
 * Whether a `[noreturn]` body can reach a normal `return` (explicit or the
 * implicit fallthrough the lowering appends). Reachability is over the lowered
 * CFG; a noreturn call makes the rest of its block unreachable, which also
 * makes a `return` that follows it dead. Noreturn calls are only known through
 * direct `Call` symbols — an indirect call is not assumed to diverge. A
 * constant branch condition folds to its taken edge, so an exit block guarded
 * by `while(true)` is not considered reachable.
 */
static bool function_can_return_normally(const MIRModule& module,
                                         const MIRFunction& fn) {
    const uint32_t nblocks = static_cast<uint32_t>(fn.blocks.size());
    if (nblocks == 0) return true;
    std::vector<uint8_t> visited(nblocks, 0);
    std::vector<BlockId> work;
    work.push_back(fn.entry_block);
    auto push_block = [&](const MIROperand* operand) {
        if (operand != nullptr && operand->kind() == MIROperandKind::Block &&
            operand->id < nblocks) {
            work.push_back(operand->id);
        }
    };
    while (!work.empty()) {
        const BlockId bid = work.back();
        work.pop_back();
        if (bid >= nblocks || visited[bid]) continue;
        visited[bid] = 1;
        const MIRBlock& block = fn.blocks[bid];
        if (block.inst_start == MIR_INVALID_ID) continue;
        bool diverges = false;
        for (uint32_t i = 0; i < block.inst_count; ++i) {
            const uint32_t idx = block.inst_start + i;
            if (idx < fn.instructions.size() &&
                call_instruction_never_returns(module, fn, fn.instructions[idx])) {
                diverges = true;
                break;
            }
        }
        if (diverges) continue;
        const uint32_t term_idx = block.inst_start + block.inst_count;
        if (term_idx >= fn.instructions.size()) continue;
        const MIRInstruction& term = fn.instructions[term_idx];
        switch (term.opcode()) {
            case MIROpcode::Return:
                return true;
            case MIROpcode::Br:
                push_block(no_panic_operand(fn, term, 0));
                break;
            case MIROpcode::CondBr: {
                bool cond = false;
                if (constant_condition_value(module, fn, no_panic_operand(fn, term, 0), cond)) {
                    push_block(no_panic_operand(fn, term, cond ? 1 : 2));
                } else {
                    push_block(no_panic_operand(fn, term, 1));
                    push_block(no_panic_operand(fn, term, 2));
                }
                break;
            }
            case MIROpcode::Switch:
                push_block(no_panic_operand(fn, term, 1));
                for (uint32_t i = 2; i + 1 < term.operand_count; i += 2) {
                    push_block(no_panic_operand(fn, term, i + 1));
                }
                break;
            case MIROpcode::Throw:
                push_block(no_panic_operand(fn, term, 1));
                break;
            default:
                break;
        }
    }
    return false;
}

/**
 * The enclosing function's linker name reduced to C-identifier characters. Lambda
 * helpers are named from it: a backend may emit every module into one translation
 * unit, where a bare `__chemda_<n>` (one counter per module) is a redefinition.
 */
std::string MIRLowerer::sanitized_symbol_tag(SymbolId sym) {
    if (sym == MIR_INVALID_ID) return "top";
    const std::string_view name = module_.symbols.mangled_view(module_.symbols.get(sym));
    std::string out;
    out.reserve(name.size());
    for (char c : name) {
        const bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                        (c >= '0' && c <= '9') || c == '_';
        out.push_back(ok ? c : '_');
    }
    if (out.empty()) return "top";
    // Long mangled names are legal in C but noisy; a stable hash keeps it readable.
    if (out.size() > 48) {
        std::size_t h = 1469598103934665603ull;
        for (char c : out) { h ^= static_cast<unsigned char>(c); h *= 1099511628211ull; }
        out.resize(40);
        out += "_" + std::to_string(h & 0xffffffffull);
    }
    return out;
}

bool MIRLowerer::lower_function(FunctionDeclaration* decl, MIRArena& arena,
                                MIRFunction& func, std::string& error) {
    MIR_OP(functions);
    // Generated helper names are scoped to this function's symbol tag; start
    // their counters here so parallel lowering order cannot change them.
    lambda_name_seq_ = 0;
    capturing_lambda_name_seq_ = 0;
    async_lambda_name_seq_ = 0;
    named_fn_name_seq_ = 0;
    forin_name_seq_ = 0;
#ifdef MIR_OPS_COUNTERS
    struct LowerTimer {
        std::chrono::steady_clock::time_point t0 = std::chrono::steady_clock::now();
        ~LowerTimer() {
            g_hot_ops.lower_ns += static_cast<unsigned long long>(
                std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count());
        }
    } lower_timer;
#endif
    // `@overflow(wrap)` / `@overflow(trap)` override the compilation
    // profile for this function's own body only. Save/restore so it cannot
    // leak into a later function; lambdas lowered inside this body inherit it.
    const uint8_t prev_overflow_policy = overflow_policy_override_;
    overflow_policy_override_ = decl ? decl->attrs.overflow_policy : 0;
    struct OverflowPolicyRestore {
        uint8_t& slot;
        uint8_t prev;
        ~OverflowPolicyRestore() { slot = prev; }
    } overflow_policy_restore{overflow_policy_override_, prev_overflow_policy};
    // `@checkfree` opts this function (and its lexically lowered lambdas/async
    // bodies) into the check-elision pass; ordinary functions keep the zero
    // analysis overhead unless reports/forced elision are enabled.
    const bool prev_checkfree_active = checkfree_elision_active_;
    checkfree_elision_active_ = decl != nullptr && decl->attrs.checkfree;
    struct CheckfreeRestore {
        bool& slot;
        bool prev;
        ~CheckfreeRestore() { slot = prev; }
    } checkfree_restore{checkfree_elision_active_, prev_checkfree_active};
    // `@checkfree` is a safe-only proof contract: reject unsafe declarations
    // and any body containing an explicit unsafe boundary/operation before
    // lowering/elision (same scanner as the [no_unsafe] effect rule).
    if (decl != nullptr && decl->attrs.checkfree) {
        if (decl->is_unsafe()) {
            error = "SAFE-CHECKFREE-002: @checkfree cannot be applied to an unsafe function";
            return false;
        }
        if (body_uses_unsafe(decl)) {
            error = "SAFE-CHECKFREE-002: @checkfree function contains an unsafe block, "
                    "expression, or operation";
            return false;
        }
    }
    if (decl->is_async()) {
        if (decl->attrs.noreturn) {
            error = "SAFE-NORETURN-001: [noreturn] is not supported on async functions "
                    "(an async function returns a FutureHandle)";
            return false;
        }
        // An async function lowers to a ramp plus generated poll/drop bodies.
        // The ramp always allocates a coroutine frame, whose OOM path aborts,
        // and the generated drop frees that frame through the runtime/FFI.
        // Awaits dispatch through the erasing FutureHandle/poll protocol, which
        // has no effect bits. Until the coroutine-specific effect model and a
        // fallible frame-allocation contract exist, keep annotations rejected
        // (fail-closed) with the diagnostic for the requested effect rather
        // than a single generic error. The MIR checks below still classify
        // AsyncFrameAlloc/AsyncAwait if this gate is lifted.
        const bool restricted = decl->attrs.forbids_panic || decl->attrs.forbids_alloc ||
                                decl->attrs.forbids_unsafe || decl->attrs.forbids_blocking ||
                                decl->attrs.forbids_pure;
        if (restricted) {
            auto append_name = [&](std::string& msg) {
                msg += "function '";
                msg.append(decl->name_view().data(), decl->name_view().size());
                msg += "' ";
            };
            if (decl->attrs.forbids_panic || decl->attrs.forbids_pure) {
                error = effect_code(MIRRestrictedEffect::Panic);
                error += ": ";
                append_name(error);
                error += "is declared [no_panic], but its coroutine frame allocation "
                         "aborts on failure; async effect propagation is not supported yet";
                return false;
            }
            if (decl->attrs.forbids_alloc) {
                error = effect_code(MIRRestrictedEffect::Alloc);
                error += ": ";
                append_name(error);
                error += "is declared [no_alloc], but it allocates a coroutine frame";
                return false;
            }
            if (decl->attrs.forbids_unsafe) {
                error = effect_code(MIRRestrictedEffect::Unsafe);
                error += ": ";
                append_name(error);
                error += "is declared [no_unsafe], but coroutine lowering uses runtime "
                         "frame deallocation; async effect propagation is not supported yet";
                return false;
            }
            error = effect_code(MIRRestrictedEffect::Blocking);
            error += ": ";
            append_name(error);
            error += "is declared [no_blocking], but async effect propagation on the "
                     "generated poll/drop protocol is not supported yet";
            return false;
        }
        lambda_scope_tag_ = sanitized_symbol_tag(intern_function(decl));
        const bool ok = lower_async_function(decl, arena, func, error);
        if (ok) finalize_async_checks(func);
        return ok;
    }
    // Cache the "constructor writes the whole result" proof now, while this
    // function's body (which this module owns) is still alive, so a dependent
    // module can consume it without reading a freed body (see
    // construction_writes_whole_value).
    prime_constructor_fact(decl);
    arena_ = &arena;
    current_func_ = decl;
    current_fn_is_comptime_ = decl->is_comptime();
    if (set_current_func_) set_current_func_(decl);
    var_places_.clear();
    name_places_.clear();
    aggregate_param_ptrs_.clear();
    destructibles_.clear();
    scope_places_.clear();
    stmt_temps_.clear();
    binding_init_ = false;
    temp_extension_operand_ = false;
    extension_anchor_ = MIR_INVALID_ID;
    // func_symbols_ persists across functions in a module so callees keep stable ids

    func.symbol = intern_function(decl);
    module_.attribute_symbol(func.symbol);
    lambda_scope_tag_ = sanitized_symbol_tag(func.symbol);
    if (source_loc_provider_ && decl) {
        const uint64_t enc = decl->encoded_location().encoded;
        if (enc != 0 && source_loc_provider_(enc, func.decl_loc)) {
            func.has_decl_loc = true;
        }
    }
    // Region signatures are built from the declaration before any body
    // lowering, so MIRBorrowCheck (M4) never has to read the AST.
    func.region_signature = module_.symbol_region_signature(func.symbol);
    // A generic declaration is interned before its return type is linked, so a
    // cached signature can lack the return region. Rebuild from the linked
    // declaration when that happened (S4.6a aggregate returns).
    MIRRegionSignature current_sig;
    if (func.region_signature != MIR_INVALID_ID &&
        module_.region_signature_at(func.region_signature, current_sig) &&
        current_sig.return_region == MIR_INVALID_ID &&
        decl->returnType != nullptr) {
        if (declaration_has_return_lifetime(decl->returnType)) {
            const uint32_t fresh = intern_region_signature(decl);
            MIRRegionSignature fresh_sig;
            if (fresh != MIR_INVALID_ID &&
                module_.region_signature_at(fresh, fresh_sig) &&
                fresh_sig.return_region != MIR_INVALID_ID) {
                func.region_signature = fresh;
                module_.set_symbol_region_signature(func.symbol, fresh);
            }
        }
    }
    if (func.region_signature == MIR_INVALID_ID) {
        func.region_signature = intern_region_signature(decl);
        if (func.region_signature != MIR_INVALID_ID) {
            module_.set_symbol_region_signature(func.symbol, func.region_signature);
        }
    }
    if (func.region_signature != MIR_INVALID_ID) {
        MIRRegionSignature sig_copy;
        if (module_.region_signature_at(func.region_signature, sig_copy)) {
            func.region_var_count = sig_copy.lifetime_param_count;
        }
    }
    const TypeId ret = decl->returnType ? types_.map(decl->returnType) : types_.void_type();
    sret_ = abi::needs_sret(module_, ret);
    sret_ret_type_ = ret;
    return_type_ = decl->returnType;
    FunctionParam* self_param = decl->has_self_param() ? decl->get_self_param() : nullptr;
    current_self_param_ = self_param;
    // a static interface impl method uses the interface's erased `void**` self ABI
    FunctionDeclaration* static_base = lower_static_iface_base_method(decl);
    FunctionParam* static_base_self = static_base ? static_base->get_self_param() : nullptr;
    destructor_def_ = decl->is_delete_fn() && decl->parent()
                          ? decl->parent()->as_extendable_member_container()
                          : nullptr;
    bool self_in_params = false;
    for (FunctionParam* p : decl->params) {
        if (p == self_param) { self_in_params = true; break; }
    }
    if (self_in_params) self_param = nullptr; // already bound by the params loop
    {
        MIRScratch<TypeId> _ptypes(*this);
        std::vector<TypeId>& ptypes = _ptypes.v;
        if (sret_) {
            sret_ptr_type_ = types_.pointer_type(ret, true);
            ptypes.push_back(sret_ptr_type_);
        }
        if (self_param) {
            FunctionDeclaration* base = lower_static_iface_base_method(decl);
            FunctionParam* base_self = base ? base->get_self_param() : nullptr;
            TypeId pt;
            if (base_self && base_self->type) {
                pt = types_.map(base_self->type);
            } else {
                pt = self_param->type ? types_.map(self_param->type) : types_.opaque_type();
                if (pt != MIR_INVALID_ID && module_.types.get(pt).kind == MIRTypeKind::Array) {
                    pt = types_.pointer_type(module_.types.get(pt).element, true);
                } else if (abi::is_aggregate(module_, pt)) {
                    pt = types_.pointer_type(pt, true);
                }
            }
            ptypes.push_back(pt);
        }
        for (FunctionParam* p : decl->params) {
            if (p == current_self_param_ && static_base_self && static_base_self->type) {
                ptypes.push_back(types_.map(static_base_self->type));
                continue;
            }
            TypeId pt = p && p->type ? types_.map(p->type) : types_.opaque_type();
            if (pt != MIR_INVALID_ID && module_.types.get(pt).kind == MIRTypeKind::Array) {
            pt = types_.pointer_type(module_.types.get(pt).element, true);
        } else if (abi::is_aggregate(module_, pt)) {
            pt = types_.pointer_type(pt, true);
        }
            ptypes.push_back(pt);
        }
        // a variadic function's last parameter is the tail marker, spelled `...`
        if (decl->isVariadic() && !decl->params.empty()) {
            ptypes.pop_back();
        }
        const TypeId ftype = types_.function_signature(sret_ ? types_.void_type() : ret, ptypes,
                                                      decl->isVariadic());
        module_.symbols.set_type(func.symbol, ftype);
        func.function_type = ftype;
    }

    MIRBuilder b(arena, module_, func);
    builder_ = &b;

    // attach the declaration's source location (a DISubprogram and the default
    // debug location for prologue instructions; statements refine it)
    {
        MIRSourceLoc dloc;
        const uint64_t enc = decl->encoded_location().encoded;
        if (source_loc_provider_ && enc != 0 && source_loc_provider_(enc, dloc)) {
            b.set_function_source(dloc);
            b.set_source(b.add_source(dloc));
        }
    }

    const BlockId entry = b.create_block();
    b.set_block(entry);
    func.entry_block = entry;

    if (sret_) {
        sret_ptr_ = b.param(sret_ptr_type_);
        func.sret_pointer = sret_ptr_;
    }

    if (self_param) {
        TypeId pt = self_param->type ? types_.map(self_param->type) : types_.opaque_type();
        if (pt != MIR_INVALID_ID && module_.types.get(pt).kind == MIRTypeKind::Array) {
            pt = types_.pointer_type(module_.types.get(pt).element, true);
        } else if (abi::is_aggregate(module_, pt)) {
            pt = types_.pointer_type(pt, true);
        }
        ValueId pv = b.param(pt);
        PlaceId place = b.alloc_place(pt, MIRStorageClass::Parameter);
        b.store(place, pv);
        bind(self_param, place);
        bind_name(self_param->name, place);
    }

    // parameters: materialize an SSA param value, spill to a place, bind it
    const size_t bind_param_count = (decl->isVariadic() && !decl->params.empty())
        ? decl->params.size() - 1 : decl->params.size();
    // C argument ordinal of the next Param instruction (sret/self are emitted
    // before the declared parameters).
    uint32_t param_c_index = 0;
    if (sret_) ++param_c_index;
    if (self_param) ++param_c_index;
    for (size_t pi = 0; pi < bind_param_count; ++pi) {
        const uint32_t this_c_index = param_c_index++;
        FunctionParam* p = decl->params[pi];
        const TypeId declared = p && p->type ? types_.map(p->type) : types_.opaque_type();
        const bool is_array = declared != MIR_INVALID_ID &&
                              module_.types.get(declared).kind == MIRTypeKind::Array;
        const bool is_aggregate = declared != MIR_INVALID_ID && !is_array &&
                                  !(module_.types.get(declared).flags & TF_TYPEDEF) &&
                                  abi::is_aggregate(module_, declared);
        TypeId pt = declared;
        if (is_array) {
            pt = types_.pointer_type(module_.types.get(declared).element, true);
        } else if (is_aggregate) {
            pt = types_.pointer_type(declared, true);
        }
        // the self param of a static interface impl method is `void**` on the
        // ABI; cast it to the real receiver type before binding
        const bool static_self = p == current_self_param_ && static_base_self &&
                                 static_base_self->type;
        const TypeId abi_pt = static_self ? types_.map(static_base_self->type) : pt;
        ValueId pv = b.param(abi_pt);
        if (static_self && abi_pt != pt) pv = b.cast(pv, pt);
        PlaceId place;
        if (is_aggregate) {
            // A1.11: a non-Copy aggregate parameter is moved into the callee;
            // use the ABI argument pointer as the parameter's storage instead
            // of copying the whole value into a local spill. Copyable
            // aggregates and async/frame functions keep the conservative copy.
            const bool alias_param =
                construct_in_dest_enabled() && !async_ && !decl->is_extern() &&
                !mir_needs_c_abi(decl) && declared != MIR_INVALID_ID &&
                declared < module_.types.size() &&
                !mir_type_is_copy(module_.types, declared) &&
                (p == nullptr || !p->type || p->type->kind() != BaseTypeKind::Array);
            if (alias_param) {
                place = b.alloc_alias_place(declared, this_c_index, pv);
            } else {
                // the aggregate is passed by a hidden pointer; materialize a
                // by-value copy so the body sees the value, not the pointer
                place = b.alloc_place(declared, MIRStorageClass::Parameter);
                ValueId val = b.load_indirect(pv, declared);
                b.store(place, val);
            }
            // remember the argument pointer for escaping addresses (`dyn<T>(p)`)
            aggregate_param_ptrs_[p] = pv;
        } else {
            place = b.alloc_place(pt, MIRStorageClass::Parameter);
            b.store(place, pv);
        }
        if (place == MIR_INVALID_ID) {
            error = "failed to allocate parameter place";
            builder_ = nullptr;
            return false;
        }
        builder_->function().places[place].param_index =
            static_cast<uint32_t>(pi);
        bind(p, place);
        bind_name(p->name, place);
        // by-value struct params own their value and are destroyed at exit
        if (p->type) {
            const TypeId ptt = types_.map(p->type);
            const MIRTypeRecord& prr = module_.types.get(ptt);
            if (!(prr.flags & TF_TYPEDEF) && abi::is_aggregate(module_, ptt)) {
                register_destructible(place, p->type);
            }
        }
    }

    if (decl->is_generated_fn() && decl->is_constructor_fn()) {
        // a generated constructor must default-initialize the fields (and
        // inherited bases); the body itself is empty. Its receiver is the sret
        // `this` pointer (`struct T* this`) or the self parameter.
        ExtendableMembersContainerNode* cdef =
            decl->parent() ? decl->parent()->as_extendable_member_container() : nullptr;
        ValueId recv = MIR_NULL;
        bool have_recv = false;
        if (sret_) {
            recv = sret_ptr_;
            have_recv = true;
        } else if (self_param) {
            PlaceId selfp = place_for_linked(self_param);
            if (selfp == MIR_INVALID_ID) selfp = place_for_name(self_param->name);
            if (selfp != MIR_INVALID_ID) {
                const TypeId st = b.function().places[selfp].type;
                const MIRTypeRecord& sr = module_.types.get(st);
                recv = (sr.kind == MIRTypeKind::Pointer || sr.kind == MIRTypeKind::Reference)
                           ? b.load(selfp, st)
                           : b.address_of(selfp, types_.pointer_type(st, true));
                have_recv = true;
            }
        }
        if (cdef && have_recv) {
            if (!apply_struct_defaults_ptr(recv, cdef, error)) {
                builder_ = nullptr;
                return false;
            }
        }
    }

    if (decl->body.has_value()) {
        for (ASTNode* node : decl->body->nodes) {
            const size_t smark = stmt_temps_.size();
            if (!lower_stmt(node, error)) {
                builder_ = nullptr;
                return false;
            }
            if (!b.current_block_terminated()) flush_stmt_temps(smark);
            else stmt_temps_.resize(smark);
        }
    }

    if (!b.current_block_terminated()) {
        if (destructor_def_) emit_destructor_members(error);
        emit_drops();
        b.ret_void();
    }

    builder_ = nullptr;
    if (!b.ok()) {
        error = b.error() ? b.error() : "MIR builder failure";
        return false;
    }
    if (decl->attrs.noreturn && function_can_return_normally(module_, func)) {
        error = "SAFE-NORETURN-001: [noreturn] function '";
        error.append(decl->name_view().data(), decl->name_view().size());
        error += "' can return normally; remove the return or end every path with "
                 "a diverging call (panic/unreachable or another [noreturn] function)";
        return false;
    }
    if (!check_capability_indirect_calls(module_, func, decl, error)) {
        return false;
    }
    if ((decl->attrs.forbids_panic || decl->attrs.forbids_alloc ||
         decl->attrs.forbids_unsafe || decl->attrs.forbids_blocking ||
         decl->attrs.forbids_pure) &&
        !check_function_effects(module_, func, decl, error)) {
        return false;
    }
    finalize_function_checks(func);
    return true;
}

void MIRLowerer::finalize_function_checks(MIRFunction& fn) {
    MIRCheckElisionOptions options;
    options.enabled = !check_elision_forbidden_ &&
                      (check_elision_enabled_ || checkfree_elision_active_);
    options.collect_reports = collect_check_reports_;
    (void) elide_function_checks(module_, fn, options);
}

void MIRLowerer::finalize_async_checks(MIRFunction& ramp) {
    finalize_function_checks(ramp);
    finalize_function_checks(async_poll_);
    finalize_function_checks(async_drop_);
}

} // namespace mir
