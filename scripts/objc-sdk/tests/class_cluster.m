// +alloc invokes +allocWithZone:, as Apple documents for NSObject, so a class cluster written in Objective-C (NSString,
// NSArray, NSDictionary) gives its private subclass to [[Cluster alloc] init] and to +new, a class that inherits the override
// makes its own class, and a class without the override still gets an instance of its own with its variables set to 0.
#include <stdio.h>
#import <objc/NSObject.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}

static int zonedAllocations = 0;
static int sawZone = 0;

@interface Cluster : NSObject
- (int)kind;
@end
@interface ConcreteCluster : Cluster
@end

@implementation Cluster
+ (instancetype)allocWithZone:(struct _NSZone *)zone {
    zonedAllocations++;
    if (zone) sawZone++;
    return self == [Cluster class] ? [ConcreteCluster allocWithZone:zone] : [super allocWithZone:zone];
}
- (int)kind { return 1; }
@end
@implementation ConcreteCluster
- (int)kind { return 2; }
@end

@interface Plain : NSObject {
@public
    int number;
    id object;
}
@end
@implementation Plain
@end

@interface OwnAlloc : NSObject
@end
@implementation OwnAlloc
static int ownAllocations = 0;
+ (instancetype)alloc { ownAllocations++; return [super alloc]; }
@end

int main(void) {
    Cluster *made = [[Cluster alloc] init];
    check(object_getClass(made) == [ConcreteCluster class], "[[Cluster alloc] init] makes the class that +allocWithZone: picks");
    check([made kind] == 2, "the object answers as the class that +allocWithZone: picked");
    check(zonedAllocations == 2, "+alloc sends +allocWithZone: once, and the override sends it once more");
    check(sawZone == 0, "+alloc passes no zone");
    [made release];

    Cluster *fresh = [Cluster new];
    check(object_getClass(fresh) == [ConcreteCluster class], "+new goes through +allocWithZone: too");
    [fresh release];

    zonedAllocations = 0;
    Cluster *concrete = [[ConcreteCluster alloc] init];
    check(object_getClass(concrete) == [ConcreteCluster class], "a subclass that inherits the override makes its own class");
    check(zonedAllocations == 1, "+alloc of a subclass sends the inherited +allocWithZone:");
    [concrete release];

    Plain *plain = [[Plain alloc] init];
    check(object_getClass(plain) == [Plain class], "a class without the override makes its own class");
    check(plain->number == 0 && plain->object == nil, "the variables of a new object are 0");
    [plain release];

    OwnAlloc *own = [[OwnAlloc alloc] init];
    check(object_getClass(own) == [OwnAlloc class] && ownAllocations == 1, "an override of +alloc runs once and can call super");
    [own release];

    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
