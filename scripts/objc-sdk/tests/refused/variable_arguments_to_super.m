// on WebAssembly a cast of objc_msgSendSuper cannot have ... in its type; write the types of the method's parameters, or a message expression for a method with variable arguments
#import <objc/NSObject.h>
#import <objc/message.h>

void append(struct objc_super *parent, id format) { ((void (*)(struct objc_super *, SEL, id, ...))objc_msgSendSuper)(parent, @selector(appendFormat:), format, 3); }
