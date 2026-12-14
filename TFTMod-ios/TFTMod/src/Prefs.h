//
//  Prefs.h - lớp lưu cài đặt của mod menu
//

#import <Foundation/Foundation.h>

extern NSString *const ZKPrefChanged;

// các khoá cài đặt
extern NSString *const ZK_FPS_UNLOCK;
extern NSString *const ZK_BLOCK_ADJUST;
extern NSString *const ZK_BLOCK_BRAZE;
extern NSString *const ZK_BLOCK_SENTRY;
extern NSString *const ZK_BLOCK_FACEBOOK;
extern NSString *const ZK_BLOCK_FIREBASE;
extern NSString *const ZK_JB_BYPASS;
extern NSString *const ZK_SUPERSAMPLE;

@interface ZKPrefs : NSObject

+ (BOOL)on:(NSString *)key;
+ (void)setOn:(BOOL)value forKey:(NSString *)key;
+ (NSInteger)fpsTarget;

// danh sách item hiển thị trong menu: @{@"key":..., @"title":..., @"def":@(BOOL)}
+ (NSArray<NSDictionary *> *)items;
+ (void)allOff;

@end
