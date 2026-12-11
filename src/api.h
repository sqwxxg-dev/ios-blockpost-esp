// Minimal il2cpp ABI surface, resolved with dlsym at runtime.
//
// The dylib is injected into a normal (non-jailbroken) app, so UnityFramework
// is not a link-time dependency: every entry point below is looked up once,
// after Unity has loaded. Only the C API is used, never il2cpp internals, so
// the same code survives a Unity update as long as the ABI stays stable.

#pragma once

#include <cstddef>
#include <cstdint>

struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct Il2CppObject;
struct Il2CppType;
struct Il2CppField;
struct Il2CppProperty;
struct MethodInfo;
struct Il2CppException;

struct Il2CppArray;
struct Il2CppString;

// Object header is two pointers on 64-bit arm; the array data starts right
// after the length, which il2cpp_array_length() hides from us.
struct Il2CppArrayLayout
{
    void* klass;
    void* monitor;
    void* bounds;
    size_t length;
};

struct Il2CppStringLayout
{
    void* klass;
    void* monitor;
    int32_t length;
    uint16_t chars[ 1 ];
};

namespace il2
{
extern Il2CppDomain* ( *domain_get )( );
extern const Il2CppAssembly** ( *domain_get_assemblies )( Il2CppDomain*, size_t* );
extern Il2CppImage* ( *assembly_get_image )( const Il2CppAssembly* );

extern const char* ( *image_get_name )( const Il2CppImage* );
extern size_t ( *image_get_class_count )( const Il2CppImage* );
extern Il2CppClass* ( *image_get_class )( const Il2CppImage*, size_t );

extern Il2CppClass* ( *class_from_name )( const Il2CppImage*, const char*, const char* );
extern const char* ( *class_get_name )( Il2CppClass* );
extern const char* ( *class_get_namespace )( Il2CppClass* );
extern Il2CppClass* ( *class_get_parent )( Il2CppClass* );
extern Il2CppImage* ( *class_get_image )( Il2CppClass* );
extern bool ( *class_is_subclass_of )( Il2CppClass*, Il2CppClass*, bool );
extern bool ( *class_is_valuetype )( Il2CppClass* );
extern Il2CppType* ( *class_get_type )( Il2CppClass* );
extern Il2CppObject* ( *type_get_object )( const Il2CppType* );
extern void* ( *class_get_static_field_data )( Il2CppClass* );

extern Il2CppField* ( *class_get_fields )( Il2CppClass*, void** );
extern const char* ( *field_get_name )( Il2CppField* );
extern size_t ( *field_get_offset )( Il2CppField* );
extern Il2CppType* ( *field_get_type )( Il2CppField* );
extern bool ( *field_is_literal )( Il2CppField* );
extern Il2CppField* ( *class_get_field_from_name )( Il2CppClass*, const char* );
extern void ( *field_get_value )( Il2CppObject*, Il2CppField*, void* );
extern void ( *field_static_get_value )( Il2CppField*, void* );

extern const MethodInfo* ( *class_get_methods )( Il2CppClass*, void** );
extern const char* ( *method_get_name )( const MethodInfo* );
extern uint32_t ( *method_get_param_count )( const MethodInfo* );
extern const Il2CppType* ( *method_get_return_type )( const MethodInfo* );
extern const MethodInfo* ( *class_get_method_from_name )( Il2CppClass*, const char*, int );
extern Il2CppObject* ( *runtime_invoke )( const MethodInfo*, void*, void**, Il2CppException** );

extern const char* ( *type_get_name )( const Il2CppType* );
extern int ( *type_get_type )( const Il2CppType* );
extern Il2CppClass* ( *class_from_il2cpp_type )( const Il2CppType* );

extern Il2CppObject* ( *object_unbox )( Il2CppObject* );
extern Il2CppClass* ( *object_get_class )( Il2CppObject* );
extern uint32_t ( *array_length )( Il2CppArray* );
extern uint16_t* ( *string_chars )( Il2CppString* );
extern int32_t ( *string_length )( Il2CppString* );

extern void* ( *thread_attach )( Il2CppDomain* );
extern void ( *thread_detach )( void* );
extern void ( *gc_disable )( );
extern void ( *gc_enable )( );
extern void ( *gc_foreach_heap )( Il2CppDomain*, void ( *visit )( Il2CppObject*, void* ), void* );
} // namespace il2

// Fills the table above. Returns false while UnityFramework is not loaded yet.
bool il2_setup( );