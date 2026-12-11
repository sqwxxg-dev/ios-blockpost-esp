#pragma once

// Creates the transparent window, the ESP canvas and the ImGui menu.
// Must be called on the main thread, after Unity has created its own windows.
void overlay_start( );