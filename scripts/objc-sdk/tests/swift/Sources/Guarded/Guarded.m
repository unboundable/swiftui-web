#include <stdint.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/message.h>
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

typedef struct { const char *type; void (*call)(void *, const uint64_t *, uint64_t *); void *forward; } Signature;
extern Signature __start_objc_signatures[], __stop_objc_signatures[];

double MixByType(id object) {
    SEL selector = sel_registerName("mix:and:with:");
    double a = 0.5, result = -1;
    float c = 0.25f;
    uint64_t slots[5] = { (uintptr_t)object, (uintptr_t)(void *)selector, 0, 20, 0 };
    memcpy(slots + 2, &a, sizeof a);
    memcpy(slots + 4, &c, sizeof c);
    for (Signature *each = __start_objc_signatures; each < __stop_objc_signatures; each++)
        if (!strcmp(each->type, "diidlf")) each->call((void *)objc_msgLookup(object, selector), slots, (uint64_t *)&result);
    return result;
}
