// What an Objective-C Foundation calls in the runtime beside the public functions: objc_setExceptionPreprocessor (sees
// each thrown object once, may replace it, is not asked again by a bare @throw, and returns the function set before),
// objc_clear_deallocating (sets every weak reference to an object that CoreFoundation frees itself to nil), and
// _protocol_getMethodTypeEncoding (the type of a protocol's method with the class names that the public types leave out), and
// objc_setForwardHandler (is asked for the function to call when no class has the method).
#include <stdio.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/objc-exception.h>
#import <objc/objc-internal.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

@interface Problem : NSObject
@end
@implementation Problem
@end
@interface Replacement : NSObject
@end
@implementation Replacement
@end

static int seen = 0;
static id lastSeen = nil;
static id watch(id exception) {
    seen++;
    lastSeen = exception;
    return exception;
}

static id substitute = nil;
static id replace(id exception) {
    (void)exception;
    return substitute;
}

static id caught(id thrown) {
    @try {
        @throw thrown;
    } @catch (id exception) {
        return exception;
    }
}

static void test_preprocessor(void) {
    Problem *problem = [[[Problem alloc] init] autorelease];
    objc_exception_preprocessor first = objc_setExceptionPreprocessor(watch);
    check(first && first(problem) == problem, "the function set before the first one returns the exception unchanged");

    check(caught(problem) == problem, "the handler gets the exception that the preprocessor returned");
    check(seen == 1 && lastSeen == problem, "the preprocessor sees the thrown object once");

    id outer = nil;
    @try {
        @try {
            @throw problem;
        } @catch (id exception) {
            @throw;
        }
    } @catch (id exception) {
        outer = exception;
    }
    check(outer == problem && seen == 2, "a bare @throw does not ask the preprocessor again");

    substitute = [[[Replacement alloc] init] autorelease];
    check(objc_setExceptionPreprocessor(replace) == watch, "the setter returns the function set before");
    int clause = 0;
    @try {
        @throw problem;
    } @catch (Problem *exception) {
        clause = 1;
    } @catch (Replacement *exception) {
        clause = exception == substitute ? 2 : 3;
    }
    check(clause == 2, "the class of the returned object picks the @catch clause");
    check([problem retainCount] == 1 && [substitute retainCount] == 1, "both objects keep their count after the handlers end");
    objc_setExceptionPreprocessor(first);
}

static void test_clear_deallocating(void) {
    Problem *problem = [[Problem alloc] init];
    Problem *other = [[Problem alloc] init];
    id one = nil, two = nil, kept = nil;
    objc_initWeak(&one, problem);
    objc_initWeak(&two, problem);
    objc_initWeak(&kept, other);
    objc_clear_deallocating(problem);
    check(one == nil && two == nil, "every weak reference to the object is nil");
    check(objc_loadWeak(&kept) == other, "a weak reference to another object stays");
    objc_clear_deallocating(problem);
    objc_destroyWeak(&one);
    objc_destroyWeak(&two);
    objc_destroyWeak(&kept);
    [problem release];
    [other release];
}

@protocol Base
- (Problem *)first:(Replacement *)argument;
@end
@protocol Derived <Base>
- (int)second;
+ (Problem *)third;
@optional
- (void)fourth:(Problem *)argument;
+ (Replacement *)fifth;
@end

/* Keeps the protocols in the program: one that no code names is not linked. */
@interface Conformer : NSObject <Derived>
@end
@implementation Conformer
- (Problem *)first:(Replacement *)argument { (void)argument; return nil; }
- (int)second { return 2; }
+ (Problem *)third { return nil; }
@end

static int is(const char *types, const char *expected) { return types && strcmp(types, expected) == 0; }

static void test_method_types(void) {
    Protocol *derived = @protocol(Derived);
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(second), YES, YES), "i8@0:4"), "a required instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(third), YES, NO), "@\"Problem\"8@0:4"), "a required class method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(fourth:), NO, YES), "v12@0:4@\"Problem\"8"), "an optional instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(fifth), NO, NO), "@\"Replacement\"8@0:4"), "an optional class method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(first:), YES, YES), "@\"Problem\"12@0:4@\"Replacement\"8"),
          "a method of a protocol that the protocol adopts");
    check(!_protocol_getMethodTypeEncoding(derived, @selector(second), NO, YES), "no type for a required method asked as optional");
    check(!_protocol_getMethodTypeEncoding(derived, @selector(third), YES, YES), "no type for a class method asked as an instance method");
    check(!_protocol_getMethodTypeEncoding(nil, @selector(second), YES, YES), "no type without a protocol");

    Protocol *made = objc_allocateProtocol("MadeAtRunTime");
    protocol_addMethodDescription(made, @selector(second), "i8@0:4", YES, YES);
    objc_registerProtocol(made);
    check(!_protocol_getMethodTypeEncoding(made, @selector(second), YES, YES), "no type for a protocol made at run time");
}

@interface Receiver : NSObject
- (double)knownHalf:(double)number;
@end
@interface Receiver (Unknown) // no code has these two
- (double)half:(double)number;
- (id)nobodyHasThis;
@end
@interface SubReceiver : Receiver
- (double)halfOfSuper:(double)number;
@end

static int asked = 0;
static id askedFor = nil;
static SEL askedSelector = NULL;
static double forwarded_half(id receiver, SEL sel, double number) { return receiver == askedFor && sel == askedSelector ? number / 2 : -1; }
static IMP forward(id receiver, SEL sel) {
    asked++;
    askedFor = receiver;
    askedSelector = sel;
    return sel == @selector(half:) ? (IMP)forwarded_half : NULL;
}

static SEL unrecognized = NULL;
@implementation Receiver
- (double)knownHalf:(double)number { return number / 2; }
- (void)doesNotRecognizeSelector:(SEL)sel { unrecognized = sel; @throw self; }
- (id)forwardingTargetForSelector:(SEL)sel { (void)sel; check(0, "the runtime leaves forwardingTargetForSelector: to the handler"); return nil; }
@end
@implementation SubReceiver
- (double)halfOfSuper:(double)number { return [super half:number]; }
@end

static void test_forward_handler(void) {
    Receiver *receiver = [[Receiver alloc] init];
    SubReceiver *below = [[SubReceiver alloc] init];
    objc_setForwardHandler((void *)forward, NULL);
    check([receiver half:3] == 1.5 && asked == 1, "the answer of the handler is called with the message's own types");
    check([receiver half:5] == 2.5 && asked == 2, "the handler is asked each time");
    check([below half:7] == 3.5 && askedFor == below, "the handler gets the object that the message was sent to");
    check([below halfOfSuper:9] == 4.5 && askedFor == below, "a message to super is forwarded too");
    check([receiver knownHalf:3] == 1.5 && asked == 4, "the handler is not asked for a method that exists");
    id thrown = nil;
    @try {
        [receiver nobodyHasThis];
    } @catch (id exception) {
        thrown = exception;
    }
    check(thrown == receiver && unrecognized == @selector(nobodyHasThis), "with no answer the object does not recognize the selector");
    check(![receiver respondsToSelector:@selector(half:)], "a forwarded message is no method of the class");
    objc_setForwardHandler(NULL, NULL);
    [below release];
    [receiver release];
}

int main(void) {
    void *pool = objc_autoreleasePoolPush();
    check([Conformer conformsToProtocol:@protocol(Derived)], "the class adopts the protocol");
    test_preprocessor();
    test_clear_deallocating();
    test_method_types();
    test_forward_handler();
    objc_autoreleasePoolPop(pool);
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
