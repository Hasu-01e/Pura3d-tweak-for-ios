#import <Foundation/Foundation.h>
#import "P3DCompat.h"
#import "P3DPrefs.h"
#import "P3DHooks.h"

%ctor {
    @autoreleasepool {
        @try {
            // Prime shared preferences observer so live Settings toggles take effect without Respring
            (void)[P3DPrefs shared];

            if (P3DIsCameraProcess()) {
                P3DInitCameraHooks();
            } else if (P3DIsPhotosProcess()) {
                P3DInitPhotosHooks();
            } else if (P3DIsSpringBoardProcess()) {
                P3DInitLockScreenHooks();
            }
        } @catch (NSException *ex) {
            NSLog(@"[Pura3D] Caught exception during init: %@", ex);
        }
    }
}
