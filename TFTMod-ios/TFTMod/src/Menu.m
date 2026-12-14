//
//  Menu.m - nút nổi + bảng bật/tắt
//

#import <math.h>
#import "Menu.h"
#import "Prefs.h"

static UIWindow *gWin = nil;
static UIButton *gBall = nil;
static UIView   *gPanel = nil;
static BOOL      gPanelOn = NO;

#pragma mark - giao diện

static UIWindow *ZKCreateOverlayWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState == UISceneActivationStateForegroundActive ||
                ws.activationState == UISceneActivationStateForegroundInactive) {
                UIWindow *w = [[UIWindow alloc] initWithWindowScene:ws];
                w.frame = ws.coordinateSpace.bounds;
                return w;
            }
        }
    }
    return [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
}

static CGFloat ZKScreenW(void) {
    if (gWin != nil && gWin.bounds.size.width > 1.0) return gWin.bounds.size.width;
    return [UIScreen mainScreen].bounds.size.width;
}

static CGFloat ZKScreenH(void) {
    if (gWin != nil && gWin.bounds.size.height > 1.0) return gWin.bounds.size.height;
    return [UIScreen mainScreen].bounds.size.height;
}

static void ZKTogglePanel(void);

static void ZKBuildPanel(void) {
    NSArray<NSDictionary *> *items = [ZKPrefs items];

    CGFloat w = MIN(310.0, ZKScreenW() - 48.0);
    CGFloat rowH = 46.0;
    CGFloat h = 52.0 + rowH * (CGFloat)items.count + 62.0;

    gPanel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    gPanel.center = CGPointMake(ZKScreenW() / 2.0, ZKScreenH() / 2.0);
    gPanel.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.96];
    gPanel.layer.cornerRadius = 16.0;
    gPanel.layer.borderWidth = 1.0;
    gPanel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    gPanel.layer.shadowColor = [UIColor blackColor].CGColor;
    gPanel.layer.shadowOpacity = 0.5;
    gPanel.layer.shadowRadius = 18.0;
    gPanel.hidden = YES;
    gPanel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                              UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(18, 0, w - 60, 52)];
    title.text = @"TFT Mod  •  Zaka";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:16.0];
    [gPanel addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 46, 11, 34, 30);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor colorWithWhite:0.7 alpha:1.0] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightSemibold];
    [close addTarget:[ZKMenu class] action:@selector(zk_closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [gPanel addSubview:close];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, 51, w, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [gPanel addSubview:sep];

    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *it = items[i];
        CGFloat y = 52.0 + rowH * (CGFloat)i;

        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(18, y, w - 86, rowH)];
        lab.text = it[@"title"];
        lab.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
        lab.font = [UIFont systemFontOfSize:14.0];
        lab.adjustsFontSizeToFitWidth = YES;
        lab.minimumScaleFactor = 0.8;
        [gPanel addSubview:lab];

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 66, y + (rowH - 31.0) / 2.0, 51, 31)];
        sw.onTintColor = [UIColor colorWithRed:0.36 green:0.78 blue:0.55 alpha:1.0];
        sw.on = [ZKPrefs on:it[@"key"]];
        sw.tag = (NSInteger)i + 100;
        [sw addTarget:[ZKMenu class] action:@selector(zk_switchChanged:) forControlEvents:UIControlEventValueChanged];
        [gPanel addSubview:sw];
    }

    UIButton *allOff = [UIButton buttonWithType:UIButtonTypeSystem];
    allOff.frame = CGRectMake(18, h - 52, w - 36, 38);
    allOff.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    allOff.layer.cornerRadius = 10.0;
    [allOff setTitle:@"Tắt tất cả (nếu game lỗi)" forState:UIControlStateNormal];
    [allOff setTitleColor:[UIColor colorWithWhite:0.9 alpha:1.0] forState:UIControlStateNormal];
    allOff.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    [allOff addTarget:[ZKMenu class] action:@selector(zk_allOffTapped) forControlEvents:UIControlEventTouchUpInside];
    [gPanel addSubview:allOff];

    [gWin addSubview:gPanel];
}

static void ZKTogglePanel(void) {
    gPanelOn = !gPanelOn;
    gPanel.hidden = !gPanelOn;
    if (gPanelOn) {
        [gWin bringSubviewToFront:gPanel];
        [gWin bringSubviewToFront:gBall];
    }
}

@implementation ZKMenu

+ (void)attach {
    if (gWin != nil) { gWin.hidden = NO; return; }

    if (ZKScreenW() < 1.0) return;   // chưa sẵn sàng

    gWin = ZKCreateOverlayWindow();
    if (gWin == nil) return;
    gWin.windowLevel = UIWindowLevelAlert + 1.0;
    gWin.backgroundColor = [UIColor clearColor];
    gWin.rootViewController = [[UIViewController alloc] init];
    gWin.rootViewController.view.backgroundColor = [UIColor clearColor];
    gWin.rootViewController.view.userInteractionEnabled = NO;   // touch vẫn xuống game
    gWin.hidden = NO;

    gBall = [UIButton buttonWithType:UIButtonTypeCustom];
    gBall.frame = CGRectMake(ZKScreenW() - 68.0, ZKScreenH() * 0.30, 52.0, 52.0);
    gBall.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.88];
    gBall.layer.cornerRadius = 26.0;
    gBall.layer.borderWidth = 1.0;
    gBall.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    [gBall setTitle:@"⚙️" forState:UIControlStateNormal];
    gBall.titleLabel.font = [UIFont systemFontOfSize:26.0];
    [gBall addTarget:self action:@selector(zk_ballTapped) forControlEvents:UIControlEventTouchUpInside];
    [gBall addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(zk_ballPanned:)]];
    [gWin addSubview:gBall];

    ZKBuildPanel();
    gWin.hidden = NO;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(zk_relayout)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];
}

+ (void)zk_relayout {
    if (gWin == nil) return;
    gPanel.center = CGPointMake(ZKScreenW() / 2.0, ZKScreenH() / 2.0);
    CGPoint c = gBall.center;
    CGFloat halfW = gBall.bounds.size.width / 2.0;
    CGFloat halfH = gBall.bounds.size.height / 2.0;
    c.x = MAX(halfW + 6.0, MIN(ZKScreenW() - halfW - 6.0, c.x));
    c.y = MAX(halfH + 30.0, MIN(ZKScreenH() - halfH - 30.0, c.y));
    gBall.center = c;
}

+ (void)zk_ballTapped {
    ZKTogglePanel();
}

+ (void)zk_ballPanned:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint p = [g translationInView:gWin];
    CGPoint c = CGPointMake(v.center.x + p.x, v.center.y + p.y);
    CGFloat halfW = v.bounds.size.width / 2.0;
    CGFloat halfH = v.bounds.size.height / 2.0;
    c.x = MAX(halfW + 6.0, MIN(ZKScreenW() - halfW - 6.0, c.x));
    c.y = MAX(halfH + 30.0, MIN(ZKScreenH() - halfH - 30.0, c.y));
    v.center = c;
    [g setTranslation:CGPointZero inView:gWin];
}

+ (void)zk_closeTapped {
    if (gPanelOn) ZKTogglePanel();
}

+ (void)zk_switchChanged:(UISwitch *)sw {
    NSArray<NSDictionary *> *items = [ZKPrefs items];
    NSInteger idx = sw.tag - 100;
    if (idx < 0 || idx >= (NSInteger)items.count) return;
    [ZKPrefs setOn:sw.isOn forKey:items[(NSUInteger)idx][@"key"]];
}

+ (void)zk_allOffTapped {
    [ZKPrefs allOff];
    for (UIView *v in gPanel.subviews) {
        if ([v isKindOfClass:[UISwitch class]]) ((UISwitch *)v).on = NO;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Đã tắt tất cả"
                                                              message:@"Thay đổi áp dụng từ lần mở app sau."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *vc = gWin.rootViewController;
    if (vc) [vc presentViewController:a animated:YES completion:nil];
}

@end
