#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>

#include "esp.h"
#include "overlay.h"

#include "imgui.h"
#include "imgui_impl_metal.h"
#include "Honkai.h"

#include <cstdio>
#include <string>

// ---------------------------------------------------------------------------
// ESP canvas
// ---------------------------------------------------------------------------
//
// A transparent view on top of the game. Drawing with CoreGraphics rather than
// Metal keeps the ESP independent from the game's renderer: there is no hook,
// so a Unity update cannot break it, and the view composes with any Metal
// command buffer the game uses.

@interface EspCanvasView : UIView
@property (nonatomic, strong) CADisplayLink* link;
@end

@implementation EspCanvasView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [ super initWithFrame: frame ];
    if ( !self )
        return nil;

    self.backgroundColor = [ UIColor clearColor ];
    self.opaque = NO;
    self.userInteractionEnabled = NO;

    _link = [ CADisplayLink displayLinkWithTarget: self selector: @selector( step: ) ];
    [ _link addToRunLoop: [ NSRunLoop mainRunLoop ] forMode: NSRunLoopCommonModes ];
    return self;
}

- (void)step:(CADisplayLink*)link
{
    Esp::shared( ).tick( );
    [ self setNeedsDisplay ];
}

- (void)drawRect:(CGRect)rect
{
    Esp& esp = Esp::shared( );
    const EspOptions& options = esp.options;

    if ( !options.enabled )
        return;

    // The secure container makes the canvas invisible to ReplayKit and to
    // screenshots. If that container could not be created, the next best thing
    // is to vanish while the screen is being recorded.
    if ( options.hide_on_capture && UIScreen.mainScreen.isCaptured )
        return;

    CGContextRef context = UIGraphicsGetCurrentContext( );
    if ( !context )
        return;

    const CGRect bounds = self.bounds;

    for ( const EspEntity& entity : esp.entities( ) )
    {
        if ( !entity.on_screen )
            continue;
        if ( options.bots_only && !entity.is_bot )
            continue;

        float height = entity.feet_y - entity.head_y;
        if ( height < 6.0f || height > bounds.size.height * 2.0f )
            continue;

        float width = height * 0.52f;
        float left = entity.head_x - width * 0.5f;
        if ( left + width < 0.0f || left > bounds.size.width )
            continue;

        const bool teammate_hint = false;
        UIColor* color = entity.is_bot
                             ? [ UIColor colorWithRed: 1.0 green: 0.82 blue: 0.18 alpha: 1.0 ]
                             : ( teammate_hint
                                     ? [ UIColor colorWithRed: 0.25 green: 1.0 blue: 0.4 alpha: 1.0 ]
                                     : [ UIColor colorWithRed: 1.0 green: 0.24 blue: 0.24 alpha: 1.0 ] );

        if ( options.boxes )
        {
            CGContextSetStrokeColorWithColor( context, color.CGColor );
            CGContextSetLineWidth( context, 1.5f );
            CGContextStrokeRect( context, CGRectMake( left, entity.head_y, width, height ) );
        }

        if ( options.health && entity.has_health )
        {
            const float ratio = fminf( fmaxf( entity.health / 100.0f, 0.0f ), 1.0f );
            const CGFloat bar_x = left - 4.0f;
            CGContextSetFillColorWithColor( context,
                                            [ UIColor colorWithWhite: 0.0 alpha: 0.55 ].CGColor );
            CGContextFillRect( context, CGRectMake( bar_x, entity.head_y, 2.5f, height ) );
            CGContextSetFillColorWithColor(
                context,
                [ UIColor colorWithRed: 1.0 - ratio green: ratio blue: 0.15 alpha: 1.0 ].CGColor );
            CGContextFillRect( context,
                               CGRectMake( bar_x, entity.head_y + height * ( 1.0f - ratio ),
                                           2.5f, height * ratio ) );
        }

        if ( options.names && !entity.name.empty( ) )
        {
            NSString* name = [ NSString stringWithUTF8String: entity.name.c_str( ) ];
            NSShadow* shadow = [ NSShadow new ];
            shadow.shadowColor = [ UIColor colorWithWhite: 0.0 alpha: 0.9 ];
            shadow.shadowBlurRadius = 1.5;

            NSDictionary* attributes = @{
                NSFontAttributeName : [ UIFont boldSystemFontOfSize: 10.0 ],
                NSForegroundColorAttributeName : color,
                NSShadowAttributeName : shadow
            };
            CGSize size = [ name sizeWithAttributes: attributes ];
            [ name drawAtPoint: CGPointMake( entity.head_x - size.width * 0.5f,
                                             entity.head_y - size.height - 2.0f )
                withAttributes: attributes ];
        }

        if ( options.distance )
        {
            NSString* distance = [ NSString stringWithFormat: @"%.0f m", entity.distance ];
            NSDictionary* attributes = @{
                NSFontAttributeName : [ UIFont systemFontOfSize: 9.0 ],
                NSForegroundColorAttributeName : [ UIColor colorWithWhite: 1.0 alpha: 0.85 ],
            };
            CGSize size = [ distance sizeWithAttributes: attributes ];
            [ distance drawAtPoint: CGPointMake( entity.head_x - size.width * 0.5f,
                                                 entity.feet_y + 1.0f )
                    withAttributes: attributes ];
        }
    }
}

@end

// ---------------------------------------------------------------------------
// ImGui menu
// ---------------------------------------------------------------------------

@interface MenuViewController : UIViewController <MTKViewDelegate>
@property (nonatomic, strong) id<MTLDevice> device;
@property (nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property (nonatomic, assign) BOOL open;
@end

@implementation MenuViewController

- (instancetype)initWithNibName:(NSString*)nibNameOrNil bundle:(NSBundle*)nibBundleOrNil
{
    self = [ super initWithNibName: nibNameOrNil bundle: nibBundleOrNil ];
    if ( !self )
        return nil;

    _device = MTLCreateSystemDefaultDevice( );
    _commandQueue = [ _device newCommandQueue ];
    if ( !_device )
        return nil;

    IMGUI_CHECKVERSION( );
    ImGui::CreateContext( );
    ImGuiIO& io = ImGui::GetIO( );
    io.IniFilename = nullptr;
    ImGui::StyleColorsDark( );

    ImGuiStyle& style = ImGui::GetStyle( );
    style.WindowRounding = 10.0f;
    style.FrameRounding = 5.0f;
    style.WindowPadding = ImVec2( 12.0f, 12.0f );

    io.Fonts->AddFontFromMemoryCompressedTTF( (void*)Honkai_compressed_data,
                                              Honkai_compressed_size, 34.0f, nullptr,
                                              io.Fonts->GetGlyphRangesDefault( ) );

    ImGui_ImplMetal_Init( _device );
    return self;
}

- (void)loadView
{
    self.view = [ [ MTKView alloc ] initWithFrame: [ UIScreen mainScreen ].bounds ];
}

- (void)viewDidLoad
{
    [ super viewDidLoad ];

    MTKView* view = (MTKView*)self.view;
    view.device = self.device;
    view.delegate = self;
    view.opaque = NO;
    view.backgroundColor = [ UIColor clearColor ];
    view.clearColor = MTLClearColorMake( 0.0, 0.0, 0.0, 0.0 );
    // Touches must reach this view, otherwise ImGui receives nothing while the
    // menu is open. The overlay window accepts touches only in that state.
    view.userInteractionEnabled = YES;
    view.preferredFramesPerSecond = 60;
    view.layer.opaque = NO;
}

- (void)updateIOWithTouchEvent:(UIEvent*)event
{
    UITouch* anyTouch = event.allTouches.anyObject;
    if ( !anyTouch )
        return;

    CGPoint location = [ anyTouch locationInView: self.view ];
    ImGuiIO& io = ImGui::GetIO( );
    io.MousePos = ImVec2( static_cast< float >( location.x ), static_cast< float >( location.y ) );

    bool down = false;
    for ( UITouch* touch in event.allTouches )
    {
        if ( touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled )
        {
            down = true;
            break;
        }
    }
    io.MouseDown[ 0 ] = down;
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
    [ self updateIOWithTouchEvent: event ];
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
    [ self updateIOWithTouchEvent: event ];
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
    [ self updateIOWithTouchEvent: event ];
}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
    [ self updateIOWithTouchEvent: event ];
}

- (void)drawInMTKView:(MTKView*)view
{
    ImGuiIO& io = ImGui::GetIO( );
    io.DisplaySize = ImVec2( static_cast< float >( view.bounds.size.width ),
                             static_cast< float >( view.bounds.size.height ) );
    const CGFloat scale = view.window.screen.scale ?: UIScreen.mainScreen.scale;
    io.DisplayFramebufferScale = ImVec2( static_cast< float >( scale ), static_cast< float >( scale ) );
    io.DeltaTime = 1.0f / 60.0f;

    id<MTLCommandBuffer> command_buffer = [ self.commandQueue commandBuffer ];

    MTLRenderPassDescriptor* descriptor = view.currentRenderPassDescriptor;
    if ( descriptor )
    {
        descriptor.colorAttachments[ 0 ].loadAction = MTLLoadActionClear;
        descriptor.colorAttachments[ 0 ].clearColor = MTLClearColorMake( 0.0, 0.0, 0.0, 0.0 );
        descriptor.colorAttachments[ 0 ].storeAction = MTLStoreActionStore;

        id<MTLRenderCommandEncoder> encoder = [ command_buffer renderCommandEncoderWithDescriptor: descriptor ];

        ImGui_ImplMetal_NewFrame( descriptor );
        ImGui::NewFrame( );

        if ( self.open )
        {
            // The font is generated at 34 px and scaled down for sharp edges on
            // a retina screen.
            ImFont* font = ImGui::GetFont( );
            font->Scale = 15.0f / font->FontSize;

            Esp& esp = Esp::shared( );
            EspOptions& options = esp.options;

            ImGui::SetNextWindowPos(
                ImVec2( ( io.DisplaySize.x - 330.0f ) * 0.5f, ( io.DisplaySize.y - 420.0f ) * 0.5f ),
                ImGuiCond_FirstUseEver );
            ImGui::SetNextWindowSize( ImVec2( 330.0f, 420.0f ), ImGuiCond_FirstUseEver );

            ImGui::Begin( "BLOCKPOST", nullptr, ImGuiWindowFlags_NoCollapse );

            ImGui::TextColored( ImVec4( 0.55f, 0.75f, 1.0f, 1.0f ), "ESP" );
            ImGui::Checkbox( "Enabled", &options.enabled );
            ImGui::Checkbox( "Boxes", &options.boxes );
            ImGui::Checkbox( "Names", &options.names );
            ImGui::Checkbox( "Health", &options.health );
            ImGui::Checkbox( "Distance", &options.distance );
            ImGui::Checkbox( "Bots only", &options.bots_only );

            ImGui::Separator( );
            ImGui::TextColored( ImVec4( 0.55f, 0.75f, 1.0f, 1.0f ), "Capture" );
            ImGui::Checkbox( "Secure layer", &options.secure_layer );
            ImGui::Checkbox( "Hide while recording", &options.hide_on_capture );

            ImGui::Separator( );
            ImGui::TextWrapped( "%s", esp.status( ).c_str( ) );
            ImGui::Text( "window %.0fx%.0f", io.DisplaySize.x, io.DisplaySize.y );

            if ( ImGui::Button( "Dump classes" ) )
            {
                const std::string path = Esp::shared( ).dump_recon( );
                ImGui::OpenPopup( "dumped" );
                if ( !path.empty( ) )
                    ImGui::SetNextWindowSize( ImVec2( 300.0f, 0.0f ) );
            }
            if ( ImGui::BeginPopup( "dumped" ) )
            {
                ImGui::TextWrapped( "Documents/bpm_recon.txt" );
                ImGui::EndPopup( );
            }

            ImGui::End( );
        }

        ImGui::Render( );
        ImGui_ImplMetal_RenderDrawData( ImGui::GetDrawData( ), command_buffer, encoder );

        [ encoder endEncoding ];
        [ command_buffer presentDrawable: view.currentDrawable ];
    }

    [ command_buffer commit ];
}

- (void)mtkView:(MTKView*)view drawableSizeWillChange:(CGSize)size
{
}

@end

// ---------------------------------------------------------------------------
// Overlay controller
// ---------------------------------------------------------------------------

@interface OverlayController : NSObject
@property (nonatomic, strong) UIWindow* window;
@property (nonatomic, strong) EspCanvasView* canvas;
@property (nonatomic, strong) MenuViewController* menu;
@property (nonatomic, strong) UIView* secureField;
@property (nonatomic, strong) NSTimer* optionsTimer;
@property (nonatomic, assign) BOOL menuVisible;
@end

@implementation OverlayController

+ (instancetype)shared
{
    static OverlayController* controller;
    static dispatch_once_t once;
    dispatch_once( &once, ^{
        controller = [ OverlayController new ];
    } );
    return controller;
}

- (UIView*)secure_host:(CGRect)bounds
{
    UITextField* field = [ [ UITextField alloc ] initWithFrame: bounds ];
    field.secureTextEntry = YES;
    field.userInteractionEnabled = NO;
    field.backgroundColor = [ UIColor clearColor ];
    field.text = @"";
    field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    // The private view that actually renders secure content. Its name has been
    // stable for years, but matching on a substring keeps this working if the
    // prefix changes; when nothing matches, the field itself is used and the
    // canvas falls back to hiding while the screen is captured.
    UIView* host = field;
    for ( UIView* subview in field.subviews )
    {
        NSString* name = NSStringFromClass( subview.class );
        if ( [ name containsString: @"Canvas" ] || [ name containsString: @"Layout" ] )
        {
            host = subview;
            break;
        }
    }

    host.frame = bounds;
    host.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    self.canvas.frame = bounds;
    self.canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [ host addSubview: self.canvas ];

    self.secureField = field;
    return field;
}

// The secure container can be switched at runtime from the menu; moving the
// canvas between the window and the text field is cheaper than restarting.
- (void)sync_options:(NSTimer*)timer
{
    if ( !self.window )
        return;

    UIView* root = self.window.rootViewController.view;
    if ( !root )
        return;

    const bool want_secure = Esp::shared( ).options.secure_layer;

    if ( want_secure && !self.secureField )
    {
        UIView* secure = [ self secure_host: root.bounds ];
        [ root addSubview: secure ];
    }
    else if ( !want_secure && self.secureField )
    {
        self.canvas.frame = root.bounds;
        self.canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [ root addSubview: self.canvas ];

        [ self.secureField removeFromSuperview ];
        self.secureField = nil;
    }
}

- (void)start
{
    if ( self.window )
        return;

    CGRect bounds = [ UIScreen mainScreen ].bounds;

    self.window = [ [ UIWindow alloc ] initWithFrame: bounds ];
    self.window.windowLevel = UIWindowLevelAlert + 100;
    self.window.backgroundColor = [ UIColor clearColor ];
    self.window.userInteractionEnabled = NO;

    // A window created after the scene is connected has to join a window scene,
    // otherwise UIKit leaves it hidden.
    if ( @available( iOS 13.0, * ) )
    {
        for ( UIScene* scene in UIApplication.sharedApplication.connectedScenes )
        {
            if ( [ scene isKindOfClass: [ UIWindowScene class ] ] )
            {
                self.window.windowScene = (UIWindowScene*)scene;
                break;
            }
        }
    }

    UIViewController* root = [ UIViewController new ];
    root.view.backgroundColor = [ UIColor clearColor ];
    self.window.rootViewController = root;

    self.canvas = [ [ EspCanvasView alloc ] initWithFrame: bounds ];

    UIView* host = root.view;
    if ( Esp::shared( ).options.secure_layer )
    {
        UIView* secure = [ self secure_host: bounds ];
        [ root.view addSubview: secure ];
        host = root.view;
    }
    else
    {
        [ host addSubview: self.canvas ];
    }

    self.menu = [ [ MenuViewController alloc ] init ];
    self.menu.view.frame = bounds;
    [ self.menu willMoveToParentViewController: root ];
    [ root addChildViewController: self.menu ];
    [ root.view addSubview: self.menu.view ];
    [ self.menu didMoveToParentViewController: root ];

    self.window.hidden = NO;

    [ self install_gestures ];

    self.optionsTimer = [ NSTimer scheduledTimerWithTimeInterval: 0.5
                                                          target: self
                                                        selector: @selector( sync_options: )
                                                        userInfo: nil
                                                         repeats: YES ];
}

- (void)install_gestures
{
    UITapGestureRecognizer* toggle =
        [ [ UITapGestureRecognizer alloc ] initWithTarget: self action: @selector( toggle_menu ) ];
    toggle.numberOfTapsRequired = 2;
    toggle.numberOfTouchesRequired = 3;
    toggle.cancelsTouchesInView = NO;

    UIWindow* key_window = nil;
    for ( UIWindow* window in UIApplication.sharedApplication.windows )
    {
        if ( window != self.window && window.isKeyWindow )
        {
            key_window = window;
            break;
        }
    }

    UIView* target = key_window.rootViewController.view ?: key_window;
    if ( target )
        [ target addGestureRecognizer: toggle ];

    UITapGestureRecognizer* own =
        [ [ UITapGestureRecognizer alloc ] initWithTarget: self action: @selector( toggle_menu ) ];
    own.numberOfTapsRequired = 2;
    own.numberOfTouchesRequired = 3;
    [ self.window.rootViewController.view addGestureRecognizer: own ];
}

- (void)toggle_menu
{
    self.menuVisible = !self.menuVisible;

    self.menu.open = self.menuVisible;
    self.menu.view.userInteractionEnabled = self.menuVisible;
    self.window.userInteractionEnabled = self.menuVisible;

    if ( self.menuVisible )
        ImGui::SetWindowFocus( "BLOCKPOST" );
}

- (void)on_capture_changed:(NSNotification*)notification
{
}

@end

void overlay_start( )
{
    [ [ OverlayController shared ] start ];
}