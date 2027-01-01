// on WebAssembly a cast of objc_msgSend cannot have ... in its type; write the types of the method's parameters, or a message expression for a method with variable arguments
#import <objc/NSObject.h>
#import <objc/message.h>

id formatted(id receiver, id format) { return (*(id (*)(id, SEL, id, ...))objc_msgSend)(receiver, @selector(stringWithFormat:), format, 3); }
