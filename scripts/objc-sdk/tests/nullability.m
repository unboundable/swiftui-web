// Don't declare these methods in their interface: clang compares the nullability of a definition with NSObject.h only without that, and then
// refuses one that says the opposite. AppAuth defines `- (nullable instancetype)init` in this way, and it compiles for iOS.
#include <stdio.h>
#import <objc/NSObject.h>

@interface Refusing : NSObject
@end
@implementation Refusing
- (nullable instancetype)init { return nil; }
+ (nullable instancetype)new { return nil; }
- (nullable id)copy { return nil; }
- (nullable Class)superclass { return Nil; }
- (nullable IMP)methodForSelector:(nullable SEL)selector { return NULL; }
- (BOOL)isKindOfClass:(nullable Class)class { return !class; }
@end

@interface Promising : NSObject
@end
@implementation Promising
- (nonnull instancetype)init { return [super init]; }
- (BOOL)isEqual:(nonnull id)object { return object == self; }
- (nonnull id)performSelector:(nonnull SEL)selector { return self; }
@end

int main(void) {
    Refusing *bare = [Refusing alloc];
    Promising *made = [[Promising alloc] init];
    int good = ![Refusing new] && ![bare copy] && ![bare superclass] && ![bare methodForSelector:NULL] && [bare isKindOfClass:Nil] && ![bare init];
    good = good && [made isEqual:made] && [made performSelector:@selector(copy)] == made;
    puts(good ? "8 checks, 0 failures" : "FAILED: a method of a class that says more of nullability than NSObject.h");
    return !good;
}
