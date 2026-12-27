// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "std/chem_string_view.h"
#include "compiler/lab/LabModuleType.h"
#include "compiler/lab/LabJob.h"

struct LabModule;
struct LabModuleOptions;
struct LabJob;
struct TargetData;

extern "C" {

    // Module getters/setters
    int ModulegetType(LabModule* self);
    void ModulegetScopeName(chem::string_view* view, LabModule* self);
    void ModulegetName(chem::string_view* view, LabModule* self);
    LabModuleOptions* ModulegetOptions(LabModule* self);
    
    void ModulegetBitcodePath(chem::string_view* view, LabModule* self);
    void ModulesetBitcodePath(LabModule* self, chem::string_view* path);
    
    void ModulegetObjectPath(chem::string_view* view, LabModule* self);
    void ModulesetObjectPath(LabModule* self, chem::string_view* path);
    
    void ModulegetLlvmIrPath(chem::string_view* view, LabModule* self);
    void ModulesetLlvmIrPath(LabModule* self, chem::string_view* path);
    
    void ModulegetAsmPath(chem::string_view* view, LabModule* self);
    void ModulesetAsmPath(LabModule* self, chem::string_view* path);

    // copies the indexer name into the module
    void ModuleaddIndexer(LabModule* self, chem::string_view* name);

    // parses and copies a capability list into the module (declared = true)
    void ModulesetCapabilities(LabModule* self, chem::string_view* caps);

    // LabJob getters
    int LabJobgetType(LabJob* self);
    void LabJobgetName(chem::string_view* view, LabJob* self);
    void LabJobgetAbsPath(chem::string_view* view, LabJob* self);
    void LabJobgetBuildDir(chem::string_view* view, LabJob* self);
    int LabJobgetStatus(LabJob* self);
    void LabJobgetTargetTriple(chem::string_view* view, LabJob* self);
    int LabJobgetMode(LabJob* self);
    TargetData* LabJobgetTarget(LabJob* self);

    // setters
    void LabJobsetAbsPath(LabJob* self, chem::string_view* view);

}
