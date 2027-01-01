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
// Each phase prints its name first, so a trap names the phase that stopped.
static void phase(const char *name) { printf("phase: %s\n", name); }

typedef struct { double x, y, width, height; } Box;
typedef struct { int only; } One;

@interface Parent : NSObject {
@public
    int base;
}
- (int)number;
- (Box)boxMovedBy:(double)distance;
@end
@implementation Parent
- (int)number { return base + 1; }
- (Box)boxMovedBy:(double)distance { return (Box){ base + distance, 6, 7, 8 }; }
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
- (Box)boxOfParent {
    struct objc_super parent = { self, [Parent class] };
    return ((Box (*)(struct objc_super *, SEL, double))objc_msgSendSuper)(&parent, @selector(boxMovedBy:), 10);
}
- (void)layout {}
@end

/* As React Native does it in RCT_CASE of RCTComponentData.mm and __PRIMITIVE_CASE of RCTModuleMethod.mm. */
#define KEPT(result, name, ...) result (*name)(id, SEL, ##__VA_ARGS__) = (__typeof__(name))objc_msgSend

static id (*const sameOfAll)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;

static void test_object(Child *child) {
    ((void (*)(id, SEL, int))objc_msgSend)(child, @selector(add:), 3);
    void (*add)(id, SEL, int) = (void (*)(id, SEL, int))(void *)objc_msgSend;
    add(child, @selector(add:), 4);
    (*(void (*)(id, SEL, int))objc_msgSend)(child, @selector(add:), 5);
    check(child->sum == 12, "a method without a result runs once per call");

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

// The first cast has the type of the second, except that it never returns. Don't make the functions static: then the compiler may take
// the second one first, and nothing goes wrong.
typedef void (*Last)(id, SEL) __attribute__((noreturn));
void send_last(Child *child);
int send_and_go_on(Child *child);
__attribute__((noinline)) void send_last(Child *child) {
    ((Last)objc_msgSend)(child, @selector(fail));
}
__attribute__((noinline)) int send_and_go_on(Child *child) {
    ((void (*)(id, SEL))objc_msgSend)(child, @selector(layout));
    return 1;
}
static void test_noreturn(Child *child) {
    id caught = nil;
    @try {
        send_last(child);
    } @catch (id exception) {
        caught = exception;
    }
    check(caught == child && send_and_go_on(child) == 1, "code after a send runs when another cast of the same type never returns");
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    Child *child = [[Child alloc] init];
    phase("objects");
    test_object(child);
    phase("a class");
    test_class();
    phase("nil");
    test_nil();
    phase("exceptions");
    test_exceptions(child);
    phase("noreturn");
    test_noreturn(child);
    phase("super");
    child->base = 40;
    check([child numberOfParent] == 41 && [child number] == -1, "objc_msgSendSuper runs the method of the superclass on the same object");
    Box box = [child boxOfParent];
    check(box.x == 50 && box.y == 6 && box.width == 7 && box.height == 8, "objc_msgSendSuper with a struct as the result");
    [child release];
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
