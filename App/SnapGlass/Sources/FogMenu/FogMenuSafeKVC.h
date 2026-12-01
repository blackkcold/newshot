#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Sets a KVC value without letting an unknown key raise `NSUnknownKeyException`.
///
/// The live backdrop path writes undocumented filter inputs; a future macOS may
/// remove one, and Swift cannot catch the Objective-C exception. This shim turns
/// that into a `NO` the caller can fall back from.
BOOL FogMenuSetValue(id object, NSString *key, id _Nullable value);

NS_ASSUME_NONNULL_END
