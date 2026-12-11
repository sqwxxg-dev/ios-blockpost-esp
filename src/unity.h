#pragma once

#include "api.h"

#include <string>

struct Vec3
{
    float x = 0.0f;
    float y = 0.0f;
    float z = 0.0f;
};

namespace unity
{
// Images and classes.
Il2CppImage* find_image( const char* name );
Il2CppClass* find_class( const char* image, const char* name_space, const char* name );

std::string class_name( Il2CppClass* klass );
std::string image_name( Il2CppClass* klass );

// Written in case the class names ever move: a class is found by walking every
// image rather than by guessing the assembly it lives in.
Il2CppClass* find_class_anywhere( const char* name );

// Fields and methods.
Il2CppField* find_field( Il2CppClass* klass, const char* needle );
const MethodInfo* find_method( Il2CppClass* klass, const char* name, int argc );

template < typename T >
bool read_field( Il2CppObject* object, Il2CppField* field, T& out )
{
    if ( !object || !field )
        return false;
    il2::field_get_value( object, field, &out );
    return true;
}

std::string read_string( Il2CppObject* object );

// UnityEngine.Camera plumbing.
Il2CppObject* main_camera( );
bool camera_position( Vec3& out );
bool world_to_screen( const Vec3& world, float& out_x, float& out_y );

// Points, not pixels: the overlay draws in UIKit coordinates.
float screen_scale( );
void screen_size( float& width, float& height );

// Distance between two world points.
float distance( const Vec3& a, const Vec3& b );
} // namespace unity