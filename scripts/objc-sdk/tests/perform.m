// -performSelector: with more or fewer objects than the method takes. An extra object is dropped, as on Apple's platforms, and an app
// relies on it when the action of a timer or a notification has no parameter. A missing one is nil here, where Apple's runtime leaves
// it undefined.
#include <stdio.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/objc-internal.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}
// Each phase prints its name first, so a trap names the phase that stopped.
static void phase(const char *name) { printf("phase: %s\n", name); }

@interface Target : NSObject {
@public
    int calls;
    id first, second;
    BOOL flag;
}
@end
@implementation Target
- (void)nothing { calls++; }
- (void)one:(id)a { calls++; first = a; }
- (void)two:(id)a and:(id)b { calls++; first = a; second = b; }
- (id)answer { return self; }
- (id)answerTo:(id)a { return a; }
- (int)number { return 7; }
- (long long)big:(id)a { first = a; return 8; }
- (double)fraction { calls++; return 0.5; }
- (float)fractionOf:(id)a { first = a; return 0.5f; }
- (void)setFlag:(BOOL)value { flag = value; }
- (void)count:(int[3])values { calls = values[2]; }
@end
@interface Target (Added)
- (id)added;
- (id)addedTo:(id)a;
@end
static id added(id self, SEL sel) { (void)sel; return self; }
static id added_to(id self, SEL sel, id a) { (void)self, (void)sel; return a; }

@protocol Work
- (void)unknown;
- (void)run:(void (^)(void))block;
@end
static void forwarded(id self, SEL sel) { (void)sel; ((Target *)self)->calls += 10; }
static void forwarded_run(id self, SEL sel, void (^block)(void)) { (void)self, (void)sel; block(); }
static int asked = 0;
static IMP forward(id receiver, SEL sel, const char **types) {
    (void)receiver;
    asked++;
    if (types) *types = _protocol_getMethodTypeEncoding(@protocol(Work), sel, YES, YES);
    return sel == @selector(unknown) ? (IMP)forwarded : (IMP)forwarded_run;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    phase("no parameter");
    Target *target = [[Target alloc] init], *a = [[Target alloc] init], *b = [[Target alloc] init];
    [target performSelector:@selector(nothing)];
    [target performSelector:@selector(nothing) withObject:a];
    [target performSelector:@selector(nothing) withObject:a withObject:b];
    check(target->calls == 3, "a method without a parameter runs with no, one and two objects");

    phase("one and two parameters");
    [target performSelector:@selector(one:) withObject:a withObject:b];
    check(target->calls == 4 && target->first == a, "a method with one parameter gets the first of two objects");
    target->first = b;
    [target performSelector:@selector(one:)];
    check(target->calls == 5 && target->first == nil, "a parameter without an object is nil");

    [target performSelector:@selector(two:and:) withObject:a withObject:b];
    check(target->first == a && target->second == b, "two parameters get two objects");
    [target performSelector:@selector(two:and:) withObject:b];
    check(target->first == b && target->second == nil, "the second of two parameters is nil with one object");

    phase("results");
    check([target performSelector:@selector(answer) withObject:a] == target, "an extra object does not change the result");
    check([target performSelector:@selector(answerTo:)] == nil, "the result of a method that got nil");
    check((int)[target performSelector:@selector(number) withObject:a] == 7, "a result that is a number");
    check((int)[target performSelector:@selector(big:) withObject:b withObject:a] == 8 && target->first == b, "a 64-bit result");
    [target performSelector:@selector(fraction) withObject:a];
    [target performSelector:@selector(fractionOf:)];
    check(target->calls == 8 && target->first == nil, "methods that give a floating point number");
    target->flag = YES;
    [target performSelector:@selector(setFlag:) withObject:nil];
    check(target->flag == NO, "nil is NO as a BOOL");

    phase("an array");
    int values[3] = { 1, 2, 3 };
    Target *counter = [[Target alloc] init];
    [counter performSelector:@selector(count:) withObject:(id)values];
    check(counter->calls == 3, "a parameter that is declared as an array is a pointer");

    phase("methods that were added without their types");
    class_addMethod(Target.class, @selector(added), (IMP)added, NULL);
    class_addMethod(Target.class, @selector(addedTo:), (IMP)added_to, NULL);
    check([target performSelector:@selector(added)] == target, "the number of objects says how to call a method without types");
    check([target performSelector:@selector(addedTo:) withObject:a] == a, "and with one object");

    phase("a forwarded message");
    objc_setForwardHandler((void *)forward, NULL);
    [target performSelector:@selector(unknown) withObject:a];
    check(target->calls == 18 && asked == 1, "a forwarded message is called with the types of its function, and the handler is asked once");
    __block int ran = 0;
    [target performSelector:@selector(run:) withObject:(id) ^{ ran++; }];
    check(ran == 1, "a block as the parameter of a forwarded message");

    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
