#import <Foundation/Foundation.h>

@interface YouLyPlusManager : NSObject
+ (instancetype)sharedManager;
- (void)fetchLyricsForTitle:(NSString *)title 
                     artist:(NSString *)artist 
                      album:(NSString *)album 
                   duration:(float)duration 
                 completion:(void(^)(NSArray *lines, NSString *source))completion;
@end