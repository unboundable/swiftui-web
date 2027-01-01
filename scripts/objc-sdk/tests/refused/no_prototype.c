// on WebAssembly a cast of objc_msgSend needs the types of the method's parameters
#include <objc/message.h>

id count(id object, SEL selector);
id count(id object, SEL selector) { return ((id (*)())objc_msgSend)(object, selector); }
