// A block is an Objective-C object: ARC retains and releases it like one when another block, a property or a collection holds
// it, and a weak reference to it becomes nil (Apple's "Blocks Programming Topics" and the ARC specification, section 7.5).
#include <stdio.h>
#import <objc/NSObject.h>

typedef int (^number_block)(void);

static int alive = 0;

@interface Held : NSObject
@property int number;
@end
@implementation Held
- (instancetype)init {
    alive++;
    return [super init];
}
- (void)dealloc {
    alive--;
}
@end

@interface Holder : NSObject
@property (nonatomic, strong) id object;
@property (nonatomic, copy) number_block block;
@end
@implementation Holder
@end

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

static number_block numberOf(Held *held) {
    return ^{ return held.number; };
}

static void blockInABlock(void) {
    number_block inner, outer;
    @autoreleasepool {
        Held *held = [Held new];
        held.number = 7;
        inner = numberOf(held);
        number_block kept = inner;
        outer = ^{ return kept() + 1; };
    }
    inner = nil;
    check(alive == 1 && outer() == 8, "a block keeps the block it uses, and that one its object");
    outer = nil;
    check(alive == 0, "both blocks let go of what they held");
}

static void blockAsAnObject(void) {
    @autoreleasepool {
        Holder *holder = [Holder new];
        Held *held = [Held new];
        held.number = 3;
        holder.object = numberOf(held);
        holder.block = holder.object;
        check([holder.object isKindOfClass:[NSObject class]], "a block answers NSObject's messages");
        check(((number_block)holder.object)() == 3 && holder.block() == 3, "a block called from a property of type id");
        id global = ^{ return 5; };
        holder.object = global;
        check(((number_block)holder.object)() == 5, "a block that uses nothing is an object too");
    }
    check(alive == 0, "the properties let go of the blocks");
}

static void weakBlock(void) {
    __weak number_block weak = nil;
    @autoreleasepool {
        Held *held = [Held new];
        number_block strong = numberOf(held);
        weak = strong;
        check(weak != nil, "a weak reference to a block that lives");
    }
    check(weak == nil && alive == 0, "a weak reference to a block becomes nil");
}

int main(void) {
    blockInABlock();
    blockAsAnObject();
    weakBlock();
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
