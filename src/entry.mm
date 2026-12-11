// Entry point. Nothing here may run before Unity exists: the whole dylib is
// loaded by dyld at process start, while UnityFramework comes up a second
// later and il2cpp only after that.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#include <chrono>
#include <cstdio>
#include <thread>

#include "api.h"
#include "esp.h"
#include "overlay.h"
#include "unity.h"

namespace
{
    // Polls until il2cpp answers and a main camera exists, then hands over to
    // the main thread. A camera means the game scene is really up, which is
    // also when UnityEngine.Object lookups start returning anything.
    void wait_for_unity( )
    {
        const auto deadline = std::chrono::steady_clock::now( ) + std::chrono::seconds( 90 );
        bool started = false;

        while ( std::chrono::steady_clock::now( ) < deadline )
        {
            if ( il2_setup( ) )
            {
                Il2CppDomain* domain = il2::domain_get( );
                if ( domain )
                {
                    void* thread = il2::thread_attach ? il2::thread_attach( domain ) : nullptr;
                    const bool camera = unity::main_camera( ) != nullptr;
                    if ( thread && il2::thread_detach )
                        il2::thread_detach( thread );

                    if ( camera )
                    {
                        started = true;
                        break;
                    }
                }
            }

            std::this_thread::sleep_for( std::chrono::milliseconds( 400 ) );
        }

        dispatch_async( dispatch_get_main_queue( ), ^{
            overlay_start( );

            // Give the game a few seconds to spawn, then write the recon file
            // once. It is the only thing needed to finish the ESP if the
            // automatic class detection misses.
            dispatch_after( dispatch_time( DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC ),
                            dispatch_get_main_queue( ), ^{
                Esp::shared( ).resolve( );
                Esp::shared( ).dump_recon( );
            } );
        } );

        (void)started;
    }
}

__attribute__( ( constructor ) ) static void bpm_esp_init( )
{
    static bool once = false;
    if ( once )
        return;
    once = true;

    std::thread( wait_for_unity ).detach( );
}