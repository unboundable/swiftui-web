// on WebAssembly objc_msgSend has no function for a method with variable arguments; write a message expression, or call the result of objc_msgLookup
#import <objc/NSObject.h>
#import <objc/message.h>

static id (*send)(id, SEL, id, ...) = (id (*)(id, SEL, id, ...))objc_msgSend;
id formatted(id receiver, id format) { return send(receiver, @selector(stringWithFormat:), format, 3); }
