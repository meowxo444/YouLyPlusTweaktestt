#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import "YouLyPlusManager.h"
#import "YouLyPlusOverlayViewController.h"

// Global state for 60fps sync and seeking
NSTimeInterval ylp_currentTime = 0.0;
__weak AVPlayer *ylp_activePlayer = nil;
BOOL ylp_isPlaying = NO;

static YouLyPlusOverlayViewController *lyricsOverlay = nil;
static UIButton *lyricsFabButton = nil;
static UIWindow *lyricsOverlayWindow = nil;

// ============================================================================
// 1. Hook MPNowPlayingInfoCenter (Universal Song Change Detection)
// ============================================================================
%hook MPNowPlayingInfoCenter

- (void)setNowPlayingInfo:(NSDictionary *)info {
    %orig;
    
    ylp_isPlaying = (info != nil && info[MPMediaItemPropertyTitle] != nil);
    
    // Show/Hide FAB based on playback state
    dispatch_async(dispatch_get_main_queue(), ^{
        if (lyricsFabButton) {
            lyricsFabButton.hidden = !ylp_isPlaying;
            NSLog(@"[YouLy+] FAB visibility updated. Hidden: %d", lyricsFabButton.hidden);
        }
    });

    if (ylp_isPlaying) {
        NSString *title = info[MPMediaItemPropertyTitle];
        NSString *artist = info[MPMediaItemPropertyArtist];
        NSString *album = info[MPMediaItemPropertyAlbumTitle];
        NSNumber *duration = info[MPMediaItemPropertyPlaybackDuration];
        
        NSLog(@"[YouLy+] 🎵 Song Changed: %@ - %@", artist, title);
        
        [[YouLyPlusManager sharedManager] fetchLyricsForTitle:title 
                                                       artist:artist 
                                                        album:album ?: @"" 
                                                     duration:duration.floatValue 
                                                   completion:^(NSArray *lines, NSString *source) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (lines.count > 0) {
                    NSLog(@"[YouLy+] ✅ Loaded lyrics from %@", source);
                    [lyricsOverlay loadLyrics:lines];
                } else {
                    NSLog(@"[YouLy+] ⚠️ No lyrics found.");
                    [lyricsOverlay showNoLyrics];
                }
            });
        }];
    }
}
%end

// ============================================================================
// 2. Hook AVPlayer (Frame-Perfect Sync & Seek Capability)
// ============================================================================
%hook AVPlayer

- (CMTime)currentTime {
    CMTime time = %orig;
    if (CMTIME_IS_VALID(time)) {
        ylp_currentTime = CMTimeGetSeconds(time);
        ylp_activePlayer = self; // Store weak reference for tap-to-seek
    }
    return time;
}
%end

// ============================================================================
// 3. Inject Overlay Window & Lyrics Button (FAB)
// ============================================================================
%hook UIApplication

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    BOOL orig = %orig;
    
    [YouLyPlusManager sharedManager];
    
    // 1. Create Dedicated Overlay Window (Survives TIDAL SwiftUI teardowns)
    lyricsOverlayWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    lyricsOverlayWindow.windowLevel = UIWindowLevelAlert + 1; // Renders ABOVE TIDAL
    lyricsOverlayWindow.hidden = NO;
    lyricsOverlayWindow.userInteractionEnabled = YES; // CRITICAL: Allow touches
    lyricsOverlayWindow.backgroundColor = [UIColor clearColor];
    
    lyricsOverlay = [[YouLyPlusOverlayViewController alloc] init];
    lyricsOverlayWindow.rootViewController = lyricsOverlay;
    self.ylp_overlayWindow = lyricsOverlayWindow;
    
    // 2. Create the Lyrics Floating Action Button (FAB)
    lyricsFabButton = [UIButton buttonWithType:UIButtonTypeCustom];
    
    // Calculate safe area dynamically
    UIWindow *keyWindow = application.windows.firstObject;
    CGFloat safeBottom = keyWindow.safeAreaInsets.bottom > 0 ? keyWindow.safeAreaInsets.bottom : 34.0;
    
    lyricsFabButton.frame = CGRectMake([UIScreen mainScreen].bounds.size.width - 70, 
                                       [UIScreen mainScreen].bounds.size.height - 140 - safeBottom, 
                                       56, 56);
    lyricsFabButton.hidden = YES; // Hidden until music plays
    lyricsFabButton.userInteractionEnabled = YES; // CRITICAL: Ensure button accepts touches
    
    // Native iOS Blur Effect
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    blurView.frame = lyricsFabButton.bounds;
    blurView.layer.cornerRadius = 28;
    blurView.clipsToBounds = YES;
    [lyricsFabButton insertSubview:blurView atIndex:0];
    
    // Styling
    lyricsFabButton.layer.borderWidth = 1;
    lyricsFabButton.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.2].CGColor;
    lyricsFabButton.layer.shadowColor = [UIColor blackColor].CGColor;
    lyricsFabButton.layer.shadowOffset = CGSizeMake(0, 6);
    lyricsFabButton.layer.shadowRadius = 12;
    lyricsFabButton.layer.shadowOpacity = 0.5;
    
    // Icon: Native SF Symbol
    UIImage *icon = [UIImage systemImageNamed:@"music.note.list"];
    [lyricsFabButton setImage:icon forState:UIControlStateNormal];
    lyricsFabButton.tintColor = [UIColor whiteColor];
    lyricsFabButton.imageEdgeInsets = UIEdgeInsetsMake(16, 16, 16, 16);
    
    // Action: Hooked to this UIApplication instance
    [lyricsFabButton addTarget:self action:@selector(ylp_toggleLyricsOverlay) forControlEvents:UIControlEventTouchUpInside];
    
    // CRITICAL FIX: Add FAB to the OVERLAY WINDOW, not the main window.
    // This guarantees TIDAL's views cannot swallow the touch.
    [lyricsOverlayWindow addSubview:lyricsFabButton];
    [lyricsOverlayWindow bringSubviewToFront:lyricsFabButton];
    
    NSLog(@"[YouLy+] YouLyPlus initialized successfully. Overlay window level: %f", lyricsOverlayWindow.windowLevel);
    
    return orig;
}

%new
- (void)ylp_toggleLyricsOverlay {
    NSLog(@"[YouLy+] 🎵 FAB Tapped! lyricsOverlay exists: %@", lyricsOverlay ? @"YES" : @"NO");
    
    if (lyricsOverlay) {
        [lyricsOverlay toggleVisibility];
    } else {
        NSLog(@"[YouLy+] ⚠️ lyricsOverlay was nil. Re-initializing...");
        lyricsOverlay = [[YouLyPlusOverlayViewController alloc] init];
        lyricsOverlayWindow.rootViewController = lyricsOverlay;
        [lyricsOverlay toggleVisibility];
    }
}

%end

// Associated object to store the overlay window safely
static char kOverlayWindowKey;
@interface UIApplication (YouLyPlus)
@property (nonatomic, strong) UIWindow *ylp_overlayWindow;
@end
@implementation UIApplication (YouLyPlus)
- (UIWindow *)ylp_overlayWindow { return objc_getAssociatedObject(self, &kOverlayWindowKey); }
- (void)setYlp_overlayWindow:(UIWindow *)window { objc_setAssociatedObject(self, &kOverlayWindowKey, window, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
@end