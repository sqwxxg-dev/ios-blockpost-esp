#include "esp.h"

#include <cstdio>
#include <cstring>
#include <ctime>
#include <sys/stat.h>

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

namespace
{
    double now_seconds( )
    {
        return static_cast< double >( clock_gettime_nsec_np( CLOCK_UPTIME_RAW ) ) / 1e9;
    }

    bool has_word( const std::string& haystack, const char* needle )
    {
        std::string lowered;
        lowered.reserve( haystack.size( ) );
        for ( char c : haystack )
            lowered.push_back( c >= 'A' && c <= 'Z' ? static_cast< char >( c + 32 ) : c );

        std::string wanted;
        for ( const char* p = needle; *p; ++p )
            wanted.push_back( *p >= 'A' && *p <= 'Z' ? static_cast< char >( *p + 32 ) : *p );

        return lowered.find( wanted ) != std::string::npos;
    }

    bool is_monobehaviour( Il2CppClass* klass )
    {
        // Four levels is enough for the game's own class hierarchies and keeps
        // a runaway parent chain from spinning forever on a corrupt type.
        Il2CppClass* current = klass;
        for ( int depth = 0; current && depth < 8; ++depth )
        {
            const char* name = il2::class_get_name( current );
            if ( name && strcmp( name, "MonoBehaviour" ) == 0 )
                return true;
            current = il2::class_get_parent( current );
        }
        return false;
    }

    bool has_health_field( Il2CppClass* klass )
    {
        return unity::find_field( klass, "health" ) != nullptr ||
               unity::find_field( klass, "hp" ) != nullptr;
    }

    bool name_looks_like_entity( const std::string& name )
    {
        static const char* const words[ ] = {
            "bot", "player", "unit", "character", "soldier", "entity", "pawn",
            "actor", "fighter", "marine", "zombie", "npc", "humanoid",
        };
        for ( const char* word : words )
            if ( has_word( name, word ) )
                return true;
        return false;
    }

    bool name_looks_like_ui( const std::string& name )
    {
        static const char* const words[ ] = {
            "spawner", "manager", "settings", "config", "hud", "widget", "panel",
            "controller", "camera", "input", "audio", "loader", "service",
        };
        for ( const char* word : words )
            if ( has_word( name, word ) )
                return true;
        return false;
    }

    Il2CppArray* find_objects_of_type( Il2CppClass* klass, const MethodInfo* method )
    {
        if ( !klass || !method )
            return nullptr;

        Il2CppObject* type = il2::type_get_object( il2::class_get_type( klass ) );
        if ( !type )
            return nullptr;

        void* arguments[ 1 ] = { type };
        Il2CppException* exception = nullptr;
        Il2CppObject* result = il2::runtime_invoke( method, nullptr, arguments, &exception );
        if ( exception || !result )
            return nullptr;
        return reinterpret_cast< Il2CppArray* >( result );
    }

    Il2CppObject* invoke_object( const MethodInfo* method, Il2CppObject* self )
    {
        if ( !method || !self )
            return nullptr;
        Il2CppException* exception = nullptr;
        Il2CppObject* result = il2::runtime_invoke( method, self, nullptr, &exception );
        return exception ? nullptr : result;
    }

    bool invoke_vec3( const MethodInfo* method, Il2CppObject* self, Vec3& out )
    {
        if ( !method || !self )
            return false;
        Il2CppException* exception = nullptr;
        Il2CppObject* result = il2::runtime_invoke( method, self, nullptr, &exception );
        if ( exception || !result )
            return false;
        out = *reinterpret_cast< const Vec3* >( il2::object_unbox( result ) );
        return true;
    }

    std::string documents_path( const char* file )
    {
        const char* home = getenv( "HOME" );
        if ( !home )
            return "";
        char buffer[ 512 ];
        snprintf( buffer, sizeof( buffer ), "%s/Documents/%s", home, file );
        return buffer;
    }

    Il2CppObject* g_component_get_transform_self = nullptr;
    const MethodInfo* g_get_transform = nullptr;
    const MethodInfo* g_get_position = nullptr;
}

Esp& Esp::shared( )
{
    static Esp instance;
    return instance;
}

void Esp::resolve( )
{
    last_resolve_ = now_seconds( );

    if ( !il2_setup( ) )
    {
        status_ = "il2cpp not ready";
        return;
    }

    candidate_classes_.clear( );
    candidate_names_.clear( );
    candidate_counts_.clear( );

    if ( !object_class_ )
        object_class_ = unity::find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Object" );
    if ( object_class_ && !find_objects_method_ )
        find_objects_method_ = unity::find_method( object_class_, "FindObjectsOfType", 1 );
    if ( !find_objects_method_ )
    {
        status_ = "FindObjectsOfType(Type) is not exported";
        return;
    }

    if ( !g_get_transform )
    {
        Il2CppClass* component = unity::find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Component" );
        if ( component )
            g_get_transform = unity::find_method( component, "get_transform", 0 );
    }
    if ( !g_get_position )
    {
        Il2CppClass* transform = unity::find_class( "UnityEngine.CoreModule.dll", "UnityEngine", "Transform" );
        if ( transform )
            g_get_position = unity::find_method( transform, "get_position", 0 );
    }

    Il2CppImage* image = unity::find_image( "Assembly-CSharp.dll" );
    if ( !image )
    {
        status_ = "Assembly-CSharp not found";
        return;
    }

    const size_t class_count = il2::image_get_class_count( image );
    for ( size_t i = 0; i < class_count; ++i )
    {
        Il2CppClass* klass = il2::image_get_class( image, i );
        if ( !klass || !is_monobehaviour( klass ) )
            continue;

        const std::string name = unity::class_name( klass );
        if ( name.empty( ) )
            continue;

        const bool by_name = name_looks_like_entity( name ) && !name_looks_like_ui( name );
        const bool by_health = has_health_field( klass );
        if ( !by_name && !by_health )
            continue;

        candidate_classes_.push_back( klass );
        candidate_names_.push_back( name );

        Il2CppArray* objects = find_objects_of_type( klass, find_objects_method_ );
        const size_t count = objects ? il2::array_length( objects ) : 0;
        candidate_counts_.push_back( std::to_string( count ) );
    }

    std::string summary;
    for ( size_t i = 0; i < candidate_names_.size( ); ++i )
    {
        if ( i )
            summary += "  ";
        summary += candidate_names_[ i ] + ":" + candidate_counts_[ i ];
    }
    status_ = candidate_names_.empty( ) ? "no candidates" : summary;

    last_resolve_ = now_seconds( );
    last_refresh_ = 0.0;
}

void Esp::refresh_metadata( EspEntity& entity )
{
    entity.has_health = false;

    // Health: a getter first (it may apply modifiers), a raw field second.
    Il2CppClass* klass = entity.klass;
    static const char* const health_getters[ ] = { "get_Health", "get_health", "get_HP", "get_Hp" };
    for ( const char* name : health_getters )
    {
        const MethodInfo* getter = unity::find_method( klass, name, 0 );
        if ( !getter )
            continue;
        Il2CppException* exception = nullptr;
        Il2CppObject* value = il2::runtime_invoke( getter, entity.object, nullptr, &exception );
        if ( exception || !value )
            continue;
        entity.health = *reinterpret_cast< float* >( il2::object_unbox( value ) );
        entity.has_health = true;
        break;
    }

    if ( !entity.has_health )
    {
        if ( Il2CppField* field = unity::find_field( klass, "health" ) )
        {
            const char* type = il2::type_get_name ? il2::type_get_name( il2::field_get_type( field ) ) : nullptr;
            if ( type && strstr( type, "Int" ) )
            {
                int32_t raw = 0;
                il2::field_get_value( entity.object, field, &raw );
                entity.health = static_cast< float >( raw );
            }
            else
            {
                il2::field_get_value( entity.object, field, &entity.health );
            }
            entity.has_health = entity.health > 0.0f;
        }
    }

    // Name: nick/name/login, getter or field, whatever exists.
    static const char* const name_fields[ ] = { "nickname", "nick", "name", "login" };
    for ( const char* needle : name_fields )
    {
        if ( Il2CppField* field = unity::find_field( klass, needle ) )
        {
            Il2CppObject* value = nullptr;
            il2::field_get_value( entity.object, field, &value );
            if ( value )
            {
                entity.name = unity::read_string( value );
                if ( !entity.name.empty( ) )
                    return;
            }
        }
    }

    static const char* const name_getters[ ] = { "get_NickName", "get_Nickname", "get_PlayerName", "get_Name" };
    for ( const char* name : name_getters )
    {
        const MethodInfo* getter = unity::find_method( klass, name, 0 );
        if ( !getter )
            continue;
        Il2CppObject* value = invoke_object( getter, entity.object );
        if ( value )
        {
            entity.name = unity::read_string( value );
            if ( !entity.name.empty( ) )
                return;
        }
    }
}

void Esp::refresh_entities( )
{
    entities_.clear( );

    for ( Il2CppClass* klass : candidate_classes_ )
    {
        Il2CppArray* objects = find_objects_of_type( klass, find_objects_method_ );
        if ( !objects )
            continue;

        const size_t count = il2::array_length( objects );
        Il2CppObject** data = reinterpret_cast< Il2CppObject** >(
            reinterpret_cast< Il2CppArrayLayout* >( objects ) + 1 );

        for ( size_t i = 0; i < count && entities_.size( ) < 160; ++i )
        {
            Il2CppObject* object = data[ i ];
            if ( !object )
                continue;

            EspEntity entity;
            entity.object = object;
            entity.klass = il2::object_get_class( object );
            entity.is_bot = has_word( unity::class_name( entity.klass ), "bot" );

            entity.transform = invoke_object( g_get_transform, object );
            if ( !entity.transform )
                continue;

            refresh_metadata( entity );
            if ( entity.name.empty( ) )
                entity.name = unity::class_name( entity.klass );

            entities_.push_back( std::move( entity ) );
        }
    }

    last_refresh_ = now_seconds( );
}

void Esp::project( EspEntity& entity )
{
    entity.on_screen = false;
    if ( !entity.transform )
        return;

    Vec3 feet;
    if ( !invoke_vec3( g_get_position, entity.transform, feet ) )
        return;

    // A head offset of 1.75 m is good enough for a box; the exact height of a
    // model is not something the metadata exposes cheaply.
    Vec3 head = feet;
    head.y += 1.75f;

    float feet_x = 0.0f;
    float feet_y = 0.0f;
    float head_x = 0.0f;
    float head_y = 0.0f;
    if ( !unity::world_to_screen( feet, feet_x, feet_y ) ||
         !unity::world_to_screen( head, head_x, head_y ) )
        return;

    const float scale = unity::screen_scale( );
    const float screen_height = [ UIScreen mainScreen ].bounds.size.height * scale;

    entity.feet_x = feet_x / scale;
    entity.feet_y = ( screen_height - feet_y ) / scale;
    entity.head_x = head_x / scale;
    entity.head_y = ( screen_height - head_y ) / scale;
    entity.position = feet;
    entity.distance = camera_valid_ ? unity::distance( camera_position_, feet ) : 0.0f;
    entity.on_screen = true;
}

void Esp::tick( )
{
    const double now = now_seconds( );

    // Resolving every frame while no class matches would put the whole domain
    // walk on the frame budget; a four-second retry is enough for the player
    // object to appear after a match starts.
    if ( now - last_resolve_ > 30.0 || ( candidate_classes_.empty( ) && now - last_resolve_ > 4.0 ) )
        resolve( );

    if ( now - last_refresh_ > 1.5 || entities_.empty( ) )
        refresh_entities( );

    camera_valid_ = unity::camera_position( camera_position_ );

    for ( EspEntity& entity : entities_ )
        project( entity );
}

std::string Esp::dump_recon( )
{
    const std::string path = documents_path( "bpm_recon.txt" );
    if ( path.empty( ) )
        return "";

    FILE* file = fopen( path.c_str( ), "w" );
    if ( !file )
        return "";

    fprintf( file, "# Blockpost ESP recon\n" );
    fprintf( file, "# generated %ld\n\n", static_cast< long >( time( nullptr ) ) );

    Il2CppDomain* domain = il2::domain_get( );
    size_t assembly_count = 0;
    const Il2CppAssembly** assemblies = domain ? il2::domain_get_assemblies( domain, &assembly_count ) : nullptr;
    if ( assemblies )
    {
        fprintf( file, "## assemblies\n" );
        for ( size_t i = 0; i < assembly_count; ++i )
        {
            Il2CppImage* image = il2::assembly_get_image( assemblies[ i ] );
            if ( image && il2::image_get_name( image ) )
                fprintf( file, "  %s\n", il2::image_get_name( image ) );
        }
        fprintf( file, "\n" );
    }

    Il2CppImage* image = unity::find_image( "Assembly-CSharp.dll" );
    const size_t class_count = image ? il2::image_get_class_count( image ) : 0;

    fprintf( file, "## candidate classes (%zu of %zu)\n", candidate_classes_.size( ), class_count );
    for ( size_t i = 0; i < candidate_classes_.size( ); ++i )
        fprintf( file, "  %s  live=%s\n", candidate_names_[ i ].c_str( ), candidate_counts_[ i ].c_str( ) );

    fprintf( file, "\n## every class with a health-like member\n" );
    for ( size_t i = 0; i < class_count; ++i )
    {
        Il2CppClass* klass = il2::image_get_class( image, i );
        if ( !klass || !is_monobehaviour( klass ) )
            continue;
        if ( !has_health_field( klass ) )
            continue;

        const std::string name = unity::class_name( klass );
        Il2CppClass* parent = il2::class_get_parent( klass );
        fprintf( file, "\n[%s] : %s\n", name.c_str( ),
                 parent ? il2::class_get_name( parent ) : "?" );

        void* iterator = nullptr;
        while ( Il2CppField* field = il2::class_get_fields( klass, &iterator ) )
        {
            if ( il2::field_is_literal && il2::field_is_literal( field ) )
                continue;
            const char* field_name = il2::field_get_name( field );
            const Il2CppType* field_type = il2::field_get_type( field );
            const char* type = field_type && il2::type_get_name ? il2::type_get_name( field_type ) : "?";
            fprintf( file, "  f %-28s %-24s 0x%zx\n", field_name ? field_name : "?",
                     type ? type : "?", il2::field_get_offset( field ) );
        }

        void* method_iterator = nullptr;
        while ( const MethodInfo* method = il2::class_get_methods( klass, &method_iterator ) )
        {
            const char* method_name = il2::method_get_name( method );
            if ( !method_name )
                continue;
            const char* prefix = strncmp( method_name, "get_", 4 ) == 0 ? "  p " : "  m ";
            fprintf( file, "%s%s/%u\n", prefix, method_name, il2::method_get_param_count( method ) );
        }
    }

    fclose( file );
    return path;
}