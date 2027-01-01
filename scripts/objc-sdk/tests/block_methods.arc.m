// imp_implementationWithBlock: a block as the implementation of a method, which Expo's core uses for each of its view modules.
#include <pthread.h>
#include <stdio.h>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

typedef struct { double x, y; } Point;
typedef struct { struct { double value[1]; } inner; } Wrapped;
// Its encoding is that of a struct with one float, which comes back as the float. But clang returns this one through an address.
typedef struct { float value; } __attribute__((aligned(16))) Padded;
static int lives = 0;
@interface Counted : NSObject
@end
@implementation Counted
- (instancetype)init { lives++; return [super init]; }
- (void)dealloc { lives--; }
@end

@interface Base : NSObject
- (int)number;
- (double)scaled:(double)value;
- (Point)moved:(Point)from;
- (void)tell:(void (^)(int))callback twice:(BOOL)twice;
- (double)unwrap:(Wrapped)value;
- (Padded)padded;
@end
@implementation Base
- (int)number { return 1; }
- (double)scaled:(double)value { return value; }
- (Point)moved:(Point)from { return from; }
- (void)tell:(void (^)(int))callback twice:(BOOL)twice { (void)callback, (void)twice; }
- (double)unwrap:(Wrapped)value { return value.inner.value[0]; }
- (Padded)padded { return (Padded){ 1 }; }
@end
@interface Derived : Base
@end
@implementation Derived
@end
@interface NSObject (Added)
- (id)added;
@end

static void methods(void) {
    Base *base = [Base new];
    Method number = class_getInstanceMethod(Base.class, @selector(number));
    int step = 10;
    IMP original = method_setImplementation(number, imp_implementationWithBlock(^(Base *me) { return me == base ? step + 1 : -1; }));
    check([base number] == 11, "a block gets the receiver and keeps its variables");
    check(((int (*)(id, SEL))original)(base, @selector(number)) == 1, "the implementation before it");

    // An app replaces a method that an app has replaced: each block must call the one before it, and not itself.
    __block IMP first = NULL;
    first = method_setImplementation(number, imp_implementationWithBlock(^(Base *me) { return ((int (*)(id, SEL))first)(me, @selector(number)) + 100; }));
    check([base number] == 111, "a block that calls the block it replaced");
    class_addMethod(Derived.class, @selector(number), imp_implementationWithBlock(^(Derived *me) {
        struct objc_super super = { me, Base.class };
        return ((int (*)(struct objc_super *, SEL))objc_msgSendSuper)(&super, @selector(number)) * 2;
    }), "i@:");
    check([[Derived new] number] == 198, "a block that calls the method of the superclass");

    method_setImplementation(class_getInstanceMethod(Base.class, @selector(scaled:)), imp_implementationWithBlock(^(Base *me, double value) { (void)me; return value * 2; }));
    method_setImplementation(class_getInstanceMethod(Base.class, @selector(moved:)), imp_implementationWithBlock(^(Base *me, Point from) { (void)me; return (Point){ from.y, from.x + 1 }; }));
    method_setImplementation(class_getInstanceMethod(Base.class, @selector(tell:twice:)), imp_implementationWithBlock(^(Base *me, void (^callback)(int), BOOL twice) {
        (void)me;
        callback(twice ? 2 : 1);
    }));
    check([base scaled:1.5] == 3, "a double");
    Point moved = [base moved:(Point){ 1, 2 }];
    check(moved.x == 2 && moved.y == 2, "a struct");
    method_setImplementation(class_getInstanceMethod(Base.class, @selector(unwrap:)), imp_implementationWithBlock(^(Base *me, Wrapped value) {
        (void)me;
        return value.inner.value[0] * 2;
    }));
    check([base unwrap:(Wrapped){ { { 2.5 } } }] == 5, "a struct whose only member is an array of one number is that number");
    method_setImplementation(class_getInstanceMethod(Base.class, @selector(padded)), imp_implementationWithBlock(^(Base *me) { (void)me; return (Padded){ 4 }; }));
    check([base padded].value == 4, "a struct of one number with space after it");
    method_setImplementation(class_getInstanceMethod(Base.class, @selector(padded)), imp_implementationWithBlock(^(Base *me) { (void)me; return (Padded){ (float)step }; }));
    check([base padded].value == 10, "and from a block that keeps a variable");
    __block int told = 0;
    [base tell:^(int value) { told = value; } twice:YES];
    check(told == 2, "a block and a BOOL");

    // As Expo does in Swift: the block takes nothing, not even the receiver.
    Counted *module = [Counted new];
    IMP constant = imp_implementationWithBlock(^{ return module; });
    check(class_addMethod(Base.class, @selector(added), constant, "@@:") && [base added] == module, "a block without parameters");
    check([(id)imp_getBlock(constant) class] != Nil && !imp_getBlock(original), "the block of a method");
}

static void ends(void) {
    @autoreleasepool {
        Counted *held = [Counted new];
        IMP imp = imp_implementationWithBlock(^(id me) { (void)me; return held; });
        check(imp_removeBlock(imp) && !imp_removeBlock(imp) && !imp_getBlock(imp), "a block is removed once");
    }
    check(lives == 0, "what a removed block held goes");
    @autoreleasepool {
        for (int round = 0; round < 3000; round++) {
            Counted *held = [Counted new];
            imp_removeBlock(imp_implementationWithBlock(^(id me) { (void)me; return held; }));
        }
    }
    check(lives == 0, "a removed block leaves its place to the next one");
}

static void *on_thread(void *wrong) {
    @autoreleasepool {
        for (int round = 0; round < 2000; round++) {
            IMP imp = imp_implementationWithBlock(^(id me) { (void)me; return round; });
            if (((int (*)(id, SEL))imp)(nil, @selector(number)) != round) ++*(_Atomic int *)wrong;
            imp_removeBlock(imp);
        }
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    ends();
    @autoreleasepool { methods(); }
    pthread_t threads[4];
    static _Atomic int wrong = 0;
    for (int index = 0; index < 4; index++) pthread_create(&threads[index], NULL, on_thread, &wrong);
    for (int index = 0; index < 4; index++) pthread_join(threads[index], NULL);
    check(wrong == 0, "four threads make and remove blocks");
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
