#include "unity.h"

#include <CoreFoundation/CoreFoundation.h>

#include <cmath>
#include <cstring>
#include <vector>

#import <UIKit/UIKit.h>

namespace
{
    char lower( char c )
    {
        return c >= 'A' && c <= 'Z' ? static_cast< char >( c + 32 ) : c;
    }

    bool equals_ignore_case( const char* a, const char* b )
    {
        if ( !a || !b )
            return false;
        while ( *a && *b )
        {
            if ( lower( *a ) != lower( *b ) )
                return false;
            ++a;
            ++b;
        }
        return *a == *b;
    }

    bool starts_with_ignore_case( const char* haystack, const char* needle )
    {
        for ( size_t i = 0; needle[ i ]; ++i )
        {
            if ( !haystack[ i ] || lower( haystack[ i ] ) != lower( needle[ i ] ) )
                return false;
        }
        return true;
    }

    bool contains_ignore_case( const char* haystack, const char* needle )
    {
        if ( !haystack || !needle || !*needle )
            return false;
        for ( const char* p = haystack; *p; ++p )
        {
            if ( starts_with_ignore_case( p, needle ) )
                return true;
        }
        return false;
    }

    Il2CppClass* g_camera_class = nullptr;
    const MethodInfo* g_camera_main = nullptr;
    const MethodInfo* g_world_to_screen = nullptr;

    // Camera.main walks the scene, and the ESP asks for it once per projected
    // point. A short-lived cache turns hundreds of lookups per frame into one.
    Il2CppObject* g_camera = nullptr;
    CFAbsoluteTime g_camera_at = 0.0;
    const CFTimeInterval camera_cache_seconds = 0.75;
}

namespace unity
{
    Il2CppImage* find_image( const char* name )
    {
        Il2CppDomain* domain = il2::domain_get( );
        if ( !domain )
            return nullptr;

        size_t count = 0;
        const Il2CppAssembly** assemblies = il2::domain_get_assemblies( domain, &count );
        if ( !assemblies )
            return nullptr;

        for ( size_t i = 0; i < count; ++i )
        {
            Il2CppImage* image = il2::assembly_get_image( assemblies[ i ] );
            if ( !image )
                continue;
            const char* image_name_value = il2::image_get_name( image );
            if ( image_name_value && equals_ignore_case( image_name_value, name ) )
                return image;
        }
        return nullptr;
    }

    Il2CppClass* find_class( const char* image_name_const, const char* name_space, const char* name )
    {
        Il2CppImage* image = find_image( image_name_const );
        if ( !image )
            return nullptr;
        return il2::class_from_name( image, name_space, name );
    }

    std::string class_name( Il2CppClass* klass )
    {
        if ( !klass )
            return "";
        const char* value = il2::class_get_name( klass );
        return value ? value : "";
    }

    std::string image_name( Il2CppClass* klass )
    {
        if ( !klass || !il2::class_get_image )
            return "";
        Il2CppImage* image = il2::class_get_image( klass );
        if ( !image )
            return "";
        const char* value = il2::image_get_name( image );
        return value ? value : "";
    }

    Il2CppClass* find_class_anywhere( const char* name )
    {
        Il2CppDomain* domain = il2::domain_get( );
        if ( !domain )
            return nullptr;

        size_t count = 0;
        const Il2CppAssembly** assemblies = il2::domain_get_assemblies( domain, &count );
        if ( !assemblies )
            return nullptr;

        for ( size_t i = 0; i < count; ++i )
        {
            Il2CppImage* image = il2::assembly_get_image( assemblies[ i ] );
            if ( !image )
                continue;

            const size_t classes = il2::image_get_class_count( image );
            for ( size_t c = 0; c < classes; ++c )
            {
                Il2CppClass* klass = il2::image_get_class( image, c );
                if ( !klass )
                    continue;
                const char* candidate = il2::class_get_name( klass );
                if ( candidate && equals_ignore_case( candidate, name ) )
                    return klass;
            }
        }
        return nullptr;
    }

    Il2CppField* find_field( Il2CppClass* klass, const char* needle )
    {
        if ( !klass )
            return nullptr;

        void* iterator = nullptr;
        while ( Il2CppField* field = il2::class_get_fields( klass, &iterator ) )
        {
            if ( il2::field_is_literal && il2::field_is_literal( field ) )
                continue;
            if ( contains_ignore_case( il2::field_get_name( field ), needle ) )
                return field;
        }
        return nullptr;
    }

    const MethodInfo* find_method( Il2CppClass* klass, const char* name, int argc )
    {
        if ( !klass )
            return nullptr;
        return il2::class_get_method_from_name( klass, name, argc );
    }

    std::string read_string( Il2CppObject* object )
    {
        if ( !object )
            return "";

        Il2CppString* string = reinterpret_cast< Il2CppString* >( object );
        const int32_t length = il2::string_length ? il2::string_length( string )
                                                  : reinterpret_cast< Il2CppStringLayout* >( string )->length;
        if ( length <= 0 )
            return "";

        const uint16_t* chars = il2::string_chars ? il2::string_chars( string )
                                                  : reinterpret_cast< Il2CppStringLayout* >( string )->chars;

        // UTF-16 to UTF-8 without pulling in Foundation for every read.
        std::string out;
        out.reserve( static_cast< size_t >( length ) );
        for ( int32_t i = 0; i < length; ++i )
        {
            uint32_t code = chars[ i ];
            if ( code >= 0xD800 && code <= 0xDBFF && i + 1 < length )
            {
                const uint32_t low = chars[ i + 1 ];
                if ( low >= 0xDC00 && low <= 0xDFFF )
                {
                    code = 0x10000 + ( ( code - 0xD800 ) << 10 ) + ( low - 0xDC00 );
                    ++i;
                }
            }

            if ( code < 0x80 )
            {
                out.push_back( static_cast< char >( code ) );
            }
            else if ( code < 0x800 )
            {
                out.push_back( static_cast< char >( 0xC0 | ( code >> 6 ) ) );
                out.push_back( static_cast< char >( 0x80 | ( code & 0x3F ) ) );
            }
            else if ( code < 0x10000 )
            {
                out.push_back( static_cast< char >( 0xE0 | ( code >> 12 ) ) );
                out.push_back( static_cast< char >( 0x80 | ( ( code >> 6 ) & 0x3F ) ) );
                out.push_back( static_cast< char >( 0x80 | ( code & 0x3F ) ) );
            }
            else
            {
                out.push_back( static_cast< char >( 0xF0 | ( code >> 18 ) ) );
                out.push_back( static_cast< char >( 0x80 | ( ( code >> 12 ) & 0x3F ) ) );
                out.push_back( static_cast< char >( 0x80 | ( ( code >> 6 ) & 0x3F ) ) );
                out.push_back( static_cast< char >( 0x80 | ( code & 0x3F ) ) );
            }
        }
        return out;
    }

    Il2CppObject* main_camera( )
    {
        const CFAbsoluteTime now = CFAbsoluteTimeGetCurrent( );
        if ( g_camera && now - g_camera_at < camera_cache_seconds )
            return g_camera;

        if ( !g_camera_class )
        {
            g_camera_class = find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Camera" );
            if ( !g_camera_class )
                return nullptr;
            g_camera_main = find_method( g_camera_class, "get_main", 0 );
        }
        if ( !g_camera_main )
            return nullptr;

        Il2CppException* exception = nullptr;
        Il2CppObject* camera = il2::runtime_invoke( g_camera_main, nullptr, nullptr, &exception );
        g_camera = exception ? nullptr : camera;
        g_camera_at = now;
        return g_camera;
    }

    bool camera_position( Vec3& out )
    {
        Il2CppObject* camera = main_camera( );
        if ( !camera )
            return false;

        static const MethodInfo* get_transform_method = nullptr;
        static const MethodInfo* get_position_method = nullptr;

        if ( !get_transform_method )
        {
            Il2CppClass* component = find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Component" );
            if ( component )
                get_transform_method = find_method( component, "get_transform", 0 );
        }
        if ( !get_position_method )
        {
            Il2CppClass* transform = find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Transform" );
            if ( transform )
                get_position_method = find_method( transform, "get_position", 0 );
        }
        if ( !get_transform_method || !get_position_method )
            return false;

        Il2CppException* exception = nullptr;
        Il2CppObject* transform =
            il2::runtime_invoke( get_transform_method, camera, nullptr, &exception );
        if ( exception || !transform )
            return false;

        Il2CppObject* position =
            il2::runtime_invoke( get_position_method, transform, nullptr, &exception );
        if ( exception || !position )
            return false;

        out = *reinterpret_cast< const Vec3* >( il2::object_unbox( position ) );
        return true;
    }

    bool world_to_screen( const Vec3& world, float& out_x, float& out_y )
    {
        Il2CppObject* camera = main_camera( );
        if ( !camera )
            return false;

        if ( !g_world_to_screen )
        {
            if ( !g_camera_class )
                return false;
            g_world_to_screen = find_method( g_camera_class, "WorldToScreenPoint", 1 );
            if ( !g_world_to_screen )
                return false;
        }

        Vec3 argument = world;
        void* arguments[ 1 ] = { &argument };
        Il2CppException* exception = nullptr;
        Il2CppObject* result = il2::runtime_invoke( g_world_to_screen, camera, arguments, &exception );
        if ( exception || !result )
            return false;

        const Vec3* screen = reinterpret_cast< const Vec3* >( il2::object_unbox( result ) );
        if ( screen->z < 0.0f )
            return false;

        out_x = screen->x;
        out_y = screen->y;
        return true;
    }

    float screen_scale( )
    {
        return static_cast< float >( [ UIScreen mainScreen ].scale );
    }

    void screen_size( float& width, float& height )
    {
        CGSize size = [ UIScreen mainScreen ].bounds.size;
        width = static_cast< float >( size.width );
        height = static_cast< float >( size.height );
    }

    float distance( const Vec3& a, const Vec3& b )
    {
        const float dx = a.x - b.x;
        const float dy = a.y - b.y;
        const float dz = a.z - b.z;
        return sqrtf( dx * dx + dy * dy + dz * dz );
    }
} // namespace unity