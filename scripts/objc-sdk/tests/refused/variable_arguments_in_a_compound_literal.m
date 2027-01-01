// on WebAssembly a cast of objc_msgSend cannot have ... in its type; write the types of the method's parameters, or a message expression for a method with variable arguments
#import <objc/NSObject.h>
#import <objc/message.h>

struct Sender {
    id (*send)(id, SEL, id, ...);
};
const struct Sender *const sender = &(const struct Sender){
    (id (*)(id, SEL, id, ...))objc_msgSend,
};
