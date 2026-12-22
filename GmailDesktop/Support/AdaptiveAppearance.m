#import "AdaptiveAppearance.h"
#import <WebKit/WebKit.h>

#if ENABLE_PRIVATE_ADAPTIVE_DARK_MODE
// Private SPI, tested on macOS 27.3. All private API usage lives in this file.
// This must be disclosed during review. Disclosure does not waive App Review 2.5.1.
@interface WKPreferences (GDAdaptiveAppearance)
@property (nonatomic, setter=_setAXCustomColorModeEnabled:) BOOL _axCustomColorModeEnabled;
@end
#endif

@implementation GDAdaptiveAppearance
+ (BOOL)isAvailable {
#if ENABLE_PRIVATE_ADAPTIVE_DARK_MODE
    return [[WKPreferences new] respondsToSelector:@selector(_setAXCustomColorModeEnabled:)];
#else
    return NO;
#endif
}
+ (BOOL)applyToPreferences:(WKPreferences *)preferences enabled:(BOOL)enabled {
#if ENABLE_PRIVATE_ADAPTIVE_DARK_MODE
    if ([preferences respondsToSelector:@selector(_setAXCustomColorModeEnabled:)]) {
        preferences._axCustomColorModeEnabled = enabled;
        return preferences._axCustomColorModeEnabled == enabled;
    }
#endif
    return NO;
}
@end

