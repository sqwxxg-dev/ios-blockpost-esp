#include "api.h"

#include <dlfcn.h>
#include <cstdio>

namespace il2
{
Il2CppDomain* ( *domain_get )( );
const Il2CppAssembly** ( *domain_get_assemblies )( Il2CppDomain*, size_t* );
Il2CppImage* ( *assembly_get_image )( const Il2CppAssembly* );

const char* ( *image_get_name )( const Il2CppImage* );
size_t ( *image_get_class_count )( const Il2CppImage* );
Il2CppClass* ( *image_get_class )( const Il2CppImage*, size_t );

Il2CppClass* ( *class_from_name )( const Il2CppImage*, const char*, const char* );
const char* ( *class_get_name )( Il2CppClass* );
const char* ( *class_get_namespace )( Il2CppClass* );
Il2CppClass* ( *class_get_parent )( Il2CppClass* );
Il2CppImage* ( *class_get_image )( Il2CppClass* );
bool ( *class_is_subclass_of )( Il2CppClass*, Il2CppClass*, bool );
bool ( *class_is_valuetype )( Il2CppClass* );
Il2CppType* ( *class_get_type )( Il2CppClass* );
Il2CppObject* ( *type_get_object )( const Il2CppType* );
void* ( *class_get_static_field_data )( Il2CppClass* );

Il2CppField* ( *class_get_fields )( Il2CppClass*, void** );
const char* ( *field_get_name )( Il2CppField* );
size_t ( *field_get_offset )( Il2CppField* );
Il2CppType* ( *field_get_type )( Il2CppField* );
bool ( *field_is_literal )( Il2CppField* );
Il2CppField* ( *class_get_field_from_name )( Il2CppClass*, const char* );
void ( *field_get_value )( Il2CppObject*, Il2CppField*, void* );
void ( *field_static_get_value )( Il2CppField*, void* );

const MethodInfo* ( *class_get_methods )( Il2CppClass*, void** );
const char* ( *method_get_name )( const MethodInfo* );
uint32_t ( *method_get_param_count )( const MethodInfo* );
const Il2CppType* ( *method_get_return_type )( const MethodInfo* );
const MethodInfo* ( *class_get_method_from_name )( Il2CppClass*, const char*, int );
Il2CppObject* ( *runtime_invoke )( const MethodInfo*, void*, void**, Il2CppException** );

const char* ( *type_get_name )( const Il2CppType* );
int ( *type_get_type )( const Il2CppType* );
Il2CppClass* ( *class_from_il2cpp_type )( const Il2CppType* );

Il2CppObject* ( *object_unbox )( Il2CppObject* );
Il2CppClass* ( *object_get_class )( Il2CppObject* );
uint32_t ( *array_length )( Il2CppArray* );
uint16_t* ( *string_chars )( Il2CppString* );
int32_t ( *string_length )( Il2CppString* );

void* ( *thread_attach )( Il2CppDomain* );
void ( *thread_detach )( void* );
void ( *gc_disable )( );
void ( *gc_enable )( );
void ( *gc_foreach_heap )( Il2CppDomain*, void ( * )( Il2CppObject*, void* ), void* );
} // namespace il2

namespace
{
    // RTLD_DEFAULT normally sees UnityFramework because the app links it at
    // launch. RTLD_NOLOAD covers the case where dyld kept it out of the global
    // scope: the image is already in the process, this just returns a handle.
    void* unity_handle( )
    {
        static void* handle = nullptr;
        static bool tried = false;
        if ( !tried )
        {
            tried = true;
            handle = dlopen( "@executable_path/Frameworks/UnityFramework.framework/UnityFramework",
                             RTLD_LAZY | RTLD_NOLOAD );
        }
        return handle;
    }

    // Every symbol is optional in the sense that a missing one only disables
    // the feature that needs it; setup() reports failure as a whole only when
    // the essentials are gone.
    template < typename T >
    bool bind( T& target, const char* name )
    {
        target = reinterpret_cast< T >( dlsym( RTLD_DEFAULT, name ) );
        if ( !target )
        {
            if ( void* handle = unity_handle( ) )
                target = reinterpret_cast< T >( dlsym( handle, name ) );
        }
        return target != nullptr;
    }

    bool g_ready = false;
}

bool il2_setup( )
{
    if ( g_ready )
        return true;

    bool ok = true;
    // Essentials: without these nothing in the dylib can work.
    ok &= bind( il2::domain_get, "il2cpp_domain_get" );
    ok &= bind( il2::domain_get_assemblies, "il2cpp_domain_get_assemblies" );
    ok &= bind( il2::assembly_get_image, "il2cpp_assembly_get_image" );

    ok &= bind( il2::image_get_name, "il2cpp_image_get_name" );
    ok &= bind( il2::image_get_class_count, "il2cpp_image_get_class_count" );
    ok &= bind( il2::image_get_class, "il2cpp_image_get_class" );

    ok &= bind( il2::class_from_name, "il2cpp_class_from_name" );
    ok &= bind( il2::class_get_name, "il2cpp_class_get_name" );
    ok &= bind( il2::class_get_parent, "il2cpp_class_get_parent" );

    ok &= bind( il2::class_get_fields, "il2cpp_class_get_fields" );
    ok &= bind( il2::field_get_name, "il2cpp_field_get_name" );
    ok &= bind( il2::field_get_offset, "il2cpp_field_get_offset" );
    ok &= bind( il2::field_get_type, "il2cpp_field_get_type" );
    ok &= bind( il2::field_get_value, "il2cpp_field_get_value" );

    ok &= bind( il2::class_get_methods, "il2cpp_class_get_methods" );
    ok &= bind( il2::method_get_name, "il2cpp_method_get_name" );
    ok &= bind( il2::method_get_param_count, "il2cpp_method_get_param_count" );
    ok &= bind( il2::class_get_method_from_name, "il2cpp_class_get_method_from_name" );
    ok &= bind( il2::runtime_invoke, "il2cpp_runtime_invoke" );

    ok &= bind( il2::class_get_type, "il2cpp_class_get_type" );
    ok &= bind( il2::type_get_object, "il2cpp_type_get_object" );

    ok &= bind( il2::object_unbox, "il2cpp_object_unbox" );
    ok &= bind( il2::object_get_class, "il2cpp_object_get_class" );
    ok &= bind( il2::array_length, "il2cpp_array_length" );

    // Nice to have: each of these degrades gracefully when the export is gone.
    bind( il2::class_get_namespace, "il2cpp_class_get_namespace" );
    bind( il2::class_get_image, "il2cpp_class_get_image" );
    bind( il2::class_is_subclass_of, "il2cpp_class_is_subclass_of" );
    bind( il2::class_is_valuetype, "il2cpp_class_is_valuetype" );
    bind( il2::class_get_static_field_data, "il2cpp_class_get_static_field_data" );

    bind( il2::field_is_literal, "il2cpp_field_is_literal" );
    bind( il2::class_get_field_from_name, "il2cpp_class_get_field_from_name" );
    bind( il2::field_static_get_value, "il2cpp_field_static_get_value" );

    bind( il2::method_get_return_type, "il2cpp_method_get_return_type" );

    bind( il2::type_get_name, "il2cpp_type_get_name" );
    bind( il2::type_get_type, "il2cpp_type_get_type" );
    bind( il2::class_from_il2cpp_type, "il2cpp_class_from_il2cpp_type" );

    bind( il2::string_chars, "il2cpp_string_chars" );
    bind( il2::string_length, "il2cpp_string_length" );

    bind( il2::thread_attach, "il2cpp_thread_attach" );
    bind( il2::thread_detach, "il2cpp_thread_detach" );
    bind( il2::gc_disable, "il2cpp_gc_disable" );
    bind( il2::gc_enable, "il2cpp_gc_enable" );

    // Optional: only the recon pass needs the heap walker.
    bind( il2::gc_foreach_heap, "il2cpp_gc_foreach_heap" );

    g_ready = ok;
    return ok;
}