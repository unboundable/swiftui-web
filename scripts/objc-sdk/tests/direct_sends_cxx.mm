// The three ways in which React Native 0.89 casts objc_msgSend, all in Objective-C++: a typed pointer that a copied block keeps and
// calls (RCTComponentData.mm, RCTModuleMethod.mm), a cast that is called at once (RCTComponentData.mm), and one in a template
// (RCTInteropTurboModule.mm), with the results that it uses.
// The block calls through a pointer that the compiler cannot see through, so the type of the function itself is checked too.
#include <cstdio>
#include <cstring>
#include <Block.h>
#import <objc/NSObject.h>
#import <objc/message.h>

static int checks = 0;
static int failures = 0;
static void check(bool ok, const char *what) {
    checks++;
    if (!ok) { std::printf("FAILED: %s\n", what); failures++; }
}

@interface Converter : NSObject
@end
@implementation Converter
+ (float)CGFloat:(id)json { (void)json; return 0.25f; }
+ (unsigned char)uint8_t:(id)json { (void)json; return 200; }
+ (short)int16_t:(id)json { (void)json; return -5; }
+ (double)double:(id)json { (void)json; return 1e300; }
+ (long long)int64_t:(id)json { (void)json; return -(1LL << 40); }
+ (SEL)SEL:(id)json { (void)json; return @selector(release); }
+ (const char *)text:(id)json { (void)json; return "text"; }
+ (id)self:(id)json { return json; }
@end

template <typename T> static void through_block(id target, SEL selector, id json, T expected, const char *what) {
    T (*convert)(id, SEL, id) = (__typeof__(convert))objc_msgSend;
    __block T result = T();
    void (^call)(id) = Block_copy(^(id value) { result = convert(target, selector, value); });
    call(json);
    Block_release(call);
    check(result == expected, what);
}

template <typename T> static T converted(SEL selector, id json) {
    T (*convert)(id, SEL, id) = (T (*)(id, SEL, id))objc_msgSend;
    return convert([Converter class], selector, json);
}

int main() {
    id target = [Converter class], json = [[NSObject alloc] init];
    through_block<float>(target, @selector(CGFloat:), json, 0.25f, "a float through a block");
    through_block<unsigned char>(target, @selector(uint8_t:), json, 200, "an unsigned char through a block");
    through_block<short>(target, @selector(int16_t:), json, -5, "a short through a block");
    through_block<double>(target, @selector(double:), json, 1e300, "a double through a block");
    through_block<long long>(target, @selector(int64_t:), json, -(1LL << 40), "a 64-bit integer through a block");
    through_block<SEL>(target, @selector(SEL:), json, @selector(release), "a selector through a block");
    through_block<id>(target, @selector(self:), json, json, "an object through a block");
    check(converted<unsigned char>(@selector(uint8_t:), json) == 200 && converted<short>(@selector(int16_t:), json) == -5, "small numbers in a template");
    check(std::strcmp(converted<const char *>(@selector(text:), json), "text") == 0, "a C string in a template");
    check(((id (*)(id, SEL, id))objc_msgSend)(target, @selector(self:), json) == json, "a cast that is called at once");
    check(reinterpret_cast<id (*)(id, SEL, id)>(&objc_msgSend)(target, @selector(self:), json) == json, "a reinterpret_cast");
    [json release];
    std::printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
