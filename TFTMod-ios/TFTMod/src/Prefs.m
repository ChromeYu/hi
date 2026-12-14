//
//  Prefs.m
//

#import "Prefs.h"

NSString *const ZKPrefChanged = @"ZKPrefChanged";

NSString *const ZK_FPS_UNLOCK    = @"zk_fps_unlock";
NSString *const ZK_BLOCK_ADJUST  = @"zk_block_adjust";
NSString *const ZK_BLOCK_BRAZE   = @"zk_block_braze";
NSString *const ZK_BLOCK_SENTRY  = @"zk_block_sentry";
NSString *const ZK_BLOCK_FACEBOOK = @"zk_block_facebook";
NSString *const ZK_BLOCK_FIREBASE = @"zk_block_firebase";
NSString *const ZK_JB_BYPASS     = @"zk_jb_bypass";
NSString *const ZK_SUPERSAMPLE   = @"zk_supersample";

@implementation ZKPrefs

+ (NSArray<NSDictionary *> *)items {
    return @[
        @{ @"key": ZK_FPS_UNLOCK,     @"title": @"Mở khoá FPS (120Hz)",        @"def": @YES },
        @{ @"key": ZK_BLOCK_ADJUST,   @"title": @"Chặn Adjust",                @"def": @YES },
        @{ @"key": ZK_BLOCK_BRAZE,    @"title": @"Chặn Braze",                 @"def": @YES },
        @{ @"key": ZK_BLOCK_SENTRY,   @"title": @"Chặn Sentry",                @"def": @YES },
        @{ @"key": ZK_BLOCK_FACEBOOK, @"title": @"Chặn Facebook SDK",          @"def": @YES },
        @{ @"key": ZK_BLOCK_FIREBASE, @"title": @"Chặn Firebase (dễ lỗi login)", @"def": @NO },
        @{ @"key": ZK_JB_BYPASS,      @"title": @"Bỏ kiểm tra jailbreak",      @"def": @YES },
        @{ @"key": ZK_SUPERSAMPLE,    @"title": @"Supersampling (thử nghiệm)",  @"def": @NO },
    ];
}

+ (BOOL)on:(NSString *)key {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    id v = [d objectForKey:key];
    if (v == nil) {
        for (NSDictionary *it in [self items]) {
            if ([it[@"key"] isEqualToString:key]) return [it[@"def"] boolValue];
        }
        return NO;
    }
    return [v boolValue];
}

+ (void)setOn:(BOOL)value forKey:(NSString *)key {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:value forKey:key];
    [d synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZKPrefChanged object:nil];
}

+ (NSInteger)fpsTarget {
    // ProMotion: 120. Máy 60Hz sẽ tự hạ xuống theo khả năng của màn hình.
    return 120;
}

+ (void)allOff {
    for (NSDictionary *it in [self items]) {
        [self setOn:NO forKey:it[@"key"]];
    }
}

@end
