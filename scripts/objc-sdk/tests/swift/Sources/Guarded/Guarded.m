#include <stdint.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/objc-internal.h>
#import <objc/runtime.h>
#import "Guarded.h"

void GuardedThrow(void) {
    @throw [NSObject new];
}

@implementation GuardedObject
- (void)doesNotRecognizeSelector:(SEL)selector {
    (void)selector;
    @throw self;
}
@end

static BOOL call_by_type(const char *type, id object, const char *name, uint64_t *slots, void *result) {
    SEL selector = sel_registerName(name);
    slots[0] = (uintptr_t)object;
    slots[1] = (uintptr_t)(void *)selector;
    for (const objc_signature *each = __start_objc_signatures; each < __stop_objc_signatures; each++) {
        if (strcmp(each->type, type)) continue;
        each->call(objc_msgLookup(object, selector), slots, result);
        return YES;
    }
    return NO;
}

double MixByType(id object) {
    double a = 0.5, result = -1;
    float c = 0.25f;
    uint64_t slots[5] = { 0, 0, 0, 20, 0 };
    memcpy(slots + 2, &a, sizeof a);
    memcpy(slots + 4, &c, sizeof c);
    call_by_type("diidlf", object, "mix:and:with:", slots, &result);
    return result;
}

int SetLevelByType(id object) {
    float level = 0.5f;
    uint64_t slots[3] = { 0 };
    memcpy(slots + 2, &level, sizeof level);
    return call_by_type("viif", object, "setLevel:", slots, NULL) ? 1 : -1;
}
