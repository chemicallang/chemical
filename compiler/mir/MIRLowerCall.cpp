// Copyright (c) Chemical Language Foundation 2025.
//
// MIR lowering: calls, methods, patterns and symbol interning.
// Split out of MIRLowerer.cpp (action D4, mir-migration-evaluation.md).
// AST-aware: this is the front-end lowering boundary, never a backend.

#include "MIRLowererHelpers.h"
#include "MIRPrototype.h"
#include <functional>
#include "compiler/safety/Variance.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericTypeParameter.h"

namespace mir {

chem::string_view MIRLowerer::member_name_view(Value* v) {
    Value* t = v;
    if (t && t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() == 1) t = c->values[0];
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return chem::string_view();
    // the bytes are owned by the AST (which outlives the lowering call)
    return t->as_identifier_unsafe()->value;
}

bool MIRLowerer::member_name(Value* v, std::string& out, std::string& error) {
    const chem::string_view name = member_name_view(v);
    if (name.empty()) {
        error = "member is not an identifier";
        return false;
    }
    out.assign(name.data(), name.size());
    return true;
}

bool MIRLowerer::member_field_path(Value* base, Value* member, std::string& out,
                                   std::string& error) {
    Value* m = member;
    if (m && m->val_kind() == ValueKind::AccessChain) {
        auto* c = m->as_access_chain_unsafe();
        if (c->values.size() == 1) m = c->values[0];
    }
    ASTNode* mnode = m ? m->linked_node() : nullptr;
    BaseType* bt = base ? base->getType() : nullptr;
    // unwrap a pointer/reference base (`&self` / `self` by pointer) so the
    // container node is reachable for inherited-field resolution
    if (bt) {
        BaseType* bc = bt->canonical();
        if (bc && bc->kind() == BaseTypeKind::Pointer) {
            bt = bc->as_pointer_type_unsafe()->type;
        } else if (bc && bc->kind() == BaseTypeKind::Reference) {
            bt = bc->as_reference_type_unsafe()->type;
        }
    }
    ASTNode* cn = bt ? bt->get_direct_linked_canonical_node() : nullptr;
    if (mnode && cn) {
        // `inherited_field_path` only writes `out` on success, so a direct write
        // avoids the intermediate string + copy this used to build per access.
        if (inherited_field_path(cn, mnode, out)) {
            return true;
        }
    }
    // no intermediate string: the view is copied straight into `out`
    const chem::string_view mname = member_name_view(member);
    if (mname.empty()) {
        error = "member is not an identifier";
        return false;
    }
    out.assign(mname.data(), mname.size());
    return true;
}

FunctionParam* MIRLowerer::aggregate_param_operand(Value* v) {
    if (aggregate_param_ptrs_.empty()) return nullptr;
    Value* t = v;
    if (t && t->val_kind() == ValueKind::AccessChain) {
        auto* c = t->as_access_chain_unsafe();
        if (c->values.size() != 1) return nullptr;
        t = c->values[0];
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return nullptr;
    ASTNode* linked = t->linked_node();
    if (!linked || linked->kind() != ASTNodeKind::FunctionParam) return nullptr;
    auto* fp = linked->as_func_param_unsafe();
    auto it = aggregate_param_ptrs_.find(fp);
    return it == aggregate_param_ptrs_.end() ? nullptr : fp;
}

bool MIRLowerer::lower_call_args(const std::vector<Value*>& values,
                                 std::vector<MIROperand>& args, std::string& error) {
    return lower_call_args_for(nullptr, false, values, args, error);
}

bool MIRLowerer::lower_call_args_for(FunctionDeclaration* fd, bool self_included,
                                     const std::vector<Value*>& values,
                                     std::vector<MIROperand>& args, std::string& error,
                                     const FunctionType* ast_fn) {
    const size_t offset = self_included ? 1 : 0;
    for (size_t i = 0; i < values.size(); ++i) {
        BaseType* param_type = nullptr;
        if (fd && i + offset < fd->params.size()) {
            param_type = fd->params[i + offset]->type;
        } else if (!fd && ast_fn && i + offset < ast_fn->params.size()) {
            FunctionParam* ap = ast_fn->params[i + offset];
            param_type = ap ? ap->type : nullptr;
        }
        MIRExprResult r;
        {
            // A temporary passed as a call argument is not lifetime-extended;
            // it lives only until the call returns (Rust TLE rule).
            const bool saved_binding = binding_init_;
            const bool saved_extension = temp_extension_operand_;
            binding_init_ = false;
            temp_extension_operand_ = false;
            r = lower_arg_converted(values[i], param_type, error);
            binding_init_ = saved_binding;
            temp_extension_operand_ = saved_extension;
        }
        if (!r.ok()) return false;
        // C varargs default-promote scalars, but a Chemical aggregate has no
        // defined C vararg shape here. Passing the internal aggregate pointer
        // would hand the callee a pointer where its ABI expects a by-value
        // struct, so reject the call instead of emitting a guessed layout.
        if (fd && fd->is_extern() && fd->isVariadic() && !fd->params.empty() &&
            i + offset >= fd->params.size() - 1) {
            // The lowered operand keeps the original aggregate type even when
            // the source was converted through the erased `any` tail. A pointer
            // or reference argument has pointer type here and remains valid for
            // C varargs; an array decays through `push_call_arg`.
            bool aggregate_arg = false;
            if (r.type != MIR_INVALID_ID && r.type < module_.types.size()) {
                const MIRTypeKind rk = module_.types.get(r.type).kind;
                aggregate_arg = rk == MIRTypeKind::Struct ||
                                rk == MIRTypeKind::Union ||
                                rk == MIRTypeKind::Variant;
            }
            if (aggregate_arg) {
                error = "SAFE-FFI-004: by-value aggregate passed through a "
                        "variadic @extern call is not supported; pass a pointer "
                        "or a scalar instead";
                return false;
            }
        }
        {
            // A by-value argument that is a pattern-bound payload is moved out
            // of its source variant, so the variant's destructor must skip it.
            // (Aggregate payloads lower to an Address, which the field-move
            // check below does not cover.)
            const bool by_value_arg =
                !(param_type && (param_type->kind() == BaseTypeKind::Reference ||
                                 param_type->kind() == BaseTypeKind::Pointer));
            if (by_value_arg && values[i]) {
                Value* a0 = values[i];
                if (a0->val_kind() == ValueKind::AccessChain) {
                    auto* c = a0->as_access_chain_unsafe();
                    if (c->values.size() == 1) a0 = c->values[0];
                }
                if (a0->val_kind() == ValueKind::Identifier) {
                    auto* aid = a0->as_identifier_unsafe();
                    if (aid->linked &&
                        aid->linked->kind() == ASTNodeKind::PatternMatchId) {
                        clear_moved_ref(a0);
                    }
                }
            }
        }
        {
            // A by-value field/aggregate argument is moved into the callee.
            BaseType* at = values[i] ? values[i]->getType() : nullptr;
            BaseType* ac = at ? at->canonical() : nullptr;
            const bool by_value_arg =
                !(param_type && (param_type->kind() == BaseTypeKind::Reference ||
                                 param_type->kind() == BaseTypeKind::Pointer));
            const bool array_arg = ac && ac->kind() == BaseTypeKind::Array;
            if (by_value_arg && !array_arg && r.kind == MIRExprKind::Address &&
                !mark_field_moved(values[i], r, error)) {
                return false;
            }
        }
        // a non-pointer value passed to a reference parameter must be
        // materialized in a temporary whose address is passed
        if (param_type && param_type->kind() == BaseTypeKind::Reference &&
            r.kind == MIRExprKind::Value && r.type != MIR_INVALID_ID &&
            r.type < module_.types.size()) {
            const MIRTypeKind rk = module_.types.get(r.type).kind;
            if (rk != MIRTypeKind::Pointer && rk != MIRTypeKind::Reference) {
                BaseType* inner = param_type->as_reference_type()->type;
                const TypeId it = types_.map(inner);
                const PlaceId tmp = builder_->alloc_place(it, MIRStorageClass::Temporary);
                builder_->store(tmp, r.id);
                const TypeId ptrt = types_.pointer_type(it, true);
                r = MIRExprResult::value(builder_->address_of(tmp, ptrt), ptrt);
            }
        }
        // track destructible temporaries passed by value (destroyed after the call)
        if (r.kind == MIRExprKind::Place && values[i]) {
            Value* v0 = values[i];
            if (v0->val_kind() == ValueKind::AccessChain) {
                auto* c = v0->as_access_chain_unsafe();
                if (c->values.size() == 1) v0 = c->values[0];
            }
            const ValueKind vk = v0->val_kind();
            const bool by_value =
                !(param_type && (param_type->kind() == BaseTypeKind::Reference ||
                                 param_type->kind() == BaseTypeKind::Pointer));
            const bool known_param = param_type != nullptr;
            if (vk == ValueKind::StructValue || vk == ValueKind::FunctionCall) {
                BaseType* at = v0->getType();
                // when the parameter type is unknown (an indirect/function-pointer
                // call) conservatively treat a temporary as caller-owned
                if (at && (!by_value || !known_param)) {
                    call_temps_.emplace_back(static_cast<PlaceId>(r.id), at);
                }
            } else if (vk == ValueKind::Identifier && by_value) {
                // a local passed by value is moved out; an array decays to a
                // pointer and stays owned by the caller
                BaseType* at = v0->getType();
                BaseType* canon = at ? at->canonical() : nullptr;
                if (!(canon && canon->kind() == BaseTypeKind::Array)) {
                    const PlaceId pid = static_cast<PlaceId>(r.id);
                    const TypeId pt = builder_->function().places[pid].type;
                    // A Copy value is duplicated into the callee; the source
                    // remains initialized and may still be borrowed.
                    const MIRTypeRecord& cr = module_.types.get(pt);
                    if (!(mir_type_is_copy(module_.types, pt) &&
                          (cr.flags & TF_HAS_CONSTRUCTOR) == 0 &&
                          !module_.types.name_of(pt).empty())) {
                        builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                                       {MIROperand::place(pid, pt)});
                        mark_moved(pid);
                    }
                }
            }
        }
        if (!push_call_arg(r, args, error)) return false;
    }
    return true;
}

void MIRLowerer::destroy_call_temps(std::string& error) {
    // A temporary passed by reference (`&T`) is owned by the caller and must be
    // destroyed after the call; by-value temporaries are owned by the callee's
    // parameter instead.
    for (auto& [place, type] : call_temps_) {
        const SymbolId dtor = destructor_symbol(type);
        if (dtor == MIR_INVALID_ID) continue;
        builder_->destroy(place, dtor);
    }
    call_temps_.clear();
    (void)error;
}

void MIRLowerer::destroy_call_temps_from(size_t mark, std::string& error) {
    // destroy only the temporaries created for the call that started at `mark`,
    // leaving the enclosing call's in-progress temporaries intact
    for (size_t i = mark; i < call_temps_.size(); ++i) {
        const SymbolId dtor = destructor_symbol(call_temps_[i].second);
        if (dtor == MIR_INVALID_ID) continue;
        builder_->destroy(call_temps_[i].first, dtor);
    }
    call_temps_.resize(mark);
    (void)error;
}

SymbolId MIRLowerer::destructor_symbol(BaseType* type) {
    if (!type) return MIR_INVALID_ID;
    BaseType* canon = type->canonical();
    if (!canon) return MIR_INVALID_ID;
    if (canon->kind() == BaseTypeKind::Array) {
        // an array of destructibles drops each element
        return destructor_symbol(canon->as_array_type_unsafe()->elem_type);
    }
    ASTNode* node = canon->get_direct_linked_canonical_node();
    if (!node) return MIR_INVALID_ID;
    FunctionDeclaration* dtor = nullptr;
    if (node->kind() == ASTNodeKind::StructDecl) {
        dtor = node->as_struct_def_unsafe()->destructor_func();
    } else if (node->kind() == ASTNodeKind::VariantDecl) {
        dtor = node->as_variant_def_unsafe()->destructor_func();
    } else if (node->kind() == ASTNodeKind::UnionDecl) {
        dtor = node->as_union_def_unsafe()->destructor_func();
    }
    if (!dtor || !dtor->body.has_value()) return MIR_INVALID_ID;
    return intern_function(dtor);
}

SymbolId MIRLowerer::extern_symbol(const char* name, TypeId ftype) {
    auto it = extern_symbols_.find(name);
    if (it != extern_symbols_.end()) return it->second;
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Function;
    rec.linkage = MIRLinkage::External;
    rec.type = ftype;
    const uint32_t len = static_cast<uint32_t>(std::strlen(name));
    SymbolId s = module_.symbols.add(rec, name, len, name, len);
    extern_symbols_[name] = s;
    return s;
}

ValueId MIRLowerer::emit_malloc(TypeId size_v, TypeId u64t, TypeId ptr_t) {
    const TypeId ft = types_.function_signature(ptr_t, {u64t});
    const SymbolId sym = extern_symbol("malloc", ft);
    MIROperand arg = MIROperand::value(size_v, u64t);
    const ValueId ptr = builder_->call_scalar(sym, ptr_t, &arg, 1);
    // `new T` is a safe operation: allocation failure must panic, not produce a
    // null pointer that is later written through.
    const TypeId bool_t = types_.bool_type();
    const ValueId null_v = builder_->const_null(
        ptr_t, module_.constants.add_null(ptr_t));
    const ConstantId ne = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Ne));
    emit_abort_unless(builder_->compare(ptr, null_v, ne, bool_t), "__chc_alloc_fail");
    return ptr;
}

void MIRLowerer::emit_free(ValueId ptr) {
    const TypeId vpt = types_.pointer_type(types_.void_type(), true);
    const TypeId ft = types_.function_signature(types_.void_type(), {vpt});
    const SymbolId sym = extern_symbol("free", ft);
    const ValueId p = (ptr != MIR_NULL) ? builder_->cast(ptr, vpt) : ptr;
    MIROperand arg = MIROperand::value(p, vpt);
    builder_->call_scalar(sym, types_.void_type(), &arg, 1);
}

void MIRLowerer::emit_member_dtor(ValueId self_ptr, const chem::string_view& member,
                                  BaseType* mt, std::string& error) {
    if (!mt) return;
    BaseType* mc = mt->canonical();
    if (!mc) return;
    if (mc->kind() == BaseTypeKind::CapturingFunction) {
        // a `std::function` field owns a closure instance; destroy that
        BaseType* inst = const_cast<BaseType*>(
            mc->as_capturing_func_type_unsafe()->instance_type.getType());
        emit_member_dtor(self_ptr, member, inst, error);
        return;
    }
    if (mc->kind() == BaseTypeKind::Array) {
        BaseType* elem = mc->as_array_type_unsafe()->elem_type;
        const SymbolId dtor = destructor_symbol(elem);
        if (dtor == MIR_INVALID_ID) return;
        const uint64_t n = mc->as_array_type_unsafe()->get_array_size();
        if (n == 0) return;
        const TypeId ft = types_.map(mt);
        const ConstantId fc = module_.constants.add_string(
            MIR_INVALID_ID, member.data(), static_cast<uint32_t>(member.size()));
        const TypeId eptr = types_.pointer_type(types_.map(elem), true);
        // `field_addr_ptr` spells an array field as a pointer-to-array
        // (`Elem (*v)[N]`); cast it to an element pointer for the loop
        const ValueId faddr =
            builder_->cast(builder_->field_addr_ptr(self_ptr, fc, ft), eptr);
        const TypeId u64t = types_.u64_type();
        const ConstantId add_op = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add));
        for (uint64_t i = 0; i < n; ++i) {
            const ValueId off = builder_->const_int(u64t, module_.constants.add_int(u64t, i));
            const ValueId ep = (i == 0) ? faddr : builder_->binary(faddr, off, add_op, eptr);
            MIROperand a = MIROperand::value(ep, eptr);
            builder_->call_scalar(dtor, types_.void_type(), &a, 1);
        }
        return;
    }
    const SymbolId dtor = destructor_symbol(mt);
    if (dtor == MIR_INVALID_ID) return;
    const TypeId ft = types_.map(mt);
    const ConstantId fc = module_.constants.add_string(
        MIR_INVALID_ID, member.data(), static_cast<uint32_t>(member.size()));
    const ValueId faddr = builder_->field_addr_ptr(self_ptr, fc, ft);
    MIROperand a = MIROperand::value(faddr, types_.pointer_type(ft, true));
    builder_->call_scalar(dtor, types_.void_type(), &a, 1);
}

void MIRLowerer::emit_destructor_members(std::string& error) {
    if (!destructor_def_ || !current_self_param_) return;
    PlaceId selfp = place_for_linked(current_self_param_);
    if (selfp == MIR_INVALID_ID) selfp = place_for_name(current_self_param_->name);
    if (selfp == MIR_INVALID_ID) return;
    const TypeId st = builder_->function().places[selfp].type;
    const MIRTypeRecord& sr = module_.types.get(st);
    ValueId self_ptr = MIR_NULL;
    if (sr.kind == MIRTypeKind::Pointer || sr.kind == MIRTypeKind::Reference) {
        self_ptr = builder_->load(selfp, st);
    } else {
        self_ptr = builder_->address_of(selfp, types_.pointer_type(st, true));
    }
    if (destructor_def_->kind() == ASTNodeKind::VariantDecl) {
        emit_variant_destructor_members(destructor_def_->as_variant_def_unsafe(), self_ptr, error);
        return;
    }
    for (auto& inh : destructor_def_->inherited) {
        auto* linked = inh.type ? inh.type->get_direct_linked_struct() : nullptr;
        if (linked) {
            emit_member_dtor(self_ptr, linked->name_view(), inh.type, error);
        }
    }
    for (auto* var : destructor_def_->variables()) {
        emit_member_dtor(self_ptr, var->name, var->known_type(), error);
    }
}

void MIRLowerer::emit_variant_destructor_members(VariantDefinition* vd, ValueId self_ptr,
                                                 std::string& error) {
    if (!vd) return;
    auto& vars = vd->variables();
    if (vars.empty()) return;
    const TypeId tag_t = types_.u32_type();
    const ConstantId tag_fc =
        module_.constants.add_string(MIR_INVALID_ID, "__chx__vt_621827", 16);
    const ValueId tag = builder_->field_load_ptr(self_ptr, tag_fc, tag_t);
    const ConstantId eq_op =
        module_.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq));
    const BlockId done = builder_->create_block();
    unsigned index = 0;
    for (auto* var : vars) {
        auto* member = var ? var->as_variant_member_unsafe() : nullptr;
        if (!member) {
            index++;
            continue;
        }
        const BlockId next = builder_->create_block();
        const BlockId match = builder_->create_block();
        const ValueId idx_v =
            builder_->const_int(tag_t, module_.constants.add_int(tag_t, index));
        const ValueId is_eq = builder_->compare(tag, idx_v, eq_op, types_.bool_type());
        builder_->cond_br(is_eq, match, next);
        builder_->set_block(match);
        for (auto& p : member->values) {
            auto* param = p.second;
            if (!param) continue;
            std::string path(member->name.data(), member->name.size());
            path += ".";
            path += std::string(param->name.data(), param->name.size());
            emit_member_dtor(self_ptr, chem::string_view(path.data(), path.size()), param->type,
                             error);
        }
        if (!builder_->current_block_terminated()) builder_->br(done);
        builder_->set_block(next);
        index++;
    }
    if (!builder_->current_block_terminated()) builder_->br(done);
    builder_->set_block(done);
}

namespace {

/** Mirrors `MembersContainer::any_member_has_destructor` for one field type. */
bool member_requires_dtor(BaseType* mt) {
    if (!mt) return false;
    BaseType* c = mt->canonical();
    if (!c) return false;
    if (c->kind() == BaseTypeKind::CapturingFunction) {
        BaseType* inst = const_cast<BaseType*>(
            c->as_capturing_func_type_unsafe()->instance_type.getType()
        );
        return inst != nullptr && inst->requires_destructor();
    }
    if (c->kind() == BaseTypeKind::Array) {
        BaseType* elem = c->as_array_type_unsafe()->elem_type;
        return elem != nullptr && elem->requires_destructor();
    }
    return c->requires_destructor();
}

} // namespace

void MIRLowerer::register_destructible(PlaceId place, BaseType* type,
                                       bool whole_value_initialized) {
    const SymbolId dtor = destructor_symbol(type);

    // A local or by-value parameter whose struct only has generated drop glue
    // tracks each destructible field/element separately. The flags are armed
    // when the value is constructed as a whole and cleared when a field is
    // moved out, so the parent destructor never drops a moved field. A type
    // with a user destructor keeps one whole-value flag (the user body decides
    // what to drop); moving a non-Copy field out of it is rejected.
    //
    // Coroutine slots use the same tree, but every leaf flag is a frame field
    // (it must survive suspension). The tree is precomputed before the frame
    // type is emitted; here we only materialize places in the poll function.
    std::vector<MIRDropField> field_flags;
    bool field_wise_storage = false;
    const unsigned async_slot = async_ ? async_slot_id_for(place) : MIR_INVALID_ID;
    if (async_slot != MIR_INVALID_ID) {
        auto found = async_slot_fields_.find(async_slot);
        if (found != async_slot_fields_.end()) {
            field_flags = found->second;
            materialize_drop_fields(field_flags);
        }
    } else if (place < builder_->function().places.size()) {
        const auto storage = static_cast<MIRStorageClass>(
            builder_->function().places[place].storage_class
        );
        field_wise_storage = storage == MIRStorageClass::Local ||
                             storage == MIRStorageClass::Parameter ||
                             storage == MIRStorageClass::Temporary;
    }
    bool tuple_field_wise = false;
    if (field_wise_storage) {
        BaseType* canon = type ? type->canonical() : nullptr;
        ASTNode* node = canon ? canon->get_direct_linked_canonical_node() : nullptr;
        if (canon && canon->kind() == BaseTypeKind::Struct &&
            canon->as_struct_type_unsafe()->is_tuple) {
            auto* st = canon->as_struct_type_unsafe();
            for (auto* var : st->variables()) {
                if (!var || !var->known_type()) continue;
                if (!member_requires_dtor(var->known_type())) continue;
                field_flags.push_back(
                    build_drop_field(var->name, var->known_type(), 1)
                );
            }
            tuple_field_wise = true;
        } else if (canon && canon->kind() == BaseTypeKind::Array) {
            // A fixed array of destructible elements can be built element by
            // element when the index is a compile-time constant. Small arrays
            // get one scalar flag per element; large arrays of directly
            // destructible elements use one bool-array flag block instead.
            BaseType* elem = canon->as_array_type_unsafe()->elem_type;
            const uint64_t n = canon->as_array_type_unsafe()->get_array_size();
            if (elem && n > 0) {
                if (n <= 64 && destructor_symbol(elem) != MIR_INVALID_ID) {
                    for (uint64_t i = 0; i < n; ++i) {
                        MIRDropField f = build_drop_field(chem::string_view{}, elem, 2);
                        f.array_index = static_cast<uint32_t>(i);
                        field_flags.push_back(std::move(f));
                    }
                } else if (n > 64 && elem->canonical() != nullptr &&
                           (elem->canonical()->has_user_destructor() ||
                            can_build_element_template(elem))) {
                    field_flags.push_back(
                        build_drop_field(chem::string_view{}, canon, 1)
                    );
                }
            }
        } else if (node && node->kind() == ASTNodeKind::StructDecl &&
                   !canon->has_user_destructor()) {
            StructDefinition* sd = node->as_struct_def_unsafe();
            for (auto& inh : sd->inherited) {
                if (!member_requires_dtor(inh.type)) continue;
                auto* linked = inh.type->get_direct_linked_struct();
                if (!linked) continue;
                field_flags.push_back(
                    build_drop_field(linked->name_view(), inh.type, 1)
                );
            }
            for (auto* var : sd->variables()) {
                if (!var || !var->known_type()) continue;
                if (!member_requires_dtor(var->known_type())) continue;
                field_flags.push_back(
                    build_drop_field(var->name, var->known_type(), 1)
                );
            }
        }
    }
    if (dtor == MIR_INVALID_ID && !tuple_field_wise) return;

    const bool field_wise = !field_flags.empty();
    if (field_wise) {
        builder_->function().places[place].field_wise_drop = true;
        // A whole-value construction initializes every tracked field/element.
        // An uninitialized bare declaration leaves the flags false.
        if (whole_value_initialized) {
            set_drop_fields(field_flags, true);
        }
    }

    PlaceId flag = MIR_INVALID_ID;
    if (async_ && place < builder_->function().places.size()) {
        // a frame-resident destructible uses the frame drop flag the drop
        // function checks, so completion and cancellation agree on liveness
        const MIRPlaceDef& pd = builder_->function().places[place];
        if (pd.storage_class == static_cast<uint8_t>(MIRStorageClass::FrameField) &&
            pd.frame_field < module_.constants.size()) {
            const MIRConstant& c = module_.constants.get(pd.frame_field);
            static constexpr std::string_view k_slot_prefix = "__chx_slot_";
            const std::string_view fname(module_.constants.data.data_at(c.data_offset),
                                         c.data_count);
            if (fname.rfind(k_slot_prefix, 0) == 0) {
                // `__chx_drop_<slot>` built in one buffer: no `fname` copy and no
                // `substr` temporary per registered destructible
                std::string df("__chx_drop_");
                df.append(fname.data() + k_slot_prefix.size(),
                          fname.size() - k_slot_prefix.size());
                const ConstantId dfc = module_.constants.add_string(
                    MIR_INVALID_ID, df.data(), static_cast<uint32_t>(df.size()));
                flag = builder_->alloca_frame(types_.bool_type(), dfc);
            }
        }
    }
    if (flag == MIR_INVALID_ID) {
        flag = builder_->alloc_place(types_.bool_type(), MIRStorageClass::Local);
    }
    // The root flag starts armed only when the declaration actually constructs
    // the value. An uninitialized bare declaration leaves it false, so an
    // overwrite's guarded drop does nothing until `mark_initialized` arms it.
    builder_->set_drop(flag, whole_value_initialized);
    destructibles_.push_back({place, flag, dtor, std::move(field_flags)});
}

void MIRLowerer::emit_member_dtor_cond(ValueId self_ptr, const chem::string_view& member,
                                       BaseType* mt, PlaceId flag) {
    std::string err;
    if (flag == MIR_INVALID_ID) {
        emit_member_dtor(self_ptr, member, mt, err);
        return;
    }
    const ValueId fv = builder_->load(flag, types_.bool_type());
    const BlockId do_b = builder_->create_block();
    const BlockId end_b = builder_->create_block();
    builder_->cond_br(fv, do_b, end_b);
    builder_->set_block(do_b);
    emit_member_dtor(self_ptr, member, mt, err);
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_element(
        PlaceId place, uint64_t index) {
    for (auto& d : destructibles_) {
        if (d.place != place) continue;
        for (auto& f : d.fields) {
            if (f.element_template) {
                return MIRDropElementRef{{}, &f, index, place, index};
            }
            if (f.array_index != MIR_INVALID_ID) {
                if (f.array_index != static_cast<uint32_t>(index)) continue;
                if (f.flag_array != MIR_INVALID_ID) {
                    MIRDropElementRef ref{{}, nullptr, 0, place, index};
                    ref.flag_array = f.flag_array;
                    ref.flag_count = f.flag_count;
                    return ref;
                }
                if (!f.children.empty()) {
                    MIRDropElementRef ref{{}, &f, index, place, index};
                    ref.whole_children = true;
                    return ref;
                }
                return MIRDropElementRef{
                    MIRDropFlagRef{f.flag, MIR_INVALID_ID}, nullptr, 0, place, index};
            }
            if (f.flag_array != MIR_INVALID_ID) {
                return MIRDropElementRef{flag_array_ref(f.flag_array, index),
                                         nullptr, 0, place, index};
            }
        }
    }
    return {};
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_path_index(
        PlaceId place, const std::vector<std::string>& path, uint64_t index) {
    MIRDropField* node = drop_field_for_path(place, path);
    if (node == nullptr) return {};
    auto with_path = [&](MIRDropElementRef ref) {
        ref.path = path;
        return ref;
    };
    if (node->element_template) {
        return with_path(MIRDropElementRef{{}, node, index, place, index});
    }
    if (node->flag_array != MIR_INVALID_ID) {
        return with_path(MIRDropElementRef{
            flag_array_ref(node->flag_array, index), nullptr, 0, place, index});
    }
    for (auto& f : node->children) {
        if (f.array_index != static_cast<uint32_t>(index)) continue;
        if (f.flag_array != MIR_INVALID_ID) {
            MIRDropElementRef ref{{}, nullptr, 0, place, index};
            ref.flag_array = f.flag_array;
            ref.flag_count = f.flag_count;
            return with_path(ref);
        }
        if (!f.children.empty()) {
            MIRDropElementRef ref{{}, &f, index, place, index};
            ref.whole_children = true;
            return with_path(ref);
        }
        return with_path(MIRDropElementRef{
            MIRDropFlagRef{f.flag, MIR_INVALID_ID}, nullptr, 0, place, index});
    }
    return {};
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_nested_index(
        PlaceId place, const std::vector<std::string>& path,
        uint64_t outer, uint64_t inner) {
    auto make_nested = [&](MIRDropElementRef ref) {
        ref.path = path;
        ref.nested = true;
        ref.nested_outer = outer;
        ref.nested_inner = inner;
        return ref;
    };
    auto from_outer = [&](MIRDropField& f) -> MIRDropElementRef {
        if (f.flag_array != MIR_INVALID_ID) {
            return make_nested(MIRDropElementRef{
                flag_array_ref(f.flag_array, inner), nullptr, 0, place, inner});
        }
        for (auto& child : f.children) {
            if (child.array_index != static_cast<uint32_t>(inner)) continue;
            if (child.flag != MIR_INVALID_ID) {
                return make_nested(MIRDropElementRef{
                    MIRDropFlagRef{child.flag, MIR_INVALID_ID}, nullptr, 0,
                    place, inner});
            }
            if (!child.children.empty()) {
                MIRDropElementRef ref{{}, &child, inner, place, inner};
                ref.whole_children = true;
                return make_nested(ref);
            }
        }
        return {};
    };
    if (!path.empty()) {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr) return {};
        for (auto& f : node->children) {
            if (f.array_index != static_cast<uint32_t>(outer)) continue;
            return from_outer(f);
        }
        return {};
    }
    for (auto& d : destructibles_) {
        if (d.place != place) continue;
        for (auto& f : d.fields) {
            if (f.array_index != static_cast<uint32_t>(outer)) continue;
            return from_outer(f);
        }
        return {};
    }
    return {};
}

MIRLowerer::MIRDropFlagRef MIRLowerer::dynamic_scalar_flag(
        std::vector<MIRDropField*>& elements, ValueId dynamic_index) {
    if (elements.empty() || dynamic_index == MIR_INVALID_ID) return {};
    const TypeId bool_t = types_.bool_type();
    const TypeId u64 = types_.u64_type();
    const TypeId u32 = types_.u32_type();
    const ValueId index_u64 = builder_->cast(dynamic_index, u64);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, elements.size())
    );
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ValueId in_bounds = builder_->compare(index_u64, len, lt, bool_t);
    emit_abort_unless(in_bounds, "__chc_bounds_fail");
    if (elements.size() == 1) {
        return MIRDropFlagRef{elements[0]->flag, MIR_INVALID_ID};
    }
    // Fill the selector by the element's own array index; the drop-field
    // vector is not required to be sorted, and a gap/duplicate would select
    // the wrong flag.
    std::vector<bool> seen(elements.size(), false);
    for (const MIRDropField* element : elements) {
        if (element->flag == MIR_INVALID_ID ||
            element->array_index >= elements.size() ||
            seen[element->array_index]) {
            return {};
        }
        seen[element->array_index] = true;
    }
    const TypeId ptr_t = types_.pointer_type(bool_t, true);
    const TypeId table_t = types_.sized_array_type(
        ptr_t, static_cast<uint32_t>(elements.size())
    );
    const PlaceId table = builder_->alloc_place(table_t, MIRStorageClass::Local);
    if (table == MIR_INVALID_ID) return {};
    for (const MIRDropField* element : elements) {
        const ValueId slot_index = builder_->const_int(
            u32, module_.constants.add_int(u32, element->array_index)
        );
        const ValueId slot = builder_->index_addr(table, slot_index, ptr_t);
        const ValueId flag_address = builder_->address_of(
            element->flag, ptr_t
        );
        builder_->store_indirect(slot, flag_address);
    }
    const ValueId selected_slot = builder_->index_addr(
        table, dynamic_index, ptr_t
    );
    return MIRDropFlagRef{
        MIR_INVALID_ID, builder_->load_indirect(selected_slot, ptr_t)
    };
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_indices_dynamic(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId dynamic_index) {
    if (dynamic_index == MIR_INVALID_ID) return {};
    auto finish = [&](MIRDropElementRef ref) {
        ref.place = place;
        ref.path = path;
        ref.indices = prefix;
        ref.dynamic_index = dynamic_index;
        return ref;
    };
    // Select one small-array element at runtime. Directly destructible
    // elements have one scalar flag; generated-glue elements own a child flag
    // tree and are handled by a runtime branch to the selected element's rows.
    auto from_rows = [&](std::vector<MIRDropField>& rows) -> MIRDropElementRef {
        if (rows.empty()) return {};
        std::vector<bool> seen(rows.size(), false);
        std::vector<MIRDropField*> scalar_elements;
        bool any_scalar = false;
        bool any_runtime = false;
        for (auto& f : rows) {
            if (f.array_index == MIR_INVALID_ID ||
                f.array_index >= rows.size() ||
                seen[f.array_index] ||
                f.flag_array != MIR_INVALID_ID || f.element_template) {
                return {};
            }
            seen[f.array_index] = true;
            if (!f.children.empty()) {
                BaseType* canonical = f.type ? f.type->canonical() : nullptr;
                ASTNode* linked = canonical
                                      ? canonical->get_direct_linked_canonical_node()
                                      : nullptr;
                if (canonical == nullptr ||
                    (canonical->kind() != BaseTypeKind::Struct &&
                     (linked == nullptr ||
                      linked->kind() != ASTNodeKind::StructDecl))) {
                    return {};
                }
                any_runtime = true;
            } else if (f.flag != MIR_INVALID_ID) {
                any_scalar = true;
                scalar_elements.push_back(&f);
            } else {
                return {};
            }
        }
        if (any_scalar && any_runtime) return {};
        MIRDropElementRef ref;
        if (any_scalar) {
            ref.flag = dynamic_scalar_flag(scalar_elements, dynamic_index);
            if (!ref.flag.valid()) return {};
        } else if (any_runtime) {
            ref.runtime_rows = &rows;
        } else {
            return {};
        }
        return ref;
    };
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) {
                list = &d.fields;
                break;
            }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node != nullptr) {
            if (prefix.empty()) {
                MIRDropElementRef ref;
                if (node->element_template) {
                    ref.template_node = node;
                    return finish(ref);
                }
                if (node->flag_array != MIR_INVALID_ID) {
                    ref.flag = flag_array_ref_value(node->flag_array, dynamic_index);
                    return finish(ref);
                }
            }
            list = &node->children;
        }
    }
    if (list == nullptr) return {};
    if (prefix.empty()) {
        for (auto& f : *list) {
            MIRDropElementRef ref;
            if (f.element_template) {
                ref.template_node = &f;
                return finish(ref);
            }
            if (f.flag_array != MIR_INVALID_ID) {
                ref.flag = flag_array_ref_value(f.flag_array, dynamic_index);
                return finish(ref);
            }
        }
        MIRDropElementRef selected = from_rows(*list);
        if (selected.valid()) return finish(selected);
        return {};
    }
    // The constant prefix must end at a large array level; a small array has
    // one scalar flag per element and cannot be selected at runtime.
    for (size_t i = 0; i < prefix.size(); ++i) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(prefix[i])) {
                next = &f;
                break;
            }
        }
        if (next == nullptr) return {};
        const bool last = i + 1 == prefix.size();
        if (last) {
            MIRDropElementRef ref;
            if (next->element_template) {
                ref.template_node = next;
                return finish(ref);
            }
            if (next->flag_array != MIR_INVALID_ID) {
                ref.flag = flag_array_ref_value(next->flag_array, dynamic_index);
                return finish(ref);
            }
            // The last constant prefix reaches the inner array; its children
            // are array-indexed elements, not struct fields.
            MIRDropElementRef selected = from_rows(next->children);
            if (selected.valid()) return finish(selected);
            return {};
        }
        if (next->element_template || next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    return {};
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_two_dynamic_indices(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, ValueId inner) {
    if (outer == MIR_INVALID_ID || inner == MIR_INVALID_ID) return {};
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u64 = types_.u64_type();
    const TypeId ptr_t = types_.pointer_type(bool_t, true);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId mul = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
    );
    const ConstantId add = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    auto finish = [&](MIRDropFlagRef flag) {
        MIRDropElementRef ref;
        ref.flag = flag;
        ref.place = place;
        ref.path = path;
        ref.indices = prefix;
        ref.dynamic_outer = outer;
        ref.dynamic_index = inner;
        return ref;
    };
    auto bounded = [&](ValueId index, uint64_t count) {
        const ValueId value = builder_->cast(index, u64);
        const ValueId limit = builder_->const_int(
            u64, module_.constants.add_int(u64, count)
        );
        emit_abort_unless(
            builder_->compare(value, limit, lt, bool_t), "__chc_bounds_fail"
        );
    };

    // Mixed dimensions, outer small / inner large: each outer row owns a flat
    // bool array for its inner elements. Select the row first, then the inner
    // slot.
    if (list->size() <= 64) {
        const size_t n = list->size();
        std::vector<MIRDropField*> rows(n, nullptr);
        uint64_t m = 0;
        bool usable = n > 0;
        for (auto& row : *list) {
            if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
                rows[row.array_index] != nullptr || row.element_template ||
                row.flag_array == MIR_INVALID_ID || !row.children.empty() ||
                row.flag_count == 0) {
                usable = false;
                break;
            }
            if (m == 0) m = row.flag_count;
            if (row.flag_count != m) {
                usable = false;
                break;
            }
            rows[row.array_index] = &row;
        }
        if (usable) {
            for (MIRDropField* row : rows) {
                if (row == nullptr) { usable = false; break; }
            }
        }
        if (usable) {
            bounded(outer, n);
            bounded(inner, m);
            const TypeId table_t = types_.sized_array_type(
                ptr_t, static_cast<uint32_t>(n)
            );
            const PlaceId table = builder_->alloc_place(
                table_t, MIRStorageClass::Local
            );
            if (table == MIR_INVALID_ID) return {};
            for (size_t i = 0; i < n; ++i) {
                const ValueId slot_index = builder_->const_int(
                    u64, module_.constants.add_int(u64, i)
                );
                const ValueId slot = builder_->index_addr(
                    table, slot_index, ptr_t
                );
                builder_->store_indirect(
                    slot, builder_->address_of(rows[i]->flag_array, ptr_t)
                );
            }
            const ValueId row_base = builder_->load_indirect(
                builder_->index_addr(table, builder_->cast(outer, u64), ptr_t),
                ptr_t
            );
            return finish(MIRDropFlagRef{
                MIR_INVALID_ID,
                builder_->index_addr_ptr(row_base, inner, bool_t)
            });
        }
    }

    // Outer-large generated glue: the template's children are inner element
    // rows whose leaf flag arrays are indexed by the outer element.
    if (list->size() == 1 && (*list)[0].element_template) {
        MIRDropField& tpl = (*list)[0];
        uint64_t flat_inner = 0;
        bool flat_template = !tpl.children.empty();
        for (auto& child : tpl.children) {
            if (child.flag_array == MIR_INVALID_ID ||
                child.inner_count == 0 ||
                (child.array_index != MIR_INVALID_ID &&
                 child.flat_element_type == nullptr) ||
                (flat_inner != 0 && child.inner_count != flat_inner)) {
                flat_template = false;
                break;
            }
            flat_inner = child.inner_count;
        }
        if (flat_template && flat_inner > 0 && tpl.array_count > 0) {
            bounded(outer, tpl.array_count);
            bounded(inner, flat_inner);
            MIRDropElementRef ref;
            ref.template_node = &tpl;
            ref.flat_template = true;
            ref.flat_inner_count = flat_inner;
            ref.place = place;
            ref.path = path;
            ref.indices = prefix;
            ref.dynamic_outer = outer;
            ref.dynamic_index = inner;
            return ref;
        }
        const size_t n = tpl.children.size();
        if (n > 0 && n <= 1024 && tpl.array_count > 0) {
            std::vector<MIRDropField*> inners(n, nullptr);
            bool usable = true;
            for (auto& child : tpl.children) {
                if (child.array_index == MIR_INVALID_ID ||
                    child.array_index >= n ||
                    inners[child.array_index] != nullptr ||
                    child.element_template ||
                    child.flag_array != MIR_INVALID_ID ||
                    child.children.empty()) {
                    usable = false;
                    break;
                }
                inners[child.array_index] = &child;
            }
            if (usable) {
                for (MIRDropField* inner_row : inners) {
                    if (inner_row == nullptr) { usable = false; break; }
                }
            }
            if (usable) {
                bounded(outer, tpl.array_count);
                bounded(inner, n);
                MIRDropElementRef ref;
                ref.runtime_rows = &tpl.children;
                ref.outer_indexed = true;
                ref.place = place;
                ref.path = path;
                ref.indices = prefix;
                ref.dynamic_outer = outer;
                ref.dynamic_index = inner;
                return ref;
            }
        }
    }

    // Mixed dimensions, outer large / inner small: the outer element template
    // has one flag array per inner element, indexed by the outer element.
    if (list->size() == 1 && (*list)[0].element_template) {
        MIRDropField& tpl = (*list)[0];
        const size_t n = tpl.children.size();
        const uint64_t outer_count = tpl.array_count;
        if (n == 1 && outer_count > 0 &&
            tpl.children[0].flat_element_type == nullptr &&
            tpl.children[0].flag_array != MIR_INVALID_ID &&
            tpl.children[0].inner_count > 0 &&
            tpl.children[0].flag_count ==
                outer_count * tpl.children[0].inner_count) {
            // Both dimensions large: one flat inner flag block, indexed by
            // outer * inner_count + inner.
            const MIRDropField& child = tpl.children[0];
            bounded(outer, outer_count);
            bounded(inner, child.inner_count);
            const ValueId outer_u64 = builder_->cast(outer, u64);
            const ValueId stride = builder_->const_int(
                u64, module_.constants.add_int(u64, child.inner_count)
            );
            const ValueId base = builder_->binary(
                outer_u64, stride, mul, u64
            );
            const ValueId flat = builder_->binary(
                base, builder_->cast(inner, u64), add, u64
            );
            return finish(MIRDropFlagRef{
                MIR_INVALID_ID,
                builder_->index_addr_ptr(
                    builder_->address_of(child.flag_array, ptr_t),
                    flat, bool_t
                )
            });
        }
        // Generated-glue both-large layout: one flat flag block per direct
        // leaf field, indexed by `outer * inner_count + inner`.
        if (outer_count > 0 && !tpl.children.empty()) {
            uint64_t flat_inner = 0;
            bool flat = true;
            for (auto& child : tpl.children) {
                if ((child.array_index != MIR_INVALID_ID &&
                     child.flat_element_type == nullptr) ||
                    child.flag_array == MIR_INVALID_ID ||
                    child.inner_count == 0 ||
                    child.flat_element_type == nullptr ||
                    child.flag_count != outer_count * child.inner_count ||
                    (flat_inner != 0 && child.inner_count != flat_inner)) {
                    flat = false;
                    break;
                }
                flat_inner = child.inner_count;
            }
            if (flat && flat_inner > 0) {
                bounded(outer, outer_count);
                bounded(inner, flat_inner);
                MIRDropElementRef ref;
                ref.template_node = &tpl;
                ref.flat_template = true;
                ref.flat_inner_count = flat_inner;
                ref.place = place;
                ref.path = path;
                ref.indices = prefix;
                ref.dynamic_outer = outer;
                ref.dynamic_index = inner;
                return ref;
            }
        }
        if (n > 0 && n <= 1024 && outer_count > 0) {
            std::vector<MIRDropField*> inners(n, nullptr);
            bool usable = true;
            for (auto& child : tpl.children) {
                if (child.array_index == MIR_INVALID_ID ||
                    child.array_index >= n ||
                    inners[child.array_index] != nullptr ||
                    child.element_template ||
                    child.flag_array == MIR_INVALID_ID ||
                    child.flag_count != outer_count ||
                    !child.children.empty()) {
                    usable = false;
                    break;
                }
                inners[child.array_index] = &child;
            }
            if (usable) {
                for (MIRDropField* inner_row : inners) {
                    if (inner_row == nullptr) { usable = false; break; }
                }
            }
            if (usable) {
                bounded(outer, outer_count);
                bounded(inner, n);
                const TypeId table_t = types_.sized_array_type(
                    ptr_t, static_cast<uint32_t>(n)
                );
                const PlaceId table = builder_->alloc_place(
                    table_t, MIRStorageClass::Local
                );
                if (table == MIR_INVALID_ID) return {};
                for (size_t i = 0; i < n; ++i) {
                    const ValueId slot_index = builder_->const_int(
                        u64, module_.constants.add_int(u64, i)
                    );
                    const ValueId slot = builder_->index_addr(
                        table, slot_index, ptr_t
                    );
                    builder_->store_indirect(
                        slot,
                        builder_->address_of(inners[i]->flag_array, ptr_t)
                    );
                }
                const ValueId inner_base = builder_->load_indirect(
                    builder_->index_addr(
                        table, builder_->cast(inner, u64), ptr_t
                    ),
                    ptr_t
                );
                return finish(MIRDropFlagRef{
                    MIR_INVALID_ID,
                    builder_->index_addr_ptr(inner_base, outer, bool_t)
                });
            }
        }
    }

    // Generated-glue rows: each selected element owns several leaf flags.
    // Keep the outer rows and let the set/destroy/read helpers branch to the
    // exact (outer, inner) element. Outer dimension stays small so the row
    // selection is bounded.
    if (list->size() > 0 && list->size() <= 64 &&
        !(list->size() == 1 && (*list)[0].element_template)) {
        const size_t n = list->size();
        std::vector<MIRDropField*> rows(n, nullptr);
        bool usable = true;
        bool any_generated = false;
        uint64_t inner_small = 0;
        for (auto& row : *list) {
            if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
                rows[row.array_index] != nullptr ||
                row.flag_array != MIR_INVALID_ID) {
                usable = false;
                break;
            }
            rows[row.array_index] = &row;
            if (row.element_template) {
                any_generated = true;
                continue;
            }
            if (row.children.empty()) {
                usable = false;
                break;
            }
            if (inner_small == 0) inner_small = row.children.size();
            if (row.children.size() != inner_small) {
                usable = false;
                break;
            }
            bool row_generated = false;
            for (auto& child : row.children) {
                if (child.array_index == MIR_INVALID_ID ||
                    child.element_template ||
                    (!child.children.empty()) ==
                        (child.flag != MIR_INVALID_ID)) {
                    usable = false;
                    break;
                }
                if (!child.children.empty() ||
                    child.flag_array != MIR_INVALID_ID) {
                    row_generated = true;
                } else {
                    usable = false;
                    break;
                }
            }
            if (!usable || !row_generated) {
                usable = false;
                break;
            }
            any_generated = true;
        }
        if (usable && any_generated && n * inner_small <= 1024) {
            for (MIRDropField* row : rows) {
                if (row == nullptr) { usable = false; break; }
            }
        } else {
            usable = false;
        }
        if (usable) {
            MIRDropElementRef ref;
            ref.runtime_rows = list;
            ref.place = place;
            ref.path = path;
            ref.indices = prefix;
            ref.dynamic_outer = outer;
            ref.dynamic_index = inner;
            return ref;
        }
    }

    // Directly destructible small rows: one scalar flag per (outer, inner)
    // element, selected through a flat pointer table.
    const size_t n = list->size();
    if (n == 0) return {};
    std::vector<MIRDropField*> rows(n, nullptr);
    for (auto& row : *list) {
        if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
            rows[row.array_index] != nullptr || row.element_template ||
            row.flag_array != MIR_INVALID_ID || row.children.empty()) {
            return {};
        }
        rows[row.array_index] = &row;
    }
    for (MIRDropField* row : rows) {
        if (row == nullptr) return {};
    }
    const size_t m = rows[0]->children.size();
    // Small/small arrays are capped at 64 x 64 by the scalar-flag tree, so a
    // 4096-slot table covers every shape this selector can see.
    if (m == 0 || n * m > 4096) return {};
    std::vector<MIRDropField*> flags(n * m, nullptr);
    for (size_t i = 0; i < n; ++i) {
        if (rows[i]->children.size() != m) return {};
        for (auto& child : rows[i]->children) {
            if (child.array_index == MIR_INVALID_ID ||
                child.array_index >= m ||
                flags[i * m + child.array_index] != nullptr ||
                child.flag == MIR_INVALID_ID || !child.children.empty() ||
                child.element_template ||
                child.flag_array != MIR_INVALID_ID) {
                return {};
            }
            flags[i * m + child.array_index] = &child;
        }
    }
    for (MIRDropField* flag : flags) {
        if (flag == nullptr) return {};
    }
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId inner_u64 = builder_->cast(inner, u64);
    const ValueId n_const = builder_->const_int(
        u64, module_.constants.add_int(u64, n)
    );
    const ValueId m_const = builder_->const_int(
        u64, module_.constants.add_int(u64, m)
    );
    emit_abort_unless(builder_->compare(outer_u64, n_const, lt, bool_t),
                      "__chc_bounds_fail");
    emit_abort_unless(builder_->compare(inner_u64, m_const, lt, bool_t),
                      "__chc_bounds_fail");
    const TypeId table_t = types_.sized_array_type(
        ptr_t, static_cast<uint32_t>(n * m)
    );
    const PlaceId table = builder_->alloc_place(table_t, MIRStorageClass::Local);
    if (table == MIR_INVALID_ID) return {};
    for (size_t i = 0; i < flags.size(); ++i) {
        const ValueId slot_index = builder_->const_int(
            u64, module_.constants.add_int(u64, i)
        );
        const ValueId slot = builder_->index_addr(table, slot_index, ptr_t);
        builder_->store_indirect(
            slot, builder_->address_of(flags[i]->flag, ptr_t)
        );
    }
    const ValueId row_offset = builder_->binary(
        outer_u64, m_const, mul, u64
    );
    const ValueId flat = builder_->binary(row_offset, inner_u64, add, u64);
    const ValueId selected_slot = builder_->index_addr(table, flat, ptr_t);
    return finish(MIRDropFlagRef{
        MIR_INVALID_ID, builder_->load_indirect(selected_slot, ptr_t)
    });
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_dynamic_constant_dynamic(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, uint64_t middle,
        ValueId inner) {
    if (outer == MIR_INVALID_ID || inner == MIR_INVALID_ID) return {};
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    const size_t n = list->size();
    if (n == 0 || n > 64) return {};
    std::vector<MIRDropField*> rows(n, nullptr);
    uint64_t inner_count = 0;
    for (auto& row : *list) {
        if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
            rows[row.array_index] != nullptr || row.element_template ||
            row.flag_array != MIR_INVALID_ID || row.children.empty()) {
            return {};
        }
        rows[row.array_index] = &row;
        MIRDropField* middle_row = nullptr;
        for (auto& middle_child : row.children) {
            if (middle_child.array_index == static_cast<uint32_t>(middle)) {
                middle_row = &middle_child;
                break;
            }
        }
        if (middle_row == nullptr || middle_row->element_template ||
            middle_row->flag_array != MIR_INVALID_ID ||
            middle_row->children.empty()) {
            return {};
        }
        if (inner_count == 0) inner_count = middle_row->children.size();
        if (middle_row->children.size() != inner_count ||
            inner_count > 64 || n * inner_count > 1024) {
            return {};
        }
        for (auto& inner_row : middle_row->children) {
            if (inner_row.array_index == MIR_INVALID_ID ||
                inner_row.array_index >= inner_count ||
                inner_row.flag == MIR_INVALID_ID ||
                !inner_row.children.empty() || inner_row.element_template ||
                inner_row.flag_array != MIR_INVALID_ID) {
                return {};
            }
        }
    }
    for (MIRDropField* row : rows) {
        if (row == nullptr) return {};
    }
    MIRDropElementRef ref;
    ref.runtime_rows = list;
    ref.dynamic_constant_dynamic = true;
    ref.dynamic_middle = middle;
    ref.place = place;
    ref.path = path;
    ref.indices = prefix;
    ref.dynamic_outer = outer;
    ref.dynamic_index = inner;
    return ref;
}

void MIRLowerer::set_dynamic_constant_dynamic_element(
        std::vector<MIRDropField>& rows, uint64_t middle, ValueId outer,
        ValueId inner, bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        MIRDropField* middle_row = nullptr;
        for (auto& child : row.children) {
            if (child.array_index == static_cast<uint32_t>(middle)) {
                middle_row = &child;
                break;
            }
        }
        if (middle_row == nullptr) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        std::vector<MIRDropField*> inner_flags;
        for (auto& inner_row : middle_row->children) {
            inner_flags.push_back(&inner_row);
        }
        MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
        if (flag.valid()) {
            if (flag.place != MIR_INVALID_ID) {
                builder_->set_drop(flag.place, value);
            } else {
                builder_->store_indirect(
                    flag.address,
                    builder_->const_bool(
                        bool_t, module_.constants.add_bool(bool_t, value)
                    )
                );
            }
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_dynamic_constant_dynamic_element(
        ValueId address, std::vector<MIRDropField>& rows, uint64_t middle,
        ValueId outer, ValueId inner, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID || element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        MIRDropField* middle_row = nullptr;
        for (auto& child : row.children) {
            if (child.array_index == static_cast<uint32_t>(middle)) {
                middle_row = &child;
                break;
            }
        }
        if (middle_row == nullptr) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        std::vector<MIRDropField*> inner_flags;
        for (auto& inner_row : middle_row->children) {
            inner_flags.push_back(&inner_row);
        }
        MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
        if (flag.valid()) {
            emit_dtor_ptr_cond(address, element_type, flag);
            if (flag.place != MIR_INVALID_ID) {
                builder_->set_drop(flag.place, false);
            } else {
                builder_->store_indirect(flag.address, false_value);
            }
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_three_dynamic_indices(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, ValueId middle,
        ValueId inner) {
    if (outer == MIR_INVALID_ID || middle == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return {};
    }
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    const size_t n = list->size();
    if (n == 0 || n > 64) return {};
    std::vector<MIRDropField*> rows(n, nullptr);
    uint64_t middle_count = 0;
    uint64_t inner_count = 0;
    for (auto& row : *list) {
        if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
            rows[row.array_index] != nullptr || row.element_template ||
            row.flag_array != MIR_INVALID_ID || row.children.empty()) {
            return {};
        }
        rows[row.array_index] = &row;
        if (middle_count == 0) middle_count = row.children.size();
        if (row.children.size() != middle_count || middle_count > 64) {
            return {};
        }
        for (auto& middle_row : row.children) {
            if (middle_row.array_index == MIR_INVALID_ID ||
                middle_row.array_index >= middle_count ||
                middle_row.element_template ||
                middle_row.flag_array != MIR_INVALID_ID ||
                middle_row.children.empty()) {
                return {};
            }
            if (inner_count == 0) inner_count = middle_row.children.size();
            if (middle_row.children.size() != inner_count ||
                inner_count > 64 || n * middle_count * inner_count > 1024) {
                return {};
            }
            for (auto& inner_row : middle_row.children) {
                if (inner_row.array_index == MIR_INVALID_ID ||
                    inner_row.array_index >= inner_count ||
                    inner_row.flag == MIR_INVALID_ID ||
                    !inner_row.children.empty() ||
                    inner_row.element_template ||
                    inner_row.flag_array != MIR_INVALID_ID) {
                    return {};
                }
            }
        }
    }
    for (MIRDropField* row : rows) {
        if (row == nullptr) return {};
    }
    MIRDropElementRef ref;
    ref.runtime_rows = list;
    ref.dynamic_three_indices = true;
    ref.place = place;
    ref.path = path;
    ref.indices = prefix;
    ref.dynamic_outer = outer;
    ref.dynamic_middle_value = middle;
    ref.dynamic_index = inner;
    return ref;
}

void MIRLowerer::set_three_dynamic_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
        ValueId inner, bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        const ValueId middle_len = builder_->const_int(
            u64, module_.constants.add_int(u64, row.children.size())
        );
        emit_abort_unless(
            builder_->compare(middle_u64, middle_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId middle_end = builder_->create_block();
        for (MIRDropField& middle_row : row.children) {
            if (middle_row.array_index == MIR_INVALID_ID) continue;
            const BlockId middle_b = builder_->create_block();
            const BlockId middle_next = builder_->create_block();
            const ValueId middle_index = builder_->const_int(
                u32, module_.constants.add_int(u32, middle_row.array_index)
            );
            builder_->cond_br(
                builder_->compare(middle32, middle_index, eq, bool_t),
                middle_b, middle_next
            );
            builder_->set_block(middle_b);
            std::vector<MIRDropField*> inner_flags;
            for (auto& inner_row : middle_row.children) {
                inner_flags.push_back(&inner_row);
            }
            MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
            if (flag.valid()) {
                if (flag.place != MIR_INVALID_ID) {
                    builder_->set_drop(flag.place, value);
                } else {
                    builder_->store_indirect(
                        flag.address,
                        builder_->const_bool(
                            bool_t, module_.constants.add_bool(bool_t, value)
                        )
                    );
                }
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(middle_next);
        }
        if (!builder_->current_block_terminated()) builder_->br(middle_end);
        builder_->set_block(middle_end);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_three_dynamic_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId middle, ValueId inner, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID ||
        element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        const ValueId middle_len = builder_->const_int(
            u64, module_.constants.add_int(u64, row.children.size())
        );
        emit_abort_unless(
            builder_->compare(middle_u64, middle_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId middle_end = builder_->create_block();
        for (MIRDropField& middle_row : row.children) {
            if (middle_row.array_index == MIR_INVALID_ID) continue;
            const BlockId middle_b = builder_->create_block();
            const BlockId middle_next = builder_->create_block();
            const ValueId middle_index = builder_->const_int(
                u32, module_.constants.add_int(u32, middle_row.array_index)
            );
            builder_->cond_br(
                builder_->compare(middle32, middle_index, eq, bool_t),
                middle_b, middle_next
            );
            builder_->set_block(middle_b);
            std::vector<MIRDropField*> inner_flags;
            for (auto& inner_row : middle_row.children) {
                inner_flags.push_back(&inner_row);
            }
            MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
            if (flag.valid()) {
                emit_dtor_ptr_cond(address, element_type, flag);
                if (flag.place != MIR_INVALID_ID) {
                    builder_->set_drop(flag.place, false);
                } else {
                    builder_->store_indirect(flag.address, false_value);
                }
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(middle_next);
        }
        if (!builder_->current_block_terminated()) builder_->br(middle_end);
        builder_->set_block(middle_end);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

std::vector<ValueId> MIRLowerer::collect_index_addr_chain(
        ValueId address) const {
    std::vector<ValueId> chain;
    if (address == MIR_INVALID_ID) return chain;
    const MIRFunction& fn = builder_->function();
    ValueId cur = address;
    for (int guard = 0; guard < 64; ++guard) {
        if (cur == MIR_INVALID_ID || cur >= fn.values.size()) return {};
        const uint32_t def = fn.values[cur].def_inst;
        if (def == MIR_INVALID_ID || def >= fn.instructions.size()) return {};
        const MIRInstruction& inst = fn.instructions[def];
        if (inst.opcode() != MIROpcode::IndexAddr || inst.operand_count < 2) {
            return {};
        }
        const MIROperand* ops = &fn.operands[inst.operand_offset];
        if (ops[1].kind() != MIROperandKind::Value) return {};
        chain.push_back(ops[1].id);
        if (ops[0].kind() == MIROperandKind::Place) {
            std::reverse(chain.begin(), chain.end());
            return chain;
        }
        if (ops[0].kind() != MIROperandKind::Value) return {};
        cur = ops[0].id;
    }
    return {};
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_runtime_tree(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<ValueId>& indices) {
    if (indices.empty()) return {};
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};

    int final_generated = -1;
    std::function<bool(std::vector<MIRDropField>&, size_t)> validate =
        [&](std::vector<MIRDropField>& rows, size_t level) -> bool {
            if (rows.empty() || rows.size() > 64) return false;
            std::vector<bool> seen(rows.size(), false);
            for (auto& row : rows) {
                if (row.array_index == MIR_INVALID_ID ||
                    row.array_index >= rows.size() ||
                    seen[row.array_index] || row.element_template ||
                    row.flag_array != MIR_INVALID_ID) {
                    return false;
                }
                seen[row.array_index] = true;
            }
            if (level + 1 == indices.size()) {
                bool generated = false;
                bool scalar = false;
                for (auto& row : rows) {
                    if (!row.children.empty()) {
                        generated = true;
                    } else if (row.flag != MIR_INVALID_ID) {
                        scalar = true;
                    } else {
                        return false;
                    }
                }
                if (generated && scalar) return false;
                const int kind = generated ? 1 : 0;
                if (final_generated == -1) {
                    final_generated = kind;
                } else if (final_generated != kind) {
                    return false;
                }
                return true;
            }
            for (auto& row : rows) {
                if (row.children.empty()) return false;
                if (!validate(row.children, level + 1)) return false;
            }
            return true;
        };
    if (!validate(*list, 0)) return {};

    MIRDropElementRef ref;
    ref.runtime_rows = list;
    ref.runtime_tree = true;
    ref.runtime_tree_generated = final_generated == 1;
    ref.runtime_indices = indices;
    ref.place = place;
    ref.path = path;
    return ref;
}

void MIRLowerer::set_runtime_tree_element(std::vector<MIRDropField>& rows,
                                          const std::vector<ValueId>& indices,
                                          bool value) {
    if (rows.empty() || indices.empty()) return;
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    std::function<void(std::vector<MIRDropField>&, size_t)> set_level =
        [&](std::vector<MIRDropField>& level_rows, size_t depth) {
            if (depth >= indices.size() ||
                builder_->current_block_terminated()) {
                return;
            }
            const ValueId index = indices[depth];
            if (index == MIR_INVALID_ID) return;
            const ValueId index_u64 = builder_->cast(index, u64);
            const ValueId index32 = builder_->cast(index, u32);
            const ValueId len = builder_->const_int(
                u64, module_.constants.add_int(u64, level_rows.size())
            );
            emit_abort_unless(
                builder_->compare(index_u64, len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId end_b = builder_->create_block();
            for (MIRDropField& row : level_rows) {
                if (row.array_index == MIR_INVALID_ID) continue;
                const BlockId match_b = builder_->create_block();
                const BlockId next_b = builder_->create_block();
                const ValueId row_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, row.array_index)
                );
                builder_->cond_br(
                    builder_->compare(index32, row_index, eq, bool_t),
                    match_b, next_b
                );
                builder_->set_block(match_b);
                if (depth + 1 == indices.size()) {
                    if (!row.children.empty()) {
                        set_drop_fields(row.children, value);
                    } else if (row.flag != MIR_INVALID_ID) {
                        builder_->set_drop(row.flag, value);
                    }
                } else if (!row.children.empty()) {
                    set_level(row.children, depth + 1);
                }
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(next_b);
            }
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(end_b);
        };
    set_level(rows, 0);
}

void MIRLowerer::destroy_runtime_tree_element(
        ValueId address, std::vector<MIRDropField>& rows,
        const std::vector<ValueId>& indices, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || indices.empty() ||
        element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    std::function<void(std::vector<MIRDropField>&, size_t)> destroy_level =
        [&](std::vector<MIRDropField>& level_rows, size_t depth) {
            if (depth >= indices.size() ||
                builder_->current_block_terminated()) {
                return;
            }
            const ValueId index = indices[depth];
            if (index == MIR_INVALID_ID) return;
            const ValueId index_u64 = builder_->cast(index, u64);
            const ValueId index32 = builder_->cast(index, u32);
            const ValueId len = builder_->const_int(
                u64, module_.constants.add_int(u64, level_rows.size())
            );
            emit_abort_unless(
                builder_->compare(index_u64, len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId end_b = builder_->create_block();
            for (MIRDropField& row : level_rows) {
                if (row.array_index == MIR_INVALID_ID) continue;
                const BlockId match_b = builder_->create_block();
                const BlockId next_b = builder_->create_block();
                const ValueId row_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, row.array_index)
                );
                builder_->cond_br(
                    builder_->compare(index32, row_index, eq, bool_t),
                    match_b, next_b
                );
                builder_->set_block(match_b);
                if (depth + 1 == indices.size()) {
                    if (!row.children.empty()) {
                        destroy_drop_fields(address, row.children);
                    } else if (row.flag != MIR_INVALID_ID) {
                        emit_dtor_ptr_cond(
                            address, element_type,
                            MIRDropFlagRef{row.flag, MIR_INVALID_ID}
                        );
                        builder_->set_drop(row.flag, false);
                    }
                } else if (!row.children.empty()) {
                    destroy_level(row.children, depth + 1);
                }
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(next_b);
            }
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(end_b);
        };
    destroy_level(rows, 0);
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_three_inner_template(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, ValueId middle,
        ValueId inner) {
    if (outer == MIR_INVALID_ID || middle == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return {};
    }
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    const size_t n = list->size();
    if (n == 0 || n > 64) return {};
    std::vector<bool> seen_rows(n, false);
    uint64_t middle_count = 0;
    for (auto& row : *list) {
        if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
            seen_rows[row.array_index] || row.element_template ||
            row.flag_array != MIR_INVALID_ID || row.children.empty()) {
            return {};
        }
        seen_rows[row.array_index] = true;
        if (middle_count == 0) middle_count = row.children.size();
        if (row.children.size() != middle_count || middle_count > 64) {
            return {};
        }
        std::vector<bool> seen_middle(middle_count, false);
        for (auto& child : row.children) {
            if (child.array_index == MIR_INVALID_ID ||
                child.array_index >= middle_count ||
                seen_middle[child.array_index]) {
                return {};
            }
            seen_middle[child.array_index] = true;
            const bool final_template =
                child.element_template && child.array_count > 0 &&
                !child.children.empty();
            const bool final_direct =
                child.flag_array != MIR_INVALID_ID &&
                child.children.empty();
            if (!final_template && !final_direct) return {};
        }
        for (bool seen : seen_middle) {
            if (!seen) return {};
        }
    }
    for (bool seen : seen_rows) {
        if (!seen) return {};
    }
    MIRDropElementRef ref;
    ref.runtime_rows = list;
    ref.runtime_three_inner_template = true;
    ref.runtime_indices = {outer, middle, inner};
    ref.place = place;
    ref.path = path;
    ref.indices = prefix;
    return ref;
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_three_middle_template(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, ValueId middle,
        ValueId inner) {
    if (outer == MIR_INVALID_ID || middle == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return {};
    }
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    const size_t n = list->size();
    if (n == 0 || n > 64) return {};
    std::vector<bool> seen_rows(n, false);
    uint64_t inner_count = 0;
    int mode = -1; // 1 = expanded inner rows, 2 = flat inner block
    for (auto& row : *list) {
        if (row.array_index == MIR_INVALID_ID || row.array_index >= n ||
            seen_rows[row.array_index] || !row.element_template ||
            row.array_count == 0 || row.children.empty()) {
            return {};
        }
        seen_rows[row.array_index] = true;
        const bool flat_leaf =
            row.children[0].flag_array != MIR_INVALID_ID &&
            row.children[0].inner_count > 0 &&
            row.children[0].flat_element_type != nullptr;
        const bool rows_mode =
            !flat_leaf && row.children[0].array_index != MIR_INVALID_ID;
        const bool flat_mode =
            !rows_mode && row.children[0].flag_array != MIR_INVALID_ID &&
            row.children[0].inner_count > 0;
        if (!rows_mode && !flat_mode) return {};
        const int this_mode = rows_mode ? 1 : 2;
        if (mode == -1) mode = this_mode;
        if (mode != this_mode) return {};
        if (rows_mode) {
            if (row.children.size() > 1024) return {};
            if (inner_count == 0) inner_count = row.children.size();
            if (row.children.size() != inner_count) return {};
            std::vector<bool> seen_inner(inner_count, false);
            for (auto& inner_row : row.children) {
                if (inner_row.array_index == MIR_INVALID_ID ||
                    inner_row.array_index >= inner_count ||
                    seen_inner[inner_row.array_index] ||
                    inner_row.element_template ||
                    inner_row.flag_array != MIR_INVALID_ID ||
                    inner_row.children.empty()) {
                    return {};
                }
                seen_inner[inner_row.array_index] = true;
            }
            for (bool seen : seen_inner) {
                if (!seen) return {};
            }
        } else {
            uint64_t flat_inner = 0;
            for (auto& leaf : row.children) {
                if ((leaf.array_index != MIR_INVALID_ID &&
                     leaf.flat_element_type == nullptr) ||
                    leaf.flag_array == MIR_INVALID_ID ||
                    leaf.inner_count == 0 ||
                    (flat_inner != 0 && leaf.inner_count != flat_inner)) {
                    return {};
                }
                flat_inner = leaf.inner_count;
            }
            if (flat_inner == 0) return {};
            // A single flat block that stores one flag per element (rather
            // than one per generated leaf) cannot represent the element's
            // fields; leave direct-element flat blocks on the reject path.
            if (row.children.size() == 1 &&
                row.children[0].flat_element_type == nullptr &&
                row.children[0].children.empty() &&
                row.children[0].flag_count ==
                    row.array_count * flat_inner) {
                return {};
            }
            if (inner_count == 0) inner_count = flat_inner;
            if (inner_count != flat_inner) return {};
        }
    }
    for (bool seen : seen_rows) {
        if (!seen) return {};
    }
    MIRDropElementRef ref;
    ref.runtime_rows = list;
    ref.runtime_three_middle_template = true;
    ref.runtime_three_middle_flat = mode == 2;
    ref.runtime_indices = {outer, middle, inner};
    ref.place = place;
    ref.path = path;
    ref.indices = prefix;
    return ref;
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_three_outer_template(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& prefix, ValueId outer, ValueId middle,
        ValueId inner) {
    if (outer == MIR_INVALID_ID || middle == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return {};
    }
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) { list = &d.fields; break; }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node == nullptr || node->element_template ||
            node->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &node->children;
    }
    if (list == nullptr) return {};
    for (uint64_t step : prefix) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(step)) {
                next = &f;
                break;
            }
        }
        if (next == nullptr || next->element_template ||
            next->flag_array != MIR_INVALID_ID) {
            return {};
        }
        list = &next->children;
    }
    if (list->size() != 1 || !(*list)[0].element_template ||
        (*list)[0].array_count == 0 || (*list)[0].children.empty()) {
        return {};
    }
    MIRDropField& tpl = (*list)[0];
    const size_t middle_count = tpl.children.size();
    if (middle_count == 0 || middle_count > 1024) return {};
    std::vector<bool> seen_middle(middle_count, false);
    uint64_t inner_count = 0;
    int mode = -1; // 1 = expanded inner rows, 2 = flat inner block
    for (auto& row : tpl.children) {
        if (row.array_index == MIR_INVALID_ID ||
            row.array_index >= middle_count ||
            seen_middle[row.array_index] ||
            row.flag_array != MIR_INVALID_ID || row.children.empty()) {
            return {};
        }
        seen_middle[row.array_index] = true;
        const bool flat_leaf =
            row.children[0].flag_array != MIR_INVALID_ID &&
            row.children[0].inner_count > 0 &&
            row.children[0].flat_element_type != nullptr;
        const bool rows_mode =
            !flat_leaf && row.children[0].array_index != MIR_INVALID_ID;
        const bool flat_mode =
            !rows_mode && row.children[0].flag_array != MIR_INVALID_ID &&
            row.children[0].inner_count > 0;
        if (!rows_mode && !flat_mode) return {};
        const int this_mode = rows_mode ? 1 : 2;
        if (mode == -1) mode = this_mode;
        if (mode != this_mode) return {};
        if (rows_mode) {
            if (row.children.size() > 1024) return {};
            if (inner_count == 0) inner_count = row.children.size();
            if (row.children.size() != inner_count) return {};
            std::vector<bool> seen_inner(inner_count, false);
            for (auto& inner_row : row.children) {
                if (inner_row.array_index == MIR_INVALID_ID ||
                    inner_row.array_index >= inner_count ||
                    seen_inner[inner_row.array_index] ||
                    inner_row.element_template ||
                    inner_row.flag_array != MIR_INVALID_ID ||
                    inner_row.children.empty()) {
                    return {};
                }
                seen_inner[inner_row.array_index] = true;
            }
            for (bool seen : seen_inner) {
                if (!seen) return {};
            }
        } else {
            uint64_t flat_inner = 0;
            for (auto& leaf : row.children) {
                if ((leaf.array_index != MIR_INVALID_ID &&
                     leaf.flat_element_type == nullptr) ||
                    leaf.flag_array == MIR_INVALID_ID ||
                    leaf.inner_count == 0 ||
                    (flat_inner != 0 && leaf.inner_count != flat_inner)) {
                    return {};
                }
                flat_inner = leaf.inner_count;
            }
            if (flat_inner == 0) return {};
            if (inner_count == 0) inner_count = flat_inner;
            if (inner_count != flat_inner) return {};
        }
    }
    for (bool seen : seen_middle) {
        if (!seen) return {};
    }
    MIRDropElementRef ref;
    ref.runtime_rows = &tpl.children;
    ref.runtime_three_outer_template = true;
    ref.runtime_three_outer_flat = mode == 2;
    ref.runtime_indices = {outer, middle, inner};
    ref.place = place;
    ref.path = path;
    ref.indices = prefix;
    return ref;
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_three_compressed_indices(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<ValueId>& indices) {
    if (indices.size() != 3) return {};
    MIRDropElementRef ref = drop_flag_for_three_inner_template(
        place, path, {}, indices[0], indices[1], indices[2]);
    if (ref.valid()) return ref;
    ref = drop_flag_for_three_middle_template(
        place, path, {}, indices[0], indices[1], indices[2]);
    if (ref.valid()) return ref;
    return drop_flag_for_three_outer_template(
        place, path, {}, indices[0], indices[1], indices[2]);
}

void MIRLowerer::set_three_outer_template_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
        ValueId inner, bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(middle_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(middle32, row_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.children.empty()) {
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
            continue;
        }
        const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
        if (flat) {
            const uint64_t stride = row.children[0].inner_count > 0
                                        ? row.children[0].inner_count
                                        : row.array_count;
            set_flat_template_element(
                row.children, outer, inner, stride, value
            );
        } else {
            set_runtime_outer_template_element(
                row.children, outer, inner, value
            );
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_three_outer_template_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId middle, ValueId inner, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID ||
        element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(middle_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(middle32, row_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.children.empty()) {
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
            continue;
        }
        const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
        if (flat) {
            const uint64_t stride = row.children[0].inner_count > 0
                                        ? row.children[0].inner_count
                                        : row.array_count;
            destroy_flat_template_element(
                address, row.children, outer, inner, stride
            );
        } else {
            destroy_runtime_outer_template_element(
                address, row.children, outer, inner
            );
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_three_inner_template_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
        ValueId inner, bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId zero = builder_->const_int(
        u32, module_.constants.add_int(u32, 0)
    );
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        const ValueId middle_len = builder_->const_int(
            u64, module_.constants.add_int(u64, row.children.size())
        );
        emit_abort_unless(
            builder_->compare(middle_u64, middle_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId middle_end = builder_->create_block();
        for (MIRDropField& child : row.children) {
            if (child.array_index == MIR_INVALID_ID) continue;
            const BlockId child_b = builder_->create_block();
            const BlockId child_next = builder_->create_block();
            const ValueId child_index = builder_->const_int(
                u32, module_.constants.add_int(u32, child.array_index)
            );
            builder_->cond_br(
                builder_->compare(middle32, child_index, eq, bool_t),
                child_b, child_next
            );
            builder_->set_block(child_b);
            if (child.element_template) {
                set_flat_template_element(
                    child.children, zero, inner, child.array_count, value
                );
            } else if (child.flag_array != MIR_INVALID_ID) {
                MIRDropFlagRef flag =
                    flag_array_ref_value(child.flag_array, inner);
                if (flag.valid()) {
                    if (flag.place != MIR_INVALID_ID) {
                        builder_->set_drop(flag.place, value);
                    } else {
                        builder_->store_indirect(
                            flag.address,
                            builder_->const_bool(
                                bool_t,
                                module_.constants.add_bool(bool_t, value)
                            )
                        );
                    }
                }
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(child_next);
        }
        if (!builder_->current_block_terminated()) builder_->br(middle_end);
        builder_->set_block(middle_end);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_three_inner_template_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId middle, ValueId inner, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID ||
        element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId zero = builder_->const_int(
        u32, module_.constants.add_int(u32, 0)
    );
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId middle_u64 = builder_->cast(middle, u64);
    const ValueId middle32 = builder_->cast(middle, u32);
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        const ValueId middle_len = builder_->const_int(
            u64, module_.constants.add_int(u64, row.children.size())
        );
        emit_abort_unless(
            builder_->compare(middle_u64, middle_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId middle_end = builder_->create_block();
        for (MIRDropField& child : row.children) {
            if (child.array_index == MIR_INVALID_ID) continue;
            const BlockId child_b = builder_->create_block();
            const BlockId child_next = builder_->create_block();
            const ValueId child_index = builder_->const_int(
                u32, module_.constants.add_int(u32, child.array_index)
            );
            builder_->cond_br(
                builder_->compare(middle32, child_index, eq, bool_t),
                child_b, child_next
            );
            builder_->set_block(child_b);
            if (child.element_template) {
                destroy_flat_template_element(
                    address, child.children, zero, inner,
                    child.array_count
                );
            } else if (child.flag_array != MIR_INVALID_ID) {
                MIRDropFlagRef flag =
                    flag_array_ref_value(child.flag_array, inner);
                emit_dtor_ptr_cond(address, element_type, flag);
                if (flag.address != MIR_INVALID_ID) {
                    builder_->store_indirect(flag.address, false_value);
                }
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(child_next);
        }
        if (!builder_->current_block_terminated()) builder_->br(middle_end);
        builder_->set_block(middle_end);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_three_middle_template_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
        ValueId inner, bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.children.empty()) {
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
            continue;
        }
        const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
        if (flat) {
            const uint64_t stride = row.children[0].inner_count > 0
                                        ? row.children[0].inner_count
                                        : row.array_count;
            set_flat_template_element(
                row.children, middle, inner, stride, value
            );
        } else {
            set_runtime_outer_template_element(
                row.children, middle, inner, value
            );
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_three_middle_template_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId middle, ValueId inner, BaseType* element_type) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        middle == MIR_INVALID_ID || inner == MIR_INVALID_ID ||
        element_type == nullptr) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId outer_len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.children.empty()) {
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
            continue;
        }
        const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
        if (flat) {
            const uint64_t stride = row.children[0].inner_count > 0
                                        ? row.children[0].inner_count
                                        : row.array_count;
            destroy_flat_template_element(
                address, row.children, middle, inner, stride
            );
        } else {
            destroy_runtime_outer_template_element(
                address, row.children, middle, inner
            );
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::materialize_drop_fields(std::vector<MIRDropField>& fields,
                                         bool initialize) {
    for (auto& f : fields) {
        if (f.frame_flag != MIR_INVALID_ID && f.flag == MIR_INVALID_ID) {
            f.flag = builder_->alloca_frame(types_.bool_type(), f.frame_flag);
            if (initialize && f.flag != MIR_INVALID_ID) {
                builder_->set_drop(f.flag, false);
            }
        }
        if (f.frame_flag_array != MIR_INVALID_ID &&
            f.flag_array == MIR_INVALID_ID && f.frame_flag_count > 0) {
            const TypeId array_type = types_.sized_array_type(
                types_.bool_type(), f.frame_flag_count);
            f.flag_array =
                builder_->alloca_frame(array_type, f.frame_flag_array);
            f.flag_count = f.frame_flag_count;
            if (initialize && f.flag_array != MIR_INVALID_ID) {
                set_flag_array(f.flag_array, f.frame_flag_count, false);
            }
        }
        materialize_drop_fields(f.children, initialize);
    }
}

MIRLowerer::MIRDropElementRef MIRLowerer::drop_flag_for_indices(
        PlaceId place, const std::vector<std::string>& path,
        const std::vector<uint64_t>& indices) {
    if (indices.empty()) return {};
    std::vector<MIRDropField>* list = nullptr;
    if (path.empty()) {
        for (auto& d : destructibles_) {
            if (d.place == place) {
                list = &d.fields;
                break;
            }
        }
    } else {
        MIRDropField* node = drop_field_for_path(place, path);
        if (node != nullptr) {
            // A large array field carries one flat flag block or element
            // template on the field node itself, not one child per element.
            if (indices.size() == 1) {
                MIRDropElementRef ref;
                ref.place = place;
                ref.path = path;
                ref.index = indices[0];
                ref.indices = indices;
                if (node->element_template) {
                    ref.template_node = node;
                    ref.template_index = indices[0];
                    return ref;
                }
                if (node->flag_array != MIR_INVALID_ID) {
                    ref.flag = flag_array_ref(node->flag_array, indices[0]);
                    return ref;
                }
            }
            list = &node->children;
        }
    }
    if (list == nullptr) return {};
    // Outer-large 2D templates: one element template whose children describe
    // the inner elements, with leaf flag arrays indexed by the outer element.
    if (list->size() == 1 && (*list)[0].element_template &&
        indices.size() == 2) {
        MIRDropField& tpl = (*list)[0];
        const uint64_t outer = indices[0];
        const uint64_t inner = indices[1];
        if (tpl.children.size() == 1 &&
            tpl.children[0].flat_element_type == nullptr &&
            tpl.children[0].inner_count > 0 &&
            tpl.children[0].flag_array != MIR_INVALID_ID &&
            tpl.children[0].flag_count >=
                (outer + 1) * tpl.children[0].inner_count) {
            MIRDropElementRef ref;
            ref.place = place;
            ref.path = path;
            ref.indices = indices;
            ref.index = inner;
            ref.flag = flag_array_ref(
                tpl.children[0].flag_array,
                outer * tpl.children[0].inner_count + inner
            );
            return ref;
        }
        uint64_t flat_inner = 0;
        bool flat_template = !tpl.children.empty();
        for (auto& child : tpl.children) {
            if (child.flag_array == MIR_INVALID_ID ||
                child.inner_count == 0 ||
                (child.array_index != MIR_INVALID_ID &&
                 child.flat_element_type == nullptr) ||
                (flat_inner != 0 && child.inner_count != flat_inner)) {
                flat_template = false;
                break;
            }
            flat_inner = child.inner_count;
        }
        if (flat_template && flat_inner > 0 &&
            outer < tpl.array_count && inner < flat_inner) {
            MIRDropElementRef ref;
            ref.place = place;
            ref.path = path;
            ref.indices = indices;
            ref.index = inner;
            ref.template_node = &tpl;
            ref.template_flag_index_const = outer;
            ref.flat_template = true;
            ref.flat_inner_count = flat_inner;
            return ref;
        }
        for (auto& child : tpl.children) {
            if (child.array_index != static_cast<uint32_t>(inner)) continue;
            MIRDropElementRef ref;
            ref.place = place;
            ref.path = path;
            ref.indices = indices;
            ref.index = inner;
            if (child.flag_array != MIR_INVALID_ID) {
                ref.flag = flag_array_ref(child.flag_array, outer);
                return ref;
            }
            if (!child.children.empty()) {
                ref.template_node = &child;
                ref.template_flag_index_const = outer;
                return ref;
            }
            return {};
        }
        return {};
    }
    // Descend through every index except the final one. Each level is keyed by
    // the `array_index` of a generated drop-flag child.
    for (size_t i = 0; i + 1 < indices.size(); ++i) {
        MIRDropField* next = nullptr;
        for (auto& f : *list) {
            if (f.array_index == static_cast<uint32_t>(indices[i])) {
                next = &f;
                break;
            }
        }
        if (next == nullptr) return {};
        // The next level may itself be a large array represented by one flat
        // flag block or an element template, rather than expanded children.
        if (i + 2 == indices.size()) {
            MIRDropElementRef ref;
            ref.place = place;
            ref.index = indices[i + 1];
            ref.indices = indices;
            if (!path.empty()) ref.path = path;
            if (next->element_template) {
                ref.template_node = next;
                ref.template_index = indices[i + 1];
                return ref;
            }
            if (next->flag_array != MIR_INVALID_ID) {
                uint64_t flat_index = indices[i + 1];
                if (next->inner_count > 0) {
                    flat_index = indices[i] * next->inner_count + indices[i + 1];
                }
                ref.flag = flag_array_ref(next->flag_array, flat_index);
                return ref;
            }
        }
        list = &next->children;
    }
    const uint64_t last = indices.back();
    for (auto& f : *list) {
        MIRDropElementRef ref;
        ref.place = place;
        ref.index = last;
        if (!path.empty()) ref.path = path;
        ref.indices = indices;
        if (f.array_index == static_cast<uint32_t>(last)) {
            if (f.flag_array != MIR_INVALID_ID) {
                ref.flag_array = f.flag_array;
                ref.flag_count = f.flag_count;
                return ref;
            }
            if (!f.children.empty()) {
                ref.template_node = &f;
                ref.whole_children = true;
                return ref;
            }
            ref.flag = MIRDropFlagRef{f.flag, MIR_INVALID_ID};
            return ref;
        }
        // A large array of directly destructible elements or generated-glue
        // elements stores one flat flag block/template for the whole array,
        // not one child field per element.
        if (f.array_index != MIR_INVALID_ID) continue;
        if (f.flag_array != MIR_INVALID_ID) {
            ref.flag = flag_array_ref(f.flag_array, last);
            return ref;
        }
        if (f.element_template) {
            ref.template_node = &f;
            ref.template_index = last;
            return ref;
        }
    }
    return {};
}

MIRLowerer::MIRDropField MIRLowerer::build_drop_field(const chem::string_view& name,
                                                      BaseType* type, int depth,
                                                      bool frame_flags,
                                                      unsigned slot,
                                                      unsigned* flag_seq,
                                                      uint64_t array_flags) {
    MIRDropField f;
    f.name = name;
    f.type = type;
    BaseType* canon = type ? type->canonical() : nullptr;
    ASTNode* node = canon ? canon->get_direct_linked_canonical_node() : nullptr;
    if (depth < 32 && canon && canon->kind() == BaseTypeKind::Array) {
        // A fixed array field with generated glue is tracked per element, so a
        // partially initialized array field drops only its live elements.
        BaseType* elem = canon->as_array_type_unsafe()->elem_type;
        const uint64_t n = canon->as_array_type_unsafe()->get_array_size();
        if (elem != nullptr && n > 1024 && array_flags > 0 &&
            array_flags <= 0xFFFFFFFFull / n) {
            // A very large inner array uses one flat flag block for all outer
            // elements instead of expanding one child per inner index. When the
            // element has generated glue, keep one flat block per leaf field so
            // every field remains independently tracked.
            const uint64_t total = array_flags * n;
            BaseType* elem_canon = elem->canonical();
            ASTNode* elem_node = elem_canon != nullptr
                                     ? elem_canon
                                           ->get_direct_linked_canonical_node()
                                     : nullptr;
            const bool generated_leaf =
                elem_canon != nullptr && !elem_canon->has_user_destructor() &&
                elem_node != nullptr &&
                elem_node->kind() == ASTNodeKind::StructDecl &&
                can_build_element_template(elem);
            if (generated_leaf) {
                MIRDropField tpl = build_drop_field(
                    chem::string_view{}, elem, depth + 1, frame_flags, slot,
                    flag_seq, total
                );
                std::vector<MIRDropField> leaves;
                bool flat_ok = true;
                std::function<void(std::vector<MIRDropField>&,
                                   std::vector<MIRDropPathStep>&)> collect =
                    [&](std::vector<MIRDropField>& fields,
                        std::vector<MIRDropPathStep>& path) {
                        for (auto& child : fields) {
                            if (!flat_ok) return;
                            std::vector<MIRDropPathStep> next = path;
                            const bool has_step =
                                child.array_index != MIR_INVALID_ID ||
                                !child.name.empty();
                            if (has_step) {
                                MIRDropPathStep step;
                                step.type = child.type;
                                if (child.array_index != MIR_INVALID_ID) {
                                    step.array_index = child.array_index;
                                } else {
                                    step.name = child.name;
                                }
                                next.push_back(step);
                            }
                            if (child.flag_array != MIR_INVALID_ID &&
                                child.children.empty()) {
                                if (child.inner_count > 0 ||
                                    next.empty()) {
                                    flat_ok = false;
                                    return;
                                }
                                child.inner_count = n;
                                child.flat_element_type = elem;
                                child.flat_path = next;
                                leaves.push_back(std::move(child));
                            } else if (!child.children.empty() &&
                                       child.flag_array == MIR_INVALID_ID &&
                                       has_step) {
                                collect(child.children, next);
                            } else {
                                // A nested flat block, a flag-bearing
                                // container, or an unnamed node is not
                                // expressible as one leaf path yet.
                                flat_ok = false;
                                return;
                            }
                        }
                    };
                std::vector<MIRDropPathStep> empty_path;
                collect(tpl.children, empty_path);
                if (flat_ok && !leaves.empty()) {
                    f.children = std::move(leaves);
                    f.element_template = true;
                    f.array_count = n;
                    f.inner_count = n;
                    return f;
                }
                // Unsupported nested shape: fall back to the one-flag-per-
                // element representation, which selectors reject rather than
                // risk dropping the wrong subobject.
            }
            f.inner_count = n;
            f.flag_count = total;
            if (frame_flags && slot != MIR_INVALID_ID && flag_seq != nullptr) {
                std::string fname("__chx_fdrop_arr_");
                fname += std::to_string(slot);
                fname += '_';
                fname += std::to_string((*flag_seq)++);
                f.frame_flag_array = module_.constants.add_string(
                    MIR_INVALID_ID, fname.data(),
                    static_cast<uint32_t>(fname.size()));
                f.frame_flag_count = total;
            } else {
                f.flag_array = make_drop_flag_array(total);
            }
            return f;
        }
        if (elem != nullptr && n > 64 && array_flags > 0) {
            // A nested array inside a template element expands its inner
            // elements; each leaf still uses the outer element-index flag
            // array. The bounded cap keeps generated drop code finite.
            if (n <= 1024) {
                for (uint64_t i = 0; i < n; ++i) {
                    MIRDropField child = build_drop_field(
                        chem::string_view{}, elem, depth + 1, frame_flags, slot,
                        flag_seq, array_flags
                    );
                    child.array_index = static_cast<uint32_t>(i);
                    f.children.push_back(std::move(child));
                }
                if (!f.children.empty()) return f;
            }
        }
        if (elem != nullptr && n > 64) {
            // Large arrays of directly destructible elements use one bool flag
            // per element instead of expanding the whole tree N times. A frame
            // slot keeps that flag block in the frame so it survives suspension.
            if (elem->canonical() != nullptr &&
                elem->canonical()->has_user_destructor()) {
                if (frame_flags) {
                    if (slot != MIR_INVALID_ID && flag_seq != nullptr) {
                        std::string fname("__chx_fdrop_arr_");
                        fname += std::to_string(slot);
                        fname += '_';
                        fname += std::to_string((*flag_seq)++);
                        f.frame_flag_array = module_.constants.add_string(
                            MIR_INVALID_ID, fname.data(),
                            static_cast<uint32_t>(fname.size()));
                        f.frame_flag_count = n;
                        f.flag_count = n;
                        return f;
                    }
                } else {
                    const PlaceId flags = make_drop_flag_array(n);
                    if (flags != MIR_INVALID_ID) {
                        f.flag_array = flags;
                        f.flag_count = n;
                        return f;
                    }
                }
            } else if (can_build_element_template(elem)) {
                // Generated-glue element: one bool-array flag per leaf field.
                // Inside an outer-large template, flatten the inner dimension:
                // each leaf gets `outer * inner` flags with `inner_count = n`.
                const bool nested_outer = array_flags > 0;
                const uint64_t leaf_flags = nested_outer ? array_flags * n : n;
                MIRDropField tpl = build_drop_field(
                    chem::string_view{}, elem, depth + 1, frame_flags, slot,
                    flag_seq, leaf_flags
                );
                if (tpl.children.empty()) {
                    f.children.push_back(std::move(tpl));
                } else {
                    f.children = std::move(tpl.children);
                }
                f.element_template = true;
                f.array_count = n;
                if (nested_outer) {
                    std::function<void(std::vector<MIRDropField>&)> mark_inner =
                        [&](std::vector<MIRDropField>& fields) {
                            for (auto& child : fields) {
                                if (child.flag_array != MIR_INVALID_ID) {
                                    child.inner_count = n;
                                }
                                mark_inner(child.children);
                            }
                        };
                    mark_inner(f.children);
                } else {
                    // A one-dimensional large generated array indexes every
                    // leaf flag by the element. Record the element-to-leaf path
                    // so a field move can identify the exact leaf.
                    std::function<void(std::vector<MIRDropField>&,
                                       std::vector<MIRDropPathStep>&)> annotate =
                        [&](std::vector<MIRDropField>& fields,
                            std::vector<MIRDropPathStep>& path) {
                            for (auto& child : fields) {
                                std::vector<MIRDropPathStep> next = path;
                                if (child.array_index != MIR_INVALID_ID ||
                                    !child.name.empty()) {
                                    MIRDropPathStep step;
                                    step.type = child.type;
                                    if (child.array_index != MIR_INVALID_ID) {
                                        step.array_index = child.array_index;
                                    } else {
                                        step.name = child.name;
                                    }
                                    next.push_back(step);
                                }
                                if (child.flag_array != MIR_INVALID_ID &&
                                    child.children.empty()) {
                                    if (child.inner_count == 0 &&
                                        !next.empty()) {
                                        child.flat_element_type = elem;
                                        child.flat_path = next;
                                    }
                                } else {
                                    annotate(child.children, next);
                                }
                            }
                        };
                    std::vector<MIRDropPathStep> empty_path;
                    annotate(f.children, empty_path);
                }
                return f;
            }
        }
        if (elem != nullptr && n > 0 && n <= 64 &&
            destructor_symbol(elem) != MIR_INVALID_ID) {
            for (uint64_t i = 0; i < n; ++i) {
                MIRDropField child = build_drop_field(
                    chem::string_view{}, elem, depth + 1, frame_flags, slot,
                    flag_seq, array_flags
                );
                child.array_index = static_cast<uint32_t>(i);
                f.children.push_back(std::move(child));
            }
            if (!f.children.empty()) return f;
        }
    }
    if (depth < 32 && canon && canon->kind() == BaseTypeKind::Struct &&
        canon->as_struct_type_unsafe()->is_tuple) {
        for (auto* var : canon->as_struct_type_unsafe()->variables()) {
            if (!var || !var->known_type()) continue;
            if (!member_requires_dtor(var->known_type())) continue;
            f.children.push_back(
                build_drop_field(var->name, var->known_type(), depth + 1,
                                      frame_flags, slot, flag_seq, array_flags)
            );
        }
        if (!f.children.empty()) return f;
    }
    if (depth < 32 && canon && node && node->kind() == ASTNodeKind::StructDecl &&
        !canon->has_user_destructor()) {
        auto* sd = node->as_struct_def_unsafe();
        for (auto& inh : sd->inherited) {
            if (!member_requires_dtor(inh.type)) continue;
            auto* linked = inh.type->get_direct_linked_struct();
            if (!linked) continue;
            f.children.push_back(
                build_drop_field(linked->name_view(), inh.type, depth + 1,
                                      frame_flags, slot, flag_seq, array_flags)
            );
        }
        for (auto* var : sd->variables()) {
            if (!var || !var->known_type()) continue;
            if (!member_requires_dtor(var->known_type())) continue;
            f.children.push_back(
                build_drop_field(var->name, var->known_type(), depth + 1,
                                      frame_flags, slot, flag_seq, array_flags)
            );
        }
        if (!f.children.empty()) return f;
    }
    if (array_flags > 0) {
        if (frame_flags && slot != MIR_INVALID_ID && flag_seq != nullptr) {
            std::string fname("__chx_fdrop_arr_");
            fname += std::to_string(slot);
            fname += '_';
            fname += std::to_string((*flag_seq)++);
            f.frame_flag_array = module_.constants.add_string(
                MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
            f.frame_flag_count = array_flags;
            f.flag_count = array_flags;
        } else {
            f.flag_array = make_drop_flag_array(array_flags);
            f.flag_count = array_flags;
        }
    } else if (frame_flags) {
        if (slot != MIR_INVALID_ID && flag_seq != nullptr) {
            std::string fname("__chx_fdrop_");
            fname += std::to_string(slot);
            fname += '_';
            fname += std::to_string((*flag_seq)++);
            f.frame_flag = module_.constants.add_string(
                MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size())
            );
        }
    } else {
        f.flag = builder_->alloc_place(types_.bool_type(), MIRStorageClass::Local);
        if (f.flag != MIR_INVALID_ID) builder_->set_drop(f.flag, false);
    }
    return f;
}

void MIRLowerer::emit_dtor_ptr_cond(ValueId address, BaseType* type,
                                    MIRDropFlagRef flag) {
    if (type == nullptr || address == MIR_NULL) return;
    BaseType* canon = type->canonical();
    if (canon != nullptr && canon->kind() == BaseTypeKind::CapturingFunction) {
        type = const_cast<BaseType*>(
            canon->as_capturing_func_type_unsafe()->instance_type.getType()
        );
        if (type == nullptr) return;
    }
    const SymbolId dtor = destructor_symbol(type);
    if (dtor == MIR_INVALID_ID) return;
    const TypeId vt = types_.map(type);
    const TypeId ptrt = types_.pointer_type(vt, true);
    auto call = [&]() {
        MIROperand arg = MIROperand::value(address, ptrt);
        builder_->call_scalar(dtor, types_.void_type(), &arg, 1);
    };
    if (!flag.valid()) {
        call();
        return;
    }
    const ValueId fv = flag.place != MIR_INVALID_ID
                           ? builder_->load(flag.place, types_.bool_type())
                           : builder_->load_indirect(flag.address, types_.bool_type());
    const BlockId do_b = builder_->create_block();
    const BlockId end_b = builder_->create_block();
    builder_->cond_br(fv, do_b, end_b);
    builder_->set_block(do_b);
    call();
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

PlaceId MIRLowerer::make_drop_flag_array(uint64_t count) {
    if (count == 0 || count > 0xFFFFFFFFull) return MIR_INVALID_ID;
    const TypeId bool_array = types_.sized_array_type(
        types_.bool_type(), static_cast<uint32_t>(count)
    );
    const PlaceId flags = builder_->alloc_place(bool_array, MIRStorageClass::Local);
    set_flag_array(flags, count, false);
    return flags;
}

void MIRLowerer::set_flag_array(PlaceId flags, uint64_t count, bool value) {
    if (flags == MIR_INVALID_ID || count == 0) return;
    if (value) {
        const TypeId u8 = types_.char_type();
        const TypeId u64 = types_.u64_type();
        const ValueId byte = builder_->const_int(
            u8, module_.constants.add_int(u8, 1)
        );
        const ValueId size = builder_->const_int(
            u64, module_.constants.add_int(u64, count)
        );
        builder_->memset(flags, byte, size);
    } else {
        builder_->zero_init(flags);
    }
}

MIRLowerer::MIRDropFlagRef MIRLowerer::flag_array_ref(PlaceId flags,
                                                      uint64_t index) {
    if (flags == MIR_INVALID_ID) return {};
    const TypeId u32 = types_.u32_type();
    const ValueId idx = builder_->const_int(
        u32, module_.constants.add_int(u32, index)
    );
    return flag_array_ref_value(flags, idx);
}

MIRLowerer::MIRDropFlagRef MIRLowerer::flag_array_ref_value(PlaceId flags,
                                                            ValueId index) {
    MIRDropFlagRef out;
    if (flags == MIR_INVALID_ID || index == MIR_INVALID_ID) return out;
    out.address = builder_->index_addr(flags, index, types_.bool_type());
    return out;
}

void MIRLowerer::destroy_flag_array(ValueId array_ptr, BaseType* element_type,
                                    PlaceId flags, uint64_t count) {
    destroy_flag_array_from(array_ptr, element_type, flags, MIR_INVALID_ID,
                            count);
}

void MIRLowerer::destroy_flag_array_from(ValueId array_ptr,
                                         BaseType* element_type, PlaceId flags,
                                         ValueId base_index, uint64_t count) {
    if (array_ptr == MIR_NULL || element_type == nullptr ||
        flags == MIR_INVALID_ID || count == 0 ||
        builder_->current_block_terminated()) {
        return;
    }
    const TypeId et = types_.map(element_type);
    const TypeId eptr = types_.pointer_type(et, true);
    const ValueId base = builder_->cast(array_ptr, eptr);
    const TypeId u32 = types_.u32_type();
    const TypeId bool_t = types_.bool_type();
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const ConstantId sub_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Sub)
    );
    const ConstantId eq_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    // A runtime loop keeps the code size independent of the array length. The
    // index is a local (not a block argument) so the existing move-path data
    // flow does not need a phi for it.
    const PlaceId index_place = builder_->alloc_place(u32, MIRStorageClass::Local);
    builder_->store(index_place, builder_->const_int(
        u32, module_.constants.add_int(u32, count)
    ));
    const BlockId cond_b = builder_->create_block();
    const BlockId body_b = builder_->create_block();
    const BlockId end_b = builder_->create_block();
    builder_->br(cond_b);
    builder_->set_block(cond_b);
    const ValueId cur = builder_->load(index_place, u32);
    const ValueId zero = builder_->const_int(
        u32, module_.constants.add_int(u32, 0)
    );
    const ValueId done = builder_->compare(cur, zero, eq_op, bool_t);
    builder_->cond_br(done, end_b, body_b);
    builder_->set_block(body_b);
    const ValueId one = builder_->const_int(
        u32, module_.constants.add_int(u32, 1)
    );
    const ValueId next = builder_->binary(cur, one, sub_op, u32);
    builder_->store(index_place, next);
    const ValueId addr = builder_->index_addr_ptr(base, next, et);
    const ValueId flag_index =
        base_index == MIR_INVALID_ID
            ? next
            : builder_->binary(base_index, next, add_op, u32);
    MIRDropFlagRef flag = flag_array_ref_value(flags, flag_index);
    emit_dtor_ptr_cond(addr, element_type, flag);
    builder_->store_indirect(flag.address, false_value);
    builder_->br(cond_b);
    builder_->set_block(end_b);
}

ValueId MIRLowerer::flat_path_address(
        ValueId base, const std::vector<MIRDropPathStep>& path) {
    ValueId addr = base;
    const TypeId u32 = types_.u32_type();
    for (const auto& step : path) {
        if (step.type == nullptr) return MIR_NULL;
        const TypeId st = types_.map(step.type);
        if (step.array_index != MIR_INVALID_ID) {
            const ValueId idx = builder_->const_int(
                u32, module_.constants.add_int(u32, step.array_index)
            );
            addr = builder_->index_addr_ptr(addr, idx, st);
        } else if (!step.name.empty()) {
            const ConstantId fc = module_.constants.add_string(
                MIR_INVALID_ID, step.name.data(),
                static_cast<uint32_t>(step.name.size())
            );
            addr = builder_->field_addr_ptr(addr, fc, st);
        } else {
            return MIR_NULL;
        }
    }
    return addr;
}

void MIRLowerer::destroy_flat_leaf_array_from(
        ValueId array_ptr, BaseType* element_type,
        const std::vector<MIRDropPathStep>& path, BaseType* leaf_type,
        PlaceId flags, ValueId base_index, uint64_t count) {
    if (array_ptr == MIR_NULL || element_type == nullptr ||
        leaf_type == nullptr || flags == MIR_INVALID_ID || count == 0 ||
        builder_->current_block_terminated()) {
        return;
    }
    const TypeId et = types_.map(element_type);
    const TypeId eptr = types_.pointer_type(et, true);
    const ValueId base = builder_->cast(array_ptr, eptr);
    const TypeId u32 = types_.u32_type();
    const TypeId bool_t = types_.bool_type();
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const ConstantId sub_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Sub)
    );
    const ConstantId eq_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    const PlaceId index_place = builder_->alloc_place(u32, MIRStorageClass::Local);
    builder_->store(index_place, builder_->const_int(
        u32, module_.constants.add_int(u32, count)
    ));
    const BlockId cond_b = builder_->create_block();
    const BlockId body_b = builder_->create_block();
    const BlockId end_b = builder_->create_block();
    builder_->br(cond_b);
    builder_->set_block(cond_b);
    const ValueId cur = builder_->load(index_place, u32);
    const ValueId zero = builder_->const_int(
        u32, module_.constants.add_int(u32, 0)
    );
    const ValueId done = builder_->compare(cur, zero, eq_op, bool_t);
    builder_->cond_br(done, end_b, body_b);
    builder_->set_block(body_b);
    const ValueId one = builder_->const_int(
        u32, module_.constants.add_int(u32, 1)
    );
    const ValueId next = builder_->binary(cur, one, sub_op, u32);
    builder_->store(index_place, next);
    const ValueId elem_addr = builder_->index_addr_ptr(base, next, et);
    const ValueId leaf_addr = path.empty()
                                  ? elem_addr
                                  : flat_path_address(elem_addr, path);
    const ValueId flag_index =
        base_index == MIR_INVALID_ID
            ? next
            : builder_->binary(base_index, next, add_op, u32);
    MIRDropFlagRef flag = flag_array_ref_value(flags, flag_index);
    emit_dtor_ptr_cond(leaf_addr, leaf_type, flag);
    builder_->store_indirect(flag.address, false_value);
    builder_->br(cond_b);
    builder_->set_block(end_b);
}

bool MIRLowerer::can_build_element_template(BaseType* type, int depth) {
    if (type == nullptr || depth > 32) return false;
    BaseType* canon = type->canonical();
    if (canon == nullptr) return false;
    if (canon->kind() == BaseTypeKind::Array) {
        // A nested fixed array reuses the per-outer-element flag arrays: each
        // inner leaf gets its own outer-index flag array. Bounded inner arrays
        // keep the template tree finite; larger inner arrays still fall back.
        auto* array = canon->as_array_type_unsafe();
        BaseType* elem = const_cast<BaseType*>(array->elem_type.getType());
        const uint64_t count = array->get_array_size();
        if (elem == nullptr || count == 0) return false;
        return can_build_element_template(elem, depth + 1);
    }
    if (destructor_symbol(type) == MIR_INVALID_ID) return false;
    if (canon->has_user_destructor()) return true;
    ASTNode* node = canon->get_direct_linked_canonical_node();
    if (node != nullptr && node->kind() == ASTNodeKind::StructDecl) {
        auto* sd = node->as_struct_def_unsafe();
        for (auto& inh : sd->inherited) {
            if (!member_requires_dtor(inh.type)) continue;
            if (!can_build_element_template(inh.type, depth + 1)) return false;
        }
        for (auto* var : sd->variables()) {
            if (var == nullptr || !var->known_type()) continue;
            if (!member_requires_dtor(var->known_type())) continue;
            if (!can_build_element_template(
                    const_cast<BaseType*>(var->known_type()), depth + 1)) {
                return false;
            }
        }
        return true;
    }
    // Variants and unions carry a tag-aware whole-value destructor, so they
    // are safe template leaves.
    return true;
}

void MIRLowerer::set_drop_fields_at(std::vector<MIRDropField>& fields,
                                    ValueId elem_index, bool value) {
    if (elem_index == MIR_INVALID_ID) return;
    const TypeId bool_t = types_.bool_type();
    const ValueId flag_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, value)
    );
    for (auto& f : fields) {
        if (f.inner_count > 0 && f.flag_array != MIR_INVALID_ID) {
            const TypeId u32 = types_.u32_type();
            const ConstantId mul_op = module_.constants.add_int(
                MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul));
            const ValueId stride = builder_->const_int(
                u32, module_.constants.add_int(u32, f.inner_count));
            const ValueId base_index =
                builder_->binary(elem_index, stride, mul_op, u32);
            MIRDropFlagRef ref =
                flag_array_ref_value(f.flag_array, base_index);
            if (ref.address != MIR_INVALID_ID) {
                const TypeId u8 = types_.char_type();
                const TypeId u64 = types_.u64_type();
                const ValueId byte = builder_->const_int(
                    u8, module_.constants.add_int(u8, value ? 1 : 0));
                const ValueId size = builder_->const_int(
                    u64, module_.constants.add_int(u64, f.inner_count));
                builder_->memset_ptr(ref.address, byte, size);
            }
        } else if (f.flag_array != MIR_INVALID_ID) {
            MIRDropFlagRef ref = flag_array_ref_value(f.flag_array, elem_index);
            if (ref.address != MIR_INVALID_ID) {
                builder_->store_indirect(ref.address, flag_value);
            }
        }
        set_drop_fields_at(f.children, elem_index, value);
    }
}

void MIRLowerer::destroy_drop_fields_at(ValueId self_ptr,
                                        std::vector<MIRDropField>& fields,
                                        ValueId elem_index) {
    if (self_ptr == MIR_NULL || elem_index == MIR_INVALID_ID) return;
    const TypeId bool_t = types_.bool_type();
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    for (auto& f : fields) {
        if (builder_->current_block_terminated()) break;
        ValueId addr = self_ptr;
        if (!f.name.empty()) {
            const TypeId ft = types_.map(f.type);
            const ConstantId fc = module_.constants.add_string(
                MIR_INVALID_ID, f.name.data(), static_cast<uint32_t>(f.name.size())
            );
            addr = builder_->field_addr_ptr(self_ptr, fc, ft);
        } else if (f.array_index != MIR_INVALID_ID) {
            // A nested array inside a template element: self_ptr points at the
            // array subobject, so offset to the inner element before reading
            // its outer-index leaf flag.
            const TypeId et = types_.map(f.type);
            const TypeId eptr = types_.pointer_type(et, true);
            const ValueId base = builder_->cast(self_ptr, eptr);
            const ValueId index = builder_->const_int(
                types_.u32_type(),
                module_.constants.add_int(types_.u32_type(), f.array_index));
            addr = builder_->index_addr_ptr(base, index, et);
        }
        if (f.inner_count > 0 && f.flag_array != MIR_INVALID_ID) {
            BaseType* array_type = f.type;
            BaseType* array_canon =
                array_type != nullptr ? array_type->canonical() : nullptr;
            if (array_canon != nullptr &&
                array_canon->kind() == BaseTypeKind::Array) {
                const TypeId u32 = types_.u32_type();
                const ConstantId mul_op = module_.constants.add_int(
                    MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul));
                const ValueId stride = builder_->const_int(
                    u32, module_.constants.add_int(u32, f.inner_count));
                const ValueId base_index =
                    builder_->binary(elem_index, stride, mul_op, u32);
                destroy_flag_array_from(
                    addr, array_canon->as_array_type_unsafe()->elem_type,
                    f.flag_array, base_index, f.inner_count);
            } else if (f.flat_element_type != nullptr) {
                const TypeId u32 = types_.u32_type();
                const ConstantId mul_op = module_.constants.add_int(
                    MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul));
                const ValueId stride = builder_->const_int(
                    u32, module_.constants.add_int(u32, f.inner_count));
                const ValueId base_index =
                    builder_->binary(elem_index, stride, mul_op, u32);
                destroy_flat_leaf_array_from(
                    self_ptr, f.flat_element_type, f.flat_path, f.type,
                    f.flag_array, base_index, f.inner_count);
            }
        } else if (f.flag_array != MIR_INVALID_ID) {
            MIRDropFlagRef ref = flag_array_ref_value(f.flag_array, elem_index);
            emit_dtor_ptr_cond(addr, f.type, ref);
            builder_->store_indirect(ref.address, false_value);
        } else if (!f.children.empty()) {
            destroy_drop_fields_at(addr, f.children, elem_index);
        } else if (f.flag != MIR_INVALID_ID) {
            emit_dtor_ptr_cond(addr, f.type, MIRDropFlagRef{f.flag, MIR_INVALID_ID});
            builder_->set_drop(f.flag, false);
        }
    }
}

void MIRLowerer::destroy_array_template(ValueId array_ptr,
                                        BaseType* element_type,
                                        std::vector<MIRDropField>& fields,
                                        uint64_t count) {
    if (array_ptr == MIR_NULL || element_type == nullptr ||
        fields.empty() || count == 0 ||
        builder_->current_block_terminated()) {
        return;
    }
    const TypeId et = types_.map(element_type);
    const TypeId eptr = types_.pointer_type(et, true);
    const ValueId base = builder_->cast(array_ptr, eptr);
    const TypeId u32 = types_.u32_type();
    const TypeId bool_t = types_.bool_type();
    const ConstantId sub_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Sub)
    );
    const ConstantId eq_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const PlaceId index_place = builder_->alloc_place(u32, MIRStorageClass::Local);
    builder_->store(index_place, builder_->const_int(
        u32, module_.constants.add_int(u32, count)
    ));
    const BlockId cond_b = builder_->create_block();
    const BlockId body_b = builder_->create_block();
    const BlockId end_b = builder_->create_block();
    builder_->br(cond_b);
    builder_->set_block(cond_b);
    const ValueId cur = builder_->load(index_place, u32);
    const ValueId zero = builder_->const_int(
        u32, module_.constants.add_int(u32, 0)
    );
    const ValueId done = builder_->compare(cur, zero, eq_op, bool_t);
    builder_->cond_br(done, end_b, body_b);
    builder_->set_block(body_b);
    const ValueId one = builder_->const_int(
        u32, module_.constants.add_int(u32, 1)
    );
    const ValueId next = builder_->binary(cur, one, sub_op, u32);
    builder_->store(index_place, next);
    const ValueId addr = builder_->index_addr_ptr(base, next, et);
    destroy_drop_fields_at(addr, fields, next);
    builder_->br(cond_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_array_drop_fields(ValueId array_ptr,
                                           std::vector<MIRDropField>& elements,
                                           BaseType* element_type) {
    if (elements.empty() || element_type == nullptr) return;
    const TypeId et = types_.map(element_type);
    const TypeId eptr = types_.pointer_type(et, true);
    const ValueId base = builder_->cast(array_ptr, eptr);
    const TypeId ut = types_.u32_type();
    for (size_t i = elements.size(); i-- > 0;) {
        if (builder_->current_block_terminated()) break;
        MIRDropField& f = elements[i];
        const uint32_t index = f.array_index != MIR_INVALID_ID
                                   ? f.array_index
                                   : static_cast<uint32_t>(i);
        const ValueId idx = builder_->const_int(
            ut, module_.constants.add_int(ut, index)
        );
        const ValueId addr = builder_->index_addr_ptr(base, idx, et);
        if (f.element_template) {
            BaseType* row_canon = f.type ? f.type->canonical() : nullptr;
            if (row_canon != nullptr &&
                row_canon->kind() == BaseTypeKind::Array) {
                destroy_array_template(
                    addr, row_canon->as_array_type_unsafe()->elem_type,
                    f.children, f.array_count
                );
            }
        } else if (!f.children.empty()) {
            BaseType* field_canon = f.type ? f.type->canonical() : nullptr;
            if (field_canon != nullptr &&
                field_canon->kind() == BaseTypeKind::Array) {
                destroy_array_drop_fields(
                    addr, f.children,
                    field_canon->as_array_type_unsafe()->elem_type);
            } else {
                destroy_drop_fields(addr, f.children);
            }
        } else if (f.flag_array != MIR_INVALID_ID) {
            BaseType* canon = f.type ? f.type->canonical() : nullptr;
            if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
                destroy_flag_array(
                    addr, canon->as_array_type_unsafe()->elem_type,
                    f.flag_array, f.flag_count
                );
            }
        } else if (f.flag != MIR_INVALID_ID) {
            emit_dtor_ptr_cond(addr, f.type, MIRDropFlagRef{f.flag, MIR_INVALID_ID});
            builder_->set_drop(f.flag, false);
        }
    }
}

void MIRLowerer::destroy_runtime_array_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId index) {
    if (address == MIR_NULL || rows.empty() || index == MIR_INVALID_ID) return;
    uint64_t max_index = 0;
    for (const MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) return;
        if (row.array_index > max_index) max_index = row.array_index;
    }
    if (max_index + 1 != rows.size()) return;
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId index_u64 = builder_->cast(index, u64);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    emit_abort_unless(builder_->compare(index_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.children.empty()) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        const ValueId cond = builder_->compare(
            index, row_index, eq, bool_t
        );
        builder_->cond_br(cond, match_b, next_b);
        builder_->set_block(match_b);
        destroy_drop_fields(address, row.children);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_runtime_array_element(
        std::vector<MIRDropField>& rows, ValueId index, bool value) {
    if (rows.empty() || index == MIR_INVALID_ID) return;
    uint64_t max_index = 0;
    for (const MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) return;
        if (row.array_index > max_index) max_index = row.array_index;
    }
    if (max_index + 1 != rows.size()) return;
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId index_u64 = builder_->cast(index, u64);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    emit_abort_unless(builder_->compare(index_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.children.empty()) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        const ValueId cond = builder_->compare(
            index, row_index, eq, bool_t
        );
        builder_->cond_br(cond, match_b, next_b);
        builder_->set_block(match_b);
        set_drop_fields(row.children, value);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_runtime_two_dimensional_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId inner,
        bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId inner_u64 = builder_->cast(inner, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.element_template) {
            const ValueId inner_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.array_count)
            );
            emit_abort_unless(
                builder_->compare(inner_u64, inner_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            set_drop_fields_at(row.children, inner32, value);
        } else if (!row.children.empty()) {
            const ValueId inner_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.children.size())
            );
            emit_abort_unless(
                builder_->compare(inner_u64, inner_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId inner_end = builder_->create_block();
            for (MIRDropField& child : row.children) {
                if (child.array_index == MIR_INVALID_ID) continue;
                const BlockId child_b = builder_->create_block();
                const BlockId child_next = builder_->create_block();
                const ValueId child_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, child.array_index)
                );
                builder_->cond_br(
                    builder_->compare(inner32, child_index, eq, bool_t),
                    child_b, child_next
                );
                builder_->set_block(child_b);
                set_drop_fields(child.children, value);
                if (!builder_->current_block_terminated()) {
                    builder_->br(inner_end);
                }
                builder_->set_block(child_next);
            }
            if (!builder_->current_block_terminated()) builder_->br(inner_end);
            builder_->set_block(inner_end);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_runtime_two_dimensional_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId inner) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer_u64 = builder_->cast(outer, u64);
    const ValueId inner_u64 = builder_->cast(inner, u64);
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t), match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.element_template) {
            const ValueId inner_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.array_count)
            );
            emit_abort_unless(
                builder_->compare(inner_u64, inner_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            destroy_drop_fields_at(address, row.children, inner32);
        } else if (!row.children.empty()) {
            const ValueId inner_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.children.size())
            );
            emit_abort_unless(
                builder_->compare(inner_u64, inner_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId inner_end = builder_->create_block();
            for (MIRDropField& child : row.children) {
                if (child.array_index == MIR_INVALID_ID) continue;
                const BlockId child_b = builder_->create_block();
                const BlockId child_next = builder_->create_block();
                const ValueId child_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, child.array_index)
                );
                builder_->cond_br(
                    builder_->compare(inner32, child_index, eq, bool_t),
                    child_b, child_next
                );
                builder_->set_block(child_b);
                destroy_drop_fields(address, child.children);
                if (!builder_->current_block_terminated()) {
                    builder_->br(inner_end);
                }
                builder_->set_block(child_next);
            }
            if (!builder_->current_block_terminated()) builder_->br(inner_end);
            builder_->set_block(inner_end);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_runtime_outer_template_element(
        std::vector<MIRDropField>& rows, ValueId outer, ValueId inner,
        bool value) {
    if (rows.empty() || outer == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner_u64 = builder_->cast(inner, u64);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(inner_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& child : rows) {
        if (child.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId child_index = builder_->const_int(
            u32, module_.constants.add_int(u32, child.array_index)
        );
        builder_->cond_br(
            builder_->compare(inner32, child_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        set_drop_fields_at(child.children, outer32, value);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::destroy_runtime_outer_template_element(
        ValueId address, std::vector<MIRDropField>& rows, ValueId outer,
        ValueId inner) {
    if (address == MIR_NULL || rows.empty() || outer == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner_u64 = builder_->cast(inner, u64);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(inner_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    for (MIRDropField& child : rows) {
        if (child.array_index == MIR_INVALID_ID) continue;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId child_index = builder_->const_int(
            u32, module_.constants.add_int(u32, child.array_index)
        );
        builder_->cond_br(
            builder_->compare(inner32, child_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        destroy_drop_fields_at(address, child.children, outer32);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
}

void MIRLowerer::set_flat_template_element(
        std::vector<MIRDropField>& fields, ValueId outer, ValueId inner,
        uint64_t inner_count, bool value) {
    if (fields.empty() || outer == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID || inner_count == 0) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId mul_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    const ValueId stride = builder_->const_int(
        u32, module_.constants.add_int(u32, inner_count)
    );
    const ValueId base = builder_->binary(outer32, stride, mul_op, u32);
    const ValueId flat = builder_->binary(base, inner32, add_op, u32);
    std::function<void(std::vector<MIRDropField>&)> set_fields =
        [&](std::vector<MIRDropField>& group) {
            for (auto& field : group) {
                if (field.flag_array != MIR_INVALID_ID) {
                    MIRDropFlagRef ref =
                        flag_array_ref_value(field.flag_array, flat);
                    if (ref.valid()) {
                        builder_->store_indirect(
                            ref.address,
                            builder_->const_bool(
                                bool_t, module_.constants.add_bool(
                                    bool_t, value
                                )
                            )
                        );
                    }
                } else if (field.flag != MIR_INVALID_ID) {
                    builder_->set_drop(field.flag, value);
                }
                set_fields(field.children);
            }
        };
    set_fields(fields);
}

void MIRLowerer::destroy_flat_template_element(
        ValueId address, std::vector<MIRDropField>& fields, ValueId outer,
        ValueId inner, uint64_t inner_count) {
    if (address == MIR_NULL || fields.empty() || outer == MIR_INVALID_ID ||
        inner == MIR_INVALID_ID || inner_count == 0) {
        return;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const ValueId outer32 = builder_->cast(outer, u32);
    const ValueId inner32 = builder_->cast(inner, u32);
    const ConstantId mul_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    const ValueId stride = builder_->const_int(
        u32, module_.constants.add_int(u32, inner_count)
    );
    const ValueId base = builder_->binary(outer32, stride, mul_op, u32);
    const ValueId flat = builder_->binary(base, inner32, add_op, u32);
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    std::function<void(ValueId, std::vector<MIRDropField>&)> destroy_fields =
        [&](ValueId self_ptr, std::vector<MIRDropField>& group) {
            for (auto& field : group) {
                ValueId addr = self_ptr;
                if (field.flat_element_type != nullptr) {
                    addr = flat_path_address(self_ptr, field.flat_path);
                } else if (!field.name.empty()) {
                    const TypeId ft = types_.map(field.type);
                    const ConstantId fc = module_.constants.add_string(
                        MIR_INVALID_ID, field.name.data(),
                        static_cast<uint32_t>(field.name.size())
                    );
                    addr = builder_->field_addr_ptr(self_ptr, fc, ft);
                }
                if (field.flag_array != MIR_INVALID_ID) {
                    MIRDropFlagRef ref =
                        flag_array_ref_value(field.flag_array, flat);
                    emit_dtor_ptr_cond(addr, field.type, ref);
                    if (ref.valid()) {
                        builder_->store_indirect(ref.address, false_value);
                    }
                } else if (!field.children.empty()) {
                    destroy_fields(addr, field.children);
                } else if (field.flag != MIR_INVALID_ID) {
                    emit_dtor_ptr_cond(
                        addr, field.type,
                        MIRDropFlagRef{field.flag, MIR_INVALID_ID}
                    );
                    builder_->set_drop(field.flag, false);
                }
            }
        };
    destroy_fields(address, fields);
}

void MIRLowerer::destroy_drop_fields(ValueId self_ptr,
                                     std::vector<MIRDropField>& fields) {
    for (auto& f : fields) {
        if (builder_->current_block_terminated()) break;
        ValueId faddr = self_ptr;
        if (!f.name.empty()) {
            const TypeId ft = types_.map(f.type);
            const ConstantId fc = module_.constants.add_string(
                MIR_INVALID_ID, f.name.data(),
                static_cast<uint32_t>(f.name.size())
            );
            faddr = builder_->field_addr_ptr(self_ptr, fc, ft);
        } else if (f.array_index != MIR_INVALID_ID) {
            // Expanded array rows carry an index, not a field name. Offset to
            // the row before destroying its template/children/flags.
            const TypeId ft = types_.map(f.type);
            const TypeId eptr = types_.pointer_type(ft, true);
            const ValueId base = builder_->cast(self_ptr, eptr);
            const TypeId u32 = types_.u32_type();
            const ValueId index = builder_->const_int(
                u32, module_.constants.add_int(u32, f.array_index)
            );
            faddr = builder_->index_addr_ptr(base, index, ft);
        }
        if (f.element_template) {
            BaseType* canon = f.type ? f.type->canonical() : nullptr;
            if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
                destroy_array_template(
                    faddr, canon->as_array_type_unsafe()->elem_type,
                    f.children, f.array_count
                );
            }
        } else if (f.flag_array != MIR_INVALID_ID) {
            BaseType* canon = f.type ? f.type->canonical() : nullptr;
            if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
                destroy_flag_array(
                    faddr, canon->as_array_type_unsafe()->elem_type,
                    f.flag_array, f.flag_count
                );
            }
        } else if (!f.children.empty()) {
            BaseType* canon = f.type ? f.type->canonical() : nullptr;
            if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
                destroy_array_drop_fields(
                    faddr, f.children, canon->as_array_type_unsafe()->elem_type
                );
            } else {
                destroy_drop_fields(faddr, f.children);
            }
        } else if (f.flag != MIR_INVALID_ID) {
            emit_dtor_ptr_cond(faddr, f.type, MIRDropFlagRef{f.flag, MIR_INVALID_ID});
            builder_->set_drop(f.flag, false);
        }
    }
}

void MIRLowerer::set_drop_fields(std::vector<MIRDropField>& fields, bool value) {
    for (auto& f : fields) {
        if (f.flag_array != MIR_INVALID_ID) {
            set_flag_array(f.flag_array, f.flag_count, value);
        } else if (f.flag != MIR_INVALID_ID) {
            builder_->set_drop(f.flag, value);
        }
        set_drop_fields(f.children, value);
    }
}

MIRLowerer::MIRDestructible* MIRLowerer::pattern_payload_slot(
        ASTNode* owner, VariantMemberParam* param) {
    if (owner == nullptr || param == nullptr) return nullptr;
    for (auto& d : destructibles_) {
        if (d.pattern_owner == owner && d.pattern_param == param) return &d;
    }
    return nullptr;
}

MIRLowerer::MIRDestructible* MIRLowerer::find_destructible(PlaceId place) {
    if (place == MIR_INVALID_ID) return nullptr;
    for (auto& d : destructibles_) {
        if (d.place == place) return &d;
    }
    return nullptr;
}

MIRLowerer::MIRDropField* MIRLowerer::drop_field_for_path(
        PlaceId place, const std::vector<std::string>& path) {
    if (path.empty()) return nullptr;
    for (auto& d : destructibles_) {
        if (d.place != place) continue;
        std::vector<MIRDropField>* list = &d.fields;
        MIRDropField* node = nullptr;
        for (const std::string& name : path) {
            node = nullptr;
            const chem::string_view key(name.data(), name.size());
            for (auto& f : *list) {
                if (f.name == key) {
                    node = &f;
                    break;
                }
            }
            if (!node) return nullptr;
            list = &node->children;
        }
        return node;
    }
    return nullptr;
}

namespace {
// The pattern-bound node at the root of a member chain (`h` in `h.items`):
// a PatternMatchId for `var Some(h) = ...` / `if(var Some(h) = ...)`, or a
// VariantCaseVariable for a `switch` arm. Null when the chain is not rooted in
// a pattern binding.
ASTNode* pattern_root_binding(Value* value) {
    Value* t = value;
    for (int guard = 0; guard < 8 && t; ++guard) {
        if (t->val_kind() == ValueKind::AccessChain) {
            auto* c = t->as_access_chain_unsafe();
            if (c->values.empty()) return nullptr;
            t = c->values[0];
            continue;
        }
        if (t->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(t);
            if (u->getValue()) { t = u->getValue(); continue; }
            return nullptr;
        }
        break;
    }
    if (!t || t->val_kind() != ValueKind::Identifier) return nullptr;
    ASTNode* linked = t->as_identifier_unsafe()->linked;
    if (!linked) return nullptr;
    if (linked->kind() == ASTNodeKind::PatternMatchId) {
        auto* pid = linked->as_patt_match_id_unsafe();
        if (!pid->matchExpr || !pid->matchExpr->member || !pid->member_param) {
            return nullptr;
        }
        return linked;
    }
    if (linked->kind() == ASTNodeKind::VariantCaseVariable) {
        auto* vcv = linked->as_variant_case_var_unsafe();
        if (!vcv->member_param) return nullptr;
        return linked;
    }
    return nullptr;
}

VariantMemberParam* binding_param(ASTNode* binding) {
    if (!binding) return nullptr;
    if (binding->kind() == ASTNodeKind::PatternMatchId) {
        return binding->as_patt_match_id_unsafe()->member_param;
    }
    if (binding->kind() == ASTNodeKind::VariantCaseVariable) {
        return binding->as_variant_case_var_unsafe()->member_param;
    }
    return nullptr;
}

chem::string_view binding_name(ASTNode* binding) {
    if (!binding) return chem::string_view();
    if (binding->kind() == ASTNodeKind::PatternMatchId) {
        return binding->as_patt_match_id_unsafe()->identifier;
    }
    if (binding->kind() == ASTNodeKind::VariantCaseVariable) {
        return binding->as_variant_case_var_unsafe()->name;
    }
    return chem::string_view();
}
} // namespace

bool MIRLowerer::materialize_pattern_payload(ASTNode* binding,
                                             PlaceId variant_place,
                                             PlaceId& root_place,
                                             std::string& error) {
    root_place = MIR_INVALID_ID;
    if (!binding) return false;
    // A binding is rebound once: every later move of a field goes through the
    // reserved payload slot, whose flags track the fields individually.
    const PlaceId bound = place_for_linked(binding);
    if (bound != MIR_INVALID_ID) {
        root_place = bound;
        return true;
    }
    VariantMember* member = nullptr;
    std::vector<ASTNode*> identifiers;
    if (binding->kind() == ASTNodeKind::PatternMatchId) {
        PatternMatchExpr* pm = binding->as_patt_match_id_unsafe()->matchExpr;
        if (!pm || !pm->member) return false;
        member = pm->member;
        for (PatternMatchIdentifier* other : pm->param_names) {
            if (other != nullptr) identifiers.push_back(other);
        }
    } else if (binding->kind() == ASTNodeKind::VariantCaseVariable) {
        auto* vcv = binding->as_variant_case_var_unsafe();
        member = vcv->member_param ? vcv->member_param->parent() : nullptr;
        SwitchStatement* sw = vcv->parent();
        if (sw != nullptr) {
            for (auto& c : sw->cases) {
                if (!c.first || c.first->val_kind() != ValueKind::VariantCase) continue;
                auto* vc = c.first->as_variant_case_unsafe();
                if (vc->member != member) continue;
                for (VariantCaseVariable* other : vc->identifier_list) {
                    if (other != nullptr) identifiers.push_back(other);
                }
                break;
            }
        }
        if (identifiers.empty()) identifiers.push_back(binding);
    } else {
        return false;
    }
    if (member == nullptr) return false;
    // The materialized locals are ordinary poll-function places, but the async
    // plan only spills the named slots it knows about - they would not survive
    // an await. Refuse instead of losing the payload across a suspension; moving
    // the payload into a named local first goes through the normal slot plan.
    if (async_) {
        error = "SAFE-MOVE-004: cannot move a field out of a pattern-bound "
                "payload inside an async function; move the payload into a "
                "local first (`var p = h`)";
        return false;
    }
    // The slots were reserved where the pattern binding lives, so they outlive
    // every nested block. Validate the whole binding before emitting anything.
    ASTNode* owner = identifiers.front();
    for (auto& entry : member->values) {
        const VariantMemberParam* param = entry.second;
        if (!param || destructor_symbol(param->type) == MIR_INVALID_ID) continue;
        if (pattern_payload_slot(owner, entry.second) == nullptr) {
            error = "SAFE-MOVE-004: cannot move a field out of a pattern-bound "
                    "payload whose source variant is not an owned local; move "
                    "the variant into a local first";
            return false;
        }
    }
    // The variant no longer owns the payload: clear its drop flag (and any
    // earlier payload taken from it) before arming the slots below.
    mark_moved(variant_place);
    cancel_stmt_temp(variant_place);
    for (size_t i = 0; i < call_temps_.size(); ++i) {
        if (call_temps_[i].first == variant_place) {
            call_temps_.erase(call_temps_.begin() + static_cast<long>(i));
            break;
        }
    }
    for (auto& entry : member->values) {
        VariantMemberParam* param = entry.second;
        if (!param || destructor_symbol(param->type) == MIR_INVALID_ID) continue;
        MIRDestructible* slot = pattern_payload_slot(owner, param);
        const TypeId pt = types_.map(param->type);
        std::string fname(member->name.data(), member->name.size());
        fname.push_back('.');
        fname.append(param->name.data(), param->name.size());
        const ConstantId fc = module_.constants.add_string(
            MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
        const ValueId addr = builder_->field_addr(variant_place, fc, pt);
        builder_->copy_ptr_to_place(slot->place, addr);
        builder_->set_drop(slot->flag, true);
        set_drop_fields(slot->fields, true);
        for (ASTNode* other : identifiers) {
            if (binding_param(other) != param) continue;
            bind(other, slot->place);
            const chem::string_view name = binding_name(other);
            if (!name.empty()) bind_name(name, slot->place);
            if (other == binding) root_place = slot->place;
        }
    }
    return root_place != MIR_INVALID_ID;
}

void MIRLowerer::reserve_pattern_payload(ASTNode* owner, PlaceId variant_place,
                                         VariantMember* member) {
    if (owner == nullptr || member == nullptr) return;
    // In an async function the slot and its flag would be poll-function locals
    // that do not survive a suspension, while the drop runs after the await.
    // Moving out of a pattern payload is rejected there anyway
    // (materialize_pattern_payload), so reserve nothing.
    if (async_) return;
    for (auto& entry : member->values) {
        VariantMemberParam* param = entry.second;
        if (!param || !param->type) continue;
        if (destructor_symbol(param->type) == MIR_INVALID_ID) continue;
        if (pattern_payload_slot(owner, param) != nullptr) continue;
        const TypeId pt = types_.map(param->type);
        if (pt == MIR_INVALID_ID) continue;
        const PlaceId place = builder_->alloc_place(pt, MIRStorageClass::Local);
        if (place == MIR_INVALID_ID) return;
        builder_->storage_live(place);
        const size_t before = destructibles_.size();
        register_destructible(place, param->type, false);
        if (destructibles_.size() == before) continue;
        MIRDestructible& slot = destructibles_.back();
        slot.pattern_owner = owner;
        slot.pattern_param = param;
        slot.pattern_source = variant_place;
        // The root flag was initialized by register_destructible(false); the
        // per-field flags are read by the scope drop, so initialize them too.
        set_drop_fields(slot.fields, false);
    }
}

MIRExprResult MIRLowerer::payload_field_address(
        PlaceId payload, const std::vector<std::string>& path,
        BaseType* leaf_type, std::string& error) {
    MIRDestructible* d = find_destructible(payload);
    if (d == nullptr || path.empty()) {
        error = "SAFE-MOVE-004: cannot resolve the moved field of a "
                "destructured payload";
        return MIRExprResult::error();
    }
    std::vector<MIRDropField>* list = &d->fields;
    ValueId cur = MIR_INVALID_ID;
    for (const std::string& name : path) {
        MIRDropField* node = nullptr;
        const chem::string_view key(name.data(), name.size());
        for (auto& f : *list) {
            if (f.name == key) {
                node = &f;
                break;
            }
        }
        if (node == nullptr || node->type == nullptr) {
            error = "SAFE-MOVE-004: cannot resolve the moved field of a "
                    "destructured payload";
            return MIRExprResult::error();
        }
        const TypeId nt = types_.map(node->type);
        const ConstantId fc = module_.constants.add_string(
            MIR_INVALID_ID, name.data(), static_cast<uint32_t>(name.size()));
        cur = cur == MIR_INVALID_ID ? builder_->field_addr(payload, fc, nt)
                                    : builder_->field_addr_ptr(cur, fc, nt);
        list = &node->children;
    }
    const TypeId lt = leaf_type != nullptr ? types_.map(leaf_type) : MIR_INVALID_ID;
    return MIRExprResult::address(cur, lt);
}

static PlaceId address_root_place(const MIRFunction& fn, ValueId value) {
    for (int guard = 0; guard < 8; ++guard) {
        if (value == MIR_INVALID_ID || value >= fn.values.size()) return MIR_INVALID_ID;
        const MIRValueDef& def = fn.values[value];
        if (def.def_inst == MIR_INVALID_ID || def.def_inst >= fn.instructions.size()) {
            return MIR_INVALID_ID;
        }
        const MIRInstruction& inst = fn.instructions[def.def_inst];
        if (inst.opcode() != MIROpcode::FieldAddr &&
            inst.opcode() != MIROpcode::IndexAddr &&
            inst.opcode() != MIROpcode::Cast) {
            return MIR_INVALID_ID;
        }
        if (inst.operand_count == 0) return MIR_INVALID_ID;
        const MIROperand& base = fn.operands[inst.operand_offset];
        if (base.kind() == MIROperandKind::Place) return base.id;
        if (base.kind() != MIROperandKind::Value) return MIR_INVALID_ID;
        value = base.id;
    }
    return MIR_INVALID_ID;
}

bool MIRLowerer::field_move_target(Value* value, PlaceId& base,
                                    std::vector<std::string>& path,
                                    BaseType*& field_type,
                                    std::string& error,
                                    MIRExprResult address,
                                    BaseType** base_type_out) {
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
    if (!t || t->val_kind() != ValueKind::AccessChain) return false;
    auto* chain = t->as_access_chain_unsafe();
    if (chain->values.size() < 2) return false;
    Value* b = chain->values[0];
    for (int guard = 0; guard < 4 && b; ++guard) {
        if (b->val_kind() == ValueKind::AccessChain) {
            auto* c = b->as_access_chain_unsafe();
            if (c->values.size() == 1) { b = c->values[0]; continue; }
            break;
        }
        if (b->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(b);
            if (u->getValue()) { b = u->getValue(); continue; }
            break;
        }
        break;
    }
    if (!b) return false;
    if (base_type_out != nullptr) *base_type_out = b->getType();
    if (b->val_kind() == ValueKind::Identifier) {
        auto* bid = b->as_identifier_unsafe();
        base = place_for_linked(bid->linked);
        if (base == MIR_INVALID_ID) base = place_for_name(bid->value);
    }
    if (base == MIR_INVALID_ID && address.kind == MIRExprKind::Address) {
        // A temporary/expression base (`make().field`) has no identifier place,
        // and neither has a pattern-bound payload: `h` in `h.items` aliases a
        // field of the source variant instead of owning a place of its own.
        // Recover the materialized root from the lowered field address.
        base = address_root_place(builder_->function(), static_cast<ValueId>(address.id));
    }
    if (base == MIR_INVALID_ID) return false;
    path.clear();
    for (size_t i = 1; i < chain->values.size(); ++i) {
        if (chain->values[i]->val_kind() == ValueKind::IndexOperator) {
            // Array elements are deliberately rejected by the front end for
            // destructible types; moving the whole array is a field move.
            return false;
        }
        std::string fname;
        if (!member_field_path(chain->values[i - 1], chain->values[i], fname, error)) {
            return false;
        }
        // Inherited members arrive as `Base.field`; the drop tree stores the
        // base name and its child separately.
        size_t start = 0;
        while (start <= fname.size()) {
            const size_t dot = fname.find('.', start);
            const size_t end = dot == std::string::npos ? fname.size() : dot;
            if (end > start) path.emplace_back(fname.substr(start, end - start));
            if (dot == std::string::npos) break;
            start = dot + 1;
        }
    }
    field_type = chain->values.back()->getType();
    return !path.empty();
}

bool MIRLowerer::array_element_move_target(Value* value, PlaceId& base,
                                           uint64_t& index,
                                           BaseType*& element_type,
                                           std::vector<std::string>& path,
                                           BaseType*& aggregate_type,
                                           MIRExprResult address,
                                           std::string& error,
                                           ValueId& dynamic_index) {
    path.clear();
    aggregate_type = nullptr;
    dynamic_index = MIR_INVALID_ID;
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
    if (!t || t->val_kind() != ValueKind::IndexOperator) return false;
    auto* io = t->as_index_op_unsafe();
    if (!io->idx) return false;
    Value* b = io->parent_val;
    for (int guard = 0; guard < 4 && b; ++guard) {
        if (b->val_kind() == ValueKind::AccessChain) {
            auto* c = b->as_access_chain_unsafe();
            if (c->values.size() == 1) { b = c->values[0]; continue; }
            break;
        }
        if (b->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(b);
            if (u->getValue()) { b = u->getValue(); continue; }
            break;
        }
        break;
    }
    if (!b) return false;
    BaseType* array_type = b->getType();
    Value* root = b;
    for (int guard = 0; guard < 4 && root; ++guard) {
        if (root->val_kind() == ValueKind::AccessChain) {
            root = root->as_access_chain_unsafe()->values[0];
            continue;
        }
        if (root->val_kind() == ValueKind::UnsafeValue) {
            root = static_cast<UnsafeValue*>(root)->getValue();
            continue;
        }
        break;
    }
    if (b->val_kind() == ValueKind::Identifier) {
        BaseType* base_canonical = array_type ? array_type->canonical() : nullptr;
        if (base_canonical == nullptr ||
            base_canonical->kind() != BaseTypeKind::Array ||
            !base_canonical->as_array_type_unsafe()->has_array_size()) {
            return false;
        }
        auto* bid = b->as_identifier_unsafe();
        base = place_for_linked(bid->linked);
        if (base == MIR_INVALID_ID) base = place_for_name(bid->value);
        aggregate_type = root ? root->getType() : nullptr;
    } else {
        if (address.kind != MIRExprKind::Address) return false;
        if (b->val_kind() == ValueKind::AccessChain) {
            // A fixed-array field (`s.items[CONST]` or `make().items[CONST]`):
            // reuse the field resolver for the array and keep its field path.
            BaseType* field_type = nullptr;
            if (!field_move_target(b, base, path, field_type, error, address,
                                   &aggregate_type)) {
                return false;
            }
            array_type = field_type;
        } else {
            base = address_root_place(builder_->function(),
                                      static_cast<ValueId>(address.id));
            aggregate_type = root ? root->getType() : nullptr;
        }
        BaseType* base_canonical = array_type ? array_type->canonical() : nullptr;
        if (base_canonical == nullptr ||
            base_canonical->kind() != BaseTypeKind::Array ||
            !base_canonical->as_array_type_unsafe()->has_array_size()) {
            return false;
        }
    }
    if (base == MIR_INVALID_ID) return false;
    if (base < builder_->function().places.size()) {
        const auto storage = static_cast<MIRStorageClass>(
            builder_->function().places[base].storage_class
        );
        if (storage != MIRStorageClass::Local &&
            storage != MIRStorageClass::FrameField &&
            storage != MIRStorageClass::FramePtr &&
            storage != MIRStorageClass::Temporary) {
            return false;
        }
    }
    if (io->idx->val_kind() == ValueKind::IntN) {
        index = io->idx->as_int_num_value_unsafe()->get_num_value();
    } else {
        dynamic_index = address.index_value;
        if (dynamic_index == MIR_INVALID_ID) return false;
    }
    element_type = io->getType();
    return element_type != nullptr;
}

void MIRLowerer::clear_element_drop_flag(const MIRDropElementRef& ref) {
    if (ref.runtime_three_inner_template && ref.runtime_rows != nullptr &&
        ref.runtime_indices.size() == 3) {
        set_three_inner_template_element(
            *ref.runtime_rows, ref.runtime_indices[0],
            ref.runtime_indices[1], ref.runtime_indices[2], false
        );
    }
    if (ref.runtime_three_middle_template && ref.runtime_rows != nullptr &&
        ref.runtime_indices.size() == 3) {
        set_three_middle_template_element(
            *ref.runtime_rows, ref.runtime_indices[0],
            ref.runtime_indices[1], ref.runtime_indices[2], false
        );
    }
    if (ref.runtime_three_outer_template && ref.runtime_rows != nullptr &&
        ref.runtime_indices.size() == 3) {
        set_three_outer_template_element(
            *ref.runtime_rows, ref.runtime_indices[0],
            ref.runtime_indices[1], ref.runtime_indices[2], false
        );
    }
    if (ref.runtime_tree && ref.runtime_rows != nullptr) {
        set_runtime_tree_element(
            *ref.runtime_rows, ref.runtime_indices, false
        );
    }
    if (ref.dynamic_three_indices && ref.runtime_rows != nullptr) {
        set_three_dynamic_element(
            *ref.runtime_rows, ref.dynamic_outer, ref.dynamic_middle_value,
            ref.dynamic_index, false
        );
    }
    if (ref.dynamic_constant_dynamic && ref.runtime_rows != nullptr) {
        set_dynamic_constant_dynamic_element(
            *ref.runtime_rows, ref.dynamic_middle, ref.dynamic_outer,
            ref.dynamic_index, false
        );
    }
    if (ref.flat_template) {
        const TypeId u32 = types_.u32_type();
        ValueId outer = ref.dynamic_outer;
        ValueId inner = ref.dynamic_index;
        if (outer == MIR_INVALID_ID && ref.template_flag_index_const != MIR_INVALID_ID) {
            outer = builder_->const_int(
                u32, module_.constants.add_int(
                    u32, ref.template_flag_index_const
                )
            );
        }
        if (inner == MIR_INVALID_ID) {
            inner = builder_->const_int(
                u32, module_.constants.add_int(u32, ref.index)
            );
        }
        if (ref.template_node != nullptr) {
            set_flat_template_element(
                ref.template_node->children, outer, inner,
                ref.flat_inner_count, false
            );
        }
    }
    if (ref.runtime_rows != nullptr) {
        if (ref.outer_indexed) {
            set_runtime_outer_template_element(
                *ref.runtime_rows, ref.dynamic_outer, ref.dynamic_index, false
            );
        } else if (ref.dynamic_outer != MIR_INVALID_ID) {
            set_runtime_two_dimensional_element(
                *ref.runtime_rows, ref.dynamic_outer, ref.dynamic_index, false
            );
        } else {
            set_runtime_array_element(
                *ref.runtime_rows, ref.dynamic_index, false
            );
        }
    }
    if (ref.flag.place != MIR_INVALID_ID) {
        builder_->set_drop(ref.flag.place, false);
    } else if (ref.flag.address != MIR_INVALID_ID) {
        const TypeId bool_t = types_.bool_type();
        const ValueId flag = builder_->const_bool(
            bool_t, module_.constants.add_bool(bool_t, false)
        );
        builder_->store_indirect(ref.flag.address, flag);
    }
    if (ref.template_node != nullptr) {
        if (ref.whole_children) {
            set_drop_fields(ref.template_node->children, false);
        } else if (ref.template_flag_index_const != MIR_INVALID_ID) {
            const TypeId u32 = types_.u32_type();
            const ValueId index = builder_->const_int(
                u32, module_.constants.add_int(
                    u32, ref.template_flag_index_const
                )
            );
            set_drop_fields_at(ref.template_node->children, index, false);
        } else if (ref.dynamic_index != MIR_INVALID_ID) {
            set_drop_fields_at(ref.template_node->children, ref.dynamic_index, false);
        } else {
            const TypeId u32 = types_.u32_type();
            const ValueId index = builder_->const_int(
                u32, module_.constants.add_int(u32, ref.template_index)
            );
            set_drop_fields_at(ref.template_node->children, index, false);
        }
    }
    if (ref.flag_array != MIR_INVALID_ID) {
        set_flag_array(ref.flag_array, ref.flag_count, false);
    }
}

bool MIRLowerer::emit_dynamic_element_read_check(
        Value* value, MIRExprResult address, bool constant_check,
        bool& checked, std::string& error) {
    checked = false;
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
    if (t == nullptr || t->val_kind() != ValueKind::IndexOperator) return true;
    auto* io = t->as_index_op_unsafe();
    if (io->idx == nullptr || io->parent_val == nullptr) return true;
    BaseType* parent_type = io->parent_val->getType();
    BaseType* parent_canonical =
        parent_type ? parent_type->canonical() : nullptr;
    BaseType* element_type = io->getType();
    BaseType* element_canonical =
        element_type ? element_type->canonical() : nullptr;
    const bool destructible_element =
        element_type != nullptr &&
        (destructor_symbol(element_type) != MIR_INVALID_ID ||
         (element_canonical != nullptr &&
          element_canonical->requires_destructor()));
    const bool destructible_array =
        parent_canonical != nullptr &&
        parent_canonical->kind() == BaseTypeKind::Array &&
        parent_canonical->as_array_type_unsafe()->has_array_size() &&
        destructible_element;
    if (!destructible_array) return true;

    PlaceId base = MIR_INVALID_ID;
    uint64_t index = 0;
    BaseType* moved_type = nullptr;
    BaseType* aggregate_type = nullptr;
    std::vector<std::string> path;
    ValueId dynamic_index = MIR_INVALID_ID;
    std::string probe_error;
    if (!array_element_move_target(value, base, index, moved_type, path,
                                   aggregate_type, address, probe_error,
                                   dynamic_index)) {
        error = "SAFE-INIT-001: cannot read a selected destructible array "
                "element whose drop flag is not tracked";
        return false;
    }
    if (dynamic_index == MIR_INVALID_ID && !constant_check) return true;

    auto unwrap_index_value = [](Value* v) {
        for (int guard = 0; guard < 8 && v; ++guard) {
            if (v->val_kind() == ValueKind::AccessChain &&
                v->as_access_chain_unsafe()->values.size() == 1) {
                v = v->as_access_chain_unsafe()->values[0];
                continue;
            }
            if (v->val_kind() == ValueKind::UnsafeValue) {
                auto* u = static_cast<UnsafeValue*>(v);
                if (u->getValue()) { v = u->getValue(); continue; }
            }
            break;
        }
        return v;
    };
    MIRDropElementRef ref;
    bool dynamic_ref = false;
    Value* immediate = unwrap_index_value(io->parent_val);
    if (immediate != nullptr &&
        immediate->val_kind() == ValueKind::IndexOperator) {
        auto* parent_io = immediate->as_index_op_unsafe();
        if (parent_io->idx != nullptr &&
            parent_io->idx->val_kind() != ValueKind::IntN &&
            address.base_index_value != MIR_INVALID_ID) {
            Value* grand = unwrap_index_value(parent_io->parent_val);
            if (grand != nullptr &&
                grand->val_kind() == ValueKind::IndexOperator &&
                grand->as_index_op_unsafe()->idx != nullptr &&
                grand->as_index_op_unsafe()->idx->val_kind() !=
                    ValueKind::IntN &&
                address.base_outer_index_value != MIR_INVALID_ID) {
                auto* grand_io = grand->as_index_op_unsafe();
                std::vector<uint64_t> three_prefix;
                Value* before = unwrap_index_value(grand_io->parent_val);
                bool constant_prefix = true;
                while (before != nullptr &&
                       before->val_kind() == ValueKind::IndexOperator) {
                    auto* prefix_io = before->as_index_op_unsafe();
                    if (prefix_io->idx == nullptr ||
                        prefix_io->idx->val_kind() != ValueKind::IntN) {
                        constant_prefix = false;
                        break;
                    }
                    three_prefix.push_back(
                        prefix_io->idx->as_int_num_value_unsafe()
                            ->get_num_value()
                    );
                    before = unwrap_index_value(prefix_io->parent_val);
                }
                if (constant_prefix) {
                    std::reverse(three_prefix.begin(), three_prefix.end());
                    ref = drop_flag_for_three_dynamic_indices(
                        base, path, three_prefix,
                        address.base_outer_index_value,
                        address.base_index_value, dynamic_index
                    );
                    dynamic_ref = ref.valid();
                }
            }
            if (ref.valid()) {
                // resolved the three-runtime-index form
            } else {
            std::vector<uint64_t> prefix;
            Value* before = unwrap_index_value(parent_io->parent_val);
            bool constant_prefix = true;
            while (before != nullptr &&
                   before->val_kind() == ValueKind::IndexOperator) {
                auto* prefix_io = before->as_index_op_unsafe();
                if (prefix_io->idx == nullptr ||
                    prefix_io->idx->val_kind() != ValueKind::IntN) {
                    constant_prefix = false;
                    break;
                }
                prefix.push_back(
                    prefix_io->idx->as_int_num_value_unsafe()
                        ->get_num_value()
                );
                before = unwrap_index_value(prefix_io->parent_val);
            }
            if (constant_prefix) {
                std::reverse(prefix.begin(), prefix.end());
                ValueId inner_index = dynamic_index;
                if (inner_index == MIR_INVALID_ID) {
                    const TypeId u64 = types_.u64_type();
                    inner_index = builder_->const_int(
                        u64, module_.constants.add_int(u64, index)
                    );
                }
                ref = drop_flag_for_two_dynamic_indices(
                    base, path, prefix, address.base_index_value, inner_index
                );
                dynamic_ref = ref.valid();
            }
            }
        }
    }
    if (!ref.valid() && dynamic_index != MIR_INVALID_ID) {
        Value* middle = unwrap_index_value(io->parent_val);
        if (middle != nullptr &&
            middle->val_kind() == ValueKind::IndexOperator) {
            auto* middle_io = middle->as_index_op_unsafe();
            if (middle_io->idx != nullptr &&
                middle_io->idx->val_kind() == ValueKind::IntN &&
                address.base_outer_index_value != MIR_INVALID_ID) {
                Value* outer = unwrap_index_value(middle_io->parent_val);
                if (outer != nullptr &&
                    outer->val_kind() == ValueKind::IndexOperator) {
                    auto* outer_io = outer->as_index_op_unsafe();
                    if (outer_io->idx != nullptr &&
                        outer_io->idx->val_kind() != ValueKind::IntN) {
                        std::vector<uint64_t> prefix;
                        Value* before = unwrap_index_value(
                            outer_io->parent_val
                        );
                        bool constant_prefix = true;
                        while (before != nullptr &&
                               before->val_kind() ==
                                   ValueKind::IndexOperator) {
                            auto* prefix_io =
                                before->as_index_op_unsafe();
                            if (prefix_io->idx == nullptr ||
                                prefix_io->idx->val_kind() !=
                                    ValueKind::IntN) {
                                constant_prefix = false;
                                break;
                            }
                            prefix.push_back(
                                prefix_io->idx
                                    ->as_int_num_value_unsafe()
                                    ->get_num_value()
                            );
                            before = unwrap_index_value(
                                prefix_io->parent_val
                            );
                        }
                        if (constant_prefix) {
                            std::reverse(prefix.begin(), prefix.end());
                            ref = drop_flag_for_dynamic_constant_dynamic(
                                base, path, prefix,
                                address.base_outer_index_value,
                                middle_io->idx->as_int_num_value_unsafe()
                                    ->get_num_value(),
                                dynamic_index
                            );
                            dynamic_ref = ref.valid();
                        }
                    }
                }
            }
        }
    }
    if (!ref.valid() && dynamic_index != MIR_INVALID_ID) {
        std::vector<uint64_t> prefix;
        Value* before = unwrap_index_value(io->parent_val);
        bool constant_prefix = true;
        while (before != nullptr &&
               before->val_kind() == ValueKind::IndexOperator) {
            auto* prefix_io = before->as_index_op_unsafe();
            if (prefix_io->idx == nullptr ||
                prefix_io->idx->val_kind() != ValueKind::IntN) {
                constant_prefix = false;
                break;
            }
            prefix.push_back(
                prefix_io->idx->as_int_num_value_unsafe()->get_num_value()
            );
            before = unwrap_index_value(prefix_io->parent_val);
        }
        if (constant_prefix) {
            std::reverse(prefix.begin(), prefix.end());
            ref = drop_flag_for_indices_dynamic(
                base, path, prefix, dynamic_index
            );
            dynamic_ref = ref.valid();
        }
    }
    if (!ref.valid() && dynamic_index != MIR_INVALID_ID) {
        const std::vector<ValueId> chain =
            collect_index_addr_chain(address.id);
        if (chain.size() == 3) {
            ref = drop_flag_for_three_compressed_indices(base, path, chain);
            dynamic_ref = ref.valid();
        }
        if (!ref.valid() && !chain.empty()) {
            ref = drop_flag_for_runtime_tree(base, path, chain);
            dynamic_ref = ref.valid();
        }
    }
    if (!ref.valid() && dynamic_index == MIR_INVALID_ID && constant_check) {
        // Every index is constant: resolve the exact element and require all of
        // its tracked leaves to be live. This closes aggregate/method reads
        // (`arr[1].field.method()`) that never pass through a MIR Load.
        std::vector<uint64_t> indices;
        Value* cur = io;
        bool all_constant = true;
        while (cur != nullptr && cur->val_kind() == ValueKind::IndexOperator) {
            auto* cur_io = cur->as_index_op_unsafe();
            if (cur_io->idx == nullptr ||
                cur_io->idx->val_kind() != ValueKind::IntN) {
                all_constant = false;
                break;
            }
            indices.push_back(
                cur_io->idx->as_int_num_value_unsafe()->get_num_value()
            );
            cur = unwrap_index_value(cur_io->parent_val);
        }
        if (!all_constant) {
            error = "SAFE-INIT-001: cannot read a dynamic element with a "
                    "runtime index before a constant index";
            return false;
        }
        std::reverse(indices.begin(), indices.end());
        ref = drop_flag_for_indices(base, path, indices);
    }
    if (!ref.valid()) {
        const std::vector<ValueId> chain =
            collect_index_addr_chain(address.id);
        if (chain.size() == 3) {
            ref = drop_flag_for_three_compressed_indices(base, path, chain);
        }
        if (!ref.valid() && !chain.empty()) {
            ref = drop_flag_for_runtime_tree(base, path, chain);
        }
        dynamic_ref = ref.valid();
    }
    if (!ref.valid()) {
        error = "SAFE-INIT-001: cannot read a selected generated-glue array "
                "element";
        return false;
    }

    const TypeId bool_t = types_.bool_type();
    auto load_flag = [&](const MIRDropFlagRef& flag) -> ValueId {
        if (flag.place != MIR_INVALID_ID) {
            return builder_->load(flag.place, bool_t);
        }
        if (flag.address != MIR_INVALID_ID) {
            return builder_->load_indirect(flag.address, bool_t);
        }
        return MIR_INVALID_ID;
    };
    const ConstantId and_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::BitAnd)
    );
    auto and_live = [&](ValueId lhs, ValueId rhs) -> ValueId {
        if (lhs == MIR_INVALID_ID) return rhs;
        if (rhs == MIR_INVALID_ID) return lhs;
        return builder_->binary(lhs, rhs, and_op, bool_t);
    };
    auto flag_array_live = [&](PlaceId flags, uint64_t count) -> ValueId {
        if (flags == MIR_INVALID_ID || count == 0) return MIR_INVALID_ID;
        ValueId live = MIR_INVALID_ID;
        for (uint64_t i = 0; i < count; ++i) {
            live = and_live(live, load_flag(flag_array_ref(flags, i)));
        }
        return live;
    };
    std::function<ValueId(const MIRDropField&, bool, uint64_t)> field_live;
    field_live = [&](const MIRDropField& field, bool indexed,
                     uint64_t at) -> ValueId {
        ValueId live = MIR_INVALID_ID;
        if (field.flag != MIR_INVALID_ID) {
            live = and_live(live, builder_->load(field.flag, bool_t));
        }
        if (field.flag_array != MIR_INVALID_ID && field.flag_count > 0) {
            if (indexed && field.inner_count > 0) {
                const uint64_t start = at * field.inner_count;
                if (start + field.inner_count > field.flag_count) {
                    return MIR_INVALID_ID;
                }
                for (uint64_t i = 0; i < field.inner_count; ++i) {
                    live = and_live(
                        live,
                        load_flag(flag_array_ref(field.flag_array, start + i))
                    );
                }
            } else if (indexed) {
                if (at >= field.flag_count) return MIR_INVALID_ID;
                live = and_live(
                    live,
                    load_flag(flag_array_ref(field.flag_array, at))
                );
            } else {
                live = and_live(
                    live,
                    flag_array_live(field.flag_array, field.flag_count)
                );
            }
        }
        for (const auto& child : field.children) {
            live = and_live(live, field_live(child, indexed, at));
        }
        return live;
    };
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId mul_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    std::function<ValueId(const MIRDropField&, ValueId)> field_live_at;
    field_live_at = [&](const MIRDropField& field,
                        ValueId at) -> ValueId {
        ValueId live = MIR_INVALID_ID;
        if (field.flag != MIR_INVALID_ID) {
            live = and_live(live, builder_->load(field.flag, bool_t));
        }
        if (field.flag_array != MIR_INVALID_ID && field.flag_count > 0) {
            const ValueId at32 = builder_->cast(at, u32);
            if (field.inner_count > 0) {
                const ValueId stride = builder_->const_int(
                    u32, module_.constants.add_int(u32, field.inner_count)
                );
                const ValueId base =
                    builder_->binary(at32, stride, mul_op, u32);
                for (uint64_t i = 0; i < field.inner_count; ++i) {
                    const ValueId offset = builder_->const_int(
                        u32, module_.constants.add_int(u32, i)
                    );
                    const ValueId index =
                        builder_->binary(base, offset, add_op, u32);
                    live = and_live(
                        live,
                        load_flag(flag_array_ref_value(field.flag_array, index))
                    );
                }
            } else {
                live = and_live(
                    live,
                    load_flag(flag_array_ref_value(field.flag_array, at32))
                );
            }
        }
        for (const auto& child : field.children) {
            live = and_live(live, field_live_at(child, at));
        }
        return live;
    };
    auto check_runtime_rows = [&](std::vector<MIRDropField>& rows,
                                  ValueId index) -> bool {
        if (rows.empty() || index == MIR_INVALID_ID) return false;
        uint64_t max_index = 0;
        for (const MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) return false;
            if (row.array_index > max_index) max_index = row.array_index;
        }
        if (max_index + 1 != rows.size()) return false;
        const ValueId index_u64 = builder_->cast(index, u64);
        const ValueId len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        emit_abort_unless(builder_->compare(index_u64, len, lt, bool_t),
                          "__chc_bounds_fail");
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.children.empty()) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            const ValueId cond = builder_->compare(
                index, row_index, eq, bool_t
            );
            builder_->cond_br(cond, match_b, next_b);
            builder_->set_block(match_b);
            ValueId live = MIR_INVALID_ID;
            for (const auto& child : row.children) {
                live = and_live(live, field_live(child, false, 0));
            }
            if (live == MIR_INVALID_ID) return false;
            emit_abort_unless(live, "__chc_uninit_fail");
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };

    auto check_runtime_two_dimensional_rows =
        [&](std::vector<MIRDropField>& rows, ValueId outer,
            ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer_u64 = builder_->cast(outer, u64);
        const ValueId inner_u64 = builder_->cast(inner, u64);
        const ValueId outer32 = builder_->cast(outer, u32);
        const ValueId inner32 = builder_->cast(inner, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId outer_len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(
            builder_->compare(outer_u64, outer_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(outer32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            if (row.element_template) {
                const ValueId inner_len = builder_->const_int(
                    u64, module_.constants.add_int(u64, row.array_count)
                );
                emit_abort_unless(
                    builder_->compare(inner_u64, inner_len, lt, bool_t),
                    "__chc_bounds_fail"
                );
                ValueId live = MIR_INVALID_ID;
                for (const auto& child : row.children) {
                    live = and_live(live, field_live_at(child, inner32));
                }
                if (live == MIR_INVALID_ID) return false;
                emit_abort_unless(live, "__chc_uninit_fail");
            } else if (!row.children.empty()) {
                const ValueId inner_len = builder_->const_int(
                    u64, module_.constants.add_int(u64, row.children.size())
                );
                emit_abort_unless(
                    builder_->compare(inner_u64, inner_len, lt, bool_t),
                    "__chc_bounds_fail"
                );
                const BlockId inner_end = builder_->create_block();
                for (MIRDropField& child : row.children) {
                    if (child.array_index == MIR_INVALID_ID) continue;
                    const BlockId child_b = builder_->create_block();
                    const BlockId child_next = builder_->create_block();
                    const ValueId child_index = builder_->const_int(
                        u32, module_.constants.add_int(u32, child.array_index)
                    );
                    builder_->cond_br(
                        builder_->compare(inner32, child_index, eq, bool_t),
                        child_b, child_next
                    );
                    builder_->set_block(child_b);
                    ValueId live = MIR_INVALID_ID;
                    for (const auto& field : child.children) {
                        live = and_live(live, field_live(field, false, 0));
                    }
                    if (live == MIR_INVALID_ID) return false;
                    emit_abort_unless(live, "__chc_uninit_fail");
                    if (!builder_->current_block_terminated()) {
                        builder_->br(inner_end);
                    }
                    builder_->set_block(child_next);
                }
                if (!builder_->current_block_terminated()) {
                    builder_->br(inner_end);
                }
                builder_->set_block(inner_end);
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto check_runtime_outer_template_rows =
        [&](std::vector<MIRDropField>& rows, ValueId outer,
            ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer32 = builder_->cast(outer, u32);
        const ValueId inner_u64 = builder_->cast(inner, u64);
        const ValueId inner32 = builder_->cast(inner, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(builder_->compare(inner_u64, len, lt, bool_t),
                          "__chc_bounds_fail");
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& child : rows) {
            if (child.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId child_index = builder_->const_int(
                u32, module_.constants.add_int(u32, child.array_index)
            );
            builder_->cond_br(
                builder_->compare(inner32, child_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            ValueId live = MIR_INVALID_ID;
            for (const auto& field : child.children) {
                live = and_live(live, field_live_at(field, outer32));
            }
            if (live == MIR_INVALID_ID) return false;
            emit_abort_unless(live, "__chc_uninit_fail");
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto fields_flat_live = [&](std::vector<MIRDropField>& fields,
                                ValueId outer, ValueId inner,
                                uint64_t inner_count) -> ValueId {
        if (fields.empty() || outer == MIR_INVALID_ID ||
            inner == MIR_INVALID_ID || inner_count == 0) {
            return MIR_INVALID_ID;
        }
        const ValueId outer32 = builder_->cast(outer, u32);
        const ValueId inner32 = builder_->cast(inner, u32);
        const ValueId stride = builder_->const_int(
            u32, module_.constants.add_int(u32, inner_count)
        );
        const ValueId base =
            builder_->binary(outer32, stride, mul_op, u32);
        const ValueId flat =
            builder_->binary(base, inner32, add_op, u32);
        std::function<ValueId(std::vector<MIRDropField>&)> live_fields =
            [&](std::vector<MIRDropField>& group) -> ValueId {
                ValueId live = MIR_INVALID_ID;
                for (auto& field : group) {
                    if (field.flag_array != MIR_INVALID_ID) {
                        live = and_live(
                            live,
                            load_flag(flag_array_ref_value(
                                field.flag_array, flat
                            ))
                        );
                    } else if (field.flag != MIR_INVALID_ID) {
                        live = and_live(
                            live, builder_->load(field.flag, bool_t)
                        );
                    }
                    live = and_live(live, live_fields(field.children));
                }
                return live;
            };
        return live_fields(fields);
    };
    auto check_dynamic_constant_dynamic_rows =
        [&](std::vector<MIRDropField>& rows, uint64_t middle,
            ValueId outer, ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer_u64 = builder_->cast(outer, u64);
        const ValueId outer32 = builder_->cast(outer, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                          "__chc_bounds_fail");
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            MIRDropField* middle_row = nullptr;
            for (auto& child : row.children) {
                if (child.array_index == static_cast<uint32_t>(middle)) {
                    middle_row = &child;
                    break;
                }
            }
            if (middle_row == nullptr) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(outer32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            std::vector<MIRDropField*> inner_flags;
            for (auto& inner_row : middle_row->children) {
                inner_flags.push_back(&inner_row);
            }
            MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
            if (!flag.valid()) return false;
            const ValueId initialized =
                flag.place != MIR_INVALID_ID
                    ? builder_->load(flag.place, bool_t)
                    : builder_->load_indirect(flag.address, bool_t);
            emit_abort_unless(initialized, "__chc_uninit_fail");
            if (!builder_->current_block_terminated()) {
                builder_->br(end_b);
            }
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto check_three_dynamic_rows = [&](std::vector<MIRDropField>& rows,
                                           ValueId outer, ValueId middle,
                                           ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer_u64 = builder_->cast(outer, u64);
        const ValueId outer32 = builder_->cast(outer, u32);
        const ValueId middle_u64 = builder_->cast(middle, u64);
        const ValueId middle32 = builder_->cast(middle, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId outer_len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(builder_->compare(outer_u64, outer_len, lt, bool_t),
                          "__chc_bounds_fail");
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(outer32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            const ValueId middle_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.children.size())
            );
            emit_abort_unless(
                builder_->compare(middle_u64, middle_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId middle_end = builder_->create_block();
            for (MIRDropField& middle_row : row.children) {
                if (middle_row.array_index == MIR_INVALID_ID) continue;
                const BlockId middle_b = builder_->create_block();
                const BlockId middle_next = builder_->create_block();
                const ValueId middle_index = builder_->const_int(
                    u32, module_.constants.add_int(
                        u32, middle_row.array_index
                    )
                );
                builder_->cond_br(
                    builder_->compare(middle32, middle_index, eq, bool_t),
                    middle_b, middle_next
                );
                builder_->set_block(middle_b);
                std::vector<MIRDropField*> inner_flags;
                for (auto& inner_row : middle_row.children) {
                    inner_flags.push_back(&inner_row);
                }
                MIRDropFlagRef flag = dynamic_scalar_flag(inner_flags, inner);
                if (!flag.valid()) return false;
                const ValueId initialized =
                    flag.place != MIR_INVALID_ID
                        ? builder_->load(flag.place, bool_t)
                        : builder_->load_indirect(flag.address, bool_t);
                emit_abort_unless(initialized, "__chc_uninit_fail");
                if (!builder_->current_block_terminated()) {
                    builder_->br(middle_end);
                }
                builder_->set_block(middle_next);
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(middle_end);
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto check_runtime_tree_rows = [&](std::vector<MIRDropField>& rows,
                                       const std::vector<ValueId>& indices)
            -> bool {
        if (rows.empty() || indices.empty()) return false;
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        std::function<bool(std::vector<MIRDropField>&, size_t)> check_level =
            [&](std::vector<MIRDropField>& level_rows, size_t depth) -> bool {
                if (depth >= indices.size()) return false;
                const ValueId index = indices[depth];
                if (index == MIR_INVALID_ID) return false;
                const ValueId index_u64 = builder_->cast(index, u64);
                const ValueId index32 = builder_->cast(index, u32);
                const ValueId len = builder_->const_int(
                    u64, module_.constants.add_int(u64, level_rows.size())
                );
                emit_abort_unless(
                    builder_->compare(index_u64, len, lt, bool_t),
                    "__chc_bounds_fail"
                );
                const BlockId end_b = builder_->create_block();
                for (MIRDropField& row : level_rows) {
                    if (row.array_index == MIR_INVALID_ID) continue;
                    const BlockId match_b = builder_->create_block();
                    const BlockId next_b = builder_->create_block();
                    const ValueId row_index = builder_->const_int(
                        u32, module_.constants.add_int(u32, row.array_index)
                    );
                    builder_->cond_br(
                        builder_->compare(index32, row_index, eq, bool_t),
                        match_b, next_b
                    );
                    builder_->set_block(match_b);
                    if (depth + 1 == indices.size()) {
                        const ValueId live = field_live(row, false, 0);
                        if (live == MIR_INVALID_ID) return false;
                        emit_abort_unless(live, "__chc_uninit_fail");
                    } else if (!row.children.empty()) {
                        if (!check_level(row.children, depth + 1)) {
                            return false;
                        }
                    } else {
                        return false;
                    }
                    if (!builder_->current_block_terminated()) {
                        builder_->br(end_b);
                    }
                    builder_->set_block(next_b);
                }
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(end_b);
                return true;
            };
        return check_level(rows, 0);
    };
    auto check_three_inner_template_rows =
        [&](std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
            ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer_u64 = builder_->cast(outer, u64);
        const ValueId outer32 = builder_->cast(outer, u32);
        const ValueId middle_u64 = builder_->cast(middle, u64);
        const ValueId middle32 = builder_->cast(middle, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId zero = builder_->const_int(
            u32, module_.constants.add_int(u32, 0)
        );
        const ValueId outer_len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(
            builder_->compare(outer_u64, outer_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(outer32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            const ValueId middle_len = builder_->const_int(
                u64, module_.constants.add_int(u64, row.children.size())
            );
            emit_abort_unless(
                builder_->compare(middle_u64, middle_len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId middle_end = builder_->create_block();
            for (MIRDropField& child : row.children) {
                if (child.array_index == MIR_INVALID_ID) continue;
                const BlockId child_b = builder_->create_block();
                const BlockId child_next = builder_->create_block();
                const ValueId child_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, child.array_index)
                );
                builder_->cond_br(
                    builder_->compare(middle32, child_index, eq, bool_t),
                    child_b, child_next
                );
                builder_->set_block(child_b);
                ValueId live = MIR_INVALID_ID;
                if (child.element_template) {
                    live = fields_flat_live(
                        child.children, zero, inner, child.array_count
                    );
                } else if (child.flag_array != MIR_INVALID_ID) {
                    live = load_flag(
                        flag_array_ref_value(child.flag_array, inner)
                    );
                }
                if (live == MIR_INVALID_ID) return false;
                emit_abort_unless(live, "__chc_uninit_fail");
                if (!builder_->current_block_terminated()) {
                    builder_->br(middle_end);
                }
                builder_->set_block(child_next);
            }
            if (!builder_->current_block_terminated()) {
                builder_->br(middle_end);
            }
            builder_->set_block(middle_end);
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto check_three_middle_template_rows =
        [&](std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
            ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId outer_u64 = builder_->cast(outer, u64);
        const ValueId outer32 = builder_->cast(outer, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId outer_len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(
            builder_->compare(outer_u64, outer_len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(outer32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            if (row.children.empty()) {
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(next_b);
                continue;
            }
            const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
            if (flat) {
                const uint64_t stride = row.children[0].inner_count > 0
                                            ? row.children[0].inner_count
                                            : row.array_count;
                const ValueId live = fields_flat_live(
                    row.children, middle, inner, stride
                );
                if (live == MIR_INVALID_ID) return false;
                emit_abort_unless(live, "__chc_uninit_fail");
            } else if (!check_runtime_outer_template_rows(
                           row.children, middle, inner)) {
                return false;
            }
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto check_three_outer_template_rows =
        [&](std::vector<MIRDropField>& rows, ValueId outer, ValueId middle,
            ValueId inner) -> bool {
        if (rows.empty() || outer == MIR_INVALID_ID ||
            middle == MIR_INVALID_ID || inner == MIR_INVALID_ID) {
            return false;
        }
        const ValueId middle_u64 = builder_->cast(middle, u64);
        const ValueId middle32 = builder_->cast(middle, u32);
        const ConstantId lt = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
        );
        const ConstantId eq = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
        );
        const ValueId len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(
            builder_->compare(middle_u64, len, lt, bool_t),
            "__chc_bounds_fail"
        );
        const BlockId end_b = builder_->create_block();
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(middle32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            if (row.children.empty()) {
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(next_b);
                continue;
            }
            const bool flat =
            row.children[0].flat_element_type != nullptr ||
            row.children[0].array_index == MIR_INVALID_ID;
            if (flat) {
                const uint64_t stride = row.children[0].inner_count > 0
                                            ? row.children[0].inner_count
                                            : row.array_count;
                const ValueId live = fields_flat_live(
                    row.children, outer, inner, stride
                );
                if (live == MIR_INVALID_ID) return false;
                emit_abort_unless(live, "__chc_uninit_fail");
            } else if (!check_runtime_outer_template_rows(
                           row.children, outer, inner)) {
                return false;
            }
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(next_b);
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };
    auto mark_checked = [&]() {
        if (address.id != MIR_INVALID_ID &&
            address.id < builder_->function().values.size()) {
            builder_->function().values[address.id].flags |= VF_INIT_CHECKED;
        }
        checked = true;
    };
    if (dynamic_ref && ref.runtime_three_outer_template &&
        ref.runtime_rows != nullptr && ref.runtime_indices.size() == 3) {
        if (!check_three_outer_template_rows(
                *ref.runtime_rows, ref.runtime_indices[0],
                ref.runtime_indices[1], ref.runtime_indices[2])) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "outer-large 3D element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.runtime_three_inner_template &&
        ref.runtime_rows != nullptr && ref.runtime_indices.size() == 3) {
        if (!check_three_inner_template_rows(
                *ref.runtime_rows, ref.runtime_indices[0],
                ref.runtime_indices[1], ref.runtime_indices[2])) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "inner-large 3D element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.runtime_three_middle_template &&
        ref.runtime_rows != nullptr && ref.runtime_indices.size() == 3) {
        if (!check_three_middle_template_rows(
                *ref.runtime_rows, ref.runtime_indices[0],
                ref.runtime_indices[1], ref.runtime_indices[2])) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "middle-large 3D element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.runtime_tree && ref.runtime_rows != nullptr) {
        if (!check_runtime_tree_rows(
                *ref.runtime_rows, ref.runtime_indices)) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "multi-index element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.dynamic_three_indices &&
        ref.runtime_rows != nullptr) {
        if (!check_three_dynamic_rows(
                *ref.runtime_rows, ref.dynamic_outer,
                ref.dynamic_middle_value, dynamic_index)) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "three-index element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.dynamic_constant_dynamic &&
        ref.runtime_rows != nullptr) {
        if (!check_dynamic_constant_dynamic_rows(
                *ref.runtime_rows, ref.dynamic_middle, ref.dynamic_outer,
                dynamic_index)) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "dynamic/constant/dynamic element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.flat_template && ref.template_node != nullptr) {
        ValueId live = fields_flat_live(
            ref.template_node->children, ref.dynamic_outer, dynamic_index,
            ref.flat_inner_count
        );
        if (live == MIR_INVALID_ID) {
            error = "SAFE-INIT-001: selected flat template element has no "
                    "tracked drop leaves";
            return false;
        }
        emit_abort_unless(live, "__chc_uninit_fail");
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.runtime_rows != nullptr) {
        if (ref.outer_indexed) {
            if (!check_runtime_outer_template_rows(
                    *ref.runtime_rows, ref.dynamic_outer, dynamic_index)) {
                error = "SAFE-INIT-001: cannot check a runtime-selected "
                        "outer-template generated-glue element";
                return false;
            }
        } else if (ref.dynamic_outer != MIR_INVALID_ID) {
            if (!check_runtime_two_dimensional_rows(
                    *ref.runtime_rows, ref.dynamic_outer, dynamic_index)) {
                error = "SAFE-INIT-001: cannot check a runtime-selected "
                        "two-dimensional generated-glue element";
                return false;
            }
        } else if (!check_runtime_rows(*ref.runtime_rows, dynamic_index)) {
            error = "SAFE-INIT-001: cannot check a runtime-selected "
                    "generated-glue array element";
            return false;
        }
        mark_checked();
        return true;
    }
    if (dynamic_ref && ref.template_node != nullptr &&
        ref.flag_array == MIR_INVALID_ID && !ref.whole_children) {
        ValueId live = MIR_INVALID_ID;
        for (const auto& child : ref.template_node->children) {
            live = and_live(live, field_live_at(child, dynamic_index));
        }
        if (live == MIR_INVALID_ID) {
            error = "SAFE-INIT-001: selected generated-glue array element has "
                    "no tracked drop leaves";
            return false;
        }
        emit_abort_unless(live, "__chc_uninit_fail");
        mark_checked();
        return true;
    }
    if (dynamic_ref &&
        (!ref.flag.valid() || ref.template_node != nullptr ||
         ref.flag_array != MIR_INVALID_ID || ref.whole_children ||
         ref.runtime_rows != nullptr)) {
        error = "SAFE-INIT-001: cannot read a runtime-selected generated-glue "
                "array element";
        return false;
    }
    ValueId live = MIR_INVALID_ID;
    if (ref.flag.valid()) {
        live = load_flag(ref.flag);
    }
    if (ref.flag_array != MIR_INVALID_ID) {
        live = and_live(live, flag_array_live(ref.flag_array, ref.flag_count));
    }
    if (ref.template_node != nullptr) {
        if (ref.whole_children) {
            for (const auto& child : ref.template_node->children) {
                live = and_live(live, field_live(child, false, 0));
            }
        } else if (ref.flat_template) {
            const ValueId outer = builder_->const_int(
                u32, module_.constants.add_int(
                    u32, ref.template_flag_index_const
                )
            );
            const ValueId inner = builder_->const_int(
                u32, module_.constants.add_int(u32, ref.index)
            );
            live = and_live(
                live,
                fields_flat_live(
                    ref.template_node->children, outer, inner,
                    ref.flat_inner_count
                )
            );
        } else {
            const uint64_t flag_index =
                ref.template_flag_index_const != MIR_INVALID_ID
                    ? ref.template_flag_index_const
                    : ref.template_index;
            for (const auto& child : ref.template_node->children) {
                live = and_live(
                    live, field_live(child, true, flag_index)
                );
            }
        }
    }
    if (live == MIR_INVALID_ID) {
        error = "SAFE-INIT-001: selected array element has no tracked drop "
                "leaves";
        return false;
    }
    emit_abort_unless(live, "__chc_uninit_fail");
    mark_checked();
    return true;
}

MIRLowerer::MIRDropField* MIRLowerer::find_flat_leaf(
        std::vector<MIRDropField>& fields,
        const std::vector<std::string>& suffix) {
    for (auto& field : fields) {
        if (field.flag_array != MIR_INVALID_ID &&
            field.flat_path.size() == suffix.size()) {
            bool match = true;
            for (size_t i = 0; i < suffix.size(); ++i) {
                const auto& step = field.flat_path[i];
                if (step.array_index != MIR_INVALID_ID ||
                    std::string(step.name.data(), step.name.size()) !=
                        suffix[i]) {
                    match = false;
                    break;
                }
            }
            if (match) return &field;
        }
        if (!field.children.empty()) {
            if (MIRDropField* nested = find_flat_leaf(field.children, suffix)) {
                return nested;
            }
        }
    }
    return nullptr;
}

MIRLowerer::MIRDropField* MIRLowerer::find_tree_leaf(
        std::vector<MIRDropField>& fields,
        const std::vector<std::string>& suffix) {
    std::function<MIRDropField*(std::vector<MIRDropField>&,
                               std::vector<std::string>&)> find =
        [&](std::vector<MIRDropField>& group,
            std::vector<std::string>& path) -> MIRDropField* {
            for (auto& field : group) {
                std::vector<std::string> next = path;
                if (!field.name.empty()) {
                    next.emplace_back(field.name.data(), field.name.size());
                }
                if (field.flag_array != MIR_INVALID_ID ||
                    field.flag != MIR_INVALID_ID) {
                    if (next == suffix) return &field;
                }
                if (!field.children.empty()) {
                    if (MIRDropField* nested = find(field.children, next)) {
                        return nested;
                    }
                }
            }
            return nullptr;
        };
    std::vector<std::string> path;
    return find(fields, path);
}

bool MIRLowerer::clear_tree_leaf(MIRDropField* leaf, ValueId flag_index,
                                 MIRExprResult result) {
    if (leaf == nullptr) return false;
    const TypeId bool_t = types_.bool_type();
    MIRDropFlagRef flag;
    if (leaf->flag_array != MIR_INVALID_ID) {
        if (flag_index == MIR_INVALID_ID) return false;
        flag = flag_array_ref_value(leaf->flag_array, flag_index);
    } else if (leaf->flag != MIR_INVALID_ID) {
        flag.place = leaf->flag;
    } else {
        return false;
    }
    if (!flag.valid()) return false;
    const ValueId live = flag.place != MIR_INVALID_ID
                             ? builder_->load(flag.place, bool_t)
                             : builder_->load_indirect(flag.address, bool_t);
    emit_abort_unless(live, "__chc_uninit_fail");
    if (flag.place != MIR_INVALID_ID) {
        builder_->set_drop(flag.place, false);
    } else {
        builder_->store_indirect(
            flag.address,
            builder_->const_bool(bool_t, module_.constants.add_bool(
                bool_t, false))
        );
    }
    if (result.kind == MIRExprKind::Address &&
        result.id != MIR_INVALID_ID &&
        result.id < builder_->function().values.size()) {
        builder_->function().values[result.id].flags |= VF_INIT_CHECKED;
    }
    return true;
}

bool MIRLowerer::clear_rows_leaf(
        std::vector<MIRDropField>& rows, ValueId branch_index,
        const std::vector<std::string>& suffix, ValueId flag_index,
        MIRExprResult result) {
    if (rows.empty() || branch_index == MIR_INVALID_ID) return false;
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId branch_u64 = builder_->cast(branch_index, u64);
    const ValueId branch32 = builder_->cast(branch_index, u32);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, rows.size())
    );
    emit_abort_unless(builder_->compare(branch_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    bool any = false;
    for (MIRDropField& row : rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        MIRDropField* leaf = find_tree_leaf(row.children, suffix);
        if (leaf == nullptr) return false;
        any = true;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(branch32, row_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        if (!clear_tree_leaf(leaf, flag_index, result)) return false;
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!any) return false;
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
    return true;
}

bool MIRLowerer::clear_two_rows_leaf(
        MIRDropElementRef& ref, const std::vector<std::string>& suffix,
        MIRExprResult result) {
    if (ref.runtime_rows == nullptr) return false;
    if (ref.outer_indexed) {
        return clear_rows_leaf(
            *ref.runtime_rows, ref.dynamic_index, suffix,
            ref.dynamic_outer, result
        );
    }
    if (ref.dynamic_outer == MIR_INVALID_ID ||
        ref.dynamic_index == MIR_INVALID_ID) {
        return false;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId outer_u64 = builder_->cast(ref.dynamic_outer, u64);
    const ValueId outer32 = builder_->cast(ref.dynamic_outer, u32);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, ref.runtime_rows->size())
    );
    emit_abort_unless(builder_->compare(outer_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const BlockId end_b = builder_->create_block();
    bool any = false;
    for (MIRDropField& row : *ref.runtime_rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        any = true;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(outer32, row_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        if (row.element_template) {
            MIRDropField* leaf =
                find_flat_leaf(row.children, suffix);
            if (leaf == nullptr) return false;
            if (!clear_tree_leaf(leaf, ref.dynamic_index, result)) {
                return false;
            }
        } else if (!row.children.empty()) {
            if (!clear_rows_leaf(
                    row.children, ref.dynamic_index, suffix,
                    MIR_INVALID_ID, result)) {
                return false;
            }
        } else {
            return false;
        }
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!any) return false;
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
    return true;
}

bool MIRLowerer::clear_runtime_tree_leaf(
        MIRDropElementRef& ref, const std::vector<std::string>& suffix,
        MIRExprResult result) {
    if (!ref.runtime_tree || ref.runtime_rows == nullptr ||
        ref.runtime_indices.empty()) {
        return false;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    std::function<bool(std::vector<MIRDropField>&, size_t)> descend =
        [&](std::vector<MIRDropField>& rows, size_t level) -> bool {
            if (rows.empty() || level >= ref.runtime_indices.size()) {
                return false;
            }
            const ValueId index = ref.runtime_indices[level];
            if (index == MIR_INVALID_ID) return false;
            const ValueId index_u64 = builder_->cast(index, u64);
            const ValueId index32 = builder_->cast(index, u32);
            const ValueId len = builder_->const_int(
                u64, module_.constants.add_int(u64, rows.size())
            );
            emit_abort_unless(
                builder_->compare(index_u64, len, lt, bool_t),
                "__chc_bounds_fail"
            );
            const BlockId end_b = builder_->create_block();
            bool any = false;
            for (MIRDropField& row : rows) {
                if (row.array_index == MIR_INVALID_ID) continue;
                any = true;
                const BlockId match_b = builder_->create_block();
                const BlockId next_b = builder_->create_block();
                const ValueId row_index = builder_->const_int(
                    u32, module_.constants.add_int(u32, row.array_index)
                );
                builder_->cond_br(
                    builder_->compare(index32, row_index, eq, bool_t),
                    match_b, next_b
                );
                builder_->set_block(match_b);
                if (level + 1 == ref.runtime_indices.size()) {
                    MIRDropField* leaf =
                        find_tree_leaf(row.children, suffix);
                    if (leaf == nullptr ||
                        !clear_tree_leaf(
                            leaf, MIR_INVALID_ID, result)) {
                        return false;
                    }
                } else if (!descend(row.children, level + 1)) {
                    return false;
                }
                if (!builder_->current_block_terminated()) {
                    builder_->br(end_b);
                }
                builder_->set_block(next_b);
            }
            if (!any) return false;
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(end_b);
            return true;
        };
    return descend(*ref.runtime_rows, 0);
}

bool MIRLowerer::clear_three_rows_leaf(
        MIRDropElementRef& ref, const std::vector<std::string>& suffix,
        MIRExprResult result) {
    if (ref.runtime_rows == nullptr || ref.runtime_indices.size() != 3) {
        return false;
    }
    const bool middle = ref.runtime_three_middle_template;
    const bool outer = ref.runtime_three_outer_template;
    const bool inner = ref.runtime_three_inner_template;
    if (!middle && !outer && !inner) return false;
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ValueId outer_index = ref.runtime_indices[0];
    const ValueId middle_index = ref.runtime_indices[1];
    const ValueId inner_index = ref.runtime_indices[2];
    if (outer_index == MIR_INVALID_ID || middle_index == MIR_INVALID_ID ||
        inner_index == MIR_INVALID_ID) {
        return false;
    }
    auto branch_value = [&](ValueId value, std::vector<MIRDropField>& rows,
                            const std::function<bool(MIRDropField&)>& body,
                            const char* what) -> bool {
        const ValueId value_u64 = builder_->cast(value, u64);
        const ValueId value32 = builder_->cast(value, u32);
        const ValueId len = builder_->const_int(
            u64, module_.constants.add_int(u64, rows.size())
        );
        emit_abort_unless(
            builder_->compare(value_u64, len, lt, bool_t), what
        );
        const BlockId end_b = builder_->create_block();
        bool any = false;
        for (MIRDropField& row : rows) {
            if (row.array_index == MIR_INVALID_ID) continue;
            any = true;
            const BlockId match_b = builder_->create_block();
            const BlockId next_b = builder_->create_block();
            const ValueId row_index = builder_->const_int(
                u32, module_.constants.add_int(u32, row.array_index)
            );
            builder_->cond_br(
                builder_->compare(value32, row_index, eq, bool_t),
                match_b, next_b
            );
            builder_->set_block(match_b);
            if (!body(row)) return false;
            if (!builder_->current_block_terminated()) builder_->br(end_b);
            builder_->set_block(next_b);
        }
        if (!any) return false;
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(end_b);
        return true;
    };

    if (middle) {
        return branch_value(
            outer_index, *ref.runtime_rows,
            [&](MIRDropField& row) {
                return clear_rows_leaf(
                    row.children, inner_index, suffix, middle_index, result
                );
            },
            "__chc_bounds_fail"
        );
    }
    if (outer) {
        return branch_value(
            middle_index, *ref.runtime_rows,
            [&](MIRDropField& row) {
                return clear_rows_leaf(
                    row.children, inner_index, suffix, outer_index, result
                );
            },
            "__chc_bounds_fail"
        );
    }
    // Inner-large rows: branch outer, then middle, then the inner leaf.
    return branch_value(
        outer_index, *ref.runtime_rows,
        [&](MIRDropField& row) {
            return branch_value(
                middle_index, row.children,
                [&](MIRDropField& child) {
                    if (child.element_template) {
                        MIRDropField* leaf =
                            find_flat_leaf(child.children, suffix);
                        if (leaf == nullptr) return false;
                        return clear_tree_leaf(
                            leaf, builder_->cast(inner_index, u32), result
                        );
                    }
                    if (child.flag_array != MIR_INVALID_ID) {
                        return clear_tree_leaf(
                            &child, builder_->cast(inner_index, u32), result
                        );
                    }
                    return false;
                },
                "__chc_bounds_fail"
            );
        },
        "__chc_bounds_fail"
    );
}

bool MIRLowerer::clear_three_flat_leaf(
        MIRDropElementRef& ref, const std::vector<std::string>& suffix,
        MIRExprResult result) {
    if (ref.runtime_rows == nullptr || ref.runtime_indices.size() != 3) {
        return false;
    }
    const bool middle = ref.runtime_three_middle_template &&
                        ref.runtime_three_middle_flat;
    const bool outer = ref.runtime_three_outer_template &&
                       ref.runtime_three_outer_flat;
    if (!middle && !outer) return false;
    // Middle-large rows are selected by the outer index, but their flat leaf
    // blocks are indexed by the middle index; outer-large rows are selected by
    // the middle index and indexed by the outer index.
    const ValueId flag_outer =
        middle ? ref.runtime_indices[1] : ref.runtime_indices[0];
    const ValueId branch_index =
        middle ? ref.runtime_indices[0] : ref.runtime_indices[1];
    const ValueId inner_index = ref.runtime_indices[2];
    if (flag_outer == MIR_INVALID_ID || branch_index == MIR_INVALID_ID ||
        inner_index == MIR_INVALID_ID) {
        return false;
    }
    const TypeId bool_t = types_.bool_type();
    const TypeId u32 = types_.u32_type();
    const TypeId u64 = types_.u64_type();
    const ConstantId lt = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Lt)
    );
    const ConstantId eq = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)
    );
    const ConstantId mul_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
    );
    const ConstantId add_op = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
    );
    const ValueId branch_u64 = builder_->cast(branch_index, u64);
    const ValueId branch32 = builder_->cast(branch_index, u32);
    const ValueId len = builder_->const_int(
        u64, module_.constants.add_int(u64, ref.runtime_rows->size())
    );
    emit_abort_unless(builder_->compare(branch_u64, len, lt, bool_t),
                      "__chc_bounds_fail");
    const ValueId flag_outer32 = builder_->cast(flag_outer, u32);
    const ValueId inner32 = builder_->cast(inner_index, u32);
    const ValueId false_value = builder_->const_bool(
        bool_t, module_.constants.add_bool(bool_t, false)
    );
    const BlockId end_b = builder_->create_block();
    bool any = false;
    for (MIRDropField& row : *ref.runtime_rows) {
        if (row.array_index == MIR_INVALID_ID) continue;
        MIRDropField* leaf = find_flat_leaf(row.children, suffix);
        if (leaf == nullptr) return false;
        any = true;
        const BlockId match_b = builder_->create_block();
        const BlockId next_b = builder_->create_block();
        const ValueId row_index = builder_->const_int(
            u32, module_.constants.add_int(u32, row.array_index)
        );
        builder_->cond_br(
            builder_->compare(branch32, row_index, eq, bool_t),
            match_b, next_b
        );
        builder_->set_block(match_b);
        const uint64_t row_inner =
            !row.children.empty() && row.children[0].inner_count > 0
                ? row.children[0].inner_count
                : row.array_count;
        if (row_inner == 0) return false;
        const ValueId stride = builder_->const_int(
            u32, module_.constants.add_int(u32, row_inner)
        );
        const ValueId flat = builder_->binary(
            builder_->binary(flag_outer32, stride, mul_op, u32),
            inner32, add_op, u32
        );
        MIRDropFlagRef flag =
            flag_array_ref_value(leaf->flag_array, flat);
        if (!flag.valid()) return false;
        const ValueId live = flag.place != MIR_INVALID_ID
                                 ? builder_->load(flag.place, bool_t)
                                 : builder_->load_indirect(flag.address, bool_t);
        emit_abort_unless(live, "__chc_uninit_fail");
        builder_->store_indirect(flag.address, false_value);
        if (!builder_->current_block_terminated()) builder_->br(end_b);
        builder_->set_block(next_b);
    }
    if (!any) return false;
    if (!builder_->current_block_terminated()) builder_->br(end_b);
    builder_->set_block(end_b);
    if (result.kind == MIRExprKind::Address &&
        result.id != MIR_INVALID_ID &&
        result.id < builder_->function().values.size()) {
        builder_->function().values[result.id].flags |= VF_INIT_CHECKED;
    }
    return true;
}

bool MIRLowerer::mark_indexed_field_moved(Value* value, MIRExprResult result,
                                          std::string& error) {
    auto unwrap = [](Value* v) {
        for (int guard = 0; guard < 4 && v; ++guard) {
            if (v->val_kind() == ValueKind::AccessChain &&
                v->as_access_chain_unsafe()->values.size() == 1) {
                v = v->as_access_chain_unsafe()->values[0];
                continue;
            }
            if (v->val_kind() == ValueKind::UnsafeValue) {
                auto* u = static_cast<UnsafeValue*>(v);
                if (!u->getValue()) break;
                v = u->getValue();
                continue;
            }
            break;
        }
        return v;
    };
    Value* chain_value = unwrap(value);
    if (chain_value == nullptr ||
        chain_value->val_kind() != ValueKind::AccessChain) {
        return false;
    }
    auto* chain = chain_value->as_access_chain_unsafe();
    if (chain->values.size() < 2) return false;
    Value* element = unwrap(chain->values[0]);
    if (element == nullptr || element->val_kind() != ValueKind::IndexOperator) {
        return false;
    }
    std::vector<std::string> suffix;
    for (size_t i = 1; i < chain->values.size(); ++i) {
        if (chain->values[i]->val_kind() == ValueKind::IndexOperator) {
            return false; // field path containing another array index
        }
        std::string fname;
        if (!member_field_path(chain->values[i - 1], chain->values[i],
                               fname, error)) {
            return false;
        }
        size_t start = 0;
        while (start <= fname.size()) {
            const size_t dot = fname.find('.', start);
            const size_t end =
                dot == std::string::npos ? fname.size() : dot;
            if (end > start) suffix.emplace_back(fname.substr(start, end - start));
            if (dot == std::string::npos) break;
            start = dot + 1;
        }
    }
    if (suffix.empty()) return false;

    PlaceId base = MIR_INVALID_ID;
    uint64_t index = 0;
    BaseType* element_type = nullptr;
    BaseType* aggregate_type = nullptr;
    std::vector<std::string> element_path;
    ValueId dynamic_index = MIR_INVALID_ID;
    if (!array_element_move_target(
            element, base, index, element_type, element_path, aggregate_type,
            result, error, dynamic_index)) {
        return false;
    }
    BaseType* element_canon =
        element_type != nullptr ? element_type->canonical() : nullptr;
    if (element_canon != nullptr && element_canon->has_user_destructor()) {
        return false; // moving out of a user Drop is never accepted
    }

    ValueId element_address = static_cast<ValueId>(result.id);
    for (int guard = 0; guard < 8 && element_address != MIR_INVALID_ID &&
                        element_address < builder_->function().values.size();
         ++guard) {
        const uint32_t def = builder_->function().values[element_address].def_inst;
        if (def == MIR_INVALID_ID ||
            def >= builder_->function().instructions.size()) {
            break;
        }
        const MIRInstruction& inst = builder_->function().instructions[def];
        if ((inst.opcode() != MIROpcode::FieldAddr &&
             inst.opcode() != MIROpcode::Cast) ||
            inst.operand_count < 1) {
            break;
        }
        const MIROperand* ops =
            &builder_->function().operands[inst.operand_offset];
        if (ops[0].kind() != MIROperandKind::Value) break;
        element_address = ops[0].id;
    }
    const std::vector<ValueId> index_chain =
        collect_index_addr_chain(element_address);
    if (index_chain.size() >= 3) {
        MIRDropElementRef ref;
        if (index_chain.size() == 3) {
            ref = drop_flag_for_three_compressed_indices(
                base, element_path, index_chain
            );
            if (ref.valid() &&
                (ref.runtime_three_middle_template ||
                 ref.runtime_three_outer_template ||
                 ref.runtime_three_inner_template)) {
                const bool flat =
                    (ref.runtime_three_middle_template &&
                     ref.runtime_three_middle_flat) ||
                    (ref.runtime_three_outer_template &&
                     ref.runtime_three_outer_flat);
                const bool ok = flat
                                    ? clear_three_flat_leaf(ref, suffix, result)
                                    : clear_three_rows_leaf(ref, suffix, result);
                if (!ok) return false;
                builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                               {MIROperand::value(result.id, result.type)});
                return true;
            }
        }
        ref = drop_flag_for_runtime_tree(base, element_path, index_chain);
        if (ref.valid() && ref.runtime_tree) {
            if (!clear_runtime_tree_leaf(ref, suffix, result)) {
                return false;
            }
            builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                           {MIROperand::value(result.id, result.type)});
            return true;
        }
        return false;
    }

    auto* element_io = element->as_index_op_unsafe();
    Value* immediate = unwrap(element_io->parent_val);
    MIRDropElementRef ref;
    if (immediate != nullptr &&
        immediate->val_kind() == ValueKind::IndexOperator) {
        auto* parent_io = immediate->as_index_op_unsafe();
        std::vector<uint64_t> prefix;
        Value* before = unwrap(parent_io->parent_val);
        bool constants = true;
        while (before != nullptr &&
               before->val_kind() == ValueKind::IndexOperator) {
            auto* pio = before->as_index_op_unsafe();
            if (pio->idx == nullptr ||
                pio->idx->val_kind() != ValueKind::IntN) {
                constants = false;
                break;
            }
            prefix.push_back(
                pio->idx->as_int_num_value_unsafe()->get_num_value()
            );
            before = unwrap(pio->parent_val);
        }
        if (!constants) return false;
        std::reverse(prefix.begin(), prefix.end());

        ValueId outer = result.base_index_value;
        if (outer == MIR_INVALID_ID) {
            if (parent_io->idx != nullptr &&
                parent_io->idx->val_kind() == ValueKind::IntN) {
                const TypeId u64 = types_.u64_type();
                outer = builder_->const_int(
                    u64, module_.constants.add_int(
                        u64, parent_io->idx->as_int_num_value_unsafe()
                                ->get_num_value()
                    )
                );
            } else {
                return false;
            }
        }
        ValueId inner = dynamic_index;
        if (inner == MIR_INVALID_ID) {
            const TypeId u64 = types_.u64_type();
            inner = builder_->const_int(
                u64, module_.constants.add_int(u64, index)
            );
        }
        if (parent_io->idx != nullptr &&
            parent_io->idx->val_kind() == ValueKind::IntN &&
            element_io->idx != nullptr &&
            element_io->idx->val_kind() == ValueKind::IntN) {
            std::vector<uint64_t> constant_indices = {
                parent_io->idx->as_int_num_value_unsafe()->get_num_value(),
                element_io->idx->as_int_num_value_unsafe()->get_num_value()
            };
            ref = drop_flag_for_indices(
                base, element_path, constant_indices
            );
        } else {
            ref = drop_flag_for_two_dynamic_indices(
                base, element_path, prefix, outer, inner
            );
        }
        if (!ref.valid() && index_chain.size() == 2) {
            ref = drop_flag_for_runtime_tree(
                base, element_path, index_chain
            );
            if (ref.valid() && ref.runtime_tree) {
                if (!clear_runtime_tree_leaf(ref, suffix, result)) {
                    return false;
                }
                builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                               {MIROperand::value(result.id, result.type)});
                return true;
            }
        }
        if (!ref.valid()) return false;
    } else {
        if (dynamic_index != MIR_INVALID_ID) {
            ref = drop_flag_for_indices_dynamic(
                base, element_path, {}, dynamic_index
            );
        } else {
            ref = drop_flag_for_indices(
                base, element_path, {index}
            );
        }
        if (!ref.valid()) return false;
    }

    if (ref.runtime_rows != nullptr) {
        if (ref.dynamic_outer != MIR_INVALID_ID) {
            if (!clear_two_rows_leaf(ref, suffix, result)) return false;
        } else if (!clear_rows_leaf(
                       *ref.runtime_rows, ref.dynamic_index, suffix,
                       MIR_INVALID_ID, result)) {
            return false;
        }
        builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                       {MIROperand::value(result.id, result.type)});
        return true;
    }
    if (ref.template_node == nullptr) return false;

    const TypeId u32 = types_.u32_type();
    if (ref.flat_template) {
        MIRDropField* leaf =
            find_flat_leaf(ref.template_node->children, suffix);
        if (leaf == nullptr) {
            leaf = find_tree_leaf(ref.template_node->children, suffix);
        }
        if (leaf == nullptr) return false;
        const ConstantId mul_op = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Mul)
        );
        const ConstantId add_op = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)
        );
        const ValueId stride = builder_->const_int(
            u32, module_.constants.add_int(u32, ref.flat_inner_count)
        );
        const ValueId outer32 = builder_->cast(ref.dynamic_outer, u32);
        const ValueId inner32 = builder_->cast(ref.dynamic_index, u32);
        const ValueId flat = builder_->binary(
            builder_->binary(outer32, stride, mul_op, u32),
            inner32, add_op, u32
        );
        if (!clear_tree_leaf(leaf, flat, result)) return false;
    } else {
        MIRDropField* leaf =
            find_tree_leaf(ref.template_node->children, suffix);
        if (leaf == nullptr) return false;
        ValueId flag_index = MIR_INVALID_ID;
        if (leaf->flag_array != MIR_INVALID_ID) {
            if (ref.dynamic_index != MIR_INVALID_ID) {
                flag_index = builder_->cast(ref.dynamic_index, u32);
            } else if (ref.template_flag_index_const != MIR_INVALID_ID) {
                flag_index = builder_->const_int(
                    u32, module_.constants.add_int(
                        u32, ref.template_flag_index_const
                    )
                );
            } else if (!ref.indices.empty()) {
                flag_index = builder_->const_int(
                    u32, module_.constants.add_int(
                        u32, ref.indices.back()
                    )
                );
            } else {
                return false;
            }
        }
        if (!clear_tree_leaf(leaf, flag_index, result)) return false;
    }
    builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::value(result.id, result.type)});
    return true;
}

bool MIRLowerer::mark_field_moved(Value* value, MIRExprResult result,
                                  std::string& error) {
    // A fixed-array element move (`arr[0]`) is safe only when the array is an
    // owned local/async-frame value and the index is constant: clear that
    // element's drop flag and emit the move marker the MIR dataflow checks.
    {
        Value* probe = value;
        for (int guard = 0; guard < 4 && probe; ++guard) {
            if (probe->val_kind() == ValueKind::AccessChain) {
                auto* c = probe->as_access_chain_unsafe();
                if (c->values.size() == 1) { probe = c->values[0]; continue; }
                break;
            }
            if (probe->val_kind() == ValueKind::UnsafeValue) {
                auto* u = static_cast<UnsafeValue*>(probe);
                if (u->getValue()) { probe = u->getValue(); continue; }
                break;
            }
            break;
        }
        if (probe && probe->val_kind() == ValueKind::IndexOperator) {
            PlaceId element_base = MIR_INVALID_ID;
            uint64_t element_index = 0;
            BaseType* element_type = nullptr;
            BaseType* aggregate_type = nullptr;
            std::vector<std::string> element_path;
            ValueId element_dynamic_index = MIR_INVALID_ID;
            if (array_element_move_target(value, element_base, element_index,
                                          element_type, element_path,
                                          aggregate_type, result, error,
                                          element_dynamic_index)) {
                if (result.kind != MIRExprKind::Address) return true;
                const TypeId et = element_type ? types_.map(element_type)
                                               : MIR_INVALID_ID;
                const bool copying = et != MIR_INVALID_ID &&
                                     mir_type_is_copy(module_.types, et);
                const bool needs_drop =
                    element_type != nullptr &&
                    destructor_symbol(element_type) != MIR_INVALID_ID;
                if (!copying && needs_drop) {
                    MIRDestructible* owner = nullptr;
                    for (auto& d : destructibles_) {
                        if (d.place == element_base) { owner = &d; break; }
                    }
                    if (owner == nullptr && aggregate_type != nullptr &&
                        element_base < builder_->function().places.size() &&
                        builder_->function().places[element_base].storage_class ==
                            static_cast<uint8_t>(MIRStorageClass::Temporary)) {
                        register_destructible(element_base, aggregate_type, true);
                        cancel_stmt_temp(element_base);
                        for (size_t i = 0; i < call_temps_.size(); ++i) {
                            if (call_temps_[i].first == element_base) {
                                call_temps_.erase(call_temps_.begin() +
                                                  static_cast<long>(i));
                                break;
                            }
                        }
                    }
                    MIRDropElementRef ref;
                    if (element_dynamic_index != MIR_INVALID_ID) {
                        auto* io = probe->as_index_op_unsafe();
                        auto unwrap_index_value = [](Value* v) {
                            for (int guard = 0; guard < 8 && v; ++guard) {
                                if (v->val_kind() == ValueKind::AccessChain &&
                                    v->as_access_chain_unsafe()->values.size() == 1) {
                                    v = v->as_access_chain_unsafe()->values[0];
                                    continue;
                                }
                                if (v->val_kind() == ValueKind::UnsafeValue) {
                                    auto* u = static_cast<UnsafeValue*>(v);
                                    if (u->getValue()) {
                                        v = u->getValue();
                                        continue;
                                    }
                                }
                                break;
                            }
                            return v;
                        };
                        Value* immediate = unwrap_index_value(io->parent_val);
                        if (immediate != nullptr &&
                            immediate->val_kind() == ValueKind::IndexOperator) {
                            auto* parent_io = immediate->as_index_op_unsafe();
                            if (parent_io->idx != nullptr &&
                                parent_io->idx->val_kind() != ValueKind::IntN) {
                                if (result.base_index_value == MIR_INVALID_ID) {
                                    error = "SAFE-MOVE-004: the runtime outer "
                                            "array index was not lowered";
                                    return false;
                                }
                                Value* grand = unwrap_index_value(
                                    parent_io->parent_val
                                );
                                if (grand != nullptr &&
                                    grand->val_kind() ==
                                        ValueKind::IndexOperator &&
                                    grand->as_index_op_unsafe()->idx != nullptr &&
                                    grand->as_index_op_unsafe()->idx->val_kind() !=
                                        ValueKind::IntN &&
                                    result.base_outer_index_value !=
                                        MIR_INVALID_ID) {
                                    auto* grand_io =
                                        grand->as_index_op_unsafe();
                                    std::vector<uint64_t> three_prefix;
                                    Value* before = unwrap_index_value(
                                        grand_io->parent_val
                                    );
                                    bool constant_prefix = true;
                                    while (before != nullptr &&
                                           before->val_kind() ==
                                               ValueKind::IndexOperator) {
                                        auto* prefix_io =
                                            before->as_index_op_unsafe();
                                        if (prefix_io->idx == nullptr ||
                                            prefix_io->idx->val_kind() !=
                                                ValueKind::IntN) {
                                            constant_prefix = false;
                                            break;
                                        }
                                        three_prefix.push_back(
                                            prefix_io->idx
                                                ->as_int_num_value_unsafe()
                                                ->get_num_value()
                                        );
                                        before = unwrap_index_value(
                                            prefix_io->parent_val
                                        );
                                    }
                                    if (constant_prefix) {
                                        std::reverse(
                                            three_prefix.begin(),
                                            three_prefix.end()
                                        );
                                        ref = drop_flag_for_three_dynamic_indices(
                                            element_base, element_path,
                                            three_prefix,
                                            result.base_outer_index_value,
                                            result.base_index_value,
                                            element_dynamic_index
                                        );
                                    }
                                }
                                if (ref.valid()) {
                                    // resolved the three-runtime-index form
                                } else {
                                std::vector<uint64_t> two_prefix;
                                Value* before = unwrap_index_value(
                                    parent_io->parent_val
                                );
                                bool constant_prefix = true;
                                while (before != nullptr &&
                                       before->val_kind() ==
                                           ValueKind::IndexOperator) {
                                    auto* prefix_io =
                                        before->as_index_op_unsafe();
                                    if (prefix_io->idx == nullptr ||
                                        prefix_io->idx->val_kind() !=
                                            ValueKind::IntN) {
                                        constant_prefix = false;
                                        break;
                                    }
                                    two_prefix.push_back(
                                        prefix_io->idx
                                            ->as_int_num_value_unsafe()
                                            ->get_num_value()
                                    );
                                    before = unwrap_index_value(
                                        prefix_io->parent_val
                                    );
                                }
                                if (constant_prefix) {
                                    std::reverse(two_prefix.begin(),
                                                 two_prefix.end());
                                    ref = drop_flag_for_two_dynamic_indices(
                                        element_base, element_path, two_prefix,
                                        result.base_index_value,
                                        element_dynamic_index
                                    );
                                }
                                }
                            }
                        }
                        if (!ref.valid()) {
                            Value* middle =
                                unwrap_index_value(io->parent_val);
                            if (middle != nullptr &&
                                middle->val_kind() ==
                                    ValueKind::IndexOperator) {
                                auto* middle_io =
                                    middle->as_index_op_unsafe();
                                if (middle_io->idx != nullptr &&
                                    middle_io->idx->val_kind() ==
                                        ValueKind::IntN &&
                                    result.base_outer_index_value !=
                                        MIR_INVALID_ID) {
                                    Value* outer = unwrap_index_value(
                                        middle_io->parent_val
                                    );
                                    if (outer != nullptr &&
                                        outer->val_kind() ==
                                            ValueKind::IndexOperator) {
                                        auto* outer_io =
                                            outer->as_index_op_unsafe();
                                        if (outer_io->idx != nullptr &&
                                            outer_io->idx->val_kind() !=
                                                ValueKind::IntN) {
                                            std::vector<uint64_t> prefix;
                                            Value* before =
                                                unwrap_index_value(
                                                    outer_io->parent_val
                                                );
                                            bool constant_prefix = true;
                                            while (before != nullptr &&
                                                   before->val_kind() ==
                                                       ValueKind::IndexOperator) {
                                                auto* prefix_io =
                                                    before
                                                        ->as_index_op_unsafe();
                                                if (prefix_io->idx == nullptr ||
                                                    prefix_io->idx->val_kind() !=
                                                        ValueKind::IntN) {
                                                    constant_prefix = false;
                                                    break;
                                                }
                                                prefix.push_back(
                                                    prefix_io->idx
                                                        ->as_int_num_value_unsafe()
                                                        ->get_num_value()
                                                );
                                                before = unwrap_index_value(
                                                    prefix_io->parent_val
                                                );
                                            }
                                            if (constant_prefix) {
                                                std::reverse(prefix.begin(),
                                                             prefix.end());
                                                ref = drop_flag_for_dynamic_constant_dynamic(
                                                    element_base, element_path,
                                                    prefix,
                                                    result.base_outer_index_value,
                                                    middle_io->idx
                                                        ->as_int_num_value_unsafe()
                                                        ->get_num_value(),
                                                    element_dynamic_index
                                                );
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if (!ref.valid()) {
                            std::vector<uint64_t> prefix;
                            Value* parent = io->parent_val;
                            bool constant_prefix = true;
                            while (parent != nullptr &&
                                   parent->val_kind() == ValueKind::IndexOperator) {
                                auto* pio = parent->as_index_op_unsafe();
                                if (pio->idx == nullptr ||
                                    pio->idx->val_kind() != ValueKind::IntN) {
                                    constant_prefix = false;
                                    break;
                                }
                                prefix.push_back(
                                    pio->idx->as_int_num_value_unsafe()
                                        ->get_num_value());
                                parent = pio->parent_val;
                            }
                            if (constant_prefix) {
                                std::reverse(prefix.begin(), prefix.end());
                                ref = drop_flag_for_indices_dynamic(
                                    element_base, element_path, prefix,
                                    element_dynamic_index);
                            }
                        }
                    } else {
                        bool two_dynamic = false;
                        Value* immediate =
                            probe->as_index_op_unsafe()->parent_val;
                        if (immediate != nullptr &&
                            immediate->val_kind() == ValueKind::IndexOperator) {
                            auto* parent_io = immediate->as_index_op_unsafe();
                            if (parent_io->idx != nullptr &&
                                parent_io->idx->val_kind() != ValueKind::IntN) {
                                two_dynamic = true;
                                if (result.base_index_value == MIR_INVALID_ID) {
                                    error = "SAFE-MOVE-004: the runtime outer "
                                            "array index was not lowered";
                                    return false;
                                }
                                std::vector<uint64_t> two_prefix;
                                Value* before = parent_io->parent_val;
                                bool constant_prefix = true;
                                while (before != nullptr &&
                                       before->val_kind() ==
                                           ValueKind::IndexOperator) {
                                    auto* prefix_io =
                                        before->as_index_op_unsafe();
                                    if (prefix_io->idx == nullptr ||
                                        prefix_io->idx->val_kind() !=
                                            ValueKind::IntN) {
                                        constant_prefix = false;
                                        break;
                                    }
                                    two_prefix.push_back(
                                        prefix_io->idx
                                            ->as_int_num_value_unsafe()
                                            ->get_num_value()
                                    );
                                    before = prefix_io->parent_val;
                                }
                                if (!constant_prefix) {
                                    error = "SAFE-MOVE-004: a dynamic array move "
                                            "supports at most two runtime indices";
                                    return false;
                                }
                                std::reverse(two_prefix.begin(),
                                             two_prefix.end());
                                const TypeId u64 = types_.u64_type();
                                const ValueId inner_index = builder_->const_int(
                                    u64, module_.constants.add_int(
                                        u64, element_index
                                    )
                                );
                                ref = drop_flag_for_two_dynamic_indices(
                                    element_base, element_path, two_prefix,
                                    result.base_index_value, inner_index
                                );
                                if (!ref.valid()) {
                                    error = "SAFE-MOVE-004: cannot move a "
                                            "destructible array element whose "
                                            "runtime drop flag is not tracked";
                                    return false;
                                }
                            }
                        }
                        if (!two_dynamic) {
                            // A runtime index deeper in the chain (for example
                            // `arr[i][0][CONST]`) has no static row. Reject it
                            // instead of clearing an unrelated prefix flag.
                            Value* scan = immediate;
                            bool deeper_dynamic = false;
                            while (scan != nullptr &&
                                   scan->val_kind() == ValueKind::IndexOperator) {
                                auto* scan_io = scan->as_index_op_unsafe();
                                if (scan_io->idx != nullptr &&
                                    scan_io->idx->val_kind() != ValueKind::IntN) {
                                    deeper_dynamic = true;
                                    break;
                                }
                                scan = scan_io->parent_val;
                            }
                            if (deeper_dynamic) {
                                error = "SAFE-MOVE-004: a dynamic array move "
                                        "supports at most two leading runtime "
                                        "indices";
                                return false;
                            }
                            std::vector<uint64_t> constant_indices;
                            Value* cur = probe;
                            bool all_constant = true;
                            while (cur != nullptr &&
                                   cur->val_kind() == ValueKind::IndexOperator) {
                                auto* cur_io = cur->as_index_op_unsafe();
                                if (cur_io->idx == nullptr ||
                                    cur_io->idx->val_kind() != ValueKind::IntN) {
                                    all_constant = false;
                                    break;
                                }
                                constant_indices.push_back(
                                    cur_io->idx->as_int_num_value_unsafe()
                                        ->get_num_value()
                                );
                                cur = cur_io->parent_val;
                            }
                            if (!all_constant || constant_indices.empty()) {
                                error = "SAFE-MOVE-004: cannot resolve the "
                                        "constant array index chain";
                                return false;
                            }
                            std::reverse(constant_indices.begin(),
                                         constant_indices.end());
                            ref = drop_flag_for_indices(
                                element_base, element_path, constant_indices
                            );
                        }
                    }
                    if (!ref.valid()) {
                        const std::vector<ValueId> chain =
                            collect_index_addr_chain(result.id);
                        if (chain.size() == 3) {
                            ref = drop_flag_for_three_compressed_indices(
                                element_base, element_path, chain);
                        }
                        if (!ref.valid() && !chain.empty()) {
                            ref = drop_flag_for_runtime_tree(
                                element_base, element_path, chain);
                        }
                    }
                    if (!ref.valid()) {
                        error = "SAFE-MOVE-004: cannot move a destructible array "
                                "element whose element drop flag is not tracked; "
                                "move the array into a local and index it there";
                        return false;
                    }
                    if (ref.flat_template || ref.runtime_rows != nullptr) {
                        // Generated-glue elements own several leaf flags. The
                        // runtime row/template check proves every leaf live
                        // before the move clears them.
                        bool checked = false;
                        const bool constant_check =
                            ref.flat_template ||
                            ref.runtime_three_inner_template ||
                            ref.runtime_three_middle_template ||
                            ref.runtime_three_outer_template;
                        if (!emit_dynamic_element_read_check(
                                value, result, constant_check, checked,
                                error)) {
                            return false;
                        }
                        if (!checked) {
                            error = "SAFE-MOVE-004: cannot check the selected "
                                    "generated-glue array element before moving";
                            return false;
                        }
                    } else if ((element_dynamic_index != MIR_INVALID_ID ||
                                ref.dynamic_outer != MIR_INVALID_ID) &&
                               ref.flag.valid() &&
                               ref.template_node == nullptr &&
                               ref.flag_array == MIR_INVALID_ID &&
                               !ref.whole_children) {
                        // The runtime index may name an element that was never
                        // initialized. Check its flag before moving; a false
                        // flag aborts instead of reading uninitialized memory.
                        const TypeId bool_t = types_.bool_type();
                        const ValueId initialized =
                            ref.flag.place != MIR_INVALID_ID
                                ? builder_->load(ref.flag.place, bool_t)
                                : builder_->load_indirect(ref.flag.address, bool_t);
                        emit_abort_unless(initialized, "__chc_uninit_fail");
                    }
                    clear_element_drop_flag(ref);
                    builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                                   {MIROperand::value(result.id, result.type)});
                }
                return true;
            }
            auto* io = probe->as_index_op_unsafe();
            Value* base = io->parent_val;
            for (int guard = 0; guard < 4 && base; ++guard) {
                if (base->val_kind() == ValueKind::AccessChain) {
                    auto* chain = base->as_access_chain_unsafe();
                    if (chain->values.size() == 1) { base = chain->values[0]; continue; }
                    break;
                }
                if (base->val_kind() == ValueKind::UnsafeValue) {
                    auto* unsafe = static_cast<UnsafeValue*>(base);
                    if (unsafe->getValue()) { base = unsafe->getValue(); continue; }
                    break;
                }
                break;
            }
            BaseType* base_type = base ? base->getType() : nullptr;
            BaseType* base_canonical = base_type ? base_type->canonical() : nullptr;
            const bool fixed_array =
                base_canonical != nullptr &&
                base_canonical->kind() == BaseTypeKind::Array &&
                base_canonical->as_array_type_unsafe()->has_array_size();
            BaseType* et = probe->getType();
            BaseType* canonical = et ? et->canonical() : nullptr;
            if (fixed_array && canonical != nullptr &&
                canonical->requires_destructor()) {
                error = "SAFE-MOVE-004: cannot move a destructible array element "
                        "through a dynamic index, borrowed array, or an array "
                        "field; only a constant index into an owned fixed-size "
                        "array is supported";
                return false;
            }
            return true;
        }
    }
    {
        std::string indexed_error;
        if (mark_indexed_field_moved(value, result, indexed_error)) {
            return true;
        }
    }
    // A field selected from a temporary/expression has no named place whose
    // drop flags survive long enough to clear. Reject a destructor-bearing
    // move instead of letting the temporary and the destination both drop it.
    {
        Value* probe = value;
        for (int guard = 0; guard < 4 && probe; ++guard) {
            if (probe->val_kind() == ValueKind::AccessChain) {
                auto* c = probe->as_access_chain_unsafe();
                if (c->values.size() == 1) { probe = c->values[0]; continue; }
                if (c->values.size() > 1) {
                    Value* b = c->values[0];
                    for (int bg = 0; bg < 4 && b; ++bg) {
                        if (b->val_kind() == ValueKind::AccessChain) {
                            auto* bc = b->as_access_chain_unsafe();
                            if (bc->values.size() == 1) { b = bc->values[0]; continue; }
                            break;
                        }
                        break;
                    }
                    if (b != nullptr && b->val_kind() != ValueKind::Identifier) {
                        bool temporary_base = false;
                        if (result.kind == MIRExprKind::Address) {
                            const PlaceId root = address_root_place(
                                builder_->function(), static_cast<ValueId>(result.id));
                            if (root != MIR_INVALID_ID &&
                                root < builder_->function().places.size() &&
                                builder_->function().places[root].storage_class ==
                                    static_cast<uint8_t>(MIRStorageClass::Temporary)) {
                                temporary_base = true;
                            }
                        }
                        BaseType* ft = c->values.back()->getType();
                        if (!temporary_base && ft != nullptr &&
                            destructor_symbol(ft) != MIR_INVALID_ID) {
                            error = "SAFE-MOVE-004: cannot move a field with a "
                                    "destructor out of a temporary/expression; "
                                    "bind the value to a local first";
                            return false;
                        }
                    }
                }
                break;
            }
            break;
        }
    }
    PlaceId base = MIR_INVALID_ID;
    std::vector<std::string> path;
    BaseType* field_type = nullptr;
    BaseType* base_type = nullptr;
    if (!field_move_target(value, base, path, field_type, error, result,
                           &base_type)) {
        return true; // not a field lvalue: `*ptr`, `&value`, a call, ...
    }
    if (result.kind != MIRExprKind::Address) return true; // not a field move
    const TypeId ft = field_type ? types_.map(field_type) : MIR_INVALID_ID;
    const bool copying = ft != MIR_INVALID_ID &&
                         mir_type_is_copy(module_.types, ft);
    const bool needs_drop =
        field_type != nullptr && destructor_symbol(field_type) != MIR_INVALID_ID;
    if (base < builder_->function().places.size()) {
        const TypeId bt = builder_->function().places[base].type;
        if (bt < module_.types.types.size()) {
            const MIRTypeKind bk = module_.types.get(bt).kind;
            if ((bk == MIRTypeKind::Reference || bk == MIRTypeKind::Pointer) &&
                !copying && needs_drop) {
                error = "SAFE-MOVE-004: cannot move a non-Copy field with a "
                        "destructor through a reference or pointer; copy the "
                        "value or borrow the field";
                return false;
            }
        }
    }
    if (!copying && needs_drop && base < builder_->function().places.size()) {
        const TypeId bt = builder_->function().places[base].type;
        if (bt < module_.types.types.size() &&
            module_.types.get(bt).kind == MIRTypeKind::Variant) {
            // A pattern-bound payload aliases its variant, so the variant owns
            // the whole payload and has no per-field flag to clear. Copy the
            // payload into its reserved slots first (they live in the pattern's
            // scope): the variant is then moved, nothing can double-free, and
            // each slot tracks its fields - including the one taken here.
            ASTNode* binding = pattern_root_binding(value);
            if (binding != nullptr) {
                const MIRExprResult source = result;
                PlaceId payload_place = MIR_INVALID_ID;
                if (!materialize_pattern_payload(binding, base, payload_place, error)) {
                    return false;
                }
                // The payload now belongs to the materialized locals: mark the
                // whole source variant moved so it can never be moved again
                // while the same payload bits are still inside it.
                builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                               {MIROperand::value(source.id, source.type)});
                base = payload_place;
                VariantMemberParam* param = binding_param(binding);
                if (param != nullptr) base_type = param->type;
                // Track the move against the payload local's own move path (the
                // address above was computed while `binding` still aliased the
                // variant). A second move of the same field is then a move
                // error in the checker instead of a second ownership transfer.
                MIRExprResult fresh =
                    payload_field_address(base, path, field_type, error);
                if (!fresh.ok()) return false;
                result = fresh;
            }
        }
    }
    MIRDestructible* dest = find_destructible(base);
    if (dest == nullptr && needs_drop && !copying && base_type != nullptr &&
        base < builder_->function().places.size()) {
        const auto storage = static_cast<MIRStorageClass>(
            builder_->function().places[base].storage_class);
        if (storage == MIRStorageClass::Temporary) {
            // The temporary has no statement-end owner we can safely update
            // field-by-field. Register it as a block-scope destructible and
            // let the normal drop tree skip the moved field. This extends the
            // temporary's drop point to the enclosing block, but never moves
            // the field without clearing its flag.
            register_destructible(base, base_type, true);
            cancel_stmt_temp(base);
            for (size_t i = 0; i < call_temps_.size(); ++i) {
                if (call_temps_[i].first == base) {
                    call_temps_.erase(call_temps_.begin() + static_cast<long>(i));
                    break;
                }
            }
            for (auto& d : destructibles_) {
                if (d.place == base) { dest = &d; break; }
            }
        }
    }
    if (dest == nullptr) {
        if (needs_drop && !copying) {
            error = "SAFE-MOVE-004: cannot move a destructor-bearing field out of "
                    "a value whose drops are not tracked; move the whole value "
                    "or borrow the field";
            return false;
        }
        return true;
    }
    if (dest->fields.empty()) {
        const bool has_user_dtor =
            base < builder_->function().places.size() &&
            builder_->function().places[base].type < module_.types.types.size() &&
            (module_.types.get(builder_->function().places[base].type).flags &
             TF_USER_DESTRUCTOR) != 0;
        const auto storage = base < builder_->function().places.size()
                                 ? static_cast<MIRStorageClass>(
                                       builder_->function().places[base].storage_class)
                                 : MIRStorageClass::Local;
        if (!copying && needs_drop &&
            (has_user_dtor || dest->raw_escaped ||
             storage == MIRStorageClass::FrameField ||
             storage == MIRStorageClass::FramePtr ||
             storage == MIRStorageClass::Global ||
             storage == MIRStorageClass::Temporary)) {
            error = "SAFE-MOVE-004: cannot move a non-Copy field out of a value "
                    "whose field drops are not tracked (user destructor, async "
                    "frame, global, or temporary); move the whole value or "
                    "borrow it";
            return false;
        }
        if (!copying && needs_drop) {
            builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                           {MIROperand::value(result.id, result.type)});
        }
        return true;
    }
    MIRDropField* node = drop_field_for_path(base, path);
    if (node == nullptr) {
        // A field with no destructor needs no drop flag; moving it only
        // affects the move-path dataflow (which the marker below updates).
        if (copying || !needs_drop) {
            return true;
        }
        error = "SAFE-MOVE-004: cannot move a non-Copy field through a value "
                "whose field drops are not fully tracked; move the whole value "
                "or borrow it";
        return false;
    }
    if (dest != nullptr) dest->field_moved = true;
    if (node->flag != MIR_INVALID_ID) {
        builder_->set_drop(node->flag, false);
    }
    set_drop_fields(node->children, false);
    if (!copying && needs_drop) {
        builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                       {MIROperand::value(result.id, result.type)});
    }
    return true;
}

void MIRLowerer::mark_path_initialized(PlaceId place,
                                       const std::vector<std::string>& path) {
    MIRDropField* node = drop_field_for_path(place, path);
    if (!node) return;
    if (node->flag_array != MIR_INVALID_ID) {
        set_flag_array(node->flag_array, node->flag_count, true);
    } else if (node->flag != MIR_INVALID_ID) {
        builder_->set_drop(node->flag, true);
    }
    set_drop_fields(node->children, true);
}

void MIRLowerer::mark_raw_escaped(PlaceId place) {
    for (auto& d : destructibles_) {
        if (d.place != place || d.fields.empty()) continue;
        if (place < builder_->function().places.size()) {
            builder_->function().places[place].raw_escaped = true;
        }
        if (d.field_moved) {
            // A moved-out field must not be destroyed by a whole-value drop.
            // Keep the per-field flags; raw writes may make the result leak,
            // but cannot double-drop.
            return;
        }
        d.raw_escaped = true;
        // The whole-value path takes over: arm the root flag at the escape
        // point (the raw pointer may write subobjects the flags don't see).
        builder_->set_drop(d.flag, true);
        return;
    }
}

void MIRLowerer::mark_member_initialized(PlaceId place) {
    if (place >= builder_->function().places.size()) return;
    const uint32_t path = builder_->function().places[place].move_path_id;
    if (path == MIR_INVALID_ID) return;
    // Only a value with no owned subobjects: a user destructor may read any
    // member, but a whole-value drop must not destroy uninitialized owned
    // fields.
    if (builder_->function().move_paths[path].first_child != MIR_INVALID_ID) return;
    for (auto& d : destructibles_) {
        if (d.place != place) continue;
        if (!d.fields.empty()) return;
        builder_->set_drop(d.flag, true);
        return;
    }
}

void MIRLowerer::destroy_field_wise(MIRDestructible& d) {
    if (d.fields.empty()) return;
    if (d.place >= builder_->function().places.size()) return;
    const TypeId pt = builder_->function().places[d.place].type;
    const ValueId self_ptr = builder_->address_of(
        d.place, types_.pointer_type(pt, true)
    );
    if (d.fields.size() == 1 && d.fields[0].element_template) {
        BaseType* canon = d.fields[0].type ? d.fields[0].type->canonical() : nullptr;
        if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
            destroy_array_template(
                self_ptr, canon->as_array_type_unsafe()->elem_type,
                d.fields[0].children, d.fields[0].array_count
            );
            return;
        }
    }
    if (d.fields.size() == 1 && d.fields[0].flag_array != MIR_INVALID_ID) {
        BaseType* canon = d.fields[0].type ? d.fields[0].type->canonical() : nullptr;
        if (canon != nullptr && canon->kind() == BaseTypeKind::Array) {
            destroy_flag_array(
                self_ptr, canon->as_array_type_unsafe()->elem_type,
                d.fields[0].flag_array, d.fields[0].flag_count
            );
            return;
        }
    }
    if (d.fields[0].array_index != MIR_INVALID_ID) {
        // Fixed-array elements are destroyed last-to-first, matching the
        // whole-array `drop` the emitter expands.
        destroy_array_drop_fields(self_ptr, d.fields, d.fields[0].type);
        return;
    }
    destroy_drop_fields(self_ptr, d.fields);
}

void MIRLowerer::maybe_register_call_temp(Value* v, MIRExprResult r) {
    if (r.kind != MIRExprKind::Place || !v) return;
    if (v->val_kind() == ValueKind::AccessChain) {
        auto* c = v->as_access_chain_unsafe();
        if (c->values.size() == 1) v = c->values[0];
    }
    if (v->val_kind() != ValueKind::FunctionCall) return;
    register_stmt_temp(static_cast<PlaceId>(r.id), v->getType());
}

void MIRLowerer::destroy_call_temp(Value* v, MIRExprResult r) {
    if (r.kind != MIRExprKind::Place || !v) return;
    if (v->val_kind() == ValueKind::AccessChain) {
        auto* c = v->as_access_chain_unsafe();
        if (c->values.size() == 1) v = c->values[0];
    }
    if (v->val_kind() != ValueKind::FunctionCall) return;
    register_stmt_temp(static_cast<PlaceId>(r.id), v->getType());
}

void MIRLowerer::register_stmt_temp(PlaceId place, BaseType* type) {
    if (place == MIR_INVALID_ID || !type) return;
    if (destructor_symbol(type) == MIR_INVALID_ID) return;
    for (auto& t : stmt_temps_) {
        if (t.first == place) return;
    }
    for (const MIRDestructible& d : destructibles_) {
        if (d.place == place) return;
    }
    if (temp_extension_operand_) {
        register_extended_temp(place, type);
        return;
    }
    stmt_temps_.emplace_back(place, type);
}

void MIRLowerer::register_extended_temp(PlaceId place, BaseType* type) {
    for (const MIRDestructible& d : destructibles_) {
        if (d.place == place) return;
    }
    // A temp first seen outside an extending position is moved to the block
    // cleanup list; it must not also be destroyed at the statement end.
    for (size_t i = 0; i < stmt_temps_.size(); ++i) {
        if (stmt_temps_[i].first == place) {
            stmt_temps_.erase(stmt_temps_.begin() + static_cast<long>(i));
            break;
        }
    }
    const size_t before = destructibles_.size();
    register_destructible(place, type, true);
    if (destructibles_.size() == before) return;

    // The temporary is created while evaluating the initializer, so it is
    // dropped after the variable it initializes. Keep the cleanup vector in
    // reverse-creation order by inserting it immediately before its owner.
    MIRDestructible entry = std::move(destructibles_.back());
    destructibles_.pop_back();
    size_t at = destructibles_.size();
    if (extension_anchor_ != MIR_INVALID_ID) {
        for (size_t i = 0; i < destructibles_.size(); ++i) {
            if (destructibles_[i].place == extension_anchor_) {
                at = i;
                break;
            }
        }
    }
    destructibles_.insert(destructibles_.begin() + static_cast<long>(at),
                          std::move(entry));

    // End the temporary's storage with the block as well (S4.4c), using the
    // same position so the StorageDead order mirrors the cleanup order.
    size_t sat = scope_places_.size();
    if (extension_anchor_ != MIR_INVALID_ID) {
        for (size_t i = 0; i < scope_places_.size(); ++i) {
            if (scope_places_[i] == extension_anchor_) {
                sat = i;
                break;
            }
        }
    }
    scope_places_.insert(scope_places_.begin() + static_cast<long>(sat), place);
}

void MIRLowerer::cancel_stmt_temp(PlaceId place) {
    for (size_t i = 0; i < stmt_temps_.size(); ++i) {
        if (stmt_temps_[i].first == place) {
            stmt_temps_.erase(stmt_temps_.begin() + static_cast<long>(i));
            return;
        }
    }
}

void MIRLowerer::flush_stmt_temps(size_t mark) {
    for (size_t i = mark; i < stmt_temps_.size(); ++i) {
        const SymbolId dtor = destructor_symbol(stmt_temps_[i].second);
        if (dtor == MIR_INVALID_ID) continue;
        builder_->destroy(stmt_temps_[i].first, dtor);
        // The temporary's storage ends with the statement. This is what lets
        // SAFE-LIFE-002 reject a reference that outlives a non-extended
        // temporary (`f(&make())` used after the call).
        builder_->storage_dead(stmt_temps_[i].first);
    }
    stmt_temps_.resize(mark);
}
MIRExprResult MIRLowerer::lower_arg_converted(Value* arg, BaseType* param_type,
                                              std::string& error) {
    // A1.11: take a pending construct-in-destination context for this value.
    MIRConstructDest dest;
    bool has_dest = false;
    if (has_pending_dest_) {
        dest = pending_dest_;
        has_dest = true;
        has_pending_dest_ = false;
    }
    BaseType* conv_type = param_type;
    if (param_type) {
        if (param_type->kind() == BaseTypeKind::Reference) {
            conv_type = param_type->as_reference_type()->type;
        } else if (param_type->kind() == BaseTypeKind::Pointer) {
            conv_type = param_type->as_pointer_type()->type;
        }
    }
    // an untyped constructor call for the parameter's own type
    // (`std::string_view("...")`): the callee identifier may not be linked, so
    // match its name against the parameter type and construct directly.
    if (conv_type && arg && arg->val_kind() == ValueKind::FunctionCall) {
        auto* acall = arg->as_func_call_unsafe();
        // a view, not a `std::string`: this runs for every call argument that is
        // itself a call, and the name is only compared below
        chem::string_view cname;
        bool have = false;
        if (acall->parent_val) {
            if (acall->parent_val->val_kind() == ValueKind::Identifier) {
                cname = acall->parent_val->as_identifier_unsafe()->value;
                have = true;
            } else if (acall->parent_val->val_kind() == ValueKind::AccessChain) {
                auto* ch = acall->parent_val->as_access_chain_unsafe();
                if (!ch->values.empty()) {
                    cname = member_name_view(ch->values.back());
                    have = !cname.empty();
                }
            }
        }
        ASTNode* ln = conv_type->get_direct_linked_canonical_node();
        if (!ln) ln = conv_type->get_direct_linked_node();
        if ((!ln || ln->kind() != ASTNodeKind::StructDecl) &&
            conv_type->kind() == BaseTypeKind::Generic) {
            if (auto* g = conv_type->as_generic_type()) {
                if (g->referenced) {
                    ln = g->referenced->get_direct_linked_canonical_node();
                    if (!ln) ln = g->referenced->get_direct_linked_node();
                }
            }
        }
        if (have && ln && ln->kind() == ASTNodeKind::StructDecl) {
            auto* sd = ln->as_struct_def_unsafe();
            if (sd->name_view() ==
                chem::string_view(cname.data(), static_cast<unsigned>(cname.size()))) {
                FunctionDeclaration* ctor = sd->constructor_func(acall->values);
                if (!ctor && acall->values.empty()) ctor = conv_type->get_def_constructor();
                const TypeId mt = types_.map(conv_type);
                const bool use_dest_place = has_dest && dest.is_place() &&
                                            dest.type == mt && construct_in_dest_enabled();
                const PlaceId tmp = use_dest_place
                    ? dest.place
                    : builder_->alloc_place(mt, MIRStorageClass::Temporary);
                MIRArgScope _ag_scope(*this);
                std::vector<MIROperand>& cargs = _ag_scope.v;
                const bool ctor_self = ctor && ctor->get_self_param() != nullptr;
                if (!lower_call_args_for(ctor, ctor_self, acall->values, cargs, error)) {
                    return MIRExprResult::error();
                }
                if (ctor && !append_default_args(ctor, acall->values.size(), ctor_self, cargs,
                                                 error)) {
                    return MIRExprResult::error();
                }
                if (ctor && ctor->is_comptime() && comptime_eval_) {
                    Value* ev = comptime_eval_(acall, ctor);
                    if (ev) return lower_expr_with_dest(ev, has_dest, dest, error);
                }
                if (ctor) {
                    const SymbolId sym = intern_function(ctor);
                    builder_->zero_init(tmp);
                    builder_->init(tmp, sym, cargs.data(), static_cast<uint32_t>(cargs.size()));
                }
                MIRExprResult out = MIRExprResult::place(tmp, mt);
                if (use_dest_place) out.constructed_in_dest = true;
                return out;
            }
        }
    }
    if (conv_type) {
        // A named function converted to a callable instance needs a
        // capturing-ABI thunk: the instance always invokes its stored function
        // as `fn(void* data, ...)`, while the named function has no hidden data
        // pointer. Wrap it before the lambda path (which only matches lambda
        // literals).
        BaseType* conv_canon = conv_type->canonical();
        CapturingFunctionType* named_cap =
            conv_canon ? conv_canon->get_cap_func_type() : nullptr;
        if (named_cap == nullptr && conv_type) {
            named_cap = conv_type->get_cap_func_type();
        }
        Value* named_arg = arg;
        while (named_arg != nullptr) {
            if (named_arg->val_kind() == ValueKind::UnsafeValue) {
                named_arg = static_cast<UnsafeValue*>(named_arg)->getValue();
            } else if (named_arg->val_kind() == ValueKind::CastedValue) {
                named_arg = named_arg->as_casted_value_unsafe()->value;
            } else if (named_arg->val_kind() == ValueKind::ReferenceOfValue) {
                named_arg = named_arg->as_reference_of_value_unsafe()->value;
            } else if (named_arg->val_kind() == ValueKind::AddrOfValue) {
                named_arg = named_arg->as_addr_of_value_unsafe()->value;
            } else {
                break;
            }
        }
        if (named_cap != nullptr && named_arg != nullptr &&
            named_arg->val_kind() != ValueKind::Identifier &&
            named_arg->val_kind() != ValueKind::AccessChain &&
            named_arg->val_kind() != ValueKind::GenericInstIdentifier) {
            named_arg = nullptr;
        }
        if (named_cap != nullptr && named_arg != nullptr) {
            ASTNode* named_linked = named_arg->linked_node();
            if (named_linked != nullptr &&
                named_linked->kind() == ASTNodeKind::FunctionDecl) {
                FunctionDeclaration* nfd = named_linked->as_function_unsafe();
                FunctionType* target_ft = named_cap->get_func_type();
                if (target_ft == nullptr || !target_ft->equal_type(nfd)) {
                    error = "named function signature does not match the callable type";
                    return MIRExprResult::error();
                }
                BaseType* inst = named_cap->instance_type
                                     ? const_cast<BaseType*>(named_cap->instance_type.getType())
                                     : nullptr;
                if (inst == nullptr) {
                    error = "callable type has no function instance";
                    return MIRExprResult::error();
                }
                return materialize_named_function_instance(nfd, inst, error);
            }
        }
        // an untyped struct literal (`f({ a: 1, b: 2 })`) takes its type from the
        // expected parameter/return type
        if (arg && arg->val_kind() == ValueKind::StructValue) {
            BaseType* at = arg->getType();
            ASTNode* an = at ? at->get_direct_linked_canonical_node() : nullptr;
            if (!an) {
                BaseType* saved = expected_struct_type_;
                expected_struct_type_ = conv_type;
                MIRExprResult r = lower_expr_with_dest(arg, has_dest, dest, error);
                expected_struct_type_ = saved;
                return r;
            }
        }
        // a lambda converted to a `std::function` is wrapped by the instance
        // type's comptime `make` constructor (fn ptr + closure data)
        //
        // The lambda is looked for through `unsafe(..)`/`as`/single-step access
        // chains: those are compile-time markers, and a lambda behind one is
        // still a lambda. Missing that made `var cb = unsafe((|&h|(x) => ..))`
        // store the bare trampoline pointer in the instance struct, which the C
        // backend rejects ("cannot convert 'int (*)(void*, int)' to struct ...").
        Value* lambda_arg = arg;
        while (lambda_arg != nullptr) {
            if (lambda_arg->val_kind() == ValueKind::UnsafeValue) {
                lambda_arg = static_cast<UnsafeValue*>(lambda_arg)->getValue();
            } else if (lambda_arg->val_kind() == ValueKind::CastedValue) {
                lambda_arg = lambda_arg->as_casted_value_unsafe()->value;
            } else {
                break;
            }
        }
        CapturingFunctionType* cap = nullptr;
        if (conv_type) cap = conv_type->get_cap_func_type();
        if (!cap && lambda_arg && lambda_arg->val_kind() == ValueKind::LambdaFunc && lambda_arg->getType()) {
            cap = lambda_arg->getType()->get_cap_func_type();
        }
        // `std::function<T>` may resolve to the instance struct directly (a
        // `%capture` typealias instantiation), so also accept a struct target
        BaseType* cap_inst = cap ? const_cast<BaseType*>(cap->instance_type.getType()) : nullptr;
        if (!cap_inst && conv_type) {
            ASTNode* cln = conv_type->get_direct_linked_canonical_node();
            if (cln && cln->kind() == ASTNodeKind::StructDecl) {
                cap_inst = cln->as_struct_def_unsafe()->known_type();
            }
        }
        if (cap_inst && lambda_arg && lambda_arg->val_kind() == ValueKind::LambdaFunc) {
            // A1.9: a capturing lambda proven non-escaping by the conservative
            // local analysis keeps its capture environment in the enclosing
            // frame; bypass make2's heap allocation and build the unchanged
            // 80-byte callable instance in place. Any uncertainty falls
            // through to the original make/make2 path.
            bool stack_optimized = false;
            MIRExprResult stack_res = try_materialize_stack_closure(
                lambda_arg->as_lambda_func_unsafe(), arg, cap_inst,
                stack_optimized, error);
            if (!stack_res.ok()) return stack_res;
            if (stack_optimized) return stack_res;
            BaseType* inst = cap_inst;
            FunctionDeclaration* imp = nullptr;
            ASTNode* in = inst ? inst->get_direct_linked_canonical_node() : nullptr;
            if (in && in->kind() == ASTNodeKind::StructDecl) {
                // the closure wrapper is the instance type's `make` constructor
                ASTNode* mk = in->as_struct_def_unsafe()->child("make");
                if (mk && mk->kind() == ASTNodeKind::FunctionDecl) {
                    imp = mk->as_function_unsafe();
                }
            }
            if (!imp && inst) imp = inst->implicit_constructor_for(lambda_arg);
            if (imp) {
                // an `@expand` lambda constructor is lowered at this site
                if (is_comptime_template_fn(imp)) {
                    std::vector<Value*> one{lambda_arg};
                    return inline_comptime_template(imp, MIRExprResult::void_result(), nullptr,
                                                    one, error);
                }
                if (imp->is_comptime() && comptime_ctor_eval_) {
                    Value* ev = comptime_ctor_eval_(imp, lambda_arg);
                    if (ev) return lower_expr_with_dest(ev, has_dest, dest, error);
                }
                const TypeId mt = types_.map(inst);
                const bool use_dest_place = has_dest && dest.is_place() &&
                                            dest.type == mt && construct_in_dest_enabled();
                const PlaceId tmp = use_dest_place
                    ? dest.place
                    : builder_->alloc_place(mt, MIRStorageClass::Temporary);
                MIRArgScope _ag_scope(*this);
                std::vector<MIROperand>& cargs = _ag_scope.v;
                std::vector<Value*> one{lambda_arg};
                if (!lower_call_args(one, cargs, error)) return MIRExprResult::error();
                const SymbolId sym = intern_function(imp);
                builder_->init(tmp, sym, cargs.data(), static_cast<uint32_t>(cargs.size()));
                MIRExprResult out = MIRExprResult::place(tmp, mt);
                if (use_dest_place) out.constructed_in_dest = true;
                return out;
            }
        }
        FunctionDeclaration* imp = nullptr;
        ASTNode* ln = conv_type->get_direct_linked_canonical_node();
        if (ln && ln->kind() == ASTNodeKind::StructDecl) {
            imp = ln->as_struct_def_unsafe()->implicit_constructor_func(arg);
        }
        if (!imp) imp = conv_type->implicit_constructor_for(arg);
        if (imp) {
            // an `@expand` implicit constructor is lowered at this site; the
            // interpreter would otherwise return an eagerly-built struct value
            if (is_comptime_template_fn(imp)) {
                std::vector<Value*> one{arg};
                return inline_comptime_template(imp, MIRExprResult::void_result(), nullptr,
                                                one, error);
            }
            if (imp->is_comptime() && comptime_ctor_eval_) {
                Value* ev = comptime_ctor_eval_(imp, arg);
                if (ev) return lower_expr_with_dest(ev, has_dest, dest, error);
            }
            const TypeId mt = types_.map(conv_type);
            const bool use_dest_place = has_dest && dest.is_place() &&
                                        dest.type == mt && construct_in_dest_enabled();
            const PlaceId tmp = use_dest_place
                ? dest.place
                : builder_->alloc_place(mt, MIRStorageClass::Temporary);
            MIRArgScope _ag_scope(*this);
            std::vector<MIROperand>& cargs = _ag_scope.v;
            std::vector<Value*> one{arg};
            if (!lower_call_args(one, cargs, error)) return MIRExprResult::error();
            const SymbolId sym = intern_function(imp);
            builder_->init(tmp, sym, cargs.data(), static_cast<uint32_t>(cargs.size()));
            MIRExprResult out = MIRExprResult::place(tmp, mt);
            if (use_dest_place) out.constructed_in_dest = true;
            return out;
        }
    }
    return lower_expr_with_dest(arg, has_dest, dest, error);
}

bool MIRLowerer::push_call_arg(MIRExprResult r, std::vector<MIROperand>& args,
                               std::string& error) {
    if (r.kind == MIRExprKind::Place) {
        const PlaceId pid = static_cast<PlaceId>(r.id);
        const TypeId pt = builder_->function().places[pid].type;
        const MIRTypeRecord& prec = module_.types.get(pt);
        if (prec.kind == MIRTypeKind::Pointer || prec.kind == MIRTypeKind::Reference) {
            args.push_back(MIROperand::value(builder_->load(pid, pt), pt));
        } else if (prec.kind == MIRTypeKind::Array) {
            // arrays decay to a pointer to their first element
            const TypeId eptr = types_.pointer_type(prec.element, false);
            args.push_back(MIROperand::value(builder_->address_of(pid, eptr), eptr));
        } else if (abi::is_aggregate(module_, pt)) {
            const TypeId ptrt = types_.pointer_type(pt, false);
            args.push_back(MIROperand::value(builder_->address_of(pid, ptrt), ptrt));
        } else {
            // a typedef struct (e.g. a dynamic fat pointer) is passed by value
            args.push_back(MIROperand::value(builder_->load(pid, pt), pt));
        }
    } else if (r.kind == MIRExprKind::Address) {
        args.push_back(MIROperand::value(static_cast<ValueId>(r.id), r.type));
    } else if (r.kind == MIRExprKind::Void) {
        error = "void expression used as a call argument";
        return false;
    } else {
        args.push_back(MIROperand::value(static_cast<ValueId>(r.id), r.type));
    }
    return true;
}

bool MIRLowerer::append_default_args(FunctionDeclaration* fd, size_t provided,
                                     bool self_included, std::vector<MIROperand>& args,
                                     std::string& error) {
    if (!fd) return true;
    auto& params = fd->params;
    const size_t offset = self_included ? 1 : 0;
    for (size_t i = provided + offset; i < params.size(); ++i) {
        if (fd->isVariadic() && i + 1 == params.size()) break; // variadic tail
        Value* dv = params[i]->defValue;
        if (!dv) {
            error = "missing required argument '" +
                    std::string(params[i]->name.data(), params[i]->name.size()) + "'";
            return false;
        }
        MIRExprResult r = lower_arg_converted(dv, params[i]->type, error);
        if (!r.ok()) return false;
        if (!push_call_arg(r, args, error)) return false;
    }
    return true;
}

MIRExprResult MIRLowerer::lower_member_chain(Value* const* values, size_t count,
                                             std::string& error) {
    if (count == 0) {
        error = "empty member chain";
        return MIRExprResult::error();
    }
    MIRExprResult first = lower_expr(values[0], error);
    if (!first.ok()) return first;
    if (count == 1) return first;
    // a struct-returning call used as a member/index base owns a temporary. A
    // scalar field read destroys it immediately (statement-local); an aggregate
    // field address escapes, so it is kept alive until the enclosing scope ends.
    const bool base_is_call = (values[0]->val_kind() == ValueKind::FunctionCall);
    PlaceId cur_place = MIR_INVALID_ID;
    ValueId cur_ptr = MIR_NULL;
    bool have_ptr = false;
    if (first.kind == MIRExprKind::Place) {
        cur_place = static_cast<PlaceId>(first.id);
    } else if (first.kind == MIRExprKind::Value || first.kind == MIRExprKind::Address) {
        cur_ptr = static_cast<ValueId>(first.id);
        have_ptr = true;
    } else {
        error = "member access base is not a place or pointer";
        return MIRExprResult::error();
    }
    bool base_checked =
        first.kind == MIRExprKind::Address &&
        first.id < builder_->function().values.size() &&
        (builder_->function().values[first.id].flags & VF_INIT_CHECKED) != 0;
    // A field selected from a runtime-indexed array element keeps the lowered
    // element indices so a field move can resolve the element's drop flags.
    auto carry_indices = [&](MIRExprResult r) {
        r.index_value = first.index_value;
        r.base_index_value = first.base_index_value;
        r.base_outer_index_value = first.base_outer_index_value;
        return r;
    };
    // A scalar read through a runtime-selected element checks the element's
    // liveness first. The derived field address carries VF_INIT_CHECKED so the
    // MIR move checker knows the read is guarded.
    auto ensure_read_checked = [&](bool constant_check) -> bool {
        if (base_checked) return true;
        Value* base_expr = values[0];
        for (int guard = 0; guard < 4 && base_expr; ++guard) {
            if (base_expr->val_kind() == ValueKind::AccessChain &&
                base_expr->as_access_chain_unsafe()->values.size() == 1) {
                base_expr = base_expr->as_access_chain_unsafe()->values[0];
                continue;
            }
            if (base_expr->val_kind() == ValueKind::UnsafeValue) {
                auto* u = static_cast<UnsafeValue*>(base_expr);
                if (u->getValue()) { base_expr = u->getValue(); continue; }
            }
            break;
        }
        if (base_expr == nullptr ||
            base_expr->val_kind() != ValueKind::IndexOperator) {
            return true;
        }
        if (first.kind != MIRExprKind::Address) return true;
        if (first.id < builder_->function().values.size() &&
            (builder_->function().values[first.id].flags & VF_INIT_CHECKED) != 0) {
            return true;
        }
        bool checked = false;
        if (!emit_dynamic_element_read_check(base_expr, first, constant_check,
                                             checked, error)) {
            return false;
        }
        if (checked) base_checked = true;
        return true;
    };
    for (size_t i = 1; i < count; ++i) {
        std::string fname;
        if (!member_field_path(values[i - 1], values[i], fname, error)) return MIRExprResult::error();
        const ConstantId fc = module_.constants.add_string(
            MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
        const TypeId ft = types_.map(values[i]->getType());
        const bool last = (i + 1 == count);
        if (!have_ptr) {
            if (last) {
                if (abi::is_aggregate(module_, ft)) {
                    if (!ensure_read_checked(true)) return MIRExprResult::error();
                    const ValueId faddr = builder_->field_addr(cur_place, fc, ft);
                    if (base_checked) {
                        builder_->function().values[faddr].flags |=
                            VF_INIT_CHECKED;
                    }
                    if (base_is_call) maybe_register_call_temp(values[0], first);
                    return carry_indices(MIRExprResult::address(faddr, ft));
                }
                if (!ensure_read_checked(false)) return MIRExprResult::error();
                if (base_checked) {
                    const ValueId faddr =
                        builder_->field_addr(cur_place, fc, ft);
                    builder_->function().values[faddr].flags |=
                        VF_INIT_CHECKED;
                    const ValueId lv = builder_->load_indirect(faddr, ft);
                    if (base_is_call) destroy_call_temp(values[0], first);
                    return carry_indices(MIRExprResult::value(lv, ft));
                }
                const ValueId lv = builder_->field_load(cur_place, fc, ft);
                if (base_is_call) destroy_call_temp(values[0], first);
                return carry_indices(MIRExprResult::value(lv, ft));
            }
            const ValueId faddr = builder_->field_addr(cur_place, fc, ft);
            if (base_checked) {
                builder_->function().values[faddr].flags |= VF_INIT_CHECKED;
            }
            const MIRTypeRecord& ftr = module_.types.get(ft);
            cur_ptr = (ftr.kind == MIRTypeKind::Pointer ||
                       ftr.kind == MIRTypeKind::Reference)
                          ? builder_->load_indirect(faddr, ft)
                          : faddr;
            have_ptr = true;
        } else {
            if (last) {
                if (abi::is_aggregate(module_, ft)) {
                    if (!ensure_read_checked(true)) return MIRExprResult::error();
                    const ValueId faddr =
                        builder_->field_addr_ptr(cur_ptr, fc, ft);
                    if (base_checked) {
                        builder_->function().values[faddr].flags |=
                            VF_INIT_CHECKED;
                    }
                    if (base_is_call) maybe_register_call_temp(values[0], first);
                    return carry_indices(MIRExprResult::address(faddr, ft));
                }
                if (!ensure_read_checked(false)) return MIRExprResult::error();
                if (base_checked) {
                    const ValueId faddr =
                        builder_->field_addr_ptr(cur_ptr, fc, ft);
                    builder_->function().values[faddr].flags |=
                        VF_INIT_CHECKED;
                    const ValueId lv = builder_->load_indirect(faddr, ft);
                    if (base_is_call) destroy_call_temp(values[0], first);
                    return carry_indices(MIRExprResult::value(lv, ft));
                }
                const ValueId lv =
                    builder_->field_load_ptr(cur_ptr, fc, ft);
                if (base_is_call) destroy_call_temp(values[0], first);
                return carry_indices(MIRExprResult::value(lv, ft));
            }
            const ValueId faddr = builder_->field_addr_ptr(cur_ptr, fc, ft);
            if (base_checked) {
                builder_->function().values[faddr].flags |= VF_INIT_CHECKED;
            }
            const MIRTypeRecord& ftr = module_.types.get(ft);
            cur_ptr = (ftr.kind == MIRTypeKind::Pointer ||
                       ftr.kind == MIRTypeKind::Reference)
                          ? builder_->load_indirect(faddr, ft)
                          : faddr;
        }
    }
    error = "empty member chain";
    return MIRExprResult::error();
}

MIRExprResult MIRLowerer::lower_variant_payload(VariantCaseVariable* var, bool as_address,
                                                std::string& error) {
    if (!var || !var->member_param) {
        error = "invalid variant case variable";
        return MIRExprResult::error();
    }
    SwitchStatement* sw = var->parent();
    VariantMember* vm = var->member_param->parent();
    if (!sw || !sw->expression || !vm) {
        error = "variant case variable has no switch expression";
        return MIRExprResult::error();
    }
    MIRExprResult base = lower_expr(sw->expression, error);
    if (!base.ok()) return base;
    const std::string mname(vm->name.data(), vm->name.size());
    const std::string pname(var->member_param->name.data(), var->member_param->name.size());
    const std::string fname = mname + "." + pname;
    const ConstantId fc = module_.constants.add_string(
        MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
    const TypeId ft = types_.map(var->known_type());
    if (base.kind == MIRExprKind::Place) {
        const PlaceId bp = static_cast<PlaceId>(base.id);
        if (as_address || abi::is_aggregate(module_, ft)) {
            return MIRExprResult::address(builder_->field_addr(bp, fc, ft), ft);
        }
        return MIRExprResult::value(builder_->field_load(bp, fc, ft), ft);
    }
    if (base.kind == MIRExprKind::Address || base.kind == MIRExprKind::Value) {
        const ValueId bv = static_cast<ValueId>(base.id);
        if (as_address || abi::is_aggregate(module_, ft)) {
            return MIRExprResult::address(builder_->field_addr_ptr(bv, fc, ft), ft);
        }
        return MIRExprResult::value(builder_->field_load_ptr(bv, fc, ft), ft);
    }
    error = "variant case expression is not a variant lvalue";
    return MIRExprResult::error();
}

MIRExprResult MIRLowerer::lower_pattern_base(PatternMatchExpr* pm, std::string& error) {
    auto it = pattern_bases_.find(pm);
    if (it != pattern_bases_.end()) return it->second;
    MIRExprResult base = lower_expr(pm->expression, error);
    if (!base.ok()) return base;
    pattern_bases_[pm] = base;
    // Reserve the payload slots where the binding lives (not where a field is
    // later moved out of it), so their drop outlives every nested block.
    if (pm->member != nullptr && !pm->is_tuple && !pm->is_array_pattern &&
        base.kind == MIRExprKind::Place) {
        const PlaceId bp = static_cast<PlaceId>(base.id);
        const TypeId bt = builder_->function().places[bp].type;
        if (bt < module_.types.types.size() &&
            module_.types.get(bt).kind == MIRTypeKind::Variant) {
            std::vector<ASTNode*> ids;
            for (PatternMatchIdentifier* id : pm->param_names) {
                if (id != nullptr) ids.push_back(id);
            }
            if (!ids.empty()) reserve_pattern_payload(ids.front(), bp, pm->member);
        }
    }
    return base;
}

MIRExprResult MIRLowerer::lower_pattern_payload(PatternMatchExpr* pm, VariantMemberParam* param,
                                                bool as_address, std::string& error) {
    if (!pm || !pm->member || !param) {
        error = "invalid pattern match payload";
        return MIRExprResult::error();
    }
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return base;
    const chem::string_view mname = pm->member->name;
    const chem::string_view pname = param->name;
    std::string fname(mname.data(), mname.size());
    fname.push_back('.');
    fname.append(pname.data(), pname.size());
    const ConstantId fc = module_.constants.add_string(
        MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
    const TypeId ft = types_.map(param->type);
    if (base.kind == MIRExprKind::Place) {
        const PlaceId bp = static_cast<PlaceId>(base.id);
        if (as_address || abi::is_aggregate(module_, ft)) {
            return MIRExprResult::address(builder_->field_addr(bp, fc, ft), ft);
        }
        return MIRExprResult::value(builder_->field_load(bp, fc, ft), ft);
    }
    if (base.kind == MIRExprKind::Address || base.kind == MIRExprKind::Value) {
        const ValueId bv = static_cast<ValueId>(base.id);
        if (as_address || abi::is_aggregate(module_, ft)) {
            return MIRExprResult::address(builder_->field_addr_ptr(bv, fc, ft), ft);
        }
        return MIRExprResult::value(builder_->field_load_ptr(bv, fc, ft), ft);
    }
    error = "pattern match expression is not a variant lvalue";
    return MIRExprResult::error();
}

namespace {
bool is_slice_view_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    ASTNode* linked = canonical != nullptr
                          ? canonical->get_direct_linked_canonical_node()
                          : nullptr;
    if (linked == nullptr || linked->kind() != ASTNodeKind::StructDecl) return false;
    const auto name = linked->as_struct_def_unsafe()->name_view();
    return name == chem::string_view("span") || name == chem::string_view("mut_span");
}

bool is_boxed_slice_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    ASTNode* linked = canonical != nullptr
                          ? canonical->get_direct_linked_canonical_node()
                          : nullptr;
    if (linked == nullptr || linked->kind() != ASTNodeKind::StructDecl) return false;
    return linked->as_struct_def_unsafe()->name_view() ==
           chem::string_view("boxed_slice");
}

// A Box<[T]> stores its elements in the `_values` vector. Return a pointer to
// that vector so callers can read its `data_ptr` / `data_size` fields without
// copying the owning vector.
ValueId boxed_slice_values_addr(MIRBuilder& builder, MIRModule& module,
                                TypeId vector_type,
                                const MIRExprResult& base,
                                std::string& error) {
    const ConstantId values_fc = module.constants.add_string(
        MIR_INVALID_ID, "_values", 7);
    if (base.kind == MIRExprKind::Place) {
        return builder.field_addr(static_cast<PlaceId>(base.id), values_fc,
                                  vector_type);
    }
    if (base.kind == MIRExprKind::Address ||
        base.kind == MIRExprKind::Value) {
        return builder.field_addr_ptr(static_cast<ValueId>(base.id), values_fc,
                                      vector_type);
    }
    error = "boxed slice pattern expression is not an lvalue";
    return MIR_INVALID_ID;
}
} // namespace

MIRExprResult MIRLowerer::lower_pattern_element(PatternMatchExpr* pm,
                                                PatternMatchIdentifier* id,
                                                bool as_address,
                                                std::string& error) {
    if (!pm || !pm->is_tuple || !id ||
        (id->tuple_path.empty() && id->tuple_index == 0xFFFFFFFFu)) {
        error = "invalid tuple pattern element";
        return MIRExprResult::error();
    }
    std::vector<uint32_t> path = id->tuple_path;
    if (path.empty()) path.push_back(id->tuple_index);
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return base;
    for (size_t i = 0; i < path.size(); ++i) {
        BaseType* element_type = i < id->tuple_path_types.size()
                                     ? id->tuple_path_types[i]
                                     : (i + 1 == path.size() ? id->known_type() : nullptr);
        if (element_type == nullptr) {
            error = "tuple pattern element has no resolved type";
            return MIRExprResult::error();
        }
        std::string fname = "_" + std::to_string(path[i]);
        const ConstantId fc = module_.constants.add_string(
            MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
        const TypeId ft = types_.map(element_type);
        const bool final = i + 1 == path.size();
        if (base.kind == MIRExprKind::Place) {
            const PlaceId bp = static_cast<PlaceId>(base.id);
            if (final) {
                if (as_address || abi::is_aggregate(module_, ft)) {
                    return MIRExprResult::address(builder_->field_addr(bp, fc, ft), ft);
                }
                return MIRExprResult::value(builder_->field_load(bp, fc, ft), ft);
            }
            base = MIRExprResult::address(builder_->field_addr(bp, fc, ft), ft);
        } else if (base.kind == MIRExprKind::Address || base.kind == MIRExprKind::Value) {
            const ValueId bv = static_cast<ValueId>(base.id);
            if (final) {
                if (as_address || abi::is_aggregate(module_, ft)) {
                    return MIRExprResult::address(builder_->field_addr_ptr(bv, fc, ft), ft);
                }
                return MIRExprResult::value(builder_->field_load_ptr(bv, fc, ft), ft);
            }
            base = MIRExprResult::address(builder_->field_addr_ptr(bv, fc, ft), ft);
        } else {
            error = "tuple pattern expression is not an aggregate lvalue";
            return MIRExprResult::error();
        }
    }
    error = "tuple pattern element has no path";
    return MIRExprResult::error();
}

MIRExprResult MIRLowerer::lower_array_pattern_element(PatternMatchExpr* pm,
                                                      PatternMatchIdentifier* id,
                                                      bool as_address,
                                                      std::string& error) {
    if (!pm || !pm->is_array_pattern || !id ||
        (id->array_path.empty() && id->array_index == 0xFFFFFFFFu)) {
        error = "invalid array pattern element";
        return MIRExprResult::error();
    }
    if (id->array_path.size() > 1) {
        MIRExprResult base = lower_pattern_base(pm, error);
        if (!base.ok()) return base;
        const TypeId idx_t = types_.u32_type();
        for (size_t i = 0; i < id->array_path.size(); ++i) {
            BaseType* step_type = i < id->array_path_types.size()
                                      ? id->array_path_types[i]
                                      : (i + 1 == id->array_path.size() ? id->known_type() : nullptr);
            if (step_type == nullptr) {
                error = "nested array pattern element has no resolved type";
                return MIRExprResult::error();
            }
            const TypeId et = types_.map(step_type);
            const ValueId idx = builder_->const_int(
                idx_t, module_.constants.add_int(idx_t, id->array_path[i]));
            const bool final = i + 1 == id->array_path.size();
            if (base.kind == MIRExprKind::Place) {
                const PlaceId bp = static_cast<PlaceId>(base.id);
                if (final) {
                    if (as_address || abi::is_aggregate(module_, et)) {
                        return MIRExprResult::address(builder_->index_addr(bp, idx, et), et);
                    }
                    return MIRExprResult::value(builder_->element_load(bp, idx, et), et);
                }
                base = MIRExprResult::address(builder_->index_addr(bp, idx, et), et);
            } else if (base.kind == MIRExprKind::Address ||
                       base.kind == MIRExprKind::Value) {
                const ValueId bv = static_cast<ValueId>(base.id);
                if (final) {
                    if (as_address || abi::is_aggregate(module_, et)) {
                        return MIRExprResult::address(builder_->index_addr_ptr(bv, idx, et), et);
                    }
                    return MIRExprResult::value(builder_->index_load(bv, idx, et), et);
                }
                base = MIRExprResult::address(builder_->index_addr_ptr(bv, idx, et), et);
            } else {
                error = "nested array pattern expression is not an array lvalue";
                return MIRExprResult::error();
            }
        }
        error = "nested array pattern element has no path";
        return MIRExprResult::error();
    }
    BaseType* element_type = id->known_type();
    if (element_type == nullptr) {
        error = "array pattern element has no resolved type";
        return MIRExprResult::error();
    }
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return base;
    const TypeId et = types_.map(element_type);
    const TypeId idx_t = types_.u32_type();
    const bool boxed_slice = is_boxed_slice_type(pm->expression->getType());
    const bool slice_view = is_slice_view_type(pm->expression->getType()) ||
                            boxed_slice;
    TypeId vector_type = MIR_INVALID_ID;
    if (boxed_slice) {
        BaseType* canonical = pm->expression->getType()->canonical();
        ASTNode* linked = canonical != nullptr
                              ? canonical->get_direct_linked_canonical_node()
                              : nullptr;
        if (linked == nullptr || linked->kind() != ASTNodeKind::StructDecl) {
            error = "boxed slice pattern has no backing vector type";
            return MIRExprResult::error();
        }
        BaseDefMember* values = linked->as_struct_def_unsafe()->direct_variable(
            chem::string_view("_values"));
        BaseType* values_type = values != nullptr ? values->known_type() : nullptr;
        if (values_type == nullptr) {
            error = "boxed slice pattern has no backing vector field";
            return MIRExprResult::error();
        }
        vector_type = types_.map(values_type);
    }
    ValueId idx = builder_->const_int(
        idx_t, module_.constants.add_int(idx_t, id->array_index));
    if (slice_view && id->array_index_from_end) {
        const TypeId st = types_.u64_type();
        ValueId size = MIR_NULL;
        if (boxed_slice) {
            ValueId values = boxed_slice_values_addr(
                *builder_, module_, vector_type, base, error);
            if (values == MIR_INVALID_ID) return MIRExprResult::error();
            const ConstantId size_fc = module_.constants.add_string(
                MIR_INVALID_ID, "data_size", 9);
            size = builder_->field_load_ptr(values, size_fc, st);
        } else {
            const ConstantId size_fc = module_.constants.add_string(
                MIR_INVALID_ID, "_size", 5);
            if (base.kind == MIRExprKind::Place) {
                size = builder_->field_load(static_cast<PlaceId>(base.id), size_fc, st);
            } else if (base.kind == MIRExprKind::Address ||
                       base.kind == MIRExprKind::Value) {
                size = builder_->field_load_ptr(static_cast<ValueId>(base.id), size_fc, st);
            } else {
                error = "slice pattern expression is not a slice lvalue";
                return MIRExprResult::error();
            }
        }
        const ValueId offset = builder_->const_int(
            st, module_.constants.add_int(st, id->array_index));
        const ConstantId sub_op = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Sub));
        idx = builder_->binary(size, offset, sub_op, st);
    }
    if (slice_view) {
        const ConstantId data_fc = module_.constants.add_string(
            MIR_INVALID_ID, "_data", 5);
        const TypeId ptr_t = types_.pointer_type(et, true);
        ValueId data = MIR_NULL;
        if (boxed_slice) {
            ValueId values = boxed_slice_values_addr(
                *builder_, module_, vector_type, base, error);
            if (values == MIR_INVALID_ID) return MIRExprResult::error();
            const ConstantId data_field = module_.constants.add_string(
                MIR_INVALID_ID, "data_ptr", 8);
            data = builder_->field_load_ptr(values, data_field, ptr_t);
        } else if (base.kind == MIRExprKind::Place) {
            data = builder_->field_load(static_cast<PlaceId>(base.id), data_fc, ptr_t);
        } else if (base.kind == MIRExprKind::Address ||
                   base.kind == MIRExprKind::Value) {
            data = builder_->field_load_ptr(static_cast<ValueId>(base.id), data_fc, ptr_t);
        } else {
            error = "slice pattern expression is not a slice lvalue";
            return MIRExprResult::error();
        }
        if (as_address || abi::is_aggregate(module_, et)) {
            return MIRExprResult::address(builder_->index_addr_ptr(data, idx, et), et);
        }
        return MIRExprResult::value(builder_->index_load(data, idx, et), et);
    }
    if (base.kind == MIRExprKind::Place) {
        const PlaceId bp = static_cast<PlaceId>(base.id);
        if (as_address || abi::is_aggregate(module_, et)) {
            return MIRExprResult::address(builder_->index_addr(bp, idx, et), et);
        }
        return MIRExprResult::value(builder_->element_load(bp, idx, et), et);
    }
    if (base.kind == MIRExprKind::Address || base.kind == MIRExprKind::Value) {
        const ValueId bv = static_cast<ValueId>(base.id);
        if (as_address || abi::is_aggregate(module_, et)) {
            return MIRExprResult::address(builder_->index_addr_ptr(bv, idx, et), et);
        }
        return MIRExprResult::value(builder_->index_load(bv, idx, et), et);
    }
    error = "array pattern expression is not an array lvalue";
    return MIRExprResult::error();
}

MIRExprResult MIRLowerer::lower_pattern_cond(PatternMatchExpr* pm, std::string& error) {
    if (pm && pm->is_tuple) {
        // A tuple pattern matches every tuple of the right shape.
        const TypeId bool_t = types_.bool_type();
        const ValueId yes = builder_->const_int(
            bool_t, module_.constants.add_int(bool_t, 1));
        return MIRExprResult::value(yes, bool_t);
    }
    if (pm && pm->is_array_pattern) {
        BaseType* value_type = pm->expression != nullptr
                                   ? pm->expression->getType()
                                   : nullptr;
        if (value_type != nullptr) value_type = value_type->canonical();
        if (value_type != nullptr && value_type->kind() == BaseTypeKind::Array) {
            const TypeId bool_t = types_.bool_type();
            const ValueId yes = builder_->const_int(
                bool_t, module_.constants.add_int(bool_t, 1));
            return MIRExprResult::value(yes, bool_t);
        }
        const bool boxed_slice = is_boxed_slice_type(value_type);
        if (!is_slice_view_type(value_type) && !boxed_slice) {
            error = "array pattern value is not a fixed-size array or slice view";
            return MIRExprResult::error();
        }
        MIRExprResult base = lower_pattern_base(pm, error);
        if (!base.ok()) return base;
        const TypeId st = types_.u64_type();
        ValueId size = MIR_NULL;
        if (boxed_slice) {
            ASTNode* linked = value_type != nullptr
                                  ? value_type->get_direct_linked_canonical_node()
                                  : nullptr;
            if (linked == nullptr || linked->kind() != ASTNodeKind::StructDecl) {
                error = "boxed slice pattern has no backing vector type";
                return MIRExprResult::error();
            }
            BaseDefMember* values = linked->as_struct_def_unsafe()->direct_variable(
                chem::string_view("_values"));
            BaseType* values_type = values != nullptr ? values->known_type() : nullptr;
            if (values_type == nullptr) {
                error = "boxed slice pattern has no backing vector field";
                return MIRExprResult::error();
            }
            ValueId values_ptr = boxed_slice_values_addr(
                *builder_, module_, types_.map(values_type), base, error);
            if (values_ptr == MIR_INVALID_ID) return MIRExprResult::error();
            const ConstantId size_field = module_.constants.add_string(
                MIR_INVALID_ID, "data_size", 9);
            size = builder_->field_load_ptr(values_ptr, size_field, st);
        } else {
            const ConstantId size_fc = module_.constants.add_string(
                MIR_INVALID_ID, "_size", 5);
            if (base.kind == MIRExprKind::Place) {
                size = builder_->field_load(static_cast<PlaceId>(base.id), size_fc, st);
            } else if (base.kind == MIRExprKind::Address ||
                       base.kind == MIRExprKind::Value) {
                size = builder_->field_load_ptr(static_cast<ValueId>(base.id), size_fc, st);
            } else {
                error = "slice pattern expression is not a slice lvalue";
                return MIRExprResult::error();
            }
        }
        const ValueId count = builder_->const_int(
            st, module_.constants.add_int(st, pm->param_names.size()));
        const MIRBinaryOp op = pm->array_rest_index >= 0
                                   ? MIRBinaryOp::Ge
                                   : MIRBinaryOp::Eq;
        const ConstantId pred = module_.constants.add_int(
            MIR_INVALID_ID, static_cast<uint64_t>(op));
        const TypeId bool_t = types_.bool_type();
        return MIRExprResult::value(
            builder_->compare(size, count, pred, bool_t), bool_t);
    }
    if (!pm || !pm->member) {
        error = "invalid pattern match condition";
        return MIRExprResult::error();
    }
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return base;
    const std::string tag_name("__chx__vt_621827");
    const ConstantId tag_fc = module_.constants.add_string(
        MIR_INVALID_ID, tag_name.data(), static_cast<uint32_t>(tag_name.size()));
    const TypeId it = types_.u32_type();
    ValueId tag = MIR_NULL;
    if (base.kind == MIRExprKind::Place) {
        tag = builder_->field_load(static_cast<PlaceId>(base.id), tag_fc, it);
    } else if (base.kind == MIRExprKind::Address || base.kind == MIRExprKind::Value) {
        tag = builder_->field_load_ptr(static_cast<ValueId>(base.id), tag_fc, it);
    } else {
        error = "pattern match expression is not a variant lvalue";
        return MIRExprResult::error();
    }
    VariantDefinition* vd = pm->member->parent();
    const long idx = vd ? vd->direct_child_index(pm->member->name) : 0;
    const ValueId c = builder_->const_int(
        it, module_.constants.add_int(it, static_cast<uint64_t>(idx < 0 ? 0 : idx)));
    const TypeId bool_t = types_.bool_type();
    const ConstantId pred = module_.constants.add_int(
        MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq));
    return MIRExprResult::value(builder_->compare(tag, c, pred, bool_t), bool_t);
}

MIRExprResult MIRLowerer::lower_pattern_match_value(PatternMatchExpr* pm, std::string& error) {
    const PatternElseExprKind k = pm->elseExpression.kind;
    MIRExprResult cond = lower_pattern_cond(pm, error);
    if (!cond.ok()) return cond;

    // `if(var Some(x) = v)`: a plain condition; the payload is read through the
    // cached base when `x` is used in the body.
    if (k == PatternElseExprKind::None) return cond;

    auto store_into = [&](PlaceId dest, TypeId dest_t, MIRExprResult r) -> bool {
        if (r.kind == MIRExprKind::Place) {
            builder_->store(dest, builder_->load(static_cast<PlaceId>(r.id), dest_t));
        } else if (r.kind == MIRExprKind::Address) {
            builder_->store(dest, builder_->load_indirect(static_cast<ValueId>(r.id), dest_t));
        } else if (r.kind == MIRExprKind::Value) {
            builder_->store(dest, static_cast<ValueId>(r.id));
        } else {
            error = "pattern match operand does not produce a value";
            return false;
        }
        return true;
    };

    if (k == PatternElseExprKind::DefValue) {
        if (pm->param_names.empty() || !pm->param_names[0] || !pm->param_names[0]->member_param) {
            error = "invalid pattern match payload";
            return MIRExprResult::error();
        }
        const TypeId pt = types_.map(pm->param_names[0]->member_param->type);
        const PlaceId res = builder_->alloc_place(pt, MIRStorageClass::Temporary);
        const BlockId then_b = builder_->create_block();
        const BlockId else_b = builder_->create_block();
        const BlockId merge = builder_->create_block();
        builder_->cond_br(cond.id, then_b, else_b);
        builder_->set_block(then_b);
        MIRExprResult payload =
            lower_pattern_payload(pm, pm->param_names[0]->member_param, false, error);
        if (!payload.ok()) return payload;
        if (!store_into(res, pt, payload)) return MIRExprResult::error();
        if (!builder_->current_block_terminated()) builder_->br(merge);
        builder_->set_block(else_b);
        MIRExprResult def = lower_expr(pm->elseExpression.value, error);
        if (!def.ok()) return def;
        if (!store_into(res, pt, def)) return MIRExprResult::error();
        if (!builder_->current_block_terminated()) builder_->br(merge);
        builder_->set_block(merge);
        pattern_results_[pm] = MIRExprResult::place(res, pt);
        if (abi::is_aggregate(module_, pt)) return MIRExprResult::place(res, pt);
        return MIRExprResult::value(builder_->load(res, pt), pt);
    }

    // Return / Break / Continue / Unreachable: guard on the tag, then the payload
    const BlockId then_b = builder_->create_block();
    const BlockId else_b = builder_->create_block();
    builder_->cond_br(cond.id, then_b, else_b);
    builder_->set_block(else_b);
    switch (k) {
        case PatternElseExprKind::Return: {
            ReturnStatement rs(pm->elseExpression.value, nullptr, pm->encoded_location());
            if (!lower_stmt(&rs, error)) return MIRExprResult::error();
            break;
        }
        case PatternElseExprKind::Break: {
            if (break_targets_.empty()) {
                error = "pattern break outside a loop";
                return MIRExprResult::error();
            }
            if (!loop_destructible_marks_.empty()) {
                emit_drops_from(loop_destructible_marks_.back());
            }
            builder_->br(break_targets_.back());
            break;
        }
        case PatternElseExprKind::Continue: {
            if (continue_targets_.empty()) {
                error = "pattern continue outside a loop";
                return MIRExprResult::error();
            }
            if (!loop_destructible_marks_.empty()) {
                emit_drops_from(loop_destructible_marks_.back());
            }
            builder_->br(continue_targets_.back());
            break;
        }
        case PatternElseExprKind::Unreachable:
            builder_->unreachable();
            break;
        default:
            builder_->br(then_b);
            break;
    }
    builder_->set_block(then_b);
    VariantMemberParam* first =
        (!pm->param_names.empty() && pm->param_names[0]) ? pm->param_names[0]->member_param
                                                         : nullptr;
    return lower_pattern_payload(pm, first, false, error);
}

bool MIRLowerer::lower_array_pattern_node(PatternMatchExpr* pm,
                                          std::string& error) {
    if (pm == nullptr || pm->expression == nullptr) {
        error = "array pattern has no value expression";
        return false;
    }
    BaseType* value_type = pm->expression->getType();
    if (value_type != nullptr) value_type = value_type->canonical();
    const bool slice_view = is_slice_view_type(value_type);
    const bool boxed_slice = is_boxed_slice_type(value_type);
    BaseType* element_type = nullptr;
    if (value_type != nullptr && value_type->kind() == BaseTypeKind::Array) {
        element_type = value_type->as_array_type_unsafe()->elem_type;
    } else if (slice_view || boxed_slice) {
        if (!pm->param_names.empty() && pm->param_names[0] != nullptr) {
            element_type = pm->param_names[0]->known_type();
        }
    } else {
        error = "array pattern value is not a fixed-size array, slice view, or boxed slice";
        return false;
    }
    if (element_type == nullptr) {
        error = "array pattern has no element type";
        return false;
    }
    const TypeId et = types_.map(element_type);
    const bool copying_elements = mir_type_is_copy(module_.types, et);
    bool move_owned_elements = false;
    // For a direct local array the owning place is the array itself. For a
    // direct field of an owned local aggregate, the owning place is the root
    // and `move_path` names the field chain used by the drop-flag lookup.
    std::vector<std::string> move_path;
    Value* move_root = nullptr;
    if (!copying_elements) {
        if (slice_view || boxed_slice) {
            error = "SAFE-MOVE-004: array destructuring of a borrowed slice or "
                    "boxed slice requires Copy elements";
            return false;
        }
        auto unwrap_single = [](Value* value) -> Value* {
            for (int guard = 0; guard < 4 && value; ++guard) {
                if (value->val_kind() == ValueKind::AccessChain) {
                    auto* c = value->as_access_chain_unsafe();
                    if (c->values.size() == 1) { value = c->values[0]; continue; }
                    break;
                }
                if (value->val_kind() == ValueKind::UnsafeValue) {
                    auto* u = static_cast<UnsafeValue*>(value);
                    if (u->getValue()) { value = u->getValue(); continue; }
                    break;
                }
                break;
            }
            return value;
        };
        Value* source = unwrap_single(pm->expression);
        if (source != nullptr && source->val_kind() == ValueKind::AccessChain) {
            auto* chain = source->as_access_chain_unsafe();
            if (chain->values.size() > 1) {
                if (chain->values.size() != 2) {
                    error = "SAFE-MOVE-004: non-Copy array destructuring "
                            "supports a direct array field of an owned local "
                            "aggregate; bind nested fields to a local first";
                    return false;
                }
                move_root = unwrap_single(chain->values[0]);
                Value* step = chain->values[1];
                if (step == nullptr ||
                    !Value::isIdentifier(step->val_kind())) {
                    error = "SAFE-MOVE-004: non-Copy array destructuring "
                            "supports only direct field access";
                    return false;
                }
                auto* fid = step->as_identifier_unsafe();
                if (fid->is_ns || fid->linked == nullptr ||
                    fid->linked->kind() != ASTNodeKind::StructMember) {
                    error = "SAFE-MOVE-004: non-Copy array destructuring "
                            "requires an owned local aggregate field";
                    return false;
                }
                move_path.emplace_back(fid->value.data(), fid->value.size());
            } else {
                move_root = unwrap_single(chain->values[0]);
            }
        } else {
            move_root = source;
        }
        if (move_root == nullptr ||
            !Value::isIdentifier(move_root->val_kind())) {
            error = "SAFE-MOVE-004: non-Copy array destructuring requires an "
                    "owned local array or a direct field of one";
            return false;
        }
        auto* sid = move_root->as_identifier_unsafe();
        if (sid->linked == nullptr ||
            sid->linked->kind() != ASTNodeKind::VarInitStmt ||
            sid->linked->as_var_init_unsafe()->is_const() ||
            sid->linked->as_var_init_unsafe()->is_reference()) {
            error = "SAFE-MOVE-004: non-Copy array destructuring requires a "
                    "mutable local array or a direct field of one (not a const, "
                    "parameter, reference, or borrowed array)";
            return false;
        }
        move_owned_elements = true;
    }
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return false;
    PlaceId move_base = MIR_INVALID_ID;
    if (move_owned_elements) {
        if (move_path.empty()) {
            if (base.kind != MIRExprKind::Place) {
                error = "SAFE-MOVE-004: non-Copy array destructuring requires an "
                        "owned local array";
                return false;
            }
            move_base = static_cast<PlaceId>(base.id);
        } else {
            MIRExprResult root_base = lower_expr(move_root, error);
            if (!root_base.ok() || root_base.kind != MIRExprKind::Place) {
                error = "SAFE-MOVE-004: non-Copy array destructuring requires an "
                        "owned local aggregate";
                return false;
            }
            move_base = static_cast<PlaceId>(root_base.id);
        }
        const auto storage = static_cast<MIRStorageClass>(
            builder_->function().places[move_base].storage_class);
        if (storage != MIRStorageClass::Local &&
            storage != MIRStorageClass::FrameField &&
            storage != MIRStorageClass::FramePtr) {
            error = "SAFE-MOVE-004: non-Copy array destructuring requires an "
                    "owned local array or aggregate";
            return false;
        }
        if (!move_path.empty()) {
            const TypeId root_t = builder_->function().places[move_base].type;
            if (root_t == MIR_INVALID_ID ||
                root_t >= module_.types.types.size()) {
                error = "SAFE-MOVE-004: non-Copy array destructuring requires a "
                        "resolved owned local aggregate";
                return false;
            }
            const MIRTypeRecord& root_rec = module_.types.types[root_t];
            if (root_rec.kind != MIRTypeKind::Struct ||
                (root_rec.flags & TF_USER_DESTRUCTOR) != 0) {
                error = "SAFE-MOVE-004: non-Copy array destructuring through a "
                        "reference, pointer, union, variant, or user-destructor "
                        "aggregate is not supported";
                return false;
            }
        }
    }
    if (slice_view || boxed_slice) {
        MIRExprResult cond = lower_pattern_cond(pm, error);
        if (!cond.ok()) return false;
        if (pm->elseExpression.kind == PatternElseExprKind::None) {
            emit_abort_unless(cond.id, "__chc_bounds_fail");
        } else {
            const BlockId then_b = builder_->create_block();
            const BlockId else_b = builder_->create_block();
            builder_->cond_br(cond.id, then_b, else_b);
            builder_->set_block(else_b);
            switch (pm->elseExpression.kind) {
                case PatternElseExprKind::Return: {
                    ReturnStatement rs(pm->elseExpression.value, nullptr,
                                       pm->encoded_location());
                    if (!lower_stmt(&rs, error)) return false;
                    break;
                }
                case PatternElseExprKind::Break: {
                    if (break_targets_.empty()) {
                        error = "array pattern break outside a loop";
                        return false;
                    }
                    if (!loop_destructible_marks_.empty()) {
                        emit_drops_from(loop_destructible_marks_.back());
                    }
                    builder_->br(break_targets_.back());
                    break;
                }
                case PatternElseExprKind::Continue: {
                    if (continue_targets_.empty()) {
                        error = "array pattern continue outside a loop";
                        return false;
                    }
                    if (!loop_destructible_marks_.empty()) {
                        emit_drops_from(loop_destructible_marks_.back());
                    }
                    builder_->br(continue_targets_.back());
                    break;
                }
                case PatternElseExprKind::Unreachable:
                    builder_->unreachable();
                    break;
                default:
                    error = "array pattern else branch must return, break, "
                            "continue, or be unreachable";
                    return false;
            }
            builder_->set_block(then_b);
        }
    }
    for (PatternMatchIdentifier* id : pm->param_names) {
        if (id == nullptr) {
            error = "invalid array pattern identifier";
            return false;
        }
        if (id->is_wildcard) continue;
        const TypeId vt = types_.map(id->known_type());
        PlaceId place = MIR_INVALID_ID;
        if (async_) {
            const MIRNumberedName resident = async_resident_field(id);
            if (!resident.empty()) {
                const ConstantId fc = module_.constants.add_string(
                    MIR_INVALID_ID, resident.data(),
                    static_cast<uint32_t>(resident.size()));
                place = builder_->alloca_frame(vt, fc);
            }
        }
        if (place == MIR_INVALID_ID) {
            place = builder_->alloc_place(vt, MIRStorageClass::Local);
        }
        if (place == MIR_INVALID_ID) {
            error = "failed to allocate a place for an array pattern element";
            return false;
        }
        {
            const auto storage = static_cast<MIRStorageClass>(
                builder_->function().places[place].storage_class);
            if (storage != MIRStorageClass::FrameField &&
                storage != MIRStorageClass::FramePtr) {
                builder_->storage_live(place);
                scope_places_.push_back(place);
            }
        }
        bind(id, place);
        bind_name(id->identifier, place);
        if (abi::is_aggregate(module_, vt)) {
            register_destructible(place, id->known_type(), true);
        }
        MIRExprResult element = lower_array_pattern_element(pm, id, false, error);
        if (!element.ok()) return false;
        if (element.kind == MIRExprKind::Address && move_owned_elements) {
            const bool needs_drop =
                destructor_symbol(id->known_type()) != MIR_INVALID_ID;
            if (needs_drop) {
                std::vector<uint64_t> indices;
                if (id->array_path.size() > 1) {
                    // Nested patterns record the full element path. A flat
                    // pattern's `array_path` is only its syntactic position;
                    // `array_index` is the resolved source index, which differs
                    // after a `..` rest (for example `[.., last]`).
                    indices.assign(id->array_path.begin(), id->array_path.end());
                } else {
                    if (id->array_index == 0xFFFFFFFFu) {
                        error = "SAFE-MOVE-004: array pattern element has no constant index";
                        return false;
                    }
                    indices.push_back(id->array_index);
                }
                MIRDropElementRef ref =
                    drop_flag_for_indices(move_base, move_path, indices);
                if (!ref.valid()) {
                    error = "SAFE-MOVE-004: cannot move a destructible array "
                            "element whose element drop flag is not tracked";
                    return false;
                }
                clear_element_drop_flag(ref);
            }
            builder_->copy_ptr_to_place(place, static_cast<ValueId>(element.id));
            builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                           {MIROperand::value(element.id, element.type)});
        } else if (element.kind == MIRExprKind::Address) {
            builder_->copy_ptr_to_place(place, static_cast<ValueId>(element.id));
        } else if (element.kind == MIRExprKind::Value) {
            ValueId value = static_cast<ValueId>(element.id);
            if (element.type != vt) value = builder_->cast(value, vt);
            builder_->store(place, value);
        } else {
            error = "array pattern element does not produce a value";
            return false;
        }
    }
    return true;
}

bool MIRLowerer::lower_pattern_match_node(PatternMatchExprNode* node, std::string& error) {
    if (node == nullptr) {
        error = "null pattern match node";
        return false;
    }
    PatternMatchExpr* pm = &node->value;
    if (pm->is_array_pattern) {
        return lower_array_pattern_node(pm, error);
    }
    if (!pm->is_tuple) {
        MIRExprResult r = lower_pattern_match_value(pm, error);
        if (!r.ok()) return false;
        // A pattern statement keeps the payload as an alias into the source
        // variant. Consuming moves are handled by the explicit move path
        // (`take` / return) so non-consuming patterns remain reusable.
        return true;
    }
    // Tuple destructuring is irrefutable. Evaluate the value once, then bind
    // each element into its own local so later mutation of the source tuple
    // does not change the destructured names.
    MIRExprResult base = lower_pattern_base(pm, error);
    if (!base.ok()) return false;
    // Bind the whole tuple to a local first. This gives the pattern a stable
    // owner, lets a tuple literal or call result be consumed safely, and keeps
    // the source from being dropped after its fields move into the bindings.
    BaseType* tuple_type = pm->expression != nullptr ? pm->expression->getType() : nullptr;
    if (tuple_type == nullptr) {
        error = "tuple pattern value has no type";
        return false;
    }
    const TypeId tuple_vt = types_.map(tuple_type);
    const PlaceId tuple_place = builder_->alloc_place(tuple_vt, MIRStorageClass::Local);
    if (tuple_place == MIR_INVALID_ID) {
        error = "failed to allocate a place for a tuple pattern value";
        return false;
    }
    builder_->storage_live(tuple_place);
    scope_places_.push_back(tuple_place);
    register_destructible(tuple_place, tuple_type, true);
    if (base.kind == MIRExprKind::Place) {
        const PlaceId source = static_cast<PlaceId>(base.id);
        const auto storage = static_cast<MIRStorageClass>(
            builder_->function().places[source].storage_class);
        if (storage == MIRStorageClass::Local ||
            storage == MIRStorageClass::Parameter) {
            mark_moved(source);
        }
        builder_->move_init(tuple_place, source, tuple_vt);
    } else if (base.kind == MIRExprKind::Address) {
        if (destructor_symbol(tuple_type) != MIR_INVALID_ID) {
            error = "SAFE-MOVE-004: cannot destructure a tuple with a destructor "
                    "out of a temporary/expression; bind the tuple to a local first";
            return false;
        }
        builder_->copy_ptr_to_place(tuple_place, static_cast<ValueId>(base.id));
    } else if (base.kind == MIRExprKind::Value) {
        builder_->store(tuple_place, static_cast<ValueId>(base.id));
    } else {
        error = "tuple pattern value does not produce a value";
        return false;
    }
    // Element reads below go through the owned local snapshot.
    pattern_bases_[pm] = MIRExprResult::place(tuple_place, tuple_vt);
    // Read every element before moving any field. Moving one destructible
    // field makes a later read through the source aggregate a partial-move
    // violation, even though the fields are disjoint.
    std::vector<MIRExprResult> elements;
    elements.reserve(pm->param_names.size());
    for (PatternMatchIdentifier* id : pm->param_names) {
        if (id == nullptr) {
            error = "invalid tuple pattern identifier";
            return false;
        }
        if (id->is_wildcard) {
            elements.push_back(MIRExprResult::void_result());
            continue;
        }
        MIRExprResult element = lower_pattern_element(pm, id, false, error);
        if (!element.ok()) return false;
        elements.push_back(element);
    }
    for (size_t element_index = 0; element_index < pm->param_names.size();
         ++element_index) {
        PatternMatchIdentifier* id = pm->param_names[element_index];
        if (id->is_wildcard) continue;
        BaseType* element_type = id->known_type();
        if (element_type == nullptr) {
            error = "tuple pattern element has no resolved type";
            return false;
        }
        const TypeId vt = types_.map(element_type);
        PlaceId place = MIR_INVALID_ID;
        if (async_) {
            const MIRNumberedName resident = async_resident_field(id);
            if (!resident.empty()) {
                const ConstantId fc = module_.constants.add_string(
                    MIR_INVALID_ID, resident.data(),
                    static_cast<uint32_t>(resident.size()));
                place = builder_->alloca_frame(vt, fc);
            }
        }
        if (place == MIR_INVALID_ID) {
            place = builder_->alloc_place(vt, MIRStorageClass::Local);
        }
        if (place == MIR_INVALID_ID) {
            error = "failed to allocate a place for a tuple pattern element";
            return false;
        }
        {
            const auto storage = static_cast<MIRStorageClass>(
                builder_->function().places[place].storage_class);
            if (storage != MIRStorageClass::FrameField &&
                storage != MIRStorageClass::FramePtr) {
                builder_->storage_live(place);
                scope_places_.push_back(place);
            }
        }
        bind(id, place);
        bind_name(id->identifier, place);
        if (abi::is_aggregate(module_, vt)) {
            register_destructible(place, element_type, true);
        }
        MIRExprResult& element = elements[element_index];
        if (element.kind == MIRExprKind::Place) {
            builder_->move_init(place, static_cast<PlaceId>(element.id), vt);
            mark_moved(static_cast<PlaceId>(element.id));
        } else if (element.kind == MIRExprKind::Address) {
            builder_->copy_ptr_to_place(place, static_cast<ValueId>(element.id));
            // Clear the tuple local's field flag: the new binding owns the
            // value. The pattern has already read every element, so this is a
            // disjoint move, not a partial read.
            const bool copying = mir_type_is_copy(module_.types, vt);
            const bool needs_drop =
                destructor_symbol(element_type) != MIR_INVALID_ID;
            if (!copying && needs_drop) {
                std::vector<std::string> field_path;
                std::vector<uint32_t> tuple_path = id->tuple_path;
                if (tuple_path.empty()) tuple_path.push_back(id->tuple_index);
                for (const uint32_t index : tuple_path) {
                    field_path.push_back("_" + std::to_string(index));
                }
                MIRDropField* node = drop_field_for_path(tuple_place, field_path);
                if (node == nullptr) {
                    error = "SAFE-MOVE-004: cannot move a destructible tuple "
                            "element through a value whose field drops are not "
                            "tracked; bind the tuple to an ordinary local first";
                    return false;
                }
                if (node->flag != MIR_INVALID_ID) {
                    builder_->set_drop(node->flag, false);
                }
                set_drop_fields(node->children, false);
                builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                               {MIROperand::value(element.id, element.type)});
            }
        } else if (element.kind == MIRExprKind::Value) {
            ValueId value = static_cast<ValueId>(element.id);
            if (element.type != vt) value = builder_->cast(value, vt);
            builder_->store(place, value);
        } else {
            error = "tuple pattern element does not produce a value";
            return false;
        }
    }
    return true;
}

MIRExprResult MIRLowerer::lower_pattern_identifier(PatternMatchIdentifier* id,
                                                   std::string& error) {
    PatternMatchExpr* pm = id->matchExpr;
    if (!pm) {
        error = "pattern identifier has no match expression";
        return MIRExprResult::error();
    }
    // A tuple pattern materializes each element into a local at the pattern
    // statement; later reads must see that snapshot, not the source tuple.
    const PlaceId bound = place_for_linked(id);
    if (bound != MIR_INVALID_ID) {
        const TypeId t = builder_->function().places[bound].type;
        if (abi::is_aggregate(module_, t)) {
            return MIRExprResult::place(bound, t);
        }
        return MIRExprResult::value(builder_->load(bound, t), t);
    }
    if (pm->is_tuple) {
        return lower_pattern_element(pm, id, false, error);
    }
    if (pm->is_array_pattern) {
        BaseType* element_type = id->known_type();
        const TypeId et = element_type != nullptr ? types_.map(element_type)
                                                   : MIR_INVALID_ID;
        if (et == MIR_INVALID_ID || !mir_type_is_copy(module_.types, et)) {
            error = "cannot bind a non-Copy array/slice pattern element by "
                    "value; index the value or take a reference instead";
            return MIRExprResult::error();
        }
        return lower_array_pattern_element(pm, id, false, error);
    }
    // a DefValue result temp holds only the first destructured parameter; the
    // other parameters read their own payload field
    VariantMemberParam* first =
        (!pm->param_names.empty() && pm->param_names[0]) ? pm->param_names[0]->member_param
                                                         : nullptr;
    if (first && id->member_param == first) {
        auto it = pattern_results_.find(pm);
        if (it != pattern_results_.end()) {
            MIRExprResult r = it->second;
            if (r.kind == MIRExprKind::Place) {
                const TypeId t = r.type;
                if (abi::is_aggregate(module_, t)) return r;
                return MIRExprResult::value(builder_->load(static_cast<PlaceId>(r.id), t), t);
            }
            return r;
        }
    }
    return lower_pattern_payload(pm, id->member_param, false, error);
}

MIRExprResult MIRLowerer::lower_receiver(const std::vector<Value*>& values, size_t count,
                                         std::string& error) {
    if (count == 1 && values[0]) {
        Value* v = values[0];
        if (v->val_kind() == ValueKind::AccessChain) {
            auto* c = v->as_access_chain_unsafe();
            if (c->values.size() == 1) v = c->values[0];
        }
        const ValueKind k = v->val_kind();
        if (k == ValueKind::DereferenceValue) {
            // the pointer itself is the receiver address
            MIRExprResult p = lower_expr(v->as_dereference_value_unsafe()->getValue(), error);
            if (!p.ok()) return p;
            return MIRExprResult::address(static_cast<ValueId>(p.id), p.type);
        }
        if (k == ValueKind::Identifier || k == ValueKind::AccessChain ||
            k == ValueKind::IndexOperator) {
            // an unqualified field receiver inside a method resolves through
            // `self` (handled by `lower_expr` as an implicit member access)
            if (k == ValueKind::Identifier) {
                auto* rid = v->as_identifier_unsafe();
                if (is_implicit_field_node(rid->linked) && current_self_param_) {
                    return lower_expr(v, error);
                }
            }
            // A pattern-bound variant payload is an alias into the source
            // variant, not a local place. When the payload itself is a
            // reference/pointer (e.g. `Some(f)` from `Option<&T>`), the value
            // of the binding IS the receiver pointer. Taking its address would
            // pass the payload slot (`&&T`) instead, which reads the pointer
            // bytes as the struct (TCC: wrong result, LLVM: SIGSEGV). Load the
            // binding value and let `append_receiver_arg` pass the pointer.
            if (k == ValueKind::Identifier) {
                auto* rid = v->as_identifier_unsafe();
                if (rid->linked &&
                    (rid->linked->kind() == ASTNodeKind::PatternMatchId ||
                     rid->linked->kind() == ASTNodeKind::VariantCaseVariable)) {
                    BaseType* bt = v->getType();
                    BaseType* bc = bt ? bt->canonical() : nullptr;
                    if (bc && (bc->kind() == BaseTypeKind::Reference ||
                               bc->kind() == BaseTypeKind::Pointer)) {
                        MIRExprResult bound = lower_expr(v, error);
                        if (!bound.ok()) return bound;
                        if (bound.kind == MIRExprKind::Value ||
                            bound.kind == MIRExprKind::Address) {
                            return bound;
                        }
                    }
                }
            }
            // prefer the place (needed for `&self` scalar receivers)
            std::string perr;
            const PlaceId p = resolve_place_or_lower(v, perr);
            if (p != MIR_INVALID_ID) {
                const TypeId pt = builder_->function().places[p].type;
                return MIRExprResult::place(p, pt);
            }
            // A module-level pointer/reference receiver is the pointer *value*,
            // not the address of the variable holding it. `lower_address_of`
            // would hand back `&global` (`**T`), and the receiver logic would
            // then pass the address of that pointer instead of the pointee
            // (TCC read garbage, LLVM read 0 for `global.size()`).
            BaseType* vt = v->getType();
            BaseType* vc = vt ? vt->canonical() : nullptr;
            if (vc && (vc->kind() == BaseTypeKind::Pointer ||
                       vc->kind() == BaseTypeKind::Reference)) {
                MIRExprResult loaded = lower_expr(v, error);
                if (loaded.ok() && (loaded.kind == MIRExprKind::Value ||
                                    loaded.kind == MIRExprKind::Address)) {
                    return loaded;
                }
            }
            MIRExprResult a = lower_address_of(v, error);
            if (a.ok()) return a;
        }
        if (k == ValueKind::FunctionCall) {
            // a struct-returning call as a method receiver: keep its temporary
            // alive until the end of the statement (destroyed after the chain)
            MIRExprResult r = lower_expr(v, error);
            if (!r.ok()) return r;
            maybe_register_call_temp(v, r);
            return r;
        }
    }
    return lower_member_chain(values.data(), count, error);
}

MIRExprResult MIRLowerer::lower_method_call(MIRExprResult recv, BaseType* recv_type,
                                            FunctionCall* call, std::string& error,
                                            const MIRConstructDest* dest) {
    ASTNode* lk = call->parent_val ? call->parent_val->linked_node() : nullptr;
    FunctionDeclaration* fd = lk ? lk->as_function() : nullptr;
    if (!fd && call->parent_val && call->parent_val->val_kind() == ValueKind::AccessChain) {
        auto* ch = call->parent_val->as_access_chain_unsafe();
        if (!ch->values.empty()) {
            std::string mname, merr;
            if (member_name(ch->values.back(), mname, merr)) {
                fd = resolve_method_fallback(recv_type, mname);
            }
        }
    }
    if (!fd) {
        error = "method call to unresolved function";
        return MIRExprResult::error();
    }
    if (!recv.ok()) return recv;

    // a comptime method must be evaluated before its arguments are lowered (the
    // arguments may be comptime-only values such as expressive strings)
    if (fd->is_comptime() && comptime_eval_) {
        if (is_comptime_template_fn(fd)) {
            return inline_comptime_template(fd, recv, call, call->values, error);
        }
        Value* evaluated = comptime_eval_(call, fd);
        if (!evaluated) {
            // a void comptime call whose evaluation produced no value (e.g. an
            // inline-asm fence) is a no-op
            if (is_void_type(module_, types_.map(fd->returnType))) {
                return MIRExprResult::void_result();
            }
            error = "comptime call to '" + fd->name_str() + "' could not be evaluated";
            return MIRExprResult::error();
        }
        return lower_expr(evaluated, error);
    }

    // dynamic (interface) dispatch: `((vt_t*) fat.second)->method(fat.first, args...)`
    // A receiver can be the fat pointer itself (`dyn I`) or a reference/pointer
    // to one (`&dyn I`, as returned by `Box<T>::get`, or `*dyn I`). Peel one
    // indirection so the call still dispatches through `second`, not through a
    // static interface method with the wrong ABI.
    BaseType* recv_can = recv_type ? recv_type->canonical() : nullptr;
    BaseType* dyn_recv = recv_can;
    bool dyn_indirect = false;
    if (recv_can && (recv_can->kind() == BaseTypeKind::Reference ||
                     recv_can->kind() == BaseTypeKind::Pointer)) {
        BaseType* inner = recv_can->kind() == BaseTypeKind::Reference
                              ? const_cast<BaseType*>(
                                    recv_can->as_reference_type_unsafe()->type)
                              : const_cast<BaseType*>(
                                    recv_can->as_pointer_type_unsafe()->type);
        BaseType* inner_can = inner ? inner->canonical() : nullptr;
        if (inner_can && inner_can->kind() == BaseTypeKind::Dynamic) {
            dyn_recv = inner_can;
            dyn_indirect = true;
        }
    }
    if (dyn_recv && dyn_recv->kind() == BaseTypeKind::Dynamic) {
        auto* dt = dyn_recv->as_dynamic_type_unsafe();
        BaseType* iface_type = dt ? dt->referenced : nullptr;
        ASTNode* iface_node =
            iface_type ? iface_type->get_direct_linked_canonical_node() : nullptr;
        if (!iface_node) {
            error = "dynamic receiver interface could not be resolved";
            return MIRExprResult::error();
        }
        std::string vt_name = "__chx_";
        {
            const std::string& mn = mangle(iface_node);
            if (mn.empty()) {
                const chem::string_view nv = iface_node->as_interface_def_unsafe()->name_view();
                vt_name.append(nv.data(), nv.size());
            } else {
                vt_name.append(mn.data(), mn.size());
            }
        }
        vt_name += "_vt_t";
        const ConstantId vt_c = module_.constants.add_string(
            MIR_INVALID_ID, vt_name.data(), static_cast<uint32_t>(vt_name.size()));
        const chem::string_view mv = fd->name_view();
        const std::string m_name(mv.data(), mv.size());
        const ConstantId m_c = module_.constants.add_string(
            MIR_INVALID_ID, m_name.data(), static_cast<uint32_t>(m_name.size()));
        ValueId fat = MIR_NULL;
        TypeId fat_t = recv.type;
        if (recv.kind == MIRExprKind::Place) {
            fat_t = builder_->function().places[recv.id].type;
            fat = builder_->load(recv.id, fat_t);
        } else if (recv.kind == MIRExprKind::Address) {
            // A direct `dyn` lvalue address is a pointer to the fat pointer.
            // An already-indirect receiver (`&dyn` / `*dyn`) is that pointer
            // itself; wrapping it again would make the emitter dereference a
            // pointer-to-pointer.
            fat_t = dyn_indirect ? recv.type
                                 : types_.pointer_type(recv.type, true);
            fat = static_cast<ValueId>(recv.id);
        } else {
            fat = static_cast<ValueId>(recv.id);
        }
        const size_t cmark = call_temps_.size();
        MIRArgScope _dargs(*this);
        std::vector<MIROperand>& dargs = _dargs.v;
        if (!lower_call_args_for(fd, true, call->values, dargs, error)) {
            return MIRExprResult::error();
        }
        if (!append_default_args(fd, call->values.size(), true, dargs, error)) {
            return MIRExprResult::error();
        }
        const TypeId dtype = types_.map(call->getType());
        if (abi::is_aggregate(module_, dtype)) {
            error = "dynamic method returning an aggregate is not yet supported";
            return MIRExprResult::error();
        }
        const ValueId dv = builder_->dynamic_call(
            fat, fat_t, vt_c, m_c, dargs.data(), static_cast<uint32_t>(dargs.size()), dtype);
        destroy_call_temps_from(cmark, error);
        if (is_void_type(module_, dtype)) return MIRExprResult::void_result();
        return MIRExprResult::value(dv, dtype);
    }

    // Two-phase approximation: evaluate the call arguments before the
    // receiver borrow is activated. `v.push(v.len())` needs this; a mutable
    // borrow in the arguments is still seen as a conflicting live loan.
    const size_t cmark = call_temps_.size();
    MIRArgScope _arg_scope(*this);
    std::vector<MIROperand>& call_args = _arg_scope.v;
    if (!lower_call_args_for(fd, true, call->values, call_args, error)) {
        return MIRExprResult::error();
    }
    if (!append_default_args(fd, call->values.size(), true, call_args, error)) {
        return MIRExprResult::error();
    }
    MIRArgScope _recv_scope(*this);
    std::vector<MIROperand>& recv_args = _recv_scope.v;
    // The receiver expression is the method access chain without its trailing
    // member name (`o.inner.consume` -> `o.inner`). The by-value receiver move
    // needs it to clear the exact field/element drop flag.
    Value* recv_ast = nullptr;
    std::unique_ptr<AccessChain> recv_chain;
    if (call->parent_val != nullptr &&
        call->parent_val->val_kind() == ValueKind::AccessChain) {
        auto* pc = call->parent_val->as_access_chain_unsafe();
        if (pc->values.size() == 2) {
            recv_ast = pc->values[0];
        } else if (pc->values.size() > 2) {
            std::vector<Value*> prefix(pc->values.begin(), pc->values.end() - 1);
            BaseType* prefix_type = pc->values[pc->values.size() - 2]->getType();
            recv_chain = std::make_unique<AccessChain>(
                std::move(prefix), prefix_type, ZERO_LOC);
            recv_ast = recv_chain.get();
        }
    }
    if (!append_receiver_arg(recv, recv_type, fd, recv_args, error, recv_ast)) {
        return MIRExprResult::error();
    }
    MIRArgScope _final_scope(*this);
    std::vector<MIROperand>& args = _final_scope.v;
    args.insert(args.end(), recv_args.begin(), recv_args.end());
    args.insert(args.end(), call_args.begin(), call_args.end());

    const SymbolId sym = intern_method_function(fd, recv_type);
    const TypeId type = types_.map(call->getType());
    return emit_resolved_call(sym, type, args, cmark, error, dest);
}

bool MIRLowerer::append_receiver_arg(MIRExprResult recv, BaseType* recv_type,
                                     FunctionDeclaration* fd, std::vector<MIROperand>& args,
                                     std::string& error, Value* recv_value) {
    // the self parameter (methods and extension functions)
    FunctionParam* self = fd->get_self_param();
    if (!self && fd->isExtensionFn() && !fd->params.empty()) self = fd->params[0];
    BaseType* self_t = self ? self->type : nullptr;
    const bool by_value =
        !self_t || (self_t->kind() != BaseTypeKind::Reference &&
                    self_t->kind() != BaseTypeKind::Pointer);
    BaseType* x_type = nullptr;
    if (self_t) {
        if (self_t->kind() == BaseTypeKind::Reference) {
            x_type = self_t->as_reference_type()->type;
        } else if (self_t->kind() == BaseTypeKind::Pointer) {
            x_type = self_t->as_pointer_type()->type;
        }
    }

    // A reference receiver is a real borrow: the checker must see the loan
    // (autoref), not just an address. The receiver borrow is created after the
    // arguments (see lower_method_call) so shared argument borrows are
    // two-phase-compatible.
    auto push_receiver_address = [&](ValueId address, TypeId address_type) {
        if (self_t != nullptr && self_t->kind() == BaseTypeKind::Reference) {
            const TypeId ref_t = types_.map(self_t);
            if (ref_t != MIR_INVALID_ID) {
                const ConstantId region = module_.constants.add_int(
                    types_.u32_type(), fresh_region_id());
                const ValueId borrowed = builder_->borrow(
                    address, region, ref_t,
                    self_t->as_reference_type()->is_mutable);
                if (borrowed != MIR_INVALID_ID) {
                    args.push_back(MIROperand::value(borrowed, ref_t));
                    return;
                }
            }
        }
        args.push_back(MIROperand::value(address, address_type));
    };

    if (by_value) {
        if (recv.kind == MIRExprKind::Place) {
            const PlaceId pid = static_cast<PlaceId>(recv.id);
            const TypeId rt = builder_->function().places[pid].type;
            if (abi::is_aggregate(module_, rt)) {
                // A by-value aggregate `self` is moved into the callee, which
                // owns and destroys it. The caller must relinquish its own
                // drop, otherwise both sides run the destructor (double free).
                const MIRTypeRecord& cr = module_.types.get(rt);
                const bool copied = mir_type_is_copy(module_.types, rt) &&
                                    (cr.flags & TF_HAS_CONSTRUCTOR) == 0 &&
                                    !module_.types.name_of(rt).empty();
                const TypeId ptrt = types_.pointer_type(rt, true);
                const ValueId addr = builder_->address_of(pid, ptrt);
                if (!copied) {
                    builder_->emit(MIROpcode::MoveOut, MIR_NULL,
                                   {MIROperand::place(pid, rt)});
                    mark_moved(pid);
                    // A receiver temporary is destroyed at statement end, not
                    // through `destructibles_`; cancel that schedule too.
                    cancel_stmt_temp(pid);
                    for (size_t i = 0; i < call_temps_.size(); ++i) {
                        if (call_temps_[i].first == pid) {
                            call_temps_.erase(call_temps_.begin() +
                                              static_cast<long>(i));
                            break;
                        }
                    }
                }
                args.push_back(MIROperand::value(addr, ptrt));
            } else {
                args.push_back(MIROperand::value(builder_->load(pid, rt), rt));
            }
        } else if (recv.kind == MIRExprKind::Address) {
            // A projected receiver (field / array element / dereference) is
            // passed by address. Field and element moves clear the exact drop
            // flag; a dereference or other expression base is rejected rather
            // than left to double-destroy.
            const TypeId rt = recv.type;
            if (recv_value != nullptr && rt != MIR_INVALID_ID &&
                rt < module_.types.types.size() && recv_type != nullptr &&
                destructor_symbol(recv_type) != MIR_INVALID_ID &&
                !mir_type_is_copy(module_.types, rt)) {
                Value* probe = recv_value;
                for (int guard = 0; guard < 4 && probe; ++guard) {
                    if (probe->val_kind() == ValueKind::AccessChain &&
                        probe->as_access_chain_unsafe()->values.size() == 1) {
                        probe = probe->as_access_chain_unsafe()->values[0];
                        continue;
                    }
                    if (probe->val_kind() == ValueKind::UnsafeValue) {
                        auto* uv = static_cast<UnsafeValue*>(probe);
                        if (uv->getValue() != nullptr) {
                            probe = uv->getValue();
                            continue;
                        }
                    }
                    break;
                }
                const bool element_shape =
                    probe != nullptr &&
                    probe->val_kind() == ValueKind::IndexOperator;
                const bool field_shape = probe != nullptr &&
                    probe->val_kind() == ValueKind::AccessChain &&
                    probe->as_access_chain_unsafe()->values.size() >= 2;
                // A pattern-bound payload (`var Ok(v) = r` then moving `v`) is a
                // place inside the source variant. Moving it out is sound as long
                // as the variant relinquishes its own drop, which is exactly what
                // `clear_moved_ref` does.
                const bool pattern_shape =
                    probe != nullptr &&
                    probe->val_kind() == ValueKind::Identifier &&
                    probe->as_identifier_unsafe()->linked != nullptr &&
                    probe->as_identifier_unsafe()->linked->kind() ==
                        ASTNodeKind::PatternMatchId;
                if (!element_shape && !field_shape && !pattern_shape) {
                    error =
                        "SAFE-MOVE-004: cannot move a by-value self with a "
                        "destructor out of a pointer/reference or temporary "
                        "expression; bind the value to a local or take self by "
                        "reference";
                    return false;
                }
                if (pattern_shape) {
                    clear_moved_ref(probe);
                } else if (!mark_field_moved(recv_value, recv, error)) {
                    return false;
                }
            }
            args.push_back(MIROperand::value(static_cast<ValueId>(recv.id),
                                             recv.type));
        } else {
            args.push_back(MIROperand::value(static_cast<ValueId>(recv.id), recv.type));
        }
    } else if (recv.kind == MIRExprKind::Place) {
        const TypeId rt = builder_->function().places[recv.id].type;
        const MIRTypeRecord& rr = module_.types.get(rt);
        const bool is_ptr = (rr.kind == MIRTypeKind::Pointer ||
                             rr.kind == MIRTypeKind::Reference);
        // the receiver is already a pointer/reference whose pointee is the
        // method's target type (or a Chemical struct derived from it): pass the
        // pointer value so the C compiler performs the implicit derived->base
        // upcast. Otherwise (e.g. `&int` receiver for a `&&int` method) we must
        // take the address of the place instead.
        bool pass_pointer = false;
        if (is_ptr && x_type) {
            const TypeId xt = types_.map(x_type);
            if (rr.element == xt) {
                pass_pointer = true;
            } else if (recv_type) {
                BaseType* rc = recv_type->canonical();
                BaseType* recv_elem = nullptr;
                if (rc && rc->kind() == BaseTypeKind::Pointer) {
                    recv_elem = rc->as_pointer_type()->type;
                } else if (rc && rc->kind() == BaseTypeKind::Reference) {
                    recv_elem = rc->as_reference_type()->type;
                }
                if (recv_elem) {
                    ASTNode* en = recv_elem->get_direct_linked_canonical_node();
                    ASTNode* xn = x_type->get_direct_linked_canonical_node();
                    if (en && en->kind() == ASTNodeKind::StructDecl &&
                        xn && xn->kind() == ASTNodeKind::StructDecl) {
                        pass_pointer = struct_derives_from(en->as_struct_def_unsafe(),
                                                           xn->known_type());
                    }
                }
            }
        }
        if (pass_pointer) {
            args.push_back(MIROperand::value(builder_->load(recv.id, rt), rt));
        } else {
            const TypeId ptrt = types_.pointer_type(rt, true);
            push_receiver_address(builder_->address_of(recv.id, ptrt), ptrt);
        }
    } else if (recv.kind == MIRExprKind::Address) {
        // an lvalue address (field / element): already a pointer to the receiver
        const TypeId ptrt = types_.pointer_type(recv.type, true);
        push_receiver_address(static_cast<ValueId>(recv.id), ptrt);
    } else {
        // an rvalue: materialize a temporary and pass its address
        const MIRTypeRecord& rr = module_.types.get(recv.type);
        const bool is_ptr = (rr.kind == MIRTypeKind::Pointer ||
                             rr.kind == MIRTypeKind::Reference);
        if (is_ptr && x_type && rr.element == types_.map(x_type)) {
            args.push_back(MIROperand::value(static_cast<ValueId>(recv.id), recv.type));
        } else if (rr.kind == MIRTypeKind::Opaque && self) {
            // untyped receiver node: trust the resolved method's receiver type
            const TypeId st = types_.map(self->type);
            args.push_back(MIROperand::value(static_cast<ValueId>(recv.id), st));
        } else {
            const TypeId rt = recv.type;
            const PlaceId tmp = builder_->alloc_place(rt, MIRStorageClass::Temporary);
            builder_->store(tmp, static_cast<ValueId>(recv.id));
            const TypeId ptrt = types_.pointer_type(rt, true);
            push_receiver_address(builder_->address_of(tmp, ptrt), ptrt);
        }
    }
    return true;
}

MIRExprResult MIRLowerer::emit_resolved_call(SymbolId sym, TypeId ret_type,
                                             std::vector<MIROperand>& args, size_t cmark,
                                             std::string& error,
                                             const MIRConstructDest* dest) {
    // A call expression nested in a generic body can reach MIR with an opaque
    // return type while the callee's finalized signature already returns an
    // aggregate through a hidden sret pointer. Recover the concrete return
    // from the symbol signature so the call emits that pointer instead of
    // treating the result as `void*`.
    if (ret_type != MIR_INVALID_ID && ret_type < module_.types.size() &&
        module_.types.get(ret_type).kind == MIRTypeKind::Opaque &&
        sym != MIR_INVALID_ID && sym < module_.symbols.size()) {
        const MIRSymbolRecord& rec = module_.symbols.get(sym);
        if (rec.type != MIR_INVALID_ID && rec.type < module_.types.size()) {
            const MIRTypeRecord& ft = module_.types.get(rec.type);
            if (ft.kind == MIRTypeKind::Function &&
                module_.types.get(ft.element).kind == MIRTypeKind::Void &&
                ft.data_count >= 1) {
                const TypeId first = module_.types.data_at(ft.data_offset);
                const MIRTypeRecord& pr = module_.types.get(first);
                if (pr.kind == MIRTypeKind::Pointer &&
                    abi::needs_sret(module_, pr.element)) {
                    ret_type = pr.element;
                }
            }
        }
    }
    if (is_void_type(module_, ret_type)) {
        builder_->call_scalar(sym, ret_type, args.data(), static_cast<uint32_t>(args.size()));
        destroy_call_temps_from(cmark, error);
        return MIRExprResult::void_result();
    }
    if (abi::needs_sret(module_, ret_type)) {
        const bool use_dest_place = dest != nullptr && dest->is_place() &&
                                    dest->type == ret_type && construct_in_dest_enabled();
        const PlaceId res = use_dest_place
            ? dest->place
            : builder_->alloc_place(ret_type, MIRStorageClass::Temporary);
        if (res == MIR_INVALID_ID) {
            error = "failed to allocate call result place";
            return MIRExprResult::error();
        }
        builder_->call_sret(sym, res, args.data(), static_cast<uint32_t>(args.size()));
        destroy_call_temps_from(cmark, error);
        MIRExprResult out = MIRExprResult::place(res, ret_type);
        if (use_dest_place) out.constructed_in_dest = true;
        return out;
    }
    const ValueId v =
        builder_->call_scalar(sym, ret_type, args.data(), static_cast<uint32_t>(args.size()));
    destroy_call_temps_from(cmark, error);
    return MIRExprResult::value(v, ret_type);
}

MIRExprResult MIRLowerer::lower_operator_overload(Value* lhs_v, MIRExprResult lhs, Value* rhs_v,
                                                  MIRExprResult rhs, const std::string& method,
                                                  BaseType* ret_ast, std::string& error) {
    if (!lhs.ok()) return lhs;
    if (!rhs.ok()) return rhs;
    BaseType* lhs_t = lhs_v ? lhs_v->getType() : nullptr;
    BaseType* rhs_t = rhs_v ? rhs_v->getType() : nullptr;
    FunctionDeclaration* fd = resolve_method_fallback(lhs_t, method);
    if (!fd && rhs_t) fd = resolve_method_fallback(rhs_t, method);
    if (!fd) {
        error = "could not resolve operator method '" + method + "'";
        return MIRExprResult::error();
    }
    // synthesize a call node so the method-call machinery (receiver + args +
    // implicit conversions) can be reused
    VariableIdentifier id(chem::string_view(method.data(), method.size()), nullptr, ZERO_LOC);
    id.linked = fd;
    FunctionCall call(&id, ret_ast, ZERO_LOC);
    call.values.push_back(rhs_v);
    return lower_method_call(lhs, lhs_t, &call, error);
}

MIRExprResult MIRLowerer::lower_unary_operator_overload(Value* operand_v, MIRExprResult operand,
                                                        const char* method, BaseType* ret_ast,
                                                        std::string& error) {
    if (!operand.ok()) return operand;
    BaseType* op_t = operand_v ? operand_v->getType() : nullptr;
    FunctionDeclaration* fd = resolve_method_fallback(op_t, method);
    if (!fd) {
        error = "could not resolve operator method '" + std::string(method) + "'";
        return MIRExprResult::error();
    }
    VariableIdentifier id(chem::string_view(method, std::strlen(method)), nullptr, ZERO_LOC);
    id.linked = fd;
    FunctionCall call(&id, ret_ast, ZERO_LOC);
    return lower_method_call(operand, op_t, &call, error);
}

SymbolId MIRLowerer::intern_global(VarInitStatement* vi) {
    auto it = global_symbols_.find(vi);
    if (it != global_symbols_.end()) return it->second;
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Global;
    // Only the module whose files declare this global *defines* it. A global
    // reached from another module (symres links the identifier straight to the
    // declaring node) is a reference to that module's symbol: `External` here,
    // an LLVM declaration there. Emitting a definition in both objects is a
    // link error ("multiple definition of `submod_extern_globe_var'").
    const bool defined_here =
        !vi->is_extern() && owned_globals_.find(vi) != owned_globals_.end();
    rec.linkage = defined_here ? MIRLinkage::Internal : MIRLinkage::External;
    if (vi->getType()) {
        BaseType* gt = vi->getType();
        if (gt->kind() == BaseTypeKind::Array && !gt->as_array_type()->has_array_size()) {
            // an unsized array global is declared by the legacy as a C array and
            // decays to a pointer on use
            rec.type = types_.unsized_array_type(
                types_.map(gt->as_array_type()->known_child_type()));
        } else {
            rec.type = types_.map(gt);
        }
    }
    if (mangle(vi).empty()) {
        const chem::string_view nv = vi->name_view();
        mangle_buf_.assign(nv.data(), nv.size());
    }
    SymbolId s = module_.symbols.add(rec, mangle_buf_.data(),
                                     static_cast<uint32_t>(mangle_buf_.size()),
                                     mangle_buf_.data(), static_cast<uint32_t>(mangle_buf_.size()));
    // Only the module that *defines* the global owns its storage: a reference to
    // another module's global must import it, not emit a second `$g` with zeroed
    // contents.
    if (defined_here) { module_.attribute_symbol(s); }
    global_symbols_[vi] = s;
    return s;
}

// ── global initializer constant expressions (action A3) ─────────────────────
//
// The target-neutral initializer tree (MIRConstExpr.h). This is the single AST
// walk that used to be duplicated by the C emitter (`const_value_expr`) and the
// LLVM emitter (`GlobalConstantLowerer`); both now render this tree instead.

SymbolId MIRLowerer::intern_named_global(const std::string& name) {
    auto it = named_globals_.find(name);
    if (it != named_globals_.end()) return it->second;
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Global;
    rec.linkage = MIRLinkage::External;
    SymbolId s = module_.symbols.add(rec, name.data(), static_cast<uint32_t>(name.size()),
                                     name.data(), static_cast<uint32_t>(name.size()));
    named_globals_[name] = s;
    return s;
}

SymbolId MIRLowerer::intern_function(FunctionDeclaration* decl) {
    MIR_OP(intern);
    auto it = func_symbols_.find(decl);
    if (it != func_symbols_.end()) return it->second;

    // The declaration ABI (sret for struct-like returns, aggregates/arrays
    // passed by pointer, the static-interface erased self, the variadic tail
    // marker dropped) is the shared `mir_function_signature`, so an extern
    // (bodyless) function's LLVM prototype is exactly the one the C declaration
    // pass writes and LLVM call sites expect.
    TypeId ftype = mir_function_signature(types_, module_, decl);

    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Function;
    // A `public` (or `protected`) function is visible across modules, so its
    // definition must have external linkage; the C backend uses the same rule.
    // Only interning the *call* symbol is not enough: for a function that is
    // never visited by `mir_translate_after_declaration`'s declaration pass
    // (e.g. one nested inside a top-level `if`'s taken scope) this is the only
    // place its symbol — and therefore its linkage — is decided.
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
    rec.by_value_aggregate_mask = mir_by_value_aggregate_mask(types_, module_, decl);
    if (mir_needs_c_abi(decl)) {
        rec.c_abi_type = mir_c_function_signature(types_, module_, decl);
    }

    // NOTE: mangled name is filled by the serial symbol builder (PR3b) using
    // NameMangler; MIR must not retain FunctionDeclaration pointers.
    if (mangle(decl).empty()) {
        const chem::string_view nv = decl->name_view();
        mangle_buf_.assign(nv.data(), nv.size());
    }
    SymbolId s = module_.symbols.add(rec, mangle_buf_.data(),
                                     static_cast<uint32_t>(mangle_buf_.size()),
                                     mangle_buf_.data(), static_cast<uint32_t>(mangle_buf_.size()));
    func_symbols_[decl] = s;
    // Signatures are built at interning time (before any body lowering) so a
    // callee's regions are available to its callers (S4.5).
    const uint32_t sig = intern_region_signature(decl);
    if (sig != MIR_INVALID_ID) module_.set_symbol_region_signature(s, sig);
    return s;
}

/** True for the compiler-generated async protocol handle. */
static bool is_future_handle_type(BaseType* type) {
    if (type == nullptr) return false;
    if (type->kind() == BaseTypeKind::Generic) {
        auto* direct = type->as_generic_type_unsafe();
        if (direct->referenced != nullptr &&
            direct->referenced->linked != nullptr &&
            direct->referenced->linked->kind() == ASTNodeKind::StructDecl &&
            direct->referenced->linked->as_struct_def_unsafe()->name_view() ==
                "FutureHandle") {
            return true;
        }
    }
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Generic) {
        auto* gen = canonical->as_generic_type_unsafe();
        return gen->referenced != nullptr && gen->referenced->linked != nullptr &&
               gen->referenced->linked->kind() == ASTNodeKind::StructDecl &&
               gen->referenced->linked->as_struct_def_unsafe()->name_view() ==
                   "FutureHandle";
    }
    auto* container = canonical->get_members_container();
    return container != nullptr && container->kind() == ASTNodeKind::StructDecl &&
           container->as_struct_def_unsafe()->name_view() == "FutureHandle";
}

/**
 * Does a return type contain a FutureHandle in an aggregate/reference/generic
 * position? A wrapper returning such a value retains the input frame borrow
 * just like a direct handle return, even when the aggregate spelling erases the
 * lifetime argument.
 */
static bool contains_future_handle_type(BaseType* type,
                                        std::unordered_set<BaseType*>& visiting,
                                        unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    if (is_future_handle_type(canonical)) return true;
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            return contains_future_handle_type(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
                visiting, depth + 1);
        case BaseTypeKind::Pointer:
            return contains_future_handle_type(
                const_cast<BaseType*>(canonical->as_pointer_type_unsafe()->type),
                visiting, depth + 1);
        case BaseTypeKind::Array:
            return contains_future_handle_type(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (contains_future_handle_type(
                        const_cast<BaseType*>(arg.getType()), visiting,
                        depth + 1)) {
                    return true;
                }
            }
            break;
        }
        case BaseTypeKind::CapturingFunction: {
            auto* cap = canonical->as_capturing_func_type_unsafe();
            if (cap->capture_env &&
                contains_future_handle_type(
                    const_cast<BaseType*>(cap->capture_env.getType()),
                    visiting, depth + 1)) {
                return true;
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && contains_future_handle_type(
                    const_cast<BaseType*>(field->type.getType()), visiting,
                    depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && contains_future_handle_type(
                            const_cast<BaseType*>(param->type.getType()),
                            visiting, depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool contains_future_handle_type(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return contains_future_handle_type(type, visiting);
}

/**
 * Can a value of this type itself hold a reference/borrow view, making a
 * borrowed parameter pointee capable of retaining another borrow? A plain int
 * cannot; a reference, generic parameter, dynamic object, callback, aggregate
 * field, or pointer/length view can.
 */
static bool ast_type_can_hold_borrow(BaseType* type,
                                     std::unordered_set<BaseType*>& visiting,
                                     unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    auto* linked = canonical->get_direct_linked_node();
    if (linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam) {
        return true;
    }
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
        case BaseTypeKind::Dynamic:
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
            return true;
        case BaseTypeKind::Pointer:
            // Storing through a raw pointer requires an unsafe boundary.
            return false;
        case BaseTypeKind::Array:
            return ast_type_can_hold_borrow(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            ASTNode* gen_linked = gen->referenced ? gen->referenced->linked : nullptr;
            if (gen_linked != nullptr && gen_linked->kind() == ASTNodeKind::StructDecl) {
                const auto name = gen_linked->as_struct_def_unsafe()->name_view();
                if (name == chem::string_view("span") ||
                    name == chem::string_view("mut_span") ||
                    name == chem::string_view("string_view") ||
                    name == chem::string_view("str") ||
                    name == chem::string_view("FutureHandle") ||
                    name == chem::string_view("Chunk") ||
                    name == chem::string_view("slice_pair")) {
                    return true;
                }
            }
            for (auto& arg : gen->types) {
                if (ast_type_can_hold_borrow(
                        const_cast<BaseType*>(arg.getType()), visiting, depth + 1)) {
                    return true;
                }
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && ast_type_can_hold_borrow(
                    const_cast<BaseType*>(field->type.getType()), visiting, depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && ast_type_can_hold_borrow(
                            const_cast<BaseType*>(param->type.getType()), visiting,
                            depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool ast_type_can_hold_borrow(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return ast_type_can_hold_borrow(type, visiting);
}

/**
 * Can a callback parameter expose storage that can retain another borrowed
 * argument? A by-value aggregate only does so through its reference fields
 * (a reference to an int cannot hold a borrow; a reference to a reference or
 * generic parameter can), recursively including nested aggregates.
 */
static bool ast_type_has_retaining_storage(BaseType* type,
                                           std::unordered_set<BaseType*>& visiting,
                                           unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    auto* linked = canonical->get_direct_linked_node();
    if (linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam) {
        return true;
    }
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            return ast_type_can_hold_borrow(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type));
        case BaseTypeKind::Dynamic:
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
            return true;
        case BaseTypeKind::Pointer:
            return false;
        case BaseTypeKind::Array:
            return ast_type_has_retaining_storage(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (ast_type_has_retaining_storage(
                        const_cast<BaseType*>(arg.getType()), visiting, depth + 1)) {
                    return true;
                }
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && ast_type_has_retaining_storage(
                    const_cast<BaseType*>(field->type.getType()), visiting, depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && ast_type_has_retaining_storage(
                            const_cast<BaseType*>(param->type.getType()), visiting,
                            depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool ast_type_has_retaining_storage(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return ast_type_has_retaining_storage(type, visiting);
}

/**
 * The single frame lifetime carried by a (possibly nested) FutureHandle in a
 * return type. `FutureHandle<'a,T>`, `Option<FutureHandle<'a,T>>` and
 * `W<'a>` with a future field all resolve to `'a`; multiple distinct
 * lifetimes are ambiguous and yield an empty view.
 */
static chem::string_view future_handle_lifetime_of(BaseType* type) {
    std::vector<chem::string_view> future_lifetimes;
    std::vector<chem::string_view> aggregate_lifetimes;
    std::unordered_set<BaseType*> visiting;
    auto add_unique = [](std::vector<chem::string_view>& out,
                         chem::string_view value) {
        if (value.empty() || value == "static" || value == "'static") return;
        const chem::string_view bare = strip_lifetime_quote(value);
        for (chem::string_view existing : out) {
            if (strip_lifetime_quote(existing) == bare) return;
        }
        out.push_back(bare);
    };
    std::function<void(BaseType*, unsigned)> walk =
        [&](BaseType* t, unsigned depth) {
            if (t == nullptr || depth > 8) return;
            const bool direct_future = is_future_handle_type(t);
            if (direct_future) {
                if (t->kind() == BaseTypeKind::Generic) {
                    for (chem::string_view lt :
                         t->as_generic_type_unsafe()->lifetime_args) {
                        add_unique(future_lifetimes, lt);
                    }
                }
                return;
            }
            if (depth == 0 && t->kind() == BaseTypeKind::Generic) {
                auto* gen = t->as_generic_type_unsafe();
                for (chem::string_view lt : gen->lifetime_args) {
                    add_unique(aggregate_lifetimes, lt);
                }
            }
            BaseType* canonical = t->canonical();
            if (canonical == nullptr || !visiting.insert(canonical).second) return;
            if (is_future_handle_type(canonical)) {
                if (canonical->kind() == BaseTypeKind::Generic) {
                    for (chem::string_view lt :
                         canonical->as_generic_type_unsafe()->lifetime_args) {
                        add_unique(future_lifetimes, lt);
                    }
                }
                return;
            }
            switch (canonical->kind()) {
                case BaseTypeKind::Reference:
                    walk(const_cast<BaseType*>(
                             canonical->as_reference_type_unsafe()->type),
                         depth + 1);
                    return;
                case BaseTypeKind::Array:
                    walk(const_cast<BaseType*>(
                             canonical->as_array_type_unsafe()->elem_type.getType()),
                         depth + 1);
                    return;
                case BaseTypeKind::Generic: {
                    auto* gen = canonical->as_generic_type_unsafe();
                    for (auto& arg : gen->types) {
                        walk(const_cast<BaseType*>(arg.getType()), depth + 1);
                    }
                    break;
                }
                case BaseTypeKind::CapturingFunction: {
                    auto* cap = canonical->as_capturing_func_type_unsafe();
                    if (cap->capture_env) {
                        walk(const_cast<BaseType*>(cap->capture_env.getType()),
                             depth + 1);
                    }
                    return;
                }
                case BaseTypeKind::Function:
                case BaseTypeKind::Pointer:
                    return;
                default:
                    break;
            }
            auto* container = canonical->get_members_container();
            if (container == nullptr) return;
            for (BaseDefMember* member : container->variables()) {
                if (member == nullptr) continue;
                if (member->kind() == ASTNodeKind::StructMember) {
                    auto* field = member->as_struct_member_unsafe();
                    if (field != nullptr) {
                        walk(const_cast<BaseType*>(field->type.getType()),
                             depth + 1);
                    }
                } else if (member->kind() == ASTNodeKind::VariantMember) {
                    auto* variant = member->as_variant_member_unsafe();
                    if (variant != nullptr) {
                        for (auto& entry : variant->values) {
                            auto* param = entry.second;
                            if (param != nullptr) {
                                walk(const_cast<BaseType*>(param->type.getType()),
                                     depth + 1);
                            }
                        }
                    }
                }
            }
        };
    walk(type, 0);
    if (aggregate_lifetimes.size() == 1) return aggregate_lifetimes[0];
    if (future_lifetimes.size() == 1) return future_lifetimes[0];
    return {};
}

/**
 * Collect named lifetimes mentioned by a function-type parameter/return.
 * These are *free* from the function type's point of view (the enclosing
 * function/aggregate owns them), but the call-site region signature still has
 * to know which parameters share a region with the result. Pick up references,
 * generic lifetime arguments (including `FutureHandle<'a, T>`), arrays and
 * nested aggregate/variant fields. Raw pointers are deliberately not followed:
 * their pointee has no safe borrow.
 */
static void collect_named_lifetimes(
        BaseType* type, std::vector<chem::string_view>& out,
        std::unordered_set<BaseType*>& visiting, unsigned depth = 0) {
    if (type == nullptr || depth > 8) return;
    // Generic lifetime arguments are on the written type; a linked/canonical
    // instantiation may be the underlying struct and no longer carry them.
    if (type->kind() == BaseTypeKind::Generic) {
        for (chem::string_view lt : type->as_generic_type_unsafe()->lifetime_args) {
            if (lt.empty() || lt == "self" || lt == "'self" ||
                lt == "elided" || lt == "'elided") {
                continue;
            }
            const chem::string_view bare = strip_lifetime_quote(lt);
            bool seen = false;
            for (chem::string_view existing : out) {
                if (existing == bare) { seen = true; break; }
            }
            if (!seen) out.push_back(bare);
        }
    }
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return;
    auto add = [&](chem::string_view lifetime) {
        if (lifetime.empty() || lifetime == "self" ||
            lifetime == "'self" || lifetime == "elided" ||
            lifetime == "'elided") {
            return;
        }
        const chem::string_view bare = strip_lifetime_quote(lifetime);
        for (chem::string_view existing : out) {
            if (existing == bare) return;
        }
        out.push_back(bare);
    };
    switch (canonical->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = canonical->as_reference_type_unsafe();
            add(ref->lifetime);
            collect_named_lifetimes(const_cast<BaseType*>(ref->type), out,
                                    visiting, depth + 1);
            return;
        }
        case BaseTypeKind::Array:
            collect_named_lifetimes(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                out, visiting, depth + 1);
            return;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (chem::string_view lt : gen->lifetime_args) add(lt);
            for (auto& arg : gen->types) {
                collect_named_lifetimes(const_cast<BaseType*>(arg.getType()), out,
                                        visiting, depth + 1);
            }
            return;
        }
        case BaseTypeKind::CapturingFunction: {
            auto* cap = canonical->as_capturing_func_type_unsafe();
            if (cap->capture_env) {
                collect_named_lifetimes(
                    const_cast<BaseType*>(cap->capture_env.getType()), out,
                    visiting, depth + 1);
            }
            return;
        }
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Function:
            // Raw pointers do not carry a safe borrow; a nested function type
            // owns its own binders and must not leak them into this contract.
            return;
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr) {
                collect_named_lifetimes(
                    const_cast<BaseType*>(field->type.getType()), out,
                    visiting, depth + 1);
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr) {
                        collect_named_lifetimes(
                            const_cast<BaseType*>(param->type.getType()), out,
                            visiting, depth + 1);
                    }
                }
            }
        }
    }
}

static BaseType* substitute_type_param(BaseType* type, GenericType* actual) {
    if (type == nullptr || actual == nullptr) return type;
    ASTNode* linked = nullptr;
    if (type->kind() == BaseTypeKind::Generic) {
        auto* gen = type->as_generic_type_unsafe();
        if (!gen->types.empty()) return type;
        linked = gen->referenced ? gen->referenced->linked : nullptr;
    } else if (type->kind() == BaseTypeKind::Linked) {
        linked = type->as_linked_type_unsafe()->linked;
    } else {
        return type;
    }
    if (linked == nullptr || linked->kind() != ASTNodeKind::GenericTypeParam) {
        return type;
    }
    auto* param = linked->as_generic_type_param_unsafe();
    if (param == nullptr || param->param_index >= actual->types.size()) return type;
    BaseType* substituted =
        const_cast<BaseType*>(actual->types[param->param_index].getType());
    return substituted != nullptr ? substituted : type;
}

static chem::string_view map_field_lifetime(
        chem::string_view lifetime,
        const std::vector<chem::string_view>& decl_lifetimes,
        const std::vector<chem::string_view>& actual_lifetimes) {
    const chem::string_view bare = strip_lifetime_quote(lifetime);
    for (size_t i = 0; i < decl_lifetimes.size(); ++i) {
        if (strip_lifetime_quote(decl_lifetimes[i]) == bare) {
            return i < actual_lifetimes.size() ? actual_lifetimes[i] : lifetime;
        }
    }
    return lifetime;
}

/**
 * Can a shared reference to this type mutate storage inside it? A shared
 * reference cannot assign through an ordinary reference or an aggregate field;
 * only interior-mutability types (and containers built on them) can retain a
 * borrow through `&T`. Unknown generic/user shapes stay conservative (`true`)
 * so the checker never guesses that storage is read-only.
 */
static bool ast_type_has_interior_mutability_impl(
        BaseType* type, std::unordered_set<BaseType*>& visiting,
        unsigned depth = 0) {
    if (type == nullptr) return false;
    // Past the traversal budget, assume the type can mutate through a shared
    // reference; never guess that deeply nested storage is read-only.
    if (depth > 8) return true;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (!visiting.insert(canonical).second) return false;
    auto* linked = canonical->get_direct_linked_node();
    if (linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam) {
        // A type parameter may be instantiated with an interior-mutable type.
        return true;
    }
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            // A shared reference to a reference does not make the inner
            // reference assignable; only interior mutability of the referent
            // (for example `&RefCell<&T>`) can retain a borrow.
            return ast_type_has_interior_mutability_impl(
                const_cast<BaseType*>(
                    canonical->as_reference_type_unsafe()->type),
                visiting, depth + 1);
        case BaseTypeKind::Array:
            return ast_type_has_interior_mutability_impl(
                const_cast<BaseType*>(
                    canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::Pointer:
            // A shared reference can still expose a raw pointer to code that
            // stores through it inside an explicit unsafe boundary.
            return true;
        case BaseTypeKind::Any:
        case BaseTypeKind::Unknown:
            return true;
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
        case BaseTypeKind::Dynamic:
            // Capturing callables and trait objects can hide mutable state.
            return true;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (ast_type_has_interior_mutability_impl(
                        const_cast<BaseType*>(arg.getType()), visiting,
                        depth + 1)) {
                    return true;
                }
            }
            StructDefinition* sd = canonical->get_direct_linked_struct();
            if (sd == nullptr) {
                ASTNode* node = canonical->get_direct_linked_canonical_node();
                if (node != nullptr) {
                    if (node->kind() == ASTNodeKind::StructDecl) {
                        sd = node->as_struct_def_unsafe();
                    } else if (node->kind() == ASTNodeKind::VariantDecl) {
                        VariantDefinition* vd = node->as_variant_def_unsafe();
                        if (vd != nullptr) {
                            VariantDefinition* body = vd;
                            if (vd->generic_parent != nullptr &&
                                vd->generic_parent->kind() ==
                                    ASTNodeKind::GenericVariantDecl) {
                                VariantDefinition* master =
                                    vd->generic_parent
                                        ->as_gen_variant_decl_unsafe()
                                        ->master_impl;
                                if (master != nullptr) body = master;
                            }
                            for (BaseDefMember* member : body->variables()) {
                                if (member == nullptr) continue;
                                if (member->kind() ==
                                    ASTNodeKind::StructMember) {
                                    auto* field =
                                        member->as_struct_member_unsafe();
                                    if (field != nullptr &&
                                        ast_type_has_interior_mutability_impl(
                                            substitute_type_param(
                                                const_cast<BaseType*>(
                                                    field->type.getType()),
                                                gen),
                                            visiting, depth + 1)) {
                                        return true;
                                    }
                                    continue;
                                }
                                auto* vm = member->as_variant_member();
                                if (vm == nullptr) continue;
                                for (auto& entry : vm->values) {
                                    auto* param = entry.second;
                                    if (param != nullptr &&
                                        ast_type_has_interior_mutability_impl(
                                            substitute_type_param(
                                                const_cast<BaseType*>(
                                                    param->type.getType()),
                                                gen),
                                            visiting, depth + 1)) {
                                        return true;
                                    }
                                }
                            }
                            return false;
                        }
                    }
                }
            }
            if (sd == nullptr) {
                // An opaque/unknown generic could hide interior mutability.
                return true;
            }
            const auto name = sd->name_view();
            if (name == chem::string_view("UnsafeCell") ||
                name == chem::string_view("Cell") ||
                name == chem::string_view("RefCell") ||
                name == chem::string_view("Mutex") ||
                name == chem::string_view("RwLock")) {
                return true;
            }
            StructDefinition* body = sd;
            if (sd->generic_parent != nullptr &&
                sd->generic_parent->kind() ==
                    ASTNodeKind::GenericStructDecl) {
                StructDefinition* master =
                    sd->generic_parent->as_gen_struct_def_unsafe()->master_impl;
                if (master != nullptr) body = master;
            }
            for (BaseDefMember* member : body->variables()) {
                auto* sm = member ? member->as_struct_member() : nullptr;
                if (sm == nullptr) continue;
                if (ast_type_has_interior_mutability_impl(
                        substitute_type_param(
                            const_cast<BaseType*>(sm->type.getType()), gen),
                        visiting, depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && ast_type_has_interior_mutability_impl(
                    const_cast<BaseType*>(field->type.getType()), visiting,
                    depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant == nullptr) continue;
            for (auto& entry : variant->values) {
                auto* param = entry.second;
                if (param != nullptr && ast_type_has_interior_mutability_impl(
                        const_cast<BaseType*>(param->type.getType()), visiting,
                        depth + 1)) {
                    return true;
                }
            }
        }
    }
    return false;
}

/**
 * A parameter can retain another borrow when it exposes writable reference
 * storage. A mutable reference can assign through its pointee; a shared
 * reference can only do so through interior mutability. A by-value aggregate is
 * owned by the callee, so the existing retaining-storage analysis applies and
 * the call site pins the source for the call.
 */
static bool ast_param_may_retain(BaseType* canonical) {
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Reference) {
        auto* ref = canonical->as_reference_type_unsafe();
        if (ref->is_mutable) {
            return ast_type_can_hold_borrow(
                const_cast<BaseType*>(ref->type));
        }
        std::unordered_set<BaseType*> visiting;
        return ast_type_has_interior_mutability_impl(
            const_cast<BaseType*>(ref->type), visiting);
    }
    return ast_type_has_retaining_storage(canonical);
}

static void fill_param_retain_regions(
        MIRRegionSignature& sig,
        const std::vector<FunctionParam*>& params,
        const std::vector<std::string_view>& lifetimes) {
    sig.param_may_retain.assign(params.size(), 0);
    sig.param_retain_regions.assign(params.size(), {});
    for (size_t pi = 0; pi < params.size(); ++pi) {
        FunctionParam* param = params[pi];
        BaseType* pt = param ? param->type : nullptr;
        BaseType* pc = pt ? pt->canonical() : nullptr;
        if (pc == nullptr) continue;
        BaseType* storage = pc;
        if (pc->kind() == BaseTypeKind::Reference) {
            storage = const_cast<BaseType*>(
                pc->as_reference_type_unsafe()->type);
        }
        if (!ast_param_may_retain(pc)) continue;
        sig.param_may_retain[pi] = 1;
        std::vector<chem::string_view> names;
        std::unordered_set<BaseType*> visiting;
        collect_named_lifetimes(storage, names, visiting);
        std::unordered_set<MIRRegionId> seen;
        for (chem::string_view name : names) {
            const MIRRegionId region = region_id_for_lifetime(
                lifetimes, std::string_view(name.data(), name.size()));
            if (region != MIR_INVALID_ID && seen.insert(region).second) {
                sig.param_retain_regions[pi].push_back(region);
            }
        }
    }
}

static chem::string_view region_lifetime_of(BaseType* type) {
    if (type == nullptr) return {};
    // Direct `&'a T` first; then aggregate/generic lifetime arguments such as
    // `Holder<'a>` or `View<'a, T>`. MIR types erase lifetimes, so the region
    // signature is the only carrier of the declared argument. A type with more
    // than one lifetime argument uses the first one until the full variance
    // model (S4.2b) lands.
    auto first_of = [](BaseType* t) -> chem::string_view {
        if (t == nullptr) return {};
        if (t->kind() == BaseTypeKind::Reference) {
            return t->as_reference_type()->lifetime;
        }
        if (t->kind() == BaseTypeKind::Generic) {
            for (chem::string_view lt : t->as_generic_type()->lifetime_args) {
                if (!lt.empty()) return lt;
            }
        }
        return {};
    };
    chem::string_view lt = first_of(type);
    if (!lt.empty()) return lt;
    return first_of(type->canonical());
}

uint32_t MIRLowerer::fresh_region_id() {
    if (!builder_) return MIR_INVALID_ID;
    MIRFunction& fn = builder_->function();
    fn.region_var_count += 1;
    return fn.region_var_count;
}

static bool ast_return_arg_carries_borrow_view(BaseType* type) {
    if (type == nullptr) return false;
    if (type->kind() == BaseTypeKind::Reference ||
        type->kind() == BaseTypeKind::Pointer) {
        return false;
    }
    BaseType* canonical = type->canonical();
    if (canonical != nullptr &&
        (canonical->kind() == BaseTypeKind::Reference ||
         canonical->kind() == BaseTypeKind::Pointer)) {
        return false;
    }
    return origin_type_carries_borrow(type);
}

/**
 * A concrete variant return that carries borrows in its payload gets the full
 * inferred parameter union (variant payloads can alias any input). Generic
 * wrapper variants such as `Option<&T>` whose master declaration stores only
 * a bare type parameter keep the legacy receiver-origin method elision rule;
 * a generic variant with a fixed reference payload still gets the union.
 * Instantiated generic variants whose actual payload is a borrow view
 * (`Option<string_view>`, `Result<string_view, E>`) also keep the full union.
 */
static bool variant_decl_uses_full_inferred_origin(VariantDefinition* vd,
                                                   BaseType* return_type = nullptr) {
    if (vd == nullptr) return false;
    if (return_type != nullptr &&
        return_type->kind() == BaseTypeKind::Generic) {
        auto* gen = return_type->as_generic_type_unsafe();
        for (auto& arg : gen->types) {
            if (ast_return_arg_carries_borrow_view(
                    const_cast<BaseType*>(arg.getType()))) {
                return true;
            }
        }
    }
    if (vd->generic_parent == nullptr ||
        vd->generic_parent->kind() != ASTNodeKind::GenericVariantDecl) {
        return true;
    }
    VariantDefinition* body =
        vd->generic_parent->as_gen_variant_decl_unsafe()->master_impl;
    if (body == nullptr) body = vd;
    for (BaseDefMember* member : body->variables()) {
        if (member == nullptr ||
            member->kind() != ASTNodeKind::VariantMember) {
            continue;
        }
        auto* variant = member->as_variant_member_unsafe();
        if (variant == nullptr) continue;
        for (auto& entry : variant->values) {
            auto* param = entry.second;
            if (param != nullptr &&
                origin_type_carries_borrow(
                    const_cast<BaseType*>(param->type.getType()))) {
                return true;
            }
        }
    }
    return false;
}

uint32_t MIRLowerer::intern_region_signature(FunctionDeclaration* decl) {
    if (!decl) return MIR_INVALID_ID;
    std::vector<std::string_view> lifetimes;
    if (decl->generic_parent) {
        for (chem::string_view name : decl->generic_parent->lifetime_params) {
            lifetimes.emplace_back(name.data(), name.size());
        }
    }
    // A method inside a generic struct/union/variant inherits the container's
    // lifetime parameters; the function declaration itself has no
    // `generic_parent` for those. They are the regions its `&self` fields use.
    {
        auto add_container_lifetime = [&](chem::string_view name) {
            if (name.empty()) return;
            const chem::string_view bare = strip_lifetime_quote(name);
            for (std::string_view existing : lifetimes) {
                if (chem::string_view(existing.data(), existing.size()) == bare) {
                    return;
                }
            }
            lifetimes.emplace_back(bare.data(), bare.size());
        };
        ASTNode* parent = decl->parent();
        if (parent != nullptr) {
            if (auto* container = parent->as_extendable_member_container()) {
                if (container->generic_parent != nullptr) {
                    for (chem::string_view name :
                         container->generic_parent->lifetime_params) {
                        add_container_lifetime(name);
                    }
                } else if (container->kind() == ASTNodeKind::StructDecl) {
                    for (chem::string_view name :
                         container->as_struct_def_unsafe()->lifetime_params) {
                        add_container_lifetime(name);
                    }
                }
            }
        }
    }
    // An `async func f() : T` declaration spills a FutureHandle through its
    // generated ramp even though the source return type is `T`; treat it as a
    // future-returning symbol so call-site loans follow the handle.
    const bool future_handle_return =
        decl->is_async() ||
        contains_future_handle_type(
            const_cast<BaseType*>(decl->returnType.getType()));
    bool has_non_self_reference_param = false;
    for (FunctionParam* param : decl->params) {
        if (param == nullptr || param->type == nullptr) continue;
        if (param->name_view() == "self" || param->name_view() == "this") continue;
        BaseType* pc = const_cast<BaseType*>(param->type.getType())->canonical();
        if (pc != nullptr && pc->kind() == BaseTypeKind::Reference) {
            has_non_self_reference_param = true;
            break;
        }
    }
    // An async future owns a frame containing every borrowed input. An
    // ordinary (non-async) function returning a FutureHandle from a non-self
    // reference parameter is a pass-through wrapper; its result carries that
    // input loan too. `&self` wrappers are left alone: many return a future
    // built from an fd/int and do not actually retain the receiver.
    const bool future_borrow_return = future_handle_return &&
        (decl->is_async() || has_non_self_reference_param);
    // Only an async function's own frame retains every borrowed input. A
    // non-async pass-through wrapper returns a future produced by another call;
    // its actual loan is mapped from that call, so adding synthetic
    // `param_region -> return_region` edges here would falsely claim that every
    // input outlives the declared return lifetime.
    const bool async_future_return = future_handle_return && decl->is_async();
    std::vector<std::string_view> param_lifetimes;
    param_lifetimes.reserve(decl->params.size());
    for (FunctionParam* param : decl->params) {
        chem::string_view lt = region_lifetime_of(param ? param->type : nullptr);
        // `&self` is elided by the signature pass without writing a name on the
        // receiver; the region is the same one the elided output uses.
        if (lt.empty() && param &&
            (param->name_view() == "self" || param->name_view() == "this")) {
            lt = "elided";
        }
        // An elided reference parameter is the caller's input region. Tie it
        // to the synthetic future return region below when applicable, and give
        // ordinary wrappers a caller-visible region for result-loan mapping.
        if (lt.empty() && param && param->type) {
            BaseType* pt = const_cast<BaseType*>(param->type.getType());
            BaseType* pc = pt != nullptr ? pt->canonical() : nullptr;
            if (pc != nullptr && pc->kind() == BaseTypeKind::Reference) {
                lt = "elided";
            }
        }
        param_lifetimes.emplace_back(lt.data(), lt.size());
    }
    chem::string_view return_lt = decl->return_lifetime;
    // The handle type now carries its frame borrow lifetime (`'static` for an
    // owning frame, an elided/named lifetime for borrowed frame state). Prefer
    // that declared argument; fall back to the synthetic elided region for
    // older declarations that still spell `FutureHandle<T>`.
    if (return_lt.empty()) return_lt = region_lifetime_of(decl->returnType);
    if (return_lt.empty() && future_borrow_return) return_lt = "elided";
    std::vector<std::pair<std::string_view, std::string_view>> outlives;
    if (decl->where_clause) {
        for (const LifetimeBound& bound : decl->where_clause->lifetime_bounds) {
            for (chem::string_view target : bound.bounds) {
                outlives.emplace_back(
                    std::string_view(bound.param_name.data(), bound.param_name.size()),
                    std::string_view(target.data(), target.size())
                );
            }
        }
    }
    MIRRegionSignature sig = make_region_signature(
        lifetimes, param_lifetimes,
        std::string_view(return_lt.data(), return_lt.size()),
        outlives
    );
    sig.future_return = future_handle_return;
    // A generic function's own lifetime parameters are universally quantified
    // at every use site (the higher-ranked contract of a function value).
    // Container lifetimes are not: they come from the enclosing instantiation.
    if (decl->generic_parent != nullptr) {
        const size_t own = decl->generic_parent->lifetime_params.size();
        for (size_t i = 0; i < own && i < sig.lifetime_param_count; ++i) {
            sig.hrtb_binders.push_back(static_cast<MIRRegionId>(i + 1));
        }
    }
    if (async_future_return && sig.return_region != MIR_INVALID_ID &&
        sig.return_region != MIR_REGION_STATIC) {
        // The future owns a frame containing every borrowed input. Make the
        // declared return region outlived by each parameter region so the
        // generic region machinery can attach those loans to the handle.
        for (MIRRegionId pr : sig.param_regions) {
            if (pr != MIR_INVALID_ID && pr != MIR_REGION_STATIC) {
                sig.outlives.emplace_back(pr, sig.return_region);
            }
        }
    }

    // S4.2b: an aggregate parameter can carry references in its fields. Their
    // declared lifetime is the aggregate's lifetime argument, not the
    // parameter's own region (an aggregate parameter has none). Record the
    // field name constant and the resolved region so MIRBorrowCheck can treat
    // `return p.field` exactly like a reference parameter return.
    VarianceAnalysis variance;
    sig.param_field_regions.resize(decl->params.size());
    for (size_t pi = 0; pi < decl->params.size(); ++pi) {
        FunctionParam* param = decl->params[pi];
        BaseType* pt = param ? param->type : nullptr;
        if (pt == nullptr) continue;
        BaseType* canonical = pt->canonical();
        if (canonical == nullptr) continue;
        BaseType* aggregate = canonical;
        if (canonical->kind() == BaseTypeKind::Reference) {
            // `&self` / `&Pair<'a, 'b>`: the fields belong to the referent.
            aggregate = canonical->as_reference_type_unsafe()->type;
        }
        if (aggregate == nullptr) continue;
        BaseType* agg_canonical = aggregate->canonical();
        if (agg_canonical == nullptr) continue;
        if (agg_canonical->kind() == BaseTypeKind::Array) {
            // A fixed array of references (including a top-level array
            // parameter such as `[2]&mut int`) carries one reference leaf per
            // element (or one wildcard leaf for a large array), just like the
            // function-type signature path.
            auto* array = agg_canonical->as_array_type_unsafe();
            BaseType* elem = const_cast<BaseType*>(array->elem_type.getType());
            BaseType* elem_canonical = elem != nullptr ? elem->canonical() : nullptr;
            if (elem_canonical != nullptr &&
                elem_canonical->kind() == BaseTypeKind::Reference) {
                auto* ref = elem_canonical->as_reference_type_unsafe();
                chem::string_view actual = ref->lifetime;
                if (actual.empty()) actual = "elided";
                const MIRRegionId region = region_id_for_lifetime(
                    lifetimes, std::string_view(actual.data(), actual.size()));
                if (region != MIR_INVALID_ID) {
                    const uint64_t count = array->get_array_size();
                    if (count > 64) {
                        MIRParamFieldRegion fr;
                        fr.field_index = MIR_INVALID_ID;
                        fr.field_name = MIR_INVALID_ID;
                        fr.region = region;
                        fr.variance = MIRVariance::Covariant;
                        fr.path.push_back(MIRParamPathStep{
                            MIR_INVALID_ID, MIR_INVALID_ID, true});
                        sig.param_field_regions[pi].push_back(fr);
                    } else {
                        for (uint64_t i = 0; i < count; ++i) {
                            MIRParamFieldRegion fr;
                            fr.field_index = MIR_INVALID_ID;
                            fr.field_name = MIR_INVALID_ID;
                            fr.region = region;
                            fr.variance = MIRVariance::Covariant;
                            fr.path.push_back(MIRParamPathStep{
                                MIR_INVALID_ID, static_cast<uint32_t>(i), true});
                            sig.param_field_regions[pi].push_back(fr);
                        }
                    }
                }
            }
            continue;
        }
        StructDefinition* sd = aggregate->get_direct_linked_struct();
        if (sd == nullptr) continue;
        // A generic instantiation can be a signature-only shallow copy whose
        // body is not finalized yet. The master declaration always has the
        // field list and the lifetime parameters, so use it for the mapping.
        StructDefinition* body = sd;
        if (sd->generic_parent != nullptr &&
            sd->generic_parent->kind() == ASTNodeKind::GenericStructDecl) {
            StructDefinition* master =
                sd->generic_parent->as_gen_struct_def_unsafe()->master_impl;
            if (master != nullptr && (sd->variables().empty() ||
                                      sd->lifetime_params.empty())) {
                body = master;
            }
        }
        std::vector<chem::string_view> decl_lifetimes = body->lifetime_params;
        if (decl_lifetimes.empty() && body->generic_parent != nullptr) {
            decl_lifetimes = body->generic_parent->lifetime_params;
        }
        auto* gt = agg_canonical->kind() == BaseTypeKind::Generic
                       ? agg_canonical->as_generic_type_unsafe()
                       : (aggregate->kind() == BaseTypeKind::Generic
                              ? aggregate->as_generic_type_unsafe()
                              : nullptr);
        // Prefer the written lifetime arguments (`Pair<'a, 'b>`). A method's
        // `&self` often carries only the concrete/linked struct type, so fall
        // back to the declaration's own lifetime names: the method signature
        // already includes the container's lifetime parameters by name.
        std::vector<chem::string_view> actual_lifetimes;
        if (gt != nullptr && gt->lifetime_args.size() == decl_lifetimes.size()) {
            actual_lifetimes = gt->lifetime_args;
        } else {
            actual_lifetimes = decl_lifetimes;
        }
        if (actual_lifetimes.size() != decl_lifetimes.size()) continue;
        const TypeId tid = types_.map(aggregate);
        if (tid == MIR_INVALID_ID || tid >= module_.types.types.size()) continue;
        const MIRTypeRecord& rec = module_.types.types[tid];
        for (BaseDefMember* member : body->variables()) {
            auto* sm = member ? member->as_struct_member() : nullptr;
            if (sm == nullptr) continue;
            BaseType* ft = const_cast<BaseType*>(sm->type.getType());
            if (ft == nullptr) continue;
            const chem::string_view fname = sm->name_view();
            BaseType* ftc = ft->canonical();
            if (ftc == nullptr) continue;
            uint32_t field_index = MIR_INVALID_ID;
            const std::string_view fname_sv(fname.data(), fname.size());
            for (uint32_t i = 0; i < rec.data_count; ++i) {
                const MIRFieldInfo* fi = module_.types.field_of(tid, i);
                if (fi != nullptr && module_.types.field_name_view(*fi) == fname_sv) {
                    field_index = i;
                    break;
                }
            }
            const ConstantId field_name = module_.constants.add_string(
                MIR_INVALID_ID, fname.data(), static_cast<uint32_t>(fname.size()));
            if (ftc->kind() == BaseTypeKind::Array) {
                auto* array = ftc->as_array_type_unsafe();
                BaseType* elem = const_cast<BaseType*>(array->elem_type.getType());
                BaseType* elem_canonical =
                    elem != nullptr ? elem->canonical() : nullptr;
                if (array->get_array_size() > 64 && elem_canonical != nullptr &&
                    elem_canonical->kind() == BaseTypeKind::Reference) {
                    auto* ref = elem_canonical->as_reference_type_unsafe();
                    chem::string_view actual = map_field_lifetime(
                        ref->lifetime, decl_lifetimes, actual_lifetimes);
                    if (actual.empty()) actual = "elided";
                    const MIRRegionId region = region_id_for_lifetime(
                        lifetimes, std::string_view(actual.data(), actual.size()));
                    if (region != MIR_INVALID_ID) {
                        MIRParamFieldRegion fr;
                        fr.field_index = field_index;
                        fr.field_name = field_name;
                        fr.region = region;
                        fr.variance = MIRVariance::Covariant;
                        fr.path.push_back(
                            MIRParamPathStep{field_name, MIR_INVALID_ID, false});
                        fr.path.push_back(
                            MIRParamPathStep{MIR_INVALID_ID, MIR_INVALID_ID, true});
                        sig.param_field_regions[pi].push_back(fr);
                    }
                }
                continue;
            }
            if (ftc->kind() != BaseTypeKind::Reference) {
                // Declaration signatures seed only direct reference fields and
                // direct large reference arrays; function-type signatures add
                // nested/variant leaves.
                continue;
            }
            bool added_field_region = false;
            const std::vector<Variance> uses =
                variance.lifetime_uses(ftc, decl_lifetimes);
            for (size_t li = 0; li < uses.size() && li < actual_lifetimes.size(); ++li) {
                if (uses[li] == Variance::Bivariant) continue;
                const chem::string_view actual = actual_lifetimes[li];
                const MIRRegionId region = region_id_for_lifetime(
                    lifetimes, std::string_view(actual.data(), actual.size()));
                if (region == MIR_INVALID_ID) continue;
                MIRParamFieldRegion fr;
                fr.field_index = field_index;
                fr.field_name = field_name;
                fr.region = region;
                fr.variance = static_cast<MIRVariance>(uses[li]);
                sig.param_field_regions[pi].push_back(fr);
                added_field_region = true;
            }
            if (!added_field_region) {
                // A lifetime-parameterless aggregate field with an elided
                // reference (for example `struct W { r: &mut int }`) still
                // traces back to its caller's reference: record the synthetic
                // elided region so by-value aggregate calls can map the result
                // loan to the actual field loan.
                auto* ref = ftc->as_reference_type_unsafe();
                chem::string_view actual = map_field_lifetime(
                    ref->lifetime, decl_lifetimes, actual_lifetimes);
                if (actual.empty()) actual = "elided";
                const MIRRegionId region = region_id_for_lifetime(
                    lifetimes, std::string_view(actual.data(), actual.size()));
                if (region != MIR_INVALID_ID) {
                    MIRParamFieldRegion fr;
                    fr.field_index = field_index;
                    fr.field_name = field_name;
                    fr.region = region;
                    fr.variance = MIRVariance::Covariant;
                    sig.param_field_regions[pi].push_back(fr);
                }
            }
        }
    }
    if (async_future_return && sig.return_region != MIR_INVALID_ID &&
        sig.return_region != MIR_REGION_STATIC) {
        for (const auto& fields : sig.param_field_regions) {
            for (const MIRParamFieldRegion& fr : fields) {
                if (fr.region != MIR_INVALID_ID && fr.region != MIR_REGION_STATIC) {
                    sig.outlives.emplace_back(fr.region, sig.return_region);
                }
            }
        }
    }
    fill_param_retain_regions(sig, decl->params, lifetimes);
    // A1.1 additive origin masks: consume the A1.2 frontend metadata, or
    // derive conservative masks from the existing region/lifetime fields for
    // legacy explicit-lifetime declarations. Existing region fields are left
    // untouched so the legacy borrow checks keep their exact semantics.
    {
        MIRRegionOriginConfig origin_config;
        origin_config.contract = MIROriginContract::ExistingLifetime;
        origin_config.param_count = static_cast<uint32_t>(decl->params.size());
        origin_config.param_carries_borrow.reserve(decl->params.size());
        for (FunctionParam* param : decl->params) {
            BaseType* pt = param ? const_cast<BaseType*>(param->type.getType())
                                 : nullptr;
            bool carries = pt != nullptr &&
                origin_type_carries_borrow(pt);
            origin_config.param_carries_borrow.push_back(carries ? 1 : 0);
        }
        const FunctionOriginMetadata& origin = decl->return_origin;
        BaseType* return_type = decl->returnType
                                    ? const_cast<BaseType*>(decl->returnType.getType())
                                    : nullptr;
        const bool metadata_inferred =
            origin.kind == ReturnOriginKind::InferredUnion;
        bool fallback_inferred = false;
        if (origin.kind == ReturnOriginKind::ExistingLifetime &&
            !origin.from_annotation) {
            bool explicit_lifetime_syntax =
                origin.uses_explicit_lifetime_syntax;
            if (!explicit_lifetime_syntax) {
                if (!decl->return_lifetime.empty()) {
                    explicit_lifetime_syntax = true;
                }
                if (!explicit_lifetime_syntax &&
                    decl->generic_parent != nullptr &&
                    !decl->generic_parent->lifetime_params.empty()) {
                    explicit_lifetime_syntax = true;
                }
                if (!explicit_lifetime_syntax && return_type != nullptr &&
                    origin_type_has_written_lifetime(return_type)) {
                    explicit_lifetime_syntax = true;
                }
                if (!explicit_lifetime_syntax) {
                    for (FunctionParam* param : decl->params) {
                        BaseType* pt = param
                                           ? const_cast<BaseType*>(param->type.getType())
                                           : nullptr;
                        if (pt != nullptr &&
                            origin_type_has_written_lifetime(pt)) {
                            explicit_lifetime_syntax = true;
                            break;
                        }
                    }
                }
            }
            // Generic instantiations are shallow copies made before TypeVerify
            // classifies the master's inferred return origin. Derive the same
            // conservative default union here when the copied metadata is
            // still the unresolved placeholder and no explicit lifetime syntax
            // exists.
            fallback_inferred =
                !explicit_lifetime_syntax && return_type != nullptr &&
                origin_type_carries_borrow(return_type);
        }
        if (metadata_inferred || fallback_inferred) {
            origin_config.contract = MIROriginContract::InferredUnion;
            bool variant_return = false;
            if (return_type != nullptr) {
                BaseType* rtc = return_type->canonical();
                ASTNode* return_node =
                    rtc != nullptr
                        ? rtc->get_direct_linked_canonical_node()
                        : nullptr;
                variant_return =
                    return_node != nullptr &&
                    return_node->kind() == ASTNodeKind::VariantDecl &&
                    variant_decl_uses_full_inferred_origin(
                        return_node->as_variant_def_unsafe(), return_type);
            }
            if (metadata_inferred) {
                origin_config.source_param_indices =
                    origin.source_param_indices;
                if (variant_return) {
                    // TypeVerify narrowed an instantiated generic wrapper
                    // (`Option<&T>`) method to `&self`. For a view-bearing
                    // instantiation (`Option<string_view>`) restore the full
                    // borrow-parameter union so a view argument remains live.
                    origin_config.source_param_indices.clear();
                    for (uint32_t i = 0;
                         i < origin_config.param_carries_borrow.size(); ++i) {
                        if (origin_config.param_carries_borrow[i] != 0) {
                            origin_config.source_param_indices.push_back(i);
                        }
                    }
                }
            } else {
                for (uint32_t i = 0;
                     i < origin_config.param_carries_borrow.size(); ++i) {
                    if (origin_config.param_carries_borrow[i] != 0) {
                        origin_config.source_param_indices.push_back(i);
                    }
                }
                // Methods returning an aggregate wrapper with `&self` use the
                // receiver origin (legacy method elision rule); direct
                // reference returns keep the full inferred union.
                uint32_t self_ref_index = MIR_INVALID_ID;
                for (uint32_t i = 0; i < decl->params.size(); ++i) {
                    FunctionParam* param = decl->params[i];
                    if (param == nullptr ||
                        (param->name_view() != "self" &&
                         param->name_view() != "this")) {
                        continue;
                    }
                    BaseType* pt = param->type
                                       ? const_cast<BaseType*>(param->type.getType())
                                       : nullptr;
                    BaseType* ptc = pt ? pt->canonical() : nullptr;
                    if ((pt != nullptr &&
                         pt->kind() == BaseTypeKind::Reference) ||
                        (ptc != nullptr &&
                         ptc->kind() == BaseTypeKind::Reference)) {
                        self_ref_index = i;
                        break;
                    }
                }
                if (self_ref_index != MIR_INVALID_ID &&
                    return_type != nullptr) {
                    BaseType* rtc = return_type->canonical();
                    const bool direct_ref =
                        return_type->kind() == BaseTypeKind::Reference ||
                        (rtc != nullptr &&
                         rtc->kind() == BaseTypeKind::Reference);
                    if (!direct_ref && !variant_return) {
                        origin_config.source_param_indices.clear();
                        if (self_ref_index <
                            origin_config.param_carries_borrow.size() &&
                            origin_config.param_carries_borrow[self_ref_index] != 0) {
                            origin_config.source_param_indices.push_back(
                                self_ref_index);
                        }
                    }
                }
            }
            // Default inferred union never gains the static origin (A1.2).
            origin_config.includes_static = false;
        } else if (origin.kind == ReturnOriginKind::ExplicitFrom) {
            origin_config.contract = MIROriginContract::ExplicitFrom;
            origin_config.source_param_indices = origin.source_param_indices;
            origin_config.includes_static = origin.includes_static;
        }
        populate_origin_masks(sig, origin_config);
    }
    // A1.27 audit-gated wrapper escape summary. Attached only after the
    // frontend resolver accepted the declaration (allowlist + structure), so
    // unannotated/failed declarations leave the signature bit-identical.
    if (decl->wrapper_escape.resolved && decl->wrapper_escape.trusted_accepted &&
        !decl->wrapper_escape.param_escape.empty() &&
        decl->wrapper_escape.param_escape.size() == decl->params.size()) {
        sig.trusted_wrapper = true;
        sig.wrapper_param_escape = decl->wrapper_escape.param_escape;
    }
    return module_.add_region_signature(std::move(sig));
}

uint32_t MIRLowerer::intern_function_type_region_signature(FunctionType* type) {
    if (type == nullptr) return MIR_INVALID_ID;
    std::vector<chem::string_view> names;
    std::vector<bool> is_hrtb;
    auto add_name = [&](chem::string_view name, bool hrtb) {
        const chem::string_view bare = strip_lifetime_quote(name);
        if (bare.empty() || bare == "static" || bare == "self" ||
            bare == "elided") {
            return;
        }
        for (size_t i = 0; i < names.size(); ++i) {
            if (names[i] == bare) {
                is_hrtb[i] = is_hrtb[i] || hrtb;
                return;
            }
        }
        names.push_back(bare);
        is_hrtb.push_back(hrtb);
    };
    // Explicit `for<'a>` binders are higher-ranked. A function *value* of a
    // lifetime-generic declaration (`func <'a> f`) is equally universal at
    // its use site, even though its FunctionType has no binder list.
    for (chem::string_view binder : type->binder_lifetimes) {
        add_name(binder, true);
    }
    if (FunctionDeclaration* decl = type->as_function()) {
        if (decl->generic_parent != nullptr) {
            for (chem::string_view binder :
                 decl->generic_parent->lifetime_params) {
                add_name(binder, true);
            }
        }
    }
    // Named lifetimes in the parameter/return types that belong to the
    // enclosing scope (free non-HRTB parameters). Their identity is enough for
    // the call-site contract: a result region equal to an input region maps
    // the input loan to the result.
    {
        std::unordered_set<BaseType*> visiting;
        std::vector<chem::string_view> free_names;
        for (FunctionParam* param : type->params) {
            if (param != nullptr) {
                collect_named_lifetimes(param->type, free_names, visiting);
            }
        }
        collect_named_lifetimes(
            const_cast<BaseType*>(type->returnType.getType()), free_names,
            visiting);
        for (chem::string_view name : free_names) add_name(name, false);
    }
    std::vector<std::string_view> lifetimes;
    lifetimes.reserve(names.size());
    for (chem::string_view name : names) {
        lifetimes.emplace_back(name.data(), name.size());
    }
    std::vector<std::string_view> param_lifetimes;
    param_lifetimes.reserve(type->params.size());
    for (FunctionParam* param : type->params) {
        BaseType* pt = param ? param->type : nullptr;
        BaseType* canonical = pt ? pt->canonical() : nullptr;
        if (canonical != nullptr && canonical->kind() == BaseTypeKind::Reference) {
            chem::string_view lt =
                canonical->as_reference_type_unsafe()->lifetime;
            // A direct reference with no written lifetime is an elided call
            // input, not a by-value parameter. The call contract needs the
            // region so multi-borrow calls can count and pin it.
            if (lt.empty()) lt = "elided";
            param_lifetimes.emplace_back(lt.data(), lt.size());
        } else {
            param_lifetimes.emplace_back();
        }
    }
    BaseType* ret = const_cast<BaseType*>(type->returnType.getType());
    chem::string_view return_lt = region_lifetime_of(ret);
    if (contains_future_handle_type(ret)) {
        const chem::string_view future_lt = future_handle_lifetime_of(ret);
        if (!future_lt.empty()) return_lt = future_lt;
    }
    if (return_lt.empty() && ret != nullptr) {
        BaseType* ret_canonical = ret->canonical();
        if (ret_canonical != nullptr &&
            ret_canonical->kind() == BaseTypeKind::Reference) {
            return_lt = "elided";
        }
    }
    // Elided function-pointer types (`(v: &mut T) => &mut T`) have no named
    // lifetime binders, but their synthetic `elided` regions are still a
    // complete per-call contract: the result can only alias the elided
    // inputs. Emit the signature instead of discarding it for an empty name
    // list. Only a function type with no reference/elided region at all keeps
    // the old "no callsite signature" path.
    bool has_any_region = !return_lt.empty();
    for (std::string_view lt : param_lifetimes) {
        if (!lt.empty()) {
            has_any_region = true;
            break;
        }
    }
    if (!has_any_region) return MIR_INVALID_ID;
    MIRRegionSignature sig = make_region_signature(
        lifetimes, param_lifetimes,
        std::string_view(return_lt.data(), return_lt.size()), {});
    sig.future_return = contains_future_handle_type(ret);
    sig.param_may_retain.resize(type->params.size(), 0);
    for (size_t pi = 0; pi < type->params.size(); ++pi) {
        FunctionParam* param = type->params[pi];
        BaseType* pt = param ? param->type : nullptr;
        BaseType* pc = pt ? pt->canonical() : nullptr;
        if (pc == nullptr) continue;
        if (ast_param_may_retain(pc)) sig.param_may_retain[pi] = 1;
    }
    fill_param_retain_regions(sig, type->params, lifetimes);
    sig.hrtb_binders.reserve(lifetimes.size());
    for (size_t i = 0; i < lifetimes.size(); ++i) {
        if (is_hrtb[i]) {
            sig.hrtb_binders.push_back(static_cast<MIRRegionId>(i + 1));
        }
    }

    // HRTB aggregate parameters: record every reference leaf, including
    // nested structs, variant payloads, and fixed-array elements, with its
    // root-to-leaf path and declared region.
    // The call-site borrow checker follows the same path through the aggregate
    // field-source chain, so nested borrowed results map to the right loan.
    sig.param_field_regions.resize(type->params.size());
    for (size_t pi = 0; pi < type->params.size(); ++pi) {
        FunctionParam* param = type->params[pi];
        BaseType* pt = param ? param->type : nullptr;
        BaseType* canonical = pt ? pt->canonical() : nullptr;
        if (canonical == nullptr || canonical->kind() == BaseTypeKind::Reference) {
            continue;
        }
        auto find_field_index = [&](TypeId owner_tid, std::string_view name)
                -> uint32_t {
            if (owner_tid == MIR_INVALID_ID ||
                owner_tid >= module_.types.types.size()) {
                return MIR_INVALID_ID;
            }
            const MIRTypeRecord& rec = module_.types.types[owner_tid];
            for (uint32_t i = 0; i < rec.data_count; ++i) {
                const MIRFieldInfo* fi = module_.types.field_of(owner_tid, i);
                if (fi != nullptr && module_.types.field_name_view(*fi) == name) {
                    return i;
                }
            }
            return MIR_INVALID_ID;
        };
        auto add_leaves = [&](auto&& self, BaseType* aggregate,
                              const std::vector<chem::string_view>& parent_decl,
                              const std::vector<chem::string_view>& parent_actual,
                              uint32_t last_field_index,
                              std::vector<MIRParamPathStep>& path) -> void {
            BaseType* ac = aggregate ? aggregate->canonical() : nullptr;
            if (ac == nullptr) return;
            if (ac->kind() == BaseTypeKind::Array) {
                auto* arr = ac->as_array_type_unsafe();
                BaseType* elem = const_cast<BaseType*>(arr->elem_type.getType());
                const uint64_t count = arr->get_array_size();
                if (elem == nullptr || count == 0) return;
                if (count > 64) {
                    // A large array of direct references is described by one
                    // wildcard element step; the borrow checker keeps a single
                    // element-loan region for the whole array. This works at
                    // any aggregate depth: the leaf keeps the full field/index
                    // path and the MIR load keys the wildcard by its owning
                    // root and leaf field index.
                    BaseType* elem_canonical = elem->canonical();
                    if (elem_canonical == nullptr ||
                        elem_canonical->kind() != BaseTypeKind::Reference) {
                        return;
                    }
                    auto* ref = elem_canonical->as_reference_type_unsafe();
                    chem::string_view actual = map_field_lifetime(
                        ref->lifetime, parent_decl, parent_actual);
                    if (actual.empty()) actual = "elided";
                    const MIRRegionId region = region_id_for_lifetime(
                        lifetimes, std::string_view(actual.data(), actual.size()));
                    if (region == MIR_INVALID_ID) return;
                    ConstantId leaf_field_name = MIR_INVALID_ID;
                    for (auto it = path.rbegin(); it != path.rend(); ++it) {
                        if (!it->is_index) {
                            leaf_field_name = it->field;
                            break;
                        }
                    }
                    path.push_back(MIRParamPathStep{
                        MIR_INVALID_ID, MIR_INVALID_ID, true});
                    MIRParamFieldRegion fr;
                    fr.field_index = last_field_index;
                    fr.field_name = leaf_field_name;
                    fr.path = path;
                    fr.region = region;
                    fr.variance = MIRVariance::Covariant;
                    sig.param_field_regions[pi].push_back(fr);
                    path.pop_back();
                    return;
                }
                for (uint64_t i = 0; i < count; ++i) {
                    path.push_back(MIRParamPathStep{
                        MIR_INVALID_ID, static_cast<uint32_t>(i), true});
                    self(self, elem, parent_decl, parent_actual,
                         last_field_index, path);
                    path.pop_back();
                }
                return;
            }
            StructDefinition* sd = ac->get_direct_linked_struct();
            VariantDefinition* vd = nullptr;
            if (sd == nullptr) {
                ASTNode* node = ac->get_direct_linked_canonical_node();
                if (node != nullptr) {
                    if (node->kind() == ASTNodeKind::StructDecl) {
                        sd = node->as_struct_def_unsafe();
                    } else if (node->kind() == ASTNodeKind::VariantDecl) {
                        vd = node->as_variant_def_unsafe();
                    }
                }
            }
            if (sd == nullptr && vd == nullptr) return;
            if (sd != nullptr) {
                StructDefinition* body = sd;
                if (sd->generic_parent != nullptr &&
                    sd->generic_parent->kind() == ASTNodeKind::GenericStructDecl) {
                    StructDefinition* master =
                        sd->generic_parent->as_gen_struct_def_unsafe()->master_impl;
                    if (master != nullptr) body = master;
                }
                std::vector<chem::string_view> decl_lifetimes = body->lifetime_params;
                if (decl_lifetimes.empty() && body->generic_parent != nullptr) {
                    decl_lifetimes = body->generic_parent->lifetime_params;
                }
                auto* gt = (ac->kind() == BaseTypeKind::Generic)
                               ? ac->as_generic_type_unsafe()
                               : (aggregate->kind() == BaseTypeKind::Generic
                                      ? aggregate->as_generic_type_unsafe()
                                      : nullptr);
                std::vector<chem::string_view> actual_lifetimes = decl_lifetimes;
                if (gt != nullptr && gt->lifetime_args.size() == decl_lifetimes.size()) {
                    actual_lifetimes.clear();
                    for (chem::string_view lifetime : gt->lifetime_args) {
                        actual_lifetimes.push_back(map_field_lifetime(
                            lifetime, parent_decl, parent_actual));
                    }
                }
                const TypeId tid = types_.map(ac);
                if (tid == MIR_INVALID_ID || tid >= module_.types.types.size()) return;
                for (BaseDefMember* member : body->variables()) {
                    auto* sm = member ? member->as_struct_member() : nullptr;
                    if (sm == nullptr) continue;
                    BaseType* ft = substitute_type_param(
                        const_cast<BaseType*>(sm->type.getType()), gt);
                    BaseType* ftc = ft ? ft->canonical() : nullptr;
                    if (ftc == nullptr) continue;
                    const auto field_name = sm->name_view();
                    const ConstantId fc = module_.constants.add_string(
                        MIR_INVALID_ID, field_name.data(),
                        static_cast<uint32_t>(field_name.size()));
                    const uint32_t field_index = find_field_index(
                        tid, std::string_view(field_name.data(), field_name.size()));
                    if (ftc->kind() == BaseTypeKind::Reference) {
                        auto* ref = ftc->as_reference_type_unsafe();
                        chem::string_view actual = map_field_lifetime(
                            ref->lifetime, decl_lifetimes, actual_lifetimes);
                        if (actual.empty()) actual = "elided";
                        const MIRRegionId region = region_id_for_lifetime(
                            lifetimes, std::string_view(actual.data(), actual.size()));
                        if (region == MIR_INVALID_ID) continue;
                        path.push_back(MIRParamPathStep{fc, MIR_INVALID_ID, false});
                        MIRParamFieldRegion fr;
                        fr.field_index = field_index;
                        fr.field_name = fc;
                        fr.path = path;
                        fr.region = region;
                        fr.variance = MIRVariance::Covariant;
                        sig.param_field_regions[pi].push_back(fr);
                        path.pop_back();
                        continue;
                    }
                    const TypeId field_tid = types_.map(ftc);
                    if (field_tid == MIR_INVALID_ID ||
                        field_tid >= module_.types.types.size()) {
                        continue;
                    }
                    const auto field_kind = module_.types.types[field_tid].kind;
                    if (field_kind != MIRTypeKind::Struct &&
                        field_kind != MIRTypeKind::Variant &&
                        field_kind != MIRTypeKind::Array) {
                        continue;
                    }
                    path.push_back(MIRParamPathStep{fc, MIR_INVALID_ID, false});
                    self(self, ftc, decl_lifetimes, actual_lifetimes,
                         field_index, path);
                    path.pop_back();
                }
                return;
            }
            // Variant payloads are stored as fields named `<Member>.<param>`.
            // They participate in exactly the same field-source chain as a
            // struct field, so a borrowed payload result is path-mapped.
            VariantDefinition* body = vd;
            if (vd->generic_parent != nullptr &&
                vd->generic_parent->kind() == ASTNodeKind::GenericVariantDecl) {
                VariantDefinition* master =
                    vd->generic_parent->as_gen_variant_decl_unsafe()->master_impl;
                if (master != nullptr) body = master;
            }
            std::vector<chem::string_view> decl_lifetimes;
            if (body->generic_parent != nullptr) {
                decl_lifetimes = body->generic_parent->lifetime_params;
            }
            auto* gt = (ac->kind() == BaseTypeKind::Generic)
                           ? ac->as_generic_type_unsafe()
                           : (aggregate->kind() == BaseTypeKind::Generic
                                  ? aggregate->as_generic_type_unsafe()
                                  : nullptr);
            std::vector<chem::string_view> actual_lifetimes = decl_lifetimes;
            if (gt != nullptr && gt->lifetime_args.size() == decl_lifetimes.size()) {
                actual_lifetimes.clear();
                for (chem::string_view lifetime : gt->lifetime_args) {
                    actual_lifetimes.push_back(map_field_lifetime(
                        lifetime, parent_decl, parent_actual));
                }
            }
            const TypeId tid = types_.map(ac);
            if (tid == MIR_INVALID_ID || tid >= module_.types.types.size()) return;
            for (BaseDefMember* member : body->variables()) {
                auto* vm = member ? member->as_variant_member() : nullptr;
                if (vm == nullptr) continue;
                for (auto& entry : vm->values) {
                    auto* param = entry.second;
                    if (param == nullptr) continue;
                    BaseType* ft = substitute_type_param(
                        const_cast<BaseType*>(param->type.getType()), gt);
                    BaseType* ftc = ft ? ft->canonical() : nullptr;
                    if (ftc == nullptr) continue;
                    std::string fname(vm->name.data(), vm->name.size());
                    fname.push_back('.');
                    fname.append(entry.first.data(), entry.first.size());
                    const ConstantId fc = module_.constants.add_string(
                        MIR_INVALID_ID, fname.data(),
                        static_cast<uint32_t>(fname.size()));
                    const uint32_t field_index = find_field_index(tid, fname);
                    if (ftc->kind() == BaseTypeKind::Reference) {
                        auto* ref = ftc->as_reference_type_unsafe();
                        chem::string_view actual = map_field_lifetime(
                            ref->lifetime, decl_lifetimes, actual_lifetimes);
                        if (actual.empty()) actual = "elided";
                        const MIRRegionId region = region_id_for_lifetime(
                            lifetimes, std::string_view(actual.data(), actual.size()));
                        if (region == MIR_INVALID_ID) continue;
                        path.push_back(MIRParamPathStep{fc, MIR_INVALID_ID, false});
                        MIRParamFieldRegion fr;
                        fr.field_index = field_index;
                        fr.field_name = fc;
                        fr.path = path;
                        fr.region = region;
                        fr.variance = MIRVariance::Covariant;
                        sig.param_field_regions[pi].push_back(fr);
                        path.pop_back();
                        continue;
                    }
                    const TypeId field_tid = types_.map(ftc);
                    if (field_tid == MIR_INVALID_ID ||
                        field_tid >= module_.types.types.size()) {
                        continue;
                    }
                    const auto field_kind = module_.types.types[field_tid].kind;
                    if (field_kind != MIRTypeKind::Struct &&
                        field_kind != MIRTypeKind::Variant &&
                        field_kind != MIRTypeKind::Array) {
                        continue;
                    }
                    path.push_back(MIRParamPathStep{fc, MIR_INVALID_ID, false});
                    self(self, ftc, decl_lifetimes, actual_lifetimes,
                         field_index, path);
                    path.pop_back();
                }
            }
        };
        std::vector<MIRParamPathStep> path;
        add_leaves(add_leaves, canonical, {}, {}, MIR_INVALID_ID, path);
    }
    return module_.add_region_signature(std::move(sig));
}

void MIRLowerer::attach_call_region_signature(FunctionType* type) {
    if (type == nullptr) return;
    MIRFunction& fn = builder_->function();
    if (fn.instructions.empty()) return;
    const uint32_t inst = static_cast<uint32_t>(fn.instructions.size() - 1);
    if (fn.instructions[inst].opcode() != MIROpcode::CallIndirect) return;
    const uint32_t signature = intern_function_type_region_signature(type);
    if (signature != MIR_INVALID_ID) {
        fn.call_region_signatures.push_back({inst, signature});
    }
}

ValueId MIRLowerer::call_indirect_with_regions(ValueId fn, TypeId result_type,
                                               const MIROperand* args, uint32_t count,
                                               FunctionType* type) {
    const ValueId value = builder_->call_indirect(fn, result_type, args, count);
    attach_call_region_signature(type);
    return value;
}

void MIRLowerer::call_indirect_sret_with_regions(ValueId fn, PlaceId result_place,
                                                 const MIROperand* args, uint32_t count,
                                                 FunctionType* type) {
    builder_->call_indirect_sret(fn, result_place, args, count);
    attach_call_region_signature(type);
}

MIRExprResult MIRLowerer::lower_atomic_intrinsic(FunctionCall* call, FunctionDeclaration* fd,
                                                 std::string& error) {
    const AtomicIntrinsic kind = atomic_intrinsic_of(fd);
    const uint32_t n = static_cast<uint32_t>(call->values.size());

    // An ordering / scope / op selector: the interpreter has already folded it
    // (the library passes `llvm_mem_order(order)` / `scope_to_int(...)`, both
    // comptime calls captured into the enclosing %runtime_value's refs). LLVM
    // requires these to be compile-time constants, so a runtime value is an
    // error rather than a fallback.
    auto int_arg = [&](uint32_t i, int64_t& out) -> bool {
        if (i >= n) return false;
        Value* v = call->values[i];
        if (!v) return false;
        if (v->val_kind() == ValueKind::IntN) {
            out = static_cast<int64_t>(v->as_int_num_value_unsafe()->get_num_value());
            return true;
        }
        if (comptime_value_eval_) {
            Value* e = comptime_value_eval_(v);
            if (e && e->val_kind() == ValueKind::IntN) {
                out = static_cast<int64_t>(e->as_int_num_value_unsafe()->get_num_value());
                return true;
            }
        }
        return false;
    };
    auto const_op = [&](int64_t bits) {
        const ConstantId c = module_.constants.add_int(MIR_INVALID_ID,
                                                       static_cast<uint64_t>(bits));
        return MIROperand::constant(c, MIR_INVALID_ID);
    };

    // Lower an argument to a scalar MIR operand. Pointers stay pointers; a
    // place that already holds the value is loaded so the emitter always sees
    // an SSA operand (MIR atomic ops take a value, not an address-of-a-local).
    auto scalar_arg = [&](uint32_t i, MIROperand& out) -> bool {
        if (i >= n) return false;
        MIRExprResult r = lower_expr(call->values[i], error);
        if (!r.ok()) return false;
        if (r.kind == MIRExprKind::Place) {
            if (r.type == MIR_INVALID_ID || r.type >= module_.types.size()) return false;
            out = MIROperand::value(builder_->load(static_cast<PlaceId>(r.id), r.type), r.type);
            return true;
        }
        if (r.kind == MIRExprKind::Value || r.kind == MIRExprKind::Address) {
            out = MIROperand::value(static_cast<ValueId>(r.id), r.type);
            return true;
        }
        error = "atomic intrinsic argument produced no value";
        return false;
    };
    // Lower the memory operand and resolve what it points at (the atomic width).
    auto pointer_arg = [&](uint32_t i, MIROperand& out, TypeId& pointee) -> bool {
        if (!scalar_arg(i, out)) return false;
        const TypeId pt = out.type();
        if (pt == MIR_INVALID_ID || pt >= module_.types.size()) {
            error = "atomic intrinsic expects a pointer operand";
            return false;
        }
        const MIRTypeKind pk = module_.types.get(pt).kind;
        if (pk != MIRTypeKind::Pointer && pk != MIRTypeKind::Reference) {
            error = "atomic intrinsic expects a pointer operand";
            return false;
        }
        pointee = module_.types.get(pt).element;
        if (pointee == MIR_INVALID_ID || pointee >= module_.types.size()) {
            error = "atomic intrinsic pointer has no pointee type";
            return false;
        }
        return true;
    };

    MIRArgScope _ops_scope(*this);
    std::vector<MIROperand>& ops = _ops_scope.v;
    switch (kind) {
        case AtomicIntrinsic::Fence:
        case AtomicIntrinsic::SignalFence: {
            int64_t order = 0;
            int64_t scope = 0;
            if (!int_arg(0, order)) {
                error = "atomic fence ordering must be a compile-time constant";
                return MIRExprResult::error();
            }
            if (kind == AtomicIntrinsic::Fence && !int_arg(1, scope)) {
                error = "atomic fence scope must be a compile-time constant";
                return MIRExprResult::error();
            }
            ops.push_back(const_op(order));
            ops.push_back(const_op(scope));
            ops.push_back(const_op(kind == AtomicIntrinsic::SignalFence ? 1 : 0));
            builder_->emit(MIROpcode::AtomicFence, MIR_NULL, ops.data(),
                           static_cast<uint32_t>(ops.size()));
            return MIRExprResult::void_result();
        }
        case AtomicIntrinsic::Load: {
            MIROperand ptr;
            TypeId pointee = MIR_INVALID_ID;
            int64_t order = 0;
            int64_t scope = 0;
            if (!pointer_arg(0, ptr, pointee)) return MIRExprResult::error();
            if (!int_arg(1, order) || !int_arg(2, scope)) {
                error = "atomic load ordering must be a compile-time constant";
                return MIRExprResult::error();
            }
            ops = {ptr, const_op(order), const_op(scope)};
            const ValueId v = builder_->new_value(pointee);
            builder_->emit(MIROpcode::AtomicLoad, v, ops.data(),
                           static_cast<uint32_t>(ops.size()));
            return MIRExprResult::value(v, pointee);
        }
        case AtomicIntrinsic::Store: {
            MIROperand ptr;
            TypeId pointee = MIR_INVALID_ID;
            MIROperand value;
            int64_t order = 0;
            int64_t scope = 0;
            if (!pointer_arg(0, ptr, pointee)) return MIRExprResult::error();
            if (!scalar_arg(1, value)) return MIRExprResult::error();
            if (!int_arg(2, order) || !int_arg(3, scope)) {
                error = "atomic store ordering must be a compile-time constant";
                return MIRExprResult::error();
            }
            ops = {ptr, value, const_op(order), const_op(scope)};
            builder_->emit(MIROpcode::AtomicStore, MIR_NULL, ops.data(),
                           static_cast<uint32_t>(ops.size()));
            return MIRExprResult::void_result();
        }
        case AtomicIntrinsic::CmpXchgWeak:
        case AtomicIntrinsic::CmpXchgStrong: {
            MIROperand ptr;
            MIROperand expected;
            MIROperand value;
            TypeId pointee = MIR_INVALID_ID;
            int64_t success_order = 0;
            int64_t failure_order = 0;
            int64_t scope = 0;
            if (!pointer_arg(0, ptr, pointee)) return MIRExprResult::error();
            // `expected` is a pointer to the value to compare against; on
            // failure it receives the value that was actually there.
            if (!scalar_arg(1, expected)) return MIRExprResult::error();
            if (!scalar_arg(2, value)) return MIRExprResult::error();
            if (!int_arg(3, success_order) || !int_arg(4, failure_order) ||
                !int_arg(5, scope)) {
                error = "atomic compare-exchange ordering must be a compile-time constant";
                return MIRExprResult::error();
            }
            ops = {ptr, expected, value, const_op(success_order), const_op(failure_order),
                   const_op(scope),
                   const_op(kind == AtomicIntrinsic::CmpXchgWeak ? 1 : 0)};
            const TypeId bool_t = types_.bool_type();
            const ValueId v = builder_->new_value(bool_t);
            builder_->emit(MIROpcode::AtomicCmpXchg, v, ops.data(),
                           static_cast<uint32_t>(ops.size()));
            return MIRExprResult::value(v, bool_t);
        }
        case AtomicIntrinsic::Rmw: {
            int64_t op = 0;
            MIROperand ptr;
            MIROperand value;
            TypeId pointee = MIR_INVALID_ID;
            int64_t order = 0;
            int64_t scope = 0;
            if (!int_arg(0, op)) {
                error = "atomic operation must be a compile-time constant";
                return MIRExprResult::error();
            }
            if (!pointer_arg(1, ptr, pointee)) return MIRExprResult::error();
            if (!scalar_arg(2, value)) return MIRExprResult::error();
            if (!int_arg(3, order) || !int_arg(4, scope)) {
                error = "atomic operation ordering must be a compile-time constant";
                return MIRExprResult::error();
            }
            ops = {const_op(op), ptr, value, const_op(order), const_op(scope)};
            const ValueId v = builder_->new_value(pointee);
            builder_->emit(MIROpcode::AtomicRMW, v, ops.data(),
                           static_cast<uint32_t>(ops.size()));
            return MIRExprResult::value(v, pointee);
        }
        case AtomicIntrinsic::None:
            break;
    }
    error = "unrecognized atomic intrinsic '" + fd->name_str() + "'";
    return MIRExprResult::error();
}


} // namespace mir
