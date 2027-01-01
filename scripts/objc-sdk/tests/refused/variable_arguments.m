// on WebAssembly objc_msgSend has no function for a method with variable arguments; write a message expression, or call the result of objc_msgLookup
#import <objc/NSObject.h>
#import <objc/message.h>

id formatted(id receiver, id format) { return ((id (*)(id, SEL, id, ...))objc_msgSend)(receiver, @selector(stringWithFormat:), format, 3); }
