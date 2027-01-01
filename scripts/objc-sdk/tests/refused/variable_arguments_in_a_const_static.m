// on WebAssembly a cast of objc_msgSend cannot have ... in its type; write the types of the method's parameters, or a message expression for a method with variable arguments
#import <objc/NSObject.h>
#import <objc/message.h>

static id (*const send)(id, SEL, id, ...) = (id (*)(id, SEL, id, ...))objc_msgSend;
id formatted(id receiver, id format) { return send(receiver, @selector(stringWithFormat:), format, 3); }
