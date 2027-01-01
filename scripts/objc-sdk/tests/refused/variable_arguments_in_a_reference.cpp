// on WebAssembly a cast of objc_msgSend cannot have ... in its type; write the types of the method's parameters, or a message expression for a method with variable arguments
#include <objc/message.h>

static id (&send)(id, SEL, id, ...) = (id (&)(id, SEL, id, ...))objc_msgSend;
id formatted(id receiver, SEL selector, id format) { return send(receiver, selector, format, 3); }
