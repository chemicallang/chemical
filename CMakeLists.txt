# CMakeList.txt : CMake project for chemical, include path and define
# project specific logic here.
#
cmake_minimum_required(VERSION 3.15)
message("CMake version: ${CMAKE_VERSION}")
project("chemical" VERSION 0.6.11)

if(MSVC)
    # Ensure static linking for MSVC runtime
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    # Enable modern preprocessor for LLVM compatibility
    add_compile_options(/Zc:preprocessor)
elseif(WIN32 AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    # Force libc++ to match prebuilt LLVM ABI on Windows
    add_compile_options("-stdlib=libc++")
    add_link_options("-stdlib=libc++")
endif()

# Clang headers require this for static linking on Windows
add_definitions(-DCLANG_BUILD_STATIC)

# Set C++ standard 20
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# use default out/host
if (NOT DEFINED CMAKE_PREFIX_PATH)
    set(CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/out/host")
endif ()

# Ensure cross-compiling toolchains can find libraries in our prefix path
# (toolchain files restrict find_library/find_path to CMAKE_FIND_ROOT_PATH)
list(APPEND CMAKE_FIND_ROOT_PATH "${CMAKE_PREFIX_PATH}")

# Whether to use llvm config
if (WIN32 AND NOT MSVC)
    # The mingw build should NOT use llvm-config
    set(ZIG_USE_LLVM_CONFIG OFF)
else()
    set(ZIG_USE_LLVM_CONFIG ON)
endif()


set(CMAKE_USER_MAKE_RULES_OVERRIDE ${CMAKE_CURRENT_SOURCE_DIR}/cmake/c_flag_overrides.cmake)
set(CMAKE_USER_MAKE_RULES_OVERRIDE_CXX ${CMAKE_CURRENT_SOURCE_DIR}/cmake/cxx_flag_overrides.cmake)
set(CMAKE_MODULE_PATH ${CMAKE_SOURCE_DIR}/cmake ${CMAKE_MODULE_PATH})

set(ZIG_STATIC off CACHE BOOL "Attempt to build a static zig executable (not compatible with glibc)")
set(ZIG_SHARED_LLVM off CACHE BOOL "Prefer linking against shared LLVM libraries")
set(ZIG_STATIC_LLVM ${ZIG_STATIC} CACHE BOOL "Prefer linking against static LLVM libraries")

if (ZIG_SHARED_LLVM AND ZIG_STATIC_LLVM)
    message(SEND_ERROR "-DZIG_SHARED_LLVM and -DZIG_STATIC_LLVM cannot both be enabled simultaneously")
endif()

option(BUILD_COMPILER "Build full Compiler (requires LLVM/Clang/LLD). Turn OFF to avoid building LLVM-linked Compiler." ON)
option(VERBOSE "Enable verbose output (for debugging)" OFF)
option(ENABLE_ASAN "Enable AddressSanitizer for Debug builds to catch bugs" OFF)
option(ENABLE_TSAN "Enable ThreadSanitizer for Debug builds to catch data races" OFF)
option(ENABLE_UBSAN "Enable UndefinedBehaviorSanitizer for Debug builds to catch UB" OFF)
option(DISABLE_RTTI_EXCEPTIONS "Disable RTTI and exceptions for our own targets where safe" ON)
option(CHEMICAL_MUSL "The compiler is built for/run on musl libc. Used to select musl-specific behaviour (e.g. pthread type sizes)." OFF)
option(MIR_OPS_COUNTERS "Instrument MIR lowering with operation/phase counters (profiling builds only; zero cost when OFF). Print with MIR_OPS=1." OFF)
option(CHEM_DEBUG_FAULT_REPORT "Report compiler faults with a symbolized stack (Windows only; extra output for crash debugging, zero cost when OFF). See utils/FaultReporter.h." OFF)
option(CHEM_DEBUG_AST_POISON "Make released AST arena blocks unreadable so an AST use-after-free faults deterministically (Windows only; slower, zero cost when OFF). See ast/base/BatchAllocator.h." OFF)

# Compile-time musl flag. When a target triple is given to the compiler at
# runtime it takes precedence (see prepare_target_data / init_target_data).
if (CHEMICAL_MUSL)
    add_compile_definitions(CHEMICAL_MUSL)
endif()

# MIR lowering counters (see compiler/mir/MIRHotOps.h). Off by default; when on
# it is a profiling build, so define the macro for every target in this dir.
if (MIR_OPS_COUNTERS)
    add_compile_definitions(MIR_OPS_COUNTERS)
endif()

# Compiler-crash diagnostics (see utils/FaultReporter.h, ast/base/BatchAllocator.h).
# Both are debug-only aids: when enabled the build is slower/bigger and reports
# more, when disabled they compile away entirely. Enable them when chasing a
# crash, then reconfigure with OFF before committing.
if (CHEM_DEBUG_FAULT_REPORT)
    add_compile_definitions(CHEM_DEBUG_FAULT_REPORT)
endif()
if (CHEM_DEBUG_AST_POISON)
    add_compile_definitions(CHEM_DEBUG_AST_POISON)
endif()

# Debug builds error messages that are more helpful
# set(CMAKE_BUILD_TYPE "Debug")
if (CMAKE_BUILD_TYPE MATCHES Debug)
    message(STATUS "Debug build enabled, Chemical will use project dir '${CMAKE_SOURCE_DIR}' for libraries inside 'lang/libs'")
    add_definitions(-DDEBUG)
    add_compile_definitions(PROJECT_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
    # Treat missing return as an error
    if (CMAKE_CXX_COMPILER_ID MATCHES "Clang|AppleClang|GNU")
        add_compile_options(-Wall -Wextra -Werror=return-type)
    elseif (MSVC)
        add_compile_options(/W4 /we4715)
    endif()
endif ()

# Both Debug and RelWithDebInfo builds print the file order seed so a crash
# in CI (which uses RelWithDebInfo) can be reproduced locally with the exact
# same seed. Pure Release stays clean — it's for users, no debug checks.
if (CMAKE_BUILD_TYPE MATCHES "Debug|RelWithDebInfo")
    add_definitions(-DPRINT_FILE_ORDER_SEED)
endif ()

# Treat mismatched struct/class tags as errors (causes runtime/linking issues)
if (CMAKE_CXX_COMPILER_ID MATCHES "Clang|AppleClang|GNU")
    add_compile_options(-Werror=mismatched-tags)
elseif (MSVC)
    add_compile_options(/we4099)
endif()

# Verbose builds (should) produce logs as well
if (VERBOSE)
    add_definitions(-DVERBOSE) # Define VERBOSE macro
endif ()

# For printing the version in the compiler
configure_file(
        "${PROJECT_SOURCE_DIR}/utils/Version.h.in"
        "${PROJECT_BINARY_DIR}/include/utils/Version.h"
        @ONLY
)

# Enable verbose output
#set(CMAKE_VERBOSE_MAKEFILE ON)

# include some compiler options for better support
include(cmake/CompilerOptions.cmake)

# find these packages
if(BUILD_COMPILER)

    # Allow overriding LLVM version (default is 22)
    set(LLVM_VERSION "22" CACHE STRING "LLVM version to use")

    # Find llvm,clang,lld packages
    find_package(llvm ${LLVM_VERSION})
    find_package(clang ${LLVM_VERSION})
    find_package(lld ${LLVM_VERSION})

    # Check if CLANG_LIBRARIES contains NOTFOUND
    if (CLANG_LIBRARIES AND CLANG_LIBRARIES MATCHES "CLANG_LIBRARIES-NOTFOUND")
        # Remove NOTFOUND from CLANG_LIBRARIES
        string(REPLACE "CLANG_LIBRARIES-NOTFOUND;" "" CLANG_LIBRARIES "${CLANG_LIBRARIES}")
    endif ()

    # Indicate which libraries are present in these vars
    message(STATUS "LLvm Include Dirs ${LLVM_INCLUDE_DIRS}")
    message(STATUS "LLVM Libs Dirs ${LLVM_LIBDIRS}")
    message(STATUS "LLvm Libs ${LLVM_LIBRARIES}")
    message(STATUS "Clang Libs ${CLANG_LIBRARIES}")
    message(STATUS "LLD Libs ${LLD_LIBRARIES}")
    message(STATUS "LLVM built with RTTI=${LLVM_ENABLE_RTTI} EH=${LLVM_ENABLE_EH}")

    # find the libraries that correspond to llvm
    # llvm_map_components_to_libnames(LLVM_EXTRA_LIBS Option)

endif()

# Base libtcc directory
set(LIBTCC_DIR ${CMAKE_CURRENT_SOURCE_DIR}/lib/tcc)
# Headers for Tiny CC Lib
include_directories(${CMAKE_CURRENT_SOURCE_DIR}/lib/libtcc/include)
# OS-specific dynamic library
if (WIN32)
    set(LIBTCC_LIB ${LIBTCC_DIR}/libtcc.lib)
elseif (APPLE)
    set(LIBTCC_LIB ${LIBTCC_DIR}/libtcc.dylib)
elseif (UNIX)
    set(LIBTCC_LIB ${LIBTCC_DIR}/libtcc.so)
else()
    message(FATAL_ERROR "Unsupported Operating System for libtcc")
endif()
message(STATUS "Using libtcc from: ${LIBTCC_LIB}")

# Add your common source files (excluding the main files)
set(COMMON_SOURCES
        parser/Parser.cpp
        parser/Parser.h
        stream/SourceProvider.h
        parser/statements/LexAssignment.cpp
        parser/statements/VarInitialization.cpp
        parser/statements/VarInitialization.cpp
        parser/statements/LexStatement.cpp
        parser/statements/OptionStmt.cpp
        parser/statements/IndexWithStmt.cpp
        parser/statements/CapsStmt.cpp
        parser/statements/LexType.cpp
        stream/StreamPosition.h
        parser/utils/LexValue.cpp
        utils/JsonUtils.cpp
        utils/JsonUtils.h
        utils/FileUtils.h
        utils/FileUtils.cpp
        utils/StackSpace.h
        utils/StackSpace.cpp
        parser/utils/Helpers.cpp
        parser/statements/AccessChain.cpp
        parser/structures/ForBlock.cpp
        parser/structures/WhileBlock.cpp
        parser/structures/IfBlock.cpp
        parser/structures/Function.cpp
        parser/utils/Expression.cpp
        parser/structures/Block.cpp
        parser/statements/Import.cpp
        parser/structures/Enum.cpp
        parser/structures/Struct.cpp
        parser/structures/Interface.cpp
        parser/structures/DoWhile.cpp
        ast/base/Value.h
        ast/utils/Operation.h
        ast/values/StringValue.h
        ast/values/Expression.h
        ast/values/FloatValue.h
        ast/values/DoubleValue.h
        ast/base/ASTNode.h
        ast/statements/VarInit.h
        ast/statements/Assignment.h
        ast/structures/StructDefinition.h
        ast/structures/InterfaceDefinition.h
        ast/structures/ForLoop.h
        ast/structures/WhileLoop.h
        ast/structures/EnumDeclaration.h
        ast/structures/DoWhileLoop.h
        ast/structures/FunctionDeclaration.h
        ast/statements/Import.h
        ast/structures/If.h
        ast/statements/Return.h
        ast/statements/Break.h
        ast/statements/Continue.h
        utils/Utils.cpp
        ast/structures/Scope.h
        ast/values/AccessChain.h
        ast/values/FunctionCall.h
        ast/values/IndexOperator.h
        ast/values/NotValue.h
        ast/values/BitwiseNot.h
        ast/values/BoolValue.h
        ast/values/ArrayValue.h
        ast/values/VariableIdentifier.h
        ast/values/Negative.h
        ast/base/InterpretScope.h
        ast/base/GlobalInterpretScope.h
        ast/base/InterpretScope.cpp
        ast/base/GlobalInterpretScope.cpp
        ast/utils/Operation.cpp
        ast/base/LoopASTNode.h
        ast/structures/ImplDefinition.h
        parser/structures/ImplDef.cpp
        parser/statements/AnnotationMacro.cpp
        ast/base/BaseType.h
        compiler/SymbolResolver.h
        compiler/symres/SymbolResolver.cpp
        compiler/ASTPointer.h
        ast/types/IntNType.h
        ast/types/FloatType.h
        ast/types/StringType.h
        ast/types/DoubleType.h
        ast/types/BoolType.h
        ast/types/ArrayType.h
        ast/types/VoidType.h
        ast/types/AnyType.h
        utils/CmdUtils.h
        core/diag/Diagnostic.h
        parser/values/StructValue.cpp
        ast/values/StructValue.h
        ast/types/LinkedType.h
        ast/structures/FunctionDecl.cpp
        ast/utils/GlobalFunctions.cpp
        core/diag/Diagnostic.cpp
        ast/structures/Scope.cpp
        ast/types/PointerType.h
        ast/types/GenericType.h
        ast/base/Value.cpp
        ast/statements/VarInit.cpp
        ast/structures/StructDefinition.cpp
        ast/values/IntNumValue.cpp
        ast/structures/If.cpp
        ast/structures/WhileLoop.cpp
        ast/structures/DoWhileLoop.cpp
        ast/structures/ForLoop.cpp
        ast/values/ArrayValue.cpp
        ast/values/StructValue.cpp
        ast/statements/Assignment.cpp
        ast/values/CharValue.cpp
        ast/values/StringValue.cpp
        ast/values/NotValue.cpp
        ast/values/BitwiseNot.cpp
        ast/values/Negative.cpp
        ast/values/FunctionCall.cpp
        ast/values/BoolValue.cpp
        ast/values/DoubleValue.cpp
        ast/values/FloatValue.cpp
        ast/types/DoubleType.cpp
        ast/types/FloatType.cpp
        ast/types/IntNType.cpp
        ast/types/PointerType.cpp
        ast/types/StringType.cpp
        ast/types/VoidType.cpp
        ast/values/VariableIdentifier.cpp
        ast/values/IndexOperator.cpp
        ast/values/AccessChain.cpp
        ast/types/LinkedType.cpp
        ast/types/GenericType.cpp
        ast/values/Expression.cpp
        parser/statements/Typealias.cpp
        ast/statements/Typealias.cpp
        ast/statements/Typealias.h
        ast/statements/Continue.cpp
        ast/statements/Return.cpp
        ast/statements/SwitchStatement.cpp
        ast/statements/SwitchStatement.h
        ast/structures/TryCatch.cpp
        ast/structures/TryCatch.h
        parser/structures/TryCatch.cpp
        parser/structures/Switch.cpp
        ast/statements/Import.cpp
        compiler/SelfInvocation.h
        compiler/SelfInvocation.cpp
        ast/values/CastedValue.cpp
        ast/values/CastedValue.h
        ast/values/LambdaFunction.h
        ast/values/LambdaFunction.cpp
        parser/values/LambdaValue.cpp
        core/diag/Position.h
        core/diag/Diagnoser.h
        ast/base/BaseTypeKind.h
        ast/base/BaseTypeKind.h
        ast/base/BaseType.cpp
        utils/ValueAndOperatorStack.h
        ast/base/AccessSpecifier.h
        ast/values/AddrOfValue.h
        ast/values/ReferenceOfValue.h
        ast/values/AddrOfValue.cpp
        ast/values/DerferenceValue.cpp
        ast/structures/InterfaceDefinition.cpp
        ast/structures/StructMember.h
        ast/structures/FunctionParam.h
        ast/structures/MembersContainer.h
        ast/structures/MembersContainer.cpp
        ast/structures/ImplDefinition.cpp
        ast/values/NullValue.h
        ast/values/NullValue.cpp
        ast/values/IntNumValue.h
        ast/types/StructType.h
        ast/types/StructType.cpp
        ast/structures/EnumDecl.cpp
        ast/structures/EnumMember.h
        ast/structures/CapturedVariable.h
        utils/StringHelpers.h
        utils/StringHelpers.cpp
        ast/statements/Break.cpp
        core/diag/DiagSeverity.h
        utils/Benchmark.h
        utils/Benchmark.cpp
        compiler/ASTDiagnoser.h
        compiler/ASTDiagnoser.cpp
        compiler/safety/SafetyReport.h
        compiler/safety/SafetyReport.cpp
        compiler/safety/ScopedCaptureCheck.h
        compiler/safety/ScopedCaptureCheck.cpp
        server/model/LexResult.h
        preprocess/ImportPathHandler.h
        preprocess/ImportPathHandler.cpp
        core/diag/Location.h
        core/diag/Range.h
        server/analyzers/Documentation.h
        preprocess/2c/TranslationContext.h
        preprocess/2c/TranslationContext.cpp
        preprocess/RepresentationVisitor.cpp
        preprocess/utils/RepresentationUtils.h
        preprocess/utils/RepresentationUtils.cpp
        compiler/ASTProcessorOptions.h
        compiler/ASTProcessor.h
        compiler/ASTDiag.h
        compiler/ASTProcessor.cpp
        utils/PathUtils.h
        compiler/cbi/bindings/CBI.h
        compiler/cbi/bindings/CBI.cpp
        parser/CompilerBinder.cpp
        ast/utils/ASTUtils.h
        ast/utils/ASTUtils.cpp
        integration/libtcc/LibTccInteg.h
        integration/libtcc/LibTcc.cpp
        utils/Version.h
        ast/base/Annotation.h
        ast/base/Annotation.cpp
        ast/base/AnnotableNode.h
        ast/base/AnnotationKind.h
        ast/types/FunctionType.h
        ast/types/FunctionType.cpp
        ast/base/AnnotationParent.h
        ast/base/ExtendableMembersContainerNode.h
        compiler/OutputMode.h
        ast/statements/ThrowStatement.h
        ast/statements/ThrowStatement.cpp
        ast/structures/Namespace.h
        ast/structures/Namespace.cpp
        parser/structures/Namespace.cpp
        ast/base/ASTNode.cpp
        ast/values/SizeOfValue.h
        ast/values/SizeOfValue.cpp
        ast/values/OffsetOfValue.h
        ast/values/OffsetOfValue.cpp
        std/chem_string.h
        ast/structures/UnionDef.h
        ast/structures/UnionDef.cpp
        parser/structures/Union.cpp
        ast/types/UnionType.h
        ast/types/UnionType.cpp
        ast/structures/VariablesContainer.h
        ast/structures/BaseDefMember.h
        ast/structures/UnnamedUnion.h
        ast/types/LinkedValueType.h
        ast/types/LiteralType.h
        ast/types/Types.cpp
        ast/types/ArrayType.cpp
        ast/base/ASTAny.h
        ast/base/ASTAny.cpp
        ast/statements/UsingStmt.h
        ast/statements/Using.cpp
        ast/statements/DestructStmt.h
        ast/values/RetStructParamValue.h
        ast/values/RetStructParamValue.cpp
        compiler/lab/LabBuildContext.h
        compiler/lab/LabModule.h
        compiler/lab/LabBuildContext.cpp
        compiler/lab/LabModuleType.h
        compiler/lab/LabBuildCompiler.cpp
        compiler/lab/LabJob.h
        compiler/InvokeUtils.h
        compiler/lab/LabJobType.h
        std/chem_string.cpp

        ast/structures/GenericTypeParameter.h
        ast/utils/GenericUtils.h
        compiler/lab/LabBuildCompilerOptions.h
        compiler/cache/ContentHash.h
        compiler/cache/ContentHash.cpp
        compiler/cache/CanonicalSource.h
        compiler/cache/CanonicalSource.cpp
        compiler/cache/CacheEntry.h
        compiler/cache/CacheEntry.cpp
        compiler/cache/CacheKey.h
        compiler/cache/CacheKey.cpp
        compiler/cache/FileHashCache.h
        compiler/cache/FileHashCache.cpp
        compiler/cache/DiagnosticBuffer.h
        compiler/cache/DiagnosticBuffer.cpp
        compiler/cache/IncrementalCache.h
        compiler/cache/IncrementalCache.cpp
        compiler/cache/ModuleInterface.h
        compiler/cache/ModuleInterface.cpp
        compiler/lab/Utils.h
        stream/InputSource.h
        stream/FileInputSource.h
        stream/InputSource.cpp
        ast/structures/InheritedType.h
        ast/types/DynamicType.h
        ast/types/DynamicType.cpp
        ast/structures/VariantDefinition.h
        ast/structures/VariantDefinition.cpp
        ast/structures/VariantMemberParam.h
        parser/structures/Variant.cpp
        ast/base/ASTNodeKind.h
        ast/values/VariantCase.h
        ast/values/VariantCaseVariable.h
        ast/values/IsValue.cpp
        ast/values/ValueNode.h
        ast/values/ValueNode.cpp
        ast/base/ValueKind.h
        ast/structures/LoopBlock.h
        utils/Environment.h
        ast/base/ASTAnyKind.h
        ast/base/ASTUnit.h
        server/model/ASTResult.h
        ast/values/StructMemberInitializer.h
        ast/types/ReferenceType.h
        compiler/lab/BackendContext.h
        preprocess/2c/2cBackendContext.h
        compiler/backend/LLVMBackendContext.h
        ast/structures/UnsafeBlock.h
        ast/structures/UnsafeBlock.cpp
        ast/base/ASTAllocator.h
        ast/base/ASTAllocator.cpp
        compiler/cbi/bindings/BuildContextCBI.h
        compiler/cbi/bindings/BuildContextCBI.cpp
        compiler/cbi/bindings/CBIUtils.h
        compiler/cbi/bindings/SourceProviderCBI.cpp
        compiler/cbi/bindings/SourceProviderCBI.h
        compiler/cbi/bindings/PtrVecCBI.h
        compiler/cbi/bindings/PtrVecCBI.cpp
        compiler/cbi/bindings/ASTBuilderCBI.h
        compiler/cbi/bindings/ASTBuilderCBI.cpp
        compiler/cbi/bindings/ASTCBI.h
        compiler/cbi/bindings/LabCBIAddons.h
        compiler/cbi/bindings/LabCBIAddons.cpp
        ast/statements/ProvideStmt.h
        ast/statements/ProvideStmt.cpp
        ast/types/Float128Type.h
        ast/base/TypeBuilder.h
        compiler/lab/TargetData.h
        ast/types/LongDoubleType.h
        ast/types/ComplexType.h
        ast/structures/ComptimeBlock.h
        ast/structures/ComptimeBlock.cpp
        utils/inline_attr.h
        core/source/LocationManager.h
        core/source/LocationManager.cpp
        core/source/SourceLocation.h
        ast/base/BatchAllocator.h
        parser/utils/parse_num.h
        lexer/Lexer.h
        lexer/Lexer.cpp
        lexer/TokenType.h
        lexer/Token.h
        lexer/LexUnit.h
        std/chem_span.h
        std/chem_string_view.h
        std/small_vector.h
        std/unordered_map.h
        ast/values/AlignOfValue.h
        compiler/cbi/bindings/BatchAllocatorCBI.h
        compiler/cbi/bindings/BatchAllocatorCBI.cpp
        compiler/cbi/bindings/LexerCBI.h
        compiler/cbi/bindings/LexerCBI.cpp
        ast/values/NewTypedValue.h
        ast/values/NewValue.h
        ast/values/PlacementNewValue.h
        compiler/cbi/bindings/ParserCBI.cpp
        ast/statements/ValueWrapperNode.h
        compiler/cbi/bindings/SymbolResolverCBI.h
        compiler/cbi/bindings/SymbolResolverCBI.cpp
        ast/values/IncDecValue.h
        ast/values/ComptimeValue.h
        ast/values/UnsafeValue.h
        ast/values/AwaitExpression.h
        ast/values/GenericInstIdentifier.h
        ast/values/GenericInstIdentifier.cpp
        compiler/async/AsyncLoweringPlan.h
        compiler/async/AsyncCTypes.h
        compiler/async/AsyncCTypes.cpp
        compiler/async/AwaitNormalizePass.h
        compiler/async/AwaitNormalizePass.cpp
        ast/types/ExpressionType.h
        ast/values/PointerValue.h
        ast/values/PointerValue.cpp
        ast/values/BlockValue.h
        ast/values/BlockValue.cpp
        preprocess/visitors/NonRecursiveVisitor.h
        ast/base/ast_fwd.h
        ast/base/IntNTypeKind.h
        ast/structures/GenericFuncDecl.h
        ast/structures/BaseGenericDecl.h
        compiler/generics/GenericInstantiator.h
        preprocess/visitors/RecursiveVisitor.h
        compiler/generics/GenericInstantiator.cpp
        ast/structures/GenericFuncDecl.cpp
        compiler/generics/GenInstantiatorAPI.h
        ast/statements/AliasStmt.h
        ast/statements/AliasStmt.cpp
        ast/values/TypeInsideValue.h
        compiler/symres/SymbolTable.h
        ast/structures/GenericStructDecl.h
        ast/structures/GenericStructDecl.cpp
        ast/structures/GenericMembersDecl.h
        compiler/symres/SymbolRange.h
        ast/structures/GenericVariantDecl.h
        ast/structures/GenericUnionDecl.h
        ast/structures/GenericInterfaceDecl.h
        ast/structures/GenericVariantDecl.cpp
        ast/structures/GenericInterfaceDecl.cpp
        ast/structures/GenericUnionDecl.cpp
        ast/structures/GenericTypeDecl.h
        ast/structures/GenericTypeDecl.cpp
        ast/structures/GenericImplDecl.h
        ast/structures/GenericImplDecl.cpp
        ast/structures/MembersIterators.h
        ast/base/DebugCast.h
        compiler/symres/SymbolResolver.h
        compiler/mangler/NameMangler.h
        compiler/mangler/NameMangler.cpp
        compiler/mangler/NameMangler.cpp
        ast/structures/FileScope.h
        ast/structures/ModuleScope.h
        compiler/lab/ModuleStorage.h
        compiler/processor/ASTFileMetaData.h
        compiler/processor/ModuleDependencyRecord.h
        compiler/symres/SymResScopeKind.h
        compiler/processor/ASTFileResult.h
        server/model/ASTResult.h
        server/model/LexResult.h
        compiler/cbi/model/Model.h
        compiler/cbi/model/CBIData.h
        compiler/cbi/model/CompilerBinder.h
        compiler/processor/ModuleFileData.h
        compiler/symres/NodeSymbolDeclarer.h
        compiler/lab/timestamp/Timestamp.h
        compiler/lab/timestamp/Timestamp.cpp
        ast/base/TypeLoc.h
        ast/base/TypeBuilder.cpp
        ast/types/NullPtrType.h
        compiler/cbi/model/CBIFunctionType.h
        compiler/cbi/model/CBIFunctionIndex.h
        compiler/lab/mod_conv/ModToLabConverter.h
        compiler/lab/mod_conv/ModToLabConverter.cpp
        compiler/ModuleOptionRegistry.h
        compiler/ModuleOptionRegistry.cpp
        compiler/lab/LabModuleOptions.h
        compiler/lab/LabGetMethodInjection.h
        preprocess/StringViewHashEqual.h
        core/main/CompilerMain.h
        core/main/CompilerMain.cpp
        utils/CmdUtils2.h
        utils/CmdUtils.cpp
        compiler/typeverify/TypeVerify.h
        compiler/typeverify/TypeVerifyAPI.h
        compiler/typeverify/TypeVerify.cpp
        compiler/typeverify/CapabilityCheck.h
        compiler/typeverify/CapabilityCheck.cpp
        compiler/generics/InstantiationsContainer.h
        ast/values/PatternMatchExpr.h
        ast/values/PatternMatchExpr.cpp
        ast/types/CapturingFunctionType.h
        ast/values/ExtractionValue.h
        ast/values/ExtractionValue.cpp
        server/cbi/hooks.h
        ast/values/EmbeddedValue.h
        ast/values/EmbeddedValue.cpp
        ast/statements/EmbeddedNode.h
        compiler/cbi/bindings/ASTDiagnoserCBI.h
        compiler/cbi/bindings/ASTDiagnoserCBI.cpp
        compiler/symres/DeclareTopLevel.cpp
        compiler/symres/DeclareTopLevel.h
        compiler/symres/LinkSignature.h
        compiler/symres/LinkSignature.cpp
        compiler/symres/LinkSignatureAPI.h
        compiler/symres/GenericInstantiationPass.h
        compiler/symres/GenericInstantiationPass.cpp
        compiler/symres/SymResLinkBody.h
        compiler/symres/SymResLinkBody.cpp
        compiler/symres/SymResLinkBodyAPI.h
        compiler/cbi/model/ASTBuilder.h
        ast/statements/UnresolvedDecl.h
        ast/statements/AccessChainNode.h
        ast/statements/IncDecNode.h
        ast/statements/PatternMatchExprNode.h
        ast/statements/PlacementNewNode.h
        ast/values/InValue.h
        compiler/frontend/AnnotationController.h
        compiler/frontend/AnnotationController.cpp
        lang/libs/cstd/posix/io/spawn.ch
        ast/values/IfValue.h
        ast/values/SwitchValue.h
        ast/values/LoopValue.h
        ast/values/LoopValue.h
        integration/libtcc/TCCMode.h
        preprocess/2c/BufferedWriter.h
        ast/utils/IffyConditional.h
        ast/values/ExpressiveString.h
        ast/types/ExpressiveStringType.h
        ast/base/ChildResolution.h
        compiler/symres/ChildResolver.h
        std/chem_string_view_fast.h
        ast/values/DynamicValue.h
        ast/values/ZeroedValue.h
        ast/types/IfType.h
        ast/types/IfType.cpp
        ast/values/MultipleValue.h
        ast/values/RawLiteral.h
        compiler/lab/backend/atomics.h
        ast/types/MaybeRuntimeType.h
        std/except.h
        std/except.cpp
        compiler/lab/LabJob.cpp
        compiler/lab/TargetConditionAPI.h
        compiler/cbi/bindings/AnnotationControllerCBI.h
        compiler/cbi/bindings/AnnotationController.cpp
        ast/statements/Export.h
        parser/statements/Export.cpp
        ast/statements/ChildrenMapNode.h
        compiler/lab/import_model/ImportSymbol.h
        compiler/lab/import_model/RemoteImport.h
        compiler/lab/import_model/DependencySymbolInfo.h
        compiler/lab/import_model/ModuleDependency.h
        compiler/lab/PackageKind.h
        compiler/lab/transformer/TransformerContext.h
        compiler/cbi/bindings/TransformerContextCBI.cpp
        ast/structures/BlockScope.h
        ast/utils/TargetAPI.h
        compiler/symres/TopLevelIfStmtConditionChecker.h
        ast/structures/ForInLoop.h
        compiler/symres/CoreNodes.h
        compiler/symres/ImplementationsIndex.h
        compiler/symres/ImplementationsIndex.cpp
        ast/values/ReferenceOfValue.cpp
        compiler/lab/LabJobAttributes.h
        compiler/symres/GenericInstantiatorPassAPI.h
        # ── MIR (mid-level IR) ────────────────────────────────────────────
        compiler/mir/MIRArena.cpp
        compiler/mir/MIRInstruction.cpp
        compiler/mir/MIRBuilder.cpp
        compiler/mir/MIRDump.cpp
        compiler/mir/MIRVerifier.cpp
        compiler/mir/MIRMoveCheck.cpp
        compiler/mir/MIRLinearCheck.cpp
        compiler/mir/MIRBorrowCheck.cpp
        compiler/mir/MIRRegionSignature.cpp
        compiler/mir/MIRFacts.cpp
        compiler/mir/MIRAliasFacts.cpp
        compiler/mir/MIRLayoutFacts.cpp
        compiler/mir/MIRRangeAnalysis.cpp
        compiler/mir/MIRCheckElision.cpp
        compiler/mir/MIRRangeReport.cpp
        compiler/mir/MIRParallel.cpp
        compiler/mir/MIRTypeBuilder.cpp
        compiler/mir/MIRLowerer.cpp
        compiler/mir/MIRLowerExpr.cpp
        compiler/mir/MIRLowerStmt.cpp
        compiler/mir/MIRLowerCall.cpp
        compiler/mir/MIRLowerAggregate.cpp
        compiler/mir/MIRLowerAsync.cpp
        compiler/mir/MIRLowerLambda.cpp
        compiler/mir/MIRLowerConst.cpp
        compiler/mir/MIRLowerComptime.cpp
        compiler/mir/MIREmitter.cpp
        compiler/mir/MIREmitterJs.cpp
        compiler/mir/MIRTargetSupport.cpp
        compiler/mir/MIRDeclPrinter.cpp
        compiler/mir/MIRDeclEmitter.cpp
        compiler/mir/MIRVtable.cpp
        compiler/mir/MIRPrototype.cpp
        compiler/mir/MIRGlobalDecl.cpp
        compiler/mir/MIRInterpreter.cpp
        compiler/mir/MIRComptime.cpp
)

# Chemical LSP Executable Target
add_executable(ChemicalLsp core/targets/LSPMain.cpp ${COMMON_SOURCES}
        server/WorkspaceManager.h
        server/WorkspaceManager.cpp
        server/utils/PrintUtils.h
        server/utils/PrintUtils.cpp
        server/lsp/SemanticTokenScopes.h
        server/LspSemanticTokens.cpp
        server/analyzers/FoldingRangeAnalyzer.h
        server/analyzers/FoldingRangeAnalyzer.cpp
        server/analyzers/CompletionItemAnalyzer.h
        server/analyzers/CompletionItemAnalyzer.cpp
        server/analyzers/FormatterAnalyzer.h
        server/analyzers/FormatterAnalyzer.cpp
        server/analyzers/SemanticTokensAnalyzer.h
        server/analyzers/SemanticTokensAnalyzer.cpp
        server/analyzers/DocumentSymbolsAnalyzer.h
        server/analyzers/DocumentSymbolsAnalyzer.cpp
        server/utils/lspfwd.h
        server/Importer.cpp
        server/analyzers/GotoDefAnalyzer.h
        server/analyzers/GotoDefAnalyzer.cpp
        server/analyzers/HoverAnalyzer.h
        server/analyzers/HoverAnalyzer.cpp
        server/analyzers/DocumentLinksAnalyzer.h
        server/analyzers/DocumentLinksAnalyzer.cpp
        server/analyzers/InlayHintAnalyzer.h
        server/analyzers/InlayHintAnalyzer.cpp
        server/analyzers/SignatureHelpAnalyzer.h
        server/analyzers/SignatureHelpAnalyzer.cpp
        server/analyzers/CaretPositionAnalyzer.h
        server/analyzers/CaretPositionAnalyzer.cpp
        server/analyzers/InlayHintAnalyzerApi.h
        server/build/ContextSerialization.h
        server/build/ContextSerialization.cpp
        server/build/ChildProcessBuild.h
        server/build/ChildProcessBuild.cpp
        server/build/ipc_process.h
        server/build/ipc_process.cpp
        server/utils/LRUCache.h
        server/utils/AnalyzerUtils.h
        server/utils/AnalyzerUtils.cpp
        server/model/ModuleData.h
        server/model/AnonymousFileData.h
        compiler/cbi/bindings/lsp/LSPHooks.h
        compiler/cbi/bindings/lsp/LSPHooks.cpp
        server/model/SemanticTokenScopes.h
        server/mod_file/Importer.cpp
        server/diagnostics/DiagnosticUtils.h
        server/diagnostics/DiagnosticUtils.cpp
        server/build/Build.cpp
        server/tests/LspTests.cpp
)

# lsp framework
set(LSP_USE_SANITIZERS OFF CACHE BOOL "Turn off UBSan/ASan in lsp-framework" FORCE)
add_subdirectory(lib/lsp-framework)

set(COMPILER_SOURCES
        compiler/Codegen.h
        compiler/Codegen.cpp
        compiler/CodegenMir.cpp
        compiler/clang_cc1main.cpp
        compiler/clang_driver.cpp
        compiler/clang_cc1as_main.cpp
        compiler/llvmfwd.h
        compiler/llvmimpl.h
        compiler/backend/CLANG.cpp
        compiler/ctranslator/CTranslator.h
        compiler/ctranslator/CTranslator.cpp
        compiler/chem_clang.cpp
        compiler/backend/LLVMBackendContext.cpp
        compiler/ASTCompiler.cpp
        compiler/backend/DebugInfoBuilder.h
        compiler/backend/DebugInfoBuilder.cpp
        compiler/llvm-ar.cpp
        utils/ProcessUtils.h
        compiler/ClangCodegen.h
        compiler/CodegenEmitterOptions.h
        compiler/SanitizerOptions.h
        compiler/CodegenOptions.h
)

# add Compiler executable
if(BUILD_COMPILER)
    add_executable(Compiler core/targets/Compiler.cpp ${COMMON_SOURCES} ${COMPILER_SOURCES})
endif()

# add TCC Compiler executable
add_executable(TCCCompiler core/targets/Compiler.cpp ${COMMON_SOURCES})

# Compiler uses llvm, clang, lld
if(BUILD_COMPILER)
    target_compile_definitions(Compiler PRIVATE COMPILER_BUILD CLANG_LIBS LLD_LIBS)
endif()

# TCC Compiler does not use llvm and clang
target_compile_definitions(TCCCompiler PRIVATE TCC_BUILD)

# Release size/compile-time tradeoff for the non-LLVM compiler: -O2 is
# materially smaller than -O3 and compiles faster, while keeping the compiler's
# own hot paths optimized. The Compiler target keeps the default -O3.
if(NOT MSVC)
    target_compile_options(TCCCompiler PRIVATE
            $<$<CONFIG:Release>:-O2>
    )
endif()

# ── P3.6 / OD-15 selective size optimization (release TCCCompiler only) ─────
# The release size goal is < 4 MB (5 MB hard ceiling). A blanket -Os of the
# whole compiler regressed the sample compile time by 12-25%, so size flags are
# tiered:
#
#   1. TCC_RELEASE_OS_COLD_LIST below covers translation units off the
#      per-expression hot path (CLI/build orchestration, CBI bindings, cache,
#      MIR/check reports/analyzers, cold utils) and uses -Oz in Release
#      TCCCompiler (-Oz measured 12 KB smaller than -Os on this list).
#   2. Remaining ast/ and parser/ front-end TUs use -Os in Release TCCCompiler.
#      Exploratory A/B against the cold-only build measured sample --check
#      ~+3.3% median / +4.4% mean and full safety-module compile ~+4.5% wall,
#      within the 5% guard; this brought release under the 4 MB goal.
#      Hot compiler/symres, compiler/typeverify and compiler/mir core keep -O2.
#
# We guard the source-level option with a target property so only TCCCompiler
# opts in (the same sources are also compiled by the Compiler/MIRTests targets),
# and with $<CONFIG:Release> so debug/sanitizer builds are untouched. GCC/Clang
# use the last -O flag on the command line; source COMPILE_OPTIONS are emitted
# after the target's options, so -Oz/-Os override -O2 for exactly these files.
if(NOT MSVC)
    set_property(TARGET TCCCompiler PROPERTY TCC_RELEASE_OS_COLD_SOURCES 1)
    set(TCC_RELEASE_OS_COLD_LIST
            compiler/mir/MIREmitterJs.cpp
            compiler/mir/MIRInterpreter.cpp
            compiler/mir/MIRComptime.cpp
            core/main/CompilerMain.cpp
            compiler/lab/LabBuildCompiler.cpp
            compiler/lab/LabBuildContext.cpp
            # Intrinsic/reflection implementations and the comptime printer only
            # run when a `comptime`/intrinsic call needs folding.
            ast/utils/GlobalFunctions.cpp
            preprocess/RepresentationVisitor.cpp
            compiler/mir/MIRLowerComptime.cpp
            # CBI bindings: only run while compiling a macro plugin, never on
            # the per-expression path of an ordinary compile.
            compiler/cbi/bindings/CBI.cpp
            compiler/cbi/bindings/ASTBuilderCBI.cpp
            compiler/cbi/bindings/BuildContextCBI.cpp
            compiler/cbi/bindings/SymbolResolverCBI.cpp
            compiler/cbi/bindings/AnnotationController.cpp
            compiler/cbi/bindings/LabCBIAddons.cpp
            compiler/cbi/bindings/ParserCBI.cpp
            compiler/cbi/bindings/SourceProviderCBI.cpp
            compiler/cbi/bindings/TransformerContextCBI.cpp
            compiler/cbi/bindings/LexerCBI.cpp
            compiler/cbi/bindings/PtrVecCBI.cpp
            compiler/cbi/bindings/ASTDiagnoserCBI.cpp
            compiler/cbi/bindings/BatchAllocatorCBI.cpp
            # Incremental check cache: cold/warm module cache serialization and
            # content hashing. Not on the per-expression compile hot path.
            compiler/cache/ContentHash.cpp
            compiler/cache/CanonicalSource.cpp
            compiler/cache/CacheEntry.cpp
            compiler/cache/CacheKey.cpp
            compiler/cache/FileHashCache.cpp
            compiler/cache/DiagnosticBuffer.cpp
            compiler/cache/IncrementalCache.cpp
            compiler/cache/ModuleInterface.cpp
            # MIR analysis/check/report passes: run per function during safety
            # checking or on opt-in syntax (linear/parallel), not per expression.
            compiler/mir/MIRRangeAnalysis.cpp
            compiler/mir/MIRRangeReport.cpp
            compiler/mir/MIRAliasFacts.cpp
            compiler/mir/MIRLinearCheck.cpp
            compiler/mir/MIRMoveCheck.cpp
            compiler/mir/MIRParallel.cpp
            compiler/mir/MIRCheckElision.cpp
            # Async lowering only runs for async function bodies, never on the
            # ordinary sync compile path.
            compiler/mir/MIRLowerAsync.cpp
            # Vtable layout/record construction runs during declaration
            # lowering for interface types, never on the per-expression path.
            compiler/mir/MIRVtable.cpp
            # Lifetime-region signatures are interned per function declaration,
            # outside the per-expression lowering path.
            compiler/mir/MIRRegionSignature.cpp
            # C prototype spelling is built per declaration, not per expression.
            compiler/mir/MIRPrototype.cpp
            # Capability manifests are opt-in; usual compiles never enter this.
            compiler/typeverify/CapabilityCheck.cpp
            # Cold path/translation-emission helpers.
            compiler/mir/MIRDeclPrinter.cpp
            # Declaration/global C emission runs per declaration, not per
            # expression; keep it with the other cold declaration printers.
            compiler/mir/MIRDeclEmitter.cpp
            preprocess/ImportPathHandler.cpp
            preprocess/2c/TranslationContext.cpp
            preprocess/utils/RepresentationUtils.cpp
            # Misc cold utilities: CLI/module setup, reports, mangling, mod
            # conversion, timestamps, diagnostics formatting, file/json helpers.
            compiler/mangler/NameMangler.cpp
            compiler/safety/SafetyReport.cpp
            compiler/safety/ScopedCaptureCheck.cpp
            compiler/SelfInvocation.cpp
            compiler/ModuleOptionRegistry.cpp
            compiler/async/AwaitNormalizePass.cpp
            compiler/async/AsyncCTypes.cpp
            compiler/lab/LabJob.cpp
            compiler/lab/mod_conv/ModToLabConverter.cpp
            compiler/lab/timestamp/Timestamp.cpp
            compiler/frontend/AnnotationController.cpp
            compiler/mir/MIRDump.cpp
            compiler/ASTDiagnoser.cpp
            integration/libtcc/LibTcc.cpp
            stream/InputSource.cpp
            parser/CompilerBinder.cpp
            utils/Utils.cpp
            utils/FileUtils.cpp
            utils/CmdUtils.cpp
            utils/Benchmark.cpp
            utils/JsonUtils.cpp
            utils/StringHelpers.cpp
            utils/StackSpace.cpp
            core/diag/Diagnostic.cpp
    )
    set(TCC_RELEASE_OS_COLD_FLAG
            "$<$<AND:$<CONFIG:Release>,$<BOOL:$<TARGET_PROPERTY:TCC_RELEASE_OS_COLD_SOURCES>>>:-Oz>")
    foreach(TCC_RELEASE_OS_SOURCE IN LISTS TCC_RELEASE_OS_COLD_LIST)
        set_source_files_properties(${TCC_RELEASE_OS_SOURCE} PROPERTIES
                COMPILE_OPTIONS "${TCC_RELEASE_OS_COLD_FLAG}")
    endforeach()

    # Front-end AST/parser TUs: -Os (not -Oz) balances size against front-end
    # compile-time regression; cold-list files keep their -Oz flag above.
    file(GLOB_RECURSE TCC_RELEASE_FRONTEND_SIZE_SOURCES
            CONFIGURE_DEPENDS
            RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}
            ${CMAKE_CURRENT_SOURCE_DIR}/ast/*.cpp
            ${CMAKE_CURRENT_SOURCE_DIR}/parser/*.cpp)
    list(FILTER TCC_RELEASE_FRONTEND_SIZE_SOURCES EXCLUDE REGEX "(^|/)tests/")
    list(REMOVE_ITEM TCC_RELEASE_FRONTEND_SIZE_SOURCES ast/utils/GlobalFunctions.cpp)
    set(TCC_RELEASE_FRONTEND_SIZE_FLAG
            "$<$<AND:$<CONFIG:Release>,$<BOOL:$<TARGET_PROPERTY:TCC_RELEASE_OS_COLD_SOURCES>>>:-Os>")
    foreach(TCC_RELEASE_FRONTEND_SOURCE IN LISTS TCC_RELEASE_FRONTEND_SIZE_SOURCES)
        set_source_files_properties(${TCC_RELEASE_FRONTEND_SOURCE} PROPERTIES
                COMPILE_OPTIONS "${TCC_RELEASE_FRONTEND_SIZE_FLAG}")
    endforeach()
endif()

# LSP has some definitions
target_compile_definitions(ChemicalLsp PRIVATE LSP_BUILD)

# Define common include directories
set(COMMON_INCLUDE_DIRS
        ${CMAKE_CURRENT_SOURCE_DIR}
        ${CMAKE_CURRENT_SOURCE_DIR}/include
        ${CMAKE_CURRENT_SOURCE_DIR}/lib/tsl-ordered-map
        ${CMAKE_CURRENT_SOURCE_DIR}/lib/ctpl
        ${CMAKE_CURRENT_SOURCE_DIR}/lib/rang
        ${CMAKE_CURRENT_BINARY_DIR}/include
)

# Only add sanitizer flags in Debug builds
if(ENABLE_ASAN AND CMAKE_BUILD_TYPE MATCHES Debug)
    if(MSVC)
        # MSVC supports address sanitizer with /fsanitize=address.
        set(ASAN_COMPILE_FLAG "/fsanitize=address")
        set(ASAN_LINK_FLAG "/fsanitize=address")
    else()
        # GCC/Clang
        set(ASAN_COMPILE_FLAG "-fsanitize=address" "-fno-omit-frame-pointer")
        set(ASAN_LINK_FLAG "-fsanitize=address" "-fno-omit-frame-pointer")
    endif()
    # Apply these flags only for targets that do not link against LLVM/Clang libraries.
    # For example, applying to TCCCompiler:
    target_compile_options(TCCCompiler PRIVATE ${ASAN_COMPILE_FLAG})
    target_link_options(TCCCompiler PRIVATE ${ASAN_LINK_FLAG})
endif()

# ThreadSanitizer: catch data races in the (parallel) MIR lowering. Applied to
# the TCCCompiler only (same reasoning as ASAN above).
if(ENABLE_TSAN AND CMAKE_BUILD_TYPE MATCHES Debug)
    if(NOT MSVC)
        target_compile_options(TCCCompiler PRIVATE -fsanitize=thread -fno-omit-frame-pointer -g)
        target_link_options(TCCCompiler PRIVATE -fsanitize=thread -fno-omit-frame-pointer)
    endif()
endif()

# UndefinedBehaviorSanitizer: catch UB in Debug builds. Applied to the
# TCCCompiler only (same reasoning as ASAN above) and only on GCC/Clang;
# MSVC has no equivalent flag here, so other builds are left unchanged.
# Uses the default UBSan check set (includes alignment; excludes vptr because
# this project builds with RTTI disabled). Abort on the first UB report so it
# cannot be silently recovered from; runtime options (e.g. UBSAN_OPTIONS) can
# still control stack traces.
if(ENABLE_UBSAN AND CMAKE_BUILD_TYPE MATCHES Debug)
    if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
        target_compile_options(TCCCompiler PRIVATE -fsanitize=undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer)
        target_link_options(TCCCompiler PRIVATE -fsanitize=undefined)
    endif()
endif()

# Helper: disable RTTI + exceptions for a given target in a portable way.
# Usage: chem_disable_rtti_exceptions(<target> [ASSUME_NO_THIRD_PARTY])
# If ASSUME_NO_THIRD_PARTY is provided we won't add extra warnings/defs.
function(chem_disable_rtti_exceptions target)
    if(NOT TARGET ${target})
        message(WARNING "chem_disable_rtti_exceptions: target ${target} not found")
        return()
    endif()

    # GCC/Clang flags
    target_compile_options(${target} PRIVATE
            # only apply these flags for GNU or Clang
            $<$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>:-fno-rtti -fno-exceptions>
    )

    # MSVC: disable RTTI with /GR-
    target_compile_options(${target} PRIVATE
            $<$<CXX_COMPILER_ID:MSVC>:/GR->
    )

    # MSVC: instruct libc++/STL headers not to use exceptions
    # _HAS_EXCEPTIONS=0 is the usual macro used to compile MSVC STL without exceptions.
    # WARNING: mixing CRT/third-party libs built with different _HAS_EXCEPTIONS values can break.
    target_compile_definitions(${target} PRIVATE
            $<$<CXX_COMPILER_ID:MSVC>:_HAS_EXCEPTIONS=0>
    )

    # Keep /EHsc to allow normal unwind metadata (so linking with libs that expect unwind works)
    target_compile_options(${target} PRIVATE $<$<CXX_COMPILER_ID:MSVC>:/EHsc>)

    # GCC/Clang: set compile definition to help conditional code
    target_compile_definitions(${target} PRIVATE
            $<$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>:DISABLE_RTTI_AND_EXCEPTIONS>
    )

    # Optionally: tell the linker to strip exceptions/RTTI symbols more aggressively at link-time
    # (GCC/Clang only) — this can further reduce size when using -s or -Wl,--gc-sections.
    target_link_options(${target} PRIVATE
            $<$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>:-Wl,--gc-sections>
    )

    # Release size: without these, --gc-sections cannot discard unused
    # functions/data (they share one section), and unwind tables are needless
    # for the non-LLVM compiler. Keep debug/sanitizer builds untouched.
    target_compile_options(${target} PRIVATE
            $<$<AND:$<CONFIG:Release>,$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>>:-ffunction-sections>
            $<$<AND:$<CONFIG:Release>,$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>>:-fdata-sections>
            $<$<AND:$<CONFIG:Release>,$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>>:-fno-unwind-tables>
            $<$<AND:$<CONFIG:Release>,$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>>:-fno-asynchronous-unwind-tables>
    )
    target_link_options(${target} PRIVATE
            $<$<AND:$<CONFIG:Release>,$<OR:$<CXX_COMPILER_ID:GNU>,$<CXX_COMPILER_ID:Clang>>>:-s>
    )
endfunction()

# Disables rtti exceptions
if(DISABLE_RTTI_EXCEPTIONS)
    chem_disable_rtti_exceptions(TCCCompiler)
    if(BUILD_COMPILER)
        chem_disable_rtti_exceptions(Compiler)
    endif()
    # chemical lsp needs exceptions and dynamic cast support
    # because it links with lsp-framework which uses exceptions and dynamic casts
    # maybe we could eliminate it in the future
    # chem_disable_rtti_exceptions(ChemicalLsp)
endif()

# Add include directories for LspCpp
target_include_directories(ChemicalLsp PRIVATE
        ${COMMON_INCLUDE_DIRS}
        ${CMAKE_SOURCE_DIR}/lib/lsp-framework
        ${LSP_GENERATED_FILES_DIR}
)

# Add include directories for Compiler
if(BUILD_COMPILER)
    target_include_directories(Compiler PRIVATE
            ${COMMON_INCLUDE_DIRS}
            # Include llvm directories for the compiler executable
            ${LLVM_INCLUDE_DIRS}
            ${LLD_INCLUDE_DIRS}
            ${CLANG_INCLUDE_DIRS}
    )
endif()

# Add include directories for TCCCompiler
target_include_directories(TCCCompiler PRIVATE
        ${COMMON_INCLUDE_DIRS}
)

# ── MIR core unit tests ───────────────────────────────────────────────────────
# Standalone, dependency-light tests for compiler/mir/. They compile only the
# MIR core translation units and never link LLVM. Build and run with:
#   cmake --build cmake-build-debug --target MIRTests && ./cmake-build-debug/MIRTests
add_executable(MIRTests
        compiler/mir/tests/mir_tests.cpp
        compiler/mir/tests/mir_range_tests.cpp
        compiler/mir/tests/mir_check_tests.cpp
        compiler/mir/tests/mir_alias_tests.cpp
        compiler/mir/tests/mir_layout_facts_tests.cpp
        compiler/mir/MIRArena.cpp
        compiler/mir/MIRInstruction.cpp
        compiler/mir/MIRBuilder.cpp
        compiler/mir/MIRDump.cpp
        compiler/mir/MIRVerifier.cpp
        compiler/mir/MIRMoveCheck.cpp
        compiler/mir/MIRLinearCheck.cpp
        compiler/mir/MIRBorrowCheck.cpp
        compiler/mir/MIRRegionSignature.cpp
        compiler/mir/MIREmitter.cpp
        compiler/mir/MIREmitterJs.cpp
        compiler/mir/MIRTargetSupport.cpp
        compiler/mir/MIRDeclPrinter.cpp
        compiler/mir/MIRFacts.cpp
        compiler/mir/MIRAliasFacts.cpp
        compiler/mir/MIRLayoutFacts.cpp
        compiler/mir/MIRRangeAnalysis.cpp
        compiler/mir/MIRCheckElision.cpp
        compiler/mir/MIRRangeReport.cpp
        compiler/mir/MIRInterpreter.cpp
        # `MIRInterpreter` reports a comptime-stack-exhaustion diagnostic through
        # `chem::comptime_stack_error_message`; the MIR tests need its definition.
        utils/StackSpace.cpp
)
target_include_directories(MIRTests PRIVATE ${COMMON_INCLUDE_DIRS})

# Standalone allocator unit/thread tests (ASTAllocator only, no LLVM/parser).
add_executable(AllocatorTests
        ast/base/tests/allocator_tests.cpp
        ast/base/ASTAllocator.cpp
)
target_include_directories(AllocatorTests PRIVATE ${COMMON_INCLUDE_DIRS})

# A1.15 incremental cache unit tests (hash/key/entry/diag/stat-memo/GC).
add_executable(CacheTests
        compiler/cache/tests/cache_tests.cpp
        compiler/cache/ContentHash.cpp
        compiler/cache/CanonicalSource.cpp
        compiler/cache/CacheEntry.cpp
        compiler/cache/CacheKey.cpp
        compiler/cache/FileHashCache.cpp
        compiler/cache/DiagnosticBuffer.cpp
        compiler/cache/IncrementalCache.cpp
        core/diag/Diagnostic.cpp
        std/chem_string.cpp
)
target_include_directories(CacheTests PRIVATE ${COMMON_INCLUDE_DIRS})

# The cache hashing/key/encoding code is tiny and runs on the cold/warm critical
# path; keep it optimized even in Debug compiler builds so content hashing does
# not regress cold-check timing (A1.15). In Release TCCCompiler the cold-list
# property above appends -Oz after -O2 (GCC/Clang use the last -O), so cache
# TUs shrink with the rest of the cold list while Debug/CacheTests keep -O2.
if(NOT MSVC)
    set_source_files_properties(
            compiler/cache/ContentHash.cpp
            compiler/cache/CanonicalSource.cpp
            compiler/cache/CacheEntry.cpp
            compiler/cache/CacheKey.cpp
            compiler/cache/FileHashCache.cpp
            compiler/cache/DiagnosticBuffer.cpp
            compiler/cache/IncrementalCache.cpp
            compiler/cache/ModuleInterface.cpp
            PROPERTIES COMPILE_OPTIONS "-O2;${TCC_RELEASE_OS_COLD_FLAG}"
    )
endif()

if (MSVC)
    # Disable warning C4267: 'argument': conversion from 'size_t' to '...', possible loss of data
    # For Microsoft Visual Studio Compiler Only
    if(BUILD_COMPILER)
        target_compile_options(Compiler PRIVATE /wd4267)
    endif()
    target_compile_options(TCCCompiler PRIVATE /wd4267)
    target_compile_options(ChemicalLsp PRIVATE /wd4267)
endif()

# https://discourse.llvm.org/t/undefined-reference-to-typeinfo-for-llvm-genericoptionvalue/71526/3
if(BUILD_COMPILER)
    set(NO_RTTI "-fno-rtti")
    target_compile_options(Compiler PRIVATE ${NO_RTTI})
endif()

if(WIN32)
    # Linking Compiler executable statically is necessary because of LLVM
    # we link everything else statically on windows anyway
    if(MSVC AND BUILD_COMPILER)
        target_compile_options(Compiler PRIVATE "/MT")
    endif()
elseif(UNIX AND NOT APPLE)
    # Statically link C++ runtime + libgcc
    if(BUILD_COMPILER)
        target_link_options(Compiler PRIVATE -static-libstdc++ -static-libgcc)
    endif()
    target_link_options(TCCCompiler PRIVATE -static-libstdc++ -static-libgcc)

    # Release TCCCompiler size: pack PIE R_X86_64_RELATIVE entries into DT_RELR
    # (~140 KB saved) while keeping PIE/ASLR. Requires GNU ld >= 2.38 or lld
    # and a runtime loader with DT_RELR support (glibc >= 2.36; musl >= 1.2.4).
    # Probe the linker so older/cross toolchains omit the flag; cross builds
    # targeting an older loader can also pass -DCHEM_TCC_ENABLE_RELR=OFF.
    option(CHEM_TCC_ENABLE_RELR
            "Pack Release TCCCompiler PIE relative relocations into DT_RELR" ON)
    if(CHEM_TCC_ENABLE_RELR AND CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
        include(CheckCXXSourceCompiles)
        set(_CHEM_SAVED_REQUIRED_LINK_OPTIONS "${CMAKE_REQUIRED_LINK_OPTIONS}")
        set(CMAKE_REQUIRED_LINK_OPTIONS "-Wl,-z,pack-relative-relocs")
        check_cxx_source_compiles(
                "int main() { return 0; }"
                CHEM_LINKER_SUPPORTS_PACK_RELATIVE_RELOCS)
        set(CMAKE_REQUIRED_LINK_OPTIONS "${_CHEM_SAVED_REQUIRED_LINK_OPTIONS}")
        unset(_CHEM_SAVED_REQUIRED_LINK_OPTIONS)
        if(CHEM_LINKER_SUPPORTS_PACK_RELATIVE_RELOCS)
            target_link_options(TCCCompiler PRIVATE
                    $<$<CONFIG:Release>:-Wl,-z,pack-relative-relocs>)
        endif()
    endif()
elseif(APPLE)
    # macOS: do nothing, can't fully statically link libc++
    message(STATUS "macOS detected, skipping static linking of standard libraries")
endif()

if(APPLE)
    if(BUILD_COMPILER)
        target_link_libraries(Compiler PRIVATE
                ${CLANG_LIBRARIES} ${LLVM_LIBRARIES} ${LLD_LIBRARIES}
                ${LIBTCC_LIB}
        )
    endif()
    target_link_libraries(TCCCompiler PRIVATE
            ${LIBTCC_LIB}
    )
elseif(UNIX AND NOT APPLE)
    if(BUILD_COMPILER)
        target_link_libraries(Compiler PRIVATE
                # ask linker to prefer static libraries from here onward
                -Wl,-Bstatic
                -Wl,--start-group ${CLANG_LIBRARIES} ${LLVM_LIBRARIES} ${LLD_LIBRARIES} -Wl,--end-group
                # switch back to dynamic mode for the next libs
                -Wl,-Bdynamic
                ${LIBTCC_LIB}
        )
    endif()
    target_link_libraries(TCCCompiler PRIVATE
            # ask linker to prefer static libraries from here onward
            -Wl,-Bstatic
            # switch back to dynamic mode for the next libs
            -Wl,-Bdynamic
            ${LIBTCC_LIB}
    )
else()
    # Windows branch
    # llvm and clang will automatically be always statically linked (these paths point to .a on linux, .lib on windows)
    if(BUILD_COMPILER)
        if(MSVC)
            target_link_libraries(Compiler ${CLANG_LIBRARIES} ${LLVM_LIBRARIES} ${LLD_LIBRARIES} ${LIBTCC_LIB})
        else()
            # MinGW needs explicit system library linkage (MSVC auto-links via #pragma comment)
            target_link_libraries(Compiler -Wl,--start-group ${CLANG_LIBRARIES} ${LLVM_LIBRARIES} ${LLD_LIBRARIES} -Wl,--end-group ${LIBTCC_LIB} ws2_32 version psapi shell32 ole32 uuid advapi32 ntdll iphlpapi)
            # Use -lntdll to be safe on some MinGW environments
            if (NOT MSVC)
                target_link_options(Compiler PRIVATE -lntdll -liphlpapi)
            endif()
            target_link_options(Compiler PRIVATE -static)
        endif()
    endif()
    if(NOT MSVC)
        # TCCCompiler built with a MinGW-clang host dynamically links libc++.dll;
        # ship a self-contained binary so the release zip runs on hosts without
        # a matching MSYS2/llvm-mingw installation.
        target_link_options(TCCCompiler PRIVATE -static)
    endif()
    target_link_libraries(TCCCompiler ${LIBTCC_LIB})
endif()

# always search for the libtcc.so in the executable directory
if(APPLE)
    set_target_properties(TCCCompiler PROPERTIES
        INSTALL_RPATH "@executable_path"
        BUILD_WITH_INSTALL_RPATH TRUE
    )
    set_target_properties(ChemicalLsp PROPERTIES
        INSTALL_RPATH "@executable_path"
        BUILD_WITH_INSTALL_RPATH TRUE
    )
    if(BUILD_COMPILER)
        set_target_properties(Compiler PROPERTIES
            INSTALL_RPATH "@executable_path"
            BUILD_WITH_INSTALL_RPATH TRUE
        )
    endif()
elseif(UNIX)
    set_target_properties(TCCCompiler PROPERTIES
            INSTALL_RPATH "$ORIGIN"
            BUILD_WITH_INSTALL_RPATH TRUE
    )
    set_target_properties(ChemicalLsp PROPERTIES
            INSTALL_RPATH "$ORIGIN"
            BUILD_WITH_INSTALL_RPATH TRUE
    )
    if(BUILD_COMPILER)
        set_target_properties(Compiler PROPERTIES
                INSTALL_RPATH "$ORIGIN"
                BUILD_WITH_INSTALL_RPATH TRUE
        )
    endif()
endif()

# copy libtcc or shared libs to the build directory at configure time
# so executables can find it at runtime without manual copying.
if(WIN32)
    if(EXISTS ${LIBTCC_DIR}/libtcc.dll)
        file(COPY ${LIBTCC_DIR}/libtcc.dll DESTINATION ${CMAKE_BINARY_DIR})
    else()
        message(WARNING "libtcc.dll not found at ${LIBTCC_DIR}/libtcc.dll. Run ./scripts/configure.sh to set it up, And rerun cmake configure")
    endif()
elseif(APPLE)
    if(EXISTS ${LIBTCC_DIR}/libtcc.dylib)
        file(COPY ${LIBTCC_DIR}/libtcc.dylib DESTINATION ${CMAKE_BINARY_DIR})
    else()
        message(WARNING "libtcc.dylib not found at ${LIBTCC_DIR}/libtcc.so. Run ./scripts/configure.sh to set it up, And rerun cmake configure")
    endif()
elseif(UNIX)
    if(EXISTS ${LIBTCC_DIR}/libtcc.so)
        file(COPY ${LIBTCC_DIR}/libtcc.so DESTINATION ${CMAKE_BINARY_DIR})
    else()
        message(WARNING "libtcc.so not found at ${LIBTCC_DIR}/libtcc.so. Run ./scripts/configure.sh to set it up, And rerun cmake configure")
    endif()
endif()

# Link Lsp
target_link_libraries(ChemicalLsp ${LIBTCC_LIB} lsp)
