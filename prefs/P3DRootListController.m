#import "P3DRootListController.h"
#import "P3DCompat.h"
#import <CoreFoundation/CoreFoundation.h>
#import <spawn.h>

extern char **environ;

@interface P3DRootListController ()
@property (nonatomic, strong) NSArray *p3dSpecifiers;
@end

@implementation P3DRootListController

- (NSArray *)specifiers {
    if (!_p3dSpecifiers) {
        _p3dSpecifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _p3dSpecifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Pura3D (Pura 90)";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Áp dụng"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(applyChanges)];
}

- (void)applyChanges {
    CFPreferencesAppSynchronize(CFSTR("com.pura3d.tweak"));
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.pura3d.tweak/prefsChanged"), NULL, NULL, true);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.pura3d.tweak/lockscreenChanged"), NULL, NULL, true);
    P3DShowToast(@"Đã đồng bộ cấu hình Pura3D tới Camera, Photos & Màn hình khóa!");
}

- (void)clearLockScreenWallpaper {
    NSArray<NSString *> *dirs = @[
        @"/var/mobile/Media/Pura3D/LockScreen",
        P3DJBPath(@"/var/mobile/Media/Pura3D/LockScreen")
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *d in dirs) {
        [fm removeItemAtPath:[d stringByAppendingPathComponent:@"wallpaper.jpg"] error:nil];
        [fm removeItemAtPath:[d stringByAppendingPathComponent:@"wallpaper_depth.png"] error:nil];
    }
    CFPreferencesSetAppValue(CFSTR("lockScreenAssetID"), NULL, CFSTR("com.pura3d.tweak"));
    CFPreferencesAppSynchronize(CFSTR("com.pura3d.tweak"));
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.pura3d.tweak/lockscreenChanged"), NULL, NULL, true);
    P3DShowToast(@"Đã gỡ Hình nền Màn hình khóa 3D.");
}

- (void)resetPreferences {
    CFArrayRef keys = CFPreferencesCopyKeyList(CFSTR("com.pura3d.tweak"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        for (NSString *k in (__bridge NSArray *)keys) {
            CFPreferencesSetAppValue((__bridge CFStringRef)k, NULL, CFSTR("com.pura3d.tweak"));
        }
        CFRelease(keys);
    }
    CFPreferencesAppSynchronize(CFSTR("com.pura3d.tweak"));
    [[NSFileManager defaultManager] removeItemAtPath:@"/var/mobile/Library/Preferences/com.pura3d.tweak.plist" error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:P3DJBPath(@"/var/mobile/Library/Preferences/com.pura3d.tweak.plist") error:nil];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.pura3d.tweak/prefsChanged"), NULL, NULL, true);
    self.p3dSpecifiers = nil;
    [self reloadSpecifiers];
    P3DShowToast(@"Đã khôi phục mặc định Pura3D.");
}

- (void)respringDevice {
    pid_t pid = 0;
    NSArray<NSString *> *bins = @[
        P3DJBPath(@"/usr/bin/sbreload"),
        @"/var/jb/usr/bin/sbreload",
        @"/usr/bin/sbreload",
        P3DJBPath(@"/usr/bin/killall"),
        @"/var/jb/usr/bin/killall",
        @"/usr/bin/killall"
    ];
    for (NSString *bin in bins) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:bin]) {
            if ([bin hasSuffix:@"sbreload"]) {
                const char *argv[] = { bin.UTF8String, NULL };
                if (posix_spawn(&pid, bin.UTF8String, NULL, NULL, (char *const *)argv, environ) == 0) return;
            } else {
                const char *argv[] = { bin.UTF8String, "-9", "SpringBoard", NULL };
                if (posix_spawn(&pid, bin.UTF8String, NULL, NULL, (char *const *)argv, environ) == 0) return;
            }
        }
    }
}

- (void)openGitHubRepo {
    NSURL *url = [NSURL URLWithString:@"https://github.com/USERNAME/REPO"];
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [app openURL:url options:@{} completionHandler:nil];
    } else {
        [app openURL:url];
    }
}

- (void)openAPTRepoPage {
    NSURL *url = [NSURL URLWithString:@"https://USERNAME.github.io/REPO/"];
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [app openURL:url options:@{} completionHandler:nil];
    } else {
        [app openURL:url];
    }
}

@end
