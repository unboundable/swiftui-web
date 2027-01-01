// What an Objective-C Foundation calls in the runtime beside the public functions: objc_setExceptionPreprocessor (sees
// each thrown object once, may replace it, is not asked again by a bare @throw, and returns the function set before),
// objc_clear_deallocating (sets every weak reference to an object that CoreFoundation frees itself to nil), and
// _protocol_getMethodTypeEncoding (the type of a protocol's method with the class names that the public types leave out).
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

int main(void) {
    void *pool = objc_autoreleasePoolPush();
    check([Conformer conformsToProtocol:@protocol(Derived)], "the class adopts the protocol");
    test_preprocessor();
    test_clear_deallocating();
    test_method_types();
    objc_autoreleasePoolPop(pool);
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
