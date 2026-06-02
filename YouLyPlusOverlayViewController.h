#import <UIKit/UIKit.h>

@interface YouLyPlusOverlayViewController : UIViewController
- (void)loadLyrics:(NSArray *)lines;
- (void)showNoLyrics;
- (void)toggleVisibility;
@end