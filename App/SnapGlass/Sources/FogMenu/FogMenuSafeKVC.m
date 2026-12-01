#import "FogMenuSafeKVC.h"

BOOL FogMenuSetValue(id object, NSString *key, id value) {
    if (!object || !key) { return NO; }
    @try {
        [object setValue:value forKey:key];
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}
