// BOOL is bool, as <objc/objc.h> of 64-bit iOS says: any number but 0 is YES, and its type is B to the runtime.
#include <stdio.h>
#include <string.h>
#include <type_traits>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(bool ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

@interface Lamp : NSObject
@property (getter=isLit) BOOL lit;
- (BOOL)has:(int)flag in:(int)flags;
@end
@implementation Lamp
- (BOOL)has:(int)flag in:(int)flags { return flags & flag; }
@end

int main() {
    volatile int flags = 0x300;
    BOOL found = flags & 0x100;
    check(found, "a flag above the eighth bit");
    Lamp *lamp = [Lamp new];
    check([lamp has:0x200 in:flags] && ![lamp has:0x400 in:flags], "as the result of a method");
    lamp.lit = flags & 0x100;
    check(lamp.isLit, "as the value of a property");
    auto set_lit = (void (*)(id, SEL, BOOL))objc_msgSend;
    set_lit(lamp, @selector(setLit:), flags & 0x400);
    bool cleared = !lamp.isLit;
    set_lit(lamp, @selector(setLit:), flags & 0x200);
    check(cleared && lamp.isLit, "and as an argument");
    check(__OBJC_BOOL_IS_BOOL, "the type that clang itself gives YES");
    check(std::is_same_v<BOOL, bool>, "BOOL and bool are one type");
    check(!strcmp(@encode(BOOL), "B") && !strcmp(@encode(__typeof__(YES)), "B"), "its type");
    check(method_getTypeEncoding(class_getInstanceMethod(Lamp.class, @selector(isLit)))[0] == 'B', "the type of a method");
    check(!strncmp(property_getAttributes(class_getProperty(Lamp.class, "lit")), "TB,", 3), "the type of a property");
    if (failures) return printf("%d of %d checks failed\n", failures, checks), 1;
    printf("all %d checks pass\n", checks);
}
