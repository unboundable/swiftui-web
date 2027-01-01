// Without ARC a copied block retains the objects it uses, and releases them when it goes; a __block variable is not retained
// (Apple's "Blocks Programming Topics", Object and Block Variables).
#include <stdio.h>
#include <Block.h>
#import <objc/NSObject.h>

static int alive = 0;

@interface Held : NSObject
@end
@implementation Held
- (instancetype)init {
    alive++;
    return [super init];
}
- (void)dealloc {
    alive--;
    [super dealloc];
}
@end

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

// +load runs before every constructor of the runtime that has no priority of its own.
static Held *(^copiedInLoad)(void);
@interface Loaded : NSObject
@end
@implementation Loaded
+ (void)load {
    Held *held = [Held new];
    copiedInLoad = Block_copy(^{ return held; });
    [held release];
}
@end

// Each phase prints its name first, so a trap names the phase that stopped.
static void phase(const char *name) { printf("phase: %s\n", name); }

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    phase("blocks that retain their objects");
    check(alive == 1, "a block copied in +load retains its object");
    Block_release(copiedInLoad);
    check(alive == 0, "and releases it");

    Held *held = [Held new];
    Held *(^block)(void) = Block_copy(^{ return held; });
    [held release];
    check(alive == 1 && block() == held, "a copied block retains its object");
    Block_release(block);
    check(alive == 0, "the block releases its object");

    phase("a __block variable");
    __block Held *loose = [Held new];
    Held *(^user)(void) = Block_copy(^{ return loose; });
    check([loose retainCount] == 1, "a __block object is not retained");
    [loose release];
    check(alive == 0, "so its owner alone keeps it");
    Block_release(user);

    phase("a block that gets messages");
    int base = 2;
    id object = Block_copy(^{ return base; });
    check([object retain] == object, "a block takes -retain");
    [object release];
    check(((int (^)(void))object)() == 2, "and lives until the last -release");
    [object release];

    id local = ^{ return base; };
    check([local retain] == local && [local autorelease] == local, "a block on the stack is not counted");
    [local release];
    int (^copied)(void) = [local copy];
    check((id)copied != local && copied() == 2, "-copy moves it to the heap");
    [copied release];
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
