// objc_msgSend cast to the type of a method in a C file, where SEL is a pointer to a struct and id one to another.
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

static double half(id self, SEL sel, double number, long long other) { (void)self, (void)sel; return number / 2 + (double)other; }

int main(void) {
    Class made = objc_allocateClassPair((Class)objc_getClass("NSObject"), "MadeInC", 0);
    class_addMethod(made, sel_registerName("half:and:"), (IMP)half, "d@:dq");
    objc_registerClassPair(made);
    id object = ((id (*)(id, SEL))objc_msgSend)((id)made, sel_registerName("new"));
    check(object && object_getClass(object) == made, "a message to a class");
    double (*send)(id, SEL, double, long long) = (double (*)(id, SEL, double, long long))&objc_msgSend;
    check(send(object, sel_registerName("half:and:"), 3, 1LL << 40) == 1.5 + (double)(1LL << 40), "a message with numbers");
    struct objc_super parent = { object, (Class)objc_getClass("NSObject") };
    check(((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&parent, sel_registerName("self")) == object, "a message to super");
    check(send(NULL, sel_registerName("half:and:"), 3, 1) == 0, "a message to nil");
    check(((void *(*)(void *, void *))objc_msgSend)(object, (void *)sel_registerName("self")) == object, "a message without the types of objc.h");
    ((void (*)(id, SEL))objc_msgSend)(object, sel_registerName("release"));
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
