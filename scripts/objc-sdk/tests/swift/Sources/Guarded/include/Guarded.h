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
- (float)forwardedWith:(double)a and:(long long)b and:(double)c __attribute__((swift_name("forwarded(with:and:and:)")));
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

// These call a method of a Swift class by its type, as NSInvocation does, and give -1 when nothing in the program can. Don't define a
// method of the same type, or send a message of it, in an Objective-C file of this package, whatever its name: clang then writes that
// code, and the test passes without patches/swift/0003.
double MixByType(id object);    // -mix:and:with:, which takes a double, a long long and a float and returns a double
int SetLevelByType(id object);  // -setLevel:, the setter of a float property, with 0.5

// The result says whether `flags` has `flag`, and `only` whether it has no other.
@interface GuardedObject (Flags)
- (BOOL)has:(int)flag in:(int)flags only:(BOOL *)only;
- (int)number:(BOOL)value;
@end
int ReadyAsInt(id object);  // The whole result of -isReady.

// From then on -forwardedWith:and:and: gives the sum of its arguments, through the code for its type. Only Swift sends that message,
// and no class has the method. Don't send a message of its type in an Objective-C file either: the test would pass without the patch.
void ForwardByType(void);

// Swift frees an object of its own root class without a look at Objective-C's weak references, unless the runtime told the object that it
// has one.
void WatchWeakly(id object);
int WatchedIsAlive(void);
