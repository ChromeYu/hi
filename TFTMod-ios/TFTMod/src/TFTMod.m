//
//  TFTMod.m - hook chính
//
//  Toàn bộ hook ở đây là client-side: FPS, chặn SDK telemetry, bỏ kiểm tra jailbreak,
//  supersampling thử nghiệm. Không đụng gì tới dữ liệu server.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <errno.h>
#import <math.h>
#import <fcntl.h>
#import <stdarg.h>
#import <stdio.h>
#import <string.h>
#import <sys/stat.h>
#import <sys/types.h>
#import <unistd.h>

#import "Prefs.h"
#import "Menu.h"
#import "fishhook.h"

#pragma mark - helper

static void ZKSwizzleInstance(Class cls, SEL orig, SEL repl) {
    Method m1 = class_getInstanceMethod(cls, orig);
    Method m2 = class_getInstanceMethod(cls, repl);
    if (m1 == NULL || m2 == NULL) return;
    method_exchangeImplementations(m1, m2);
}

static void ZKSwizzleClass(Class cls, SEL orig, SEL repl) {
    Class meta = object_getClass(cls);
    if (meta == Nil) return;
    Method m1 = class_getInstanceMethod(meta, orig);
    Method m2 = class_getInstanceMethod(meta, repl);
    if (m1 == NULL || m2 == NULL) return;
    method_exchangeImplementations(m1, m2);
}

#pragma mark - 1. FPS

@interface CADisplayLink (ZK)
- (void)zk_setPreferredFramesPerSecond:(NSInteger)fps;
@end

@implementation CADisplayLink (ZK)

- (void)zk_setPreferredFramesPerSecond:(NSInteger)fps {
    if ([ZKPrefs on:ZK_FPS_UNLOCK]) {
        NSInteger target = [ZKPrefs fpsTarget];
        if (fps < target) fps = target;
    }
    [self zk_setPreferredFramesPerSecond:fps];
}

@end

@interface UIScreen (ZK)
- (NSInteger)zk_maximumFramesPerSecond;
@end

@implementation UIScreen (ZK)

- (NSInteger)zk_maximumFramesPerSecond {
    NSInteger v = [self zk_maximumFramesPerSecond];
    if ([ZKPrefs on:ZK_FPS_UNLOCK]) {
        NSInteger target = [ZKPrefs fpsTarget];
        if (v < target) v = target;
    }
    return v;
}

@end

#pragma mark - 2. supersampling (thử nghiệm)

@interface CAMetalLayer (ZK)
- (void)zk_setDrawableSize:(CGSize)size;
@end

@implementation CAMetalLayer (ZK)

- (void)zk_setDrawableSize:(CGSize)size {
    if ([ZKPrefs on:ZK_SUPERSAMPLE] && size.width > 1.0 && size.height > 1.0) {
        CGFloat f = 1.3;
        size = CGSizeMake(floor(size.width * f), floor(size.height * f));
    }
    [self zk_setDrawableSize:size];
}

@end

#pragma mark - 3. chặn telemetry

static BOOL ZKHostBlocked(NSString *host) {
    if (host.length == 0) return NO;
    NSString *h = [host lowercaseString];

    if ([ZKPrefs on:ZK_BLOCK_ADJUST]) {
        if ([h containsString:@"adjust.com"] || [h containsString:@"adjust.io"] ||
            [h containsString:@"adj.st"]    || [h containsString:@"adjust.world"]) return YES;
    }
    if ([ZKPrefs on:ZK_BLOCK_BRAZE]) {
        if ([h containsString:@"braze.com"] || [h containsString:@"appboy"] ||
            [h containsString:@"braze.eu"]) return YES;
    }
    if ([ZKPrefs on:ZK_BLOCK_SENTRY]) {
        if ([h containsString:@"sentry.io"] || [h containsString:@"sentry-cdn"] ||
            [h containsString:@"ingest.sentry"]) return YES;
    }
    if ([ZKPrefs on:ZK_BLOCK_FACEBOOK]) {
        if ([h containsString:@"facebook.com"] || [h containsString:@"fbcdn"] ||
            [h containsString:@"fbsbx.com"]) return YES;
    }
    if ([ZKPrefs on:ZK_BLOCK_FIREBASE]) {
        if ([h containsString:@"firebase"] || [h containsString:@"googleapis.com"] ||
            [h containsString:@"app-measurement.com"] || [h containsString:@"crashlytics"]) return YES;
    }
    return NO;
}

static NSURLRequest *ZKNeutralize(NSURLRequest *req) {
    if (req == nil) return nil;
    NSURL *u = req.URL;
    if (u == nil || !ZKHostBlocked(u.host)) return req;

    NSMutableURLRequest *m = [req mutableCopy];
    if (m != nil) {
        m.URL = [NSURL URLWithString:@"https://127.0.0.1:9/blocked"];
        return m;
    }
    return req;
}

@interface NSURLSession (ZK)
- (NSURLSessionDataTask *)zk_dataTaskWithRequest:(NSURLRequest *)request;
- (NSURLSessionDataTask *)zk_dataTaskWithRequest:(NSURLRequest *)request
                               completionHandler:(void (^)(NSData *data, NSURLResponse *response, NSError *error))handler;
- (NSURLSessionDataTask *)zk_dataTaskWithURL:(NSURL *)url;
- (NSURLSessionDataTask *)zk_dataTaskWithURL:(NSURL *)url
                           completionHandler:(void (^)(NSData *data, NSURLResponse *response, NSError *error))handler;
- (NSURLSessionDownloadTask *)zk_downloadTaskWithRequest:(NSURLRequest *)request;
- (NSURLSessionUploadTask *)zk_uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)bodyData;
@end

@implementation NSURLSession (ZK)

- (NSURLSessionDataTask *)zk_dataTaskWithRequest:(NSURLRequest *)request {
    return [self zk_dataTaskWithRequest:ZKNeutralize(request)];
}

- (NSURLSessionDataTask *)zk_dataTaskWithRequest:(NSURLRequest *)request
                               completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    return [self zk_dataTaskWithRequest:ZKNeutralize(request) completionHandler:handler];
}

- (NSURLSessionDataTask *)zk_dataTaskWithURL:(NSURL *)url {
    if (url.host.length > 0 && ZKHostBlocked(url.host)) {
        url = [NSURL URLWithString:@"https://127.0.0.1:9/blocked"];
    }
    return [self zk_dataTaskWithURL:url];
}

- (NSURLSessionDataTask *)zk_dataTaskWithURL:(NSURL *)url
                           completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    if (url.host.length > 0 && ZKHostBlocked(url.host)) {
        url = [NSURL URLWithString:@"https://127.0.0.1:9/blocked"];
    }
    return [self zk_dataTaskWithURL:url completionHandler:handler];
}

- (NSURLSessionDownloadTask *)zk_downloadTaskWithRequest:(NSURLRequest *)request {
    return [self zk_downloadTaskWithRequest:ZKNeutralize(request)];
}

- (NSURLSessionUploadTask *)zk_uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)bodyData {
    return [self zk_uploadTaskWithRequest:ZKNeutralize(request) fromData:bodyData];
}

@end

#pragma mark - 4. bỏ kiểm tra jailbreak

static const char *kJailbreakPaths[] = {
    "/Applications/Cydia.app",
    "/Applications/Sileo.app",
    "/Applications/Zebra.app",
    "/Library/MobileSubstrate",
    "/Library/MobileSubstrate/MobileSubstrate.dylib",
    "/Library/MobileSubstrate/DynamicLibraries",
    "/usr/sbin/sshd",
    "/usr/bin/ssh",
    "/usr/bin/cycript",
    "/usr/libexec/cydia",
    "/usr/libexec/sftp-server",
    "/bin/bash",
    "/bin/sh",
    "/etc/apt",
    "/etc/ssh/sshd_config",
    "/private/etc/apt",
    "/private/var/lib/apt",
    "/var/lib/apt",
    "/var/cache/apt",
    "/var/lib/dpkg/status",
    "/private/var/lib/dpkg/status",
    "/var/jb",
    "/private/preboot",
    "/usr/lib/libhooker.dylib",
    "/usr/lib/libsubstitute.dylib",
    "/usr/lib/substrate",
    "/usr/lib/libsubstrate.dylib",
    "/usr/lib/TweakInject",
    "/var/mobile/Library/Preferences/com.saurik.Cydia.plist",
    "/var/mobile/Media/.",
    NULL
};

static BOOL ZKPathLooksJailbroken(const char *path) {
    if (path == NULL) return NO;
    for (int i = 0; kJailbreakPaths[i] != NULL; i++) {
        if (strcmp(path, kJailbreakPaths[i]) == 0) return YES;
    }
    // thư mục jailbreak phổ biến
    if (strncmp(path, "/var/jb/", 8) == 0) return YES;
    if (strncmp(path, "/Library/MobileSubstrate", 24) == 0) return YES;
    if (strncmp(path, "/usr/lib/TweakInject", 20) == 0) return YES;
    return NO;
}

static BOOL ZKStringLooksJailbroken(NSString *path) {
    if (![path isKindOfClass:[NSString class]] || path.length == 0) return NO;
    return ZKPathLooksJailbroken(path.UTF8String);
}

// --- hook C ---
static int (*orig_access)(const char *, int);
static int (*orig_stat)(const char *, struct stat *);
static int (*orig_lstat)(const char *, struct stat *);
static int (*orig_fstatat)(int, const char *, struct stat *, int);
static int (*orig_open)(const char *, int, ...);
static int (*orig_openat)(int, const char *, int, ...);
static FILE *(*orig_fopen)(const char *, const char *);
static int (*orig_system)(const char *);
static pid_t (*orig_fork)(void);
static char *(*orig_getenv)(const char *);

static BOOL gBypassCache = YES;

static void ZKRefreshCache(void) {
    gBypassCache = [ZKPrefs on:ZK_JB_BYPASS];
}

static BOOL ZKBypassOn(void) { return gBypassCache; }

static int zk_access(const char *path, int mode) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_access == NULL) { errno = ENOENT; return -1; }
    return orig_access(path, mode);
}

static int zk_stat(const char *path, struct stat *buf) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_stat == NULL) { errno = ENOENT; return -1; }
    return orig_stat(path, buf);
}

static int zk_lstat(const char *path, struct stat *buf) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_lstat == NULL) { errno = ENOENT; return -1; }
    return orig_lstat(path, buf);
}

static int zk_fstatat(int fd, const char *path, struct stat *buf, int flag) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_fstatat == NULL) { errno = ENOENT; return -1; }
    return orig_fstatat(fd, path, buf, flag);
}

static int zk_open(const char *path, int flags, ...) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_open == NULL) { errno = ENOENT; return -1; }
    if (flags & O_CREAT) {
        va_list ap;
        va_start(ap, flags);
        mode_t mode = (mode_t)va_arg(ap, int);
        va_end(ap);
        return orig_open(path, flags, mode);
    }
    return orig_open(path, flags);
}

static int zk_openat(int fd, const char *path, int flags, ...) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return -1; }
    if (orig_openat == NULL) { errno = ENOENT; return -1; }
    if (flags & O_CREAT) {
        va_list ap;
        va_start(ap, flags);
        mode_t mode = (mode_t)va_arg(ap, int);
        va_end(ap);
        return orig_openat(fd, path, flags, mode);
    }
    return orig_openat(fd, path, flags);
}

static FILE *zk_fopen(const char *path, const char *mode) {
    if (ZKBypassOn() && ZKPathLooksJailbroken(path)) { errno = ENOENT; return NULL; }
    if (orig_fopen == NULL) { errno = ENOENT; return NULL; }
    return orig_fopen(path, mode);
}

static int zk_system(const char *cmd) {
    if (ZKBypassOn()) return -1;
    return orig_system ? orig_system(cmd) : -1;
}

static pid_t zk_fork(void) {
    if (ZKBypassOn()) { errno = ENOSYS; return -1; }
    return orig_fork ? orig_fork() : -1;
}

static char *zk_getenv(const char *name) {
    if (ZKBypassOn() && name != NULL) {
        if (strcmp(name, "DYLD_INSERT_LIBRARIES") == 0) return NULL;
        if (strcmp(name, "_MSSafeMode") == 0) return NULL;
    }
    return orig_getenv ? orig_getenv(name) : NULL;
}

@interface NSFileManager (ZK)
- (BOOL)zk_fileExistsAtPath:(NSString *)path;
- (BOOL)zk_fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDir;
@end

@implementation NSFileManager (ZK)

- (BOOL)zk_fileExistsAtPath:(NSString *)path {
    if (ZKBypassOn() && ZKStringLooksJailbroken(path)) return NO;
    return [self zk_fileExistsAtPath:path];
}

- (BOOL)zk_fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDir {
    if (ZKBypassOn() && ZKStringLooksJailbroken(path)) {
        if (isDir != NULL) *isDir = NO;
        return NO;
    }
    return [self zk_fileExistsAtPath:path isDirectory:isDir];
}

@end

@interface UIApplication (ZK)
- (BOOL)zk_canOpenURL:(NSURL *)url;
@end

@implementation UIApplication (ZK)

- (BOOL)zk_canOpenURL:(NSURL *)url {
    if (ZKBypassOn()) {
        NSString *scheme = [[url scheme] lowercaseString];
        if ([scheme isEqualToString:@"cydia"] || [scheme isEqualToString:@"sileo"] ||
            [scheme isEqualToString:@"zbra"]  || [scheme isEqualToString:@"filza"] ||
            [scheme isEqualToString:@"undecimus"]) {
            return NO;
        }
    }
    return [self zk_canOpenURL:url];
}

@end

#pragma mark - 5. cài đặt hook

static void ZKInstallObjCHooks(void) {
    ZKSwizzleInstance([CADisplayLink class],
                      @selector(setPreferredFramesPerSecond:),
                      @selector(zk_setPreferredFramesPerSecond:));
    ZKSwizzleInstance([UIScreen class],
                      @selector(maximumFramesPerSecond),
                      @selector(zk_maximumFramesPerSecond));
    ZKSwizzleInstance([CAMetalLayer class],
                      @selector(setDrawableSize:),
                      @selector(zk_setDrawableSize:));

    ZKSwizzleInstance([NSURLSession class],
                      @selector(dataTaskWithRequest:),
                      @selector(zk_dataTaskWithRequest:));
    ZKSwizzleInstance([NSURLSession class],
                      @selector(dataTaskWithRequest:completionHandler:),
                      @selector(zk_dataTaskWithRequest:completionHandler:));
    ZKSwizzleInstance([NSURLSession class],
                      @selector(dataTaskWithURL:),
                      @selector(zk_dataTaskWithURL:));
    ZKSwizzleInstance([NSURLSession class],
                      @selector(dataTaskWithURL:completionHandler:),
                      @selector(zk_dataTaskWithURL:completionHandler:));
    ZKSwizzleInstance([NSURLSession class],
                      @selector(downloadTaskWithRequest:),
                      @selector(zk_downloadTaskWithRequest:));
    ZKSwizzleInstance([NSURLSession class],
                      @selector(uploadTaskWithRequest:fromData:),
                      @selector(zk_uploadTaskWithRequest:fromData:));

    ZKSwizzleInstance([NSFileManager class],
                      @selector(fileExistsAtPath:),
                      @selector(zk_fileExistsAtPath:));
    ZKSwizzleInstance([NSFileManager class],
                      @selector(fileExistsAtPath:isDirectory:),
                      @selector(zk_fileExistsAtPath:isDirectory:));

    ZKSwizzleInstance([UIApplication class],
                      @selector(canOpenURL:),
                      @selector(zk_canOpenURL:));
}

static void ZKInstallCHooks(void) {
    struct rebinding rb[] = {
        { "access",  (void *)zk_access,  (void **)&orig_access  },
        { "stat",    (void *)zk_stat,    (void **)&orig_stat    },
        { "lstat",   (void *)zk_lstat,   (void **)&orig_lstat   },
        { "fstatat", (void *)zk_fstatat, (void **)&orig_fstatat },
        { "open",    (void *)zk_open,    (void **)&orig_open    },
        { "openat",  (void *)zk_openat,  (void **)&orig_openat  },
        { "fopen",   (void *)zk_fopen,   (void **)&orig_fopen   },
        { "system",  (void *)zk_system,  (void **)&orig_system  },
        { "fork",    (void *)zk_fork,    (void **)&orig_fork    },
        { "getenv",  (void *)zk_getenv,  (void **)&orig_getenv  },
    };
    rebind_symbols(rb, sizeof(rb) / sizeof(rb[0]));
}

__attribute__((constructor))
static void ZKInit(void) {
    @autoreleasepool {
        ZKInstallObjCHooks();
        ZKInstallCHooks();

        ZKRefreshCache();
        [[NSNotificationCenter defaultCenter] addObserverForName:ZKPrefChanged
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *n) {
            ZKRefreshCache();
        }];

        // gắn menu sau khi app đã lên (thử nhiều lần cho chắc)
        for (int i = 0; i < 12; i++) {
            double delay = 2.0 + (double)i * 1.5;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [ZKMenu attach];
            });
        }
    }
}
