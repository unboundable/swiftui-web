// objc_msgSend and objc_msgSendSuper cast to the type of a method: called at once or kept in a local or a static
// variable, with arguments and results of every kind, sent to an object, a class and nil.
#include <stdio.h>
#include <string.h>
#import <objc/NSObject.h>
#import <objc/message.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

typedef struct { double x, y, width, height; } Box;
typedef struct { int only; } One;

@interface Parent : NSObject {
@public
    int base;
}
- (int)number;
@end
@implementation Parent
- (int)number { return base + 1; }
@end

@interface Child : Parent {
@public
    int sum;
    Box box;
}
@end
@implementation Child
+ (id)named:(const char *)name { return strcmp(name, "child") == 0 ? self : nil; }
- (int)number { return -1; }
- (void)add:(int)number { sum += number; }
- (id)same:(id)object { return object; }
- (double)half:(double)number of:(float)other { return number / 2 + other; }
- (long long)big:(long long)number small:(signed char)small { return number * small; }
- (BOOL)isNegative:(short)number { return number < 0; }
- (void)setBox:(Box)value { box = value; }
- (Box)boxMovedBy:(double)distance { Box moved = box; moved.x += distance; return moved; }
- (One)one:(One)value { value.only++; return value; }
- (void)fail { @throw self; }
- (int)numberOfParent {
    struct objc_super parent = { self, [Parent class] };
    return ((int (*)(struct objc_super *, SEL))objc_msgSendSuper)(&parent, @selector(number));
}
@end

/* As React Native's RCT_CONVERT macros do it. */
#define KEPT(result, name, ...) result (*name)(id, SEL, ##__VA_ARGS__) = (__typeof__(name))objc_msgSend

static id (*const sameOfAll)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;

static void test_object(Child *child) {
    ((void (*)(id, SEL, int))objc_msgSend)(child, @selector(add:), 3);
    void (*add)(id, SEL, int) = (void (*)(id, SEL, int))(void *)objc_msgSend;
    add(child, @selector(add:), 4);
    check(child->sum == 7, "a method without a result runs once per call");

    KEPT(id, same, id);
    check(same(child, @selector(same:), child) == child, "an object as argument and result");
    static id (*inFunction)(id, SEL, id) = (void *)objc_msgSend;
    id (*address)(id, SEL, id) = (id (*)(id, SEL, id))&objc_msgSend;
    static id (*staticAddress)(id, SEL, id) = (id (*)(id, SEL, id))(&objc_msgSend);
    check(address(child, @selector(same:), child) == child && staticAddress(child, @selector(same:), child) == child, "the function with an address sign");
    check(sameOfAll(child, @selector(same:), child) == child && inFunction(child, @selector(same:), child) == child, "the value of a static variable");
    KEPT(double, half, double, float);
    check(half(child, @selector(half:of:), 3, 0.25f) == 1.75, "floating point arguments and result");
    KEPT(long long, big, long long, signed char);
    check(big(child, @selector(big:small:), 1LL << 40, -3) == -3 * (1LL << 40), "a 64-bit and an 8-bit argument");
    KEPT(BOOL, isNegative, short);
    check(isNegative(child, @selector(isNegative:), -5) && !isNegative(child, @selector(isNegative:), 5), "a 16-bit argument and a BOOL");

    KEPT(void, setBox, Box);
    setBox(child, @selector(setBox:), (Box){ 1, 2, 3, 4 });
    Box moved = ((Box (*)(id, SEL, double))objc_msgSend)(child, @selector(boxMovedBy:), 10);
    check(moved.x == 11 && moved.y == 2 && moved.width == 3 && moved.height == 4, "a struct of four numbers as argument and result");
    KEPT(One, one, One);
    check(one(child, @selector(one:), (One){ 41 }).only == 42, "a struct of one number as argument and result");
}

static void test_class(void) {
    Class found = ((Class (*)(Class, SEL, const char *))objc_msgSend)([Child class], @selector(named:), "child");
    check(found == [Child class], "a class as receiver");
}

static void test_nil(void) {
    KEPT(Box, boxMovedBy, double);
    Box box = { 1, 1, 1, 1 };
    box = boxMovedBy(nil, @selector(boxMovedBy:), 10);
    check(box.x == 0 && box.y == 0 && box.width == 0 && box.height == 0, "nil gives a struct of zeros");
    KEPT(double, half, double, float);
    KEPT(id, same, id);
    KEPT(void, add, int);
    add(nil, @selector(add:), 1);
    check(half(nil, @selector(half:of:), 3, 1) == 0 && same(nil, @selector(same:), nil) == nil, "nil gives zero");
}

static void test_exceptions(Child *child) {
    KEPT(void, fail);
    id caught = nil;
    @try {
        fail(child, @selector(fail));
    } @catch (id exception) {
        caught = exception;
    }
    check(caught == child, "an exception of the method reaches the caller");
}

int main(void) {
    Child *child = [[Child alloc] init];
    test_object(child);
    test_class();
    test_nil();
    test_exceptions(child);
    child->base = 40;
    check([child numberOfParent] == 41 && [child number] == -1, "objc_msgSendSuper runs the method of the superclass on the same object");
    [child release];
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
