#import <objc/NSObject.h>

// Swift emits this static inline function into its own object, so its @catch catches only if swift-frontend's
// backend keeps WebAssembly exception handlers.
static inline int GuardedCatch(void (*fn)(void)) {
    @try {
        fn();
    } @catch (id thrown) {
        return 1;
    }
    return 0;
}

void GuardedThrow(void);

// Its -doesNotRecognizeSelector: throws the object itself.
@interface GuardedObject : NSObject
@end
@interface GuardedObject (Missing)
- (void)missing;
@end

// As above, for an exception that leaves the lookup of a message. Swift's own sends declare the same lookup in the module, and with a
// declaration that never throws the @catch goes (patches/swift/0002).
static inline int GuardedMessage(void) {
    @try {
        [[GuardedObject new] missing];
    } @catch (id thrown) {
        return 1;
    }
    return 0;
}

// Calls -mix:and:with: by its type, as NSInvocation does, and gives -1 when nothing in the program can. Don't declare the method in
// an Objective-C file: then clang writes that code, and the test passes without patches/swift/0003.
double MixByType(id object);
