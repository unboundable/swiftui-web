// What NSInvocation and -forwardInvocation: need: a call to a method, and an answer to a message, whose type the code learns at run
// time. The compiler writes both for each type of a method or a message (patches/llvm-project/0007).
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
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

typedef struct { double x, y; } Point;
typedef struct { double value; } Wrapped;

@interface Shape : NSObject {
@public
    int calls;
}
@end
@implementation Shape
- (void)nothing { calls++; }
- (int)small:(signed char)a and:(unsigned short)b { return a + b; }
- (long long)big:(long long)a { return a * 2; }
- (float)single:(float)a { return a / 2; }
- (double)all:(int)a big:(long long)b single:(float)c fraction:(double)d object:(id)e { return a + b + c + d + (e == self); }
- (Point)move:(Point)from by:(double)distance { return (Point){ from.x + distance, from.y - distance }; }
- (Wrapped)wrap:(Wrapped)a { return (Wrapped){ a.value + 1 }; }
- (void)fail:(id)object { @throw object; }
@end

static const objc_signature *signature(const char *type) {
    const objc_signature *found = NULL;
    for (const objc_signature *each = __start_objc_signatures; each < __stop_objc_signatures; each++) {
        if (strcmp(each->type, type)) continue;
        // libobjc has methods of these types too, and the linker keeps one record of each (patches/llvm-project/0008).
        check(!found, type);
        found = each;
    }
    if (found) return found;
    printf("FAILED: no code for the type %s\n", type);
    exit(1);
}

static id as_id(uint64_t slot) { return (id)(uintptr_t)slot; }
static uint64_t slot_f(float value) { uint64_t slot = 0; memcpy(&slot, &value, sizeof value); return slot; }
static uint64_t slot_d(double value) { uint64_t slot = 0; memcpy(&slot, &value, sizeof value); return slot; }
static double as_d(uint64_t slot) { double value; memcpy(&value, &slot, sizeof value); return value; }
static float as_f(uint64_t slot) { float value; memcpy(&value, &slot, sizeof value); return value; }

static uint64_t call(Shape *shape, SEL selector, const char *type, uint64_t *arguments) {
    uint64_t result = 0;
    int first = *type == 's';
    arguments[first] = (uintptr_t)shape;
    arguments[first + 1] = (uintptr_t)(void *)selector;
    signature(type)->call(objc_msgLookup(shape, selector), arguments, &result);
    return result;
}

static void calls(void) {
    Shape *shape = [[Shape alloc] init];
    uint64_t slots[8] = { 0 };
    call(shape, @selector(nothing), "vii", slots);
    check(shape->calls == 1, "a method without a result");
    slots[2] = (uint32_t)-5, slots[3] = 300;
    check((int32_t)call(shape, @selector(small:and:), "iiiii", slots) == 295, "small integers");
    slots[2] = (uint64_t)-3000000000LL;
    check((int64_t)call(shape, @selector(big:), "liil", slots) == -6000000000LL, "64-bit integers");
    slots[2] = slot_f(5);
    check(as_f(call(shape, @selector(single:), "fiif", slots)) == 2.5f, "a float");
    slots[2] = 1, slots[3] = 20, slots[4] = slot_f(300), slots[5] = slot_d(0.5), slots[6] = (uintptr_t)shape;
    check(as_d(call(shape, @selector(all:big:single:fraction:object:), "diiilfdi", slots)) == 322.5, "each kind of parameter in one call");
    Point from = { 1, 2 }, to = { 0, 0 };
    slots[0] = (uintptr_t)&to, slots[3] = (uintptr_t)&from, slots[4] = slot_d(10);
    call(shape, @selector(move:by:), "siiiid", slots);
    check(to.x == 11 && to.y == -8 && from.x == 1, "a struct as a parameter and as the result");
    slots[2] = slot_d(6);
    check(as_d(call(shape, @selector(wrap:), "diid", slots)) == 7, "a struct with one field is that field");
    id caught = nil;
    slots[2] = (uintptr_t)shape;
    @try { call(shape, @selector(fail:), "viii", slots); } @catch (id thrown) { caught = thrown; }
    check(caught == shape, "an exception goes through the call");
}

// No class has these, so only the messages below give the compiler their types.
@interface NSObject (Unknown)
- (void)note:(id)object;
- (double)sum:(double)a of:(long long)b and:(float)c with:(short)d;
- (Point)corner:(Point)from;
- (unsigned char)letter;
- (signed char)level;
- (double)pair:(long long)a :(long long)b;
- (id)echo:(id)a :(id)b :(id)c :(id)d;
- (void)refuse:(id)object;
@end

static const char *expected;
static struct { uint64_t slots[10]; int is_struct, count; } seen;
void objc_forwardFrame(uint64_t *arguments, uint64_t *result, int is_struct) {
    seen.is_struct = is_struct;
    seen.count++;
    memcpy(seen.slots, arguments, (strlen(expected) - 1) * sizeof *arguments);
    SEL selector = (SEL)(uintptr_t)arguments[is_struct + 1];
    if (selector == @selector(sum:of:and:with:)) *result = slot_d(as_d(arguments[2]) + (int64_t)arguments[3] + as_f(arguments[4]) + (short)arguments[5]);
    if (selector == @selector(corner:)) *(Point *)(uintptr_t)arguments[0] = (Point){ ((Point *)(uintptr_t)arguments[3])->y, 9 };
    if (selector == @selector(letter)) *result = 'x';
    if (selector == @selector(level)) *result = (uint32_t)-1;
    if (selector == @selector(pair::)) *result = slot_d((double)((int64_t)arguments[2] + (int64_t)arguments[3]));
    if (selector == @selector(echo::::)) *result = arguments[5];
    if (selector == @selector(refuse:)) @throw as_id(arguments[2]);
}
static IMP forward(id receiver, SEL selector, const char **types) { (void)receiver, (void)selector, (void)types; return signature(expected)->forward; }

static void forwards(void) {
    objc_setForwardHandler((void *)forward, NULL);
    NSObject *object = [[NSObject alloc] init], *other = [[NSObject alloc] init];
    expected = "viii";
    [object note:other];
    check(seen.count == 1 && as_id(seen.slots[0]) == object && (SEL)(uintptr_t)seen.slots[1] == @selector(note:) && as_id(seen.slots[2]) == other,
          "the receiver, the selector and an object arrive");
    expected = "diidlfi";
    check([object sum:0.5 of:-3000000000LL and:0.25f with:-7] == -3000000006.25, "a number of each kind arrives, and a result comes back");
    expected = "siiii";
    Point corner = [object corner:(Point){ 3, 4 }];
    check(seen.is_struct && corner.x == 4 && corner.y == 9, "a struct as the result");
    expected = "iii";
    check([object letter] == 'x' && !seen.is_struct, "a small result");
    check([object level] < 0, "a small result with a sign");
    expected = "iiiiiii";
    check([object echo:nil :nil :nil :other] == other, "four objects");
    // Don't send this one as a message: the cast alone must give the compiler the type.
    expected = "diill";
    check(((double (*)(id, SEL, long long, long long))objc_msgSend)(object, @selector(pair::), 3, 1LL << 40) == (double)((1LL << 40) + 3),
          "a message through a cast of objc_msgSend");
    expected = "viii";
    id caught = nil;
    @try { [object refuse:other]; } @catch (id thrown) { caught = thrown; }
    check(caught == other, "an exception goes through the message");
}

static void *on_thread(void *at) {
    (void)at;
    NSObject *object = [[NSObject alloc] init];
    expected = "iii";
    check([object letter] == 'x', "a message to forward on another thread");
    Shape *shape = [[Shape alloc] init];
    uint64_t slots[3];
    call(shape, @selector(nothing), "vii", slots);
    check(shape->calls == 1, "a call by type on another thread");
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    calls();
    forwards();
    pthread_t thread;
    pthread_create(&thread, NULL, on_thread, NULL);
    pthread_join(thread, NULL);
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
