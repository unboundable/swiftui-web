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

@implementation GuardedObject (Flags)
- (BOOL)has:(int)flag in:(int)flags only:(BOOL *)only {
    *only = !(flags & ~flag);
    return flags & flag;
}
- (int)number:(BOOL)value { return value; }
@end
// Don't read the result as a BOOL: clang relies on its being 0 or 1, and another number that Swift gave would pass for YES.
int ReadyAsInt(id object) {
    SEL selector = sel_registerName("isReady");
    return ((int (*)(id, SEL))objc_msgLookup(object, selector))(object, selector);
}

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

static IMP forward_by_type(id receiver, SEL selector, const char **types) {
    (void)receiver;
    if (strcmp(sel_getName(selector), "forwardedWith:and:and:")) return NULL;
    for (const objc_signature *each = __start_objc_signatures; each < __stop_objc_signatures; each++) {
        if (strcmp(each->type, "fiidld")) continue;
        if (types) *types = "f@:dqd";
        return each->forward;
    }
    return NULL;
}
void objc_forwardFrame(uint64_t *frame, uint64_t *result, int struct_result) {
    (void)struct_result;
    double a, c;
    memcpy(&a, frame + 2, sizeof a);
    memcpy(&c, frame + 4, sizeof c);
    float sum = (float)(a + (double)(long long)frame[3] + c);
    memcpy(result, &sum, sizeof sum);
}
void ForwardByType(void) { objc_setForwardHandler((void *)forward_by_type, NULL); }

static id watched;
void WatchWeakly(id object) { objc_initWeak(&watched, object); }
int WatchedIsAlive(void) {
    id found = objc_loadWeakRetained(&watched);
    [found release];
    return found != nil;
}
