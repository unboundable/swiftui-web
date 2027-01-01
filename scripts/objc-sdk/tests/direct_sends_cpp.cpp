// objc_msgSend cast in a C++ file, as metal-cpp does it (NS::Object::sendMessage): reinterpret_cast of its address, in a template, with a
// receiver of type const void *, kept in a const variable. Besides that, the cast called at once, and a reference.
#include <objc/message.h>
#include <objc/runtime.h>
#include <cstdio>

static int checks = 0;
static int failures = 0;
static void check(bool ok, const char *what) {
    checks++;
    if (!ok) { std::printf("FAILED: %s\n", what); failures++; }
}

template <typename Result, typename... Arguments> Result send(const void *object, SEL selector, Arguments... arguments) {
    using Send = Result (*)(const void *, SEL, Arguments...);
    const Send method = reinterpret_cast<Send>(&objc_msgSend);
    return (*method)(object, selector, arguments...);
}

int main() {
    const void *type = objc_getClass("NSObject");
    const void *object = send<const void *>(type, sel_registerName("new"));
    check(object != nullptr, "a message to a class");
    check(send<const void *>(object, sel_registerName("self")) == object, "a message to an object");
    check(send<signed char>(object, sel_registerName("isKindOfClass:"), type) == 1, "a message with an argument");
    using Self = const void *(const void *, SEL);
    check(reinterpret_cast<Self *>(&objc_msgSend)(object, sel_registerName("self")) == object, "a cast that is called at once");
    check(reinterpret_cast<Self &>(objc_msgSend)(object, sel_registerName("self")) == object, "a reference");
    Self &kept = reinterpret_cast<Self &>(objc_msgSend);
    check(kept(object, sel_registerName("self")) == object, "a reference in a variable");
    static Self &constant = reinterpret_cast<Self &>(objc_msgSend);
    check(constant(object, sel_registerName("self")) == object, "a reference in a static variable");
    send<void>(object, sel_registerName("release"));
    std::printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
