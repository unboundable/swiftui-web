// -performSelector: with more or fewer objects than the method takes, which Apple's runtime allows: an extra object is dropped and a
// missing one is nil. An app relies on it when the action of a timer or a notification has no parameter.
#include <stdio.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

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
@end

static void forwarded(id self, SEL sel) { (void)sel; ((Target *)self)->calls += 10; }
static IMP forward(id receiver, SEL sel) { (void)receiver; return sel == @selector(unknown) ? (IMP)forwarded : NULL; }
static const char *types(id receiver, SEL sel) { (void)receiver; return sel == @selector(unknown) ? "v8@0:4" : NULL; }
@interface Target (Unknown)
- (void)unknown;
@end

int main(void) {
    Target *target = [[Target alloc] init], *a = [[Target alloc] init], *b = [[Target alloc] init];
    [target performSelector:@selector(nothing)];
    [target performSelector:@selector(nothing) withObject:a];
    [target performSelector:@selector(nothing) withObject:a withObject:b];
    check(target->calls == 3, "a method without a parameter runs with no, one and two objects");

    [target performSelector:@selector(one:) withObject:a withObject:b];
    check(target->calls == 4 && target->first == a, "a method with one parameter gets the first of two objects");
    target->first = b;
    [target performSelector:@selector(one:)];
    check(target->calls == 5 && target->first == nil, "a parameter without an object is nil");

    [target performSelector:@selector(two:and:) withObject:a withObject:b];
    check(target->first == a && target->second == b, "two parameters get two objects");
    [target performSelector:@selector(two:and:) withObject:b];
    check(target->first == b && target->second == nil, "the second of two parameters is nil with one object");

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

    objc_setForwardHandler((void *)forward, NULL);
    objc_setForwardTypes(types);
    [target performSelector:@selector(unknown) withObject:a];
    check(target->calls == 18, "a forwarded message is called with the types of its function");

    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
