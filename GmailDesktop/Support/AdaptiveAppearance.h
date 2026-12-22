#import <Foundation/Foundation.h>
@class WKPreferences;

NS_ASSUME_NONNULL_BEGIN
@interface GDAdaptiveAppearance : NSObject
+ (BOOL)isAvailable;
+ (BOOL)applyToPreferences:(WKPreferences *)preferences enabled:(BOOL)enabled NS_SWIFT_NAME(apply(to:enabled:));
@end
NS_ASSUME_NONNULL_END

