#pragma once

#include "unity.h"

#include <string>
#include <vector>

struct EspEntity
{
    Il2CppObject* object = nullptr;
    Il2CppObject* transform = nullptr;
    Il2CppClass* klass = nullptr;

    Vec3 position { };
    float distance = 0.0f;

    float health = 0.0f;
    bool has_health = false;

    std::string name;
    bool is_bot = false;

    // Filled by Esp::project() every frame.
    bool on_screen = false;
    float head_x = 0.0f;
    float head_y = 0.0f;
    float feet_x = 0.0f;
    float feet_y = 0.0f;
};

struct EspOptions
{
    bool enabled = true;
    bool boxes = true;
    bool names = true;
    bool health = true;
    bool distance = true;
    bool bots_only = false;

    // Screen recording and screenshots. The canvas lives in a secure text
    // field, which the window server refuses to capture; if that container is
    // unavailable the canvas hides itself while the screen is being recorded.
    bool secure_layer = true;
    bool hide_on_capture = true;
};

class Esp
{
public:
    static Esp& shared( );

    EspOptions options;

    // Called once the game is running. Locates the camera and the classes that
    // look like player entities; safe to call again to re-resolve.
    void resolve( );

    // Per frame: refresh entity pointers on a timer, then project positions.
    void tick( );

    const std::vector< EspEntity >& entities( ) const { return entities_; }
    const std::vector< std::string >& candidates( ) const { return candidate_names_; }
    std::string status( ) const { return status_; }

    // Writes a report with the resolved classes, their fields and live counts
    // to Documents/bpm_recon.txt. Returns the path.
    std::string dump_recon( );

private:
    void refresh_entities( );
    void refresh_metadata( EspEntity& entity );
    void project( EspEntity& entity );

    std::vector< EspEntity > entities_;
    std::vector< Il2CppClass* > candidate_classes_;
    std::vector< std::string > candidate_names_;
    std::vector< std::string > candidate_counts_;
    std::string status_;

    Il2CppClass* object_class_ = nullptr;
    const MethodInfo* find_objects_method_ = nullptr;

    Vec3 camera_position_ { };
    bool camera_valid_ = false;

    double last_refresh_ = 0.0;
    double last_resolve_ = 0.0;
};