// on WebAssembly objc_msgSendSuper has no function for a method with variable arguments; write a message expression, or call the result of objc_msgLookupSuper
#import <objc/NSObject.h>
#import <objc/message.h>

void append(struct objc_super *parent, id format) { ((void (*)(struct objc_super *, SEL, id, ...))objc_msgSendSuper)(parent, @selector(appendFormat:), format, 3); }
