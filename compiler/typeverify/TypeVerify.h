// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <unordered_set>

#include "preprocess/visitors/RecursiveVisitor.h"
#include <unordered_map>
#include <string>
#include <vector>

class CoreNodes;
class CapturingFunctionType;
class DynamicValue;
struct TargetData;

class TypeVerifier : public RecursiveVisitor<TypeVerifier> {
public:

    /**
     * implementations index allows us to verify impl declarations
     */
    ImplementationsIndex& index;

    /**
     * job-global core interfaces (Copy, Clone, Default, ...)
     */
    CoreNodes& coreNodes;

    /**
     * the allocator which allows to allocate memory for all instantiations
     */
    ASTAllocator& allocator;

    /**
     * the diagnoser to report errors
     */
    ASTDiagnoser& diagnoser;

    /** Target facts used by the ABI/FFI audits. */
    const TargetData& target_data;

    /**
     * is used to verify return statement values
     */
    FunctionTypeBody* current_func_type = nullptr;

    /** The lambda whose body is currently being checked, if any. */
    LambdaFunction* current_lambda = nullptr;

    /**
     * using this we check, if non-retained generics are being instantiated in public generic declarations
     */
    bool is_generic_public_context = false;

    /**
     * using this we check, if a public comptime function is calling a non-retained function
     */
    bool is_public_comptime_context = false;

    /**
     * is lifetime check enabled
     */

    /**
     * Lifetime parameters in scope while checking a declaration. `'static` and
     * `'self` are always accepted; other names must be declared.
     */
    std::vector<chem::string_view> lifetime_scope;

    /**
     * is inside an unsafe block
     */
    bool is_unsafe = false;

    /**
     * Mutable globals already reported by SAFE-GLOBAL-003. A `&mut` to a global
     * is warned about once, at its first site: the fix belongs at the global's
     * declaration (lock it), not at each of its accessors.
     */
    std::unordered_set<ASTNode*> reported_mutable_globals;

    /**
     * Warn (once per global) when a mutable reference to a mutable top-level
     * global escapes, unless its type is a shareable `Sync` handle (a mutex).
     * See the definition for why this is a warning. `at` is the reference's
     * location.
     */
    void check_mutable_global_ref(Value* ref_target, SourceLocation at, bool is_mutable);

    /**
     * Set while visiting the arguments of a join-before-return scoped API.
     * Its closure may borrow caller storage because the worker is joined before
     * the call returns; the API implementation is audited to never store it.
     */
    bool allow_scoped_capture = false;

    /** Visiting the erased function type inside a capturing callback. */
    bool inside_capturing_function_type = false;

    /**
     * Locals initialized with a function value that borrows function-local
     * storage by reference. These cannot escape through a return until the
     * typed capture representation lands (M6.5).
     */
    std::unordered_set<VarInitStatement*> capture_escape_locals;

    /**
     * Locals that may currently hold a callback whose real capture
     * environment contains a `FutureHandle`, including through an erased
     * `std::function` type. Updated on initializers/assignments so a later
     * `SAFE-LIFE-005` argument check can follow the taint.
     */
    std::unordered_set<VarInitStatement*> future_capture_locals;

    /**
     * Cache for the syntactic custom-future-consumer check. A safe function
     * whose body only forwards a future-containing parameter to a known
     * consumer (or another checked consumer) may be called safely; anything
     * that could retain the future must stay rejected.
     */
    std::unordered_map<FunctionDeclaration*, bool> future_consumer_cache;
    std::unordered_set<FunctionDeclaration*> future_consumer_checking;

    /**
     * when set, IndexOperator destructible check is skipped
     * used when IndexOperator is on LHS of assignment or wrapped in AddrOfValue/ReferenceOfValue
     */
    bool disable_index_destructible_check = false;

    /**
     * when set, the type checker knows we are in interpretation/comptime mode
     * and can skip argument verification for comptime functions
     * this flag is toggled by contracts on functions like intrinsics::is_interpretation(),
     * intrinsics::is_comptime(), or intrinsics::is_runtime() (with inverted enable_value)
     */
    bool is_interpretation_mode = false;

    /**
     * constructor
     * the allocator must be an ast allocator
     */
    TypeVerifier(
        ImplementationsIndex& index,
        CoreNodes& coreNodes,
        ASTAllocator& allocator,
        ASTDiagnoser& diagnoser,
        const TargetData& target_data
    ) : index(index), coreNodes(coreNodes), allocator(allocator), diagnoser(diagnoser),
        target_data(target_data) {

    }

    // -------- Module-scope initialization check --------

    VarInitStatement* da_root_module_var(Value* v);
    bool da_type_has_destructor(VarInitStatement* v);
    void da_report_uninit(VarInitStatement* v, const char* action, SourceLocation loc);

    // ------------- Decls ------------

    void VisitStructDecl(StructDefinition* def);

    // Reject moving a destructor-bearing element out of an array by index: the
    // array still runs the element destructor, so the moved copy would be freed
    // twice. Copy elements and field reads remain allowed.
    void check_index_move(Value* value);

    void VisitUnionDecl(UnionDef* def);

    void VisitVariantDecl(VariantDefinition* def);

    void VisitInterfaceDecl(InterfaceDefinition* interface);

    // ------------ Statements -------------

    void VisitVarInitStmt(VarInitStatement *init);

    void VisitAssignmentStmt(AssignStatement *assign);

    void VisitImplDecl(ImplDefinition* def);

    void VisitIfStmt(IfStatement *stmt);

    void VisitReturnStmt(ReturnStatement *stmt);

    void VisitFunctionDecl(FunctionDeclaration *decl);
    void VisitFunctionType(FunctionType* type);
    void VisitCapturingFunctionType(CapturingFunctionType* type);
    void VisitReferenceType(ReferenceType* type);

    void VisitDeleteStmt(DestructStmt* stmt);

    void VisitWhileLoopStmt(WhileLoop* loop);

    void VisitDoWhileLoopStmt(DoWhileLoop* loop);

    void VisitForLoopStmt(ForLoop* loop);

    void VisitSwitchStmt(SwitchStatement* stmt);

    void VisitScope(Scope* scope);

    void VisitBlockScope(BlockScope* scope);

    // Types

    void VisitLinkedType(LinkedType* type);

    // Values

    void VisitStructValue(StructValue *val);

    void VisitArrayValue(ArrayValue *val);

    void VisitFunctionCall(FunctionCall *call);

    void VisitUnsafeBlock(UnsafeBlock* block);

    void VisitVariableIdentifier(VariableIdentifier* id);

    void VisitAddrOfValue(AddrOfValue* value);

    void VisitReferenceOfValue(ReferenceOfValue* value);

    void VisitUnsafeValue(UnsafeValue* value);
    void VisitZeroedValue(ZeroedValue* value);
    void VisitDynamicValue(DynamicValue* value);

    void VisitAwaitExpression(AwaitExpression* value);

    void VisitLambdaFunction(LambdaFunction *func);

    void VisitPlacementNewValue(PlacementNewValue *value);

    void VisitIncDecValue(IncDecValue* value);

    void VisitIndexOperator(IndexOperator* value);

    void VisitDereferenceValue(DereferenceValue* value);

    void VisitPatternMatchExpr(PatternMatchExpr* value);

    /**
     * an expression statement: rejects a discarded `std::Result` in client code
     * (lang/docs/web-stack-plan.md §3.15d)
     */
    void VisitValueWrapper(ValueWrapperNode* node);

    void VisitAccessChainNode(AccessChainNode* node);

    /** Reports `WEB-CLIENT-001` when a discarded value is a `std::Result`. */
    void report_discarded_result(Value* value);


    // -------- Generic Declarations ------------
    // -------- Only Template is visited --------

    void VisitGenericFuncDecl(GenericFuncDecl* node);

    void VisitGenericTypeDecl(GenericTypeDecl* node);

    void VisitGenericStructDecl(GenericStructDecl* node);

    void VisitGenericUnionDecl(GenericUnionDecl* node);

    void VisitGenericInterfaceDecl(GenericInterfaceDecl* node);

    void VisitGenericVariantDecl(GenericVariantDecl* node);

    void VisitGenericImplDecl(GenericImplDecl* node);


};

/**
 * True when `type` is the `std::scoped_send_function<T>` capture witness
 * (the join-before-return scoped callback marker). Exposed for the post-type
 * check AST pass that validates scoped capture aliasing.
 */
bool is_scoped_send_capture_type(BaseType* type);

/**
 * True when `callee` is one of the compiler-recognized scoped capture entry
 * points / sinks whose callbacks are allowed to borrow caller storage.
 */
bool is_scoped_capture_api_call(FunctionDeclaration* callee);
