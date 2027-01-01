// Swift emits this static inline function into its own object, so its @catch catches only if swift-frontend's
// backend keeps WebAssembly exception handlers.
static inline int GuardedCatch(void (*fn)(void)) {
    @try {
        fn();
    } @catch (id thrown) {
        return 1;
    }
    return 0;
}

void GuardedThrow(void);

// Calls -mix:and:with: by its type, as NSInvocation does, and gives -1 when nothing in the program can. Don't declare the method in
// an Objective-C file: then clang writes that code, and the test passes without patches/swift/0003.
double MixByType(id object);
