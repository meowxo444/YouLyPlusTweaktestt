#import "YouLyPlusManager.h"

@interface LyricLine : NSObject
@property (nonatomic, assign) NSTimeInterval startTime;
@property (nonatomic, assign) NSTimeInterval endTime;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) BOOL isGap;
@end

@implementation LyricLine
@end

@interface YouLyPlusManager ()
@property (nonatomic, strong) NSMutableDictionary *cache;
@end

@implementation YouLyPlusManager

+ (instancetype)sharedManager {
    static YouLyPlusManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
        instance.cache = [NSMutableDictionary dictionary];
    });
    return instance;
}

- (void)fetchLyricsForTitle:(NSString *)title 
                     artist:(NSString *)artist 
                      album:(NSString *)album 
                   duration:(float)duration 
                 completion:(void(^)(NSArray *lines, NSString *source))completion {
    
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%@", artist, title];
    if (self.cache[cacheKey]) {
        completion(self.cache[cacheKey], @"Cache");
        return;
    }

    // 1. Primary: LRCLIB
    [self fetchFromLRCLIB:title artist:artist album:album duration:duration completion:^(NSArray *lines, NSString *source) {
        if (lines.count > 0) {
            self.cache[cacheKey] = lines;
            completion(lines, source);
        } else {
            // 2. Fallback: LyricsPlus Mirror
            [self fetchFromLyricsPlus:title artist:artist completion:completion];
        }
    }];
}

- (void)fetchFromLRCLIB:(NSString *)title artist:(NSString *)artist album:(NSString *)album duration:(float)duration completion:(void(^)(NSArray *, NSString *))completion {
    NSCharacterSet *allowed = [NSCharacterSet URLQueryAllowedCharacterSet];
    NSString *urlString = [NSString stringWithFormat:@"https://lrclib.net/api/get?artist_name=%@&track_name=%@&album_name=%@&duration=%f", 
                           [artist stringByAddingPercentEncodingWithAllowedCharacters:allowed],
                           [title stringByAddingPercentEncodingWithAllowedCharacters:allowed],
                           [album stringByAddingPercentEncodingWithAllowedCharacters:allowed],
                           duration];
    
    NSURL *url = [NSURL URLWithString:urlString];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) { completion(@[], @""); return; }
        
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *syncedLyrics = json[@"syncedLyrics"];
        
        if (syncedLyrics && syncedLyrics.length > 0) {
            NSArray *lines = [self parseLRC:syncedLyrics];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(lines, @"LRCLIB"); });
        } else {
            completion(@[], @"");
        }
    }];
    [task resume];
}

- (void)fetchFromLyricsPlus:(NSString *)title artist:(NSString *)artist completion:(void(^)(NSArray *, NSString *))completion {
    NSCharacterSet *allowed = [NSCharacterSet URLQueryAllowedCharacterSet];
    NSString *urlString = [NSString stringWithFormat:@"https://lyricsplus.binimum.org/v2/lyrics/get?title=%@&artist=%@&source=apple,lyricsplus,musixmatch",
                           [title stringByAddingPercentEncodingWithAllowedCharacters:allowed],
                           [artist stringByAddingPercentEncodingWithAllowedCharacters:allowed]];
    
    NSURL *url = [NSURL URLWithString:urlString];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) { completion(@[], @""); return; }
        
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray *lyricsArray = json[@"lyrics"];
        
        if (lyricsArray && lyricsArray.count > 0) {
            NSMutableArray *lines = [NSMutableArray array];
            for (NSDictionary *item in lyricsArray) {
                LyricLine *line = [[LyricLine alloc] init];
                line.text = item[@"text"] ?: @"";
                line.startTime = ([item[@"time"] floatValue]) / 1000.0;
                float dur = ([item[@"duration"] floatValue]) / 1000.0;
                line.endTime = line.startTime + (dur > 0 ? dur : 3.0);
                line.isGap = (line.text.length == 0);
                [lines addObject:line];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(lines, @"LyricsPlus"); });
        } else {
            completion(@[], @"");
        }
    }];
    [task resume];
}

- (NSArray *)parseLRC:(NSString *)lrcString {
    NSMutableArray *lines = [NSMutableArray array];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^\\[(\\d{1,3}):(\\d{2})\\.(\\d{2,3})\\](.*)$" 
                                                                           options:NSRegularExpressionAnchorsMatchLines 
                                                                             error:nil];
    
    NSArray *matches = [regex matchesInString:lrcString options:0 range:NSMakeRange(0, lrcString.length)];
    
    for (NSUInteger i = 0; i < matches.count; i++) {
        NSTextCheckingResult *match = matches[i];
        int minutes = [[lrcString substringWithRange:[match rangeAtIndex:1]] intValue];
        int seconds = [[lrcString substringWithRange:[match rangeAtIndex:2]] intValue];
        NSString *msStr = [lrcString substringWithRange:[match rangeAtIndex:3]];
        int milliseconds = [msStr intValue];
        if (msStr.length == 2) milliseconds *= 10;
        
        NSTimeInterval startTime = (minutes * 60) + seconds + (milliseconds / 1000.0);
        NSString *text = [[lrcString substringWithRange:[match rangeAtIndex:4]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        
        LyricLine *line = [[LyricLine alloc] init];
        line.text = text;
        line.startTime = startTime;
        line.isGap = (text.length == 0 || [text isEqualToString:@"♪"] || [text isEqualToString:@"..."]);
        
        if (i + 1 < matches.count) {
            NSTextCheckingResult *nextMatch = matches[i + 1];
            int nextMin = [[lrcString substringWithRange:[nextMatch rangeAtIndex:1]] intValue];
            int nextSec = [[lrcString substringWithRange:[nextMatch rangeAtIndex:2]] intValue];
            NSString *nextMsStr = [lrcString substringWithRange:[nextMatch rangeAtIndex:3]];
            int nextMs = [nextMsStr intValue];
            if (nextMsStr.length == 2) nextMs *= 10;
            line.endTime = (nextMin * 60) + nextSec + (nextMs / 1000.0);
        } else {
            line.endTime = startTime + 5.0;
        }
        
        [lines addObject:line];
    }
    return lines;
}
@end