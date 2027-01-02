// The hooks that an Objective-C Foundation sets or calls in the runtime: objc_setExceptionPreprocessor (sees
// each thrown object once, may replace it, is not asked again by a bare @throw, and returns the function set before),
// objc_clear_deallocating (sets every weak reference to an object that CoreFoundation frees itself to nil), and
// _protocol_getMethodTypeEncoding (the type of a protocol's method with the class names that the public types leave out), and
// objc_setForwardHandler (is asked for the function to call when no class has the method), and _objc_foundation_start (runs once, before the
// first +load). A class and each of its categories have a +load of their own, as Apple's reference of NSObject says.
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#import <objc/NSObject.h>
#import <objc/message.h>
#import <objc/objc-exception.h>
#import <objc/objc-internal.h>
#import <objc/runtime.h>

static int checks = 0;
static int failures = 0;
static void check(int ok, const char *what) {
    checks++;
    if (!ok) { printf("FAILED: %s\n", what); failures++; }
}
// Each phase prints its name first, so a trap names the phase that stopped.
static void phase(const char *name) { printf("phase: %s\n", name); }

static char order[16];
static void note(char letter) { order[strlen(order)] = letter; }
void _objc_foundation_start(void) {
    Class known = objc_getClass("LoadedByCategory");
    note(known && [known new] ? 'F' : '?');
}
@interface Temporary : NSObject
@end
@implementation Temporary
- (void)dealloc {
    note('d');
    [super dealloc];
}
@end
@interface Loaded : NSObject
@end
@interface LoadedBelow : Loaded
@end
@implementation LoadedBelow
+ (void)load { note('b'); }
@end
@implementation Loaded
+ (void)load {
    note('a');
    [[[Temporary alloc] init] autorelease];
}
@end
@interface Loaded (First)
@end
@implementation Loaded (First)
+ (void)load { note('1'); }
@end
@interface Loaded (Second)
@end
@implementation Loaded (Second)
+ (void)load { note('2'); }
@end
@interface LoadedByCategory : NSObject
@end
@implementation LoadedByCategory
@end
@interface LoadedByCategory (Only)
@end
@implementation LoadedByCategory (Only)
+ (void)load {
    note('3');
    [[[Temporary alloc] init] autorelease];
}
@end
__attribute__((constructor)) static void construct(void) { note('c'); }

static void test_loads(void) {
    if (strcmp(order, "Fab123ddc")) printf("  got %s\n", order);
    check(!strcmp(order, "Fab123ddc"),
          "the start of a Foundation, then each +load once: of a superclass, its subclass, the categories, and then what they autoreleased goes, before the constructors");
}

@interface Problem : NSObject
@end
@implementation Problem
@end
@interface Replacement : NSObject
@end
@implementation Replacement
@end

static int seen = 0;
static id lastSeen = nil;
static id watch(id exception) {
    seen++;
    lastSeen = exception;
    return exception;
}

static id substitute = nil;
static id replace(id exception) {
    (void)exception;
    return substitute;
}

static id caught(id thrown) {
    @try {
        @throw thrown;
    } @catch (id exception) {
        return exception;
    }
}

static void test_preprocessor(void) {
    Problem *problem = [[[Problem alloc] init] autorelease];
    objc_exception_preprocessor first = objc_setExceptionPreprocessor(watch);
    check(first && first(problem) == problem, "the function set before the first one returns the exception unchanged");

    check(caught(problem) == problem, "the handler gets the exception that the preprocessor returned");
    check(seen == 1 && lastSeen == problem, "the preprocessor sees the thrown object once");

    id outer = nil;
    @try {
        @try {
            @throw problem;
        } @catch (id exception) {
            @throw;
        }
    } @catch (id exception) {
        outer = exception;
    }
    check(outer == problem && seen == 2, "a bare @throw does not ask the preprocessor again");

    substitute = [[[Replacement alloc] init] autorelease];
    check(objc_setExceptionPreprocessor(replace) == watch, "the setter returns the function set before");
    int clause = 0;
    @try {
        @throw problem;
    } @catch (Problem *exception) {
        clause = 1;
    } @catch (Replacement *exception) {
        clause = exception == substitute ? 2 : 3;
    }
    check(clause == 2, "the class of the returned object picks the @catch clause");
    check([problem retainCount] == 1 && [substitute retainCount] == 1, "both objects keep their count after the handlers end");
    objc_setExceptionPreprocessor(first);
}

static void test_clear_deallocating(void) {
    Problem *problem = [[Problem alloc] init];
    Problem *other = [[Problem alloc] init];
    id one = nil, two = nil, kept = nil;
    objc_initWeak(&one, problem);
    objc_initWeak(&two, problem);
    objc_initWeak(&kept, other);
    objc_clear_deallocating(problem);
    check(one == nil && two == nil, "every weak reference to the object is nil");
    check(objc_loadWeak(&kept) == other, "a weak reference to another object stays");
    objc_clear_deallocating(problem);
    objc_destroyWeak(&one);
    objc_destroyWeak(&two);
    objc_destroyWeak(&kept);
    [problem release];
    [other release];
}

static int freed = 0;
@interface Freed : NSObject
@end
@implementation Freed
- (void)dealloc {
    freed++;
    objc_clear_deallocating(self);
    free(self);
    if (0) [super dealloc];
}
@end

// The runtime keeps the count of an object beside it, by its address.
static void test_address_is_used_again(void) {
    Freed *first = [[Freed alloc] init];
    void *address = first;
    [first retain];
    [first release];
    [first release];
    Freed *next = nil;
    for (int tries = 0; tries < 100 && (void *)next != address; tries++) next = [[Freed alloc] init];
    check((void *)next == address && freed == 1, "a new object gets the address of one that was freed without -[NSObject dealloc]");
    id weak = nil;
    objc_initWeak(&weak, next);
    check(weak == next, "a weak reference to it");
    [next release];
    check(freed == 2 && weak == nil, "its last release deallocates it");
    objc_destroyWeak(&weak);
}

static int tellsWeak = 0, tellsAssociated = 0;
// Keeps its own count, as the objects of CoreFoundation do, and clears what the runtime keeps beside it only when it was told.
@interface Counted : NSObject {
    int count;
    BOOL weak, associated;
}
@end
@implementation Counted
- (id)init {
    count = 1;
    return self;
}
- (id)retain {
    count++;
    return self;
}
- (oneway void)release {
    if (--count) return;
    if (associated) objc_removeAssociatedObjects(self);
    if (weak) objc_clear_deallocating(self);
    free(self);
}
- (BOOL)allowsWeakReference { return count > 0; }
- (BOOL)retainWeakReference {
    if (!count) return NO;
    count++;
    return YES;
}
- (void)_setWeaklyReferenced {
    tellsWeak++;
    weak = YES;
}
- (void)_noteAssociatedObjects {
    tellsAssociated++;
    associated = YES;
}
@end

static void test_own_count(void) {
    static char one, two;
    Counted *counted = [[Counted alloc] init];
    id weak = nil;
    objc_initWeak(&weak, counted);
    check(tellsWeak == 1, "an object with a count of its own hears of a weak reference to it");
    Problem *kept = [[Problem alloc] init];
    id weakKept = nil;
    objc_initWeak(&weakKept, kept);
    objc_setAssociatedObject(counted, &one, kept, OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(counted, &two, kept, OBJC_ASSOCIATION_RETAIN);
    check(tellsAssociated == 1, "and once of its associated objects");
    [kept release];
    check(weakKept == kept, "which it keeps");
    [counted release];
    check(weak == nil, "the weak reference is nil after the last release");
    check(weakKept == nil, "and the associated object is gone");
    objc_destroyWeak(&weak);
    objc_destroyWeak(&weakKept);
}

static id elsewhere = nil, weakElsewhere = nil;
static char elsewhereKey;
static void *use_the_tables(void *done) {
    [objc_loadWeakRetained(&weakElsewhere) release];
    objc_getAssociatedObject(elsewhere, &elsewhereKey);
    __atomic_store_n((int *)done, 1, __ATOMIC_SEQ_CST);
    return NULL;
}
// A method that the runtime sends under one of its locks would wait here for good.
static void await_another_thread(const char *what) {
    static int done;
    done = 0;
    pthread_t thread;
    pthread_create(&thread, NULL, use_the_tables, &done);
    for (int ms = 0; !__atomic_load_n(&done, __ATOMIC_SEQ_CST); ms++) {
        if (ms == 5000) { printf("FAILED: %s holds a lock of the runtime\n", what); _Exit(1); }
        usleep(1000);
    }
    pthread_join(thread, NULL);
}
static int patientInitialized = 0;
@interface Patient : NSObject
@end
@implementation Patient
+ (void)initialize {
    patientInitialized++;
    await_another_thread("+initialize");
}
- (id)retain { return self; }
- (oneway void)release {}
- (void)_setWeaklyReferenced {
    tellsWeak++;
    await_another_thread("-_setWeaklyReferenced");
}
- (void)_noteAssociatedObjects {
    tellsAssociated++;
    await_another_thread("-_noteAssociatedObjects");
}
@end

static void test_notes_without_a_lock(void) {
    static char key;
    elsewhere = [[Problem alloc] init];
    objc_initWeak(&weakElsewhere, elsewhere);
    objc_setAssociatedObject(elsewhere, &elsewhereKey, elsewhere, OBJC_ASSOCIATION_ASSIGN);
    tellsWeak = tellsAssociated = 0;
    // Don't send the class a message first: the associated object must be what makes it run +initialize.
    id patient = class_createInstance(objc_getClass("Patient"), 0), weak = nil;
    check(!patientInitialized, "no message yet");
    objc_setAssociatedObject(patient, &key, elsewhere, OBJC_ASSOCIATION_ASSIGN);
    check(patientInitialized == 1 && tellsAssociated == 1, "a class hears of an associated object after its +initialize");
    objc_initWeak(&weak, patient);
    check(tellsWeak == 1 && weak == patient, "and of a weak reference");
    objc_destroyWeak(&weak);
    objc_destroyWeak(&weakElsewhere);
    objc_removeAssociatedObjects(patient);
    free(patient);
    [elsewhere release];
}

// A root class with a count of its own, as Swift's is. Its metaclass inherits from it, so the class finds its instance methods too.
__attribute__((objc_root_class)) @interface Rooted {
    Class isa;
}
+ (Class)class;
@end
@implementation Rooted
+ (Class)class { return self; }
- (id)retain { return self; }
- (oneway void)release {}
- (id)autorelease { return self; }
- (void)_setWeaklyReferenced { tellsWeak++; }
- (void)_noteAssociatedObjects { tellsAssociated++; }
@end

static void test_class_objects(void) {
    static char key;
    id class = (id)[Rooted class], weak = nil;
    Problem *kept = [[[Problem alloc] init] autorelease];
    tellsWeak = tellsAssociated = 0;
    objc_setAssociatedObject(class, &key, kept, OBJC_ASSOCIATION_RETAIN);
    objc_initWeak(&weak, class);
    check(objc_getAssociatedObject(class, &key) == kept && weak == class, "a class has associated objects and weak references");
    check(tellsAssociated == 0 && tellsWeak == 0, "but it is never freed, so it gets no instance method that notes them");
    objc_destroyWeak(&weak);
    objc_setAssociatedObject(class, &key, nil, OBJC_ASSOCIATION_RETAIN);
}

static id initial = nil;
@interface Fragile : NSObject
+ (int)number;
@end
@implementation Fragile
+ (void)initialize { @throw initial; }
+ (int)number { return 7; }
@end

static void *send_to_fragile(void *number) {
    *(int *)number = [Fragile number];
    return NULL;
}
static void test_initialize_throws(void) {
    initial = [[[Problem alloc] init] autorelease];
    id thrown = nil;
    @try {
        [Fragile number];
    } @catch (id exception) {
        thrown = exception;
    }
    check(thrown == initial, "an exception of +initialize reaches the @catch around the message");
    check([Fragile number] == 7, "the next message does not ask +initialize again");
    int number = 0;
    pthread_t thread;
    pthread_create(&thread, NULL, send_to_fragile, &number);
    pthread_join(thread, NULL);
    check(number == 7, "another thread does not wait for the +initialize that threw");
}

@protocol Base
- (Problem *)first:(Replacement *)argument;
@end
@protocol Derived <Base>
- (void)sixth:(Replacement *)argument;
- (int)second;
+ (Problem *)third;
@optional
- (void)fourth:(Problem *)argument;
- (Problem *)seventh;
+ (Replacement *)fifth;
@end

static int is(const char *types, const char *expected) { return types && strcmp(types, expected) == 0; }

static void test_method_types(void) {
    Protocol *derived = @protocol(Derived);
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(second), YES, YES), "i8@0:4"), "a required instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(sixth:), YES, YES), "v12@0:4@\"Replacement\"8"), "another required instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(seventh), NO, YES), "@\"Problem\"8@0:4"), "another optional instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(third), YES, NO), "@\"Problem\"8@0:4"), "a required class method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(fourth:), NO, YES), "v12@0:4@\"Problem\"8"), "an optional instance method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(fifth), NO, NO), "@\"Replacement\"8@0:4"), "an optional class method");
    check(is(_protocol_getMethodTypeEncoding(derived, @selector(first:), YES, YES), "@\"Problem\"12@0:4@\"Replacement\"8"),
          "a method of a protocol that the protocol adopts");
    check(!_protocol_getMethodTypeEncoding(derived, @selector(second), NO, YES), "no type for a required method asked as optional");
    check(!_protocol_getMethodTypeEncoding(derived, @selector(third), YES, YES), "no type for a class method asked as an instance method");
    check(!_protocol_getMethodTypeEncoding(nil, @selector(second), YES, YES), "no type without a protocol");

    Protocol *made = objc_allocateProtocol("MadeAtRunTime");
    protocol_addMethodDescription(made, @selector(second), "i8@0:4", YES, YES);
    objc_registerProtocol(made);
    check(!_protocol_getMethodTypeEncoding(made, @selector(second), YES, YES), "no type for a protocol made at run time");
}

@interface Receiver : NSObject
- (double)knownHalf:(double)number;
@end
@interface Receiver (Unknown) // no code has these two
- (double)half:(double)number;
- (double)halfThroughStub:(double)number;
- (id)nobodyHasThis;
@end
@interface SubReceiver : Receiver
- (double)halfOfSuper:(double)number;
- (void)askSuper;
@end
@interface Invocation : NSObject
@end
@implementation Invocation
- (SEL)selector { return @selector(half:); }
@end

static int asked = 0;
static id askedFor = nil;
static SEL askedSelector = NULL;
static double forwarded_half(id receiver, SEL sel, double number) { return receiver == askedFor && sel == askedSelector ? number / 2 : -1; }
static IMP forward(id receiver, SEL sel, const char **types) {
    (void)types;
    asked++;
    askedFor = receiver;
    askedSelector = sel;
    return sel == @selector(half:) || sel == @selector(halfThroughStub:) ? (IMP)forwarded_half : NULL;
}

static SEL unrecognized = NULL, unrecognizedBelow = NULL;
@implementation Receiver
- (double)knownHalf:(double)number { return number / 2; }
- (void)doesNotRecognizeSelector:(SEL)sel { unrecognized = sel; @throw self; }
- (id)forwardingTargetForSelector:(SEL)sel { (void)sel; check(0, "the runtime leaves forwardingTargetForSelector: to the handler"); return nil; }
@end
@implementation SubReceiver
- (double)halfOfSuper:(double)number { return [super half:number]; }
- (void)askSuper { [super nobodyHasThis]; }
- (void)doesNotRecognizeSelector:(SEL)sel { unrecognizedBelow = sel; @throw self; }
@end

static void test_forward_handler(void) {
    Receiver *receiver = [[Receiver alloc] init];
    SubReceiver *below = [[SubReceiver alloc] init];
    objc_setForwardHandler((void *)forward, NULL);
    check([receiver half:3] == 1.5 && asked == 1, "the answer of the handler is called with the message's own types");
    check([receiver half:5] == 2.5 && asked == 2, "the handler is asked each time");
    check([below half:7] == 3.5 && askedFor == below, "the handler gets the object that the message was sent to");
    check([below halfOfSuper:9] == 4.5 && askedFor == below, "a message to super is forwarded too");
    check([receiver knownHalf:3] == 1.5 && asked == 4, "the handler is not asked for a method that exists");
    IMP kept = [receiver methodForSelector:@selector(half:)];
    check(((double (*)(id, SEL, double))kept)(receiver, @selector(half:), 3) == 1.5, "-methodForSelector: gives a function that forwards");
    check(class_getMethodImplementation([Receiver class], @selector(half:)) == (IMP)_objc_msgForward && (IMP)_objc_msgForward_stret == (IMP)_objc_msgForward,
          "the implementation of a missing method has a name");
    class_addMethod([Receiver class], @selector(halfThroughStub:), (IMP)_objc_msgForward, "d@:d");
    check([receiver halfThroughStub:3] == 1.5 && [receiver halfThroughStub:5] == 2.5, "a method whose implementation is the one of a missing method is forwarded");
    id thrown = nil;
    @try {
        [receiver nobodyHasThis];
    } @catch (id exception) {
        thrown = exception;
    }
    check(thrown == receiver && unrecognized == @selector(nobodyHasThis), "with no answer the object does not recognize the selector");
    thrown = nil;
    @try {
        [below askSuper];
    } @catch (id exception) {
        thrown = exception;
    }
    check(thrown == below && unrecognizedBelow == @selector(nobodyHasThis), "for a message to super it is the object too, and not its superclass");
    Invocation *invocation = [[Invocation alloc] init];
    unrecognized = NULL;
    @try {
        [receiver forwardInvocation:(NSInvocation *)invocation];
    } @catch (id exception) {
    }
    check(unrecognized == @selector(half:), "-forwardInvocation: of NSObject names the message of the invocation");
    [invocation release];
    check(![receiver respondsToSelector:@selector(half:)], "a forwarded message is no method of the class");
    objc_setForwardHandler(NULL, NULL);
    [below release];
    [receiver release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    void *pool = objc_autoreleasePoolPush();
    phase("+load");
    test_loads();
    phase("the exception preprocessor");
    test_preprocessor();
    phase("an exception of +initialize");
    test_initialize_throws();
    phase("objects that are freed without -[NSObject dealloc]");
    test_clear_deallocating();
    test_address_is_used_again();
    phase("objects with a count of their own");
    test_own_count();
    test_class_objects();
    phase("the notes wait for another thread");
    test_notes_without_a_lock();
    phase("the types of a protocol's methods");
    test_method_types();
    phase("the forward handler");
    test_forward_handler();
    objc_autoreleasePoolPop(pool);
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
